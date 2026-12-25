extends "res://dev/test_steps.gd"
## Bảo vệ: V06-04 "kiểm tra bằng thiết bị giả lập".
## Vô lăng 900 độ, bàn đạp là thiết bị USB riêng (trục nghỉ ở -1, phanh là trục đảo), cần chữ H 6 số và lùi, tất cả bằng sự kiện giả.
## Chưa nói gì về thiết bị thật nào.
## wheel        xe số sàn, không hỗ trợ: lái HẾT tuyến mẫu bằng vô lăng, ba bàn đạp và cần chữ H; đề-pa, lên ít nhất tới số 3
## wheel_parts  cân chỉnh trên màn hình, bỏ dở, lưu, trùng tên, góc vô lăng, nghiến số, xe tự động, rút giữa chừng

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const ManualPilot := preload("res://dev/manual_pilot.gd")
const Keyboard := preload("res://player/keyboard.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const Profiles := preload("res://input/wheel_profiles.gd")
const WheelMenu := preload("res://ui/wheel_menu.gd")
const Click := preload("res://dev/click.gd")

const FIELD := Vector3(0, 400, 0)
const WHEEL := 4
const PEDALS := 5
const SHIFTER := 6
const TWIN := 7
const TIME_LIMIT := 200.0
const HALF_WIDTH := 1.879 / 2
## Trục của ba bàn đạp trên thiết bị giả: [trục, số đọc khi nhả, khi đạp hết].
const AXES := {"clutch": [0, -1.0, 1.0], "brake": [1, 1.0, -1.0], "throttle": [2, -1.0, 1.0]}
const GEAR_BUTTONS := {"R": 14, "1": 8, "2": 9, "3": 10, "4": 11, "5": 12, "6": 13}
const START := JOY_BUTTON_RIGHT_SHOULDER

var _main: Node3D
var _car: Node3D
var _menu: WheelMenu
var _gear := ""


func _ready() -> void:
	# Menu thiết kế cho cỡ này; cửa sổ mặc định khi thử nhỏ hơn nên nút nằm ngoài, bấm không tới.
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	get_window().content_scale_size = Settings.UI_SIZE
	DirAccess.remove_absolute(Profiles.FILE)
	Profiles.start(PackedStringArray())
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_car = _main.car
	await frames(3)
	_plug(WHEEL, "Vô lăng giả", "03000000aa")
	_plug(PEDALS, "Bàn đạp giả", "03000000bb")
	_plug(SHIFTER, "Cần số giả", "03000000cc")
	await frames(2)
	if OS.get_cmdline_user_args().has("wheel"):
		await _drive_whole_route()
	else:
		_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
		_main.set_process(false)
		add_flat_ground(FIELD)
		_car.reset(Transform3D(Basis(), FIELD))
		await _check_calibration()
		await _check_abandoned()
		_check_broken_file()
		_check_shapes()
		await _check_angle()
		await _check_lever()
		await _check_unplug()
		await _check_twins()
	Profiles.fake.clear()
	finish()


# --- Thiết bị giả

func _plug(device: int, title: String, guid: String) -> void:
	Profiles.fake[device] = [title, guid]
	Input.joy_connection_changed.emit(device, true)


func _unplug(device: int) -> void:
	Profiles.fake.erase(device)
	Input.joy_connection_changed.emit(device, false)


func _axis(device: int, which: int, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = device
	e.axis = which as JoyAxis
	e.axis_value = value
	Input.parse_input_event(e)


func _button(device: int, which: int, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = device
	e.button_index = which as JoyButton
	e.pressed = down
	Input.parse_input_event(e)


func _sweep(device: int, which: int, from: float, to: float) -> void:
	for i in 21:
		_axis(device, which, lerpf(from, to, i / 20.0))
		await frames(1)


## Xoay vô lăng 900 độ tới góc này, độ, dương là phải.
func _turn(degrees: float) -> void:
	_axis(WHEEL, 0, degrees / 450.0)


## Đạp bàn đạp để xe nhận đúng `value`, tính ngược vùng chết.
func _press(pedal: String, value: float) -> void:
	var a: Array = AXES[pedal]
	var dead: float = Profiles.TUNING.pedal.dead_start[2]
	var travel := 0.0 if value <= 0.0 else dead + value * (1.0 - dead - float(Profiles.TUNING.pedal.dead_end[2]))
	_axis(PEDALS, a[0], lerpf(a[1], a[2], travel))


## Gạt cần chữ H; "" là về giữa.
func _shift(gear: String) -> void:
	if _gear != "":
		_button(SHIFTER, GEAR_BUTTONS[_gear], false)
	_gear = gear
	if gear != "":
		_button(SHIFTER, GEAR_BUTTONS[gear], true)


func _give_everything() -> void:
	Profiles.give(WHEEL, "steer", {"axis": 0, "left": -1.0, "right": 1.0})
	for pedal: String in AXES:
		var a: Array = AXES[pedal]
		Profiles.give(PEDALS, pedal, {"axis": a[0], "rest": a[1], "full": a[2]})
		_press(pedal, 0.0)
	for gear: String in GEAR_BUTTONS:
		Profiles.give_gear(SHIFTER, gear, GEAR_BUTTONS[gear])


# --- Lái hết tuyến

func _drive_whole_route() -> void:
	_give_everything()
	_car.use_vehicle("sedan_d_mt")
	_car.set_aids({})
	_main.keyboard.release()
	await frames(2)
	var pilot := ManualPilot.new(Autopilot.new(_main.path, _main.traffic))
	var most: float = rad_to_deg(_car.state.steering_wheel_max)
	var off_road := 0
	var stalls := 0
	var time := 0.0
	var top_gear := 0
	var was := ""
	while not _main.has_arrived and time < TIME_LIMIT:
		var c := pilot.drive(_car, 1.0 / 60.0)
		_turn(clampf(c.steer * most, -450.0, 450.0))
		for pedal: String in AXES:
			_press(pedal, c[pedal])
		if c.gear != "" and c.gear != _gear:
			_shift(c.gear)
		_button(WHEEL, START, c.get("start", false))
		await frames(1)
		time += 1.0 / 60.0
		top_gear = maxi(top_gear, _car.state.gear)
		stalls += int(_car.state.engine == "stalled" and was != "stalled")
		was = _car.state.engine
		var x := absf(_main.place.y)
		if _car.state.wheels_on_ground < 4 or x + HALF_WIDTH > _main.path.rail or x - HALF_WIDTH < _main.path.median:
			off_road += 1
	print("[DRIVE] vô lăng giả: %.1f s, số cao nhất %d, nghiến số %d lần, chết máy %d lần" % [time, top_gear, _car.state.grinds, stalls])
	check("reaches_finish", _main.has_arrived, true)
	check("stays_on_road", off_road, 0)
	check("lever_reaches_third_or_higher", top_gear >= 3, true)
	check("clean_shifts", [_car.state.grinds, stalls], [0, 0])


# --- Cân chỉnh

func _open_menu() -> void:
	_menu = WheelMenu.new()
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	layer.add_child(_menu)
	await frames(2)


func _close_menu() -> void:
	_menu.get_parent().free()
	_menu = null


func _click(what: String) -> void:
	Click.on(_menu.find_child(what, true, false))
	await frames(2)


func _calibrate_steer(device: int, left: float) -> void:
	await _click("calibrate_steer")
	await _sweep(device, 0, 0.0, left)
	# Người chơi buông tay để bấm chuột, vô lăng tự về giữa: vẫn phải nhớ chỗ xa nhất.
	await _sweep(device, 0, left, 0.0)
	await _click("calibrate_steer")
	await _sweep(device, 0, 0.0, -left)
	await _click("calibrate_steer")
	_axis(device, 0, 0.0)
	await frames(2)


func _check_calibration() -> void:
	await _open_menu()
	await _click("calibrate_steer")
	_axis(WHEEL, 0, -0.1)
	await frames(2)
	check("small_turn_is_not_enough", _menu.find_child("calibrate_steer", true, false).disabled, true)
	_menu.cancel()
	await _calibrate_steer(WHEEL, -1.0)
	var steer: Dictionary = Profiles.entry_of(WHEEL).get("steer", {})
	check("steer_axis_and_ends", [steer.get("axis"), steer.get("left"), steer.get("right"), steer.get("range")], [0, -1.0, 1.0, 900.0])
	for pedal: String in AXES:
		var a: Array = AXES[pedal]
		await _click("calibrate_" + pedal)
		await _sweep(PEDALS, a[0], a[1], a[2])
		await seconds(1.0)
		check("%s_held_down_is_not_done" % pedal, _menu.capture != null, true)
		await _sweep(PEDALS, a[0], a[2], a[1])
		await seconds(0.6)
		var got: Dictionary = Profiles.entry_of(PEDALS).get(pedal, {})
		check("%s_axis_and_ends" % pedal, [got.get("axis"), got.get("rest"), got.get("full")], a)
	await _click("calibrate_clutch")
	var brake: Array = AXES.brake
	await _sweep(PEDALS, brake[0], brake[1], brake[2])
	await _sweep(PEDALS, brake[0], brake[2], brake[1])
	await seconds(0.6)
	check("same_pedal_twice_is_refused", [_menu._message.text.contains("Trục này đang là phanh"), Profiles.entry_of(PEDALS).clutch.axis], [true, 0])
	_menu.cancel()
	for gear: String in GEAR_BUTTONS:
		await _click("gear_" + gear)
		_button(SHIFTER, GEAR_BUTTONS[gear], true)
		await frames(2)
		_button(SHIFTER, GEAR_BUTTONS[gear], false)
		await frames(2)
	check("gears_found", Profiles.entry_of(SHIFTER).get("gears"), GEAR_BUTTONS)
	_turn(225.0)
	_press("throttle", 0.5)
	await frames(2)
	check("bars_show_live_values", [snappedf(_menu.find_child("bar_steer", true, false).value, 0.01), snappedf(_menu.find_child("bar_throttle", true, false).value, 0.01)], [0.5, 0.5])
	_turn(0.0)
	_press("throttle", 0.0)
	Click.on(_menu.find_child("throttle_curve", true, false), Vector2(0.9, 0.5))
	await frames(2)
	check("slider_is_kept", Profiles.entry_of(PEDALS).throttle.curve > 2.0, true)
	Profiles.tune("throttle", "curve", 1.0)
	check("says_what_is_not_supported", _menu.find_child("limits", true, false).text, "Chưa hỗ trợ phản hồi lực. Phần này mới thử bằng thiết bị giả lập, chưa thử thiết bị thật.")
	_close_menu()
	var before := Profiles._saved.duplicate(true)
	Profiles.load_file()
	check("saved_and_read_again", Profiles._saved == before, true)


## Bỏ dở ở bước nào cũng không để lại gì, trong bộ nhớ lẫn trong file.
func _check_abandoned() -> void:
	var before := FileAccess.get_file_as_string(Profiles.FILE)
	var kept := Profiles._saved.duplicate(true)
	for role: String in ["steer", "brake", "gear_3"]:
		await _open_menu()
		await _click(("calibrate_" if role != "gear_3" else "") + role)
		if role == "steer":
			await _sweep(PEDALS, 2, -1.0, 1.0)
			await _click("calibrate_steer")
			await _sweep(PEDALS, 2, 1.0, -1.0)
		elif role == "brake":
			await _sweep(PEDALS, 0, -1.0, 1.0)
		var busy: bool = _menu.capture != null
		_close_menu()
		await frames(2)
		check("%s_left_halfway_keeps_nothing" % role, [busy, FileAccess.get_file_as_string(Profiles.FILE) == before, Profiles._saved == kept], [true, true, true])
	_press("clutch", 0.0)


func _check_broken_file() -> void:
	var kept := Profiles._saved.duplicate(true)
	var good := {"axis": 1, "rest": -1.0, "full": 1.0}
	Settings.write_values(Profiles.FILE, {
		"a": 5, "b": {"steer": {"axis": 99, "left": -1.0, "right": 1.0}}, "c": {"steer": {"axis": 0, "left": 0.5, "right": 0.5}},
		"d": {"throttle": good.merged({"curve": 900.0, "dead_end": "x"}), "brake": {"axis": 1}, "gears": {"1": 3, "2": 3, "9": 4, "3": -1}},
	})
	Profiles.load_file()
	check("bad_parts_of_the_file_are_dropped", [Profiles._saved.keys(), Profiles._saved.get("d", {})], [["d"], {
		"throttle": {"axis": 1, "rest": -1.0, "full": 1.0, "dead_start": 0.04, "dead_end": 0.04, "curve": 1.0}, "gears": {"1": 3}, "name": "", "guid": "",
	}])
	Profiles._saved = kept
	Profiles.save()


func _check_shapes() -> void:
	var p := {"rest": 0.0, "full": -1.0, "dead_start": 0.1, "dead_end": 0.1, "curve": 2.0}
	check("pedal_dead_zones_and_curve", [-0.05, -0.1, -0.5, -0.9, -1.0, 1.0].map(func(v: float) -> float: return snappedf(Profiles.pedal_from(p, v), 0.001)), [0.0, 0.0, 0.25, 1.0, 1.0, 0.0])
	var s := {"left": 1.0, "right": -1.0, "range": 900.0, "dead": 10.0, "sensitivity": 1.0}
	check("inverted_wheel_with_dead_zone", [0.02, -1.0, 1.0].map(func(v: float) -> float: return snappedf(Profiles.angle_from(s, v), 0.01)), [0.0, 450.0, -450.0])


# --- Trong xe

func _cabin_angle() -> float:
	return -rad_to_deg(_car.state.steering_wheel)


## Vô lăng trong xe ở đúng góc của vô lăng thật, cả khi xe chạy nhanh: không có giới hạn theo tốc độ của phím.
func _check_angle() -> void:
	_main.keyboard.release()
	var wrong := []
	for degrees: float in [10.0, 90.0, 270.0, 450.0, -450.0, -123.0, 0.0]:
		_turn(degrees)
		await seconds(2.5)
		if absf(_cabin_angle() - degrees) > 0.5:
			wrong.append([degrees, _cabin_angle()])
	check("cabin_wheel_follows_the_real_one", wrong, [])
	_press("throttle", 1.0)
	await wait_for(func() -> bool: return _car.state.speed_kmh > 80.0, 30.0)
	_press("throttle", 0.0)
	var limit := Keyboard.steer_limit(_car.state.speed) * rad_to_deg(_car.state.steering_wheel_max)
	_turn(90.0)
	await seconds(0.5)
	check("no_speed_limit_on_the_wheel", [limit < 90.0, absf(_cabin_angle() - 90.0) < 0.5], [true, true])
	check("self_aligning_torque_pulls_back_to_the_left", _car.state.steering_torque > 0.1, true)
	_press("brake", 0.5)
	_turn(0.0)
	await seconds(0.2)
	check("pedal_goes_straight_to_the_car", snappedf(_main.keyboard.drive(_car, 0.0).brake, 0.001), 0.5)
	key(KEY_D, true)
	await seconds(1.0)
	check("keys_still_steer_with_a_wheel_plugged_in", _cabin_angle() > 5.0, true)
	key(KEY_D, false)
	_turn(-20.0)
	await seconds(1.0)
	check("wheel_takes_over_again", absf(_cabin_angle() + 20.0) < 0.5, true)
	_turn(0.0)
	_press("brake", 0.0)


func _check_lever() -> void:
	_shift("3")
	await frames(3)
	check("automatic_car_ignores_the_lever", [_main.hint.label.text, _car.state.gear > 0 or _car.state.selector == "D"], [KeyGuide.TEXT.lever_unused_auto, true])
	_shift("")
	_car.use_vehicle("sedan_d_mt")
	_car.set_aids({"auto_start": true})
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	await frames(5)
	_shift("1")
	await seconds(0.5)
	check("no_clutch_grinds_once_and_explains", [_car.state.gear, _car.state.grinds, _main.hint.label.text], [0, 1, "Giữ côn (bàn đạp côn) rồi mới vào được số 1"])
	_press("clutch", 1.0)
	await frames(4)
	check("clutch_lets_it_in", _car.state.gear, 1)
	_shift("")
	await frames(4)
	check("middle_is_neutral", _car.state.gear, 0)
	_shift("R")
	await frames(4)
	check("reverse", _car.state.gear, -1)
	_shift("")
	await frames(4)
	_press("clutch", 0.0)
	_car.use_vehicle("sedan_d")


## Rút khi đang chạy: buông hết, báo một câu, lái tiếp được bằng phím.
func _check_unplug() -> void:
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	var pad_lost := [0]
	_main.keyboard.pad.lost.connect(func() -> void: pad_lost[0] += 1)
	_button(WHEEL, JOY_BUTTON_LEFT_STICK, true)
	_press("throttle", 0.6)
	_turn(60.0)
	await seconds(3.0)
	check("before_unplug", [_cabin_angle() > 59.0, _car.state.speed_kmh > 10.0, _car.lights.state.horn], [true, true, true])
	_unplug(WHEEL)
	await seconds(1.0)
	check("wheel_gone", [absf(_cabin_angle()) < 0.5, _car.lights.state.horn, _main.hint.label.text, pad_lost[0]], [true, false, "Vô lăng giả đã bị rút. Lái tiếp bằng bàn phím", 0])
	_unplug(PEDALS)
	await frames(3)
	check("pedals_gone", _main.keyboard.drive(_car, 0.0).throttle, 0.0)
	key(KEY_W, true)
	key(KEY_A, true)
	await seconds(1.0)
	check("keys_drive_on", [_main.keyboard._throttle, _cabin_angle() < -5.0], [1.0, true])
	key(KEY_W, false)
	key(KEY_A, false)
	_plug(WHEEL, "Vô lăng giả", "03000000aa")
	_plug(PEDALS, "Bàn đạp giả", "03000000bb")
	await frames(2)
	_press("throttle", 0.0)
	_turn(45.0)
	await seconds(1.0)
	check("plugged_in_again_keeps_its_calibration", absf(_cabin_angle() - 45.0) < 0.5, true)
	_turn(0.0)


## Hai vô lăng cùng tên, cùng GUID, trục ngược nhau: mỗi cái giữ cân chỉnh riêng.
func _check_twins() -> void:
	_plug(TWIN, "Vô lăng giả", "03000000aa")
	await frames(2)
	check("twins_have_different_titles", [Profiles.title_of(WHEEL), Profiles.title_of(TWIN)], ["Vô lăng giả (1)", "Vô lăng giả (2)"])
	check("twin_is_not_calibrated_yet", [Profiles.owns(WHEEL), Profiles.owns(TWIN)], [true, false])
	await _open_menu()
	await _calibrate_steer(TWIN, 1.0)
	_close_menu()
	var twin: Dictionary = Profiles.entry_of(TWIN).get("steer", {})
	check("inverted_twin_is_found", [Profiles.holder("steer"), twin.get("left"), twin.get("right")], [TWIN, 1.0, -1.0])
	Profiles.load_file()
	_axis(TWIN, 0, -0.1)
	await seconds(1.0)
	check("twin_steers_after_reload", absf(_cabin_angle() - 45.0) < 0.5, true)
	_unplug(WHEEL)
	await seconds(0.3)
	check("other_twin_leaving_changes_nothing", absf(_cabin_angle() - 45.0) < 0.5, true)
