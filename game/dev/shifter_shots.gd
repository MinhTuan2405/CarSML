extends "res://dev/test_steps.gd"
## Ảnh cần số ở từng số: số sàn R, mo, 1-6 rồi số tự động P R N D S M. Chụp: --shot <thư mục> shifter
## <số>.png là góc nhìn của tài xế liếc xuống cần số; ghep_so_san.png, ghep_tu_dong.png ghép cận cảnh mọi số; cabin_*.png là góc
## nhìn thẳng mặc định.

const Main := preload("res://main.tscn")
const Seat := preload("res://player/seat.gd")

const LEVER := Vector3(-0.052, 0.66, -0.49)
const CLOSE := Vector3(-0.16, 1.06, -0.22)
const TILE := Vector2i(640, 540)


## Giữ phanh và côn, xin số cần chụp ở mọi khung hình tới khi được.
class Holder:
	var gear := ""

	func drive(car: Node3D, _delta: float) -> Dictionary:
		var s: Dictionary = car.state
		var now: String = s.selector
		if s.manual:
			now = "R" if s.gear < 0 else ("N" if s.gear == 0 else str(s.gear))
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "clutch": 1.0, "gear": gear if gear != now else ""}


var _dir := ""
var _car: Node3D
var _camera := Camera3D.new()
var _holder := Holder.new()


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	Settings.set_value("gearbox", "manual")
	var main: Node3D = Main.instantiate()
	main.road = "cao_toc_mau"
	add_child(main)
	main.traffic.free()
	main.set_process(false)
	main.hud.visible = false
	_car = main.car
	_car.driver = _holder
	_car.add_child(_camera)
	_camera.near = main.camera.near
	_camera.far = main.camera.far
	_camera.cull_mask = main.camera.cull_mask
	await seconds(1.5)
	await _sheet(main, "so_san", ["R", "N", "1", "2", "3", "4", "5", "6"])
	Settings.set_value("gearbox", "auto")
	await seconds(0.5)
	await _sheet(main, "tu_dong", ["P", "R", "N", "D", "S", "+"])
	get_tree().quit()


func _sheet(main: Node3D, title: String, gears: Array) -> void:
	var columns := ceili(gears.size() / 2.0)
	var sheet := Image.create(TILE.x * columns, TILE.y * 2, false, Image.FORMAT_RGB8)
	for i in gears.size():
		_holder.gear = gears[i]
		# "+" là sang tự chọn số; xin một lần thôi.
		await frames(2)
		if gears[i] == "+":
			_holder.gear = ""
		await seconds(0.6)
		var s: Dictionary = _car.state
		var shown: String = "M" if gears[i] == "+" else gears[i]
		print("@@ %s số %s: lõi %s%d, cần ở ô %s" % [title, shown, s.selector, s.gear, _car.shifter.at])
		_look(CLOSE, 24.0)
		var close := await _shot()
		var tile := close.get_region(Rect2i((close.get_size() - Vector2i(1280, 1080)) / 2, Vector2i(1280, 1080)))
		tile.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
		tile.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(tile, Rect2i(Vector2i.ZERO, TILE), Vector2i(i % columns, i / columns) * TILE)
		_look(Seat.EYE, 50.0)
		(await _shot()).save_png("%s/%s_%s.png" % [_dir, title, shown])
	sheet.save_png("%s/ghep_%s.png" % [_dir, title])
	main.camera.current = true
	(await _shot()).save_png("%s/cabin_%s.png" % [_dir, title])


func _look(from: Vector3, fov: float) -> void:
	_camera.current = true
	_camera.fov = fov
	_camera.position = from
	_camera.look_at(_car.global_transform * LEVER)


func _shot() -> Image:
	await frames(6)
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()
