extends Node
## Ảnh thân xe chuyển động theo hệ treo, máy ảnh không nghiêng theo xe: đứng yên, phanh gấp từ 100 km/h, tăng tốc, cua phải ở 80 km/h,
## và góc ghế lái lúc phanh, lúc cua. In kèm góc chúi, góc nghiêng, tải bánh của đúng khung hình đó.
##   godot --path game --fixed-fps 60 -- --shot <thư mục> body

const Main := preload("res://main.tscn")

const START := 560.0
## Bên phải xe: bên trái vướng dải phân cách.
const SIDE := Vector3(6.2, 0.55, 0.0)
const BEHIND := Vector3(0.0, 0.75, 6.4)

var _dir: String
var _main: Node3D
var _car: Node3D
var _camera := Camera3D.new()
var _controls := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "D"}


func _init(dir: String) -> void:
	_dir = dir


func drive(_car_node: Node3D, _delta: float) -> Dictionary:
	return _controls.duplicate()


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_main.traffic.free()
	_main.set_process(false)
	_main.hud.visible = false
	_main.keyboard.set_process_unhandled_key_input(false)
	_car = _main.car
	_car.driver = self
	add_child(_camera)
	_camera.fov = 44.0
	_camera.near = _main.camera.near
	_camera.far = _main.camera.far
	_camera.cull_mask = _main.camera.cull_mask
	_place(1)
	await _wait(1.5)
	await _shoot("dung_yen", SIDE)
	await _shoot("dung_yen_sau", BEHIND)
	_controls.merge({"throttle": 1.0, "brake": 0.0, "gear": ""}, true)
	await _wait(1.0)
	await _shoot("tang_toc", SIDE)
	while _car.state.speed_kmh < 100.0:
		await get_tree().process_frame
	_controls.merge({"throttle": 0.0, "brake": 1.0}, true)
	await _wait(0.8)
	await _shoot("phanh_gap", SIDE)
	await _shoot("phanh_gap_ghe_lai", Vector3.ZERO)
	_place(1)
	await _wait(1.0)
	_controls.merge({"throttle": 1.0, "brake": 0.0, "gear": ""}, true)
	while _car.state.speed_kmh < 80.0:
		await get_tree().process_frame
	_controls.merge({"throttle": 0.3, "steer": 0.13}, true)
	await _wait(0.75)
	await _shoot("cua_phai", BEHIND)
	await _shoot("cua_phai_ghe_lai", Vector3.ZERO)
	get_tree().quit()


func _place(lane: int) -> void:
	_controls = {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "D"}
	_car.reset(_main.path.upright(START, _main.path.lane_center(lane)))


func _wait(t: float) -> void:
	for i in roundi(t * 60):
		await get_tree().process_frame


## `eye` tính theo hướng ngang của xe; bằng 0 là góc ghế lái của người chơi.
func _shoot(file: String, eye: Vector3) -> void:
	if eye == Vector3.ZERO:
		_main.camera.make_current()
		_car.set_seen_from_inside(true)
	else:
		_camera.make_current()
		_car.set_seen_from_inside(false)
		var flat := Basis(Vector3.UP, _car.global_basis.get_euler().y)
		var at := _car.global_position
		at.y = _main.path.ground(_main.path.locate(at).x, 0.0)
		_camera.look_at_from_position(at + flat * eye, at + Vector3.UP * 0.62)
	await RenderingServer.frame_post_draw
	var s: Dictionary = _car.state
	print("@@%s %.1f km/h, chúi %.2f độ, nghiêng phải %.2f độ, tải bánh %s N, treo %s mm" % [file, s.speed_kmh, -rad_to_deg(s.pitch), rad_to_deg(s.roll),
		Array(s.wheel_load).map(func(v: float) -> int: return roundi(v)), Array(s.wheel_travel).map(func(v: float) -> int: return roundi(v * 1000))])
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
