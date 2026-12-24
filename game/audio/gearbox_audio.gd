class_name GearboxAudio
extends Node3D
## Tiếng cần số, tiếng nghiến bánh răng và tiếng máy chết. Mỗi khung hình gọi `update` với trạng thái của `CarSim`: tiếng phát khi lõi
## đổi số, đếm thêm một lần nghiến, hay chuyển sang chết máy, không theo phím bấm. Tiếng đề nằm ở car_audio.gd, theo trạng thái máy.
## Các file .wav dựng bằng tools/synth_car_audio.py.

const SHIFT_DB := -7.0
const NEUTRAL_DB := -9.0
const SELECT_DB := -9.0
const GRIND_DB := -5.0
const STALL_DB := -3.0
## Vào được số thì hết nghiến: tiếng nghiến tắt dần, dB mỗi giây.
const GRIND_FADE := 500.0
const LEVER := Vector3(-0.052, 0.65, -0.49)
const ENGINE := Vector3(0, 0.6, -1.5)

## Số tiếng đã phát, để test so với sự kiện của lõi.
var shifts_played := 0
var grinds_played := 0
var stalls_played := 0

var _in := _player("gear_in", SHIFT_DB, LEVER)
var _out := _player("gear_out", NEUTRAL_DB, LEVER)
var _select := _player("gear_select", SELECT_DB, LEVER)
var _grind := _player("gear_grind", GRIND_DB, LEVER)
var _stall := _player("engine_stall", STALL_DB, ENGINE)
var _last := {}
var _engaged := false


## Xe vừa được đặt xuống hoặc đổi hộp số: nhận trạng thái này làm mốc, không phát tiếng.
func snap(state: Dictionary) -> void:
	_last = _pick(state)


func update(state: Dictionary, delta: float) -> void:
	var now := _pick(state)
	if _last.is_empty() or now.manual != _last.manual:
		_last = now
		return
	var ground: bool = now.grinds > _last.grinds
	var moved: bool = now.lever != _last.lever
	if ground:
		grinds_played += 1
		_engaged = false
		_grind.volume_db = GRIND_DB
		_grind.play()
	elif moved:
		_engaged = true
	if moved:
		shifts_played += 1
		var sound := _select
		if now.manual:
			sound = _out if now.lever == 0 else _in
		sound.play()
	if now.engine == "stalled" and _last.engine != "stalled":
		stalls_played += 1
		_stall.play()
	if _engaged and _grind.playing:
		_grind.volume_db -= GRIND_FADE * delta
		if _grind.volume_db < -60.0:
			_grind.stop()
	_last = now


## Cần số tự động chỉ đi giữa các ô P R N D S M; hộp số tự đổi số ở D thì cần đứng yên.
static func _pick(state: Dictionary) -> Dictionary:
	return {"manual": state.manual, "lever": state.gear if state.manual else state.selector, "grinds": state.grinds, "engine": state.engine}


func _player(file: String, volume: float, at: Vector3) -> AudioStreamPlayer3D:
	CarAudio._make_buses()
	var p := AudioStreamPlayer3D.new()
	p.name = file
	p.stream = load("res://audio/%s.wav" % file)
	p.bus = CarAudio.BUS_GEARBOX
	p.volume_db = volume
	p.position = at
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.max_distance = 80.0
	p.attenuation_filter_cutoff_hz = 20500.0
	p.panning_strength = 0.4
	add_child(p)
	return p
