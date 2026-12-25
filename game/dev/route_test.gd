extends "res://dev/net_test.gd"
## Bảo vệ: V03-03 "lái được từ bãi đỗ đến lối ra"; V04-01, V04-07 (xe không lấn vào cột, cây); mục 14, 15.
## Test tuyến đang chơi (data/roads/ha_noi_hai_phong_01.json) với đủ cảnh hai bên, chạy qua `--drive-test <bài>`:
## hnhp_drive  Tài xế máy đi từ ô đỗ tới đích: ra khỏi bãi, đúng làn, không vượt đèn đỏ, dừng ở vạch không đèn, giữ tốc độ, không vấp, không rời đường.
## hnhp_scene  Không vật nào nằm trong phần xe chạy hay che vạch dừng, chỗ cột đèn; nhà cạnh nhau không lặp; đích và vùng ánh sáng đúng. Không xe
##             nào sinh ra hay chạy lấn vào cột, thân cây, nhà, kể cả xe buýt ôm cua.
## hnhp_seams  Dò mặt va chạm dọc mọi làn, mọi đường rẽ và cả tuyến.   Lưu chuyến trên tuyến này: route_trip_test.gd.

const Sidewalk := preload("res://dev/traffic_sidewalk.gd")
const RoutePilot := preload("res://dev/route_pilot.gd")
const Solids := preload("res://world/solids.gd")
const Traffic := preload("res://traffic/traffic.gd")
const HousePlan := preload("res://world/town/house_plan.gd")

const HNHP := "ha_noi_hai_phong_01"
## Nút giao trên tuyến; trừ LIT, nút không có đèn.
const START_NODES := ["nga_tu_1", "nga_ba", "nga_tu_2", "nga_tu_3", "nga_ba_cao_toc", "nga_ba_cuoi"]
const LIT := 5
## Được phép quá giới hạn chừng này lúc đang chỉnh ga, km/h.
const OVER := 3.0
## Hộp dò vật cản trong mỗi làn: rộng, cao, dài; đáy cách mặt đường chừng này.
const LANE_BOX := Vector3(2.6, 3.4, 4.0)
const LANE_BOX_LIFT := 0.35
## Số phút giao thông của `_check_posts` `[ước]`, và chỗ hở ít nhất giữa thân xe với vật ven đường, m.
const MINUTES := 10
const POST_ROOM := 0.1
const TICK := 0.05
const EYE := 1.2
const SIGNAL_HEIGHT := 3.0

var _box := BoxShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	super()
	file = HNHP


func _ready() -> void:
	var mode: String = (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1]
	if mode == "hnhp_drive":
		await _whole_route()
	elif mode == "hnhp_seams":
		await _seams()
	else:
		await _scene()
	finish()


func _open() -> Node3D:
	var before := Time.get_ticks_usec()
	var main: Node3D = Main.instantiate()
	main.road = HNHP
	add_child(main)
	check("scene_opens", main.error, "")
	# Đường trống: bài này đo riêng mặt đường và cảnh. Lái giữa dòng xe là bài hnhp_traffic.
	main.traffic.amount = 0
	main.traffic.restart()
	print("[DRIVE] dựng cả cảnh %.2f s, riêng phố và ngoại thành %.2f s" % [(Time.get_ticks_usec() - before) / 1e6, main.scenery.build_seconds if main.scenery else -1.0])
	return main


func _whole_route() -> void:
	var main := _open()
	if failures:
		return
	var path: RoadPath = main.path
	var car: Node3D = main.car
	var pilot := RoutePilot.new(path, -1.0, main.signals)
	car.driver = pilot
	check("starts_in_a_stall", [path.data.start_pose != null, absf(main.place.y) > path.walk_at(path.start, 1.0)], [true, true])
	var lights: Array = main.signals.on_route(path)
	check("one_stop_line_per_junction", [lights.size(), pilot.stops.size()], [LIT, START_NODES.size() - LIT])
	var ran_red := []
	var passed := []
	var waited := 0
	var was: float = path.start
	await frames(60)
	var worst := {"ground": 0.0, "lane": 0.0, "jolt": 0.0, "bump": 0.0, "over": 0.0}
	var at := worst.duplicate()
	var off := []
	var wheels := 4
	var speed: float = car.state.speed
	var rise := 0.0
	var y: float = car.position.y
	var ticks := 0
	var next_mark := 0.0
	var top := 0.0
	var joined_at := 0.0
	var remaining: float = path.finish - main.place.x
	var backwards := 0
	while not main.has_arrived and ticks < 900 * 60 and car.position.y > -10.0:
		await frames(1)
		ticks += 1
		var s: float = main.place.x
		var v: float = car.state.speed
		# Khoảnh khắc bánh đứng hẳn sau khi phanh không tính là va.
		if minf(v, speed) > 1.0:
			_worst(worst, at, "jolt", absf(v - speed) * 60.0, s)
		speed = v
		var nose: float = s + RoutePilot.NOSE
		for l: Dictionary in lights:
			var light: Dictionary = main.signals.light_for(l.segment, l.lane, l.turn)
			if was < l.s and nose >= l.s:
				passed.append("%s: %s, còn %.1f s" % [l.segment, light.light, light.left])
				if light.light == "red":
					ran_red.append(l.segment)
			waited += int(light.light == "red" and v < 0.2 and l.s - nose > 0.0 and l.s - nose < 2.5)
		was = nose
		var climb := (car.position.y - y) * 60.0
		y = car.position.y
		_worst(worst, at, "bump", absf(climb - rise) * 60.0, s)
		rise = climb
		wheels = mini(wheels, car.state.wheels_on_ground)
		top = maxf(top, v * 3.6)
		_worst(worst, at, "over", v * 3.6 - path.speed_limit(s), s)
		if path.finish - s > remaining + 0.5:
			backwards += 1
		remaining = path.finish - s
		if pilot.joined:
			if joined_at == 0.0:
				joined_at = s
			_worst(worst, at, "ground", absf(car.position.y - path.at(s, main.place.y).y), s)
			_worst(worst, at, "lane", absf(main.place.y - path.drive_x(s)), s)
			if not _inside(path, car, s):
				off.append(s)
		if s >= next_mark:
			print("[DRIVE] t=%5.1fs s=%4.0f x=%5.2f y=%5.2f %5.1f km/h (giới hạn %d)" % [ticks / 60.0, s, main.place.y, car.position.y, v * 3.6, path.speed_limit(s)])
			next_mark = s + 250.0
	print("[DRIVE] %.0f s mô phỏng, %.0f m, vào làn ở s=%.0f, nhanh nhất %.0f km/h, xấu nhất %s tại lý trình %s" % [ticks / 60.0, path.finish - path.start, joined_at, top, worst, at])
	print("[DRIVE] khoảng từ mũi xe tới vạch dừng không đèn: %s; qua đèn: %s; đứng chờ đèn đỏ %.1f s" % [pilot.gaps, passed, waited / 60.0])
	check("passes_every_light", passed.size(), LIT)
	check("never_crosses_on_red", ran_red, [])
	check("waits_at_red", waited > 60, true)
	check("reaches_finish", main.has_arrived, true)
	check("arrival_is_told", main.hud._banner.text.begins_with("Đã đến"), true)
	check("remaining_distance_only_shrinks", backwards, 0)
	check("joins_the_road_from_the_stall", joined_at > 0.0 and joined_at - path.start < 25.0, true)
	check("stays_on_road", off.slice(0, 5), [])
	check("four_wheels_on_ground", wheels, 4)
	check("follows_ground_within_5cm", worst.ground < 0.05, true)
	check("keeps_the_planned_lane", worst.lane < 0.6, true)
	check("keeps_the_speed_limits", worst.over < OVER, true)
	check("reaches_expressway_speed", top > 90.0, true)
	check("stops_at_every_line", [pilot.gaps.size(), pilot.gaps.all(func(g: float) -> bool: return g > 0.0 and g < 2.5)], [START_NODES.size() - LIT, true])
	check("no_invisible_obstacle", worst.jolt < MAX_JOLT, true)
	check("road_is_there_before_the_car", main.stream.late, 0)
	check("no_bump_on_seams", worst.bump < MAX_BUMP, true)
	main.queue_free()
	await frames(3)


func _scene() -> void:
	var main := _open()
	if failures:
		return
	await frames(5)
	var path: RoadPath = main.path
	var scenery: Node3D = main.scenery
	var space: PhysicsDirectSpaceState3D = get_viewport().find_world_3d().direct_space_state
	main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	_check_data(path)
	_check_houses(scenery)
	# Dò khắp mạng nên cần mọi đoạn cùng có mặt.
	main.stream.load_everything()
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check_lanes_free(path, space)
	_check_sight(path, space)
	_check_screens(main, space)
	_check_light(main)
	await _check_posts(main)
	_check_sidewalk_file(main)
	main.queue_free()
	await frames(2)


## V04-03: người đi bộ tránh cây, cột, xe đỗ theo data/people/sidewalk_*.json, nên file phải đúng với cảnh. Đổi cách bày vỉa hè thì ghi lại file bằng
## dev/traffic_sidewalk.gd.
func _check_sidewalk_file(main: Node3D) -> void:
	var text := FileAccess.get_file_as_string(Sidewalk.path_of(main.road))
	var known := {}
	for post: Array in JSON.parse_string(text).posts:
		known.get_or_add(Vector2i(roundi(post[0]), roundi(post[1])), []).append(post)
	# Đồ đạc nhỏ thì xét một phần năm số khúc phố; cây, cột, biển thì xét hết.
	var seen := Sidewalk.collect(main, 5)
	var strange := seen.filter(func(post: Array) -> bool:
		for x: int in [-1, 0, 1]:
			for z: int in [-1, 0, 1]:
				for old: Array in known.get(Vector2i(roundi(post[0]) + x, roundi(post[1]) + z), []):
					if absf(old[0] - post[0]) < 0.05 and absf(old[1] - post[1]) < 0.05 and absf(old[3] - post[3]) < 0.05 and absf(old[4] - post[4]) < 0.05:
						return false
		return true)
	print("[DRIVE] vật trên vỉa hè: %d vật trong cảnh, lệch với file %s" % [seen.size(), strange.slice(0, 5)])
	check("sidewalk_file_matches_the_scene", [seen.size() > 1000, strange.size()], [true, 0])


func _check_data(path: RoadPath) -> void:
	var total := path.finish - path.start
	check("route_is_5_to_8_km", total > 5000.0 and total < 8000.0, true)
	var about: Dictionary = path.data.about
	var missing := ["end_name", "minutes", "road_types", "directions", "weather", "traffic_note", "map_version", "data_source", "validation_status"].filter(
		func(k: String) -> bool: return not about.has(k) or str(about[k]).is_empty())
	missing.append_array(["name", "start_name", "destination", "difficulty", "status"].filter(func(k: String) -> bool: return str(path.data.get(k, "")) in ["", "<null>"]))
	check("section_14_fields_are_filled", missing, [])
	var kinds := {}
	for n: Dictionary in path.net.call("nodes"):
		kinds[n.id] = n.kind
	check("junctions_on_the_way", START_NODES.filter(func(n: String) -> bool: return kinds.get(n) == "junction"), START_NODES)
	# Mọi nhánh của nút giao có đèn đều có chỗ cột đèn và vạch dừng.
	var signs := {}
	for spot: Dictionary in path.net.call("spots"):
		signs[spot.kind] = signs.get(spot.kind, 0) + 1
	print("[DRIVE] chỗ đặt biển, đèn: ", signs)
	var dark: Array = path.net.call("stop_lines").filter(func(l: Dictionary) -> bool: return l.node != "nga_ba_cao_toc" and not path.net.call("spots").any(
		func(s: Dictionary) -> bool: return s.kind == "signal" and s.segment == l.segment and absf(s.s - l.s) < 15.0))
	check("signal_spots_at_every_lit_stop_line", dark, [])


## Hai nhà cạnh nhau trong cùng dãy không được giống nhau.
func _check_houses(scenery: Node3D) -> void:
	var twins := []
	var count := 0
	for strip: Node3D in scenery.strips:
		for i in strip.houses.size():
			count += 1
			if i > 0 and HousePlan.style_of(strip.houses[i]) == HousePlan.style_of(strip.houses[i - 1]):
				twins.append("%s %d" % [strip.name, i])
	print("[DRIVE] %d dãy phố, %d nhà" % [scenery.strips.size(), count])
	check("streets_have_houses", count > 300, true)
	check("no_twin_neighbours", twins, [])


## Kéo một hộp cỡ xe tải nhỏ dọc mọi làn và mọi đường rẽ: không được chạm nhà, cột, cây, hộ lan.
func _check_lanes_free(path: RoadPath, space: PhysicsDirectSpaceState3D) -> void:
	var lines := []
	for lane: Dictionary in path.net.call("lanes"):
		lines.append(["%s làn %d" % [lane.segment, lane.lane], lane.points])
	for link: Dictionary in path.net.call("links"):
		if not link.points.is_empty():
			lines.append(["%s: %s → %s" % [link.node, link.from, link.to], link.points])
	var box := BoxShape3D.new()
	box.size = LANE_BOX
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = SOLID
	var blocked := []
	var tries := 0
	for l: Array in lines:
		for i in l[1].size() - 1:
			var a: Vector3 = l[1][i]
			var b: Vector3 = l[1][i + 1]
			if a.distance_to(b) < 0.05:
				continue
			var basis := Basis.looking_at(b - a)
			query.transform = Transform3D(basis, (a + b) / 2 + basis.y * (LANE_BOX.y / 2 + LANE_BOX_LIFT))
			tries += 1
			for hit: Dictionary in space.intersect_shape(query, 4):
				blocked.append("%s %s chạm %s" % [l[0], a.snappedf(0.1), hit.collider.get_path().get_concatenated_names().get_slice("/", 3) + "/" + hit.collider.name])
	print("[DRIVE] dò %d chỗ trên %d làn và đường rẽ, bị chắn %d" % [tries, lines.size(), blocked.size()])
	for problem: String in blocked.slice(0, 10):
		print("[DRIVE] ", problem)
	check("lanes_are_free", [tries > 3000, blocked.size()], [true, 0])


## Ngồi ở ghế lái cách vạch dừng 15 và 35 m phải thấy vạch và chỗ đầu đèn; chỗ chân cột đèn, biển không bị vật khác chiếm.
func _check_sight(path: RoadPath, space: PhysicsDirectSpaceState3D) -> void:
	var hidden := []
	var see := func(from: Vector3, to: Vector3, what: String) -> void:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, SOLID))
		if not hit.is_empty() and hit.position.distance_to(to) > 0.4:
			hidden.append("%s khuất sau %s ở %s" % [what, hit.collider.name, hit.position.snappedf(0.1)])
	var signals: Array = path.net.call("spots").filter(func(s: Dictionary) -> bool: return s.kind == "signal")
	var lengths := {}
	for seg: Dictionary in path.net.call("segments"):
		lengths[seg.id] = seg
	for line: Dictionary in path.net.call("stop_lines"):
		var middle: Vector3 = (line.from + line.to) / 2
		for back: float in [15.0, 35.0]:
			var s: float = line.s - back * line.lane_sign
			if s < 0.0 or s > lengths[line.segment].length:
				continue
			var side: int = line.lane_sign
			var edge: Vector3 = path.net.call("side_line", line.segment, side, s, s, 1.0, 0.0)[0]
			var edge_there: Vector3 = path.net.call("side_line", line.segment, side, line.s, line.s, 1.0, 0.0)[0]
			# Mắt ở giữa làn: cùng khoảng cách tới mép như giữa vạch.
			var eye: Vector3 = edge + (path.net.call("side_line", line.segment, side, s, s, 1.0, -edge_there.distance_to(middle))[0] - edge) + Vector3.UP * EYE
			for p: Vector3 in [line.from, middle, line.to]:
				see.call(eye, p + Vector3.UP * 0.05, "vạch dừng %s/%s" % [line.node, line.segment])
			for spot: Dictionary in signals:
				if spot.segment == line.segment and spot.transform.origin.distance_to(middle) < 25.0:
					see.call(eye, spot.transform.origin + Vector3.UP * SIGNAL_HEIGHT, "đèn %s" % spot.id)
	var taken := []
	var pole := CylinderShape3D.new()
	pole.radius = 0.2
	pole.height = 2.5
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = pole
	query.collision_mask = SOLID
	for spot: Dictionary in path.net.call("spots"):
		query.transform = Transform3D(Basis(), spot.transform.origin + Vector3.UP * 1.7)
		for hit: Dictionary in space.intersect_shape(query, 4):
			# Cột của chính chỗ này thì phải đứng ở đây.
			var owner_name := String(hit.collider.get_parent().name)
			if owner_name in [String(spot.id).validate_node_name(), "Signals_%s" % _node_of(path, spot)]:
				continue
			taken.append("%s (%s) vướng %s" % [spot.id, spot.kind, hit.collider.get_parent().name])
	for problem: String in hidden.slice(0, 10) + taken.slice(0, 10):
		print("[DRIVE] ", problem)
	check("stop_lines_and_signals_in_sight", hidden.size(), 0)
	check("sign_and_signal_spots_are_free", taken.size(), 0)


## Nút giao mà cột đèn ở `spot` phục vụ, rỗng khi chỗ này không phải cột đèn.
static func _node_of(path: RoadPath, spot: Dictionary) -> String:
	for line: Dictionary in path.net.call("stop_lines"):
		if spot.kind == "signal" and line.segment == spot.segment and line.lane_sign == spot.lane_sign and absf(line.s - spot.s) < 15.0:
			return line.node
	return ""


## Dãy nhà mà lõi coi là che xe khỏi mắt người chơi (V04-04) phải thật sự chắn: nối mắt ở các làn trong phố với nóc xe ở các làn khác, chỗ nào lõi bảo khuất
## thì tia thẳng phải chạm nhà.
func _check_screens(main: Node3D, space: PhysicsDirectSpaceState3D) -> void:
	var core: RefCounted = main.traffic.core
	core.call("no_player")
	core.call("start", 3, 0.0)
	core.call("set_density", "un_tac")
	core.call("populate")
	var eyes: Array[Vector3] = []
	var roofs: Array[Vector3] = []
	var spots: Array = core.call("near", Vector3.ZERO, 1400.0, 1.0).at
	for i in spots.size():
		if i % 2:
			eyes.append(spots[i].origin + Vector3.UP * (1.2 if i % 4 == 1 else 3.0))
		else:
			roofs.append(spots[i].origin + Vector3.UP * 2.6)
	var screened := 0
	var open := []
	for eye in eyes:
		for roof in roofs:
			if eye.distance_to(roof) > 60.0 and core.call("houses_between", eye, roof):
				screened += 1
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, roof, SOLID)).is_empty():
					open.append([eye, roof])
	print("[DRIVE] %d cặp mắt và nóc xe bị nhà che theo lõi, %d cặp thật ra thấy nhau %s" % [screened, open.size(), open.slice(0, 5)])
	check("houses_really_screen", [screened > 1000, open.size()], [true, 0])


## Ánh sáng phố đổi dần chứ không nhảy.
func _check_light(main: Node3D) -> void:
	var path: RoadPath = main.path
	var last: float = main.scenery.town_amount(path.start)
	check("town_light_at_the_start", last, 1.0)
	var jump := 0.0
	var least := 1.0
	var s := path.start
	while s < path.finish:
		var now: float = main.scenery.town_amount(s)
		jump = maxf(jump, absf(now - last))
		least = minf(least, now)
		last = now
		s += 5.0
	check("town_light_blends", [least, last, jump < 0.03], [0.0, 1.0, true])


## Mọi loại xe qua mọi đường rẽ, vì chạy ngẫu nhiên thì có chỗ rẽ hiếm khi có xe buýt; rồi dòng xe ở mật độ game chạy khắp mạng, để có đổi làn và xe
## máy luồn theo mép.
func _check_posts(main: Node3D) -> void:
	# Chỉ cần lõi: trong cảnh không có thân xe nào, nên phép dò chỉ thấy vật ven đường.
	main.set_process(false)
	main.traffic.running = false
	var core: RefCounted = main.traffic.core
	var kinds: Array = core.call("kinds")
	var bad := {}
	var lanes := {}
	var looked := 0
	var turns := 0
	for k in kinds.size():
		for turn: Dictionary in core.call("turns", k):
			turns += 1
			for at: Transform3D in turn.at:
				var beside := _beside(at, kinds[k].size, POST_ROOM)
				if beside != "":
					bad["%s: %s rẽ %s/%d>%s/%d" % [beside, kinds[k].model, turn.from, turn.from_lane, turn.to, turn.to_lane]] = at.origin
	check("every_turn_is_swept", turns >= kinds.size() * 30, true)
	core.call("no_player")
	core.call("start", 11, 0.0)
	core.call("set_density", Settings.value("density"))
	core.call("populate")
	check("the_road_is_full", core.call("count") > 0.98 * (core.call("wanted_cars") + core.call("wanted_bikes")), true)
	for tick in MINUTES * 60 * 20:
		# Hai nhịp một lần: xe nhanh nhất đi chưa tới 3 m, ngắn hơn thân xe, nên không cột nào lọt giữa hai lần dò.
		if tick % 2 == 0:
			var now: Dictionary = core.call("near", Vector3.ZERO, INF, 1.0)
			for i in now.ids.size():
				looked += 1
				var beside := _beside(now.at[i], kinds[now.kinds[i]].size, POST_ROOM)
				var on: Dictionary = core.call("car", now.ids[i])
				if beside != "":
					bad["%s: %s" % [beside, on.get("segment", on.get("junction"))]] = "%s ở %s" % [on.model, now.at[i].origin]
				if on.has("segment"):
					lanes["%s/%d" % [on.segment, on.lane]] = true
		core.call("step", tick * TICK)
		if tick % 200 == 0:
			await frames(1)
	print("[DRIVE] quét %d lượt rẽ của %d loại xe; %d phút giao thông, dò %d lần, xe đã chạy trên %d làn" % [turns, kinds.size(), MINUTES, looked, lanes.size()])
	check("looked_at_every_car", looked > 100000, true)
	for where: String in bad:
		print("[DRIVE] lấn: %s, %s" % [where, bad[where]])
	check("no_car_runs_into_the_roadside", bad.size(), 0)
	# Ca âm: dựng một cột giữa làn thì phép dò phải thấy.
	var at: Transform3D = core.call("near", Vector3.ZERO, INF, 1.0).at[0]
	Solids.roadside(self, [Solids.pole(0.1, 5.0, at)])
	await frames(2)
	check("the_checker_sees_a_post_in_the_lane", _beside(at, kinds[0].size, 0.0) != "", true)


## Vật rắn ven đường nằm trong thân xe nới rộng thêm `room` mét; rỗng là không có. Mặt đường và xe khác không tính.
func _beside(at: Transform3D, size: Vector3, room: float) -> String:
	_box.size = Vector3(size.x + room * 2, size.y - 0.3, size.z + room * 2)
	_query.shape = _box
	_query.collision_mask = SOLID
	_query.transform = at.orthonormalized().translated_local(Vector3.UP * (size.y + 0.3) / 2)
	for hit: Dictionary in get_viewport().find_world_3d().direct_space_state.intersect_shape(_query, 8):
		var body: Node = hit.collider
		if not body.name.begins_with("Ground") and not body.get_parent() is Traffic:
			return "%s/%s" % [body.get_parent().name, body.name]
	return ""
