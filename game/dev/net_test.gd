extends "res://dev/test_steps.gd"
## Bảo vệ: V03-02 "sửa file dữ liệu là đổi được đường", V03-04 (dừng đèn đỏ); mục 16, 49.
## Test mạng đường thử (data/roads/thu_nut_giao.json), chạy qua `--drive-test <bài>`:
## net_merge  Phố Nam, rẽ phải ở ngã tư, thẳng qua ngã ba, đường dẫn, nhập cao tốc, ra ở lối ra.
## net_straight  Đi thẳng qua ngã tư, vòng lại và rẽ thẳng qua lần hai.   net_left  Rẽ trái ở ngã tư và ở ngã ba.
## net_seams  Dò mặt va chạm dọc mọi làn và mọi đường rẽ: không hở, không gờ.
## net_view  Màn hình xem đường: hiện đủ tên nút, làn, lỗi dữ liệu.

const Main := preload("res://main.tscn")
const RoadPath := preload("res://world/road_path.gd")
const Road := preload("res://world/road.gd")
const NetPilot := preload("res://dev/net_pilot.gd")

const ROUTES := {"net_merge": "qua_cao_toc", "net_straight": "di_thang", "net_left": "re_trai"}
const HALF := Vector2(1.879 / 2, 4.963 / 2)
## Đánh lái và phanh êm thì chậm lại không quá mức này, m/s². Hơn là đã vấp vật gì đó.
const MAX_JOLT := 6.0
## Thân xe nảy nhanh hơn mức này (m/s² theo chiều đứng) là vấp gờ.
const MAX_BUMP := 6.0
const RAY_STEP := 0.15
const MAX_LIP := 0.004

var file := "thu_nut_giao"


func _ready() -> void:
	var mode: String = (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1]
	if ROUTES.has(mode):
		await _drive(ROUTES[mode])
	elif mode == "net_seams":
		await _seams()
	else:
		await _view()
	finish()


func _drive(route: String) -> void:
	var main: Node3D = Main.instantiate()
	main.road = file
	main.route = route
	add_child(main)
	check("scene_opens", main.error, "")
	if failures:
		return
	var path: RoadPath = main.path
	var car: Node3D = main.car
	car.driver = NetPilot.new(path, -1.0, main.signals)
	var lights: Array = main.signals.on_route(path)
	var ran_red := []
	var passed := []
	var waited := 0
	var was: float = path.start + NetPilot.NOSE
	await frames(60)
	var worst := {"off": 0, "ground": 0.0, "lane": 0.0, "jolt": 0.0, "bump": 0.0, "wheels": 4}
	var at := {"ground": 0.0, "lane": 0.0, "jolt": 0.0, "bump": 0.0, "off": -1.0}
	var speed: float = car.state.speed
	var rise := 0.0
	var y: float = car.position.y
	var visited := []
	var next_mark := 0.0
	var ticks := 0
	while not main.has_arrived and ticks < 400 * 60 and car.position.y > -10.0:
		await frames(1)
		ticks += 1
		var place: Vector2 = main.place
		var v: float = car.state.speed
		# Lúc bánh dừng hẳn ở vạch, vận tốc còn lại mất trong một nhịp; đó không phải là vấp.
		if v > 0.5:
			_worst(worst, at, "jolt", absf(v - speed) * 60.0, place.x)
		speed = v
		# Mũi xe chạm vạch dừng lúc đèn đỏ là vượt đèn đỏ.
		var nose: float = place.x + NetPilot.NOSE
		for l: Dictionary in lights:
			var light: Dictionary = main.signals.light_for(l.segment, l.lane, l.turn)
			if was < l.s and nose >= l.s:
				passed.append("%s %s: %s, còn %.1f s" % [l.segment, l.turn, light.light, light.left])
				if light.light == "red":
					ran_red.append(l.segment)
			waited += int(light.light == "red" and v < 0.2 and l.s - nose > 0.0 and l.s - nose < 2.0)
		was = nose
		# Tốc độ lên xuống của thân xe, trừ độ dốc của đường.
		var climb := (car.position.y - y) * 60.0
		y = car.position.y
		_worst(worst, at, "bump", absf(climb - rise) * 60.0, place.x)
		rise = climb
		worst.wheels = mini(worst.wheels, car.state.wheels_on_ground)
		_worst(worst, at, "ground", absf(car.position.y - path.at(place.x, place.y).y), place.x)
		_worst(worst, at, "lane", absf(place.y - path.drive_x(place.x)), place.x)
		if not _inside(path, car, place.x):
			worst.off += 1
			at.off = place.x
		var here: Dictionary = path.net.call("locate", car.position, -car.rotation.y)
		var name_here: String = here.get("junction", "") if here.get("junction", "") != "" else here.get("segment", "ngoài đường")
		if visited.is_empty() or visited[-1] != name_here:
			visited.append(name_here)
		if place.x >= next_mark:
			print("[DRIVE] t=%5.1fs s=%4.0f x=%5.2f y=%5.2f %5.1f km/h (giới hạn %d) %s" % [ticks / 60.0, place.x, place.y, car.position.y, v * 3.6, path.speed_limit(place.x), name_here])
			next_mark = place.x + 100.0
	print("[DRIVE] %.1f s mô phỏng, xấu nhất %s tại lý trình %s" % [ticks / 60.0, worst, at])
	print("[DRIVE] đi qua: ", " > ".join(visited))
	print("[DRIVE] qua vạch dừng: %s; đứng chờ đèn đỏ %.1f s" % [passed, waited / 60.0])
	check("passes_every_light", passed.size(), lights.size())
	check("never_crosses_on_red", ran_red, [])
	if route == "di_thang":
		check("three_lit_junctions_and_waits_at_red", lights.size() == 3 and waited > 60, true)
	check("reaches_finish", main.has_arrived, true)
	check("stays_on_road", worst.off, 0)
	check("four_wheels_on_ground", worst.wheels, 4)
	check("follows_ground_within_5cm", worst.ground < 0.05, true)
	check("keeps_the_planned_lane", worst.lane < 0.6, true)
	check("no_invisible_obstacle", worst.jolt < MAX_JOLT, true)
	check("no_bump_on_seams", worst.bump < MAX_BUMP, true)
	var expected := []
	for name: String in path.segments:
		expected.append(name.trim_prefix("-"))
	check("passes_the_segments_in_order", visited.filter(func(n: String) -> bool: return n in expected), expected)
	main.queue_free()
	var until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame


func _worst(worst: Dictionary, at: Dictionary, what: String, value: float, s: float) -> void:
	if value > worst[what]:
		worst[what] = value
		at[what] = s


## Bốn góc thân xe nằm giữa hai mép mặt đường, chưa chạm hộ lan hay bó vỉa.
func _inside(path: RoadPath, car: Node3D, hint: float) -> bool:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p: Vector3 = car.transform * Vector3(corner.x * HALF.x, 0, corner.y * HALF.y)
		var here: Dictionary = path.net.call("locate", p, -car.rotation.y)
		if here.is_empty():
			return false
		var at := path.locate(p, hint)
		if here.junction == "" and absf(at.y) > path.border_at(at.x, signf(at.y)):
			return false
	return true


## Bắn tia xuống dọc tim từng làn và từng đường rẽ, cùng hai vệt bánh.
func _seams() -> void:
	var path := RoadPath.new()
	check("loads", path.load_file(file), "")
	add_child(Road.new(path))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = get_viewport().find_world_3d().direct_space_state
	var lines := []
	for lane: Dictionary in path.net.call("lanes"):
		lines.append(["%s làn %d" % [lane.segment, lane.lane], lane.points])
	for link: Dictionary in path.net.call("links"):
		if not link.points.is_empty():
			lines.append(["%s: %s → %s" % [link.node, link.from, link.to], link.points])
	# Dọc cả ba tuyến theo đường xe chạy, để qua đúng các mép nối giữa đoạn và nút.
	for id: String in path.net.call("route_ids"):
		path.use_route(id)
		var line := PackedVector3Array()
		var s := 0.0
		while s < path.length:
			line.append(path.at(s, path.drive_x(s)))
			s += 1.0
		lines.append(["tuyến " + id, line])
	var rays := 0
	var holes := []
	var lips := []
	for l: Array in lines:
		for side: float in [-0.8, 0.0, 0.8]:
			var last := INF
			for i in l[1].size() - 1:
				var a: Vector3 = l[1][i]
				var b: Vector3 = l[1][i + 1]
				var right := (b - a).cross(Vector3.UP).normalized()
				var n := maxi(1, ceili(a.distance_to(b) / RAY_STEP))
				for j in n:
					# Lùi vào 1 cm: đầu đường cụt là mép lưới, tia bắn đúng mép thì trúng hay trượt đều được.
					var p := a.lerp(b, float(j) / n) + right * side + (b - a).normalized() * 0.01
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN, SOLID))
					rays += 1
					if hit.is_empty():
						holes.append("%s %s" % [l[0], p])
						continue
					var slope := absf(b.y - a.y) / maxf(a.distance_to(b), 0.01) * RAY_STEP
					if last < INF and absf(hit.position.y - last) > MAX_LIP + slope * 1.5 + 0.001:
						lips.append("%s %s cao %.4f" % [l[0], p, hit.position.y - last])
					last = hit.position.y
	print("[DRIVE] %d tia trên %d đường, hở %d, gờ %d" % [rays, lines.size(), holes.size(), lips.size()])
	for problem: String in holes.slice(0, 8) + lips.slice(0, 8):
		print("[DRIVE] ", problem)
	check("rays_enough", rays > 100000, true)
	check("no_hole", holes.size(), 0)
	check("no_lip", lips.size(), 0)


func _view() -> void:
	var view: Node = load("res://dev/road_view.gd").new()
	view.file = file
	add_child(view)
	await frames(3)
	var shown: Dictionary = view.shown()
	check("shows_every_node", shown.nodes, ["ct_dong", "ct_tay", "cuoi_loi_ra", "dau_nam", "dau_tay", "het_lan_nhap", "mo_lan_ra", "nga_ba", "nga_tu", "nhap", "tach"])
	check("shows_lanes_links_speeds", [shown.lanes > 30, shown.links > 20, shown.speeds > 10], [true, true, true])
	check("no_errors_at_first", shown.problems.size(), 0)
	var good := FileAccess.get_file_as_string(RoadPath.data_dir().path_join("roads/%s.json" % file))
	view.show_text(good.replace('{"at": [300, -200], "radius": 40}', '{"at": [300, -200], "radius": 6}'))
	await frames(2)
	var problems: Array = view.shown().problems
	check("shows_data_error", problems.size() == 1 and "pho_vong" in problems[0] and "bán kính quá nhỏ" in problems[0], true)
	view.show_text(good)
	check("recovers", view.shown().problems.size(), 0)
	view.queue_free()
	await frames(2)
