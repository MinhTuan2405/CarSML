extends Node
## Chụp ngã tư đô thị mẫu (cần GPU), in số lệnh vẽ và tam giác từng góc:
##   xvfb-run -a -s '-screen 0 1920x1080x24' godot --path game --resolution 1920x1080 -- --shot <thư mục> town
## Biến môi trường TOWN_VIEWS=ten1,ten2 để chỉ chụp vài góc.

const TownSample := preload("res://dev/town_sample.gd")

const EYE := Vector3(-0.383, 1.095, 0.03)
const WARMUP := 45

## [tên, trong xe hay không, vị trí, điểm nhìn, góc mở, xe lùi lại so với vạch dừng (m)]. Trong xe thì vị trí tính theo xe đang dừng ở vạch, không thì theo cảnh.
const VIEWS := [
	["1_ghe_lai", true, EYE, Vector3(-1.4, -1.5, -20), 64.0, 9.0],
	["1b_ghe_lai_vach_dung", true, EYE, Vector3(-1.4, -1.5, -20), 64.0],
	["2_doc_pho", false, Vector3(1.2, 1.6, 30), Vector3(0.2, 2.6, -40), 55.0],
	["3_ghe_lai_trai", true, EYE, Vector3(-16, 0.4, -7), 60.0],
	["4_ghe_lai_phai", true, EYE, Vector3(14, 0.4, -10), 60.0],
	["5_ngang_tam_nguoi", false, Vector3(7.6, 1.8, 24), Vector3(0.0, 1.6, -4), 60.0],
	["6_day_nha", false, Vector3(3.5, 1.9, -20), Vector3(-10, 4.6, -31), 62.0],
	["7_cot_dien", false, Vector3(3.2, 1.7, -7.5), Vector3(6.7, 5.9, -13.2), 58.0],
	["8_via_he_xe_may", false, Vector3(6.6, 1.65, 21), Vector3(8.8, 0.7, 30), 58.0],
	["9_tu_tren_cao", false, Vector3(1.6, 4.4, 27), Vector3(0.9, 0.9, -4), 48.0],
	["10_cua_hang", false, Vector3(-4.6, 1.6, -22), Vector3(-10.5, 2.0, -27), 62.0],
	["11_pho_ngang", false, Vector3(-9, 1.6, 1.8), Vector3(-40, 3.2, -1), 55.0],
]

var _dir: String
var _town := TownSample.new()
var _camera := Camera3D.new()


func _init(dir: String) -> void:
	_dir = dir


func _ready() -> void:
	add_child(_town)
	if _town.error != "":
		get_tree().quit(1)
		return
	print("@@dựng cảnh %.1f giây" % _town.build_seconds)
	_town.hud.visible = false
	_town.car.driver = null
	_town.car.reset(_town.stop_transform())
	_town.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	add_child(_camera)
	_camera.near = 0.03
	_camera.far = 2500
	_camera.cull_mask = _town.camera.cull_mask
	_camera.current = true
	var only := OS.get_environment("TOWN_VIEWS")
	for v: Array in VIEWS:
		var place := _town.stop_transform()
		place.origin.z += v[5] if v.size() > 5 else 0.0
		_town.car.reset(place)
		if only == "" or v[0] in only.split(","):
			await _shoot(v)
	get_tree().quit()


func _shoot(v: Array) -> void:
	_town.car.set_seen_from_inside(v[1])
	var at: Transform3D = _town.car.global_transform if v[1] else Transform3D()
	_camera.fov = v[4]
	_camera.position = at * (v[2] as Vector3)
	_camera.look_at(at * ((v[2] + v[3]) if v[1] else v[3] as Vector3))
	for i in WARMUP:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, v[0]])
	print("@@ảnh %s: %d lệnh vẽ, %.2f triệu tam giác, GPU %.1f ms" % [v[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, _gpu_ms()])


func _gpu_ms() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())


func _enter_tree() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
