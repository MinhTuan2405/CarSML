extends Node
## Bàn phím và tay cầm: đọc các hành động trong Input Map (mục [input] của project.godot), trả cho xe qua `drive`.
## Phím và nút thì làm mượt; cần và cò của tay cầm (input/gamepad.gd) là analog nên đi thẳng, chỉ chịu giới hạn lái theo tốc độ.
## Tên hiển thị của từng hành động nằm ở ui/key_guide.gd. Thêm hành động thì thêm ở cả ba nơi: Input Map, xử lý ở đây,
## tên ở key_guide.gd; `--drive-test controls` báo FAIL nếu thiếu.

signal pause_pressed
signal restart_pressed
signal camera_pressed
signal guide_pressed
signal seat_pressed
signal overlay_pressed
signal hud_pressed
## Một phím của màn hình GPS, xem `press` của player/gps.gd.
signal gps_pressed(action: String)
## Câu nhắc cho người lái, ví dụ khi cần số không gạt được. ui/hint.gd hiện nó vài giây.
signal hint(text: String)

const DriverCamera := preload("res://player/driver_camera.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const ManualFeet := preload("res://player/manual_feet.gd")
const Gamepad := preload("res://input/gamepad.gd")
const Rumble := preload("res://input/rumble.gd")
const Wheel := preload("res://input/wheel.gd")

## Mỗi giây chân ga, chân phanh đi được bao nhiêu phần hành trình khi nhấn và khi nhả.
const PEDAL_PRESS := 2.5
const PEDAL_RELEASE := 5.0
## Giữ phím thì sau chừng này giây vô lăng tới góc lớn nhất của tốc độ đó (ở `steer_sensitivity` 1); nhả thì về giữa nhanh hơn.
const STEER_SECONDS := 0.65
const CENTER_SECONDS := 0.4
## Góc lái lớn nhất theo tốc độ: đủ để vào cua với gia tốc ngang này (m/s²), cộng một phần bù góc trượt của lốp (độ).
## Giữ hết phím thì xe cua gắt mà bánh trước chưa trượt.
const CORNERING := 6.0
const SLIP_ALLOWANCE := 1.2
const WHEELBASE := 2.941
const MAX_STEER := deg_to_rad(35.0)
## Gạt số mà chân phanh chưa xuống tới thì giữ yêu cầu thêm chừng này giây.
const GEAR_WAIT := 0.3
## Hỗ trợ sang số: chậm hơn mức này (m/s) là đứng yên; đứng yên mà vẫn giữ phanh lâu chừng này giây thì vào R.
const STANDSTILL := 0.3
const REVERSE_AFTER := 0.4
const SHIFT_BRAKE := 0.3
const LEVER := ["P", "R", "N", "D"]
## Hành động bấm một lần -> công tắc của lights.gd.
const SWITCHES := {
	"headlamps": "headlamps", "high_beam": "high", "turn_left": "turn_left", "turn_right": "turn_right", "hazard": "hazard",
	"wiper": "wiper", "wipe_once": "wipe_once",
}
const GEARS := {"gear_p": "P", "gear_r": "R", "gear_n": "N", "gear_d": "D"}

## Độ nhạy lái, phần cài đặt gán vào: nhân với tốc độ quay vô lăng. Không đổi góc lái lớn nhất nên mức cao vẫn không trượt.
var steer_sensitivity := 1.0:
	set(value):
		steer_sensitivity = clampf(value, 0.5, 2.0)

## Hỗ trợ sang số, phần cài đặt gán vào. Bật: nhấn ga ở P, N thì tự vào D; dừng rồi giữ phanh thì vào R, lúc đó phím phanh
## thành ga lùi và phím ga thành phanh. Tắt: tự gạt số, phải giữ phanh như xe thật.
var gear_assist := true

## Chân côn, phím lên xuống số, nút khởi động.
var feet := ManualFeet.new()
var pad := Gamepad.new()
## Vô lăng, bàn đạp, cần chữ H (V06-04).
var wheel := Wheel.new()
var rumble := Rumble.new()

var _throttle := 0.0
var _brake := 0.0
var _steer := 0.0
## Đang lái bằng cần: thả cần là vô lăng về giữa ngay, không qua phần làm mượt của phím.
var _on_stick := false
var _gear := ""
var _gear_wait := 0.0
## Vừa nhấn phím D: đang ở D sẵn thì đổi sang S.
var _pressed_drive := false
var _presses: Array[String] = []
## Số nấc cần gạt đã bấm mà chưa xử lý, dương là về phía D.
var _lever := 0
## Đang lùi có hỗ trợ: phím ga và phím phanh đổi việc cho nhau.
var _swapped := false
## Người chơi vừa tự gạt số: hỗ trợ đứng ngoài cho tới khi nhả cả ga lẫn phanh.
var _by_hand := false
var _held_still := 0.0
## Đã nhắc cho lần nhấn ga này rồi.
var _reminded := false


func _init() -> void:
	feet.hint.connect(hint.emit)
	pad.pressed.connect(_press)
	add_child(pad)
	wheel.lost.connect(func(title: String) -> void: hint.emit(KeyGuide.TEXT.wheel_lost % title))
	wheel.unknown.connect(func(title: String) -> void: hint.emit(KeyGuide.TEXT.wheel_new % title))
	add_child(wheel)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	for action in KeyGuide.actions():
		# Lớp F3 tự nghe phím của mình để dùng được cả khi tạm dừng.
		if action != "perf_overlay" and event.is_action(action):
			_press(action)


## Vừa nhấn phím hay nút gán cho hành động này.
func _press(action: String) -> void:
	if GEARS.has(action):
		_ask_gear(GEARS[action])
		_pressed_drive = action == "gear_d"
	elif SWITCHES.has(action):
		_presses.append(SWITCHES[action])
	elif action.begins_with("gps_"):
		gps_pressed.emit(action)
	feet.press(action)
	match action:
		"lever_up":
			_lever -= 1
		"lever_down":
			_lever += 1
		"change_camera":
			camera_pressed.emit()
		"restart":
			restart_pressed.emit()
		"key_guide":
			guide_pressed.emit()
		"adjust_seat":
			seat_pressed.emit()
		"pause":
			pause_pressed.emit()
		"perf_overlay":
			overlay_pressed.emit()
		"toggle_hud":
			hud_pressed.emit()


## Thả hết bàn đạp, trả lái, bỏ yêu cầu gạt số. Gọi khi đưa xe về điểm đầu.
func release() -> void:
	_throttle = 0.0
	_brake = 0.0
	_steer = 0.0
	_gear = ""
	_lever = 0
	_swapped = false
	_by_hand = false
	_held_still = 0.0
	feet.release()
	rumble.release()


func drive(car: Node3D, delta: float) -> Dictionary:
	# Phần của phím được làm mượt trong _throttle, _brake; phần của cò cộng vào sau cùng.
	var gas_key := _key("throttle")
	var stop_key := _key("brake")
	var gas_axis := maxf(pad.axis("throttle"), wheel.pedal("throttle"))
	var stop_axis := maxf(pad.axis("brake"), wheel.pedal("brake"))
	var gas := maxf(gas_key, gas_axis)
	var stop := maxf(stop_key, stop_axis)
	var shift := _assisted_gear(car.state, gas, stop, delta) if gear_assist and not car.state.needs_shifting else ""
	if not gear_assist or car.state.needs_shifting or car.state.selector != "R":
		_swapped = false
	_throttle = _pedal(_throttle, stop_key if _swapped else gas_key, delta)
	_brake = _pedal(_brake, gas_key if _swapped else stop_key, delta)
	var throttle := maxf(_throttle, stop_axis if _swapped else gas_axis)
	var brake := maxf(_brake, gas_axis if _swapped else stop_axis)
	if shift != "":
		# Gạt số thì chân phải ở phanh, như người lái thật.
		_throttle = 0.0
		_brake = maxf(_brake, SHIFT_BRAKE)
		throttle = 0.0
		brake = maxf(brake, SHIFT_BRAKE)
		_swapped = shift == "R"
	else:
		shift = _wanted_gear(car.state, delta)
		if not car.state.needs_shifting:
			_remind_gear(car.state.selector, gas)
	feet.pedal = wheel.clutch()
	feet.lever = wheel.lever()
	var manual := feet.drive(car.state, gas, _held("clutch"), delta)
	_throttle = minf(_throttle, manual.gas_limit)
	throttle = minf(throttle, manual.gas_limit)
	if shift == "":
		shift = manual.gear
	var most := steer_limit(car.state.speed)
	var stick := pad.steer()
	var turned := wheel.steer(car.state, stick != 0.0 or _key("steer_left") + _key("steer_right") > 0.0)
	if not is_nan(turned):
		_steer = turned
		_on_stick = false
	elif stick != 0.0 or _on_stick:
		_steer = stick * most
		_on_stick = stick != 0.0
	else:
		var want := (_key("steer_right") - _key("steer_left")) * most
		var outward := want * _steer >= 0.0 and absf(want) > absf(_steer)
		_steer = move_toward(_steer, want, most / (STEER_SECONDS if outward else CENTER_SECONDS) * steer_sensitivity * delta)
	rumble.update(pad, car, delta)
	var presses := _presses
	_presses = []
	return {"throttle": throttle, "brake": brake, "steer": _steer, "handbrake": maxf(_key("handbrake"), pad.axis("handbrake")), "gear": shift,
		"clutch": manual.clutch, "start": manual.start,
		"presses": presses, "flash": _held("flash"), "horn": _held("horn")}


## Hướng nhìn đang giữ, camera đọc mỗi khung hình.
func look() -> DriverCamera.Look:
	if _held("look_back"):
		return DriverCamera.Look.BACK
	var left := _held("look_left")
	if left == _held("look_right"):
		return DriverCamera.Look.AHEAD
	return DriverCamera.Look.LEFT if left else DriverCamera.Look.RIGHT


## Phím, hoặc nút tay cầm, gán cho hành động đang được giữ: 0 hoặc 1. Trục của tay cầm hỏi riêng ở `pad.axis`.
func _key(action: String) -> float:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and Input.is_physical_key_pressed(event.physical_keycode):
			return 1.0
	return 1.0 if pad.button(action) else 0.0


func _held(action: String) -> bool:
	return _key(action) > 0.0 or pad.held(action)


## Phần góc lái được dùng ở tốc độ này (m/s), 0..1.
static func steer_limit(speed: float) -> float:
	var turn := atan(WHEELBASE * CORNERING / maxf(speed * speed, 0.01)) + deg_to_rad(SLIP_ALLOWANCE)
	return minf(turn / MAX_STEER, 1.0)


func _pedal(at: float, want: float, delta: float) -> float:
	return move_toward(at, want, (PEDAL_PRESS if want > at else PEDAL_RELEASE) * delta)


## Số mà hỗ trợ muốn vào ngay ở khung hình này, rỗng là không đổi.
func _assisted_gear(state: Dictionary, gas: float, stop: float, delta: float) -> String:
	if gas == 0.0 and stop == 0.0:
		_by_hand = false
		_swapped = state.selector == "R"
	var still: bool = absf(state.speed) < STANDSTILL
	_held_still = _held_still + delta if still and stop > 0.0 and gas == 0.0 else 0.0
	# Máy chưa nổ thì ở yên P, N để còn nổ máy được.
	if _by_hand or _gear != "" or _lever != 0 or not still or state.engine != "running":
		return ""
	if gas > 0.0 and stop == 0.0 and state.selector not in ["D", "S", "M"]:
		return "D"
	if _held_still > REVERSE_AFTER and state.selector != "R":
		return "R"
	return ""


func _ask_gear(gear: String) -> void:
	_gear = gear
	_gear_wait = GEAR_WAIT
	_by_hand = true


func _wanted_gear(state: Dictionary, delta: float) -> String:
	if _pressed_drive and state.selector == "D" and not state.manual:
		_gear = "S"
	_pressed_drive = false
	if _lever != 0:
		# Bấm liên tiếp thì đi tiếp từ số đang chờ.
		var at: String = _gear if _gear != "" else state.selector
		var from := LEVER.find("D" if at in ["S", "M"] else at)
		_ask_gear(LEVER[clampi(from + _lever, 0, LEVER.size() - 1)])
		_lever = 0
	_gear_wait -= delta
	if _gear == state.selector:
		_gear = ""
	elif _gear != "" and _gear_wait <= 0.0:
		if state.manual:
			hint.emit(KeyGuide.TEXT.no_park if _gear == "P" else ManualFeet.refusal_text(state, "1" if _gear == "D" else _gear))
			_gear = ""
			return ""
		var needs_stop: bool = _gear == "P" or absf(state.speed) > STANDSTILL
		hint.emit(KeyGuide.TEXT.stop_first % _gear if needs_stop else KeyGuide.TEXT.brake_first % [state.selector, KeyGuide.keys_of("brake")[0], _gear])
		_gear = ""
	return _gear


## Nhấn ga ở P, N mà không có gì tự vào số thì nhắc, mỗi lần nhấn một câu.
func _remind_gear(selector: String, gas: float) -> void:
	if gas == 0.0:
		_reminded = false
	elif not _reminded and _gear == "" and selector in ["P", "N"]:
		_reminded = true
		hint.emit(KeyGuide.TEXT.choose_drive % [selector, KeyGuide.keys_of("brake")[0], KeyGuide.keys_of("gear_d")[0]])
