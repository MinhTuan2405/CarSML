extends RefCounted
## Bảo vệ: V02-05 (gán lại phím); V01-08.
## Bài `--menu-test controls`: màn hình "Điều khiển" bấm bằng chuột, phím và tay cầm giả, trong game mở bằng ui/shell.gd.
## `t` là menu_test.gd, cho mượn `_check`, `_frames`, `_press`.

const Shell := preload("res://ui/shell.gd")
const Click := preload("res://dev/click.gd")
const Bindings := preload("res://input/bindings.gd")
const Gamepad := preload("res://input/gamepad.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const Profiles := preload("res://input/wheel_profiles.gd")
const SCREEN := Shell.ControlsMenu

var t: Node
var shell: Node


func _init(test: Node, opened: Node) -> void:
	t = test
	shell = opened


func run() -> void:
	shell.act("settings")
	await t._frames(1)
	Click.on(shell.screens[-1].find_child("controls", true, false))
	await t._frames(2)
	t._check("opens_from_settings", shell.screens[-1] is SCREEN, true)
	_check_rows()
	await _check_every_cell()
	await _check_reserved_and_cancel()
	await _check_swap()
	await _check_pad_cells()
	await _check_reset()
	await _check_pad_settings()
	await _check_drives_with_new_key()
	await _check_pad_in_menus()
	await _check_wheel_in_menus()
	_check_files()


func _screen() -> SCREEN:
	return shell.screens[-1]


func _cell(action: String, pad := false) -> Button:
	return _screen().find_child("%s_%s" % [action, "pad" if pad else "keys"], true, false)


func _message() -> String:
	return _screen()._message.text


func _pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await t._frames(2)


func _push(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)
	await t._frames(2)


## Bấm vào ô rồi nhấn phím.
func _bind_key(action: String, code: Key) -> void:
	Click.on(_cell(action))
	await t._frames(1)
	await t._press(code)


func _answer(button: String) -> void:
	Click.on(_screen()._dialog.find_child(button, true, false))
	await t._frames(2)


func _check_rows() -> void:
	var missing := []
	var unnamed := []
	for action in KeyGuide.actions():
		if _cell(action) == null or _cell(action, true) == null or _screen().find_child("reset_" + action, true, false) == null:
			missing.append(action)
		if KeyGuide.title_of(action) == action:
			unnamed.append(action)
	t._check("every_action_has_a_row", [missing, unnamed], [[], []])
	t._check("cells_show_bindings", [_cell("throttle").text, _cell("throttle", true).text, _cell("hazard", true).text], ["W • ↑", "RT", "chưa gán"])
	t._check("system_keys_are_marked", [_cell("pause").text, _cell("pause").disabled, _cell("pause", true).text, _cell("pause", true).disabled], ["Esc (khóa)", true, "Start (khóa)", true])


## Ô nào cũng bấm được: vào trạng thái chờ, Esc thì thôi, không đóng màn hình và không đổi gì.
func _check_every_cell() -> void:
	var dead := []
	var revision := Bindings.revision
	for action in KeyGuide.actions():
		for pad: bool in [false, true]:
			var cell := _cell(action, pad)
			if cell.disabled:
				continue
			Click.on(cell)
			await t._frames(1)
			var waits: bool = _screen().listening.get("cell") == cell and cell.text == "Nhấn…"
			await t._press(KEY_ESCAPE)
			if not waits or not _screen().listening.is_empty() or cell.text == "Nhấn…":
				dead.append(cell.name)
	t._check("every_cell_listens_and_esc_cancels", dead, [])
	t._check("cancel_changes_nothing", [Bindings.revision, shell.screens[-1] is SCREEN], [revision, true])


func _check_reserved_and_cancel() -> void:
	var fullscreen: bool = Settings.value("fullscreen")
	await _bind_key("horn", KEY_F11)
	t._check("f11_is_refused", [_message().contains("F11"), _screen().listening.is_empty(), Bindings.owner_of(KEY_F11), Settings.value("fullscreen")], [true, false, "", fullscreen])
	# Bấm chuột sang ô khác thì ô cũ thôi chờ.
	Click.on(_cell("flash"))
	await t._frames(1)
	t._check("clicking_another_cell_moves_on", [_screen().listening.action, _cell("horn").text], ["flash", "B"])
	await t._press(KEY_ESCAPE)


func _check_swap() -> void:
	await _bind_key("horn", KEY_J)
	t._check("free_key_is_taken_at_once", [Bindings.codes("horn", false), _cell("horn").text, _screen()._dialog == null], [[KEY_J], "J", true])
	await _bind_key("horn", KEY_K)
	var question: Label = _screen()._dialog.find_children("*", "Label", true, false)[0] if _screen()._dialog else Label.new()
	t._check("clash_is_asked", [question.text.contains("K đang dùng cho “Bật, tắt pha”"), Bindings.codes("horn", false)], [true, [KEY_J]])
	await _answer("cancel")
	t._check("cancel_keeps_both", [Bindings.codes("horn", false), Bindings.codes("high_beam", false)], [[KEY_J], [KEY_K]])
	await _bind_key("horn", KEY_K)
	await t._press(KEY_ESCAPE)
	t._check("esc_closes_only_the_question", [_screen()._dialog == null, shell.screens[-1] is SCREEN, Bindings.codes("horn", false)], [true, true, [KEY_J]])
	await _bind_key("horn", KEY_K)
	await _answer("confirm")
	t._check("swap", [Bindings.codes("horn", false), Bindings.codes("high_beam", false), _cell("high_beam").text], [[KEY_K], [KEY_J], "J"])
	# Phím phụ: đổi phím chính thì mũi tên vẫn còn; lấy mũi tên thì hành động kia nhận phím cũ vào chỗ đó.
	await _bind_key("throttle", KEY_I)
	t._check("second_key_stays", Bindings.codes("throttle", false), [KEY_I, KEY_UP])
	await _bind_key("throttle", KEY_UP)
	t._check("own_second_key_becomes_first", Bindings.codes("throttle", false), [KEY_UP, KEY_I])
	await _bind_key("wiper", KEY_DOWN)
	await _answer("confirm")
	t._check("swap_second_key", [Bindings.codes("wiper", false), Bindings.codes("brake", false)], [[KEY_DOWN], [KEY_S, KEY_V]])


func _check_pad_cells() -> void:
	Click.on(_cell("hazard", true))
	await t._frames(1)
	await t._press(KEY_M)
	t._check("pad_cell_ignores_keys", [_screen().listening.is_empty(), Bindings.owner_of(KEY_M)], [false, ""])
	await _push(JOY_AXIS_RIGHT_Y, 0.4)
	t._check("small_push_is_not_a_choice", _screen().listening.is_empty(), false)
	await _push(JOY_AXIS_RIGHT_Y, -0.9)
	t._check("stick_can_be_bound", [Bindings.codes("hazard", true), _cell("hazard", true).text], [["a3-"], "Cần phải ↑"])
	await _push(JOY_AXIS_RIGHT_Y, 0.0)
	Click.on(_cell("hazard", true))
	await t._frames(1)
	await _pad(JOY_BUTTON_A)
	t._check("pad_clash_is_asked", _screen()._dialog != null, true)
	await _answer("confirm")
	t._check("pad_swap", [Bindings.codes("hazard", true), Bindings.codes("handbrake", true)], [["b0"], ["a3-"]])
	Click.on(_cell("hazard", true))
	await t._frames(1)
	await _pad(JOY_BUTTON_START)
	t._check("start_cancels", [_screen().listening.is_empty(), shell.screens[-1] is SCREEN, Bindings.codes("hazard", true)], [true, true, ["b0"]])


func _check_reset() -> void:
	Click.on(_screen().find_child("reset_throttle", true, false))
	await t._frames(2)
	t._check("reset_one_row", [Bindings.is_default("throttle"), Bindings.is_default("horn"), _screen().find_child("reset_throttle", true, false).disabled], [true, false, true])
	# B của còi còn trống, nhưng K mặc định của pha đang nằm ở còi: phải hỏi.
	Click.on(_screen().find_child("reset_high_beam", true, false))
	await t._frames(2)
	t._check("reset_asks_when_key_is_taken", _screen()._dialog != null, true)
	await _answer("confirm")
	t._check("reset_swaps_back", [Bindings.codes("high_beam", false), Bindings.codes("horn", false)], [[KEY_K], [KEY_J]])
	Settings.set_value("pad_steer_curve", 2.5)
	Click.on(_screen().find_child("reset_all", true, false))
	await t._frames(2)
	await _answer("confirm")
	t._check("reset_all", [KeyGuide.actions().filter(func(a: String) -> bool: return not Bindings.is_default(a)), Settings.value("pad_steer_curve")], [[] as Array[String], 1.7])


func _check_pad_settings() -> void:
	for key: String in ["pad_dead_zone", "pad_steer_curve", "pad_rumble"]:
		var before: Variant = Settings.value(key)
		var control: Control = _screen().find_child(key, true, false)
		Click.on(control, Vector2(0.9, 0.5) if control is HSlider else Vector2(0.5, 0.5))
		await t._frames(2)
		t._check("%s_control_works" % key, Settings.value(key) != before, true)
		Settings.set_value(key, before)


## Gán ga sang I trong màn hình, vào lái: I chạy được, W không còn tác dụng; bảng phím và HUD ghi I.
func _check_drives_with_new_key() -> void:
	await _bind_key("throttle", KEY_I)
	shell.act("back")
	shell.act("back")
	shell.act("new_trip")
	await t._frames(3)
	var car: Node3D = shell.world.car
	# Đạp ga thẳng từ ô đỗ ra phố, nên đường phải trống.
	shell.world.traffic.amount = 0
	shell.world.traffic.restart()
	await _hold(KEY_W, 90)
	t._check("old_key_does_nothing", [car.state.selector, absf(car.state.speed_kmh) < 0.1], ["P", true])
	await _hold(KEY_I, 180)
	t._check("new_key_drives", [car.state.selector, car.state.speed_kmh > 10.0], ["D", true])
	t._check("hud_shows_new_key", shell.world.hud.keys.text().begins_with("I S: Ga, phanh"), true)
	shell.world.key_guide.open()
	var shown := []
	for l: Label in shell.world.key_guide.find_children("*", "Label", true, false):
		shown.append(l.text)
	shell.world.key_guide.close()
	t._check("guide_shows_new_key", ["I" in shown, "W" in shown], [true, false])


func _hold(code: Key, count: int) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await t._frames(count if down else 2)


## Chỉ dùng tay cầm: Start dừng, D-pad chọn, A nhấn, B quay lại; nút giữ từ menu không lọt xuống xe; rút thì dừng và báo.
func _check_pad_in_menus() -> void:
	await _pad(JOY_BUTTON_START)
	t._check("start_pauses", [shell.state == Shell.State.PAUSED, t.get_tree().paused], [true, true])
	for i in 3:
		await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	t._check("dpad_and_a_open_settings", shell.screens[-1] is Shell.SettingsMenu, true)
	await _pad(JOY_BUTTON_B)
	t._check("b_goes_back", [shell.screens[-1] is Shell.PauseMenu, shell.screens.size()], [true, 1])
	shell.act("controls")
	await t._frames(2)
	await _pad(JOY_BUTTON_A)
	t._check("a_opens_a_cell", _screen().listening.is_empty(), false)
	await _pad(JOY_BUTTON_B)
	t._check("b_cancels_a_key_cell", [_screen().listening.is_empty(), shell.screens[-1] is SCREEN], [true, true])
	shell.act("back")
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	Input.parse_input_event(a)
	await t._frames(3)
	shell.act("resume")
	await t._frames(3)
	t._check("button_held_in_menu_is_ignored", [shell.state == Shell.State.DRIVING, shell.world.keyboard.pad.button("handbrake")], [true, false])
	await _pad(JOY_BUTTON_A)
	a = a.duplicate()
	Input.parse_input_event(a)
	await t._frames(3)
	t._check("pressed_again_it_works", shell.world.keyboard.pad.button("handbrake"), true)
	Input.joy_connection_changed.emit(0, false)
	await t._frames(3)
	var note: Label = shell.screens[-1].find_child("note", true, false) if not shell.screens.is_empty() else null
	t._check("unplug_pauses_and_explains", [shell.state == Shell.State.PAUSED, note != null and note.text.begins_with("Tay cầm đã bị rút"), Gamepad.in_use], [true, true, false])


## V06-04: màn hình cân chỉnh mở và đóng từ Điều khiển; trục và nút số của vô lăng đã cân chỉnh không bấm hộ menu, không gán được; rút thì
## dừng và báo.
func _check_wheel_in_menus() -> void:
	if shell.state != Shell.State.PAUSED:
		shell.pause()
	shell.act("controls")
	await t._frames(2)
	Click.on(_screen().find_child("wheel", true, false))
	await t._frames(2)
	t._check("wheel_screen_opens", shell.screens[-1] is Shell.WheelMenu, true)
	Click.on(shell.screens[-1].find_child("back", true, false))
	await t._frames(2)
	t._check("wheel_screen_goes_back", shell.screens[-1] is SCREEN, true)
	Profiles.fake[0] = ["Vô lăng giả", "03000000aa"]
	Input.joy_connection_changed.emit(0, true)
	Profiles.give(0, "steer", {"axis": JOY_AXIS_LEFT_X, "left": -1.0, "right": 1.0})
	Profiles.give_gear(0, "1", JOY_BUTTON_A)
	_screen().focus_first()
	var focus: Control = shell.get_viewport().gui_get_focus_owner()
	await _push(JOY_AXIS_LEFT_X, 0.9)
	await _pad(JOY_BUTTON_A)
	t._check("wheel_does_not_walk_the_menu", [shell.get_viewport().gui_get_focus_owner() == focus, _screen().listening.is_empty()], [true, true])
	var before := Bindings.codes("hazard", true)
	Click.on(_cell("hazard", true))
	await t._frames(1)
	await _push(JOY_AXIS_LEFT_X, -0.9)
	await _pad(JOY_BUTTON_A)
	t._check("wheel_axis_and_gear_cannot_be_bound", [_screen().listening.is_empty(), Bindings.codes("hazard", true)], [false, before])
	await _pad(40 as JoyButton)
	t._check("high_wheel_button_can_be_bound", [Bindings.codes("hazard", true), _cell("hazard", true).text], [["b40"], "Nút 41"])
	Bindings.reset("hazard")
	await _push(JOY_AXIS_LEFT_X, 0.0)
	shell.act("back")
	shell.act("resume")
	await t._frames(3)
	Profiles.fake.clear()
	Input.joy_connection_changed.emit(0, false)
	await t._frames(3)
	var note: Label = shell.screens[-1].find_child("note", true, false) if not shell.screens.is_empty() else null
	t._check("unplugged_wheel_pauses_and_explains", [shell.state == Shell.State.PAUSED, note.text if note else ""], [true, "Vô lăng giả đã bị rút. Cắm lại, hoặc lái tiếp bằng bàn phím."])


## File hỏng bỏ cả file, dòng hỏng bỏ từng dòng, trùng phím thì về mặc định.
func _check_files() -> void:
	Bindings.load_file()
	t._check("saved_and_read_again", Bindings.codes("throttle", false), [KEY_I, KEY_UP])
	# Không có bản dự phòng; có thì xem damaged_test.gd.
	DirAccess.remove_absolute("user://controls.backup.json")
	for text: String in ["", "{", "[]", "null", "{\"values\": 5}", "\u0001"]:
		t._write_settings(text, Bindings.FILE)
		Bindings.load_file()
		t._check("broken_controls_%s" % text.c_escape(), _changed(), [])
	t._write_settings(JSON.stringify({"version": 1, "values": {
		"horn": {"keys": [KEY_J], "pad": ["b128"]}, "bay_len": {"keys": [KEY_M]}, "pause": {"keys": [KEY_M]}, "flash": 5,
		"wiper": {"keys": ["M"]}, "hazard": {"keys": [KEY_F11]}, "wipe_once": {"keys": [1.5]}, "clutch": {"keys": [KEY_W]},
		"brake": {"keys": [KEY_M, KEY_M]}, "turn_left": {"pad": ["a2x"]}, "handbrake": {"pad": ["a3-"]},
	}}), Bindings.FILE)
	Bindings.load_file()
	t._check("bad_lines_are_skipped_one_by_one", [_changed(), Bindings.codes("horn", false), Bindings.codes("horn", true), Bindings.codes("handbrake", true)], [["handbrake", "horn"], [KEY_J], ["b7"], ["a3-"]])
	Bindings.start(PackedStringArray(["--reset-settings"]))
	Bindings.load_file()
	t._check("reset_flag_clears_bindings", _changed(), [])


func _changed() -> Array:
	var out := Array(KeyGuide.actions().filter(func(a: String) -> bool: return not Bindings.is_default(a)), TYPE_NIL, "", null)
	out.sort()
	return out
