extends "res://dev/test_steps.gd"
## Chụp camera của người chơi khi lái thật, bằng phím giả (cần GPU):
##   xvfb-run -a -s '-screen 0 1920x1080x24' godot --path game --resolution 1920x1080 --fixed-fps 60 -- --shot <thư mục> camera

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")

var _dir: String
var _main: Node3D


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	await _on_road()
	await _by_rail()
	await _screens()
	get_tree().quit()


func _on_road() -> void:
	var pilot := Autopilot.new(_main.path, _main.traffic)
	pilot.target_kmh = 82.0
	_main.car.driver = pilot
	await wait_for(func() -> bool: return _main.car.state.speed_kmh > 78.0, 40.0)
	await _look_around("trong_xe")
	key(KEY_C, true)
	key(KEY_C, false)
	for i in 5:
		await frames(4)
		await _save("chuyen_goc_%d" % (i + 1))
	await seconds(1.5)
	await _save("ngoai_chay_thang")
	_save_mirrors("ngoai_")
	await _look_around("ngoai")


func _look_around(prefix: String) -> void:
	for look: Array in [["trai", KEY_COMMA], ["phai", KEY_PERIOD], ["sau", KEY_SLASH]]:
		key(look[1], true)
		await seconds(1.6)
		await _save("%s_nhin_%s" % [prefix, look[0]])
		key(look[1], false)
		await seconds(1.6)


## Đuôi xe quay ra hộ lan: chỗ camera phải lại gần nhất.
func _by_rail() -> void:
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	for c: Array in [["sat_ho_lan_doc", 0.0, 1.1], ["sat_ho_lan_cheo", 40.0, 2.5], ["sat_ho_lan_vuong_goc", 90.0, 2.6]]:
		var start: Transform3D = _main.path.upright(1500.0, _main.path.rail_face - c[2])
		start.basis = start.basis * Basis(Vector3.UP, deg_to_rad(c[1]))
		_main.car.reset(start)
		_main._track()
		_main.camera.snap()
		await seconds(1.0)
		await _save(c[0])


func _screens() -> void:
	key(KEY_C, true)
	key(KEY_C, false)
	_main.restart()
	_main.car.driver = _main.keyboard
	_main.keyboard.gear_assist = false
	await seconds(2.0)
	key(KEY_W, true)
	await seconds(0.5)
	await _save("cau_nhac")
	key(KEY_W, false)
	await tap(KEY_F1)
	await _save("huong_dan_phim")


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	print("@@ảnh %s cam=%s" % [file, _main.camera.position])


func _save_mirrors(prefix: String) -> void:
	for v: SubViewport in _main.mirrors.viewports:
		var image := v.get_texture().get_image()
		image.flip_x()
		image.save_png("%s/%s%s.png" % [_dir, prefix, v.name])
