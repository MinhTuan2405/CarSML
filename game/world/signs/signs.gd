extends Node3D
## Dựng mọi biển báo của một mạng đường từ các chỗ `sign`, `speed` của lõi (`CarSmlRoads.spots`): cột, tấm biển, biển phụ, giá long môn.
## Chạy với file đường nào cũng được; cách khai biển ở data/signs/README.md. Độ cao, khoảng cách tới mép đường lấy từ `mounting` của
## thư viện biển. Mỗi chỗ là một lưới, một lệnh vẽ; ngoài `RANGE` thì không vẽ.

const Library := preload("res://world/signs/library.gd")
const SignKit := preload("res://world/signs/sign_kit.gd")
const Face := preload("res://world/signs/face.gd")
const Layers := preload("res://world/layers.gd")

const RANGE := {"do_thi": 260.0, "thong_thuong": 350.0, "duong_doi": 450.0, "cao_toc": 600.0}
const GANTRY_RANGE := 1000.0
## Biển rộng hơn mức này thì đứng trên hai cột.
const TWO_POSTS := 1.7

## Các tấm biển đã dựng, để test và ảnh chụp tìm: {slot, code, segment, s, lane_sign, transform (tâm biển, +z ra phía người xem), size,
## bottom (độ cao mép dưới so với chân cột), mount}.
var plates: Array[Dictionary] = []

var _net: RefCounted
var _blocks := StaticBody3D.new()
var _car: Node3D
var _sun: DirectionalLight3D
var _sights: Array[PackedVector2Array] = []


func _init(net: RefCounted) -> void:
	_net = net
	name = "Signs"


func _ready() -> void:
	_blocks.name = "CameraBlocks"
	_blocks.collision_layer = Layers.CAMERA_ONLY
	_blocks.collision_mask = 0
	for spot: Dictionary in _net.call("spots"):
		if not spot.signs.is_empty():
			_build(spot)
	add_child(_blocks)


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
## trước `prepare()` hay `add_child`.
func keep_clear(strip: Node3D) -> void:
	const ROW := 0.8
	const REACH := 0.9
	var lines := _sight_lines()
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


func _build(spot: Dictionary) -> void:
	var items := []
	for item: Dictionary in sorted(spot.signs):
		items.append(item)
		if item.extra != "":
			items.append({"code": item.extra, "extra_text": item.extra_text})
	var mount: String = spot.mount if spot.mount != "" else Library.sign_of(items[0].code).placement.mount
	var kit := SignKit.new()
	var wide := 0.0
	for item: Dictionary in items:
		wide = maxf(wide, Face.size_of(item, spot.size).x)
	var place: Transform3D = spot.transform
	var rules: Dictionary = Library.data().mounting
	if mount == "gantry":
		_gantry(kit, spot, items, rules)
	else:
		# Mép gần của biển cách mép đường ít nhất edge_min_m.
		var out: float = signf(spot.x) * spot.lane_sign
		var gap: float = absf(spot.x) - spot.edge - wide / 2
		place = place.translated_local(Vector3(out * maxf(0.0, rules.edge_min_m - gap), 0, 0))
		spot.transform = place
		_post(kit, spot, items, wide, rules)
	var node := MeshInstance3D.new()
	node.name = String(spot.id).validate_node_name()
	node.mesh = kit.commit()
	node.transform = place
	node.visibility_range_end = GANTRY_RANGE if mount == "gantry" else RANGE[spot.size]
	add_child(node)


func _post(kit: SignKit, spot: Dictionary, items: Array, wide: float, rules: Dictionary) -> void:
	var bottom: float = rules.bottom_m[spot.size]
	var y := bottom
	for i in range(items.size() - 1, -1, -1):
		y = _plate(kit, spot, items[i], 0.0, y, "post") + rules.gap_m
	var top: float = y - rules.gap_m
	var radius: float = rules.post_diameter_m / 2
	var feet := [0.0]
	if wide > TWO_POSTS:
		radius *= 1.6
		feet = [-wide * 0.3, wide * 0.3]
	for x: float in feet:
		# Cột đứng sau lưng biển; mũi tam giác hẹp dần nên cột dừng thấp hơn đỉnh biển.
		var back := -0.024 - radius
		kit.tube(Vector3(x, -0.1, back), Vector3(x, top - 0.12, back), radius)
		var pole := CylinderShape3D.new()
		pole.radius = radius
		pole.height = top
		_block(pole, spot.transform.translated_local(Vector3(x, top / 2, back)))


## Một tấm biển, mép dưới ở độ cao `bottom`; trả độ cao mép trên.
func _plate(kit: SignKit, spot: Dictionary, item: Dictionary, x: float, bottom: float, mount: String) -> float:
	var reach := Face.reach_of(item, spot.size)
	var size := Face.size_of(item, spot.size)
	var center := Vector3(x, bottom + reach.x, 0)
	kit.frame = Transform3D(Basis(), center)
	Face.draw(kit, item, spot.size, spot.min_kmh)
	kit.frame = Transform3D.IDENTITY
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, reach.x + reach.y, 0.03)
	var middle := center + Vector3(0, (reach.y - reach.x) / 2, 0)
	_block(box, spot.transform.translated_local(middle + Vector3(0, 0, -0.01)))
	plates.append({
		"slot": spot.id, "code": item.code, "segment": spot.segment, "s": spot.s, "lane_sign": spot.lane_sign,
		"transform": spot.transform.translated_local(middle), "size": Vector2(size.x, reach.x + reach.y), "bottom": bottom, "mount": mount,
	})
	return bottom + reach.x + reach.y


## Giá long môn qua các làn cùng chiều. Đường có dải phân cách rộng thì chân trong đứng ở giữa dải.
func _gantry(kit: SignKit, spot: Dictionary, items: Array, rules: Dictionary) -> void:
	const LEG := 0.14
	var way: float = spot.lane_sign
	var local := func(x: float) -> float: return (x - spot.x) * way
	var own := 1 if way > 0.0 else 0
	var outer: float = local.call(way * (spot.borders[own] + 0.9))
	var inner: float = local.call(0.0 if absf(spot.lanes.x) >= 0.6 else -way * (spot.borders[1 - own] + 0.9))
	var bottom: float = rules.gantry_bottom_m["cao_toc" if spot.size == "cao_toc" else "other"] + 0.3
	var center: float = local.call((spot.lanes.x + spot.lanes.y) / 2)
	var y := bottom
	for i in range(items.size() - 1, -1, -1):
		y = _plate(kit, spot, items[i], center, y, "gantry") + rules.gap_m
	var top := maxf(y, bottom + 2.4)
	var back := -0.32
	for x: float in [inner, outer]:
		kit.tube(Vector3(x, -0.2, back), Vector3(x, top, back), LEG, 12)
		_bar(spot, Vector3(x, 0, back), Vector3(x, top, back), LEG)
	var levels := [bottom + 0.5, top - 0.35]
	for level: float in levels:
		kit.tube(Vector3(inner, level, back), Vector3(outer, level, back), 0.08, 8)
		_bar(spot, Vector3(inner, level, back), Vector3(outer, level, back), 0.08)
	var n := maxi(2, roundi(absf(outer - inner) / 1.3))
	for i in n:
		var a := lerpf(inner, outer, float(i) / n)
		var b := lerpf(inner, outer, float(i + 1) / n)
		kit.tube(Vector3(a, levels[i % 2], back), Vector3(b, levels[1 - i % 2], back), 0.035, 6)


func _bar(spot: Dictionary, a: Vector3, b: Vector3, radius: float) -> void:
	var box := BoxShape3D.new()
	box.size = (b - a).abs() + Vector3.ONE * radius * 2
	_block(box, spot.transform.translated_local((a + b) / 2))


func _block(shape: Shape3D, at: Transform3D) -> void:
	var id := _blocks.create_shape_owner(_blocks)
	_blocks.shape_owner_set_transform(id, at)
	_blocks.shape_owner_add_shape(id, shape)
