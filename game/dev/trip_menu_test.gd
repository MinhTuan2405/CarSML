extends RefCounted
## Bảo vệ: V03-07 "thoát giữa đường, mở lại đúng vị trí và trạng thái xe".
## Chuyến đang lưu trong menu, do menu_test.gd gọi. `leave`: lái, về menu, tiếp tục, hỏi lại khi chọn chuyến mới, đóng cửa sổ, rồi
## bấm Thoát giữa đường. `back`: tiến trình sau mở lại đúng chỗ đó; rồi các ca file hỏng. Nút bấm bằng chuột, phím và tay cầm giả.

const Shell := preload("res://ui/shell.gd")
const Click := preload("res://dev/click.gd")
const Autopilot := preload("res://dev/autopilot.gd")
const OLD_ROAD := "cao_toc_mau"
const EXPECTED := "user://expected-trip.txt"
const FILE := "user://saves/trip.json"
const BACKUP := "user://saves/trip.backup.json"

var _test: Node
var _shell: Node


func _init(test: Node, shell: Node) -> void:
	_test = test
	_shell = shell


func leave() -> void:
	_check("no_trip_no_button", [_texts(), _shell.main_menu._trip_line.visible], [["Bắt đầu lái", "Học lái", "Luật và biển báo", "Cài đặt", "Hướng dẫn phím", "Thoát"], false])
	await _click("start")
	await _click("begin")
	_check("no_question_without_a_trip", _shell.state, Shell.State.DRIVING)
	await _drive(8.0)
	_shell.pause()
	var then := _picture()
	await _click("main_menu")
	await _test._frames(2)
	_check("trip_offered_first", _texts(), ["Tiếp tục chuyến đi", "Chuyến mới", "Học lái", "Luật và biển báo", "Cài đặt", "Hướng dẫn phím", "Thoát"])
	print("[MENU] dòng chuyến đi: ", _shell.main_menu._trip_line.text)
	_check("trip_line", _shell.main_menu._trip_line.text.begins_with("Hà Nội - Hải Phòng, chặng 1, đã đi 0,1\u00a0km, lưu lúc "), true)
	_check("continue_has_focus", _shell.main_menu._continue.has_focus(), true)

	await _click("continue")
	_check("opens_paused", [_shell.state, _shell.screens[-1] is Shell.PauseMenu], [Shell.State.PAUSED, true])
	_same("continue_by_mouse", then)
	await _test._frames(10)
	_check("still_paused", _test.get_tree().paused, true)
	_same("car_waits_for_player", then)
	_check("trip_clock_waits_too", _shell.world.seconds, then.seconds)
	await _click("resume")
	await _drive(1.0)
	_check("drives_on", _shell.world.car.position.distance_to(then.at.origin) > 5.0, true)

	# Chuyến mới phải hỏi lại; Esc và nút Quay lại đều giữ chuyến cũ.
	_shell.pause()
	_shell.act("main_menu")
	await _click("start")
	_check("new_trip_opens_routes_first", _shell.screens[-1] is Shell.RouteMenu, true)
	await _click("begin")
	_check("new_trip_asks", [_shell.state, _shell.screens[-1] is Shell.ConfirmBox], [Shell.State.MENU, true])
	_check("safe_answer_has_focus", _button("back").has_focus(), true)
	await _test._press_escape()
	_check("escape_goes_back_to_routes", _shell.screens[-1] is Shell.RouteMenu, true)
	await _test._press_escape()
	_check("escape_keeps_trip", [_shell.screens.size(), _button("continue").visible, FileAccess.file_exists(FILE)], [1, true, true])
	await _click("start")
	await _click("begin")
	await _test._press(KEY_ENTER)
	_check("enter_goes_back", [_shell.screens.size(), FileAccess.file_exists(FILE)], [2, true])
	await _click("back")
	# Tay cầm: xuống một nút, A mở màn hình chọn tuyến, A bắt đầu, lên nút trên của hộp hỏi, A đồng ý.
	_button("continue").grab_focus()
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	_check("pad_opens_routes", _shell.screens[-1] is Shell.RouteMenu, true)
	await _pad(JOY_BUTTON_A)
	_check("pad_opens_question", _shell.screens[-1] is Shell.ConfirmBox, true)
	await _pad(JOY_BUTTON_DPAD_UP)
	await _pad(JOY_BUTTON_A)
	_check("pad_starts_new_trip", [_shell.state, _shell.trips.distance < 1.0, _shell.world.car.state.selector], [Shell.State.DRIVING, true, "P"])
	_check("old_trip_deleted", [FileAccess.file_exists(FILE), FileAccess.file_exists(BACKUP)], [false, false])

	# Đóng cửa sổ: Godot gửi đúng thông báo này cho mọi node rồi mới thoát.
	await _drive(6.0)
	then = _picture()
	_test.get_tree().root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	# Bỏ theo dõi trước khi dời xe đi, kẻo bị coi là người chơi về điểm đầu.
	_shell.trips.state = _shell.trips.State.IDLE
	_shell.world.restart()
	_shell.trips.look()
	_check("closing_window_saves", _shell.trips.resume(), true)
	_same("closed_window", then)

	# Bàn phím: Enter ở nút Tiếp tục.
	_shell.pause()
	_shell.act("main_menu")
	await _test._press(KEY_ENTER)
	_check("enter_continues", _shell.state, Shell.State.PAUSED)
	_same("continue_by_key", then)
	await _pad(JOY_BUTTON_A)
	_check("pad_resumes", _shell.state, Shell.State.DRIVING)
	await _drive(2.0)
	_shell.pause()
	var file := FileAccess.open(EXPECTED, FileAccess.WRITE)
	file.store_var(_picture())
	file.close()
	_test._quitting = true
	await _click("quit")


func back() -> void:
	var then: Dictionary = FileAccess.open(EXPECTED, FileAccess.READ).get_var()
	_check("offered_after_quit", _button("continue").visible, true)
	await _click("continue")
	_same("after_quit", then)
	await _click("resume")
	await _drive(1.0)
	_check("drives_on_after_quit", _shell.state, Shell.State.DRIVING)
	# Về điểm đầu giữa chuyến là bắt đầu chuyến khác.
	_shell.pause()
	_shell.act("restart")
	_check("restart_forgets_trip", [FileAccess.file_exists(FILE), _shell.trips.distance], [false, 0.0])
	await _drive(5.0)
	_shell.trips.save()
	_shell.pause()
	_shell.act("main_menu")

	# File chính hỏng: vẫn tiếp tục được bằng bản dự phòng.
	_store(FILE, "{\"kind\": \"carsml-trip\", \"ver")
	_test.remove_child(_shell)
	_shell.free()
	_test.get_tree().paused = false
	await _test._open_shell()
	_shell = _test._shell
	_check("backup_offered", [_button("continue").visible, "dự phòng: chuyến đi" in _shell.main_menu._notice.text], [true, true])
	# Hỏng cả hai: có câu báo, chuyến mới chạy được, file hỏng còn đó.
	_store(FILE, "")
	_store(BACKUP, "hỏng")
	_test.remove_child(_shell)
	_shell.free()
	_test.get_tree().paused = false
	await _test._open_shell()
	_shell = _test._shell
	_check("broken_is_told", [_texts()[0], _shell.main_menu._notice.visible, _shell.main_menu._notice.text.begins_with("File chuyến đi hỏng")], ["Bắt đầu lái", true, true])
	await _click("start")
	await _click("begin")
	await _drive(1.0)
	_check("new_trip_drives", [_shell.state, _shell.trips.state], [Shell.State.DRIVING, _shell.trips.State.DRIVING])
	_check("broken_files_kept", Array(DirAccess.get_files_at("user://saves")).filter(func(f: String) -> bool: return "broken" in f).size(), 3)
	_shell.pause()
	_shell.act("main_menu")
	_check("notice_gone_after_a_new_trip", _shell.main_menu._notice.visible, false)


## Lái bằng tài xế máy, rồi trả tay lái cho bàn phím.
## Tài xế máy ở đây lái thẳng từ ô đỗ ra phố mà không nhìn hai bên, dễ quệt vào xe máy đi sát lề. Bài này thử việc lưu chuyến nên chỉ để ô tô.
func _without_bikes(world: Node3D) -> void:
	if world.traffic.bikes != 0:
		world.traffic.bikes = 0
		world.traffic.restart()


func _drive(seconds: float) -> void:
	var world: Node3D = _shell.world
	_without_bikes(world)
	world.car.driver = Autopilot.new(world.path, world.traffic)
	await _test._frames(roundi(seconds * 60))
	world.car.driver = world.keyboard


func _picture() -> Dictionary:
	var car: Node3D = _shell.world.car
	return {"at": car.transform, "kmh": car.state.speed_kmh, "gear": [car.state.selector, car.state.gear, car.state.engine], "km": _shell.trips.distance, "seconds": _shell.world.seconds}


func _same(what: String, then: Dictionary) -> void:
	var now := _picture()
	print("[MENU] %s: lệch %.3f mm, %.2f và %.2f km/h, số %s" % [what, now.at.origin.distance_to(then.at.origin) * 1000.0, now.kmh, then.kmh, now.gear])
	_check(what + "_same_place", now.at.origin.distance_to(then.at.origin) < 0.01 and now.at.basis.is_equal_approx(then.at.basis), true)
	_check(what + "_same_speed", absf(now.kmh - then.kmh) < 0.01 and absf(now.km - then.km) < 0.01, true)
	_check(what + "_same_gear", now.gear, then.gear)


## Màn hình vừa mở cần một khung hình để xếp chỗ các nút, bấm sớm hơn thì trúng nút khác.
func _click(action: String) -> void:
	await _test._frames(2)
	Click.on(_button(action))
	await _test._frames(1)


## Nút của màn hình trên cùng theo việc nó làm.
func _button(action: String) -> Button:
	for b: Button in _shell.screens[-1].find_children("*", "Button", true, false):
		if b.get("action") == action:
			return b
	return null


func _texts() -> Array:
	return _shell.main_menu.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.get("action") != null and b.is_visible_in_tree()).map(func(b: Button) -> String: return b.text)


func _pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		_test.get_viewport().push_input(e)
	await _test._frames(2)


func _store(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _check(what: String, actual: Variant, expected: Variant) -> void:
	_test._check(what, actual, expected)


## Chuyến lưu trên cao tốc mẫu (mạng đường cũ) khi game đã mặc định mở tuyến khác: menu mở đúng mạng của chuyến, tiếp tục đúng chỗ;
## chọn chuyến mới thì về tuyến mặc định; và ngược lại, chuyến trên tuyến mặc định mở lại ở tuyến mặc định.
static func save_on_old_road(test: Node) -> Dictionary:
	var world: Node3D = load("res://main.tscn").instantiate()
	world.road = OLD_ROAD
	test.add_child(world)
	var trips: Node = Shell.TripSave.new()
	test.add_child(trips)
	trips.setup(world)
	trips.begin()
	world.car.driver = Autopilot.new(world.path, world.traffic)
	await test._frames(8 * 60)
	trips.save()
	var then := {"at": world.car.transform, "kmh": world.car.state.speed_kmh, "gear": [world.car.state.selector, world.car.state.gear, world.car.state.engine], "km": trips.distance, "seconds": world.seconds}
	trips.free()
	world.free()
	await test._frames(2)
	return then


func roads(then: Dictionary) -> void:
	_check("opens_the_road_of_the_trip", [_shell.world.road, _button("continue").visible], [OLD_ROAD, true])
	_check("old_trip_line", _shell.main_menu._trip_line.text.begins_with("Cao tốc mẫu, đã đi 0,"), true)
	await _click("continue")
	_check("old_trip_continues", [_shell.state, _shell.trips.broken], [Shell.State.PAUSED, false])
	_same("old_road", then)
	await _click("resume")
	await _drive(2.0)
	_check("old_trip_drives_on", _shell.world.car.position.distance_to(then.at.origin) > 10.0, true)
	_shell.pause()
	_shell.act("main_menu")
	_check("still_on_the_old_road", [_shell.world.road, _button("continue").visible], [OLD_ROAD, true])

	# Chuyến mới ở tuyến mặc định: chọn tuyến, hỏi lại, đồng ý thì dựng tuyến đó rồi vào lái luôn.
	await _click("start")
	var menu: Node = _shell.screens[-1]
	for i in menu.cards.size():
		if menu.cards[i].road == _shell.world.ROAD:
			var card: Button = menu.find_child("route_%d" % i, true, false)
			card.button_pressed = true
			card.pressed.emit()
	await _click("begin")
	await _click("new_trip")
	for i in 600:
		if _shell.state == Shell.State.DRIVING and not _shell._cover:
			break
		await _test._frames(1)
	_check("new_trip_opens_the_home_road", [_shell.world.road, _shell.world.error, _shell.state], [_shell.world.ROAD, "", Shell.State.DRIVING])
	_check("old_trip_is_gone", [FileAccess.file_exists(FILE), _shell.trips.distance], [false, 0.0])
	_check("player_camera_is_back", _shell.get_viewport().get_camera_3d(), _shell.world.camera)
	var world: Node3D = _shell.world
	_without_bikes(world)
	world.car.driver = load("res://dev/route_pilot.gd").new(world.path)
	await _test._frames(20 * 60)
	world.car.driver = world.keyboard
	_shell.pause()
	then = _picture()
	_shell.act("main_menu")
	_check("new_trip_is_saved", _button("continue").visible, true)

	# Mở lại game: chuyến này thuộc tuyến mặc định.
	_test.remove_child(_shell)
	_shell.free()
	_test.get_tree().paused = false
	await _test._open_shell()
	_shell = _test._shell
	_check("home_trip_opens_the_home_road", [_shell.world.road, _button("continue").visible], [_shell.world.ROAD, true])
	await _click("continue")
	_same("home_road", then)
