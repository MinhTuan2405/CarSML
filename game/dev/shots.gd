extends Node
## Chụp ảnh trong game: godot --path game -- --shot <thư mục> [close|drive|gauges|camera|body|manual|lights|seat|chase|shifter|roads|signs|town|gps|route]
##   (không ghi gì)  4 góc mẫu ở điểm đầu, in FPS từng góc; kèm ảnh cận ba gương
##   close           cận cảnh từng phần của xe
##   drive           tài xế máy lái hết tuyến, chụp ở vài mốc; chạy cùng --fixed-fps để nhanh và lặp lại được
##   gauges          góc ghế lái lúc 0, 60, 100 km/h, lúc lùi và lúc đánh lái; in số của lõi và số trên bảng để so với ảnh
##   camera          góc nhìn ngoài xe, lúc đổi góc, nhìn quanh, hướng dẫn phím; nằm ở camera_shots.gd, chạy cùng --fixed-fps 60
##   body            thân xe chúi, ngóc, nghiêng theo hệ treo; nằm ở body_shots.gd, chạy cùng --fixed-fps 60
##   manual          đồng hồ và câu nhắc của xe số sàn; nằm ở manual_shots.gd, chạy cùng --fixed-fps 60
##   lights          từng đèn lúc trời tối và ban ngày, gạt mưa, đèn báo; nằm ở light_shots.gd, chạy cùng --fixed-fps 60
##   seat            ba tư thế ghế, gương trước và sau khi chỉnh, màn hình chỉnh; nằm ở seat_shots.gd, chạy cùng --fixed-fps 60
##   chase           camera sau xe cạnh cột, dưới giá long môn, sát hộ lan, lúc đổi góc; nằm ở chase_shots.gd, chạy cùng --fixed-fps 60
##   roads           mạng đường thử nhìn từ trên và từ ghế lái ở từng nút giao; nằm ở roads_shots.gd, chạy cùng --fixed-fps 60
##   signs           biển báo và đèn tín hiệu; nằm ở signs_shots.gd, chạy cùng --fixed-fps 60
##   gps             màn hình GPS từ ghế lái và cận cảnh ở từng trạng thái, HUD sau xe; nằm ở gps_shots.gd, chạy cùng --fixed-fps 60
##   town            ngã tư đô thị mẫu; nằm ở town_shots.gd
##   route           tuyến đang chơi, từ bãi đỗ tới đích; nằm ở route_shots.gd, chạy cùng --fixed-fps 60
##   density         cùng một góc ở bốn mức mật độ giao thông; nằm ở density_shots.gd, chạy cùng --fixed-fps 60
##   lessons         sân tập và năm bài đang tập; nằm ở lessons_shots.gd, chạy cùng --fixed-fps 60
##   hud             HUD lúc lái ở ba cỡ cửa sổ, ngày và đêm; nằm ở hud_shots.gd, chạy cùng --fixed-fps 60
##   scenario        tình huống bất ngờ từ ghế lái và từ trên cao; nằm ở scenario_shots.gd, chạy cùng --fixed-fps 60
##   quality         cùng một góc ở ba mức đồ họa; nằm ở quality_shots.gd, chạy cùng --fixed-fps 60
##   shifter         cần số ở từng số, số sàn và tự động; nằm ở shifter_shots.gd, chạy cùng --fixed-fps 60

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const GaugeDriver := preload("res://dev/gauge_driver.gd")

## [tên, vị trí máy ảnh so với gốc xe, góc quay hoặc điểm nhìn, góc mở]. Mũi xe về -Z, ghế lái ở -X.
const VIEWS := [
	["cabin", Vector3(-0.383, 1.14, 0.03), Vector3(-0.17, -0.1, 0), 64.0],
	["cabin2", Vector3(-0.383, 1.14, 0.03), Vector3(-0.14, 0.32, 0), 58.0],
	["guong_phai", Vector3(-0.383, 1.14, 0.03), Vector3(-0.1, -1.0, 0), 40.0],
	["ngoai", Vector3(-3.4, 1.3, -5.4), null, 42.0],
	["sau", Vector3(-1.2, 2.2, 7.5), null, 50.0],
]
const CLOSEUPS := [
	["dau_thang", Vector3(0, 0.95, -6.6), Vector3(0, 0.62, -2.3), 26.0],
	["dau_goc", Vector3(-3.0, 1.25, -5.0), Vector3(-0.1, 0.62, -1.5), 32.0],
	["den_truoc", Vector3(-1.35, 0.95, -3.2), Vector3(-0.68, 0.7, -2.15), 32.0],
	["duoi_thang", Vector3(0, 1.0, 6.6), Vector3(0, 0.68, 2.3), 26.0],
	["duoi_goc", Vector3(-3.0, 1.35, 5.0), Vector3(-0.1, 0.65, 1.5), 32.0],
	["den_sau", Vector3(-1.35, 1.05, 3.2), Vector3(-0.68, 0.78, 2.15), 32.0],
	["cua_ngoai", Vector3(-2.5, 1.25, -0.95), Vector3(-0.9, 0.78, -0.25), 42.0],
	["tam_cua", Vector3(-0.2, 1.05, 0.1), Vector3(-0.85, 0.7, -0.38), 62.0],
	["dau_xe", Vector3(-0.45, 0.85, -3.7), Vector3(0, 0.6, -2.4), 34.0],
	["luoi_tan_nhiet", Vector3(-0.12, 0.72, -3.0), Vector3(0, 0.64, -2.42), 40.0],
	["duoi_xe", Vector3(-0.7, 1.15, 4.0), Vector3(0, 0.7, 2.3), 42.0],
	["nap_cop", Vector3(0.1, 1.0, 3.1), Vector3(0.1, 0.82, 2.35), 45.0],
	["vo_lang", Vector3(-0.383, 1.02, -0.05), Vector3(-0.383, 0.81, -0.6), 50.0],
	["tap_lo", Vector3(-0.05, 1.12, 0.0), Vector3(0.05, 0.82, -0.8), 62.0],
	["tru_a", Vector3(-0.383, 1.14, 0.03), Vector3(-0.72, 1.12, -0.75), 50.0],
	["mam_banh", Vector3(-1.95, 0.5, -1.85), Vector3(-0.88, 0.36, -1.58), 40.0],
	["guong", Vector3(-1.55, 1.2, -1.25), Vector3(-0.93, 1.03, -0.58), 34.0],
	["guong_trong", Vector3(-0.383, 1.14, 0.03), Vector3(0.0, 1.25, -0.4), 22.0],
	["guong_trai", Vector3(-0.383, 1.14, 0.03), Vector3(-0.9, 1.05, -0.55), 24.0],
	["nut_kinh", Vector3(-0.5, 0.98, -0.2), Vector3(-0.74, 0.7, -0.42), 40.0],
	["ghe", Vector3(0.05, 1.2, -0.75), Vector3(-0.3, 0.75, 0.2), 65.0],
]
## Lý trình chụp khi lái dọc đường: tên, s.
const MARKS := [["1_diem_dau", 520.0], ["2_gia_long_mon", 600.0], ["3_cong_phai", 1500.0], ["4_dinh_doc", 1760.0], ["5_cong_trai", 2250.0], ["6_bao_diem_cuoi", 2570.0], ["7_diem_cuoi", 3060.0], ["8_da_den", 3108.0]]

## Các đoạn của GaugeDriver cần chụp: [đoạn, tên ảnh].
const GAUGE_SHOTS := {"dung": "0_kmh", "60": "60_kmh", "100": "100_kmh", "lui": "lui_r"}

const WARMUP := 100
const CLOSE_WARMUP := 15

var _main: Node3D
## Chỉ có ở các góc chụp đứng yên; tạo sẵn mà không gắn vào cây thì Godot báo rò lúc thoát.
var _camera: Camera3D
var _dir := ""
var _mode := ""
var _views := []
var _index := 0
var _frame := 0
var _time := 0.0
var _taken := {}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_dir = args[args.find("--shot") + 1]
	_mode = args[-1] if args[-1] in ["close", "drive", "gauges"] else ""
	if args[-1] in ["camera", "body", "manual", "chase", "shifter", "roads", "signs", "town", "gps", "route", "quality", "density", "traffic", "scenario", "lessons", "hud"]:
		set_process(false)
		add_child(load("res://dev/%s_shots.gd" % args[-1]).new(_dir))
		return
	if args[-1] == "seat":
		set_process(false)
		add_child(load("res://dev/seat_shots.gd").new(_dir))
		return
	if args[-1] == "lights":
		set_process(false)
		add_child(load("res://dev/light_shots.gd").new(_dir))
		return
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	if _mode == "drive":
		var pilot := Autopilot.new(_main.path, _main.traffic)
		pilot.target_kmh = 100.0
		_main.car.driver = pilot
		return
	if _mode == "gauges":
		_main.traffic.free()
		_main.set_process(false)
		_main.car.driver = GaugeDriver.new(_main.path)
		return
	# Xe đứng yên ở điểm đầu, các xe khác đứng đúng chỗ ban đầu để ảnh lần nào cũng giống nhau.
	_main.traffic.running = false
	_main.hud.visible = false
	_views = CLOSEUPS if _mode == "close" else VIEWS
	_camera = Camera3D.new()
	_main.car.add_child(_camera)
	_camera.near = _main.camera.near
	_camera.far = _main.camera.far
	_camera.cull_mask = _main.camera.cull_mask
	_camera.current = true
	if _mode == "close":
		_fine_quality()
	_aim()


func _aim() -> void:
	var v: Array = _views[_index]
	var p: Vector3 = v[1]
	_main.car.set_seen_from_inside(absf(p.x) < 0.8 and absf(p.z) < 1.2)
	_camera.position = v[1]
	_camera.fov = v[3]
	if _mode == "close":
		_look_at(v[2])
	elif v[2] == null:
		_look_at(Vector3(0, 0.75, 0))
	else:
		_camera.rotation = v[2]


func _look_at(point: Vector3) -> void:
	_camera.look_at(_main.car.global_transform * point)


## SSAO mặc định tính thô nên mép bị răng cưa. Cận cảnh nâng lên để soi đúng lưới xe.
func _fine_quality() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_8X
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_ULTRA, false, 0.5, 4, 50, 300)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_ULTRA, false, 0.5, 4, 50, 300)


func _process(delta: float) -> void:
	if _mode == "drive":
		_drive()
		return
	if _mode == "gauges":
		_gauges()
		return
	_frame += 1
	if _frame > 30:
		_time += delta
	if _frame < (CLOSE_WARMUP if _mode == "close" else WARMUP):
		return
	var v: Array = _views[_index]
	if _mode != "close":
		print("@@FPS %s %.1f draw %d tri %d" % [v[0], (_frame - 30) / _time,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	_save(get_viewport(), v[0])
	if _index == 0:
		_save_mirrors("")
	_index += 1
	_frame = 0
	_time = 0.0
	if _index == _views.size():
		get_tree().quit()
	else:
		_aim()


func _drive() -> void:
	if _main.place.x < MARKS[_index][1]:
		return
	print("@@mốc %s s=%.0f %.0f km/h" % [MARKS[_index][0], _main.place.x, _main.car.state.speed_kmh])
	_save(get_viewport(), MARKS[_index][0])
	_save_mirrors(MARKS[_index][0] + "_")
	_index += 1
	if _index == MARKS.size():
		get_tree().quit()


## Khung hình đang vẽ dùng đúng trạng thái vừa in, nên chờ vẽ xong mới lưu.
func _gauges() -> void:
	var driver: GaugeDriver = _main.car.driver
	if driver.finished:
		set_process(false)
		# Đánh lái hết sang phải lúc đứng yên để xem chiều quay của vô lăng.
		_main.car.driver = null
		_main.car.get("_sim").call("set_input", 0.0, 1.0, 0.25, 0.0)
		await get_tree().create_timer(2.0).timeout
		await _save_gauges("lai_phai")
		get_tree().quit()
	elif driver.settled and GAUGE_SHOTS.has(driver.phase) and not _taken.has(driver.phase):
		_taken[driver.phase] = true
		_save_gauges(GAUGE_SHOTS[driver.phase])


func _save_gauges(file: String) -> void:
	await RenderingServer.frame_post_draw
	var state: Dictionary = _main.car.state
	print("@@%s lõi: %.1f km/h, %.0f v/ph, %s%d, %.1f l, %.0f m, vô lăng %.0f° (dương là trái), bánh trước %.1f° | bảng: %s" % [file, state.speed_kmh, state.rpm,
		state.selector, state.gear, state.fuel_l, state.distance_m, rad_to_deg(state.steering_wheel), rad_to_deg(state.wheel_steer[0]), _main.car.dashboard.reading()])
	_save(get_viewport(), file)


func _save_mirrors(prefix: String) -> void:
	for v: SubViewport in _main.mirrors.viewports:
		_save(v, prefix + v.name, true)


## Ảnh trong SubViewport là hình camera nhìn ra sau; lật ngang để giống hình trong gương.
func _save(viewport: Viewport, file: String, flip := false) -> void:
	var image := viewport.get_texture().get_image()
	if flip:
		image.flip_x()
	image.save_png("%s/%s.png" % [_dir, file])
