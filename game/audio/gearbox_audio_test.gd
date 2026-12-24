extends Node3D
## Thu tiếng hộp số: CarSim thật chạy theo kịch bản có vào số, rít số, chết máy, đề lại, rồi xe số tự động qua các nấc.
## Thu bus tổng, bus máy, bus hộp số ra WAV; ghi mỗi sự kiện của lõi và thời điểm ra events.csv.
## Chạy bằng tools/record_car_audio.sh gearbox (cần --fixed-fps 60, xem mix_recorder.gd), phân tích bằng tools/analyze_gearbox_audio.py.

## [giây, việc, tham số]
const STEPS := [
	[1.0, "clutch", 1.0], [1.2, "start", ""],
	[3.4, "clutch", 0.0], [4.0, "gear", "1"],
	[5.5, "clutch", 1.0], [6.0, "gear", "1"], [7.0, "gear", "2"], [8.0, "gear", "N"],
	[9.0, "gear", "1"], [10.0, "clutch", 0.0],
	[12.0, "clutch", 1.0], [12.3, "start", ""], [14.5, "gear", "N"],
	[15.5, "vehicle", "sedan_d"], [16.5, "gear", "R"], [17.5, "gear", "D"], [18.5, "gear", "P"],
	[20.0, "end", ""],
]
const BUSES: Array[StringName] = [&"Master", CarAudio.BUS_ENGINE, CarAudio.BUS_GEARBOX]

var _sim: Object
var _audio := CarAudio.new()
var _gearbox := GearboxAudio.new()
var _recorder := MixRecorder.new()
var _csv: FileAccess
var _out := ""
var _seconds := 0.0
var _next := 0
var _clutch := 0.0
var _pedal := 0.0
var _running := false
var _last := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	if _out.is_empty():
		push_error("Thiếu --out=<thư mục>")
		get_tree().quit(1)
		return
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	add_child(ground)
	add_child(_audio)
	add_child(_gearbox)
	var camera := Camera3D.new()
	camera.position = Vector3(-0.383, 1.095, 0.03)
	add_child(camera)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_sim = ClassDB.instantiate("CarSim")
	_sim.call("set_aids", {})
	if not _load("sedan_d_mt"):
		return
	_csv = FileAccess.open(_out.path_join("events.csv"), FileAccess.WRITE)
	_csv.store_line("t,event")
	_recorder.start(BUSES)
	_running = true


func _load(vehicle: String) -> bool:
	var error: String = _sim.call("load_vehicle", vehicle)
	if error != "":
		push_error(error)
		get_tree().quit(1)
		return false
	_sim.call("set_world", get_world_3d().direct_space_state, 1, [] as Array[RID])
	_sim.call("reset", Transform3D.IDENTITY)
	_last = _sim.call("get_state")
	_gearbox.snap(_last)
	return true


func _process(delta: float) -> void:
	if not _running:
		return
	# Giây của kịch bản, cũng là giây trong bản thu; không phải đồng hồ thật.
	var t := _seconds
	_seconds += delta
	_recorder.advance_to(t)
	_pedal = move_toward(_pedal, _clutch, 8.0 * delta)
	_sim.call("set_clutch", _pedal)
	# Phanh giữ xe đứng yên, trừ lúc nhả côn cho chết máy.
	_sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
	while _next < STEPS.size() and t >= STEPS[_next][0]:
		var step: Array = STEPS[_next]
		_next += 1
		match step[1]:
			"clutch":
				_clutch = step[2]
			"start":
				_sim.call("press_start")
			"gear":
				_sim.call("request_gear", step[2])
			"vehicle":
				_sim.call("set_aids", {"auto_start": true})
				if not _load(step[2]):
					return
			"end":
				_finish(t)
				return
	_sim.call("advance", delta)
	var s: Dictionary = _sim.call("get_state")
	_note(t, s)
	_audio.set_engine_running(s.engine in ["cranking", "running"], s.engine == "cranking")
	_audio.update(s, 0.0, 1.0, delta)
	_gearbox.update(s, delta)


## Ghi sự kiện đọc thẳng từ trạng thái của lõi, không qua phần phát tiếng.
func _note(t: float, s: Dictionary) -> void:
	var events := []
	if s.engine != _last.engine and s.engine in ["cranking", "stalled"]:
		events.append(s.engine)
	if s.grinds > _last.grinds:
		events.append("grind")
	if s.manual and s.gear != _last.gear:
		events.append("neutral" if s.gear == 0 else "gear")
	if not s.manual and s.selector != _last.selector:
		events.append("select")
	for event: String in events:
		_csv.store_line("%.4f,%s" % [t, event])
	_last = s


func _finish(t: float) -> void:
	_running = false
	_csv.store_line("%.4f,end" % t)
	_csv.close()
	_recorder.save(_out)
	if _recorder.error != "":
		push_error("Thu hỏng: " + _recorder.error)
		get_tree().quit(1)
		return
	print("[AUDIO] RECORDED %s" % _out)
	get_tree().quit()
