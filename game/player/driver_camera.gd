extends RefCounted
## Góc nhìn ghế lái, tính trong hệ tọa độ của xe: mắt tài xế, quay đầu trái, phải, sau. player/car_camera.gd dùng góc này.

enum Look { AHEAD, LEFT, RIGHT, BACK }

const Glide := preload("res://player/glide.gd")

const EYE := Vector3(-0.383, 1.14, 0.03)
## Cúi nhẹ xuống táp-lô khi nhìn thẳng.
const PITCH := -0.17
const FOV := 64.0
## Hướng quay đầu, độ, dương là sang trái. Nhìn sau là quay qua vai phải nên số âm.
const YAW := {Look.AHEAD: -5.7, Look.LEFT: 78.0, Look.RIGHT: -72.0, Look.BACK: -170.0}
## Ngoái ra sau thì người nghiêng vào giữa xe, để nhìn lọt giữa hai ghế trước thay vì đập mặt vào tựa đầu.
const LEAN := Vector3(0.36, 0.07, -0.08)
const LEAN_FROM := 85.0
const TURN_SPEED := 9.0

var _yaw := Glide.new(YAW[Look.AHEAD], TURN_SPEED)


## Vị trí mắt so với xe.
func view(look: Look, delta: float) -> Transform3D:
	var yaw := _yaw.follow(YAW[look], delta)
	var turned := smoothstep(0.0, 60.0, absf(yaw - YAW[Look.AHEAD]))
	var lean := smoothstep(LEAN_FROM, absf(YAW[Look.BACK]), -yaw)
	var turn := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, PITCH * (1.0 - 0.45 * turned))
	return Transform3D(turn, EYE + LEAN * lean)
