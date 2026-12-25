extends Node
## Tay cầm kiểu Xbox: đọc các nút và cần đã gán trong Input Map. Bàn phím (player/keyboard.gd) giữ một node này và hỏi nó mỗi khung hình.
## - Trục (cần, cò) là analog: `axis` trả thẳng lực bóp đã trừ vùng chết, không làm mượt.
## - Nút là nhấn hay nhả như phím, nên đi cùng đường với phím: `held`, và tín hiệu `pressed` khi vừa nhấn.
## Chạy cả khi game tạm dừng để biết tay cầm bị rút và tắt rung, nhưng lúc đó không báo nhấn nút.

const Bindings := preload("res://input/bindings.gd")
const Profiles := preload("res://input/wheel_profiles.gd")

## Vừa nhấn nút, hoặc vừa đẩy cần quá nửa, đang gán cho hành động này.
signal pressed(action: String)
## Rút tay cầm đang dùng.
signal lost

## Cò không trôi như cần nên chỉ cần vùng chết nhỏ.
const TRIGGER_DEAD_ZONE := 0.04
const HOLD := 0.5
const LET_GO := 0.4
## Cần phải đi quá mức này mới tính là người chơi đã cầm tay cầm; cần trôi thì không.
const TOUCHED := 0.35

## Người chơi vừa dùng tay cầm hay bàn phím; ui/key_guide.gd hiện tên phím theo đó.
static var in_use := false

## Tay cầm đã gửi tín hiệu và chưa bị rút.
var _devices := {}
## Trục đang bị đẩy quá nửa: "tay cầm/code".
var _pushed := {}
## Nút đang giữ từ trong menu, bỏ qua tới khi nhả: nhấn A chọn "Tiếp tục" không được thành kéo phanh tay.
var _muted := {}
var _was_paused := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	Input.joy_connection_changed.connect(_on_connection_changed)


func _exit_tree() -> void:
	stop_shaking()
	in_use = false


## Trừ vùng chết rồi giãn phần còn lại ra đủ 0..1, nên vừa ra khỏi vùng chết thì giá trị vẫn bắt đầu từ 0.
static func past_dead_zone(value: float, zone: float) -> float:
	return clampf((value - zone) / (1.0 - zone), 0.0, 1.0)


## Đường cong lái: số mũ càng lớn thì quanh giữa càng êm, đẩy hết cần vẫn là hết lái.
static func curved(value: float, power: float) -> float:
	return signf(value) * pow(absf(value), power)


## Lực đẩy của các trục gán cho hành động, 0..1.
func axis(action: String) -> float:
	var most := 0.0
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion:
			var trigger: bool = event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]
			var zone: float = TRIGGER_DEAD_ZONE if trigger else Settings.value("pad_dead_zone")
			for device: int in _pads():
				most = maxf(most, past_dead_zone(Input.get_joy_axis(device, event.axis) * signf(event.axis_value), zone))
	return most


## Nút gán cho hành động đang được giữ.
func button(action: String) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadButton:
			for device: int in _devices:
				if Input.is_joy_button_pressed(device, event.button_index) and not _muted.has([device, event.button_index]):
					return true
	return false


## Đang giữ nút, hoặc đẩy trục quá nửa.
func held(action: String) -> bool:
	return button(action) or axis(action) > HOLD


## Lái bằng cần: -1 hết trái, 1 hết phải, đã qua vùng chết và đường cong.
func steer() -> float:
	return curved(axis("steer_right") - axis("steer_left"), Settings.value("pad_steer_curve"))


## Rung `weak` (mô-tơ nhẹ, nhanh) và `strong` (mô-tơ nặng), 0..1, trong `seconds` giây.
func shake(weak: float, strong: float, seconds: float) -> void:
	for device: int in _pads():
		Input.start_joy_vibration(device, weak, strong, seconds)


func stop_shaking() -> void:
	for device: int in _devices:
		Input.stop_joy_vibration(device)


## Bỏ vô lăng, bàn đạp, cần số đã cân chỉnh (V06-04): chúng chỉ góp nút, trục là việc của wheel.gd.
func _pads() -> Array:
	return _devices.keys().filter(func(d: int) -> bool: return not Profiles.owns(d))


func _process(_delta: float) -> void:
	var paused := get_tree().paused
	if paused and not _was_paused:
		stop_shaking()
	_was_paused = paused
	if not paused:
		return
	for device: int in _devices:
		for index in Bindings.BUTTONS:
			if Input.is_joy_button_pressed(device, index):
				_muted[[device, index]] = true


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		in_use = false
	elif event is InputEventJoypadButton:
		_devices[event.device] = true
		if event.pressed:
			in_use = in_use or not Profiles.owns(event.device)
			_press(Bindings.code_of(event))
		else:
			_muted.erase([event.device, event.button_index])
	elif event is InputEventJoypadMotion:
		_devices[event.device] = true
		if absf(event.axis_value) > TOUCHED:
			in_use = true
		for side: String in ["-", "+"]:
			var code := "a%d%s" % [event.axis, side]
			var push: float = event.axis_value * (-1.0 if side == "-" else 1.0)
			var key := "%d/%s" % [event.device, code]
			if push > HOLD and not _pushed.has(key):
				_pushed[key] = true
				_press(code)
			elif push < LET_GO:
				_pushed.erase(key)


func _press(code: String) -> void:
	if get_tree().paused:
		return
	var action := Bindings.owner_of(code)
	if action != "":
		pressed.emit(action)


func _on_connection_changed(device: int, connected: bool) -> void:
	if connected or not _devices.has(device):
		return
	Input.stop_joy_vibration(device)
	_devices.erase(device)
	for key: String in _pushed.keys():
		if key.begins_with("%d/" % device):
			_pushed.erase(key)
	for key: Array in _muted.keys():
		if key[0] == device:
			_muted.erase(key)
	in_use = in_use and not _devices.is_empty()
	# Vô lăng rút ra thì wheel.gd báo, bằng câu khác.
	if not Profiles.owns(device):
		lost.emit()
