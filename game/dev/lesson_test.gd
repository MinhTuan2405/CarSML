extends "res://dev/test_steps.gd"
## Bảo vệ: V06-01 "năm bài đều đạt được, trượt được và tập lại được (test Godot)".
## Cùng một cảnh sân tập, xe thật: mỗi bài tài xế máy làm sai có chủ ý thì phải TRƯỢT đúng lý do, tập lại thì xe về chỗ đầu bài mà
## cảnh không dựng lại, làm đúng thì ĐẠT. Kèm: cọc bị chạm thì đổ rồi được dựng lại, rời bài thì xe và cảnh trở về như lúc lái thường.

const Main := preload("res://main.tscn")
const LessonRun := preload("res://lessons/lesson_run.gd")
const Progress := preload("res://lessons/progress.gd")
const Pilot := preload("res://dev/lesson_pilot.gd")

## Lượt dài nhất đo được khoảng một phút; quá mức này là tài xế máy bị kẹt.
const LIMIT := 100.0
## Xe đứng đúng chỗ bắt đầu: lệch vị trí (m) sau vài khung hình, treo còn nhún [ước].
const AT_START := 0.05

var _main: Node3D
var _car: Node3D
var _run: LessonRun


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "san_tap"
	add_child(_main)
	check("yard_opens", _main.error, "")
	if failures:
		finish()
		return
	_car = _main.car
	check("no_traffic", _main.traffic.cars().size(), 0)
	check("parked_cars_are_solid", _main.yard.cars.size(), 4)
	# Biến môi trường LESSONS=bài1,bài2 chỉ chạy vài bài, để thử lúc sửa.
	var only := OS.get_environment("LESSONS").split(",", false)
	for id: String in ["do_vao_chuong", "do_song_song", "con_so_san", "de_pa_doc", "quay_dau"] if only.is_empty() else Array(only):
		await _lesson(id)
	_check_leaving()
	finish()


## Lái đúng hoặc sai của từng bài. Quỹ đạo đỗ xe tính bằng .scratch/V06-01/sweep.py, cùng hình học với lõi.
func _pilot(id: String, wrong: bool) -> Object:
	var start: Transform3D = _run._setup.spawn
	match id:
		"do_vao_chuong":
			# Sai: lùi muộn 0,7 m nên quệt cọc.
			var past := 22.1 if wrong else 22.83
			return Pilot.Path.new(start, [[past, 0.0], Pilot.Path.turn(90.0, 5.5, false), [-5.33, 0.0]])
		"do_song_song":
			# Sai: trả lái thiếu 12 độ rồi đỗ.
			return Pilot.Path.new(start, [[20.4, 0.0], Pilot.Path.turn(-42.0, 5.5, false), Pilot.Path.turn(30.0 if wrong else 42.0, 5.5, false)])
		"con_so_san":
			return Pilot.Clutch.new(1.75, [14.0, -20.0], "dump" if wrong else "")
		"de_pa_doc":
			return Pilot.Clutch.new(1.9, [-94.0], "slide" if wrong else "")
	# Sai: tiến quá vạch trái.
	return Pilot.Path.new(start, [[22.0, 0.0], Pilot.Path.turn(-(85.0 if wrong else 60.0), 4.6, true), Pilot.Path.turn(-34.0, 4.6, false), Pilot.Path.turn(-86.0, 4.6, true), [20.0, 0.0]])


func _lesson(id: String) -> void:
	_run = LessonRun.new(_main, id)
	_main.add_child(_run)
	check("%s_opens" % id, _run.begin(), "")
	var scene := _main.get_child_count()
	var expected: String = {"do_vao_chuong": "touch_cone", "do_song_song": "crooked", "con_so_san": "stalls", "de_pa_doc": "rollback", "quay_dau": "touch_line"}[id]
	check("%s_wrong_fails" % id, [await _drive(_pilot(id, true)), _run.fault.get("kind", "")], ["failed", expected])
	if _run.fault:
		print("[DRIVE] %s: %s" % [id, LessonRun.fault_text(_run.fault)])
	check("%s_not_marked_passed" % id, id in Progress.passed(), false)
	var hit: Array = _run._core.call("cones_hit")
	check("%s_cones_fall" % id, [hit.is_empty(), hit.all(func(i: int) -> bool: return _main.yard.is_down(i))], [expected != "touch_cone", true])

	_car.driver = null
	_main.restart()
	await frames(3)
	var start: Transform3D = _run._setup.restart
	check("%s_retry_puts_car_back" % id, [_car.position.distance_to(start.origin) < AT_START, _car.basis.z.angle_to(start.basis.z) < 0.02, _run.result, _run._core.call("step").index], [true, true, "", 0])
	check("%s_retry_keeps_scene" % id, [_main.get_child_count(), _main.yard._down.is_empty(), _car.state.engine], [scene, true, "running" if _run._setup.engine_running else "off"])
	check("%s_right_passes" % id, await _drive(_pilot(id, false)), "passed")
	if _run.fault:
		print("[DRIVE] %s: %s %s" % [id, LessonRun.fault_text(_run.fault), _run.fault])
	else:
		print("[DRIVE] %s: đạt sau %.1f giây" % [id, _run.seconds()])
	var step: Dictionary = _run._core.call("step")
	check("%s_guide_reaches_last_step" % id, step.index + 1, step.count)
	check("%s_guide_has_key_names" % id, "{" in _run.guide_text(), false)
	check("%s_saved" % id, id in Progress.passed(), true)
	_run.leave()
	_run.free()


## Lái tới khi có kết quả; trả kết quả.
func _drive(pilot: Object) -> String:
	_car.driver = pilot
	var got := [false]
	_run.finished.connect(func() -> void: got[0] = true, CONNECT_ONE_SHOT)
	await wait_for(func() -> bool: return got[0], LIMIT)
	return _run.result


func _check_leaving() -> void:
	check("leaving_restores_play", [_main.is_processing(), _main.gps.power, _car.vehicle], [true, true, "sedan_d"])
