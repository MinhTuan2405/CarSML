extends Node
## Chụp ảnh trong game: godot --path game -- --shot <thư mục> [close|drive]
##   (không ghi gì)  4 góc mẫu ở điểm đầu, in FPS từng góc; kèm ảnh cận ba gương
##   close           cận cảnh từng phần của xe
##   drive           tài xế máy lái hết tuyến, chụp ở vài mốc; chạy cùng --fixed-fps để nhanh và lặp lại được

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")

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

const WARMUP := 100
const CLOSE_WARMUP := 15

var _main: Node3D
var _camera := Camera3D.new()
var _dir := ""
var _mode := ""
var _views := []
var _index := 0
var _frame := 0
var _time := 0.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_dir = args[args.find("--shot") + 1]
	_mode = args[-1] if args[-1] in ["close", "drive"] else ""
	_main = Main.instantiate()
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	if _mode == "drive":
		var pilot := Autopilot.new(_main.path, _main.traffic)
		pilot.target_kmh = 100.0
		_main.car.driver = pilot
		return
	# Xe đứng yên ở điểm đầu, các xe khác đứng đúng chỗ ban đầu để ảnh lần nào cũng giống nhau.
	_main.traffic.running = false
	_main.hud.visible = false
	_views = CLOSEUPS if _mode == "close" else VIEWS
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


func _save_mirrors(prefix: String) -> void:
	for v: SubViewport in _main.mirrors.viewports:
		_save(v, prefix + v.name, true)


## Ảnh trong SubViewport là hình camera nhìn ra sau; lật ngang để giống hình trong gương.
func _save(viewport: Viewport, file: String, flip := false) -> void:
	var image := viewport.get_texture().get_image()
	if flip:
		image.flip_x()
	image.save_png("%s/%s.png" % [_dir, file])
