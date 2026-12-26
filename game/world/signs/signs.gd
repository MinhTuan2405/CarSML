extends Node3D
## Dựng mọi biển báo của một mạng đường từ các chỗ `sign`, `speed` của lõi (`CarSmlRoads.spots`): cột, tấm biển, biển phụ, giá long môn.
## Chạy với file đường nào cũng được; cách khai biển ở data/signs/README.md. Độ cao, khoảng cách tới mép đường lấy từ `mounting` của
## thư viện biển. Mỗi chỗ là một lưới, một lệnh vẽ; ngoài `RANGE` thì không vẽ. Lúc vào cảnh chỉ tính chỗ đứng của từng tấm (`plates`);
## lưới do bộ tải (`stream`) dựng quanh xe, không có thì dựng hết ngay.

const Library := preload("res://world/signs/library.gd")
const SignKit := preload("res://world/signs/sign_kit.gd")
const Face := preload("res://world/signs/face.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")

const RANGE := {"do_thi": 260.0, "thong_thuong": 350.0, "duong_doi": 450.0, "cao_toc": 600.0}
const GANTRY_RANGE := 1000.0
## Biển rộng hơn mức này thì đứng trên hai cột.
const TWO_POSTS := 1.7
## Bề rộng một làn cao tốc, để đặt biển vào giữa làn.
const LANE := 3.75

## Các tấm biển đã dựng, để test và ảnh chụp tìm: {slot, code, segment, s, lane_sign, transform (tâm biển, +z ra phía người xem), size,
## bottom (độ cao mép dưới so với chân cột), mount}.
var plates: Array[Dictionary] = []

var _net: RefCounted
var _stream: Stream
var _car: Node3D
var _sun: DirectionalLight3D
var _sights: Array[PackedVector2Array] = []


func _init(net: RefCounted, loader: Stream = null) -> void:
	_net = net
	_stream = loader
	name = "Signs"


func _ready() -> void:
	# Nạp sẵn các bảng tra và vật liệu, để luồng phụ chỉ đọc.
	Library.tile("marks", "white")
	Library.material()
	var pieces := []
	for spot: Dictionary in _net.call("spots"):
		if not spot.signs.is_empty():
			pieces.append(_plan(spot))
	if _stream:
		_stream.add(pieces)
	else:
		Stream.build_all(pieces)


## Xe và mặt trời để tính màng phản quang ban đêm, xem `_process`.
func lit_by(car: Node3D, sun: DirectionalLight3D) -> void:
	_car = car
	_sun = sun


## Đèn cốt cắt ngang tầm biển nên nguồn sáng của xe không rọi tới biển. Ngoài đời phần ánh sáng tán xạ trên đường cắt vẫn đủ làm màng
## phản quang sáng lên; ở đây shader tự tính phần đó, và chỉ khi trời tối.
func _process(_delta: float) -> void:
	if not _car:
		return
	var state: Dictionary = _car.lights.state
	var dark := 1.0 - smoothstep(0.1, 1.0, _sun.light_energy)
	var on: bool = state.get("low", false) or state.get("high", false)
	var material := Library.material()
	material.set_shader_parameter("stray", dark if on else 0.0)
	if on and dark > 0.0:
		var front: Transform3D = _car.global_transform.translated_local(Vector3(0, 0.7, -2.2))
		material.set_shader_parameter("lamp_at", front.origin)
		material.set_shader_parameter("lamp_forward", -front.basis.z)


## Thứ tự trên một cột: cấm, hiệu lệnh, nguy hiểm, chỉ dẫn (Điều 18.3), từ trên xuống.
static func sorted(signs: Array) -> Array:
	var order: Array = Library.data().mounting.order
	var ranked := range(signs.size())
	ranked.sort_custom(func(a: int, b: int) -> bool:
		var x := order.find(Library.sign_of(signs[a].code).category)
		var y := order.find(Library.sign_of(signs[b].code).category)
		return x < y or x == y and a < b)
	return ranked.map(func(i: int) -> Dictionary: return signs[i])


## Chừa hàng cây của một dãy phố (`town/strip.gd`) ở những chỗ cắt ngang tầm mắt từ làn xe tới biển. Gọi sau `TownStrip.create/along`,
## trước `plan()` hay `add_child`.
func keep_clear(strip: Node3D) -> void:
	const ROW := 0.8
	const REACH := 0.9
	var around := Rect2()
	for p: Vector3 in strip._points:
		var q := strip.transform * p
		around = Rect2(q.x, q.z, 0, 0) if around == Rect2() else around.expand(Vector2(q.x, q.z))
	around = around.grow(ROW + REACH + 1.0)
	var lines := _sight_lines().filter(func(l: PackedVector2Array) -> bool: return around.intersects(Rect2(l[0], Vector2.ZERO).expand(l[1]).grow(0.1)))
	if lines.is_empty():
		return
	var s := 0.0
	while s < strip._length:
		var at: Vector3 = strip.transform * strip.frame(s) * Vector3(0, 0, -ROW)
		var here := Vector2(at.x, at.z)
		for l: PackedVector2Array in lines:
			if here.distance_squared_to(Geometry2D.get_closest_point_to_segment(here, l[0], l[1])) < REACH * REACH:
				strip._taken.append(s)
				break
		s += 1.0


## Đường nhìn trên mặt bằng, từ các làn tới từng biển trên cột, ở quãng 60 m trước biển: [mắt, biển].
func _sight_lines() -> Array[PackedVector2Array]:
	if not _sights.is_empty():
		return _sights
	var lanes: Array = _net.call("lanes")
	for p: Dictionary in plates:
		if p.mount == "gantry":
			continue
		var goal := Vector2(p.transform.origin.x, p.transform.origin.z)
		for lane: Dictionary in lanes:
			if lane.segment != p.segment or signi(lane.lane) != p.lane_sign:
				continue
			for q: Vector3 in lane.points:
				var eye := Vector2(q.x, q.z)
				var gap := eye.distance_to(goal)
				if gap > 10.0 and gap < 64.0 and (p.transform.basis.z as Vector3).dot(q - p.transform.origin) > 0.0:
					_sights.append(PackedVector2Array([eye, goal]))
	return _sights


## Chọn chỗ đứng cho biển ở `spot`, ghi vào `plates`; trả phần để bộ tải dựng lưới.
func _plan(spot: Dictionary) -> Stream.Piece:
	var items := []
	for item: Dictionary in sorted(spot.signs):
		items.append(item)
		if item.extra != "":
			items.append({"code": item.extra, "extra_text": item.extra_text})
	var mount: String = spot.mount if spot.mount != "" else Library.sign_of(items[0].code).placement.mount
	var wide := 0.0
	for item: Dictionary in items:
		wide = maxf(wide, Face.size_of(item, spot.size).x)
	var place: Transform3D = spot.transform
	var rules: Dictionary = Library.data().mounting
	if mount != "gantry":
		# Mép gần của biển cách mép đường ít nhất edge_min_m.
		var out: float = signf(spot.x) * spot.lane_sign
		var gap: float = absf(spot.x) - spot.edge - wide / 2
		place = place.translated_local(Vector3(out * maxf(0.0, rules.edge_min_m - gap), 0, 0))
		spot.transform = place
	_stand(null, [], spot, items, mount, wide)
	var p := Stream.Piece.new()
	p.label = String(spot.id).validate_node_name()
	p.parent = self
	p.area = Rect2(place.origin.x, place.origin.z, 0, 0)
	p.end = GANTRY_RANGE if mount == "gantry" else RANGE[spot.size]
	p.kind = Lod.FIXED
	var view_end := p.end
	p.make = func(_none: Variant) -> Array:
		var kit := SignKit.new()
		var solids := []
		_stand(kit, solids, spot, items, mount, wide)
		var mesh := kit.commit()
		return [func(root: Node3D) -> void:
			var node := MeshInstance3D.new()
			node.name = "Sign"
			node.mesh = mesh
			node.transform = place
			Lod.give(node, view_end, Lod.FIXED)
			root.add_child(node)
			Solids.roadside(root, solids)]
	return p


## `kit` null là chỉ tính chỗ của các tấm biển, không vẽ.
func _stand(kit: SignKit, solids: Array, spot: Dictionary, items: Array, mount: String, wide: float) -> void:
	var rules: Dictionary = Library.data().mounting
	if mount == "gantry":
		_gantry(kit, solids, spot, items, rules)
	else:
		_post(kit, solids, spot, items, wide, rules)


func _post(kit: SignKit, solids: Array, spot: Dictionary, items: Array, wide: float, rules: Dictionary) -> void:
	var gap: float = rules.gap_m
	var y: float = rules.bottom_m[spot.size]
	for i in range(items.size() - 1, -1, -1):
		y = _plate(kit, solids, spot, items[i], 0.0, y, "post") + gap
	if is_same(kit, null):
		return
	var top := y - gap
	var thick: float = rules.post_diameter_m
	var radius := thick / 2
	var feet := [0.0]
	if wide > TWO_POSTS:
		radius *= 1.6
		feet = [-wide * 0.3, wide * 0.3]
	for x: float in feet:
		# Cột đứng sau lưng biển; mũi tam giác hẹp dần nên cột dừng thấp hơn đỉnh biển.
		var back := -0.024 - radius
		kit.tube(Vector3(x, -0.1, back), Vector3(x, top - 0.12, back), radius)
		solids.append([Vector2(radius, top), spot.transform.translated_local(Vector3(x, top / 2, back))])


## Một tấm biển, mép dưới ở độ cao `bottom`; trả độ cao mép trên.
func _plate(kit: SignKit, solids: Array, spot: Dictionary, item: Dictionary, x: float, bottom: float, mount: String) -> float:
	var reach := Face.reach_of(item, spot.size)
	var size := Face.size_of(item, spot.size)
	var center := Vector3(x, bottom + reach.x, 0)
	var middle := center + Vector3(0, (reach.y - reach.x) / 2, 0)
	if kit:
		kit.frame = Transform3D(Basis(), center)
		Face.draw(kit, item, spot.size, spot.min_kmh)
		kit.frame = Transform3D.IDENTITY
		solids.append([Vector3(size.x, reach.x + reach.y, 0.03), spot.transform.translated_local(middle + Vector3(0, 0, -0.01)), Solids.HIGH])
		return bottom + reach.x + reach.y
	plates.append({
		"slot": spot.id, "code": item.code, "segment": spot.segment, "s": spot.s, "lane_sign": spot.lane_sign,
		"transform": spot.transform.translated_local(middle), "size": Vector2(size.x, reach.x + reach.y), "bottom": bottom, "mount": mount,
	})
	return bottom + reach.x + reach.y


## Giá long môn qua các làn cùng chiều. Đường có dải phân cách rộng thì chân trong đứng ở giữa dải.
func _gantry(kit: SignKit, solids: Array, spot: Dictionary, items: Array, rules: Dictionary) -> void:
	const LEG := 0.14
	var way: float = spot.lane_sign
	var here: float = spot.x
	var lanes: Vector2 = spot.lanes
	var size: String = spot.size
	var gap: float = rules.gap_m
	var local := func(x: float) -> float: return (x - here) * way
	var own := 1 if way > 0.0 else 0
	var own_border: float = spot.borders[own]
	var other_border: float = spot.borders[1 - own]
	var outer: float = local.call(way * (own_border + 0.9))
	var inner: float = local.call(0.0 if absf(lanes.x) >= 0.6 else -way * (other_border + 0.9))
	var bottom: float = rules.gantry_bottom_m["cao_toc" if size == "cao_toc" else "other"]
	bottom += 0.3
	var center: float = local.call((lanes.x + lanes.y) / 2)
	var layout: String = Library.sign_of(items[0].code).get("layout", "")
	if layout == "exit_lane":
		# Biển của riêng làn ra: tâm biển ở giữa làn ngoài cùng.
		center = local.call(way * (maxf(absf(lanes.x), absf(lanes.y)) - LANE / 2))
	var y := bottom
	for i in range(items.size() - 1, -1, -1):
		y = _plate(kit, solids, spot, items[i], center, y, "gantry") + gap
	if is_same(kit, null):
		return
	var top := maxf(y, bottom + 2.4)
	var back := -0.32
	for x: float in [inner, outer]:
		kit.tube(Vector3(x, -0.2, back), Vector3(x, top, back), LEG, 12)
		_bar(solids, spot, Vector3(x, 0, back), Vector3(x, top, back), LEG)
	var levels := [bottom + 0.5, top - 0.35]
	for level: float in levels:
		kit.tube(Vector3(inner, level, back), Vector3(outer, level, back), 0.08, 8)
		_bar(solids, spot, Vector3(inner, level, back), Vector3(outer, level, back), 0.08, true)
	var n := maxi(2, roundi(absf(outer - inner) / 1.3))
	for i in n:
		var a := lerpf(inner, outer, float(i) / n)
		var b := lerpf(inner, outer, float(i + 1) / n)
		kit.tube(Vector3(a, levels[i & 1], back), Vector3(b, levels[1 - (i & 1)], back), 0.035, 6)


func _bar(solids: Array, spot: Dictionary, a: Vector3, b: Vector3, radius: float, high := false) -> void:
	solids.append([(b - a).abs() + Vector3.ONE * radius * 2, spot.transform.translated_local((a + b) / 2)] + ([Solids.HIGH] if high else []))
