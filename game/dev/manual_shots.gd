extends "res://dev/test_steps.gd"
## Ảnh đồng hồ và câu nhắc của xe số sàn: máy tắt, đang chạy số 3, chết máy; và số S của xe tự động.
## Chụp: --shot <thư mục> manual

const Main := preload("res://main.tscn")

var _dir := ""
var _car: Node3D


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	Settings.set_value("gearbox", "manual")
	for id: String in ["aid_clutch", "aid_start", "aid_stall", "aid_hill", "aid_shift"]:
		Settings.set_value(id, false)
	var main: Node3D = Main.instantiate()
	main.road = "cao_toc_mau"
	add_child(main)
	main.traffic.free()
	main.set_process(false)
	_car = main.car
	await seconds(1.5)
	key(KEY_W, true)
	await seconds(0.5)
	await _save("so_san_may_tat")
	key(KEY_W, false)
	key(KEY_CTRL, true)
	await seconds(0.3)
	await tap(KEY_X)
	await seconds(1.5)
	for gear in 3:
		key(KEY_W, false)
		key(KEY_CTRL, true)
		await seconds(0.2)
		await tap(KEY_E)
		key(KEY_W, true)
		key(KEY_CTRL, false)
		await seconds(2.0)
	await _save("so_san_so_3")
	key(KEY_W, false)
	key(KEY_S, true)
	await wait_for(func() -> bool: return _car.state.engine == "stalled", 8.0)
	await seconds(0.5)
	await _save("so_san_chet_may")
	Settings.set_value("gearbox", "auto")
	main.keyboard.gear_assist = false
	await seconds(0.6)
	await tap(KEY_X)
	await seconds(1.2)
	await tap(KEY_4)
	await tap(KEY_4)
	key(KEY_S, false)
	key(KEY_W, true)
	await seconds(2.0)
	await _save("tu_dong_so_s")
	get_tree().quit()


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	var s: Dictionary = _car.state
	print("@@ %s lỗi=%d | %s %s%d %.0f km/h %.0f v/ph" % [file, error, s.engine, s.selector, s.gear, s.speed_kmh, s.rpm])
