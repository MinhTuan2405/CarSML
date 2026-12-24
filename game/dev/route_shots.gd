extends "res://dev/test_steps.gd"
## Chụp tuyến đang chơi (cần GPU): sơ đồ cả tuyến, rồi ở mỗi chỗ một ảnh từ ghế lái và một ảnh từ trên cao. Chạy: tools/shoot.sh route
## Biến môi trường ROUTE_VIEWS=ten1,ten2 chỉ chụp vài ảnh; ROUTE_CAMERA="s,x,y>s,x,y;..." chụp thêm ảnh `tu_do_0`... từ điểm thứ nhất
## nhìn tới điểm thứ hai (lý trình, lệch ngang, cao so với mặt đường), để soi một chỗ.

const Main := preload("res://main.tscn")
const RoadView := preload("res://dev/road_view.gd")

## [tên, đoạn, lý trình trên đoạn (âm là tính từ cuối đoạn)]. Rỗng là xe đứng ở chỗ xuất phát.
const PLACES := [
	["bai_dau", "", 0.0],
	["pho_dau", "pho_1", 30.0],
	["nga_tu_1", "pho_1", -35.0],
	["pho_cong", "pho_2", 110.0],
	["nga_ba", "pho_2", -32.0],
	["dai_lo", "dai_lo_1", 90.0],
	["nga_tu_2", "dai_lo_1", -35.0],
	["nga_tu_3", "dai_lo_2", -35.0],
	["het_pho", "dai_lo_3", -50.0],
	["ngoai_thanh", "duong_ngoai", 160.0],
	["ngoai_thanh_xa", "duong_ngoai", 430.0],
	["len_duong_dan", "duong_len", 90.0],
	["sap_nhap", "duong_len", -60.0],
	["nhap", "ct_1", 60.0],
	["cao_toc", "ct_2", 500.0],
	["cau_vuot", "ct_2", 960.0],
	["loi_ra", "ct_3", -60.0],
	["trong_loi_ra", "loi_ra", 200.0],
	["nga_ba_cuoi", "loi_ra", -30.0],
	["dich", "pho_xa_1", -20.0],
]
const HIGH := Vector3(0, 48, 52)

var _dir: String
var _only: PackedStringArray


func _init(dir: String) -> void:
	super()
	_dir = dir
	_only = OS.get_environment("ROUTE_VIEWS").split(",", false)


func _wanted(shot: String) -> bool:
	return _only.is_empty() or shot in _only


func _ready() -> void:
	if _wanted("so_do_tuyen"):
		var view := RoadView.new()
		view.file = "ha_noi_hai_phong_01"
		add_child(view)
		await _save("so_do_tuyen")
		view.free()
	var main: Node3D = Main.instantiate()
	add_child(main)
	if main.error != "":
		get_tree().quit(1)
		return
	print("@@dựng cảnh: phố và ngoại thành %.2f s" % main.scenery.build_seconds)
	main.hud.visible = false
	var above := Camera3D.new()
	add_child(above)
	above.fov = 55.0
	above.far = main.camera.far
	above.cull_mask = main.camera.cull_mask
	var path: RefCounted = main.path
	for p: Array in PLACES:
		if not _wanted("ghe_" + p[0]) and not _wanted("tren_" + p[0]):
			continue
		var s: float = path.start
		if p[1] != "":
			var i: int = path.segments.find(p[1])
			s = path.starts[i] + p[2] if p[2] >= 0.0 else path.starts[i + 1] + p[2]
			var here: Vector3 = path.at(s, path.drive_x(s))
			var ahead: Vector3 = path.at(s + 2.0, path.drive_x(s + 2.0))
			main.car.driver = null
			main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
			main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
			main.place.x = s
			main._track()
			main.traffic.restart()
		main.camera.make_current()
		main.car.set_seen_from_inside(true)
		main.camera.snap()
		await seconds(0.6)
		if _wanted("ghe_" + p[0]):
			await _save("ghe_" + p[0])
			print("@@%s s=%.0f draw %d tri %d" % [p[0], s, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		if _wanted("tren_" + p[0]):
			main.car.set_seen_from_inside(false)
			var frame: Transform3D = path.upright(s, 0.0)
			above.look_at_from_position(frame * HIGH, frame * Vector3(0, 0, -22))
			above.make_current()
			await seconds(0.2)
			await _save("tren_" + p[0])
	var free := OS.get_environment("ROUTE_CAMERA").split(";", false)
	if not free.is_empty():
		main.stream.follow(above)
	for i in free.size():
		var ends := free[i].split(">")
		var a := ends[0].split_floats(",")
		var b := ends[1].split_floats(",")
		main.car.set_seen_from_inside(false)
		# Ánh sáng theo chỗ đứng của máy ảnh.
		main.scenery.follow(a[0], main.surroundings, main._mirror_sky)
		main.set_process(false)
		above.look_at_from_position(path.at(a[0], a[1], a[2]), path.at(b[0], b[1], b[2]))
		above.make_current()
		await seconds(0.2)
		await _save("tu_do_%d" % i)
	get_tree().quit()


func _save(file: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
