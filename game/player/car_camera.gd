extends Camera3D
## Camera của người chơi: một camera duy nhất, ở ghế lái (driver_camera.gd) hoặc theo sau xe (chase_camera.gd). Là con của xe
## để chạy sau khi xe đã tới vị trí của khung hình này.
##
## Mắt tài xế nằm trong thân xe kín, nên mọi đường trượt liền ra ngoài đều cắt qua nóc, kính hay thân xe. Vì vậy đổi góc là
## chuyển cảnh ngắn: màn hình tối dần, camera đổi chỗ ở đúng khung hình tối hẳn (`cover` là 1), rồi sáng lại.

const Layers := preload("res://world/layers.gd")
const DriverCamera := preload("res://player/driver_camera.gd")
const ChaseCamera := preload("res://player/chase_camera.gd")

## Giây để tối hẳn và để sáng lại.
const COVER_SECONDS := 0.12
const REVEAL_SECONDS := 0.2
const COVER_COLOR := Color(0.03, 0.05, 0.08)

## Góc đang chọn. Đổi bằng `switch()`; camera tới nơi sau khi màn hình tối hẳn.
var outside := false
## Camera đang ở ghế lái hay không.
var in_cabin := true
## Màn hình đang bị che bao nhiêu, 0..1.
var cover := 0.0
## Đang mở màn hình chỉnh ghế và gương: camera luôn ở ghế lái và nhìn theo `fit_aim`, xem ui/seat_menu.gd. Tắt thì về góc cũ.
var fitting := false
var fit_aim := Vector2.ZERO

var _car: Node3D
## Đối tượng có hàm `look()`, là bàn phím.
var _looker: Object
var _seat := DriverCamera.new()
var _chase: ChaseCamera
## Góc camera đang đứng, trừ lúc chỉnh ghế.
var _behind := false
var _curtain := ColorRect.new()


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
	var screen := CanvasLayer.new()
	# Dưới chữ của HUD.
	screen.layer = 0
	_curtain.color = COVER_COLOR
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.visible = false
	screen.add_child(_curtain)
	add_child(screen)
	car.add_child(self)
	car.set_seen_from_inside(true)
	_place(0.0)
	current = true


## Dùng tư thế ghế này (player/seat.gd).
func use_seat(seat: DriverCamera.Seat) -> void:
	_seat.seat = seat


func switch() -> void:
	outside = not outside


## Đặt camera ngay vào chỗ của nó, dùng khi xe vừa được đặt lại chỗ khác. Đang đổi góc dở thì xong luôn.
func snap() -> void:
	_chase.snap()
	_behind = outside
	_set_cover(0.0)


func _process(delta: float) -> void:
	_place(delta)


func _place(delta: float) -> void:
	if fitting:
		_set_cover(0.0)
		transform = _seat.view_fitting(fit_aim, delta)
		fov = DriverCamera.FOV
		_show_shell(true)
		return
	if _behind == outside:
		_set_cover(move_toward(cover, 0.0, delta / REVEAL_SECONDS))
	else:
		_set_cover(move_toward(cover, 1.0, delta / COVER_SECONDS))
		if cover == 1.0:
			_behind = outside
			_chase.snap()
	var look: DriverCamera.Look = _looker.look()
	# Đầu tài xế vẫn quay theo phím khi camera ở ngoài, để vào lại là nhìn đúng hướng.
	var seat := _seat.view(look, delta)
	if _behind:
		global_transform = _chase.view(_car, look, delta)
		fov = ChaseCamera.FOV
	else:
		transform = seat
		fov = DriverCamera.FOV
	_show_shell(not _behind)


func _set_cover(to: float) -> void:
	cover = to
	_curtain.visible = to > 0.0
	_curtain.modulate.a = smoothstep(0.0, 1.0, to)


func _show_shell(inside: bool) -> void:
	if inside != in_cabin:
		in_cabin = inside
		_car.set_seen_from_inside(inside)
