extends "res://dev/test_steps.gd"
## Bảo vệ: V02-05 "lái hết đoạn mẫu bằng tay cầm".
## Test tay cầm bằng sự kiện giả, không cần tay cầm thật. Chưa nói gì về thiết bị thật: thứ tự nút, độ trôi của cần, rung.
## gamepad        lái HẾT tuyến mẫu chỉ bằng cần và cò, có giao thông; giữa đường phanh chậm lại, đổi camera, bật xi nhan
## gamepad_parts  vùng chết, đường cong, giới hạn lái theo tốc độ, số sàn, rung, rút tay cầm, dòng phím ở HUD

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const Keyboard := preload("res://player/keyboard.gd")
const Gamepad := preload("res://input/gamepad.gd")
const Bindings := preload("res://input/bindings.gd")
const KeyGuide := preload("res://ui/key_guide.gd")

const FIELD := Vector3(0, 400, 0)
const PAD := 0
const TIME_LIMIT := 200.0
const HALF_WIDTH := 1.879 / 2
const HALF_LENGTH := 4.963 / 2

var _main: Node3D
var _car: Node3D
var _keys_seen := 0


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_car = _main.car
	await frames(3)
	if OS.get_cmdline_user_args().has("gamepad"):
		await _drive_whole_route()
	else:
		_check_shapes()
		_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
		await _check_rail_rumble()
		_main.set_process(false)
		add_flat_ground(FIELD)
		await _check_analog()
		await _check_steer_limit()
		await _check_abs_rumble()
		await _check_unplug()
		await _check_manual_car()
		await _check_hud()
	check("no_key_was_pressed", _keys_seen, 0)
	finish()


func _input(event: InputEvent) -> void:
	_keys_seen += int(event is InputEventKey)


func _axis(which: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = PAD
	e.axis = which
	e.axis_value = value
	Input.parse_input_event(e)


func _button(which: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = PAD
	e.button_index = which
	e.pressed = down
	Input.parse_input_event(e)


func _click(which: JoyButton) -> void:
	_button(which, true)
	await frames(2)
	_button(which, false)
	await frames(2)


## Đặt cần trái để xe nhận đúng góc lái `steer`, tính ngược vùng chết, đường cong và giới hạn theo tốc độ.
func _steer_to(steer: float) -> void:
	var push := clampf(absf(steer) / Keyboard.steer_limit(_car.state.speed), 0.0, 1.0)
	var zone: float = Settings.value("pad_dead_zone")
	var raw := 0.0 if push < 0.0001 else zone + (1.0 - zone) * pow(push, 1.0 / Settings.value("pad_steer_curve"))
	_axis(JOY_AXIS_LEFT_X, raw * signf(steer))


func _squeeze(which: JoyAxis, pedal: float) -> void:
	_axis(which, 0.0 if pedal <= 0.0 else Gamepad.TRIGGER_DEAD_ZONE + (1.0 - Gamepad.TRIGGER_DEAD_ZONE) * pedal)


func _drive_whole_route() -> void:
	var pilot := Autopilot.new(_main.path, _main.traffic)
	var off_road := 0
	var gap := INF
	var steers := {}
	var time := 0.0
	var slowed := INF
	var top := 0.0
	var did := {}
	while not _main.has_arrived and time < TIME_LIMIT:
		var s: float = _main.place.x
		pilot.target_kmh = 40.0 if s > 900.0 and s < 1150.0 else 90.0
		var c := pilot.drive(_car, 1.0 / 60.0)
		if _car.state.selector != "D":
			c = {"throttle": 0.4, "brake": 0.0, "steer": 0.0}
		_steer_to(c.steer)
		_squeeze(JOY_AXIS_TRIGGER_RIGHT, c.throttle)
		_squeeze(JOY_AXIS_TRIGGER_LEFT, c.brake)
		if s > 300.0 and not did.has("camera"):
			_button(JOY_BUTTON_Y, true)
			did.camera = false
		elif s > 320.0 and did.camera is bool and not did.camera:
			_button(JOY_BUTTON_Y, false)
			did.camera = _main.camera.outside
		if s > 600.0 and not did.has("signal"):
			_button(JOY_BUTTON_DPAD_LEFT, true)
			did.signal = false
		elif s > 620.0 and did.get("signal") is bool and not did.signal:
			_button(JOY_BUTTON_DPAD_LEFT, false)
			did.signal = _car.lights.state.turn == "left"
		await frames(1)
		time += 1.0 / 60.0
		if s > 900.0 and s < 1150.0:
			slowed = minf(slowed, _car.state.speed_kmh)
		top = maxf(top, _car.state.speed_kmh)
		steers[snappedf(_main.keyboard._steer, 0.0001)] = true
		var x := absf(_main.place.y)
		if _car.state.wheels_on_ground < 4 or x + HALF_WIDTH > _main.path.rail or x - HALF_WIDTH < _main.path.median:
			off_road += 1
		gap = minf(gap, _main.traffic.gap_ahead(s, _main.place.y, 1.0, HALF_LENGTH).gap)
	print("[DRIVE] tay cầm: %.1f s, nhanh nhất %.1f km/h, chậm nhất trong đoạn phanh %.1f km/h, %d góc lái khác nhau, gần xe trước nhất %.1f m" % [time, top, slowed, steers.size(), gap])
	check("reaches_finish", _main.has_arrived, true)
	check("stays_on_road", off_road, 0)
	check("reaches_speed_and_brakes_to_40", [top > 80.0, slowed < 45.0], [true, true])
	check("camera_and_signal_buttons_work", did, {"camera": true, "signal": true})
	check("steering_is_analog", steers.size() > 100, true)
	check("keeps_clear_of_traffic", gap > 3.0, true)
	check("arrival_names_a_real_key", _main.hud._banner.text.contains("Nhấn Enter để chạy lại"), true)


func _check_shapes() -> void:
	check("dead_zone", [Gamepad.past_dead_zone(0.1, 0.12), Gamepad.past_dead_zone(0.12, 0.12), Gamepad.past_dead_zone(1.0, 0.12), snappedf(Gamepad.past_dead_zone(0.56, 0.12), 0.001)], [0.0, 0.0, 1.0, 0.5])
	check("no_jump_at_dead_zone", Gamepad.past_dead_zone(0.121, 0.12) < 0.01, true)
	check("curve", [Gamepad.curved(-0.5, 2.0), Gamepad.curved(0.5, 1.0), Gamepad.curved(1.0, 3.0), Gamepad.curved(-1.0, 1.7)], [-0.25, 0.5, 1.0, -1.0])


## Cò và cần tới xe ngay khung hình sau, không qua phần làm mượt của phím; cần trôi trong vùng chết thì không lái.
func _check_analog() -> void:
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	await frames(3)
	Gamepad.in_use = false
	_axis(JOY_AXIS_LEFT_X, 0.1)
	await frames(3)
	check("drift_does_not_steer", [_main.keyboard._steer, Gamepad.in_use], [0.0, false])
	for dead: Array in [[0.0, true], [0.3, false]]:
		Settings.set_value("pad_dead_zone", dead[0])
		await frames(2)
		check("dead_zone_setting_%.1f" % dead[0], _main.keyboard._steer > 0.0, dead[1])
	Settings.set_value("pad_dead_zone", 0.12)
	var got := []
	for power: float in [1.0, 3.0]:
		Settings.set_value("pad_steer_curve", power)
		_axis(JOY_AXIS_LEFT_X, -0.56)
		await frames(2)
		got.append(snappedf(_main.keyboard._steer, 0.001))
	check("curve_setting_reaches_the_wheel", got, [-0.5, -0.125])
	Settings.set_value("pad_steer_curve", 1.7)
	check("stick_counts_as_using_pad", Gamepad.in_use, true)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	await frames(2)
	check("released_stick_centres_at_once", _main.keyboard._steer, 0.0)
	_squeeze(JOY_AXIS_TRIGGER_LEFT, 0.6)
	await frames(2)
	check("trigger_is_not_smoothed", snappedf(_main.keyboard.drive(_car, 0.0).brake, 0.001), 0.6)
	_squeeze(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames(2)
	check("released_trigger_lets_go_at_once", _main.keyboard.drive(_car, 0.0).brake, 0.0)


func _speed_up(kmh: float) -> void:
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await wait_for(func() -> bool: return _car.state.speed_kmh > kmh, 30.0)


## Đẩy hết cần ở 100 km/h, phải rồi trái: xe cua gắt nhưng không quay đầu, như khi giữ phím.
func _check_steer_limit() -> void:
	await _speed_up(100.0)
	var worst := 0.0
	var turn := 0.0
	var over := 0.0
	for side: float in [1.0, -1.0]:
		_axis(JOY_AXIS_LEFT_X, side)
		for i in 180:
			var limit := Keyboard.steer_limit(_car.state.speed)
			await frames(1)
			over = maxf(over, absf(_main.keyboard._steer) - limit)
			worst = maxf(worst, rad_to_deg((-_car.global_basis.z).angle_to(_car.state.velocity)))
			turn = maxf(turn, absf(_car.state.yaw_rate) * _car.state.velocity.length())
	_axis(JOY_AXIS_LEFT_X, 0.0)
	print("[DRIVE] hết cần ở 100 km/h: lệch đầu xe nhiều nhất %.1f độ, gia tốc ngang %.1f m/s²" % [worst, turn])
	check("full_stick_respects_speed_limit", [over < 0.02, worst < 8.0, turn > 4.0], [true, true, true])


func _shaking() -> bool:
	return Input.get_joy_vibration_strength(PAD) != Vector2.ZERO


func _check_abs_rumble() -> void:
	for on: bool in [true, false]:
		Settings.set_value("pad_rumble", on)
		await _speed_up(80.0)
		_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.0)
		_main.keyboard.pad.stop_shaking()
		_squeeze(JOY_AXIS_TRIGGER_LEFT, 1.0)
		var causes := {}
		var shook := false
		for i in 60:
			await frames(1)
			causes[_main.keyboard.rumble.cause] = true
			shook = shook or _shaking()
		check("abs_shakes_%s" % ("when_on" if on else "never_when_off"), [causes.has("abs"), causes.has("hit"), shook], [on, false, on])
		_squeeze(JOY_AXIS_TRIGGER_LEFT, 0.0)
	Settings.set_value("pad_rumble", true)


## Trên đường thật: đâm chéo vào hộ lan rồi cà dọc theo nó. Lái thẳng giữa làn thì không rung.
func _check_rail_rumble() -> void:
	var causes := {}
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.5)
	var pilot := Autopilot.new(_main.path, null)
	for i in 420:
		_steer_to(pilot.drive(_car, 1.0 / 60.0).steer)
		await frames(1)
		causes[_main.keyboard.rumble.cause] = true
	check("plain_driving_does_not_shake", causes.keys(), [""])
	causes.clear()
	for i in 360:
		_steer_to(0.05)
		await frames(1)
		causes[_main.keyboard.rumble.cause] = true
		if causes.has("hit") and causes.has("scrape"):
			break
	print("[DRIVE] vào hộ lan: %s, còn %.0f km/h" % [causes.keys(), _car.state.speed_kmh])
	check("rail_shakes_for_hit_and_scrape", [causes.has("hit"), causes.has("scrape"), _shaking()], [true, true, true])
	_main.process_mode = Node.PROCESS_MODE_PAUSABLE
	get_tree().paused = true
	await frames(2)
	check("pause_stops_shaking", _shaking(), false)
	get_tree().paused = false
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await frames(2)


## Rút khi đang đạp ga và đánh lái: xe không được giữ ga, giữ lái; cắm lại thì lái tiếp được.
func _check_unplug() -> void:
	await _speed_up(40.0)
	_axis(JOY_AXIS_LEFT_X, 0.8)
	_button(JOY_BUTTON_LEFT_STICK, true)
	await frames(3)
	var lost := [0]
	_main.keyboard.pad.lost.connect(func() -> void: lost[0] += 1)
	check("before_unplug", [_main.keyboard._steer > 0.0, _car.lights.state.horn, Gamepad.in_use], [true, true, true])
	Input.joy_connection_changed.emit(3, false)
	check("other_pad_leaving_changes_nothing", lost[0], 0)
	Input.joy_connection_changed.emit(PAD, false)
	await frames(3)
	var out: Dictionary = _main.keyboard.drive(_car, 0.0)
	check("unplug_lets_go_of_everything", [lost[0], out.throttle, out.steer, out.horn, Gamepad.in_use], [1, 0.0, 0.0, false, false])
	check("hints_name_keys_again", KeyGuide.keys_of("throttle")[0], "W")
	Input.joy_connection_changed.emit(PAD, true)
	_button(JOY_BUTTON_LEFT_STICK, false)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.7)
	await frames(2)
	check("plugged_in_again_drives", is_equal_approx(snappedf(_main.keyboard.drive(_car, 0.0).throttle, 0.001), 0.7), true)
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.0)


## Số sàn, không hỗ trợ: LB là côn, RB nổ máy, B và X lên xuống số.
func _check_manual_car() -> void:
	_car.use_vehicle("sedan_d_mt")
	_car.set_aids({})
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	await frames(2)
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.5)
	await seconds(0.4)
	check("hint_names_pad_buttons", _main.hint.label.text, "Máy chưa nổ. Giữ côn (LB) rồi nhấn RB để nổ máy")
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	await seconds(0.3)
	await _click(JOY_BUTTON_RIGHT_SHOULDER)
	await seconds(1.5)
	await _click(JOY_BUTTON_B)
	await seconds(0.2)
	check("engine_starts_and_first_gear", [_car.state.engine, _car.state.gear], ["running", 1])
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.7)
	await seconds(0.4)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	await seconds(4.0)
	check("clutch_button_moves_off", [_car.state.engine, _car.state.speed_kmh > 15.0], ["running", true])
	_squeeze(JOY_AXIS_TRIGGER_RIGHT, 0.0)


func _hud_line(manual: bool) -> String:
	_main.hud.show_keys(manual)
	return _main.hud._keys.text


func _check_hud() -> void:
	check("hud_for_pad", _hud_line(false), "RT LT: ga, phanh   Cần trái ← →: lái   A: phanh tay   View D-pad ↓: gạt cần số   Enter: về điểm đầu   F1: xem mọi phím")
	check("hud_for_pad_manual", _hud_line(true).contains("LB: côn   B X: lên, xuống số   RB: nổ máy"), true)
	Gamepad.in_use = false
	check("hud_for_keys", _hud_line(false), "W S: ga, phanh   A D: lái   Phím cách: phanh tay   1 2 3 4: P R N D   Enter: về điểm đầu   F1: xem mọi phím")
	var manual := _hud_line(true)
	check("hud_for_keys_manual", [manual.contains("Ctrl: côn   E Q: lên, xuống số   X: nổ máy"), manual.contains("P R N D")], [true, false])
	Bindings.assign("throttle", KEY_I)
	check("hud_follows_rebinding", _hud_line(false).begins_with("I S: ga, phanh"), true)
	Bindings.reset("throttle")
