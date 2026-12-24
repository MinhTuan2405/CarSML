extends "res://dev/test_steps.gd"
## Chụp mạng đường thử (cần GPU): nhìn từ trên có và không có lớp chú thích, màn hình báo lỗi dữ liệu, rồi từ ghế lái ở
## từng nút giao. Chạy: tools/shoot.sh roads

const Main := preload("res://main.tscn")
const RoadView := preload("res://dev/road_view.gd")
const NetPilot := preload("res://dev/net_pilot.gd")

const FILE := "thu_nut_giao"
## Từ trên xuống: [tên, tâm, số mét theo chiều cao ảnh, có chụp thêm lớp chú thích].
const TOP := [
	["nga_tu", Vector3(0, 0, 0), 62.0, true],
	["nga_tu_gan", Vector3(12, 0, 12), 22.0, false],
	["nga_ba", Vector3(300, 0, -60), 62.0, true],
	["nhap", Vector3(730, 0, -290), 110.0, true],
	["nhap_mui", Vector3(682, 0, -286), 26.0, false],
	["het_lan", Vector3(1010, 0, -296), 110.0, false],
	["tach", Vector3(1900, 0, -180), 110.0, true],
	["bai_do", Vector3(-250, 0, 50), 62.0, true],
]
## Từ ghế lái: [tên, tuyến, đoạn, lý trình tính từ đầu đoạn đó (âm là tính lùi)].
const SEAT := [
	["toi_nga_tu", "qua_cao_toc", 1, -50.0],
	["trong_nga_tu_re_phai", "qua_cao_toc", 1, -5.0],
	["toi_nga_ba", "qua_cao_toc", 2, -62.0],
	["duong_dan", "qua_cao_toc", 2, 170.0],
	["sap_nhap", "qua_cao_toc", 3, -95.0],
	["dang_nhap", "qua_cao_toc", 3, -30.0],
	["sap_het_lan", "qua_cao_toc", 4, -90.0],
	["toi_loi_ra", "qua_cao_toc", 6, -50.0],
	["o_mui_tach", "qua_cao_toc", 6, 50.0],
	["trong_loi_ra", "qua_cao_toc", 6, 180.0],
	["nga_tu_re_trai", "re_trai", 1, -10.0],
	["nga_ba_tu_bac", "re_trai", 2, -62.0],
	["pho_vong_cong", "di_thang", 2, 90.0],
]

var _dir: String


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	var view := RoadView.new()
	view.file = FILE
	add_child(view)
	await _save("tren_toan_mang")
	for t: Array in TOP:
		view.look(t[1], t[2])
		view.overlay = false
		await _save("tren_" + t[0])
		if t[3]:
			view.overlay = true
			view.look(t[1], t[2])
			await _save("tren_%s_chu_thich" % t[0])
	view.overlay = true
	view.show_text(FileAccess.get_file_as_string(view.RoadPath.data_dir().path_join("roads/%s.json" % FILE))
		.replace('{"at": [300, -200], "radius": 40}', '{"at": [300, -200], "radius": 6}').replace('{"at": [1300, -300], "radius": 900', '{"at": [1300, -300], "radius": 90'))
	view.fit()
	await _save("tren_bao_loi")
	view.free()
	var main: Node3D
	var route := ""
	for t: Array in SEAT:
		if t[1] != route:
			if main:
				main.free()
			route = t[1]
			main = Main.instantiate()
			main.road = FILE
			main.route = route
			add_child(main)
			if main.error != "":
				get_tree().quit(1)
				return
		var path: RefCounted = main.path
		var s: float = path.starts[t[2]] + t[3]
		var here: Vector3 = path.at(s, path.drive_x(s))
		var ahead: Vector3 = path.at(s + 2.0, path.drive_x(s + 2.0))
		main.car.driver = null
		main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
		main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
		main.place.x = s
		main._track()
		main.camera.snap()
		await seconds(0.6)
		await _save("lai_" + t[0])
		print("@@%s s=%.0f draw %d" % [t[0], s, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().quit()


func _save(file: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
