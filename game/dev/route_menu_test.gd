extends RefCounted
## Bảo vệ: V03-05 (chọn tuyến); mục 12.
## Màn hình chọn tuyến, do menu_test.gd gọi (`--menu-test routes`): danh sách khớp dữ liệu, chọn tuyến, đổi đường, bản đồ bằng chuột và phím,
## bắt đầu đúng tuyến; mọi nút đều ăn. Rồi chuyến đang lưu ở mạng khác mạng mặc định, và chuyến đã tính lại đường: mở lại game vẫn đúng chỗ.

const Shell := preload("res://ui/shell.gd")
const Click := preload("res://dev/click.gd")
const RouteMenu := preload("res://ui/route_menu.gd")
const NetPilot := preload("res://dev/net_pilot.gd")
const NET := "thu_chi_duong"
const FILE := "user://saves/trip.json"

var _test: Node
var _shell: Node


func _init(test: Node, shell: Node) -> void:
	_test = test
	_shell = shell


func run() -> void:
	await _lists_every_route()
	await _map()
	await _starts_what_was_picked()
	await _press_everything()
	await _continues_on_another_network()


func _lists_every_route() -> void:
	var default_road: String = _shell.world.road
	await _click("start")
	var menu: RouteMenu = _menu()
	var expected := []
	for road in RouteMenu.roads(true):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RouteMenu.RoadPath.data_dir().path_join("roads/%s.json" % road)))
		for route: Dictionary in data.routes:
			if route.get("internal", false):
				continue
			expected.append([road, route.id, route.name])
	_check("every_route_is_listed", menu.cards.map(func(c: Dictionary) -> Array: return [c.road, c.id, c.name]), expected)
	# So các thẻ hiện ra chứ không so tên file: sân tập (san_tap) có trong thư mục nhưng tuyến của nó là `internal`, vào từ "Học lái".
	var seen := []
	for road in RouteMenu.roads(false):
		for card in RouteMenu.cards_of(road):
			seen.append([card.road, card.get("id", "lỗi")])
	_check("players_do_not_see_test_roads", seen, [["ha_noi_hai_phong_01", "ha_noi_hai_phong_01"]])
	_check("current_route_is_selected", menu.picked(), {"road": default_road, "route": _shell.world.path.data.id, "segments": PackedStringArray()})
	_check("begin_has_focus", _button("begin").has_focus(), true)
	_check("bad_file_is_told", RouteMenu.cards_of("khong_co_file_nay"), [{"road": "khong_co_file_nay", "error": true}] as Array[Dictionary])
	_pick(NET)
	await _test._frames(2)
	var shown := {}
	for key: String in ["route_from", "route_to", "route_difficulty", "route_status"]:
		shown[key] = menu._info.find_child(key, true, false).text
	_check("shows_the_data", shown, {"route_from": "Phố Nam", "route_to": "Phố Đích", "route_difficulty": "Vừa", "route_status": "Mạng thử, không theo đường thật"})
	_check("offers_other_ways", menu.cards[menu.selected].choices.size(), 3)
	var main_length: String = menu._info.find_child("route_length", true, false).text
	Click.on(menu.find_child("way_1", true, false))
	await _test._frames(2)
	_check("other_way_changes_the_length", [menu.way, menu._info.find_child("route_length", true, false).text != main_length], [1, true])


func _map() -> void:
	var map: Control = _menu().map
	var fitted := map.view as Transform2D
	var line: PackedVector2Array = _menu().cards[_menu().selected].choices[0].line
	_check("whole_route_is_visible", Array(line).all(func(p: Vector2) -> bool: return Rect2(Vector2.ZERO, map.size).has_point(map.view * p)), true)
	# Lăn chuột: chỗ dưới con trỏ đứng yên.
	var at: Vector2 = map.size * Vector2(0.3, 0.6)
	var under: Vector2 = map.view.affine_inverse() * at
	_mouse(map, at, MOUSE_BUTTON_WHEEL_UP, true)
	_mouse(map, at, MOUSE_BUTTON_WHEEL_UP, false)
	await _test._frames(1)
	_check("wheel_zooms_at_the_pointer", [map.view.get_scale().x > fitted.get_scale().x, (map.view * under).distance_to(at) < 0.5], [true, true])
	var origin: Vector2 = map.view.origin
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(40, -25)
	_mouse(map, at, MOUSE_BUTTON_LEFT, true)
	drag.position = map.get_global_transform_with_canvas() * at
	map.get_viewport().push_input(drag, true)
	_mouse(map, at, MOUSE_BUTTON_LEFT, false)
	_check("drag_moves_the_map", map.view.origin.is_equal_approx(origin + Vector2(40, -25)), true)
	Click.on(map.find_child("map_fit", true, false))
	_check("fit_button", map.view.is_equal_approx(fitted), true)
	# Phím: Enter vào chế độ dời, mũi tên dời, Esc thôi dời chứ chưa đóng màn hình.
	map.grab_focus()
	await _test._press(KEY_ENTER)
	await _test._press(KEY_RIGHT)
	_check("arrow_moves_the_map", [map.moving, map.view.origin.x < fitted.origin.x, map.has_focus()], [true, true, true])
	await _test._press(KEY_ESCAPE)
	_check("escape_leaves_the_map_only", [map.moving, _shell.screens[-1] is RouteMenu], [false, true])
	await _test._press(KEY_LEFT)
	_check("arrow_moves_focus_again", map.has_focus(), false)
	for i in 40:
		map.zoom_by(2.0)
	_check("zoom_has_a_limit", map.view.get_scale().x, map.NEAREST)


func _starts_what_was_picked() -> void:
	# Đang ở đường thứ hai của NET; cảnh đang mở là mạng khác.
	var picked: Dictionary = _menu().picked()
	await _click("begin")
	_check("loading_is_told", _shell._cover != null, true)
	await _settle()
	_check("opens_the_picked_route", [_shell.state, _shell.world.road, _shell.world.path.data.id], [Shell.State.DRIVING, NET, "toi_pho_dich"])
	_check("follows_the_picked_way", [_shell.world.navigator.segments, _shell.world.path.segments], [picked.segments, picked.segments])
	_check("car_is_at_the_start", [absf(_shell.world.place.x - _shell.world.path.start) < 0.5, _shell.world.car.state.selector], [true, "P"])
	_check("driver_sees_from_the_seat", [_test.get_viewport().get_camera_3d() == _shell.world.camera, _shell.world.camera.in_cabin], [true, true])
	_check("one_world_only", _shell.find_children("*", "Camera3D", true, false).filter(func(c: Camera3D) -> bool: return c.current and c.get_viewport() == _test.get_viewport()).size(), 1)
	_shell.pause()
	_shell.act("restart")
	_check("restart_keeps_the_way", _shell.world.navigator.segments, picked.segments)
	_shell.pause()
	_shell.act("main_menu")
	await _click("start")
	_check("comes_back_to_the_same_choice", _menu().picked(), picked)
	await _click("back")
	_check("back_returns_to_the_menu", _shell.screens, [_shell.main_menu] as Array[Node])


func _press_everything() -> void:
	await _test._press_all("route_menu", func() -> void:
		if _shell.state != Shell.State.MENU:
			_shell.act("main_menu")
		if _shell.screens[-1] is not RouteMenu:
			_shell.act("start")
		_pick(NET))


## Lưu ở NET sau khi đã đi sai và tính lại đường; game mở lại với mạng mặc định khác.
func _continues_on_another_network() -> void:
	if _shell.state != Shell.State.MENU:
		_shell.act("main_menu")
	if _shell.screens[-1] is not RouteMenu:
		await _click("start")
	_pick(NET)
	await _click("begin")
	await _settle()
	var world: Node3D = _shell.world
	# Đặt xe ở Phố Vòng, như vừa đi thẳng qua ngã tư.
	var wrong: Dictionary = world.path.net.call("route_through", PackedStringArray(["-pho_vong"]), 1)
	wrong.merge({"start": 40.0, "finish": INF, "limits": [-INF, INF]})
	var street: RefCounted = world.path.detour(wrong)
	world.car.reset(street.upright(40.0, street.lane_x(40.0, 1)))
	world.car.driver = NetPilot.new(street)
	for i in 600:
		if world.navigator.reroutes > 0:
			break
		await _test._frames(1)
	_check("recalculated", [world.navigator.reroutes, world.navigator.segments[0]], [1, "-pho_vong"])
	world.car.driver = NetPilot.new(world.path, world.place.x)
	await _test._frames(300)
	_shell.pause()
	_shell.act("main_menu")
	_check("trip_is_saved", FileAccess.file_exists(FILE), true)
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FILE)).trip
	_check("file_keeps_the_way", [file.road, file.route_id, file.segments[0]], [NET, "toi_pho_dich", "-pho_vong"])
	var then := {"at": Vector3(file.car.position[0], 0, file.car.position[2]) if file.has("car") and file.car.has("position") else Vector3.ZERO, "station": file.station, "segments": PackedStringArray(file.segments)}

	_test.remove_child(_shell)
	_shell.free()
	_test.get_tree().paused = false
	await _test._open_shell()
	_shell = _test._shell
	_check("default_is_another_network", _shell.world.ROAD != NET, true)
	_check("opens_the_saved_network", [_shell.world.road, _shell.world.path.data.id, _shell.trips.broken], [NET, "toi_pho_dich", false])
	await _click("continue")
	await _settle()
	world = _shell.world
	print("[MENU] lưu ở %.1f m, mở lại ở %.1f m" % [then.station, world.place.x])
	_check("same_way_and_place", [world.navigator.segments, absf(world.place.x - then.station) < 0.5], [then.segments, true])
	_check("gps_guides_on", [world.gps.content().mode, world.navigator.on_route(), world.navigator.reading.move.kind], ["guide", true, "ramp"])
	_check("nothing_was_shelved", Array(DirAccess.get_files_at("user://saves")).filter(func(f: String) -> bool: return "broken" in f), [])
	_shell.act("resume")
	world.car.driver = NetPilot.new(world.path, world.place.x)
	await _test._frames(300)
	_check("drives_on_without_recalculating", [world.navigator.reroutes, world.place.x > then.station + 20.0], [0, true])
	_shell.pause()
	_shell.act("restart")
	_check("restart_goes_to_the_start_of_the_route", [world.path.segments[0], world.navigator.segments], ["pho_nam", PackedStringArray()])
	_shell.pause()
	_shell.act("main_menu")


func _menu() -> RouteMenu:
	return _shell.screens[-1]


## Chọn tuyến đầu tiên của mạng này bằng nút của nó.
func _pick(road: String) -> void:
	for i in _menu().cards.size():
		if _menu().cards[i].road == road:
			var button: Button = _menu().find_child("route_%d" % i, true, false)
			button.button_pressed = true
			button.pressed.emit()
			return


func _settle() -> void:
	while _shell._cover:
		await _test.get_tree().process_frame
	await _test._frames(2)


func _mouse(control: Control, at: Vector2, button: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.position = control.get_global_transform_with_canvas() * at
	e.pressed = down
	control.get_viewport().push_input(e, true)


func _click(action: String) -> void:
	await _test._frames(2)
	Click.on(_button(action))
	await _test._frames(1)


func _button(action: String) -> Button:
	for b: Button in _shell.screens[-1].find_children("*", "Button", true, false):
		if b.get("action") == action:
			return b
	return null


func _check(what: String, actual: Variant, expected: Variant) -> void:
	_test._check(what, actual, expected)
