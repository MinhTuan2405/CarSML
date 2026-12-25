extends "res://dev/test_steps.gd"
## Chụp biển báo và đèn tín hiệu (cần GPU): bảng tổng hợp từng nhóm trên nền trung tính, từ ghế lái ở 30 m và 80 m, nút có đèn ở ba
## màu, giá long môn, và ban đêm dưới đèn xe. Chạy: tools/shoot.sh signs

const Main := preload("res://main.tscn")
const Library := preload("res://world/signs/library.gd")
const SignKit := preload("res://world/signs/sign_kit.gd")
const Face := preload("res://world/signs/face.gd")
const Benchmark := preload("res://dev/benchmark.gd")
const Quality := preload("res://dev/quality_shots.gd")

const FILE := "thu_nut_giao"
const PLAYED := "ha_noi_hai_phong_01"
const NONE := "-"
## Biển mẫu cho các mã cần chữ hoặc số.
const SAMPLES := {
	"P.127": [{"value": 40}, {"value": 60}, {"value": 80}, {"value": 100}], "DP.134": [{"value": 50}],
	"P.121": [{"value": 8}, {"value": 35}, {"value": 70}, {"value": 100}], "R.306": [{"value": 60}],
	"I.414c": [{"groups": [{"arrow": "up", "lines": ["BẮC NINH 25 km", "LẠNG SƠN 95 km"]}, {"arrow": "right", "lines": ["HẢI PHÒNG 96 km"]}]}],
	"I.414d": [{"groups": [{"arrow": "up", "lines": ["LẠNG SƠN 96 km"]}, {"arrow": "left", "lines": ["BẮC NINH 20 km"]}, {"arrow": "right", "lines": ["HẢI DƯƠNG 51 km", "HẢI PHÒNG 96 km"]}]}],
	"I.449": [{"text": ["AH14"]}], "TEN_PHO": [{"text": ["PHỐ NAM"]}],
	"IE.452": [{"number": "CT.00", "text": ["CAO TỐC THỬ", "EXPRESSWAY"], "value": 100}],
	"IE.454": [{"text": ["PHỐ NAM", "PHỐ TÂY", "PHỐ ĐÔNG"], "km": 1}], "IE.464a": [{"text": ["PHỐ NAM"]}], "IE.467b": [{"text": ["400"]}], "IE.464b": [{"text": ["PHỐ NAM", "PHỐ ĐÔNG"]}],
	"S.501": [{"extra_text": "800 m"}], "S.502": [{"extra_text": "200 m"}], "S.509b": [{"extra_text": "LỐI RA"}],
}
const BOARDS := ["cam", "hieu_lenh", "nguy_hiem", "chi_dan", "cao_toc", "phu"]
## [tên ảnh, tuyến, chỗ đặt biển, cách biển bao nhiêu mét]
const SEAT := [
	["toc_do_80", "qua_cao_toc", "duong_dan.speed.330", 80.0], ["toc_do_30", "di_thang", "pho_vong_40", 30.0],
	["cua_30", "di_thang", "pho_tay_ngoat", 30.0], ["hep_30", "qua_cao_toc", "pho_dong_hep", 30.0],
	["cam_re_30", "di_thang", "pho_vong_re_trai", 30.0],
	["chi_huong_80", "qua_cao_toc", "pho_nam_chi_huong", 80.0], ["chi_huong_30", "qua_cao_toc", "pho_nam_chi_huong", 30.0],
	["cao_toc_80", "qua_cao_toc", "duong_dan_bat_dau", 80.0], ["cao_toc_30", "qua_cao_toc", "duong_dan_bat_dau", 30.0],
	["long_mon_80", "qua_cao_toc", "ct_3_loi_ra_1km", 80.0], ["long_mon_30", "qua_cao_toc", "ct_3_loi_ra_1km", 30.0],
	["loi_ra_30", "qua_cao_toc", "ct_4_loi_ra", 30.0], ["mui_tach_30", "qua_cao_toc", "loi_ra_huong", 30.0],
]
## [tên ảnh, tuyến, đoạn thứ mấy, cách vạch dừng (m, tới mũi xe), giây của đồng hồ đèn]
const LIGHTS := [
	["den_xanh", "qua_cao_toc", 0, 1.0, 5.0], ["den_vang", "qua_cao_toc", 0, 1.0, 22.8], ["den_do", "qua_cao_toc", 0, 1.0, 40.0],
	["den_do_50m", "qua_cao_toc", 0, 50.0, 40.0], ["den_mui_ten", "re_trai", 0, 14.0, 58.0], ["den_nga_ba", "re_trai", 1, 12.0, 5.0],
]
## Trên tuyến đang chơi, cùng cách ghi; cách biển dưới 10 m là cận cảnh, máy ảnh đứng thẳng trước biển.
const ON_ROUTE := [
	["nhap_lan_30", "", "nhap_lan", 30.0], ["loi_ra_gan_60", "", "loi_ra_gan", 60.0], ["bai_do_20", "", "bao_bai_dich", 20.0],
	["gieng_da_can_canh", "", "huong_cao_toc_2", 3.2], ["nhap_lan_can_canh", "", "nhap_lan", 6.5], ["bai_do_can_canh", "", "bao_bai_dich", 2.0],
	["vao_dan_cu_40", "", "vao_khu_dan_cu", 40.0], ["het_dan_cu_40", "", "toc_do_ngoai", 40.0],
	["vao_dan_cu_can_canh", "", "vao_khu_dan_cu_xa", 2.4], ["het_dan_cu_can_canh", "", "toc_do_ngoai", 3.0],
	["toi_thieu_can_canh", "", "toc_do_ct_1", 3.6], ["loi_ra_day_can_canh", "", "loi_ra_day", 5.0],
]
## Biển của V05-06 ở khoảng cách phải đọc được, ghép ba mức đồ họa (Thấp, Vừa, Cao); rồi ban đêm, đèn cốt và đèn pha.
const LEVELS := [["vao_dan_cu_xa_40", "", "vao_khu_dan_cu_xa", 40.0], ["toi_thieu_60", "", "toc_do_ct_1", 60.0], ["loi_ra_day_80", "", "loi_ra_day", 80.0]]
const ROUTE_NIGHT := [
	["dem_vao_dan_cu_xa_40", "", "vao_khu_dan_cu_xa", 40.0], ["dem_pha_het_dan_cu_40", "", "toc_do_ngoai", 40.0],
	["dem_pha_toi_thieu_60", "", "toc_do_ct_1", 60.0], ["dem_pha_loi_ra_day_80", "", "loi_ra_day", 80.0],
]
const NIGHT := [
	["dem_toc_do_30", "di_thang", "pho_vong_40", 30.0], ["dem_toc_do_80", "qua_cao_toc", "duong_dan.speed.330", 80.0],
	["dem_chi_huong_30", "qua_cao_toc", "pho_nam_chi_huong", 30.0], ["dem_long_mon_80", "qua_cao_toc", "ct_3_loi_ra_1km", 80.0], ["dem_pha_long_mon_80", "qua_cao_toc", "ct_3_loi_ra_1km", 80.0],
]
const NIGHT_LIGHT := ["dem_den_do", "qua_cao_toc", 0, 20.0, 40.0]

var _dir: String
var _main: Node3D
var _route := NONE
var _file := FILE
## Chỉ chụp các ảnh này; rỗng là chụp hết (biến môi trường SIGNS_VIEWS, tên cách nhau bằng dấu phẩy).
var _only := OS.get_environment("SIGNS_VIEWS").split(",", false)


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	for board: String in BOARDS:
		if _wanted("bang_" + board):
			await _board(board)
	for t: Array in SEAT:
		if _wanted("lai_" + t[0]):
			await _seat(t)
	for t: Array in LIGHTS:
		if _wanted(t[0]):
			await _light(t)
	_leave()
	_file = PLAYED
	for t: Array in ON_ROUTE:
		if _wanted("lai_" + t[0]):
			if t[3] < 10.0:
				await _close(t)
			else:
				await _seat(t)
	for t: Array in LEVELS:
		if _wanted("ba_muc_" + t[0]):
			await _levels(t)
	_leave()
	for t: Array in ROUTE_NIGHT:
		if _wanted(t[0]):
			await _seat(t, true)
	_leave()
	_file = FILE
	for t: Array in NIGHT:
		if _wanted(t[0]):
			await _seat(t, true)
	if _wanted(NIGHT_LIGHT[0]):
		await _light(NIGHT_LIGHT, true)
	get_tree().quit()


func _wanted(file: String) -> bool:
	return _only.is_empty() or file in _only


## Mọi biển của một nhóm, cỡ đô thị (cao tốc: cỡ thật), nhìn thẳng.
func _board(category: String) -> void:
	var root := Node3D.new()
	add_child(root)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.42, 0.44, 0.46)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 1.0
	root.add_child(world)
	var gap := 1.2 if category == "cao_toc" else 0.22
	var wrap := 16.0 if category == "cao_toc" else (5.0 if category != "phu" else 3.2)
	var x := 0.0
	var y := 0.0
	var tall := 0.0
	var whole := Rect2()
	for code: String in Library.codes():
		if Library.sign_of(code).category != category:
			continue
		for sample: Dictionary in SAMPLES.get(code, [{}]):
			var item := {"code": code}.merged(sample)
			if item.has("text"):
				item.text = PackedStringArray(item.text)
			var size := Face.size_of(item, "do_thi")
			if x > 0.0 and x + size.x > wrap:
				x = 0.0
				y -= tall + gap * 1.6
				tall = 0.0
			var reach := Face.reach_of(item, "do_thi")
			var kit := SignKit.new()
			kit.frame.origin = Vector3(x + size.x / 2, y - reach.y, 0)
			Face.draw(kit, item, "do_thi", 60.0)
			var node := MeshInstance3D.new()
			node.mesh = kit.commit()
			root.add_child(node)
			var name_tag := Label3D.new()
			name_tag.font = load("res://tex/font.ttf")
			name_tag.text = code
			name_tag.font_size = 64
			name_tag.pixel_size = gap * 0.0065
			name_tag.position = Vector3(x + size.x / 2, y - reach.x - reach.y - gap * 0.6, 0.05)
			root.add_child(name_tag)
			tall = maxf(tall, reach.x + reach.y)
			whole = whole.merge(Rect2(x, -y, size.x, reach.x + reach.y + gap * 1.2))
			x += size.x + gap
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(whole.size.y, whole.size.x * 9.0 / 16.0) * 1.06
	camera.position = Vector3(whole.get_center().x, -whole.get_center().y, 20)
	root.add_child(camera)
	camera.make_current()
	await _save("bang_" + category)
	root.free()


func _open(route: String, night: bool) -> void:
	if route == _route:
		return
	if _main:
		_main.free()
	_route = route
	_main = Main.instantiate()
	_main.road = _file
	_main.route = route
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
	if night:
		_main.surroundings.set_night(true)
		for i in 2:
			_main.car.lights.press("headlamps")


func _leave() -> void:
	if _main:
		_main.free()
		_main = null
	_route = NONE


## Đứng ngay trước tấm biển, để đọc từng chữ.
func _close(t: Array) -> void:
	_open(t[1], false)
	var plate: Dictionary = _main.signs.plates.filter(func(p: Dictionary) -> bool: return p.slot == t[2])[0]
	await _put(_main.path.locate(plate.transform.origin).x - 20.0)
	var camera := Camera3D.new()
	add_child(camera)
	camera.fov = 50.0
	camera.global_transform = plate.transform.translated_local(Vector3(0, 0, t[3]))
	camera.make_current()
	await seconds(0.2)
	await _save("lai_" + t[0])
	camera.free()
	_main.camera.make_current()


## `way` -1 là đứng ở làn ngược chiều tuyến, quay đầu lại.
func _put(s: float, way := 1.0) -> void:
	var path: RefCounted = _main.path
	var here: Vector3 = path.at(s, path.drive_x(s) * way)
	var ahead: Vector3 = path.at(s + 2.0 * way, path.drive_x(s + 2.0 * way) * way)
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	_main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()
	_main.camera.snap()
	await seconds(0.6)


func _seat(t: Array, night := false, keep := true) -> void:
	_open(t[1], night)
	var plate: Dictionary = _main.signs.plates.filter(func(p: Dictionary) -> bool: return p.slot == t[2])[0]
	var s: float = _main.path.locate(plate.transform.origin).x
	# Biển quay về chiều ngược với tuyến thì nhìn từ làn bên kia.
	var way := 1.0 if (_main.path.at(s, 0.0) - _main.path.at(s + 2.0, 0.0)).dot(plate.transform.basis.z) > 0.0 else -1.0
	# Mắt người lái cách biển đúng ngần ấy mét.
	await _put(s - t[3] * way, way)
	var high: bool = t[0].begins_with("dem_pha")
	if high:
		_main.car.lights.press("high")
		await seconds(0.2)
	if keep:
		await _save(("" if night else "lai_") + t[0])
	if high:
		_main.car.lights.press("high")


## Cùng một chỗ ngồi ở ba mức đồ họa, ghép cạnh nhau.
func _levels(t: Array) -> void:
	_open(t[1], false)
	var together: Array[Image] = []
	for level: String in Quality.LEVELS:
		Benchmark.use_level(level)
		_main.apply_quality(Settings.GRAPHICS[level])
		await _seat(t, false, false)
		await RenderingServer.frame_post_draw
		together.append(get_viewport().get_texture().get_image())
	Quality._join(together).save_png("%s/ba_muc_%s.png" % [_dir, t[0]])


func _light(t: Array, night := false) -> void:
	_open(t[1], night)
	var path: RefCounted = _main.path
	var segment: String = path.segments[t[2]]
	var way := -1 if segment.begins_with("-") else 1
	for line: Dictionary in path.net.call("stop_lines"):
		if line.segment == segment.trim_prefix("-") and line.lane_sign == way:
			var s: float = path.locate((line.from + line.to) / 2, path.starts[t[2] + 1] - 15.0).x
			await _put(s - 2.5 - t[3])
	_main.signals.time = t[4]
	await _save(t[0])


func _save(file: String) -> void:
	await frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	print("@@%s draw %d" % [file, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
