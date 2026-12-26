extends Node3D
## Cảnh hai bên của một tuyến có phố, dựng từ dữ liệu mạng đường: mỗi bên đường có `border` là `town` thành một dãy phố
## (world/town/strip.gd), góc phố ở nút giao, dãy nhà bịt cuối phố cụt, nhà quanh bãi đỗ; đoạn `ngoai_thanh` giao cho world/suburb.gd.
## Không có tọa độ nào viết trong code: đổi đường trong data/roads/ là phố đổi theo.
##
## Thêm vào cảnh TRƯỚC roadside.gd: chỗ đã có nhà ghi vào `path.occupied` để cây và nhà rải của roadside tránh ra.
##
## Lúc mở cảnh chỉ lập kế hoạch: nhà nào ở đâu, cột, cây, góc phố. Lưới và va chạm do bộ tải (`stream`) dựng quanh xe theo khúc: phố 27 m, ngoại
## thành 80 m, mỗi nút một phần. Mỗi dãy là một node con tên `Strip_<đoạn đầu>_<bên>`. Không có `stream` thì dựng hết ngay.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const Strip := preload("res://world/town/strip.gd")
const Junction := preload("res://world/town/junction.gd")
const Poles := preload("res://world/town/poles.gd")
const Materials := preload("res://world/town/materials.gd")
const Atmosphere := preload("res://world/town/atmosphere.gd")
const Suburb := preload("res://world/suburb.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")

const SEED := 3003
const TOWN := ["trung_tam", "dan_cu", "ven_do"]
## Điểm lấy mẫu mép bó vỉa: đường thẳng thưa, đường cong dày.
const STEP := 7.0
## Lõi cắt đoạn đường lùi thêm chừng này sau điểm bó vỉa bắt đầu cong (`set_cut` trong build.rs).
const CUT_SLACK := 0.1
## Nhà nhìn được từ xa chừng này, m.
const HOUSE_END := 650.0
## Phố ngang nằm khuất sau nhà của phố trên tuyến nên tắt sớm hơn.
const SIDE_STREET_END := 300.0
## Dãy nhà bịt cuối phố rộng ra mỗi bên chừng này để che lưng dãy hai bên.
const CLOSING_LEAD := 15.0
## Sâu của một dãy nhà kể từ mép trong vỉa hè, để cây và nhà khác tránh ra.
const ROW_DEPTH := 14.5
## Nền đất sau vỉa hè: nông hơn nhà nông nhất, để mép của nó khuất dưới nhà.
const YARD_DEPTH := 10.4
## Sân giữa đuôi ô đỗ và dãy nhà sau bãi: đủ chỗ cho camera sau xe.
const PARKING_YARD := 4.4
## Cây cách chỗ đặt đèn tín hiệu, biển báo ít nhất chừng này để tán không che.
const SIGNAL_ROOM := 5.0
const SIGN_ROOM := 2.6
const YARD_LEVEL := -0.12
const CROSS_WIRE_END := 220.0
## Ánh sáng đổi dần giữa phố và đồng trên quãng này, m.
const BLEND := 420.0

var path: RoadPath
var strips: Array[Node3D] = []
var suburb: Suburb
var stream: Stream
## Giây dựng xong phần này; có `stream` thì là thời gian lập kế hoạch.
var build_seconds := 0.0

var _segments := {}
## "nút" -> kiểu nút; "đoạn|đầu|bên" -> góc phố ở đó.
var _nodes := {}
var _corners := {}
var _corner_list: Array = []
var _on_route := {}
var _seen := {}
var _pieces := []
var _chains: Array[Dictionary] = []
var _amount := -1.0
var _keep_clear: Array = []
var _signs: Node3D


## `signs` phải nằm trong cây cảnh trước cảnh này: dãy phố chừa tầm nhìn tới các biển đã dựng.
func _init(road_path: RoadPath, signs: Node3D, loader: Stream = null) -> void:
	path = road_path
	stream = loader
	_signs = signs


## Tuyến này có phố hay ngoại thành không; không thì khỏi tạo node.
static func wanted(road_path: RoadPath) -> bool:
	return road_path.data.zones.any(func(z: Dictionary) -> bool: return z.zone != "dong_trong")


func _ready() -> void:
	var from := Time.get_ticks_usec()
	Strip.warm_up()
	_read()
	_plan_streets()
	_plan_endings()
	_plan_parkings()
	suburb = Suburb.new(path, _segments.values(), SEED + 77)
	# Mỗi dãy lập kế hoạch ở một luồng.
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: strips[i].plan(), strips.size(), -1, true)
	# Phần này hỏi lõi Rust nên phải ở luồng chính; làm trong lúc các luồng kia tính.
	suburb.plan()
	WorkerThreadPool.wait_for_group_task_completion(task)
	for s in strips:
		s.streamed = true
		add_child(s)
		_pieces.append_array(s.pieces())
		_yard(s)
	add_child(suburb)
	_pieces.append_array(suburb.pieces())
	_plan_corners()
	_link_poles()
	_ground()
	if stream:
		stream.add(_pieces)
	else:
		Stream.build_all(_pieces)
	_pieces = []
	build_seconds = (Time.get_ticks_usec() - from) / 1e6


## Ánh sáng theo chỗ xe đang ở: trong phố nắng dịu, ra đồng thì trời trong. main.gd gọi mỗi khung hình.
func follow(s: float, surroundings: Node3D, mirror: Environment) -> void:
	var amount := town_amount(s)
	if absf(amount - _amount) < 0.004:
		return
	_amount = amount
	Atmosphere.apply(surroundings, mirror, amount)


## 1 ở trong phố, 0 khi cách phố hơn BLEND mét dọc tuyến.
func town_amount(s: float) -> float:
	var nearest := INF
	for z: Dictionary in path.data.zones:
		if z.zone in TOWN:
			nearest = minf(nearest, maxf(0.0, maxf(z.from - s, s - z.to)))
	return 1.0 - smoothstep(0.0, BLEND, nearest)


func _read() -> void:
	for seg: Dictionary in path.net.call("segments"):
		_segments[seg.id] = seg
	for n: Dictionary in path.net.call("nodes"):
		_nodes[n.id] = n
	for name in path.segments:
		_on_route[name.trim_prefix("-")] = true
	for spot: Dictionary in path.net.call("spots"):
		_keep_clear.append([spot.transform.origin, SIGNAL_ROOM if spot.kind == "signal" else SIGN_ROOM])
	for head: Dictionary in path.net.call("signal_heads"):
		_keep_clear.append([head.repeater.origin, SIGNAL_ROOM, true])
	_corner_list = path.net.call("corners")
	for c: Dictionary in _corner_list:
		# Nhìn từ nút ra, góc nằm bên phải nhánh `along` và bên trái nhánh `across`.
		_corners[_key(c.along, c.along_end, 1 if c.along_end == 0 else -1)] = c
		_corners[_key(c.across, c.across_end, -1 if c.across_end == 0 else 1)] = c


static func _key(id: String, end: int, side: int) -> String:
	return "%s|%d|%d" % [id, end, side]


## Kiểu mép của một bên đoạn; `side` 1 là phải theo chiều from → to.
static func border(seg: Dictionary, side: int) -> String:
	return seg.borders[1 if side > 0 else 0]


static func walk(seg: Dictionary, side: int) -> float:
	return seg.walks.y if side > 0 else seg.walks.x


func _is_street(id: String, side: int) -> bool:
	var seg: Dictionary = _segments[id]
	return seg.zone in TOWN and border(seg, side) == "town"


## Các dãy phố: đi dọc từng bên đường, nối liền qua chỗ hai đoạn nối nhau và qua phía không có ngã rẽ của ngã ba.
func _plan_streets() -> void:
	for id: String in _segments:
		for side: int in [1, -1]:
			if _is_street(id, side) and _next(id, 0, side).is_empty():
				_chains.append(_walk(id, side))
	# Phố có dải phân cách, rồi phố của tuyến, được giữ nhà góc.
	for c in _chains:
		_add_chain(c)


## Đoạn nối tiếp ở đầu `end`, cùng một mép: {id, end, side} với `end` là đầu của đoạn kia nằm ở nút này. Rỗng là hết dãy.
func _next(id: String, end: int, side: int) -> Dictionary:
	if _corners.has(_key(id, end, side)):
		return {}
	var seg: Dictionary = _segments[id]
	var node: String = seg.to if end == 1 else seg.from
	# Tay phải khi nhìn từ nút ra: mép này nối sang mép tay trái của nhánh kia.
	var right := side == (1 if end == 0 else -1)
	for other: String in _segments:
		if other == id:
			continue
		var o: Dictionary = _segments[other]
		for e: int in [0, 1]:
			if (o.to if e == 1 else o.from) != node:
				continue
			var its := (-1 if right else 1) * (1 if e == 0 else -1)
			if _is_street(other, its) and not _corners.has(_key(other, e, its)):
				return {"id": other, "end": e, "side": its}
	return {}


## Đi hết một dãy bắt đầu từ đầu `from` của đoạn `id`.
func _walk(id: String, side: int) -> Dictionary:
	var chain := {"parts": [], "side": side, "zone": _segments[id].zone, "points": PackedVector3Array(), "first": [id, 0, side]}
	var at := {"id": id, "end": 0, "side": side}
	while not at.is_empty():
		var seg: Dictionary = _segments[at.id]
		var limits := [0.0, seg.length]
		for e: int in [0, 1]:
			if _corners.has(_key(at.id, e, at.side)):
				limits[e] = seg.range.x - CUT_SLACK if e == 0 else seg.range.y + CUT_SLACK
		var forward: bool = at.end == 0
		var line: PackedVector3Array = path.net.call("side_line", at.id, at.side, limits[0 if forward else 1], limits[1 if forward else 0], STEP, 0.0)
		for p in line:
			if chain.points.is_empty() or chain.points[-1].distance_to(p) > 0.05:
				chain.points.append(p)
		chain.parts.append(at.id)
		chain.last = [at.id, 1 if forward else 0, at.side]
		at = _next(at.id, 1 if forward else 0, at.side)
		if chain.parts.size() > _segments.size():
			break
	chain.points = _thin(chain.points)
	return chain


## Bỏ các điểm nằm trên đoạn thẳng.
static func _thin(line: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array([line[0]])
	for i in range(1, line.size() - 1):
		if (line[i] - out[-1]).normalized().dot((line[i + 1] - line[i]).normalized()) < 0.99999:
			out.append(line[i])
	out.append(line[-1])
	return out


func _add_chain(c: Dictionary) -> void:
	var options := {"seen": _seen, "sidewalk": walk(_segments[c.first[0]], c.first[2]),
		"view_end": HOUSE_END if c.parts.any(func(id: String) -> bool: return _on_route.has(id)) else SIDE_STREET_END}
	for which: String in ["first", "last"]:
		var end := "from" if which == "first" else "to"
		var at: Array = c[which]
		var seg: Dictionary = _segments[at[0]]
		var node: String = seg.to if at[1] == 1 else seg.from
		var corner: Dictionary = _corners.get(_key(at[0], at[1], at[2]), {})
		if not corner.is_empty():
			var other: String = corner.across if corner.along == at[0] else corner.along
			if _keeps_corner(at[0], other):
				options["corner_" + end] = true
				options["lead_" + end] = corner.radius - (corner.walk_across if corner.along == at[0] else corner.walk_along)
			else:
				options["lead_" + end] = -(walk(seg, at[2]) + Strip.CORNER_DEPTH - corner.radius)
		elif _nodes[node].kind == "end":
			# Kéo dài qua vỉa hè của dãy nhà chắn cuối phố.
			var line: PackedVector3Array = c.points
			if which == "first":
				line.insert(0, line[0] + (line[0] - line[1]).normalized() * options.sidewalk)
			else:
				line.append(line[-1] + (line[-1] - line[-2]).normalized() * options.sidewalk)
			c.points = line
		else:
			options["lead_" + end] = _room_beside_parking(at)
	c.strip = _add("%s_%s" % [c.first[0], "phai" if c.side > 0 else "trai"], c.points, c.side, c.zone, options)


## Nhà góc thuộc phố lớn hơn: phố có dải phân cách, rồi tới phố nằm trên tuyến.
func _keeps_corner(mine: String, other: String) -> bool:
	var weight := func(id: String) -> int: return (2 if _segments[id].median > 0.0 else 0) + (1 if _on_route.has(id) else 0)
	var a: int = weight.call(mine)
	var b: int = weight.call(other)
	return a > b or (a == b and mine < other)


## Cạnh dãy là đoạn có bãi đỗ thì xây thêm nhà tới sát mép bãi.
func _room_beside_parking(at: Array) -> float:
	var seg: Dictionary = _segments[at[0]]
	var node: String = seg.to if at[1] == 1 else seg.from
	var here: PackedVector3Array = path.net.call("side_line", at[0], at[2], seg.length * at[1], seg.length * at[1], 1.0, 0.0)
	var ahead: PackedVector3Array = path.net.call("side_line", at[0], at[2], seg.length * (1 - at[1]), seg.length * at[1], 1.0, 0.0)
	var out := (ahead[-1] - ahead[-2]).normalized()
	var best := 0.0
	for id: String in _segments:
		var o: Dictionary = _segments[id]
		if id == at[0] or not (o.from == node or o.to == node) or border(o, at[2]) != "kerb":
			continue
		best = INF
		for stall: Dictionary in path.net.call("stalls"):
			var along: float = (stall.transform.origin - here[0]).dot(out)
			if along > 0.0:
				best = minf(best, along)
	# Trừ nửa ô đỗ và tường rào.
	return 0.0 if best == INF or best == 0.0 else maxf(0.0, best - 1.6)


## Mỗi đầu phố cụt có một dãy nhà chắn ngang, để tầm mắt không rơi ra đồng trống.
func _plan_endings() -> void:
	for id: String in _segments:
		var seg: Dictionary = _segments[id]
		if not seg.zone in TOWN:
			continue
		for end: int in [0, 1]:
			var node: Dictionary = _nodes[seg.to if end == 1 else seg.from]
			if node.kind != "end":
				continue
			var s: float = seg.length * end
			var right: Vector3 = path.net.call("side_line", id, 1, s, s, 1.0, 0.0)[0]
			var left: Vector3 = path.net.call("side_line", id, -1, s, s, 1.0, 0.0)[0]
			# Đứng ở cuối phố nhìn ra ngoài thì đi từ trái sang phải, nhà ở bên trái chiều đi.
			var line := PackedVector3Array([left, right] if end == 1 else [right, left])
			_add(id + "_cuoi", line, Strip.LEFT, seg.zone, {"seen": _seen, "sidewalk": walk(seg, 1), "lead_from": CLOSING_LEAD, "lead_to": CLOSING_LEAD,
				"trees": false, "poles": false, "bikes": false, "view_end": HOUSE_END})


## Dãy nhà sau lưng mỗi bãi đỗ, quay mặt vào bãi.
func _plan_parkings() -> void:
	var lots := {}
	for stall: Dictionary in path.net.call("stalls"):
		lots.get_or_add(stall.parking, []).append(stall.transform)
	for id: String in lots:
		var stalls: Array = lots[id]
		var first: Transform3D = stalls[0]
		var last: Transform3D = stalls[-1]
		var back := first.basis.z
		var rear := func(at: Transform3D) -> Vector3: return at.origin + back * 3.0
		var a: Vector3 = rear.call(first)
		var b: Vector3 = rear.call(last)
		# Nhà phải nằm phía `back`, bên trái chiều đi.
		if (b - a).cross(Vector3.UP).dot(back) > 0.0:
			var was := a
			a = b
			b = was
		var along := (b - a).normalized() * 1.25
		_add(id, PackedVector3Array([a - along, b + along]), Strip.LEFT, "dan_cu", {"seen": _seen, "sidewalk": PARKING_YARD, "trees": false, "poles": false, "bikes": false, "view_end": HOUSE_END})


func _add(label: String, line: PackedVector3Array, side: int, zone: String, options: Dictionary) -> Node3D:
	options.first_number = 1 if side > 0 else 2
	options.keep_clear = _keep_clear
	var strip := Strip.along(line, side, SEED + strips.size() * 101, zone, options)
	strip.name = "Strip_" + label
	_signs.keep_clear(strip)
	strips.append(strip)
	_occupy(line, side, options.sidewalk + ROW_DEPTH, options.get("lead_from", 0.0), options.get("lead_to", 0.0))
	return strip


## Báo cho roadside biết chỗ này đã có nhà.
func _occupy(line: PackedVector3Array, side: int, depth: float, before: float, after: float) -> void:
	for i in line.size() - 1:
		var ahead := (line[i + 1] - line[i]).normalized()
		var out := ahead.cross(Vector3.UP) * side
		var from := -maxf(before, 0.0) if i == 0 else 0.0
		var to := line[i].distance_to(line[i + 1]) + (maxf(after, 0.0) if i == line.size() - 2 else 0.0)
		var s := from
		while true:
			path.occupy(line[i] + ahead * s + out * depth / 2, depth / 2 + 2.0)
			if s >= to:
				break
			s = minf(s + 8.0, to)


func _plan_corners() -> void:
	for node_id: String in _nodes:
		var here := _corner_list.filter(func(c: Dictionary) -> bool: return c.node == node_id and c.walk_along > 0.0 and c.walk_across > 0.0)
		if here.is_empty():
			continue
		var at := []
		for c: Dictionary in here:
			at.append(c.transform)
		_piece("Corner_" + node_id, Mat.area_of(at).grow(12.0), HOUSE_END, _make_corners.bind(here))


## Các góc phố của một nút; chạy ở luồng phụ.
func _make_corners(_none: Variant, here: Array) -> Array:
	var k := Kit.new()
	var pictures := Kit.new()
	var solids := []
	var named := 0
	for c: Dictionary in here:
		solids.append_array(Junction.add_corner(k, c.transform, c.radius, c.walk_across, c.walk_along))
		var along: String = _segments[c.along].name
		var across: String = _segments[c.across].name
		if named < 2 and along != across:
			# Hai góc đối nhau có biển tên phố.
			if named == 0 or here.size() < 4 or here.find(c) == 2:
				var radius: float = c.radius
				var inset := radius * 0.36 + 0.9
				var at: Transform3D = c.transform.translated_local(Vector3(inset, Strip.CURB, -inset))
				solids.append(Junction.add_street_names(k, pictures, at, across.to_upper(), along.to_upper()))
				named += 1
	var steps := [_show.bind("Corner", k.commit(Materials.surface()), HOUSE_END, true), func(root: Node3D) -> void: Solids.body(root, solids, Layers.SOLID)]
	if not pictures.is_empty():
		steps.append(_show.bind("Names", pictures.commit(Materials.sign_board()), 120.0, false))
	return steps


## Dây vắt qua nút giao: nối cột cuối dãy này với cột đầu dãy thẳng hàng bên kia.
func _link_poles() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 7
	var ends := []
	for c in _chains:
		var strip: Node3D = c.strip
		if strip.poles.is_empty():
			continue
		for which: int in [0, 1]:
			var line: PackedVector3Array = c.points
			var tip := line[0] if which == 0 else line[-1]
			var out := (line[0] - line[1] if which == 0 else line[-1] - line[-2]).normalized()
			ends.append({"tip": tip, "out": out, "pole": strip.poles[0 if which == 0 else -1], "used": false})
	for a: Dictionary in ends:
		for b: Dictionary in ends:
			if a == b or a.used or b.used or a.out.dot(b.out) > -0.99:
				continue
			var gap: Vector3 = b.tip - a.tip
			if gap.length() > 45.0 or gap.length() < 1.0 or gap.normalized().dot(a.out) < 0.99:
				continue
			a.used = true
			b.used = true
			var from: Dictionary = a.pole
			var to: Dictionary = b.pole
			var seed_value := rng.randi()
			var area := Rect2(from.power[0].x, from.power[0].z, 0, 0).expand(Vector2(to.power[0].x, to.power[0].z))
			_piece("Wires_%d" % _pieces.size(), area, CROSS_WIRE_END, func(_none: Variant) -> Array:
				var wires := Kit.new()
				Poles.link(wires, from, to, Strip._seeded(seed_value))
				return [_show.bind("Wires", wires.commit(Materials.wire()), CROSS_WIRE_END, false)])


## Nền đất sau nhà, để qua khe giữa hai nhà không thấy ruộng.
func _yard(strip: Node3D) -> void:
	const EARTH := Color(0.55, 0.5, 0.42)
	var marks: PackedFloat32Array = strip._marks
	var walk_depth: float = strip._o.sidewalk
	# Ở mỗi khúc gãy hai mảnh dùng chung cạnh chia đôi góc, nên phía ngoài đường cong không hở.
	var edges := []
	var area := Rect2(strip._points[0].x, strip._points[0].z, 0, 0)
	for i in marks.size():
		var before: Transform3D = strip.frame(maxf(marks[i] - 0.01, 0.0))
		var after: Transform3D = strip.frame(marks[i] + 0.01)
		var out := -(before.basis.z + after.basis.z).normalized()
		var at: Vector3 = strip._points[i] + Vector3.UP * YARD_LEVEL
		if i == 0:
			at -= after.basis.x * maxf(strip._o.lead_from, 0.0)
		elif i == marks.size() - 1:
			at += before.basis.x * maxf(strip._o.lead_to, 0.0)
		edges.append([at + out * walk_depth, at + out * (walk_depth + YARD_DEPTH)])
		for p: Vector3 in edges[-1]:
			area = area.expand(Vector2(p.x, p.z))
	_piece("Yard_" + String(strip.name), area, HOUSE_END + 150.0, func(_none: Variant) -> Array:
		var k := Kit.new()
		for i in edges.size() - 1:
			k.quad(edges[i][0], edges[i + 1][0], edges[i + 1][1], edges[i][1], Kit.Surface.CONCRETE, EARTH)
		return [_show.bind("Yard", k.commit(Materials.surface()), HOUSE_END + 150.0, false)])


func _piece(label: String, area: Rect2, end: float, make: Callable) -> void:
	var p := Stream.Piece.new()
	p.label = label
	p.parent = self
	p.area = area
	p.end = end
	p.make = make
	_pieces.append(p)


func _show(root: Node3D, label: String, mesh: ArrayMesh, view_end: float, shadow: bool) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	if not shadow:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Lod.give(node, view_end)
	root.add_child(node)


## Mặt đất quanh đường: xe lạc ra ruộng thì chạy trên ruộng chứ không rơi.
func _ground() -> void:
	var middle := path.at(path.length / 2, 0)
	Solids.body(self, [[Vector3(9000, 4, 9000), Transform3D(Basis(), Vector3(middle.x, path.field_level - 2.0, middle.z))]], Layers.SOLID, "Ground")
