extends "res://dev/test_steps.gd"
## Test biển báo và đèn tín hiệu dựng từ dữ liệu mạng đường, headless, không cần model: --drive-test signs
## Mọi chỗ khai biển có đủ tấm; mặt biển quay về xe đang tới; biển, cột không nằm trên mặt đường; từ mắt người lái trên làn, 60 m trước
## biển, nhìn thấy biển, kể cả khi hai bên phố có dãy nhà và cây của khu phố; từ vạch dừng nhìn thấy đèn. Dừng đèn đỏ khi lái: net_test.gd.

const RoadPath := preload("res://world/road_path.gd")
const Road := preload("res://world/road.gd")
const Roadside := preload("res://world/roadside.gd")
const Signs := preload("res://world/signs/signs.gd")
const Signals := preload("res://world/signs/signals.gd")
const Library := preload("res://world/signs/library.gd")
const Strip := preload("res://world/town/strip.gd")
const Trees := preload("res://world/town/trees.gd")
const Layers := preload("res://world/layers.gd")

## Bài khác dùng lại với mạng đường khác thì đổi ba biến này, xem route_signs_test.gd.
var file := "thu_nut_giao"
var heads := 8
## Chỗ để dành chưa ghi biển.
var reserved := []
## Mắt người lái cao hơn mặt đường.
const EYE := 1.2
## Lúc sát biển thì biển đã ra khỏi khung kính, nên chỉ xét từ 60 m tới 12 m.
const FROM := 60.0
const TO := 12.0
const MAX_ANGLE := 25.0
## Năm điểm của tấm biển, theo phần bề rộng và cao: thấy ít nhất ba điểm mới là thấy biển.
const PARTS: Array[Vector2] = [Vector2.ZERO, Vector2(-0.3, 0), Vector2(0.3, 0), Vector2(0, -0.3), Vector2(0, 0.3)]
## Cột điện, thân cây che biển trong chốc lát khi xe chạy qua; hơn phần này của quãng 60 m mới là khuất.
const MOST_HIDDEN := 0.25
## Biển lệch khỏi hướng xe chạy quá góc này thì chưa tính là phải nhìn thấy.
const VIEW := deg_to_rad(20.0)

var _path := RoadPath.new()
var _signs: Signs
var _signals: Signals
## Vùng cây ven đường, ghi lại từng cây: bản headless của Godot không trả lại vị trí trong MultiMesh.
class Grove extends Roadside:
	## [vị trí, dáng].
	var trees := []
	var meshes: Array[Mesh] = []
	var _asked := 0

	func _tree_meshes(leaves: Material, bark: Material) -> Array:
		var pair := super(leaves, bark)
		meshes.append(pair[0])
		return pair

	func _add_tree(list: Array, at: Transform3D) -> void:
		# Mỗi khúc hai dáng, mỗi dáng 16 cây gần rồi 28 cây xa, như Roadside._trees.
		var turn := _asked / 44
		_asked += 1
		var before := list.size()
		super(list, at)
		if list.size() > before:
			trees.append([at, (turn / 2 + turn % 2 * 2) % TREE_KINDS])


## Lưới cây: [TriangleMesh, nghịch đảo của khung, hộp bao trong thế giới].
var _leaves := []
var _solid_meshes := {}


func _ready() -> void:
	check("loads", _path.load_file(file), "")
	_signs = Signs.new(_path.net)
	_signals = Signals.new(_path.net)
	var side := Grove.new(_path)
	for n: Node in [Road.new(_path), side, _signs, _signals]:
		add_child(n)
	for t: Array in side.trees:
		_add_tree(side.meshes[t[1]], t[0])
	await _settle()
	_plates()
	_lamps()
	await _see("open_road")
	await _town()
	_trees_off_the_roads()
	finish()


## Tuyến nào cũng không được mọc cây trên đường khác của mạng, kể cả tuyến có mặt cắt không đổi mà đi qua nút giao.
func _trees_off_the_roads() -> void:
	var on_road := {}
	var grown := {}
	for id: String in _path.net.call("route_ids"):
		var path := RoadPath.new()
		check("loads_" + id, path.load_file(file, id), "")
		var side := Grove.new(path)
		add_child(side)
		grown[id] = side.trees.size()
		on_road[id] = side.trees.filter(func(t: Array) -> bool: return not path.net.call("is_clear", t[0].origin, 3.0)).size()
		side.queue_free()
	print("[DRIVE] cây theo tuyến %s, trong đó trên đường %s" % [grown, on_road])
	check("every_route_has_trees", grown.values().min() > 100, true)
	check("no_tree_on_any_road", on_road.values().max(), 0)
	# Đường không có nút thì đặt theo mặt cắt, không hỏi cả mạng: cảnh hai bên cao tốc mẫu giữ nguyên.
	var alone := RoadPath.new()
	check("loads_the_expressway", alone.load_file("cao_toc_mau"), "")
	check("a_road_alone_is_not_filtered", alone.is_clear(alone.at(500.0, 0.0), 3.0), true)


func _settle() -> void:
	for i in 3:
		await get_tree().physics_frame


func _plates() -> void:
	var count := {}
	for p: Dictionary in _signs.plates:
		count[p.slot] = count.get(p.slot, 0) + 1
	var missing := []
	var spots := {}
	for spot: Dictionary in _path.net.call("spots"):
		spots[spot.id] = spot
		var want: int = spot.signs.size()
		for item: Dictionary in spot.signs:
			want += int(item.extra != "")
		if spot.kind != "signal" and not spot.id in reserved and (want == 0 or count.get(spot.id, 0) != want):
			missing.append(spot.id)
	print("[DRIVE] %d tấm biển trên %d chỗ, %d mã" % [_signs.plates.size(), count.size(), _signs.plates.map(func(p: Dictionary) -> String: return p.code).reduce(func(a: Dictionary, c: String) -> Dictionary: return a.merged({c: 1}), {}).size()])
	check("every_slot_has_its_signs", missing, [])
	var turned := []
	var on_road := []
	var low := []
	var rules: Dictionary = Library.data().mounting
	for p: Dictionary in _signs.plates:
		var at: Transform3D = p.transform
		var lane := _lane_before(p, 1.0)
		var angle := rad_to_deg(at.basis.z.angle_to(-lane.direction))
		if angle > MAX_ANGLE:
			turned.append("%s %.0f°" % [p.slot, angle])
		var spot: Dictionary = spots[p.slot]
		var least: float = rules.gantry_bottom_m["cao_toc" if spot.size == "cao_toc" else "other"] if p.mount == "gantry" else rules.bottom_m[spot.size]
		if p.bottom < least - 0.001:
			low.append(p.slot)
		if p.mount == "gantry":
			continue
		for x: float in [-p.size.x / 2, 0.0, p.size.x / 2]:
			var edge: Vector3 = at * Vector3(x, 0, 0)
			# Lệch ngang so với tim đoạn, đo thẳng từ khung của chỗ đặt.
			var off: float = spot.x + spot.lane_sign * (spot.transform.affine_inverse() * edge).x
			if absf(off) < spot.edge + rules.edge_min_m - 0.01:
				on_road.append("%s cách mép %.2f" % [p.slot, absf(off) - spot.edge])
	check("faces_oncoming_cars", turned, [])
	check("clear_of_the_carriageway", on_road, [])
	check("high_enough", low, [])


## Điểm trên làn ngoài cùng cách biển `back` mét về phía xe đang tới: {at, direction}; rỗng khi làn chưa bắt đầu ở đó.
func _lane_before(p: Dictionary, back: float, which := 0) -> Dictionary:
	var lines := []
	for lane: Dictionary in _path.net.call("lanes"):
		if lane.segment == p.segment and signi(lane.lane) == p.lane_sign:
			lines.append(lane.points)
	if lines.is_empty():
		# Biển cấm đi ngược chiều đứng quay về phía không có làn nào: xe đi nhầm tới theo làn ngược lại.
		for lane: Dictionary in _path.net.call("lanes"):
			if lane.segment == p.segment:
				var back_to_front: PackedVector3Array = lane.points
				back_to_front.reverse()
				lines.append(back_to_front)
	var line: PackedVector3Array = lines[which % lines.size()]
	var best := 0
	var target: Vector3 = p.transform.origin
	var near := INF
	for i in line.size() - 1:
		var q := Geometry3D.get_closest_point_to_segment(target, line[i], line[i + 1])
		var d := Vector2(q.x - target.x, q.z - target.z).length()
		if d < near:
			near = d
			best = i
	var at := Geometry3D.get_closest_point_to_segment(target, line[best], line[best + 1])
	while back > at.distance_to(line[best]):
		back -= at.distance_to(line[best])
		at = line[best]
		best -= 1
		if best < 0:
			return {}
	var direction := (line[best + 1] - line[best]).normalized()
	return {"at": at - direction * back, "direction": direction}


func _add_tree(mesh: Mesh, at: Transform3D) -> void:
	if not _solid_meshes.has(mesh):
		_solid_meshes[mesh] = mesh.generate_triangle_mesh()
	_leaves.append([_solid_meshes[mesh], at.affine_inverse(), at * mesh.get_aabb()])


## Vật đầu tiên chắn giữa mắt và đích; rỗng là nhìn thấy. Bỏ qua `near` mét cuối, là chính tấm biển hay vỏ đèn.
func _blocker(eye: Vector3, target: Vector3, near: float) -> String:
	var ray := PhysicsRayQueryParameters3D.create(eye, target, Layers.SOLID | Layers.CAMERA_ONLY)
	var hit := get_viewport().find_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and hit.position.distance_to(target) > near:
		return "%s ở cách đích %.1f m" % [hit.collider.get_path(), hit.position.distance_to(target)]
	for t: Array in _leaves:
		if t[2].intersects_segment(eye, target) and not t[0].intersect_segment(t[1] * eye, t[1] * target).is_empty():
			return "cây ở %s" % t[2].get_center()
	return ""


func _see(what: String) -> void:
	var hidden := []
	var rays := 0
	for p: Dictionary in _signs.plates:
		var bad := 0
		var tried := 0
		var why := ""
		for lane in 2:
			var back := FROM
			while back >= TO:
				var here := _lane_before(p, back, lane)
				back -= 6.0
				if here.is_empty():
					continue
				# Còn ở bên kia khúc cua thì biển chưa nằm trong hướng nhìn của người lái.
				var toward: Vector3 = p.transform.origin - here.at
				if absf(Vector2(toward.x, toward.z).angle_to(Vector2(here.direction.x, here.direction.z))) > VIEW:
					continue
				tried += 1
				var by := ""
				var seen := 0
				for part: Vector2 in PARTS:
					var goal: Vector3 = p.transform * Vector3(part.x * p.size.x, part.y * p.size.y, 0.0)
					var stop := _blocker(here.at + Vector3.UP * EYE, goal, 0.35)
					seen += int(stop == "")
					by = stop if stop != "" else by
				if seen < 3:
					bad += 1
					why = "%.0f m: %s" % [back + 6.0, by]
		rays += tried
		if tried < 3 or bad > tried * MOST_HIDDEN:
			hidden.append("%s %s khuất %d/%d, %s" % [p.slot, p.code, bad, tried, why])
	print("[DRIVE] %s: %d tia, %d cây" % [what, rays, _leaves.size()])
	for h: String in hidden:
		print("[DRIVE] ", h)
	check(what + "_signs_in_sight", hidden.size(), 0)
	var dark := []
	for head: Dictionary in _signals.heads:
		for line: Dictionary in _path.net.call("stop_lines"):
			if line.segment != head.segment or line.lane_sign != head.lane_sign:
				continue
			for along: float in [0.25, 0.75]:
				# Mắt ngồi sau mũi xe 2,3 m, mũi xe cách vạch 1 m.
				var back: Vector3 = head.repeater.basis.z * 3.3
				var eye: Vector3 = line.from.lerp(line.to, along) + back + Vector3.UP * EYE
				for color: String in head.bulbs:
					var seen := 0
					var why := ""
					for bulb: Transform3D in head.bulbs[color]:
						var toward := (eye - bulb.origin).normalized()
						# Nhìn thấy trong khung kính: không cao quá 25 độ, và đứng trước mặt kính của bóng.
						if asin(-toward.y) < deg_to_rad(25.0) and toward.dot(bulb.basis.z) > 0.5:
							why = _blocker(eye, bulb.origin, 0.2)
							seen += int(why == "")
					if seen == 0:
						print("[DRIVE] đèn %s ở %s từ %s: %s" % [color, head.repeater.origin, eye, why])
						dark.append("%s %s %s" % [head.segment, head.turns, color])
	check(what + "_lights_in_sight", dark, [])
	await frames(1)


func _lamps() -> void:
	check("heads", _signals.heads.size(), heads)
	var wrong := []
	for head: Dictionary in _signals.heads:
		for color: String in head.bulbs:
			for bulb: Transform3D in head.bulbs[color]:
				if bulb.basis.z.dot(head.repeater.basis.z) < 0.99:
					wrong.append("%s %s" % [head.segment, color])
	check("bulbs_face_the_stop_line", wrong, [])
	# Màu đang hiện của từng cụm khớp với lõi trong cả một chu kỳ, và mỗi cụm sáng đúng một màu.
	var bad := 0
	for t in 130:
		_signals.time = t
		_signals._show()
		var states: PackedFloat64Array = _path.net.call("signal_states", float(t))
		var lit := {}
		for i in _signals._bulbs.size():
			var bulb: Array = _signals._bulbs[i]
			if _signals._shown[i] > 0 and bulb[2] != Signals.NUMBER:
				lit[bulb[0]] = lit.get(bulb[0], []) + [bulb[1]]
		for h in _signals.heads.size():
			var colors: Array = lit.get(h, [])
			var wrong_now := colors.is_empty() or colors.any(func(c: int) -> bool: return c != int(states[h * 2]))
			if wrong_now and bad < 6:
				print("[DRIVE] giây %d cụm %d (%s %s): đang hiện %s, lõi nói %s" % [t, h, _signals.heads[h].segment, _signals.heads[h].turns, colors, states[h * 2]])
			bad += int(wrong_now)
	check("shows_what_the_core_says", bad, 0)
	var light: Dictionary = _signals.light_for(_signals.heads[0].segment, _signals.heads[0].lane_sign)
	check("tells_the_light_of_a_lane", light.keys(), ["light", "left", "s", "node"])


## Dựng dãy phố của V03-01 hai bên mọi phố có bó vỉa rồi nhìn lại.
func _town() -> void:
	Strip.warm_up()
	var seed_value := 1
	for name: String in ["pho_nam", "pho_tay", "pho_dong", "pho_vong"]:
		for direction: int in [1, -1]:
			var line := PackedVector3Array()
			for lane: Dictionary in _path.net.call("lanes"):
				if lane.segment == name and lane.lane == direction:
					line = lane.points
			var border := _border(name, direction)
			var edge := PackedVector3Array()
			for i in range(3, line.size() - 3):
				var forward := (line[i + 1] - line[i]).normalized()
				var here: Dictionary = _path.net.call("locate", line[i], atan2(forward.x, -forward.z))
				edge.append(line[i] + forward.cross(Vector3.UP).normalized() * (border - absf(here.x)))
			var s := Strip.along(edge, Strip.RIGHT, seed_value, "dan_cu", {"sidewalk": 4.0})
			seed_value += 1
			_signs.keep_clear(s)
			add_child(s)
			for c: Dictionary in s._chunks:
				for kind: int in c.trees:
					for at: Transform3D in c.trees[kind]:
						_add_tree(Trees.get_meshes(kind)[0], at)
	await _settle()
	await _see("town")


## Lưng bó vỉa bên phải chiều đi; mặt cắt của các phố thử không đổi dọc đoạn.
func _border(segment: String, direction: int) -> float:
	for spot: Dictionary in _path.net.call("spots"):
		if spot.segment == segment:
			return spot.borders.y if direction > 0 else spot.borders.x
	return NAN
