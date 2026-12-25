extends Node
## Vô lăng, bàn đạp, cần chữ H khi lái (V06-04). keyboard.gd giữ một node này và hỏi nó mỗi khung hình; số đọc và cân chỉnh ở wheel_profiles.gd.
## Khác tay cầm: góc vô lăng đi thẳng sang góc vô lăng trong xe, không làm mượt, không giới hạn theo tốc độ. Nút trên vô lăng thì đi
## chung đường với nút tay cầm (gamepad.gd). Cần tuần tự là hai nút, gán cho "Lên một số", "Xuống một số".
##
## Chưa có phản hồi lực: Godot 4.8 chỉ có rung kiểu tay cầm (`Input.start_joy_vibration`). Mô-men để nối sau này là `steering_torque`
## trong `CarSim.get_state()`.

const Profiles := preload("res://input/wheel_profiles.gd")

## Rút một thiết bị đã cân chỉnh.
signal lost(title: String)
## Cắm một thiết bị mà Godot không biết là tay cầm và người chơi chưa cân chỉnh.
signal unknown(title: String)

## Người chơi vừa lái bằng phím thì vô lăng phải xoay quá mức này (độ) mới giành lại lái.
const TAKES_OVER := 3.0

## Góc vô lăng lúc người chơi chuyển sang phím, NAN là đang lái bằng vô lăng.
var _left_at := NAN
## Tên của thiết bị đang cắm; rút rồi thì không hỏi được nữa.
var _titles := {}


func _init() -> void:
	# Cả khi tạm dừng: trục vẫn báo, và không được lọt vào menu.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	Input.joy_connection_changed.connect(_on_connection_changed)
	_on_connection_changed(-1, true)


func pedal(action: String) -> float:
	return Profiles.pedal(action)


## Bàn đạp côn, -1 là không có.
func clutch() -> float:
	return Profiles.pedal("clutch") if Profiles.holder("clutch") >= 0 else -1.0


## Số mà cần chữ H đang ở, xem `lever` của wheel_profiles.gd.
func lever() -> String:
	return Profiles.lever()


## Lái, -1..1, để vô lăng trong xe ở đúng góc của vô lăng thật; quá góc hết lái của xe thì giữ ở hết lái. `other` là người chơi đang lái
## bằng phím hay cần. NAN là không lái bằng vô lăng.
func steer(state: Dictionary, other: bool) -> float:
	var angle := Profiles.angle()
	if is_nan(angle):
		_left_at = NAN
		return NAN
	if other:
		_left_at = angle
	elif not is_nan(_left_at) and absf(angle - _left_at) > TAKES_OVER:
		_left_at = NAN
	return clampf(deg_to_rad(angle) / state.steering_wheel_max, -1.0, 1.0) if is_nan(_left_at) else NAN


## Giữ trục và nút số của thiết bị đã cân chỉnh cho riêng mình: xoay vô lăng không được đi giữa các nút của menu, vào số không được
## thành nút A.
func _input(event: InputEvent) -> void:
	Profiles.note(event)
	if belongs(event):
		get_viewport().set_input_as_handled()


static func belongs(event: InputEvent) -> bool:
	return (event is InputEventJoypadMotion and Profiles.owns(event.device)) or (event is InputEventJoypadButton and Profiles.is_gear(event.device, event.button_index))


func _on_connection_changed(device: int, connected: bool) -> void:
	var was := Profiles.owns(device)
	Profiles.refresh()
	if not connected and was and not Profiles.owns(device):
		lost.emit(_titles.get(device, ""))
	elif connected and device >= 0 and not was and not Profiles.owns(device) and not Input.is_joy_known(device):
		unknown.emit(Profiles.title_of(device))
	_titles.clear()
	for d: int in Profiles.connected():
		_titles[d] = Profiles.title_of(d)
