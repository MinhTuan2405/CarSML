extends Camera3D
## Góc nhìn ghế lái. Đặt làm con của xe. Đổi góc và camera ngoài là V01-09.

const Layers := preload("res://world/layers.gd")

const EYE := Vector3(-0.383, 1.14, 0.03)
const LOOK := Vector3(-0.17, -0.1, 0)
const FOV := 64.0


func _ready() -> void:
	near = 0.03
	far = 2500
	cull_mask = Layers.MAIN_CAMERA
	seat()
	current = true


func seat() -> void:
	position = EYE
	rotation = LOOK
	fov = FOV
