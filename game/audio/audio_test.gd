extends Node3D
## Cảnh thu thử: lái CarSim thật theo kịch bản, thu từng bus ra WAV và ghi trạng thái ra state.csv.
## Chạy bằng tools/record_car_audio.sh, phân tích bằng tools/analyze_car_audio.py.

## [giây bắt đầu, tên đoạn, ga, phanh, phanh tay, lái]. Đoạn "accel" kéo tới khi đạt 100 km/h.
const SCRIPT_STEPS := [
	[0.0, "silence", 0.0, 1.0, 0.0, 0.0],
	[1.0, "start", 0.0, 1.0, 0.0, 0.0],
	[5.0, "accel", 1.0, 0.0, 0.0, 0.0],
	[13.0, "coast", 0.0, 0.0, 0.0, 0.0],
	[17.0, "brake", 0.0, 1.0, 0.0, 0.0],
	[21.5, "idle", 0.0, 1.0, 0.0, 0.0],
	[23.0, "accel2", 0.7, 0.0, 0.0, 0.0],
	[29.0, "slide", 0.0, 0.0, 1.0, 0.5],
	[33.0, "stop", 0.0, 1.0, 0.0, 0.0],
	[35.0, "engine_off", 0.0, 1.0, 0.0, 0.0],
	[37.0, "end", 0.0, 1.0, 0.0, 0.0],
]
const BUSES: Array[StringName] = [&"Master", CarAudio.BUS_ENGINE, CarAudio.BUS_TIRES, CarAudio.BUS_WIND]

var _sim: Object
var _audio: CarAudio
var _recorders: Array[AudioEffectRecord] = []
var _csv: FileAccess
var _out := ""
var _started_us := 0
var _step := -1
var _ready_to_run := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	if _out.is_empty():
		push_error("Thiếu --out=<thư mục>")
		get_tree().quit(1)
		return
	Engine.max_fps = 60
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	add_child(ground)

	var car := Node3D.new()
	add_child(car)
	_audio = CarAudio.new()
	car.add_child(_audio)
	var camera := Camera3D.new()
	camera.position = Vector3(-0.38, 1.2, 0.2)
	car.add_child(camera)

	for bus in BUSES:
		var recorder := AudioEffectRecord.new()
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), recorder)
		_recorders.append(recorder)
	await get_tree().physics_frame
	await get_tree().physics_frame

	_sim = ClassDB.instantiate("CarSim")
	var error: String = _sim.call("load_vehicle", "sedan_d")
	if error != "":
		push_error(error)
		get_tree().quit(1)
		return
	_sim.call("set_world", get_world_3d().direct_space_state, 1, [] as Array[RID])
	_sim.call("reset", Transform3D.IDENTITY)
	_csv = FileAccess.open(_out.path_join("state.csv"), FileAccess.WRITE)
	_csv.store_line("t,step,speed_kmh,rpm,gear,throttle,slip,heard_rpm,engine,roll,squeal,wind")
	for recorder in _recorders:
		recorder.set_recording_active(true)
	_started_us = Time.get_ticks_usec()
	_ready_to_run = true


func _process(delta: float) -> void:
	if not _ready_to_run:
		return
	# Đồng hồ thật, cùng nhịp với bản thu.
	var t := (Time.get_ticks_usec() - _started_us) / 1e6
	while _step + 1 < SCRIPT_STEPS.size() and t >= SCRIPT_STEPS[_step + 1][0]:
		_step += 1
		_enter_step()
		if not _ready_to_run:
			return
	var step: Array = SCRIPT_STEPS[_step]
	var throttle: float = step[2]
	if step[1] == "accel" and _sim.call("get_state").speed_kmh >= 105.0:
		throttle = 0.0
	_sim.call("set_input", throttle, step[3], step[5], step[4])
	_sim.call("advance", delta)
	get_child(1).transform = _sim.call("get_transform")
	var s: Dictionary = _sim.call("get_state")
	_audio.update(s, throttle, step[3], delta)
	var slip := 0.0
	for w: float in s.wheel_slip:
		slip = maxf(slip, w)
	_csv.store_line("%.4f,%s,%.3f,%.1f,%d,%.2f,%.3f,%.1f,%.4f,%.4f,%.4f,%.4f" % [
		t, step[1], s.speed_kmh, s.rpm, s.gear, throttle, slip,
		_audio.engine_rpm, _audio.engine_level, _audio.roll_level, _audio.squeal_level, _audio.wind_level,
	])


func _enter_step() -> void:
	match SCRIPT_STEPS[_step][1]:
		"start":
			_audio.set_engine_running(true)
			_sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
			_sim.call("request_gear", "D")
		"engine_off":
			_audio.set_engine_running(false)
		"end":
			_ready_to_run = false
			_csv.close()
			for recorder in _recorders:
				recorder.set_recording_active(false)
			for i in BUSES.size():
				_recorders[i].get_recording().save_to_wav(_out.path_join("%s.wav" % BUSES[i].to_lower()))
			# Luồng âm thanh cần vài nhịp để trả các luồng phát, thoát ngay thì Godot báo rò tài nguyên.
			# Khung hình kế tiếp gánh cả thời gian ghi file, nên chờ qua nó rồi mới hẹn giờ.
			_audio.queue_free()
			await get_tree().process_frame
			await get_tree().process_frame
			await get_tree().create_timer(0.2).timeout
			print("[AUDIO] RECORDED %s" % _out)
			get_tree().quit()
