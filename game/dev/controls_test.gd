extends "res://dev/test_steps.gd"
## Bảo vệ: V01-08 "mọi phím hoạt động và có trong màn hình hướng dẫn phím".
## Test bàn phím: hỗ trợ sang số bật và tắt, từng phím trong Input Map phải có tác dụng, bảng hướng dẫn phải liệt kê đúng các phím đó, và giữ hết lái
## ở tốc độ cao không làm xe quay đầu.

const Main := preload("res://main.tscn")
const PlayerCar := preload("res://player/player_car.gd")
const Keyboard := preload("res://player/keyboard.gd")
const KeyGuide := preload("res://ui/key_guide.gd")

const Bindings := preload("res://input/bindings.gd")
const ControlsMenu := preload("res://ui/controls_menu.gd")

## Cò và cần lái là analog, không làm mượt như phím: thử ở gamepad_test.gd.
const ANALOG := ["throttle", "brake", "steer_left", "steer_right"]
const FIELD := Vector3(0, 400, 0)
## Góc lớn nhất giữa hướng đầu xe và hướng chạy, độ. Cua gắt bình thường chỉ vài độ; quay đầu thì vượt xa.
const MAX_DRIFT := 8.0

var _main: Node3D
var _car: Node3D
## Đang thử một nút tay cầm: các hàm kiểm gọi `key(KEY_NONE, ...)` thì gửi sự kiện này thay cho phím.
var _pad_event: InputEvent
## Hành động -> hàm kiểm một phím của nó, trả true khi phím có tác dụng.
var _effects := {
	"throttle": _pedal_works.bind("throttle"), "brake": _pedal_works.bind("brake"),
	"steer_left": _steer_works.bind(-1.0), "steer_right": _steer_works.bind(1.0), "handbrake": _handbrake_works,
	"gear_p": _gear_works.bind("P", "N"), "gear_r": _gear_works.bind("R", "N"), "gear_n": _gear_works.bind("N", "D"),
	"gear_d": _gear_works.bind("D", "N"), "lever_up": _gear_works.bind("R", "N"), "lever_down": _gear_works.bind("D", "N"),
	"look_left": _look_works.bind(1.0), "look_right": _look_works.bind(-1.0), "look_back": _look_works.bind(0.0),
	"clutch": _clutch_works, "shift_up": _shift_works.bind(1), "shift_down": _shift_works.bind(-1), "engine_start": _engine_start_works,
	"change_camera": _camera_works, "pause": _asks_works.bind("pause_pressed"), "restart": _restart_works, "key_guide": _guide_works,
	"toggle_hud": _hud_works, "perf_overlay": _perf_overlay_works, "adjust_seat": _asks_works.bind("seat_pressed"),
	"headlamps": _switch_works.bind("headlamps", "position"), "high_beam": _switch_works.bind("high", true), "hazard": _switch_works.bind("hazard", true),
	"turn_left": _switch_works.bind("turn", "left"), "turn_right": _switch_works.bind("turn", "right"),
	"wiper": _switch_works.bind("wiper_mode", "intermittent"), "wipe_once": _wipe_once_works,
	"gps_zoom": _gps_works.bind("zoom"), "gps_turn": _gps_works.bind("north_up"), "gps_overview": _gps_works.bind("overview"),
	"gps_guidance": _gps_works.bind("guidance"), "gps_power": _gps_works.bind("power"),
	"flash": _hold_works.bind("high"), "horn": _hold_works.bind("horn"),
}


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.process_mode = Node.PROCESS_MODE_PAUSABLE
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_car = _main.car
	await frames(5)
	await _check_gear_assist()
	_main.keyboard.gear_assist = false
	await _check_every_key()
	_main.keyboard.gear_assist = true
	_check_guide_lists_keys()
	await _check_smooth_steering()
	await _check_lever_sequence()
	await _check_guide_pauses()
	await _check_fast_corners()
	finish()


func _check_every_key() -> void:
	var actions := KeyGuide.actions()
	actions.sort()
	var tested: Array = _effects.keys()
	tested.sort()
	check("every_action_has_a_test", actions, Array(tested, TYPE_STRING, "", null))
	var owners := {}
	for action in actions:
		if not _effects.has(action):
			continue
		var events := Bindings.codes(action, false).map(Bindings.event_of)
		check(action + "_has_key", events.is_empty(), false)
		for event: InputEventKey in events:
			var code := event.physical_keycode
			check("%s_%s_not_shared" % [action, KeyGuide.key_name(event)], owners.get(code, action), action)
			owners[code] = action
			check("%s_%s_works" % [action, KeyGuide.key_name(event)], await _effects[action].call(code), true)
			_main.restart()
			await frames(30)
		for code: Variant in Bindings.codes(action, true):
			if action in ANALOG:
				continue
			_pad_event = Bindings.event_of(code)
			_pad_event.device = 0
			check("%s_%s_works" % [action, KeyGuide.key_name(_pad_event)], await _effects[action].call(KEY_NONE), true)
			_main.restart()
			await frames(30)


func key(code: Key, pressed: bool) -> void:
	if code != KEY_NONE:
		super(code, pressed)
		return
	var e: InputEvent = _pad_event.duplicate()
	if e is InputEventJoypadButton:
		e.pressed = pressed
	elif not pressed:
		e.axis_value = 0.0
	Input.parse_input_event(e)


func _input_now() -> Dictionary:
	return {"throttle": _main.keyboard._throttle, "brake": _main.keyboard._brake, "steer": _main.keyboard._steer}


## Màn hình GPS đổi công tắc đó, và vẽ lại ngay.
func _gps_works(code: Key, what: String) -> bool:
	var gps: Node3D = _main.gps
	var before: Variant = gps.get(what)
	var drawn: int = gps.renders
	await tap(code)
	await frames(6)
	var changed: bool = gps.get(what) != before and gps.renders > drawn
	gps.set(what, before)
	return changed


## Bàn đạp xuống từ từ, chạm sàn khi giữ, nhả thì về 0.
func _pedal_works(code: Key, pedal: String) -> bool:
	key(code, true)
	await frames(6)
	var early: float = _input_now()[pedal]
	await seconds(1.0)
	var full: float = _input_now()[pedal]
	key(code, false)
	await seconds(0.5)
	return early > 0.05 and early < 0.5 and full == 1.0 and _input_now()[pedal] == 0.0


func _steer_works(code: Key, side: float) -> bool:
	key(code, true)
	await seconds(1.5)
	# Vô lăng trong CarSim dương là trái.
	var turned: float = -_car.state.steering_wheel * side
	key(code, false)
	await seconds(2.6)
	return turned > 3.0 and absf(_car.state.steering_wheel) < 0.01


## Ở số N trên đường bằng, đẩy tới bằng D rồi kéo phanh tay: phải dừng nhanh hơn hẳn thả trôi.
func _handbrake_works(code: Key) -> bool:
	await _drive_to(30.0)
	key(KEY_W, false)
	await seconds(0.3)
	var before: float = _car.state.speed_kmh
	key(code, true)
	await seconds(1.5)
	var after: float = _car.state.speed_kmh
	key(code, false)
	return before - after > 10.0


func _gear_works(code: Key, wanted: String, from: String) -> bool:
	key(KEY_S, true)
	await seconds(0.6)
	_car._sim.call("request_gear", from)
	await frames(2)
	var start: String = _car.state.selector
	await tap(code)
	key(KEY_S, false)
	return start == from and _car.state.selector == wanted


## Quay đầu đúng phía khi giữ, tự về khi nhả.
func _look_works(code: Key, side: float) -> bool:
	var ahead: Vector3 = _main.camera.basis.z
	key(code, true)
	await seconds(1.5)
	var held: Vector3 = _main.camera.basis.z
	key(code, false)
	await seconds(1.5)
	var back := ahead.angle_to(_main.camera.basis.z) < 0.01
	if side == 0.0:
		return back and held.z < -0.9
	return back and held.x * side > 0.8


func _camera_works(code: Key) -> bool:
	var was_outside: bool = _main.camera.outside
	await tap(code)
	var changed: bool = _main.camera.outside != was_outside
	await seconds(1.2)
	var far_back: bool = _main.camera.position.z > 4.0
	await tap(code)
	await seconds(1.2)
	return changed and far_back and _main.camera.position.z < 1.0


## Phím do ui/shell.gd xử lý, không có trong cảnh lái: bàn phím phải báo đúng một lần. Màn hình mở ra được kiểm ở menu_test.gd.
func _asks_works(code: Key, asked: String) -> bool:
	var count := [0]
	var count_up := func() -> void: count[0] += 1
	_main.keyboard.connect(asked, count_up)
	await tap(code)
	_main.keyboard.disconnect(asked, count_up)
	return count[0] == 1


func _restart_works(code: Key) -> bool:
	await _drive_to(20.0)
	key(KEY_W, false)
	var moved: float = _main.place.x - _main.path.start
	await tap(code)
	return moved > 2.0 and absf(_main.place.x - _main.path.start) < 0.1 and _car.state.selector == "P"


func _guide_works(code: Key) -> bool:
	await tap(code)
	var opened: bool = _main.key_guide.visible
	await tap(code)
	return opened and not _main.key_guide.visible


func _perf_overlay_works(code: Key) -> bool:
	await tap(code)
	var opened: bool = _main.perf_overlay.info.visible
	await tap(code)
	return opened and not _main.perf_overlay.info.visible


func _hud_works(code: Key) -> bool:
	await tap(code)
	var hidden: bool = not _main.hud.body.visible and not Settings.value("hud")
	await tap(code)
	return hidden and _main.hud.body.visible and Settings.value("hud")


## Số sàn không hỗ trợ côn: giữ phím là cắt côn, nhả là bám lại.
func _clutch_works(code: Key) -> bool:
	_car.use_vehicle("sedan_d_mt")
	_car.set_aids({"auto_start": true})
	await frames(2)
	var before: float = _car.state.clutch_grip
	key(code, true)
	await seconds(0.4)
	var held: float = _car.state.clutch_grip
	key(code, false)
	await seconds(0.8)
	var after: float = _car.state.clutch_grip
	_car.use_vehicle("sedan_d")
	return before == 1.0 and held == 0.0 and after == 1.0


## Từ mo: lên là số 1, xuống là R.
func _shift_works(code: Key, wanted: int) -> bool:
	_car.use_vehicle("sedan_d_mt")
	_car.set_aids({"auto_start": true, "auto_clutch": true})
	await frames(2)
	var before: int = _car.state.gear
	await tap(code)
	var after: int = _car.state.gear
	_car.use_vehicle("sedan_d")
	return before == 0 and after == wanted


## Ở P: nhấn thì tắt máy, đạp phanh nhấn lại thì nổ.
func _engine_start_works(code: Key) -> bool:
	await tap(code)
	var off: String = _car.state.engine
	key(KEY_S, true)
	await seconds(0.3)
	await tap(code)
	await seconds(1.5)
	key(KEY_S, false)
	return off == "off" and _car.state.engine == "running"


## Bấm một lần: công tắc sang trạng thái mong đợi, bấm tiếp cho tới khi về như cũ.
func _switch_works(code: Key, name_: String, wanted: Variant) -> bool:
	var before: Variant = _car.lights.state[name_]
	await tap(code)
	var after: Variant = _car.lights.state[name_]
	for i in 3:
		if _car.lights.state[name_] != before:
			await tap(code)
	return before != wanted and after == wanted and _car.lights.state[name_] == before


func _wipe_once_works(code: Key) -> bool:
	await tap(code)
	await seconds(0.5)
	var up: float = _car.lights.state.wiper
	await seconds(2.0)
	return up > 0.5 and _car.lights.state.wiper == 0.0 and _car.lights.state.wiper_mode == "off"


## Chỉ có tác dụng khi đang giữ.
func _hold_works(code: Key, name_: String) -> bool:
	key(code, true)
	await frames(3)
	var held: bool = _car.lights.state[name_]
	key(code, false)
	await frames(3)
	return held and not _car.lights.state[name_]


func _drive_to(kmh: float) -> void:
	key(KEY_S, true)
	await seconds(0.6)
	await tap(KEY_4)
	key(KEY_S, false)
	key(KEY_W, true)
	await wait_for(func() -> bool: return _car.state.speed_kmh >= kmh, 30.0)


## Đọc chữ thật sự nằm trên bảng, không đọc dữ liệu nguồn của nó.
func _check_guide_lists_keys() -> void:
	_main.key_guide.open()
	var shown := {}
	for grid: GridContainer in _main.key_guide.find_children("*", "GridContainer", true, false):
		for i in range(0, grid.get_child_count(), 2):
			var keys := []
			for l: Label in grid.get_child(i).find_children("*", "Label", true, false):
				keys.append(l.text)
			shown[grid.get_child(i + 1).text] = keys
	var expected := {}
	var unnamed := []
	for action in KeyGuide.actions():
		var keys := []
		for code: Variant in Bindings.codes(action, false):
			keys.append(KeyGuide.key_name(Bindings.event_of(code)))
		expected[KeyGuide.title_of(action)] = keys
		if KeyGuide.title_of(action) == action:
			unnamed.append(action)
	check("every_action_has_a_name", unnamed, [])
	var screen := ControlsMenu.new()
	var rows := KeyGuide.actions().filter(func(a: String) -> bool: return screen.find_child(a + "_keys", true, false) == null or screen.find_child(a + "_pad", true, false) == null)
	screen.free()
	check("every_action_has_a_row_in_the_controls_screen", rows, [] as Array[String])
	check("guide_shows_exactly_the_input_map", shown, expected)
	# Đổi phím thì bảng phải đổi theo.
	_main.key_guide.close()
	var added := InputEventKey.new()
	added.physical_keycode = KEY_J
	InputMap.action_add_event("handbrake", added)
	check("guide_follows_rebinding", "J" in KeyGuide.keys_of("handbrake"), true)
	InputMap.action_erase_event("handbrake", added)


func _check_smooth_steering() -> void:
	var biggest := {}
	for sensitivity: float in [0.5, 1.0, 2.0]:
		_main.keyboard.steer_sensitivity = sensitivity
		key(KEY_D, true)
		var last := 0.0
		var step := 0.0
		var time := 0
		while _input_now().steer < 1.0 and time < 300:
			await frames(1)
			step = maxf(step, _input_now().steer - last)
			last = _input_now().steer
			time += 1
		key(KEY_D, false)
		await seconds(2.0)
		biggest[sensitivity] = step
		print("[DRIVE] độ nhạy %.1f: hết lái sau %.2f s, mỗi khung nhiều nhất %.3f" % [sensitivity, time / 60.0, step])
	_main.keyboard.steer_sensitivity = 1.0
	check("steering_never_jumps", biggest[2.0] < 0.06, true)
	check("sensitivity_changes_speed", biggest[2.0] > biggest[1.0] * 1.9 and biggest[1.0] > biggest[0.5] * 1.9, true)
	_main.keyboard.steer_sensitivity = 9.0
	check("sensitivity_is_limited", _main.keyboard.steer_sensitivity, 2.0)
	_main.keyboard.steer_sensitivity = 1.0


## Hỗ trợ sang số bật sẵn: từ lúc vào cảnh chỉ cần W để đi, S để dừng rồi lùi.
func _check_gear_assist() -> void:
	var keyboard: Object = _main.keyboard
	var hint: Label = _main.hint.label
	check("assist_is_on_by_default", keyboard.gear_assist, true)
	key(KEY_W, true)
	await seconds(4.0)
	check("w_alone_drives_away", _car.state.selector == "D" and _car.state.speed_kmh > 20.0, true)
	check("no_hint_when_assisted", hint.visible, false)
	key(KEY_W, false)
	key(KEY_S, true)
	check("s_brakes_first", await wait_for(func() -> bool: return absf(_car.state.speed) < 0.3, 6.0) and _car.state.selector == "D", true)
	await seconds(0.25)
	check("short_stop_stays_in_d", _car.state.selector, "D")
	await seconds(3.0)
	check("holding_s_reverses", _car.state.selector == "R" and _car.state.speed_kmh < -5.0, true)
	key(KEY_S, false)
	key(KEY_W, true)
	await seconds(0.3)
	check("w_brakes_in_r", _car.state.selector == "R" and keyboard._brake > 0.3 and keyboard._throttle == 0.0, true)
	await seconds(4.0)
	check("w_goes_forward_again", _car.state.selector == "D" and _car.state.speed_kmh > 5.0, true)
	key(KEY_W, false)
	_main.restart()
	key(KEY_S, true)
	await seconds(2.5)
	check("s_alone_reverses_from_start", _car.state.selector == "R" and _car.state.speed_kmh < -3.0, true)
	key(KEY_S, false)
	_main.restart()
	# Tự gạt số khi đang giữ phanh thì hỗ trợ không giành lại.
	key(KEY_S, true)
	await seconds(0.2)
	await tap(KEY_3)
	await seconds(1.5)
	check("assist_respects_manual_shift", _car.state.selector, "N")
	key(KEY_S, false)
	await frames(3)

	_main.restart()
	keyboard.gear_assist = false
	key(KEY_W, true)
	await seconds(1.5)
	check("without_assist_w_does_not_move_in_p", _car.state.selector == "P" and absf(_car.state.speed_kmh) < 0.1, true)
	check("without_assist_hint_shows", hint.visible and hint.text == "Đang ở số P: giữ phanh (S) rồi chọn D (phím 4)", true)
	await seconds(2.5)
	check("hint_goes_away", hint.visible, false)
	key(KEY_W, false)
	await tap(KEY_4)
	await seconds(0.5)
	check("refused_shift_explains", hint.visible and hint.text == "Đang ở số P: giữ phanh (S) rồi chọn D" and _car.state.selector == "P", true)
	key(KEY_S, true)
	await seconds(2.0)
	check("without_assist_s_only_brakes", _car.state.selector, "P")
	await tap(KEY_4)
	key(KEY_S, false)
	key(KEY_W, true)
	await seconds(3.0)
	await tap(KEY_1)
	await seconds(0.5)
	check("refused_park_explains", hint.text == "Dừng hẳn xe rồi mới vào được số P" and _car.state.selector == "D", true)
	key(KEY_W, false)
	_main.restart()


func _check_lever_sequence() -> void:
	_main.keyboard.gear_assist = false
	key(KEY_S, true)
	await seconds(0.6)
	var path: Array = [_car.state.selector]
	for code: Key in [KEY_F, KEY_F, KEY_F, KEY_F, KEY_R, KEY_R, KEY_R, KEY_R]:
		await tap(code)
		path.append(_car.state.selector)
	key(KEY_S, false)
	_main.keyboard.gear_assist = true
	check("lever_moves_one_notch", path, ["P", "R", "N", "D", "D", "N", "R", "P", "P"])


func _check_guide_pauses() -> void:
	await _drive_to(20.0)
	var paused_menu := [0]
	_main.keyboard.pause_pressed.connect(func() -> void: paused_menu[0] += 1)
	await tap(KEY_F1)
	var at: Vector3 = _car.position
	await seconds(0.5)
	check("guide_stops_the_game", get_tree().paused and _car.position == at, true)
	await tap(KEY_ESCAPE)
	await seconds(0.2)
	check("esc_closes_guide_and_game_runs", not get_tree().paused and _car.position != at, true)
	check("esc_does_not_also_ask_for_pause", paused_menu[0], 0)
	# Menu tạm dừng mở bảng thì đóng bảng xong game vẫn phải dừng.
	get_tree().paused = true
	_main.key_guide.open()
	_main.key_guide.close()
	check("guide_keeps_menu_pause", get_tree().paused, true)
	get_tree().paused = false
	key(KEY_W, false)
	_main.restart()


## Trên bãi phẳng, giữ hết phím lái ở nhiều tốc độ, cả khi đổi hướng đột ngột.
func _check_fast_corners() -> void:
	add_flat_ground(FIELD)
	_main.set_process(false)
	await frames(3)
	for c: Array in [[60.0, 1.0, true], [100.0, 1.0, true], [100.0, 1.0, false], [100.0, 2.0, true], [100.0, 2.0, false], [150.0, 1.0, true], [150.0, 2.0, true]]:
		var kmh: float = c[0]
		_main.keyboard.steer_sensitivity = c[1]
		_car.reset(Transform3D(Basis(), FIELD))
		await frames(2)
		await _drive_to(kmh)
		if not c[2]:
			key(KEY_W, false)
		var start: float = _car.state.speed_kmh
		var worst := 0.0
		var slip := 0.0
		var fastest_turn := 0.0
		# Phải 4 giây, bẻ ngược sang trái 4 giây.
		for code: Key in [KEY_D, KEY_A]:
			key(code, true)
			for i in 240:
				await frames(1)
				var v: Vector3 = _car.state.velocity
				worst = maxf(worst, rad_to_deg((-_car.global_basis.z).angle_to(v)))
				slip = maxf(slip, maxf(_car.state.wheel_slip[0], _car.state.wheel_slip[1]))
				fastest_turn = maxf(fastest_turn, absf(_car.state.yaw_rate) * v.length())
			key(code, false)
		key(KEY_W, false)
		var id := "%d_kmh_sensitivity_%d%s" % [kmh, c[1], "" if c[2] else "_coasting"]
		print("[DRIVE] %s: vào %.0f, ra %.0f km/h, lệch đầu xe nhiều nhất %.1f độ, gia tốc ngang %.1f m/s², bánh trước trượt %.1f m/s" % [id, start, _car.state.speed_kmh, worst, fastest_turn, slip])
		check("no_spin_at_" + id, worst < MAX_DRIFT, true)
		check("still_turns_at_" + id, fastest_turn > 4.0, true)
	_main.keyboard.steer_sensitivity = 1.0
