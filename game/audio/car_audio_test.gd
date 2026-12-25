extends SceneTree
## Bảo vệ: V01-10 "nghe đúng khi nổ máy, tăng tốc, phanh gấp".
## Test nhẹ cho CarAudio, không cần loa hay lõi Rust: `godot --headless --path game --script res://audio/car_audio_test.gd`.
## Bản thu và phép đo tần số nằm ở tools/record_car_audio.sh.

const CarAudioScript := preload("res://audio/car_audio.gd")
const LOOPS := ["tire_roll", "tire_squeal", "wind"]

var _failures := 0
var _audio: CarAudioScript


func _initialize() -> void:
	_run()


func _run() -> void:
	_audio = CarAudioScript.new()
	root.add_child(_audio)
	await process_frame
	_check_streams()
	_check_buses()
	_check_engine()
	_check_tires_and_wind()
	_check_bad_input()
	_audio.queue_free()
	# Khung hình kế tiếp gánh cả thời gian chạy test nên hẹn giờ sẽ hết ngay; chờ qua nó rồi mới hẹn giờ
	# để bộ trộn kịp trả các luồng phát, không thì Godot báo rò tài nguyên khi thoát.
	await process_frame
	await process_frame
	await create_timer(0.2).timeout
	print("[AUDIO] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(0 if _failures == 0 else 1)


func _check_streams() -> void:
	var names: Array = LOOPS.duplicate()
	for rpm in CarAudioScript.LAYER_RPM:
		names.append_array(["engine_on_%d" % rpm, "engine_off_%d" % rpm])
	for file: String in names:
		var p: AudioStreamPlayer3D = _audio.get_node(file)
		var wav: AudioStreamWAV = p.stream
		_check("loop %s" % file, wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
				and wav.format == AudioStreamWAV.FORMAT_16_BITS and p.playing)
	_check("starter once", (_audio.get_node("starter").stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_DISABLED)


func _check_buses() -> void:
	for bus: StringName in [&"Engine", &"Tires", &"Wind", &"Gearbox"]:
		_check("bus %s" % bus, AudioServer.get_bus_send(AudioServer.get_bus_index(bus)) == &"SFX")
	var count := AudioServer.bus_count
	CarAudioScript.new().free()
	_check("buses made once", AudioServer.bus_count == count)


func _check_engine() -> void:
	_settle(_state(3000.0), 1.0)
	_check("silent before start", _audio.engine_level < 0.001 and _loudest("engine_") < -60.0)
	_audio.set_engine_running(true)
	_audio.update(_state(850.0), 0.0, 0.0, 0.1)
	_check("starter plays", _audio.is_engine_running() and _audio.engine_level < 0.01)
	_settle(_state(850.0), 0.0)
	var idle := _audio.engine_level
	_check("idles after start", absf(_audio.engine_rpm - 850.0) < 5.0 and idle > 0.1)

	var last_pitch := 0.0
	var last_level := 0.0
	for rpm: float in [850.0, 1300.0, 2000.0, 3000.0, 4500.0, 6400.0]:
		_settle(_state(rpm), 1.0)
		var pitch: float = _audio.get_node("engine_on_840").pitch_scale
		_check("rpm %d raises pitch and level" % rpm, pitch > last_pitch * 1.2 and _audio.engine_level > last_level)
		last_pitch = pitch
		last_level = _audio.engine_level

	_settle(_state(3360.0), 1.0)
	var loaded := _audio.engine_level
	_check("throttle plays loaded layer", _volume("engine_on_3360") > _volume("engine_off_3360") + 20.0)
	_settle(_state(3360.0), 0.0)
	_check("lift-off plays overrun layer", _volume("engine_off_3360") > _volume("engine_on_3360") + 20.0 and _audio.engine_level < loaded)

	_audio.set_engine_running(false)
	_settle(_state(850.0), 0.0)
	_check("engine stops", _audio.engine_level < 0.001)
	_audio.set_engine_running(true, false)
	_settle(_state(850.0), 0.0, 0.3)
	_check("starts without starter", _audio.engine_level > 0.1)


func _check_tires_and_wind() -> void:
	_settle(_state(850.0), 0.0)
	_check("standing still is quiet", _audio.roll_level < 0.001 and _audio.squeal_level < 0.001 and _audio.wind_level < 0.001)
	var roll := 0.0
	var wind := 0.0
	for kmh: float in [20.0, 60.0, 100.0, 140.0]:
		_settle(_state(2000.0, kmh), 0.3)
		_check("speed %d raises roll and wind" % kmh, _audio.roll_level > roll and _audio.wind_level > wind)
		roll = _audio.roll_level
		wind = _audio.wind_level
	_check("no squeal while rolling", _audio.squeal_level < 0.001)
	_settle(_state(2000.0, 100.0, 3.1), 0.0)
	var abs_squeal := _audio.squeal_level
	_check("ABS braking squeals", abs_squeal > 0.1 and _volume("tire_squeal") > -20.0)
	_settle(_state(2000.0, 100.0, 20.0), 0.0)
	_check("locked wheels squeal more", _audio.squeal_level > abs_squeal)
	# Kiểm soát lực kéo của lõi giữ bánh dẫn động trượt tới 0.4 m/s + 9% tốc độ: tăng tốc bình thường, không được rít.
	for kmh: float in [3.0, 15.0, 30.0, 50.0, 70.0]:
		_settle(_state(4000.0, kmh, 0.55 + 0.09 * kmh / 3.6), 1.0)
		_check("no squeal at full throttle, %d km/h" % kmh, _audio.squeal_level < 0.001)
		_settle(_state(2000.0, kmh, 0.11 * maxf(kmh / 3.6, 4.0)), 0.0, 5.0, 1.0)
		_check("same speed under ABS squeals", _audio.squeal_level > 0.05)
	_settle(_state(4000.0, 60.0, 5.0), 1.0)
	_check("sliding with throttle squeals", _audio.squeal_level > 0.3)
	_settle(_state(2000.0, -20.0), 0.0)
	_check("reverse rolls", _audio.roll_level > 0.05)
	_settle(_state(2000.0, 100.0, 0.0, 0), 0.0)
	_check("airborne has no tire sound", _audio.roll_level < 0.001 and _audio.squeal_level < 0.001)


## Trạng thái thiếu hoặc hỏng không được làm lỗi hay để lại NaN trong bộ trộn.
func _check_bad_input() -> void:
	var broken := _state(NAN, INF, NAN)
	broken.velocity = Vector3(NAN, 0, INF)
	for case: Array in [[{}, 0.0, 0.016], [broken, NAN, NAN], [_state(1e9, 1e6, 1e6), 50.0, 10.0], [_state(-500.0, -300.0, -5.0), -3.0, -1.0], [_state(850.0), 0.0, 0.0]]:
		_audio.update(case[0], case[1], 0.0, case[2])
		var ok := true
		for p in _audio.get_children():
			ok = ok and is_finite(p.volume_db) and p.volume_db <= 3.0 and is_finite(p.pitch_scale) and p.pitch_scale > 0.0
		_check("bad input %s" % str(case).left(50), ok)
	_settle(_state(850.0), 0.0)
	_check("recovers after bad input", absf(_audio.engine_rpm - 850.0) < 5.0)


func _state(rpm: float, kmh := 0.0, slip := 0.0, wheels := 4) -> Dictionary:
	return {
		"rpm": rpm, "speed_kmh": kmh, "velocity": Vector3(0, 0, -kmh / 3.6), "wheels_on_ground": wheels,
		"wheel_slip": PackedFloat64Array([slip, slip, 0.0, 0.0]),
	}


func _settle(state: Dictionary, throttle: float, seconds := 5.0, brake := 0.0) -> void:
	for i in int(seconds * 60):
		_audio.update(state, throttle, brake, 1.0 / 60)


func _volume(player: String) -> float:
	return _audio.get_node(player).volume_db


func _loudest(prefix: String) -> float:
	var top := -INF
	for p in _audio.get_children():
		if p.name.begins_with(prefix):
			top = maxf(top, p.volume_db)
	return top


func _check(check: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("[AUDIO] %s %s" % ["PASS" if ok else "FAIL", check])
