extends RefCounted
## Bảo vệ: V01-01 "một hàm Rust chạy được trong Godot trên Linux; bản Windows mở được bằng Wine".
## Kiểm tra lõi Rust nạp được và tính đúng. Không dùng model, chạy được với --headless.
## Lớp Rust gọi qua ClassDB: nếu thiếu thư viện thì báo FAIL thay vì hỏng cả script.

const CORE_CLASS := "CarSmlCore"
const CAR_CLASS := "CarSim"
const GPU_CLASS := "CarSmlGpu"
const ROADS_CLASS := "CarSmlRoads"
const TRIP_CLASS := "CarSmlTrip"
const TRAFFIC_CLASS := "CarSmlTraffic"
const LESSON_CLASS := "CarSmlLesson"
## Mặt gần của bức tường chắn ngang đường, m.
const WALL_Z := -150.0

var _failures := 0


func run() -> int:
	print("[SMOKE] godot=%s os=%s" % [Engine.get_version_info().string, OS.get_name()])
	_check("extension_loaded", ClassDB.class_exists(CORE_CLASS) and ClassDB.class_exists(CAR_CLASS) and ClassDB.class_exists(GPU_CLASS) and ClassDB.class_exists(ROADS_CLASS) and ClassDB.class_exists(TRIP_CLASS) and ClassDB.class_exists(TRAFFIC_CLASS) and ClassDB.class_exists(LESSON_CLASS), true)
	if _failures == 0:
		var core: Object = ClassDB.instantiate(CORE_CLASS)
		_check("core_version", core.call("version"), ProjectSettings.get_setting("application/config/version"))
		_check("ms_to_kmh(25)", snappedf(core.call("ms_to_kmh", 25.0), 1e-6), 90.0)
		_check("kmh_to_ms(-18)", snappedf(core.call("kmh_to_ms", -18.0), 1e-6), -5.0)
		_check_gpu()
		_check("launch_args", "--smoke-test" in core.call("launch_args"), true)
		_check_updater()
		_check_lights()
		_check_roads()
		_check_traffic()
		_check_lessons()
		_check_car()
	print("[SMOKE] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	return 0 if _failures == 0 else 1


## Hỏi Windows danh sách card phải không chết ở máy nào, kể cả máy không có card.
func _check_gpu() -> void:
	var gpu: Object = ClassDB.instantiate(GPU_CLASS)
	var list: Array = gpu.call("adapters")
	print("[SMOKE] cards=%s windows_prefers_integrated=%s" % [list, gpu.call("windows_prefers_integrated")])
	_check("gpu_list_is_complete", list.all(func(a: Dictionary) -> bool: return a.has_all(["name", "dedicated_mb", "software", "discrete"])), true)
	var fake: Array[Dictionary] = [{"name": "Card tích hợp", "dedicated_mb": 256, "software": false}, {"name": "Card rời", "dedicated_mb": 4096, "software": false}]
	_check("gpu_better_index", gpu.call("better_index", "Card tích hợp", fake), 1)


func _check_roads() -> void:
	var roads: Object = ClassDB.instantiate("CarSmlRoads")
	_check("roads_reject_bad_id", roads.call("load_file", "../x").size(), 1)
	_check("roads_report_line", roads.call("load_text", "{\n\"format\": 1}")[0].line, 2)
	_check("roads_empty_after_error", [roads.call("parts").size(), roads.call("route", "x"), roads.call("locate", Vector3.ZERO, 0.0)], [0, {}, {}])
	_check("roads_load", roads.call("load_file", "thu_nut_giao"), [] as Array[Dictionary])
	_check("roads_field_level", roads.call("field_level"), -1.5)
	var parts: Array = roads.call("parts")
	_check("roads_parts", parts.all(func(p: Dictionary) -> bool: return p.vertices.size() == p.normals.size() and p.vertices.size() % 3 == 0 and p.has("uvs") == (p.material == "asphalt")), true)
	var solid: Dictionary = roads.call("collision")
	_check("roads_solid", [solid.ground.size() > 1000, solid.walls.size() > 1000, roads.call("posts").size() > 1], [true, true, true])
	var list: Array = roads.call("part_list")
	_check("roads_part_list", [list.size(), list.all(func(p: Dictionary) -> bool: return p.area.size.length() > 0.0)], [parts.size(), true])
	var near: Array = roads.call("parts_of", list[0].chunk)
	_check("roads_parts_of", [near[0].material, near[0].vertices == parts[0].vertices, roads.call("parts_of", -1)], [parts[0].material, true, []])
	var cells: Array = roads.call("solid_cells")
	var faces := 0
	for c: Dictionary in cells:
		faces += roads.call("ground_of", c.cell).size()
	_check("roads_ground_of_all_cells", [faces, roads.call("ground_of", Vector2i(999, 999)).size()], [solid.ground.size(), 0])
	_check("roads_walls_near", [roads.call("walls_near", 0.0, 0.0, INF).size(), roads.call("walls_near", 90000.0, 0.0, 10.0).size()], [solid.walls.size(), 0])
	_check("roads_routes", roads.call("route_ids"), PackedStringArray(["qua_cao_toc", "di_thang", "re_trai"]))
	var route: Dictionary = roads.call("route", "re_trai")
	_check("roads_route_arrays", [route.points.size(), route.sides.size(), route.lanes[1].size()].map(func(n: int) -> int: return n / route.points.size()), [1, 10, 1])
	_check("roads_route_info", JSON.parse_string(route.info).destination, "Cao tốc")
	_check("roads_locate", roads.call("locate", Vector3(1.75, -0.5, 200), 0.0).merged({"s": 60.0}, true), {"segment": "pho_nam", "s": 60.0, "x": 1.75, "lane": 1, "speed_kmh": 50.0, "junction": ""})
	_check("roads_next_lanes", roads.call("next_lanes", "duong_dan", 1), [{"segment": "ct_2", "lane": 3, "turn": "merge", "node": "nhap"}] as Array[Dictionary])
	_check("roads_neighbours", roads.call("neighbours", "ct_2", 3, 150.0), {"left": 2, "left_allowed": true, "right": 0, "right_allowed": false})
	var way: PackedStringArray = roads.call("shortest", Vector3(1.75, -0.5, 200), 0.0, Vector3(1.75, -0.5, 100))
	_check("roads_shortest", way, PackedStringArray(["pho_nam"]))
	_check("roads_route_through", [roads.call("route_through", way, 1).error, roads.call("route_through", ["pho_nam", "ct_1"], 1).error != ""], ["", true])
	var cards: Array = roads.call("route_cards")
	_check("roads_route_cards", [cards.size(), cards[0].choices[0].meters > 500.0, cards[0].choices[0].seconds > 30.0, cards[0].choices[0].line.size() > 100], [3, true, true, true])
	_check("roads_guide", [roads.call("guide_start", "re_trai", PackedStringArray()).error, roads.call("guide_start", "x", PackedStringArray()).error != ""], ["", true])
	var guided: Dictionary = roads.call("guide_track", Vector3(1.75, -0.5, 200), 0.0, -1.0)
	_check("roads_guide_track", [guided.status, guided.move.kind, roads.call("guide_moves").size() > 2], ["on_route", "left", true])
	roads.call("reroute", Vector3(1.75, -0.5, 200), 0.0)
	var found := {}
	while found.is_empty():
		found = roads.call("rerouted")
	_check("roads_rerouted", [found.error, found.segments[0], found.points.size() > 100], ["", "pho_nam", true])
	_check("roads_debug_lists", [roads.call("nodes").size(), roads.call("segments").size(), roads.call("stop_lines").size(), roads.call("stalls").size()], [11, 11, 6, 20])
	_check("roads_lanes_links_spots", [roads.call("lanes").size() > 30, roads.call("links").size() > 20, roads.call("spots").size()], [true, true, 44])
	_check("roads_clear", [roads.call("is_clear", Vector3(0, 0, 200), 0.0), roads.call("is_clear", Vector3(100, 0, 150), 5.0)], [false, true])
	_check("roads_ground_height", snappedf(roads.call("ground_height", Vector3(100, 0, 150)), 0.001), -1.5)
	_check_signs(roads)
	_check_route(roads)
	_check_law()


## Bộ đọc luật qua cầu nối.
func _check_law() -> void:
	var law: Object = ClassDB.instantiate("CarSmlLaw")
	_check("law_before_load", law.call("find", "qua_toc_do", "o_to_con", "2026-01-01").error, "no_table")
	_check("law_load", law.call("load"), PackedStringArray())
	_check("law_dates", [law.call("is_date", law.call("checked_on")), law.call("is_date", "2026-02-30"), law.call("shift", "2028-01-31", 1, 1), law.call("shift", "x", 0, 1)], [true, false, "2028-03-01", ""])
	var days: PackedStringArray = law.call("days_of_change")
	_check("law_days_of_change", days.size() >= 2, true)
	_check("law_behaviours", "qua_toc_do" in law.call("behaviours", "o_to_con"), true)
	var found: Dictionary = law.call("find", "qua_toc_do", "o_to_con", days[-1])
	_check("law_find", [found.error, found.rules[0].has_all(["description", "source", "quote", "url", "verified", "penalty"]), found.rules[0].penalty.fine_min > 0], ["", true, true])
	_check("law_find_no_answer", [law.call("find", "qua_toc_do", "o_to_con", "2020-01-01").error, law.call("find", "bay", "o_to_con", days[-1]).error], ["no_data", "unknown"])


## Biển và đèn tín hiệu qua cầu nối.
func _check_signs(roads: Object) -> void:
	var speeds: Array = roads.call("spots").filter(func(s: Dictionary) -> bool: return s.kind == "speed")
	_check("signs_speed_spots", speeds.map(func(s: Dictionary) -> Array: return [s.id, s.signs[0].code, s.signs[0].value, s.size]).slice(0, 1), [["pho_vong.speed.70.nguoc", "P.127", 50.0, "do_thi"]])
	var heads: Array = roads.call("signal_heads")
	_check("signals_heads", [heads.size(), roads.call("signal_states", 0.0).size()], [8, 16])
	var straight: Dictionary = roads.call("signal_at", "pho_nam", 1, "", 21.0)
	_check("signals_lane_light", [straight.light, straight.left, straight.node], ["green", 1.0, "nga_tu"])
	_check("signals_own_left_turn", [roads.call("signal_at", "pho_tay", 1, "", 30.0).light, roads.call("signal_at", "pho_tay", 1, "left", 30.0).light], ["green", "red"])
	_check("signals_none_on_expressway", roads.call("signal_at", "ct_1", 1, "", 0.0), {})
	var bad: Array = roads.call("load_text", FileAccess.get_file_as_string(load("res://world/road_path.gd").data_dir().path_join("roads/thu_nut_giao.json")).replace("P.123a", "P.999"))
	var library: GDScript = load("res://world/signs/library.gd")
	_check("signs_atlas_and_library", [library.codes().size() > 40, library.tile("faces", "P.127/50").has("rect"), library.tile("glyphs", "Ố").has("rect")], [true, true, true])
	_check("signs_unknown_code_reported", bad.size() == 1 and "P.999" in bad[0].text, true)


## Tuyến đang chơi và các hàm mà cảnh phố dùng.
func _check_route(roads: Object) -> void:
	_check("roads_reload", roads.call("load_file", "thu_nut_giao"), [] as Array[Dictionary])
	var corners: Array = roads.call("corners")
	_check("roads_corners", [corners.size(), corners[0].has_all(["transform", "along", "across", "turn", "walk_along", "walk_across", "radius"])], [6, true])
	_check("roads_side_line", roads.call("side_line", "pho_nam", 1, 10.0, 20.0, 5.0, 1.0).size(), 3)
	var town: Dictionary = roads.call("segments")[0]
	_check("roads_segment_kind", [town["class"], town.zone, town.borders, town.median, town.bridges.size()], ["street", "dong_trong", PackedStringArray(["kerb", "kerb"]), 0.0, 0])
	_check("roads_under_bridge", roads.call("is_under_bridge", Vector3(0, 0, 200), 5.0), false)
	_check("roads_new_route", roads.call("load_file", "ha_noi_hai_phong_01"), [] as Array[Dictionary])
	var card: Dictionary = JSON.parse_string(roads.call("route", "ha_noi_hai_phong_01").info)
	_check("roads_route_card", [card.about.road_types.size(), card.start_pose.at.size(), card.zones.size() > 5, card.traffic_route], [4, 3, true, "doc_cao_toc"])
	_check("roads_internal_route_is_hidden", roads.call("route_cards").map(func(c: Dictionary) -> String: return c.id), ["ha_noi_hai_phong_01"])


## Xe do máy lái: đọc được dữ liệu, xếp đủ xe, xe chạy, báo vị trí.
func _check_traffic() -> void:
	var roads: Object = ClassDB.instantiate(ROADS_CLASS)
	var traffic: Object = ClassDB.instantiate(TRAFFIC_CLASS)
	_check("traffic_needs_roads", traffic.call("open", roads) != "", true)
	roads.call("load_file", "ha_noi_hai_phong_01")
	_check("traffic_opens", [traffic.call("open", roads), traffic.call("has_density", roads)], ["", true])
	var kinds: Array = traffic.call("kinds")
	_check("traffic_kinds", [kinds.size() > 5, kinds.all(func(k: Dictionary) -> bool: return k.has_all(["model", "size", "wheel_radius", "wheelbase", "bike"]))], [true, true])
	traffic.call("start", 1, 0.0)
	traffic.call("set_player", Transform3D(), Vector3.ZERO, Vector2(1, 2.5))
	var levels: Dictionary = traffic.call("levels")
	_check("traffic_levels", [Array(levels.ids), levels.default], [Settings.SCHEMA.density.options, Settings.SCHEMA.density.default])
	traffic.call("set_sight", 900.0, 500.0)
	_check("traffic_houses", traffic.call("houses_between", Vector3(172, 1.2, 1.8), Vector3(191.8, 1.5, 96)), true)
	traffic.call("log_passages")
	var fewer := -1
	for level: String in levels.ids:
		_check("traffic_takes_%s" % level, traffic.call("set_density", level), true)
		var wanted: int = traffic.call("wanted_cars") + traffic.call("wanted_bikes")
		_check("traffic_grows_at_%s" % level, wanted > fewer and wanted <= levels.most, true)
		fewer = wanted
	_check("traffic_refuses_unknown_level", traffic.call("set_density", "la"), false)
	traffic.call("set_target", 90)
	traffic.call("set_bikes", 130)
	traffic.call("populate")
	_check("traffic_populates", [traffic.call("wanted_cars"), traffic.call("wanted_bikes"), traffic.call("count")], [90, 130, 220])
	_check("traffic_reach", [traffic.call("reach_of", Vector3.ZERO, 500), traffic.call("reach_of", Vector3.ZERO, 0) < traffic.call("reach_of", Vector3.ZERO, 100)], [INF, true])
	var people: Dictionary = traffic.call("people", Vector3.ZERO, INF, 1.0)
	_check("traffic_populates_people", [traffic.call("wanted_people"), people.ids.size(), traffic.call("walker_kinds").size()], [150, 150, 6])
	traffic.call("no_player")
	for i in 40:
		traffic.call("step", i * float(traffic.call("tick")))
	var near: Dictionary = traffic.call("near", Vector3.ZERO, INF, 0.5)
	var passages: Array = traffic.call("passages")
	_check("traffic_passages", passages.is_empty() or passages[0].has_all(["id", "entered", "bike", "at", "half", "hidden"]), true)
	people = traffic.call("people", Vector3.ZERO, INF, 0.5)
	_check("people_walk", [people.at.size() == people.ids.size() and people.doings.size() == people.ids.size(), Array(people.speeds).max() > 0.5], [true, true])
	_check("people_nearby", traffic.call("people", people.at[0].origin, 1.0, 0.5).ids.has(people.ids[0]), true)
	_check("traffic_moves", [near.ids.size() == traffic.call("count"), near.at.size() == near.ids.size() and near.bends.size() == near.ids.size(), Array(near.speeds).max() > 5.0], [true, true, true])
	var lit: Dictionary = traffic.call("car", near.ids[0])
	_check("traffic_lamps", [near.lamps.size() == near.ids.size(), Array(near.lamps).max() > 0, lit.has_all(["brake_lamp", "left_lamp", "right_lamp"])], [true, true, true])
	var turns: Array = traffic.call("turns", 0)
	_check("traffic_turns", [turns.size() > 30, turns[0].at.size() > 20, traffic.call("turns", 99)], [true, true, []])
	var scenarios: Array = traffic.call("scenarios")
	_check("traffic_scenarios", [scenarios.size() >= 4, scenarios[0].has_all(["id", "scenario", "name", "places"]), traffic.call("parked").size() >= 4], [true, true, true])
	traffic.call("start", 1, 0.0)
	traffic.call("set_scenarios", false)
	var off: bool = traffic.call("scenarios_on")
	traffic.call("set_scenarios", true)
	_check("traffic_scenarios_switch", [off, traffic.call("scenarios_on")], [false, true])
	traffic.call("set_player_signal", -1)
	var begin: Dictionary = traffic.call("scenario_start", "cat_dau", 0)
	_check("traffic_scenario_start", [traffic.call("scenario_start", "khong_co", 0), begin.speed > 5.0], [{}, true])
	traffic.call("set_player", begin.at, -begin.at.basis.z * begin.speed, Vector2(0.94, 2.48))
	_check("traffic_rehearses", [traffic.call("rehearse", begin.case, begin.place), traffic.call("rehearse", 99, 0)], [true, false])
	traffic.call("step", 0.0)
	_check("traffic_scenario_runs", [traffic.call("scenario").get("id", ""), traffic.call("print_of_everything") != 0], ["cat_dau/co_xi_nhan", true])
	traffic.call("start", 1, 0.0)
	traffic.call("no_player")
	var id: int = traffic.call("place", "sedan", "ct_2", 1, 100.0, 20.0)
	traffic.call("direct", id, 15.0, "ct_dong")
	var car: Dictionary = traffic.call("car", id)
	var walker: int = traffic.call("place_walker", "nguoi_ba", "pho_1", 1, 60.0, 2.0)
	_check("traffic_places_a_person", [traffic.call("walker", walker).get("model"), traffic.call("walker", walker).get("crossing"), traffic.call("send_walker", walker, "pho_1", 1, 100.0), traffic.call("place_walker", "khong_co", "pho_1", 1, 0.0, 0.0), traffic.call("walker", 9999)], ["nguoi_ba", false, true, -1, {}])
	traffic.call("set_people", 0)
	_check("traffic_places_a_car", [car.segment, car.lane, car.model, traffic.call("place", "sedan", "khong_co", 1, 0.0, 0.0), traffic.call("events")], ["ct_2", 1, "sedan", -1, []])


func _check_updater() -> void:
	var updater: Object = ClassDB.instantiate("CarSmlUpdater")
	_check("update_config_opens", updater.call("open", "", ""), "")
	_check("update_only_from_github", [updater.call("url_allowed", updater.call("release_url")), updater.call("url_allowed", "http://127.0.0.1:80/x")], [true, false])
	_check("update_bad_json_reported", updater.call("read_release", "{", "0.1.0").error, "bad_release")


func _check_lights() -> void:
	var lights: Object = ClassDB.instantiate("CarLights")
	_check("lights_unknown_switch", lights.call("press", "khong_co"), false)
	_check("lights_press", lights.call("press", "high") and lights.call("press", "turn_left"), true)
	lights.call("advance", 0.1, 0.0, 1.0, 0.0, true, false, true)
	var s: Dictionary = lights.call("get_state")
	_check("lights_state", [s.low, s.high, s.turn, s.turn_left, s.turn_right, s.brake, s.reverse, s.horn, s.daylight], [true, true, "left", true, false, true, true, true, false])


## Lái CarSim trong một không gian vật lý riêng: mặt đường phẳng và một bức tường dày 20 cm.
func _check_car() -> void:
	var space := PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(space, true)
	var rids: Array[RID] = []
	rids.append_array(_static_box(space, Vector3(100, 1, 1000), Vector3(0, -0.5, 0)))
	rids.append_array(_static_box(space, Vector3(100, 2, 0.2), Vector3(0, 1, WALL_Z - 0.1)))

	var car: Object = ClassDB.instantiate(CAR_CLASS)
	_check("car_missing_file_reported", car.call("load_vehicle", "khong_co") != "", true)
	_check("car_load_vehicle", car.call("load_vehicle", "sedan_d"), "")
	car.call("set_world", PhysicsServer3D.space_get_direct_state(space), 1, [] as Array[RID])
	car.call("reset", Transform3D(Basis(Vector3.UP, PI / 2), Vector3(3, 0, 5)))
	_check("car_reset_keeps_pose", car.call("get_transform").is_equal_approx(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(3, 0, 5))), true)
	_check("car_park_lock_needs_brake", car.call("request_gear", "D"), false)

	var slow := _drive_into_wall(car, 30)
	var fast := _drive_into_wall(car, 120)
	print("[SMOKE] car 30fps=%s" % slow)
	print("[SMOKE] car 120fps=%s" % fast)
	_check("car_selector", slow.selected, true)
	_check("car_moves", slow.top_kmh > 60.0 and slow.rpm > 1000.0 and slow.gear >= 2, true)
	_check("car_on_ground", absf(slow.height) < 0.01, true)
	# Mũi xe cách gốc xe nửa chiều dài thân. Sai số 2 cm.
	_check("car_stopped_by_wall", slow.nearest - 4.963 / 2 > WALL_Z - 0.02 and slow.nearest - 4.963 / 2 < WALL_Z + 1.0, true)
	_check("car_bounces_off_wall", slow.bounce_kmh < -3.0, true)
	_check("car_reverses", slow.reverse_kmh < -5.0, true)
	_check("car_burns_fuel", slow.fuel_used_l > 0.0, true)
	var wheel: Dictionary = car.call("get_state")
	_check("car_steering_wheel_numbers", [snappedf(rad_to_deg(wheel.steering_wheel_max), 0.1), is_finite(wheel.steering_torque)], [542.5, true])
	_check("car_same_at_30_and_120_fps", slow.end.distance_to(fast.end) < 1e-4 and absf(slow.reverse_kmh - fast.reverse_kmh) < 1e-4, true)

	_check_suspension(car)
	_check_manual(car)
	_check_trip(car)

	for rid in rids:
		PhysicsServer3D.free_rid(rid)
	PhysicsServer3D.free_rid(space)


## Phanh gấp trên đường khô rồi đường ướt: thân xe chúi, tải dồn ra trước, đường ướt phanh dài hơn.
func _check_suspension(car: Object) -> void:
	var stops := {}
	for grip: float in [1.0, 0.7]:
		car.call("set_road_grip", grip)
		# Lùi xa bức tường của bài trước.
		car.call("reset", Transform3D(Basis(), Vector3(0, 0, 200)))
		car.call("set_input", 0.0, 1.0, 0.0, 0.0)
		car.call("request_gear", "D")
		car.call("set_input", 1.0, 0.0, 0.0, 0.0)
		for i in 6 * 60:
			car.call("advance", 1.0 / 60)
		var loaded: Dictionary = car.call("get_state")
		_check("car_engine_load_grip_%s" % grip, loaded.engine_load > 0.3 and loaded.engine_torque > 50.0, true)
		car.call("set_input", 0.0, 1.0, 0.0, 0.0)
		var speed: float = loaded.speed
		var from: float = loaded.distance_m
		for i in 60:
			car.call("advance", 1.0 / 60)
		var s: Dictionary = car.call("get_state")
		_check("car_dives_when_braking_grip_%s" % grip, s.pitch < -0.008 and s.wheel_travel[0] > 0.01 and s.wheel_load[0] > s.wheel_load[2] and s.abs_active, true)
		_check("car_state_is_complete", s.has_all(["roll", "traction_control_active"]), true)
		while s.speed > 0.1:
			car.call("advance", 1.0 / 60)
			s = car.call("get_state")
		stops[grip] = (s.distance_m - from) / (speed * speed)
	_check("car_stops_later_on_wet_road", stops[0.7] > stops[1.0] * 1.2, true)
	car.call("set_road_grip", 1.0)


## Xe số sàn qua cầu nối: máy tắt, đề, bị từ chối số khi chưa đạp côn, rồi nhả côn không ga thì chết máy.
func _check_manual(car: Object) -> void:
	car.call("set_aids", {})
	_check("manual_load_vehicle", car.call("load_vehicle", "sedan_d_mt"), "")
	car.call("reset", Transform3D(Basis(), Vector3(0, 0, 200)))
	var s: Dictionary = car.call("get_state")
	_check("manual_starts_switched_off", [s.manual, s.needs_clutch, s.needs_shifting, s.engine, s.selector, s.gears], [true, true, true, "off", "N", 6])
	_check("manual_state_is_complete", s.has_all(["clutch_grip", "input_rpm", "max_rpm", "parking_brake", "hill_hold", "auto_start"]), true)
	car.call("set_clutch", 1.0)
	car.call("set_input", 0.0, 1.0, 0.0, 0.0)
	_check("manual_press_start", car.call("press_start"), true)
	for i in 90:
		car.call("advance", 1.0 / 60)
	_check("manual_engine_runs", car.call("get_state").engine, "running")
	car.call("set_clutch", 0.0)
	car.call("set_input", 0.0, 0.0, 0.0, 0.0)
	_check("manual_gear_needs_clutch", [car.call("request_gear", "1"), car.call("get_state").refusal], [false, "clutch"])
	_check("manual_wrong_gear_grinds", car.call("get_state").grinds, 1)
	car.call("set_clutch", 1.0)
	car.call("set_input", 0.0, 0.0, 0.0, 0.0)
	_check("manual_first_gear", [car.call("request_gear", "+"), car.call("get_state").gear], [true, 1])
	car.call("set_clutch", 0.0)
	car.call("set_input", 0.0, 0.0, 0.0, 0.0)
	for i in 60:
		car.call("advance", 1.0 / 60)
	_check("manual_dumped_clutch_stalls", car.call("get_state").engine, "stalled")


## Lưu xe đang chạy cùng đèn, nạp vào xe khác; chuyến ở tuyến lạ hay chỗ không có mặt đường thì bị từ chối.
func _check_trip(car: Object) -> void:
	var folder := OS.get_temp_dir().path_join("carsml-smoke-%d" % OS.get_process_id())
	var trip: Object = ClassDB.instantiate(TRIP_CLASS)
	trip.call("open", folder)
	_check("trip_none_at_first", trip.call("look", "cao_toc_mau", "mau").has("route"), false)
	car.call("set_aids", {"auto_start": true})
	car.call("load_vehicle", "sedan_d")
	car.call("reset", Transform3D(Basis(), Vector3(0, 0, 200)))
	car.call("set_input", 0.0, 1.0, 0.0, 0.0)
	car.call("request_gear", "D")
	car.call("set_input", 1.0, 0.0, 0.0, 0.0)
	for i in 180:
		car.call("advance", 1.0 / 60)
	var lights: Object = ClassDB.instantiate("CarLights")
	lights.call("press", "high")
	var about := {"road": "cao_toc_mau", "route": "Thử", "route_id": "mau", "station": 12.5, "vehicle": "sedan_d", "seconds": 3.0, "distance_m": 20.5}
	_check("trip_save", trip.call("save", car, lights, about, true), "")
	_check("trip_save_in_background", [trip.call("save", car, lights, about, false), trip.call("flush")], ["", ""])
	var seen: Dictionary = trip.call("look", "cao_toc_mau", "mau")
	_check("trip_look", [seen.route, seen.station, seen.vehicle, seen.distance_m, seen.seconds, seen.moving, seen.problems.size()], ["Thử", 12.5, "sedan_d", 20.5, 3.0, true, 0])
	var then: Dictionary = car.call("get_state")
	var at: Transform3D = car.call("get_transform")
	car.call("reset", Transform3D(Basis(), Vector3(0, 0, 250)))
	var other: Object = ClassDB.instantiate("CarLights")
	_check("trip_restore", trip.call("restore", car, other), "")
	_check("trip_restores_car", [car.call("get_state") == then, car.call("get_transform") == at, other.call("get_state").high], [true, true, true])
	var empty := PhysicsServer3D.space_create()
	var lost: Object = ClassDB.instantiate(CAR_CLASS)
	lost.call("load_vehicle", "sedan_d")
	lost.call("set_world", PhysicsServer3D.space_get_direct_state(empty), 1, [] as Array[RID])
	_check("trip_needs_road_under_car", trip.call("restore", lost, other) != "", true)
	PhysicsServer3D.free_rid(empty)
	trip.call("reject")
	_check("trip_rejected", trip.call("look", "cao_toc_mau", "mau").has("route"), false)
	trip.call("save", car, lights, about, true)
	_check("trip_on_other_road_refused", [trip.call("look", "duong_khac", "mau").has("route"), trip.call("forget")], [false, ""])
	trip.call("save", car, lights, about, true)
	_check("trip_on_other_route_refused", [trip.call("look", "cao_toc_mau", "khac").has("route"), trip.call("forget")], [false, ""])
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)


func _check_lessons() -> void:
	var lesson: Object = ClassDB.instantiate(LESSON_CLASS)
	var roads: Object = ClassDB.instantiate(ROADS_CLASS)
	_check("lesson_list", lesson.call("list").map(func(l: Dictionary) -> Array: return [l.id, l.has("error"), l.get("road")])[0], ["do_vao_chuong", false, "san_tap"])
	roads.call("load_file", "thu_nut_giao")
	_check("yard_only_where_declared", roads.call("yard"), {})
	_check("lesson_needs_a_yard", lesson.call("open", roads, "do_vao_chuong", "sedan_d") != "", true)
	_check("yard_loads", roads.call("load_file", "san_tap"), [] as Array[Dictionary])
	var yard: Dictionary = roads.call("yard")
	_check("yard_has_everything", [yard.stalls.size() > 0, yard.cones.size() > 0, yard.cars.size(), yard.fences.size() > 0, yard.buildings.size(), yard.houses.size()], [true, true, 4, true, 1, 1])
	_check("lesson_bad_id", lesson.call("open", roads, "../x", "sedan_d") != "", true)
	_check("lesson_opens", [lesson.call("open", roads, "do_vao_chuong", "sedan_d"), lesson.call("target"), lesson.call("step").index], ["", "chuong_dich", 0])
	var setup: Dictionary = lesson.call("setup")
	_check("lesson_setup", [setup.manual, setup.engine_running, setup.aids.auto_clutch, setup.spawn.origin, setup.restart == setup.spawn], [false, true, false, Vector3(-16.5, 0, 36), true])
	var car: Object = ClassDB.instantiate(CAR_CLASS)
	car.call("load_vehicle", "sedan_d")
	car.call("reset", setup.spawn)
	_check("lesson_running", [lesson.call("advance", car, 0.0, 0.1), snappedf(lesson.call("seconds"), 0.01), lesson.call("fault")], ["running", 0.1, {}])
	# Đặt giữa hai chuồng: đè đúng hàng cọc.
	car.call("reset", Transform3D(yard.stalls[2].transform.basis, yard.stalls[2].transform.origin + Vector3(0.6, 0, 0.7)))
	_check("lesson_failed", [lesson.call("advance", car, 0.0, 0.1), lesson.call("fault").kind, lesson.call("fault").object, lesson.call("cones_hit").size() > 0], ["failed", "touch_cone", "cọc góc chuồng", true])
	lesson.call("restart")
	_check("lesson_restarts", [lesson.call("seconds"), lesson.call("cones_hit").size()], [0.0, 0])


## Đạp hết ga vào tường, dừng lại, rồi lùi ra. Trả các số đo dọc đường.
func _drive_into_wall(car: Object, fps: int) -> Dictionary:
	car.call("reset", Transform3D(Basis(), Vector3.ZERO))
	car.call("set_input", 0.0, 1.0, 0.0, 0.0)
	var m := {"selected": car.call("request_gear", "D"), "top_kmh": 0.0, "bounce_kmh": 0.0, "nearest": 0.0, "rpm": 0.0, "gear": 0}
	car.call("set_input", 1.0, 0.0, 0.0, 0.0)
	for i in 12 * fps:
		if i == 10 * fps:
			car.call("set_input", 0.0, 1.0, 0.0, 0.0)
		car.call("advance", 1.0 / fps)
		var s: Dictionary = car.call("get_state")
		if s.speed_kmh > m.top_kmh:
			m.top_kmh = s.speed_kmh
			m.rpm = s.rpm
			m.gear = s.gear
		m.bounce_kmh = minf(m.bounce_kmh, s.speed_kmh)
		m.nearest = minf(m.nearest, car.call("get_transform").origin.z)
	m.selected = m.selected and car.call("request_gear", "R")
	car.call("set_input", 0.5, 0.0, 0.3, 0.0)
	for i in 3 * fps:
		car.call("advance", 1.0 / fps)
	var state: Dictionary = car.call("get_state")
	m.reverse_kmh = state.speed_kmh
	m.fuel_used_l = state.fuel_used_l
	m.end = car.call("get_transform").origin
	m.height = m.end.y
	return m


func _static_box(space: RID, size: Vector3, center: Vector3) -> Array[RID]:
	var shape := PhysicsServer3D.box_shape_create()
	PhysicsServer3D.shape_set_data(shape, size / 2)
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(body, shape)
	PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), center))
	PhysicsServer3D.body_set_space(body, space)
	return [body, shape]


func _check(check: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		_failures += 1
	print("[SMOKE] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", check, actual, expected])
