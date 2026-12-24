extends Node
## Chụp màn hình GPS: --shot <thư mục> gps. Mỗi trạng thái một ảnh đúng mắt người lái và một ảnh cận màn hình; thêm HUD khi nhìn từ sau xe.
## Xe được đặt trước chỗ cần chụp rồi tài xế máy lái tới đó, trên data/roads/thu_chi_duong.json.

const Main := preload("res://main.tscn")
const NetPilot := preload("res://dev/net_pilot.gd")
const Navigator := preload("res://player/navigator.gd")

var _dir: String
var _main: Node3D
var _close := Camera3D.new()


func _init(dir: String) -> void:
	_dir = dir


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "thu_chi_duong"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	var screen: Node3D = _main.car.find_child("GpsScreen", true, false)
	_main.car.add_child(_close)
	_close.cull_mask = _main.camera.cull_mask
	_close.near = 0.02
	_close.fov = 32.0
	_close.position = screen.position + screen.basis.z * 0.42
	_close.basis = screen.basis
	var moves: Array = _main.path.net.call("guide_moves")

	await _drive_to(moves[2].at + 150.0, 25.0)
	await _both("di_thang")
	_main.gps.press("gps_overview")
	await _closeup("ca_tuyen")
	_main.gps.press("gps_turn")
	await _closeup("huong_bac")
	_main.gps.press("gps_turn")
	_main.gps.press("gps_guidance")
	await _closeup("chi_ban_do")
	_main.gps.press("gps_guidance")
	await _drive_to(moves[3].at - 260.0, 25.0)
	await _both("truoc_loi_ra")
	await _drive_to(moves[0].at - 70.0, 10.0)
	await _both("truoc_cho_re")
	_main.camera.switch()
	await _wait(2.0)
	await _save("hud_truoc_cho_re")

	# Đi thẳng qua ngã tư thay vì rẽ phải: chụp lúc GPS vừa nhận ra, ở camera sau xe rồi ở ghế lái.
	await _go_wrong(["pho_nam", "-pho_vong"])
	await _save("hud_dang_tim")
	_main.camera.switch()
	await _go_wrong(["pho_nam", "-pho_vong"])
	await _both("dang_tim", 0.0)
	await _wait(3.0)
	await _both("duong_moi")

	await _go_wrong(["pho_nam", "-pho_tay"])
	await _wait(2.0)
	await _closeup("khong_duong")
	_main.car.driver = _main.keyboard
	_main.car.reset(Transform3D(Basis.IDENTITY, Vector3(150, _main.path.field_level, 150)))
	await _wait(1.0)
	await _closeup("ngoai_duong")

	_main.restart()
	await _drive_to(_main.path.finish - 60.0, 10.0)
	while not _main.has_arrived:
		await get_tree().process_frame
	await _wait(1.0)
	await _both("da_den")
	_main.camera.switch()
	await _wait(2.0)
	await _save("hud_da_den")
	get_tree().quit()


## Đặt xe đứng trước chỗ `s` của tuyến 60 m rồi lái tới đó.
func _drive_to(s: float, limit: float) -> void:
	_main.restart()
	var from := maxf(s - 60.0, _main.path.start)
	_main.car.reset(_main.path.upright(from, _main.path.drive_x(from)))
	_main.place.x = from
	_main._track()
	_main.car.driver = NetPilot.new(_main.path, from)
	for i in roundi(limit * 60):
		if _main.place.x >= s:
			return
		await get_tree().process_frame


func _go_wrong(ways: Array) -> void:
	_main.restart()
	var found: Dictionary = _main.path.net.call("route_through", PackedStringArray(ways), 1)
	found.merge({"start": _main.path.start, "finish": INF, "limits": [-INF, INF]})
	var wrong: RefCounted = _main.path.detour(found)
	var from: float = wrong.starts[1] - 60.0
	_main.car.reset(wrong.upright(from, wrong.drive_x(from)))
	_main.place.x = from
	_main._track()
	_main.car.driver = NetPilot.new(wrong, from)
	while _main.navigator.is_recalculating() or _main.navigator.state == Navigator.State.ON_ROUTE and _main.navigator.segments.is_empty():
		await get_tree().process_frame
		if _main.gps.content().mode == "busy":
			return


func _both(name_: String, settle := 0.3) -> void:
	await _wait(settle)
	await _save(name_)
	await _closeup(name_)


func _closeup(name_: String) -> void:
	_close.make_current()
	await _save(name_ + "_can_canh")
	_main.camera.make_current()


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60):
		await get_tree().process_frame


func _save(name_: String) -> void:
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var now: Dictionary = _main.gps.content()
	print("@@%s %.0f km/h, %s" % [name_, _main.car.state.speed_kmh, now])
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name_])
