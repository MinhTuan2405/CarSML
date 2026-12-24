extends "res://dev/test_steps.gd"
## Test tải cảnh theo đoạn (world/stream.gd) trên tuyến đang chơi, headless, không cần model:
## stream_fast     vật dò chạy 230 km/h theo tuyến: dưới bánh luôn có mặt đường, không lần nào phải gắn vội, số đoạn đang giữ không vượt
##                 ngưỡng, biển và đèn có mặt trước khi vào tầm nhìn thấy
## stream_lanes    như trên, theo mọi làn của cả mạng, không có tuyến để nhìn trước: đi sai tuyến là vào các làn đó
## stream_rebuild  đi xa rồi quay lại: đoạn dựng lại giống hệt; đèn tín hiệu đúng pha
## stream_trip     lưu giữa tuyến rồi mở lại: chỉ dựng đoạn quanh xe
## stream_levels   đổi mức đồ họa 20 lần: cảnh đổi theo, không rò; không tắt gương, biển, đèn, vạch, đồng hồ
## stream_quit     bỏ cảnh ở nhiều thời điểm trong lúc luồng phụ đang dựng, rồi thoát hẳn game giữa chừng

const Main := preload("res://main.tscn")
const Stream := preload("res://world/stream.gd")
const Lod := preload("res://world/lod.gd")
const Trip := preload("res://system/trip_save.gd")
const RoadPath := preload("res://world/road_path.gd")
const ROAD := "ha_noi_hai_phong_01"
const TOP_KMH := 230.0
## Số đoạn giữ cùng lúc, trên khoảng 980 đoạn của cả mạng. Bài chạy mọi làn nhảy từ làn này sang làn khác, nên có lúc còn giữ cả chỗ cũ lẫn chỗ mới.
const MOST_PIECES := 480
const MOST_PIECES_JUMPING := 600
const WHEELS: Array[Vector3] = [Vector3(-0.8, 1.0, -1.4), Vector3(0.8, 1.0, -1.4), Vector3(-0.8, 1.0, 1.5), Vector3(0.8, 1.0, 1.5)]
const FRAME_USEC := 4000
const LANE_FRAME_USEC := 1200
const TRIP_FOLDER := "user://stream_test"

var _main: Node3D
var _stream: Stream


func _ready() -> void:
	var mode: String = OS.get_cmdline_user_args()[-1]
	match mode:
		"stream_fast", "stream_lanes": await _fast(mode == "stream_lanes")
		"stream_rebuild": await _rebuild()
		"stream_trip": await _trip()
		"stream_levels": await _levels()
		"stream_quit":
			await _quit()
			return
	await _close()
	finish()


func _open() -> void:
	_main = Main.instantiate()
	_main.road = ROAD
	add_child(_main)
	_stream = _main.stream
	if _main.error != "":
		check("scene_opens", _main.error, "")


func _close() -> void:
	if _main:
		_main.queue_free()
		_main = null
	await seconds(0.5)


func _shown() -> Array:
	return _stream.pieces.filter(func(p: Stream.Piece) -> bool: return p.state >= Stream.SHOWN)


## Chỉ dò mặt đường và cảnh, không có xe: thay xe bằng một node chạy theo đường cho trước.
func _fast(lanes: bool) -> void:
	_open()
	var path: RoadPath = _main.path
	var probe := Node3D.new()
	add_child(probe)
	_main.set_process(false)
	_main.car.set_process(false)
	_main.traffic.set_process(false)
	probe.position = _main.car.position
	_stream.follow(probe)
	if lanes:
		var all := {"checked": 0, "bare": 0, "where": []}
		for lane: Dictionary in path.net.call("lanes"):
			if lane.points.size() > 10:
				var part := await _run_along(probe, lane.points, false)
				all.checked += part.checked
				all.bare += part.bare
				all.where.append_array(part.where)
		all.where = all.where.slice(0, 5)
		print("[DRIVE] mọi làn: %s, %s" % [all, _stream.report()])
		check("wheels_always_on_the_road", [all.checked > 10000, all.bare], [true, 0])
	else:
		var on_route := PackedVector3Array()
		var s: float = path.start
		while s < path.finish:
			on_route.append(path.at(s, path.drive_x(s)))
			s += 2.0
		_stream.route = path
		var seen := await _run_along(probe, on_route, true)
		print("[DRIVE] theo tuyến: %s, %s" % [seen, _stream.report()])
		check("wheels_always_on_the_road", [seen.checked > 4000, seen.bare], [true, 0])
		check("signs_and_lights_come_in_time", seen.late_signs, [])
		check("far_pieces_are_freed", _stream.report().freed > 300, true)
	check("never_builds_road_in_a_hurry", _stream.late, 0)
	check("keeps_few_pieces", _stream.most_shown < (MOST_PIECES_JUMPING if lanes else MOST_PIECES), true)
	probe.queue_free()


## Headless chạy nhanh hơn thời gian thật nhiều lần, mà luồng phụ thì không nhanh lên theo. Nên mỗi khung hình dài ít nhất `FRAME_USEC`: vẫn
## nhanh gấp mấy lần khi chơi, tức là khó cho bộ tải hơn.
func _run_along(probe: Node3D, line: PackedVector3Array, watch_signs: bool) -> Dictionary:
	var out := {"checked": 0, "bare": 0, "where": [], "late_signs": []}
	var step := TOP_KMH / 3.6 / 60.0
	var i := 0
	var along := 0.0
	var frame := 0
	var signs: Array = _stream.pieces.filter(func(p: Stream.Piece) -> bool: return p.kind == Lod.FIXED and not p.solid)
	while i < line.size() - 1:
		var ahead := line[i + 1] - line[i]
		if along >= ahead.length():
			along -= ahead.length()
			i += 1
			continue
		var at := Transform3D(Basis.looking_at(ahead), line[i] + ahead.normalized() * along)
		probe.transform = at
		if watch_signs:
			_stream.station += step
		along += step
		var began := Time.get_ticks_usec()
		await frames(1)
		OS.delay_usec(maxi(0, (FRAME_USEC if watch_signs else LANE_FRAME_USEC) - (Time.get_ticks_usec() - began)))
		# Đầu và cuối làn của đường cụt: bánh trước hay sau đã thò ra khỏi mạng.
		if line[0].distance_to(at.origin) < 2.0 or line[-1].distance_to(at.origin) < 2.0:
			continue
		var space := get_viewport().find_world_3d().direct_space_state
		for w in WHEELS:
			var from := at * w
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 2.0, SOLID))
			out.checked += 1
			# Tấm nền đồng không tính: phải là mặt đường của mạng.
			var good: bool = not hit.is_empty() and String(hit.collider.get_parent().name).begins_with("Ground_")
			if not good:
				out.bare += 1
				out.where.append([from.snappedf(0.1), "" if hit.is_empty() else hit.collider.get_path()])
		frame += 1
		if watch_signs and frame % 10 == 0:
			for p: Stream.Piece in signs:
				var gap := Vector2(at.origin.x, at.origin.z).distance_to(p.area.get_center())
				# Khung hình đầu ở chỗ mới, phần xa còn đang tải.
				if frame > 120 and gap < p.end and p.state < Stream.SHOWN and not p.label in out.late_signs:
					out.late_signs.append(p.label)
	return out


## Mọi thứ của một đoạn đang có trong cảnh, thành một số.
static func _print_of(root: Node) -> int:
	var out := []
	for n: Node in root.find_children("*", "", true, false):
		out.append([n.get_class(), n.transform if n is Node3D else null])
		if n is MeshInstance3D and n.mesh is ArrayMesh:
			for i in n.mesh.get_surface_count():
				out.append(n.mesh.surface_get_arrays(i))
			out.append(n.get_aabb())
		elif n is MultiMeshInstance3D:
			out.append([n.multimesh.instance_count, n.multimesh.visible_instance_count])
		elif n is CollisionObject3D:
			for id: int in n.get_shape_owners():
				out.append(n.shape_owner_get_transform(id))
				var shape: Shape3D = n.shape_owner_get_shape(id, 0)
				for key: String in ["size", "radius", "height", "points"]:
					out.append(shape.get(key))
				if shape is ConcavePolygonShape3D:
					out.append(shape.get_faces())
	return hash(out)


## Đợi tới khi phần nào trong tầm cũng có và phần nào quá xa cũng đã gỡ. Đợi theo đồng hồ thật, vì luồng phụ chạy theo giờ thật còn
## headless thì tua nhanh giờ trong game.
func _all_there() -> bool:
	await frames(Stream.SCAN_FRAMES + 1)
	var until := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < until:
		if _stream.is_idle() and not _shown().any(func(p: Stream.Piece) -> bool: return p.gap > p.reach + Stream.KEEP):
			return true
		await frames(1)
		OS.delay_usec(FRAME_USEC)
	return false


func _place(s: float) -> void:
	var path: RoadPath = _main.path
	_main.car.reset(path.upright(s, path.drive_x(s)))
	_main.place.x = s
	_main._track()


func _rebuild() -> void:
	_open()
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	var path: RoadPath = _main.path
	var places: Array[float] = [path.start + 150.0, path.starts[path.segments.find("dai_lo_1")] + 40.0, path.starts[path.segments.find("duong_dan")] + 40.0,
		path.starts[path.segments.find("ct_2")] + 300.0]
	var before: Array[Dictionary] = []
	for s in places:
		_place(s)
		check("everything_arrives", await _all_there(), true)
		var prints := {}
		for p: Stream.Piece in _shown().filter(func(p: Stream.Piece) -> bool: return p.gap < p.reach):
			prints[p] = _print_of(p.root)
		before.append(prints)
	print("[DRIVE] số đoạn giữ ở ba chỗ: %s" % [before.map(func(b: Dictionary) -> int: return b.size())])
	var away: int = before[0].keys().filter(func(p: Stream.Piece) -> bool: return p.state < Stream.SHOWN).size()
	check("the_first_place_was_freed", away > 100, true)
	var kinds := {}
	for n in places.size():
		var built := {}
		for p: Stream.Piece in before[n]:
			built[p] = p.state < Stream.SHOWN
		_place(places[n])
		await _all_there()
		var other := []
		var again := 0
		for p: Stream.Piece in before[n]:
			if p.state < Stream.SHOWN:
				other.append(p.label + " vắng")
			elif _print_of(p.root) != before[n][p]:
				other.append(p.label)
			again += int(built[p])
			if built[p]:
				kinds[p.label.get_slice("_", 0)] = true
		print("[DRIVE] chỗ %d: %d đoạn, dựng lại %d" % [n, before[n].size(), again])
		check("rebuilt_the_same_%d" % n, other.slice(0, 5), [])
	print("[DRIVE] loại đoạn đã dựng lại: ", kinds.keys())
	check("every_kind_was_rebuilt", ["Road", "Ground", "Strip", "Signals", "Suburb", "Plants", "Corner", "Trees", "Yard"].filter(func(k: String) -> bool: return not kinds.has(k)), [])
	await _lights_after_rebuild()


## Đèn dựng lại phải hiện đúng màu của giây này, không phải màu lúc bị gỡ.
func _lights_after_rebuild() -> void:
	var signals: Node3D = _main.signals
	_place(_main.path.starts[_main.path.segments.find("ct_2")] + 1500.0)
	await _all_there()
	check("lights_are_freed_far_away", signals._groups.values().any(func(g: Dictionary) -> bool: return not is_instance_valid(g.lamps)), true)
	# Dừng đồng hồ đèn trong lúc so: khung hình báo về đây sau nhịp vật lý nhưng trước khi đèn vẽ lại, nên nếu đèn đổi màu đúng nhịp đó thì
	# bóng còn hiện màu của nhịp trước.
	signals.set_physics_process(false)
	signals.time += 37.0
	_place(_main.path.start + 150.0)
	await frames(2)
	var states: PackedFloat64Array = _main.path.net.call("signal_states", signals.time)
	var wrong := 0
	var lit := 0
	for g: Dictionary in signals._groups.values():
		if not is_instance_valid(g.lamps):
			continue
		for i: int in range(g.first, g.first + g.count):
			var b: Array = signals._bulbs[i]
			if b[2] != signals.NUMBER:
				lit += int(signals._shown[i] > 0)
				wrong += int((signals._shown[i] > 0) != (b[1] == int(states[b[0] * 2])))
	signals.set_physics_process(true)
	check("rebuilt_lights_show_this_second", [lit > 0, wrong], [true, 0])


func _trip() -> void:
	var trips := _new_trips()
	trips.begin()
	var s: float = _main.path.starts[_main.path.segments.find("ct_2")] + 600.0
	_place(s)
	trips.distance = 500.0
	trips._odometer = _main.car.state.distance_m
	trips.save()
	var at: Vector3 = _main.car.position
	remove_child(trips)
	trips.free()
	await _close()
	trips = _new_trips()
	check("finds_the_trip", trips.saved.position.distance_to(at) < 0.5, true)
	var from := Time.get_ticks_usec()
	check("resumes", trips.resume(), true)
	var ms := (Time.get_ticks_usec() - from) / 1000.0
	await _all_there()
	var far := []
	for p: Stream.Piece in _shown():
		if p.gap > p.reach + Stream.KEEP + 1.0:
			far.append(p.label)
	print("[DRIVE] mở lại giữa tuyến %.0f ms, giữ %d trên %d đoạn" % [ms, _stream.shown, _stream.pieces.size()])
	check("same_place", _main.car.position.distance_to(at) < 0.5, true)
	check("only_pieces_around_the_car", far, [])
	check("a_small_part_of_the_network", _stream.shown < _stream.pieces.size() / 2, true)
	check("four_wheels_on_ground", _main.car.state.wheels_on_ground, 4)
	remove_child(trips)
	trips.free()


func _new_trips() -> Trip:
	_open()
	var trips := Trip.new(TRIP_FOLDER)
	add_child(trips)
	trips.setup(_main)
	return trips


func _levels() -> void:
	_open()
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	await wait_for(_stream.is_idle, 20.0)
	var seen := {}
	var kept := {}
	var memory := []
	for i in 21:
		var level: String = ["high", "low", "medium"][i % 3]
		_main.apply_quality(Settings.GRAPHICS[level])
		await frames(8)
		await _all_there()
		if i < 3:
			seen[level] = _look()
			kept[level] = _never_off()
		if level == "high":
			memory.append([Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6])
			check("high_looks_as_before_%d" % i, _look(), seen.high)
	print("[DRIVE] từng mức: ", seen)
	print("[DRIVE] mỗi lần về mức Cao [node, resource, object, MB]: ", memory)
	for key: String in seen.high:
		check("changes_%s" % key, seen.high[key] != seen.low[key], true)
	check("never_turned_off", kept.values().all(func(k: Dictionary) -> bool: return k == kept.high), true)
	print("[DRIVE] không đổi ở mọi mức: ", kept.high)
	# Lần đầu còn nạp thêm vật liệu dùng chung, nên so từ lần thứ hai.
	check("no_leak_after_20_changes", [memory[-1][0] <= memory[1][0] + 5, memory[-1][2] <= memory[1][2] + 60, memory[-1][3] < memory[1][3] + 8.0], [true, true, true])


## Những thứ phải đổi thật theo mức.
func _look() -> Dictionary:
	var reach := 0.0
	var plants := 0
	var near := 0.0
	for n: Node in _main.find_children("*", "GeometryInstance3D", true, false):
		if n.has_meta(Lod.META):
			var r: Array = n.get_meta(Lod.META)
			if r[2] == Lod.FAR:
				reach = maxf(reach, n.visibility_range_end)
			elif r[2] == Lod.NEAR:
				near = maxf(near, n.visibility_range_end)
		if n.has_meta(Lod.SHARE):
			plants += maxi(n.multimesh.visible_instance_count, 0) if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count
	var e: Environment = _main.surroundings.environment
	return {"reach": snappedf(reach, 1.0), "detail": snappedf(near, 1.0), "plants": plants, "far": _main.camera.far,
		"shadows": _main.surroundings.sun.directional_shadow_max_distance, "effects": [e.ssao_enabled, e.ssil_enabled, e.glow_enabled], "mirror": [_main.mirrors.period, Lod.level.mirror_scale]}


## Mức nào cũng phải có, và như nhau.
func _never_off() -> Dictionary:
	var signs: Array = _stream.pieces.filter(func(p: Stream.Piece) -> bool: return p.kind == Lod.FIXED)
	var count := func(what: String) -> int:
		return _main.find_children(what, "GeometryInstance3D", true, false).filter(func(n: Node) -> bool: return n.is_visible_in_tree()).size()
	return {"sign_reach": signs.map(func(p: Stream.Piece) -> float: return p.reach).max(), "signs": count.call("Sign"), "lamps": count.call("Lamp"), "halos": count.call("LampHalo"),
		"markings": count.call("white_*") > 0 and count.call("yellow_*") > 0, "mirrors_run": _main.mirrors.is_processing(), "dashboard": _main.car.dashboard.visible}


func _quit() -> void:
	var busy := 0
	for wait: int in [0, 1, 2, 4, 7, 12, 30]:
		_open()
		await frames(wait)
		busy += int(not _stream._making.is_empty())
		_main.free()
		_main = null
		await frames(2)
	print("[DRIVE] bỏ cảnh giữa lúc luồng phụ đang dựng: %d trên 7 lần" % busy)
	check("was_busy_when_dropped", busy > 2, true)
	_open()
	await frames(2)
	check("busy_when_quitting", _stream._making.is_empty(), false)
	finish()
