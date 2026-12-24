extends "res://dev/test_steps.gd"
## Chụp camera sau xe (cần GPU), bằng phím giả: cạnh cột đèn, dưới giá long môn, sát hộ lan, lúc đổi góc,
## tốc độ và số ở 0 và 100 km/h. Chạy:
##   xvfb-run -a -s '-screen 0 1920x1080x24' godot --path game --resolution 1920x1080 --fixed-fps 60 -- --shot <thư mục> chase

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
	_press_c()
	await seconds(1.0)
	await _save("hud_0_kmh")
	await _parked("canh_cot_den", 818.0, _main.path.lane_center(1), 0.0, 0)
	await _parked("canh_cot_den_nhin_phai", 818.0, _main.path.lane_center(1), 0.0, KEY_PERIOD)
	await _parked("sat_ho_lan", 1500.0, _main.path.rail_face - 1.1, 0.0, 0)
	await _parked("sat_ho_lan_cheo", 1500.0, _main.path.rail_face - 2.5, 40.0, 0)
	await _parked("duoi_gia_long_mon", 634.0, _main.path.lane_center(1), 0.0, 0)
	await _parked("ben_canh_bien", 2093.0, _main.path.lane_center(3), 0.0, 0)
	_main.restart()
	var pilot := Autopilot.new(_main.path, null)
	pilot.target_kmh = 100.0
	_main.car.driver = pilot
	await wait_for(func() -> bool: return _main.car.state.speed_kmh > 99.0, 60.0)
	await seconds(2.0)
	await _save("hud_100_kmh")
	# Ba khung giữa chừng mỗi chiều: đang tối dần, vừa đổi chỗ (tối hẳn), đang sáng lại.
	for way: String in ["vao_trong", "ra_ngoai"]:
		_press_c()
		for step: Array in [["toi_dan", 5], ["doi_cho", 4], ["sang_lai", 6]]:
			await frames(step[1])
			await _save("chuyen_%s_%s" % [way, step[0]])
		await seconds(1.0)
	get_tree().quit()


func _parked(file: String, s: float, x: float, yaw: float, look: Key) -> void:
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	var start: Transform3D = _main.path.upright(s, x)
	start.basis = start.basis * Basis(Vector3.UP, deg_to_rad(yaw))
	_main.car.reset(start)
	_main._track()
	_main.camera.snap()
	if look:
		key(look, true)
	await seconds(1.5)
	await _save(file)
	if look:
		key(look, false)


func _press_c() -> void:
	key(KEY_C, true)
	key(KEY_C, false)


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	print("@@ảnh %s cam=%s tối %.2f lệnh vẽ %d, lõi %.1f km/h" % [file, _main.camera.position, _main.camera.cover,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), _main.car.state.speed_kmh])
