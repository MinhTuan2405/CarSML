extends RefCounted
## Bảo vệ: V06-01, phần menu: vào ra danh sách, kết quả lưu lại, không nút chết; tạm dừng như lúc lái thường.
## Do menu_test.gd gọi (`--menu-test lessons`): đi bằng chuột giả từ menu chính. Phần lái thật của năm bài ở `--drive-test lessons`; ở đây kết
## quả đạt lấy từ xe đứng sẵn trong ô, kết quả trượt lấy từ xe đứng trên cọc.

const Shell := preload("res://ui/shell.gd")
const Texts := preload("res://ui/texts.gd")
const Click := preload("res://dev/click.gd")
const LessonRun := preload("res://lessons/lesson_run.gd")
const Progress := preload("res://lessons/progress.gd")

var _test: Node
var _shell: Node


func _init(test: Node, shell: Node) -> void:
	_test = test
	_shell = shell


func run() -> void:
	# Có một chuyến đang lưu: học lái không được đụng tới nó.
	_shell.act("new_trip")
	await _test._frames(2)
	_shell.world.car.position += Vector3(0, 0, -5)
	_shell.trips.distance = 50.0
	_shell.act("main_menu")
	var saved: Dictionary = _shell.trips.saved.duplicate()
	_check("a_trip_is_saved", saved.is_empty(), false)

	await _click("learn")
	_check("list_opens", _top() is Shell.LessonsMenu, true)
	var cards := _top().find_children("lesson_*", "Button", true, false)
	_check("every_lesson_is_listed", cards.map(func(b: Button) -> String: return b.name), LessonRun.all().map(func(l: Dictionary) -> String: return "lesson_" + l.id))
	_check("none_passed_yet", _passed_marks(), 0)
	await _click("back")
	_check("back_to_main_menu", _top(), _shell.main_menu)

	await _test._press_all("lessons", func() -> void:
		if _shell.state != Shell.State.MENU:
			_shell.act("main_menu")
		_test._back_to_first()
		_shell.act("learn"))

	await _enter("do_vao_chuong")
	_check("lesson_runs", [_shell.state, _shell.world.road, _shell.lesson.id, _test.get_tree().paused], [Shell.State.DRIVING, "san_tap", "do_vao_chuong", false])
	await _keys_work()
	await _pause_and_back()
	await _fails()
	await _press_result_buttons("failed", _stand_on_cone)
	await _passes()
	await _press_result_buttons("passed", _stand_in_stall)

	# Bài cuối đạt thì không có nút sang bài kế.
	_shell.act("main_menu")
	await _enter("quay_dau")
	_shell.lesson.result = "passed"
	_shell._on_lesson_finished()
	await _test._frames(2)
	_check("last_lesson_has_no_next", _button("lesson_next"), null)
	await _click("lesson_list")
	_check("result_is_kept", [_passed_marks(), Progress.passed()], [1, ["do_vao_chuong"] as Array[String]])
	await _click("back")
	_check("saved_trip_is_untouched", [_shell.trips.saved, _shell.trips.broken, _shell.main_menu._continue.visible], [saved, false, true])
	_check("car_is_back_to_settings", [_shell.world.car.vehicle, _shell.world.keyboard.gear_assist], ["sedan_d", true])
	await _broken_file()
	await _click("continue")
	while _shell._cover or _shell.state == Shell.State.MENU:
		await _test.get_tree().process_frame
	_check("trip_still_continues", [_shell.world.road, _shell.lesson], [saved.road, null])


## Phím thật của người chơi: giữ phanh, vào số D, ga, xe chạy; phanh đứng hẳn mà vẫn giữ thì xe không tự vào R (hỗ trợ sang số phải tắt trong
## bài, vì khi lùi nó đổi phím phanh thành ga); Enter đưa xe về đầu bài và tính lại từ đầu.
func _keys_work() -> void:
	_check("gear_assist_is_on_by_default", Settings.value("gear_assist"), true)
	_hold(KEY_S, true)
	await _test._frames(30)
	await _test._press(KEY_4)
	await _test._frames(10)
	_hold(KEY_S, false)
	_hold(KEY_W, true)
	await _test._frames(90)
	_hold(KEY_W, false)
	_check("keys_drive_the_lesson", [_shell.world.car.state.selector, _at_start(), _shell.lesson.result], ["D", false, ""])
	_hold(KEY_S, true)
	await _test._frames(180)
	_check("holding_brake_does_not_shift", [_shell.world.car.state.selector, absf(_shell.world.car.state.speed) < 0.05], ["D", true])
	_hold(KEY_S, false)
	await _test._press(KEY_ENTER)
	_check("enter_restarts_lesson", [_at_start(), _shell.lesson.seconds() < 0.2, _shell.world.car.state.selector], [true, true, "P"])


func _hold(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _pause_and_back() -> void:
	await _test._press_escape()
	_check("escape_pauses_lesson", [_shell.state, _top() is Shell.PauseMenu, _test.get_tree().paused], [Shell.State.PAUSED, true, true])
	var before: float = _shell.lesson.seconds()
	await _test._frames(10)
	_check("pause_stops_lesson_clock", _shell.lesson.seconds(), before)
	Settings.set_value("gearbox", "manual")
	_check("lesson_keeps_its_gearbox", _shell.world.car.vehicle, "sedan_d")
	Settings.set_value("gearbox", "auto")
	await _test._press_escape()
	_check("escape_resumes_lesson", _shell.state, Shell.State.DRIVING)


func _stand_on_cone() -> void:
	var at: Transform3D = _shell.world.yard.stalls.chuong_dich.transform
	at.origin += Vector3(0.6, 0, 0.7)
	_shell.world.car.reset(at)


func _stand_in_stall() -> void:
	_shell.world.car.reset(_shell.world.yard.stalls.chuong_dich.transform)


func _fails() -> void:
	_stand_on_cone()
	await _result()
	_check("fail_screen", [_shell.lesson.result, _top() is Shell.LessonResult, _why()], ["failed", true, LessonRun.fault_text(_shell.lesson.fault)])
	_check("fail_says_what_and_where", "chạm cọc góc chuồng" in _why(), true)
	# Đóng bằng Esc là tập lại, vì lượt cũ đã xong.
	await _test._press_escape()
	_check("escape_after_result_retries", [_shell.state, _shell.lesson.result, _at_start()], [Shell.State.DRIVING, "", true])


func _passes() -> void:
	_shell.act("main_menu")
	await _enter("do_vao_chuong")
	_stand_in_stall()
	await _result()
	_check("pass_screen", [_shell.lesson.result, _top() is Shell.LessonResult, _button("lesson_next").has_focus()], ["passed", true, true])


## Bấm từng nút của màn kết quả; `again` đưa về đúng kết quả đó.
func _press_result_buttons(result: String, again: Callable) -> void:
	for item: String in ["lesson_again", "lesson_next", "lesson_list"]:
		_shell.act("main_menu")
		await _enter("do_vao_chuong")
		again.call()
		await _result()
		_check("%s_result" % result, _shell.lesson.result, result)
		await _click(item)
		match item:
			"lesson_again":
				_check("%s_again" % result, [_shell.state, _shell.lesson.id, _at_start()], [Shell.State.DRIVING, "do_vao_chuong", true])
			"lesson_next":
				_check("%s_next" % result, [_shell.state, _shell.lesson.id, _shell.lesson.result], [Shell.State.DRIVING, "do_song_song", ""])
			"lesson_list":
				_check("%s_list" % result, [_shell.state, _top() is Shell.LessonsMenu, _shell.lesson], [Shell.State.MENU, true, null])


func _broken_file() -> void:
	var good := FileAccess.get_file_as_string(Progress.FILE)
	for text: String in ["{hỏng", "[]", "{\"passed\": 3}"]:
		var file := FileAccess.open(Progress.FILE, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		_check("broken_result_file_is_empty: " + text, Progress.passed(), [] as Array[String])
	var file := FileAccess.open(Progress.FILE, FileAccess.WRITE)
	file.store_string(good)
	file.close()


func _enter(id: String) -> void:
	if _shell.state != Shell.State.MENU:
		_shell.act("main_menu")
	_shell.act("learn")
	await _test._frames(2)
	Click.on(_button("lesson_" + id))
	await _test._frames(1)
	while _shell._cover or _shell.state == Shell.State.MENU:
		await _test.get_tree().process_frame
	await _test._frames(3)


func _result() -> void:
	for i in 60 * 6:
		if _shell.state == Shell.State.PAUSED:
			break
		await _test._frames(1)
	await _test._frames(2)


func _at_start() -> bool:
	return _shell.world.car.position.distance_to(_shell.lesson._setup.restart.origin) < 0.1


func _why() -> String:
	return _top().find_child("why", true, false).text


func _passed_marks() -> int:
	return _top().find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == Texts.t("lesson_passed")).size()


func _top() -> Control:
	return _shell.screens[-1]


func _button(item: String) -> Button:
	for b: Button in _top().find_children("*", "Button", true, false):
		if b.name == item or b.get("action") == item:
			return b
	return null


func _click(item: String) -> void:
	Click.on(_button(item))
	await _test._frames(2)


func _check(what: String, actual: Variant, expected: Variant) -> void:
	_test._check(what, actual, expected)
