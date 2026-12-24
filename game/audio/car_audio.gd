class_name CarAudio
extends Node3D
## Tiếng máy, lốp và gió của một xe. Thêm làm con của xe rồi mỗi khung hình gọi `update()` sau `CarSim.advance()`:
##
##     var audio := CarAudio.new()
##     car.add_child(audio)
##     audio.set_engine_running(true)
##     ...
##     audio.update(sim.get_state(), throttle, brake, delta)
##
## Nghe qua Camera3D hoặc AudioListener3D đang dùng. Âm lượng chỉnh ở bus: SFX (tất cả), và Engine, Tires, Wind
## đổ vào SFX. Các file .wav dựng bằng tools/synth_car_audio.py.

const BUS_SFX := &"SFX"
const BUS_ENGINE := &"Engine"
const BUS_TIRES := &"Tires"
const BUS_WIND := &"Wind"
## Cần số, nghiến số, máy chết: gearbox_audio.gd.
const BUS_GEARBOX := &"Gearbox"

## Vòng tua gốc của từng lớp engine_on_*.wav, engine_off_*.wav; khớp ENGINE_RPM trong tools/synth_car_audio.py.
const LAYER_RPM: Array[float] = [840.0, 1400.0, 2250.0, 3360.0, 4725.0, 6300.0]
const IDLE_RPM := 850.0
const REDLINE_RPM := 6500.0
## Củ đề quay chừng này giây thì máy nổ, vòng tua vọt lên rồi về mức của mô phỏng.
const CRANK_TIME := 0.7
const FLARE_RPM := 900.0
const FLARE_DECAY := 0.35
const STOP_TIME := 0.7

## Mặt lốp trượt bằng bao nhiêu phần tốc độ xe thì bắt đầu rít và rít hết cỡ. ABS giữ quanh 0.11.
const SQUEAL_START := 0.08
const SQUEAL_FULL := 0.30
## Dưới tốc độ này (m/s) coi như đang chạy chừng này, để bò chậm không bị rít.
const SQUEAL_MIN_SPEED := 4.0
## Đang đạp ga thì bánh trước quay nhanh hơn mặt đường một chút là bình thường: kiểm soát lực kéo của lõi cho trượt tới
## 0.4 m/s + 9% tốc độ, và lúc vừa lăn bánh còn vọt quá mức đó. Phần trượt được bỏ qua thêm, m/s: mức chung, và mức cộng
## thêm lúc đứng yên, giảm về 0 ở LAUNCH_SPEED.
const DRIVE_SLIP := 0.7
const LAUNCH_SLIP := 2.2
const LAUNCH_SPEED := 6.0
const SILENT_DB := -80.0

## Vòng tua đang nghe, gồm lúc đề và lúc tắt máy. Các mức dưới đây là hệ số biên độ 0..1.
var engine_rpm := 0.0
var engine_load := 0.0
var engine_level := 0.0
var roll_level := 0.0
var squeal_level := 0.0
var wind_level := 0.0
## Số lần đã phát tiếng đề, để test so với lõi.
var starts_played := 0

var _running := false
var _since_switch := 1e3
var _on: Array[AudioStreamPlayer3D] = []
var _off: Array[AudioStreamPlayer3D] = []
var _starter: AudioStreamPlayer3D
var _roll: AudioStreamPlayer3D
var _squeal: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D


func _init() -> void:
	_make_buses()
	for rpm in LAYER_RPM:
		_on.append(_player("engine_on_%d" % rpm, BUS_ENGINE))
		_off.append(_player("engine_off_%d" % rpm, BUS_ENGINE))
	_starter = _player("starter", BUS_ENGINE)
	_starter.volume_db = -7.0
	_roll = _player("tire_roll", BUS_TIRES)
	_squeal = _player("tire_squeal", BUS_TIRES)
	_wind = _player("wind", BUS_WIND)


func _ready() -> void:
	# Phát sẵn mọi vòng lặp ở mức câm: bật tắt giữa chừng sẽ lách tách và làm lệch pha các lớp máy.
	for p: AudioStreamPlayer3D in _on + _off + [_roll, _squeal, _wind]:
		p.play()


func is_engine_running() -> bool:
	return _running


## Đề nổ hoặc tắt máy. `with_starter = false`: máy nổ sẵn, bỏ qua tiếng đề.
func set_engine_running(running: bool, with_starter := true) -> void:
	if running == _running:
		return
	_running = running
	_since_switch = 0.0
	if running and with_starter:
		if _starter.is_inside_tree():
			starts_played += 1
			_starter.play()
	else:
		_starter.stop()
		if running:
			_since_switch = 1e3


## `state` lấy từ `CarSim.get_state()`; thiếu trường nào thì coi như bằng 0. Tải máy lấy từ `engine_load`, nên lúc
## hộp số cắt ga hay kiểm soát lực kéo can thiệp thì tiếng máy đổi theo; không có trường đó thì dùng `throttle` 0..1.
## `brake` 0..1 để phân biệt bánh trượt vì phanh với trượt vì ga; mức trượt lấy từ `wheel_slip`.
func update(state: Dictionary, throttle: float, brake: float, delta: float) -> void:
	delta = clampf(_finite(delta), 0.0, 0.25)
	_since_switch += delta
	# Lõi còn đang đề (hết xăng thì đề mãi không nổ): chưa có tiếng máy nổ.
	if state.get("engine", "") == "cranking":
		_since_switch = minf(_since_switch, CRANK_TIME * 0.99)
	_update_engine(_finite(state.get("rpm", 0.0)), clampf(_finite(state.get("engine_load", throttle)), 0.0, 1.0), delta)

	var forward := absf(_finite(state.get("speed_kmh", 0.0))) / 3.6
	var velocity: Vector3 = state.get("velocity", Vector3.ZERO)
	var speed := maxf(forward, velocity.length() if velocity.is_finite() else 0.0)
	var grounded := clampf(_finite(state.get("wheels_on_ground", 0)) / 4.0, 0.0, 1.0)
	var slip := 0.0
	for s: float in state.get("wheel_slip", []):
		slip = maxf(slip, absf(_finite(s)))
	var driving := clampf(_finite(throttle) * 4.0, 0.0, 1.0) * (1.0 - clampf(_finite(brake), 0.0, 1.0))
	_update_tires(speed, grounded, slip, driving, delta)

	# Áp suất gió tăng theo bình phương tốc độ; 130 km/h là hết cỡ.
	wind_level = _toward(wind_level, minf(pow(speed / 36.0, 2.0), 1.4) * 0.5, 0.15, delta)
	_wind.volume_db = _db(wind_level)
	_wind.pitch_scale = clampf(0.85 + speed / 120.0, 0.85, 1.35)


func _update_engine(sim_rpm: float, load: float, delta: float) -> void:
	var target_level := 0.0
	var fade := 0.05
	if _running and _since_switch >= CRANK_TIME:
		var flare := FLARE_RPM * exp(-(_since_switch - CRANK_TIME) / FLARE_DECAY)
		engine_rpm = _toward(engine_rpm, clampf(sim_rpm, IDLE_RPM * 0.6, REDLINE_RPM * 1.1) + flare, 0.03, delta)
		engine_load = _toward(engine_load, load, 0.06, delta)
		target_level = lerpf(0.26, 0.6, clampf((engine_rpm - IDLE_RPM) / (REDLINE_RPM - IDLE_RPM), 0.0, 1.0))
		target_level *= lerpf(0.75, 1.35, engine_load)
	else:
		# Đang đề, hoặc máy tắt và quay chậm dần.
		engine_rpm = _toward(engine_rpm, IDLE_RPM * 0.6 if _running else 0.0, STOP_TIME * 0.5, delta)
		engine_load = _toward(engine_load, 0.0, 0.06, delta)
		fade = STOP_TIME * 0.3
	engine_level = _toward(engine_level, target_level, fade, delta)

	var rpm := maxf(engine_rpm, 200.0)
	var weights := _layer_weights(rpm)
	var reference := weights.find(weights.max())
	for i in LAYER_RPM.size():
		_on[i].pitch_scale = rpm / LAYER_RPM[i] * _phase_nudge(_on[i], i, reference)
		_off[i].pitch_scale = rpm / LAYER_RPM[i] * _phase_nudge(_off[i], i, reference)
		# Các lớp cùng pha nên trộn tuyến tính là giữ đều độ lớn.
		_on[i].volume_db = _db(engine_level * weights[i] * engine_load)
		_off[i].volume_db = _db(engine_level * weights[i] * (1.0 - engine_load))


## Trọng số từng lớp, tổng bằng 1: chuyển dần giữa hai lớp kề nhau theo thang log.
func _layer_weights(rpm: float) -> Array[float]:
	var weights: Array[float] = []
	weights.resize(LAYER_RPM.size())
	weights.fill(0.0)
	var last := LAYER_RPM.size() - 1
	if rpm <= LAYER_RPM[0]:
		weights[0] = 1.0
	elif rpm >= LAYER_RPM[last]:
		weights[last] = 1.0
	else:
		var i := 0
		while rpm > LAYER_RPM[i + 1]:
			i += 1
		var t := log(rpm / LAYER_RPM[i]) / log(LAYER_RPM[i + 1] / LAYER_RPM[i])
		weights[i] = 1.0 - t
		weights[i + 1] = t
	return weights


## Các lớp máy phát cùng lúc nhưng bộ trộn làm tròn tốc độ phát, sau vài phút sẽ lệch pha và triệt tiêu nhau.
## Trả hệ số cao độ (lệch tối đa 1%) để kéo lớp này về cùng điểm trong chu kỳ máy với lớp đang nghe rõ nhất.
func _phase_nudge(player: AudioStreamPlayer3D, layer: int, reference: int) -> float:
	var leader := _on[reference]
	if player == leader or not player.playing or not leader.playing:
		return 1.0
	var lead := leader.get_playback_position() * LAYER_RPM[reference] / 120.0
	var own := player.get_playback_position() * LAYER_RPM[layer] / 120.0
	return 1.0 + clampf(wrapf(lead - own, -0.5, 0.5) * 0.1, -0.01, 0.01)


## `driving` 0..1: bánh đang được máy kéo, không bị phanh.
func _update_tires(speed: float, grounded: float, slip: float, driving: float, delta: float) -> void:
	roll_level = _toward(roll_level, 0.5 * grounded * pow(minf(speed / 36.0, 1.3), 0.9), 0.08, delta)
	_roll.volume_db = _db(roll_level)
	_roll.pitch_scale = clampf(0.7 + speed / 70.0, 0.7, 1.4)

	var normal := driving * (DRIVE_SLIP + LAUNCH_SLIP * maxf(1.0 - speed / LAUNCH_SPEED, 0.0) + 0.01 * speed)
	var ratio := (slip - normal) / maxf(speed, SQUEAL_MIN_SPEED)
	var strength := clampf((ratio - SQUEAL_START) / (SQUEAL_FULL - SQUEAL_START), 0.0, 1.0)
	# Số mũ nhỏ hơn 1: trượt nhẹ khi ABS làm việc đã nghe rõ. Bánh trượt chậm thì tiếng cũng nhỏ.
	var target := pow(strength, 0.35) * clampf(slip / 2.5, 0.0, 1.0)
	squeal_level = _toward(squeal_level, target, 0.03 if target > squeal_level else 0.09, delta)
	_squeal.volume_db = _db(squeal_level)
	_squeal.pitch_scale = lerpf(1.08, 0.88, strength) * clampf(0.9 + speed / 250.0, 0.9, 1.05)


## Tiến về `target` theo hàm mũ, không phụ thuộc FPS.
static func _toward(value: float, target: float, time: float, delta: float) -> float:
	return lerpf(target, value, exp(-delta / time))


static func _db(level: float) -> float:
	return maxf(linear_to_db(maxf(level, 1e-5)), SILENT_DB)


static func _finite(value: float) -> float:
	return value if is_finite(value) else 0.0


func _player(file: String, bus: StringName) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = file
	p.stream = load("res://audio/%s.wav" % file)
	p.bus = bus
	p.volume_db = SILENT_DB
	# Các kiểu suy giảm theo khoảng cách của Godot khuếch đại khi camera ở gần, làm hỏng mức đã trộn. Chỉ dùng
	# max_distance: biên độ giảm đều tới 0 ở 80 m, trong cabin gần như không đổi.
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = 80.0
	p.attenuation_filter_cutoff_hz = 20500.0
	p.panning_strength = 0.4
	add_child(p)
	return p


## Tạo bus nếu chưa có, nên một default_bus_layout.tres thêm sau này vẫn được giữ nguyên.
static func _make_buses() -> void:
	if AudioServer.get_bus_index(BUS_SFX) < 0:
		_add_bus(BUS_SFX, &"Master")
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(BUS_SFX), limiter)
	for bus: StringName in [BUS_ENGINE, BUS_TIRES, BUS_WIND, BUS_GEARBOX]:
		if AudioServer.get_bus_index(bus) < 0:
			_add_bus(bus, BUS_SFX)


static func _add_bus(bus: StringName, send: StringName) -> void:
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus)
	AudioServer.set_bus_send(i, send)
