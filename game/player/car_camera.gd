extends Camera3D
## Camera của người chơi: một camera duy nhất, trượt giữa góc ghế lái (driver_camera.gd) và góc theo sau xe
## (chase_camera.gd) nên đổi góc không bao giờ nhảy hình. Là con của xe để chạy sau khi xe đã tới vị trí của khung hình này.

const Layers := preload("res://world/layers.gd")
const DriverCamera := preload("res://player/driver_camera.gd")
const Glide := preload("res://player/glide.gd")
const ChaseCamera := preload("res://player/chase_camera.gd")

## Độ nhanh khi đổi góc, 1/s: khoảng 1 giây thì xong.
const SWITCH_SPEED := 5.0
## Đi vòng qua nóc: điểm kéo đường đi lên cao, so với xe.
const OVER_ROOF := Vector3(-0.3, 2.9, 0.3)
## Mắt cao hơn mức này (dưới trần xe một chút) là đã ra ngoài, phải hiện đủ vỏ xe.
const ROOF := 1.36

## Góc đang chọn. Đổi bằng `switch()`.
var outside := false
## Camera đang ở trong khoang xe hay không; lúc chuyển góc thì đổi khi đi qua trần.
var in_cabin := true
## Đang mở màn hình chỉnh ghế và gương: camera luôn ở ghế lái và nhìn theo `fit_aim`, xem ui/seat_menu.gd. Tắt thì về góc cũ.
var fitting := false
var fit_aim := Vector2.ZERO

var _car: Node3D
## Đối tượng có hàm `look()`, là bàn phím.
var _looker: Object
var _seat := DriverCamera.new()
var _chase: ChaseCamera
## 0 ở ghế lái, 1 ở sau xe.
var _way := Glide.new(0.0, SWITCH_SPEED)


## `traffic` là node chứa các xe khác, con trực tiếp của nó là thân va chạm.
func setup(car: Node3D, looker: Object, traffic: Node) -> void:
	_car = car
	_looker = looker
	var movers: Array[RID] = []
	for body in traffic.get_children():
		if body is CollisionObject3D:
			movers.append(body.get_rid())
	_chase = ChaseCamera.new(movers)
	near = 0.03
	far = 2500
	cull_mask = Layers.MAIN_CAMERA
	car.add_child(self)
	car.set_seen_from_inside(true)
	_place(0.0)
	current = true


## Dùng tư thế ghế này (player/seat.gd).
func use_seat(seat: DriverCamera.Seat) -> void:
	_seat.seat = seat


func switch() -> void:
	outside = not outside


## Đặt camera ngoài ngay vào chỗ của nó, dùng khi xe vừa được đặt lại chỗ khác.
func snap() -> void:
	_chase.snap()


func _process(delta: float) -> void:
	_place(delta)


func _place(delta: float) -> void:
	if fitting:
		transform = _seat.view_fitting(fit_aim, delta)
		fov = DriverCamera.FOV
		_show_shell()
		return
	var look: DriverCamera.Look = _looker.look()
	var seat := _seat.view(look, delta)
	if _way.value == 0.0:
		_chase.snap()
	var goal := 1.0 if outside else 0.0
	var t := _way.follow(goal, delta)
	if absf(t - goal) < 0.001:
		_way.jump(goal)
		t = goal
	if t == 0.0:
		transform = seat
		fov = DriverCamera.FOV
	else:
		var chase := _car.global_transform.affine_inverse() * _chase.view(_car, look, delta)
		var eye := seat.origin.lerp(OVER_ROOF, t).lerp(OVER_ROOF.lerp(chase.origin, t), t)
		transform = Transform3D(seat.basis.slerp(chase.basis.orthonormalized(), t), eye)
		fov = lerpf(DriverCamera.FOV, ChaseCamera.FOV, t)
	_show_shell()


func _show_shell() -> void:
	if (position.y < ROOF) != in_cabin:
		in_cabin = not in_cabin
		_car.set_seen_from_inside(in_cabin)
