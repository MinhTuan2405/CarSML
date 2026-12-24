extends Node3D
## Ngoại thành: hai bên các đoạn đường có khu `ngoai_thanh`. Nhà lẻ có sân, xưởng mái tôn, quán nước, ruộng chia thửa, bụi chuối, bụi tre, hàng cột điện.
## Sinh từ dữ liệu đường và seed. Gần phố thì nhà dày, càng xa càng thưa, để phố không đứt đột ngột thành đồng.
##
## `prepare()` hỏi lõi Rust về mép đường nên chỉ gọi ở luồng chính.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const House := preload("res://world/town/house.gd")
const HousePlan := preload("res://world/town/house_plan.gd")
const Poles := preload("res://world/town/poles.gd")
const Trees := preload("res://world/town/trees.gd")
const Strip := preload("res://world/town/strip.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface
const F := Kit.Finish

const ZONE := "ngoai_thanh"
## Một khối lưới gom các thứ trong một ô vuông cạnh chừng này.
const CHUNK := 80.0
const POLE_SPACING := 38.0
const VIEW_END := 600.0
const DETAIL_END := 90.0
const PLANT_END := 450.0
## Đường cao hơn đồng quá mức này thì chỉ còn cây và ruộng, không có nhà mặt đường.
const LOW_ROAD := 1.0
const PADDIES := [Color(0.36, 0.5, 0.13), Color(0.46, 0.55, 0.16), Color(0.28, 0.42, 0.12), Color(0.58, 0.56, 0.2), Color(0.32, 0.47, 0.17)]
const EARTH := Color(0.5, 0.42, 0.32)

var path: RoadPath
var solids: Array[Array] = []

var _segments: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _chunks := {}
var _wires: Array[Kit] = []
## [lưới, chỗ đặt] của chuối và tre, theo ô.
var _plants := {}
var _banana: Array[Kit] = []
var _bamboo: Array[Array] = []


## `segments`: mọi đoạn của mạng, theo `CarSmlRoads.segments()`; chỉ lấy các đoạn ngoại thành.
func _init(road_path: RoadPath, segments: Array, seed_value: int) -> void:
	path = road_path
	name = "Suburb"
	_rng.seed = seed_value
	for seg: Dictionary in segments:
		if seg.zone == ZONE:
			_segments.append(seg)


func prepare() -> void:
	for i in 3:
		_banana.append(_make_banana())
		_bamboo.append(_make_bamboo())
	for seg in _segments:
		if seg["class"] == "street" and seg.bridges.is_empty():
			_poles(seg)
			for side: int in [1, -1]:
				_frontage(seg, side)
		for side: int in [1, -1]:
			_green(seg, side)
			_paddies(seg, side)


func _ready() -> void:
	for key: Vector2i in _chunks:
		var c: Dictionary = _chunks[key]
		for part: Array in [["base", Materials.surface(), VIEW_END, true], ["detail", Materials.surface(), DETAIL_END, true], ["pictures", Materials.sign_board(), 220.0, false],
				["leaves", Materials.foliage(), DETAIL_END, true], ["land", Materials.surface(), VIEW_END, false]]:
			var k: Kit = c[part[0]]
			if k.is_empty():
				continue
			var node := MeshInstance3D.new()
			node.name = "%s_%d_%d" % [part[0].capitalize(), key.x, key.y]
			node.mesh = k.commit(part[1])
			node.visibility_range_end = part[2]
			if not part[3]:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if part[0] in ["detail", "leaves"]:
				node.layers = Layers.DETAIL
			add_child(node)
	for wires in _wires:
		var node := MeshInstance3D.new()
		node.name = "Wires"
		node.mesh = wires.commit(Materials.wire())
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 200.0
		add_child(node)
	var meshes := {}
	for i in 3:
		meshes["banana%d" % i] = _banana[i].commit(Materials.surface())
		meshes["bamboo%d" % i] = _bamboo[i][1].commit(Materials.surface(), _bamboo[i][0].commit(Materials.foliage()))
	for kind in Trees.KINDS:
		meshes["tree%d" % kind] = Trees.get_meshes(kind)[1]
	for key: Array in _plants:
		var node := Strip.scatter(self, meshes[key[0]], _plants[key])
		node.name = "Plants"
		node.visibility_range_end = PLANT_END
	var body := StaticBody3D.new()
	body.name = "Solid"
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	for s in solids:
		var id := body.create_shape_owner(body)
		body.shape_owner_set_transform(id, s[1])
		body.shape_owner_add_shape(id, s[0])
	add_child(body)


func _chunk(p: Vector3) -> Dictionary:
	var key := Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))
	if not _chunks.has(key):
		_chunks[key] = {"base": Kit.new(), "detail": Kit.new(), "pictures": Kit.new(), "leaves": Kit.new(), "land": Kit.new()}
	return _chunks[key]


func _plant(kind: String, at: Transform3D) -> void:
	var o := at.origin
	_plants.get_or_add([kind, floori(o.x / CHUNK / 1.5), floori(o.z / CHUNK / 1.5)], []).append(at)


## Khung ở mép đường tại lý trình `s` của đoạn: x dọc đường, z hướng ra giữa đường, gốc cách mép nhựa `out` mét, đứng trên đồng.
func _frame(seg: Dictionary, side: int, s: float, out: float) -> Transform3D:
	var line: PackedVector3Array = path.net.call("side_line", seg.id, side, s - 0.5, s + 0.5, 1.0, 0.0)
	var ahead := ((line[1] - line[0]) * Vector3(1, 0, 1)).normalized() * -side
	var inward := ahead.cross(Vector3.UP)
	var at := (line[0] + line[1]) / 2 - inward * out
	return Transform3D(Basis(ahead, Vector3.UP, inward), Vector3(at.x, path.field_level, at.z))


func _road_level(seg: Dictionary, side: int, s: float) -> float:
	return path.net.call("side_line", seg.id, side, s, s, 1.0, 0.0)[0].y


func _solid_box(at: Transform3D, center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	solids.append([shape, at.translated_local(center)])


## Chỗ này chưa có đường, chưa có nhà.
func _free(p: Vector3, radius: float) -> bool:
	return path.is_clear(p, radius)


## Cột điện một bên đường, dây chạy suốt.
func _poles(seg: Dictionary) -> void:
	var from: float = seg.range.x + 14.0
	var to: float = seg.range.y - 8.0
	var count := maxi(1, roundi((to - from) / POLE_SPACING))
	var last := {}
	var wires := Kit.new()
	for i in count + 1:
		var s := lerpf(from, to, float(i) / count)
		var at := _frame(seg, -1, s, 1.9)
		var c := _chunk(at.origin)
		var pole := Poles.add_pole(c.base, c.detail, c.pictures, wires, at, _rng, i % 2 == 0)
		var shape := CylinderShape3D.new()
		shape.radius = Poles.FOOT
		shape.height = Poles.HEIGHT
		solids.append([shape, at.translated_local(Vector3.UP * Poles.HEIGHT / 2)])
		path.occupy(at.origin, 1.0)
		if not last.is_empty():
			Poles.link(wires, last, pole, _rng, c.detail)
		last = pole
		if i % 3 == 2:
			_wires.append(wires)
			wires = Kit.new()
	if not wires.is_empty():
		_wires.append(wires)


## Dãy nhà, xưởng, quán ven đường: thưa dần khi xa phố.
func _frontage(seg: Dictionary, side: int) -> void:
	var from: float = seg.range.x + 8.0
	var to: float = seg.range.y - 24.0
	var seen := {}
	var s := from + _rng.randf_range(0.0, 6.0)
	var last := ""
	while s < to - 12.0:
		var far := (s - from) / maxf(1.0, seg.length)
		var pick := _rng.randf()
		var kind := "nha"
		if pick > 0.86 and last != "xuong":
			kind = "xuong"
		elif pick > 0.66 and last != "quan":
			kind = "quan"
		var wide := 0.0
		if absf(_road_level(seg, side, s) - path.field_level) < LOW_ROAD:
			match kind:
				"nha":
					wide = _yard_house(seg, side, s, seen)
				"xuong":
					wide = _workshop(seg, side, s)
				"quan":
					wide = _drink_stall(seg, side, s)
		if wide > 0.0:
			last = kind
		s += wide + _rng.randf_range(3.0, 9.0) + far * _rng.randf_range(12.0, 60.0)


func _claim(seg: Dictionary, side: int, s: float, wide: float, near: float, deep: float) -> bool:
	var spots: Array[Vector3] = []
	var r := minf(wide, deep) / 2
	for x: float in [r, wide / 2, wide - r]:
		for z: float in [near + r, near + deep / 2, near + deep - r]:
			spots.append(_frame(seg, side, s + x, z).origin)
	for p in spots:
		if not _free(p, r * 0.8 + 0.5):
			return false
	for p in spots:
		path.occupy(p, r + 1.5)
	return true


## Nhà một, hai tầng sau sân bê tông, tường rào thấp, cổng sắt mở.
func _yard_house(seg: Dictionary, side: int, s: float, seen: Dictionary) -> float:
	var plans := HousePlan.row(_rng.randf_range(4.6, 5.0), _rng, "ven_do", seen)
	var h: Dictionary = plans[0]
	h.floors = mini(h.floors, 2)
	h.setback = 0.0
	var yard := _rng.randf_range(5.0, 9.0)
	var lot: float = h.width + _rng.randf_range(1.5, 4.5)
	if h.shop != "":
		yard = _rng.randf_range(2.2, 3.5)
	if not _claim(seg, side, s, lot, 1.6, yard + h.depth):
		return 0.0
	var at := _frame(seg, side, s + lot / 2, 0.0)
	var c := _chunk(at.origin)
	# Nền nhà ngang mặt đường, sân dốc nhẹ ra lề.
	var floor_level := 0.25
	var place := at.translated_local(Vector3(-h.width / 2, floor_level, -yard - 1.6))
	var numbers := Materials.signs("number")
	h.number = _rng.randi_range(1, 60)
	var made := House.new(h, "", numbers[(int(h.number) - 1) % numbers.size()])
	c.base.stamp(made.base, place)
	c.detail.stamp(made.detail, place)
	c.pictures.stamp(made.pictures, place)
	c.leaves.stamp(made.leaves, place)
	var k := Kit.new()
	k.box(Vector3(-h.width / 2, -0.1, -yard - 1.6 - h.depth), Vector3(h.width / 2, floor_level, -yard - 1.6 + 0.02), S.CONCRETE, Color(0.7, 0.68, 0.63), F.MATTE, Kit.ENDS | Kit.BACK)
	var half := lot / 2
	var edge_level := _road_level(seg, side, s + lot / 2) - path.field_level - 0.015
	k.quad(Vector3(-half, floor_level - 0.04, -1.6), Vector3(half, floor_level - 0.04, -1.6), Vector3(half, floor_level - 0.01, -yard - 1.6), Vector3(-half, floor_level - 0.01, -yard - 1.6), S.CONCRETE, Color(0.66, 0.64, 0.58))
	k.quad(Vector3(-2.2, edge_level, 0.05), Vector3(2.2, edge_level, 0.05), Vector3(2.4, floor_level - 0.04, -1.6), Vector3(-2.4, floor_level - 0.04, -1.6), S.CONCRETE, Color(0.6, 0.58, 0.53))
	if h.shop == "":
		var wall: Color = HousePlan.WALLS[_rng.randi() % HousePlan.WALLS.size()]
		for d: float in [-1.0, 1.0]:
			var inner := 1.7 * d
			k.box(Vector3(minf(inner, half * d), -0.1, -1.75), Vector3(maxf(inner, half * d), 1.45, -1.6), S.OLD_PLASTER, wall, F.MATTE, Kit.BOTTOM)
			k.box(Vector3(inner - 0.16, -0.1, -1.84), Vector3(inner + 0.16, 2.0, -1.52), S.OLD_PLASTER, wall.darkened(0.1), F.MATTE, Kit.BOTTOM)
			k.box(Vector3(half * d - 0.07, -0.1, -yard - 1.6), Vector3(half * d + 0.07, 1.35, -1.7), S.BRICK, Color(0.8, 0.66, 0.56), F.MATTE, Kit.BOTTOM)
			_solid_box(at, Vector3((inner + half * d) / 2, 0.7, -1.68), Vector3(absf(half - 1.7), 1.5, 0.2))
	c.base.stamp(k, at)
	for i in _rng.randi_range(1, 4):
		var p := Vector3(_rng.randf_range(-half + 0.5, half - 0.5), floor_level, _rng.randf_range(-yard - 1.0, -2.4))
		c.detail.stamp(Props.get_kit("pot", _rng.randi() % 5), at.translated_local(p).scaled_local(Vector3.ONE * 1.6))
		Props.plant(c.leaves, at * (p + Vector3.UP * 0.35), _rng.randf_range(0.8, 1.3), _rng.randi() % 3, _rng.randf() * TAU)
	var tall: float = h.ground_height + (h.floors - 1) * h.floor_height
	_solid_box(place, Vector3(h.width / 2, tall / 2, -h.depth / 2), Vector3(h.width, tall, h.depth))
	return lot


## Nhà xưởng khung thép, tường tôn, mái hai dốc.
func _workshop(seg: Dictionary, side: int, s: float) -> float:
	var wide := _rng.randf_range(13.0, 18.0)
	var deep := _rng.randf_range(16.0, 24.0)
	var yard := _rng.randf_range(7.0, 11.0)
	if not _claim(seg, side, s, wide, 1.6, yard + deep):
		return 0.0
	var at := _frame(seg, side, s + wide / 2, 0.0)
	var c := _chunk(at.origin)
	var k := Kit.new()
	var tin: Color = HousePlan.TINS[_rng.randi() % HousePlan.TINS.size()]
	var half := wide / 2
	var z := -yard - 1.6
	var eaves := _rng.randf_range(4.8, 6.0)
	var ridge := eaves + half * 0.22
	var door := 2.6
	var top := 4.0
	k.quad(Vector3(-half, 0.12, -1.6), Vector3(half, 0.12, -1.6), Vector3(half, 0.2, z), Vector3(-half, 0.2, z), S.CONCRETE, Color(0.62, 0.6, 0.55))
	k.quad(Vector3(-4, _road_level(seg, side, s) - path.field_level - 0.015, 0.05), Vector3(4, _road_level(seg, side, s) - path.field_level - 0.015, 0.05), Vector3(4.4, 0.12, -1.6), Vector3(-4.4, 0.12, -1.6), S.CONCRETE, Color(0.58, 0.56, 0.5))
	# Mặt tiền chừa cửa lớn, chân tường gạch.
	for d: float in [-1.0, 1.0]:
		var x0 := minf(door * d, half * d)
		var x1 := maxf(door * d, half * d)
		k.quad(Vector3(x0, 1.1, z), Vector3(x1, 1.1, z), Vector3(x1, eaves, z), Vector3(x0, eaves, z), S.TIN, tin, F.GLOSS)
		k.box(Vector3(x0, 0, z - 0.02), Vector3(x1, 1.1, z + 0.1), S.OLD_PLASTER, Color(0.78, 0.74, 0.66), F.MATTE, Kit.BOTTOM)
		k.quad(Vector3(half * d, 0, z if d > 0 else z - deep), Vector3(half * d, 0, z - deep if d > 0 else z), Vector3(half * d, eaves, z - deep if d > 0 else z), Vector3(half * d, eaves, z if d > 0 else z - deep), S.TIN, tin, F.GLOSS)
		var out := (half + 0.6) * d
		var low := eaves - 0.13
		if d > 0:
			k.sheet(Vector3(0, ridge, z + 0.7), Vector3(out, low, z + 0.7), Vector3(out, low, z - deep - 0.4), Vector3(0, ridge, z - deep - 0.4), S.TIN, Color(0.66, 0.68, 0.7), F.GLOSS)
		else:
			k.sheet(Vector3(out, low, z + 0.7), Vector3(0, ridge, z + 0.7), Vector3(0, ridge, z - deep - 0.4), Vector3(out, low, z - deep - 0.4), S.TIN, Color(0.66, 0.68, 0.7), F.GLOSS)
	k.quad(Vector3(-door, top, z), Vector3(door, top, z), Vector3(door, eaves, z), Vector3(-door, eaves, z), S.TIN, tin, F.GLOSS)
	for face: Array in [[z, 1.0], [z - deep, -1.0]]:
		var f: float = face[1]
		k.quad(Vector3(-half * f, eaves, face[0]), Vector3(half * f, eaves, face[0]), Vector3(0, ridge, face[0]), Vector3(0, ridge, face[0]), S.TIN, tin.darkened(0.08), F.GLOSS)
	k.quad(Vector3(half, 0, z - deep), Vector3(-half, 0, z - deep), Vector3(-half, eaves, z - deep), Vector3(half, eaves, z - deep), S.TIN, tin, F.GLOSS)
	# Trong cửa: nền và bóng tối của xưởng.
	k.ao = 0.3
	k.quad(Vector3(-door, 0.2, z), Vector3(door, 0.2, z), Vector3(door, 0.2, z - 6), Vector3(-door, 0.2, z - 6), S.CONCRETE, Color(0.4, 0.39, 0.37))
	k.quad(Vector3(-door, 0.2, z - 6), Vector3(door, 0.2, z - 6), Vector3(door, top, z - 6), Vector3(-door, top, z - 6), S.TIN, Color(0.2, 0.21, 0.22))
	for d: float in [-1.0, 1.0]:
		var a := Vector3(door * d, 0.2, z)
		var b := Vector3(door * d, 0.2, z - 6)
		k.sheet(a, b, b + Vector3.UP * (top - 0.2), a + Vector3.UP * (top - 0.2), S.TIN, Color(0.24, 0.25, 0.26))
	k.ao = 1.0
	k.box(Vector3(-door - 0.12, 0, z), Vector3(-door, top + 0.15, z + 0.12), S.PLAIN, Color(0.35, 0.37, 0.4), F.METAL)
	k.box(Vector3(door, 0, z), Vector3(door + 0.12, top + 0.15, z + 0.12), S.PLAIN, Color(0.35, 0.37, 0.4), F.METAL)
	# Vật liệu chất ngoài sân.
	for i in _rng.randi_range(2, 5):
		var p := Vector3(_rng.randf_range(-half + 1, half - 1), 0.12, _rng.randf_range(z + 1.0, -3.2))
		if absf(p.x) < 3.4:
			continue
		var tall := _rng.randf_range(0.5, 1.2)
		k.box(p - Vector3(0.9, 0, 0.6), p + Vector3(0.9, tall, 0.6), S.BRICK if i % 2 else S.CONCRETE, Color(0.85, 0.7, 0.6) if i % 2 else Color(0.7, 0.69, 0.66), F.MATTE, Kit.BOTTOM)
	c.base.stamp(k, at)
	var boards := Materials.signs("board").filter(func(b: Dictionary) -> bool: return b.shop in ["vat_lieu", "sua_xe"])
	var rect: Rect2 = boards[_rng.randi() % boards.size()].rect
	var w := 2.6
	var y := (top + eaves) / 2 + 0.15
	var tall := 0.42
	c.pictures.picture(at * Vector3(-w, y - tall, z + 0.06), at * Vector3(w, y - tall, z + 0.06), at * Vector3(w, y + tall, z + 0.06), at * Vector3(-w, y + tall, z + 0.06), rect)
	_solid_box(at, Vector3(0, eaves / 2, z - deep / 2), Vector3(wide, eaves, deep))
	return wide


## Quán nước ven đường: bạt căng trên bốn cọc, bàn ghế nhựa, tủ kính, thùng xốp.
func _drink_stall(seg: Dictionary, side: int, s: float) -> float:
	const WIDE := 6.4
	const DEEP := 4.6
	if not _claim(seg, side, s, WIDE, 2.4, DEEP):
		return 0.0
	var at := _frame(seg, side, s + WIDE / 2, 0.0).translated_local(Vector3(0, 0.12, -2.4))
	var c := _chunk(at.origin)
	var k := Kit.new()
	k.box(Vector3(-WIDE / 2, -0.2, -DEEP), Vector3(WIDE / 2, 0.02, 0), S.CONCRETE, Color(0.55, 0.5, 0.43), F.MATTE, Kit.BOTTOM)
	var cloth: Color = HousePlan.AWNINGS[_rng.randi() % HousePlan.AWNINGS.size()]
	var h := WIDE / 2 - 0.3
	for x: float in [-h, h]:
		k.bar(Vector3(x, 0, -0.3), Vector3(x, 2.35, -0.3), 0.06, Color(0.5, 0.42, 0.3))
		k.bar(Vector3(x, 0, -DEEP + 0.3), Vector3(x, 2.75, -DEEP + 0.3), 0.06, Color(0.5, 0.42, 0.3))
	k.sheet(Vector3(-h - 0.4, 2.3, 0.2), Vector3(h + 0.4, 2.3, 0.2), Vector3(h + 0.4, 2.78, -DEEP + 0.1), Vector3(-h - 0.4, 2.78, -DEEP + 0.1), S.CANVAS, cloth)
	k.sheet(Vector3(-h - 0.4, 2.05, 0.21), Vector3(h + 0.4, 2.05, 0.21), Vector3(h + 0.4, 2.3, 0.2), Vector3(-h - 0.4, 2.3, 0.2), S.CANVAS, cloth.darkened(0.12))
	# Vách sau bằng tôn cũ.
	k.sheet(Vector3(-h, 0, -DEEP + 0.25), Vector3(h, 0, -DEEP + 0.25), Vector3(h, 1.9, -DEEP + 0.25), Vector3(-h, 1.9, -DEEP + 0.25), S.TIN, HousePlan.TINS[_rng.randi() % HousePlan.TINS.size()])
	k.box(Vector3(-h + 0.2, 0, -DEEP + 0.6), Vector3(-h + 1.6, 0.85, -DEEP + 1.2), S.PLAIN, Color(0.75, 0.77, 0.78), F.METAL, Kit.BOTTOM)
	k.box(Vector3(-h + 0.25, 0.85, -DEEP + 0.65), Vector3(-h + 1.55, 1.35, -DEEP + 1.15), S.PLAIN, Color(0.6, 0.72, 0.74), F.GLASS, Kit.BOTTOM)
	k.box(Vector3(-h + 1.8, 0, -DEEP + 0.7), Vector3(-h + 2.4, 0.42, -DEEP + 1.1), S.PLAIN, Color(0.88, 0.88, 0.85), F.MATTE, Kit.BOTTOM)
	c.base.stamp(k, at)
	for x: float in [-1.2, 1.4]:
		var table := Vector3(x, 0.02, -1.7 + _rng.randf_range(-0.3, 0.3))
		c.detail.stamp(Props.get_kit("table"), at.translated_local(table))
		for i in 4:
			var a := TAU * i / 4 + _rng.randf_range(-0.3, 0.3)
			c.detail.stamp(Props.get_kit("stool", _rng.randi() % 3), at.translated_local(table + Vector3(cos(a) * 0.62, 0, sin(a) * 0.55)))
	c.detail.stamp(Props.get_kit("bottles"), at.translated_local(Vector3(-h + 2.1, 0.44, -DEEP + 0.9)))
	var boards := Materials.signs("board").filter(func(b: Dictionary) -> bool: return b.shop in ["ca_phe", "an"])
	var rect: Rect2 = boards[_rng.randi() % boards.size()].rect
	c.pictures.picture(at * Vector3(-1.5, 1.55, 0.26), at * Vector3(1.5, 1.55, 0.26), at * Vector3(1.5, 2.03, 0.26), at * Vector3(-1.5, 2.03, 0.26), rect)
	_solid_box(at, Vector3(0, 1.0, -DEEP / 2), Vector3(WIDE, 2.0, DEEP - 0.6))
	return WIDE


## Chuối, tre, cây bóng mát ven đường và sau nhà.
func _green(seg: Dictionary, side: int) -> void:
	var s: float = seg.range.x + 6.0
	while s < seg.range.y - 6.0:
		var toe := maxf(0.0, (_road_level(seg, side, s) - path.field_level) * 2.0)
		var pick := _rng.randf()
		var kind := "banana" if pick < 0.42 else ("bamboo" if pick < 0.72 else "tree")
		var out := toe + (_rng.randf_range(3.2, 14.0) if kind == "banana" else _rng.randf_range(7.0, 34.0))
		var at := _frame(seg, side, s, out)
		var room := {"banana": 1.8, "bamboo": 3.6, "tree": 4.0}
		if _free(at.origin, room[kind]):
			var size := _rng.randf_range(0.85, 1.25)
			var turned := at * Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3.ZERO)
			_plant("%s%d" % [kind, _rng.randi() % (Trees.KINDS if kind == "tree" else 3)], turned)
			path.occupy(at.origin, 1.6)
			if kind != "banana":
				var shape := CylinderShape3D.new()
				shape.radius = 0.9 if kind == "bamboo" else Trees.TRUNK_RADIUS
				shape.height = 3.0
				solids.append([shape, at.translated_local(Vector3.UP * 1.5)])
			if kind == "banana":
				# Chuối mọc thành khóm vài bụi.
				for i in _rng.randi_range(0, 3):
					var near := turned.translated_local(Vector3(_rng.randf_range(-3, 3), 0, _rng.randf_range(-3.5, 0.5)))
					if _free(near.origin, 1.8):
						_plant("banana%d" % (_rng.randi() % 3), near)
		s += _rng.randf_range(5.0, 13.0)


## Ruộng chia thửa có bờ đất, mỗi thửa một sắc xanh.
func _paddies(seg: Dictionary, side: int) -> void:
	const LONG := 26.0
	const DEEP := 32.0
	var s: float = seg.range.x + 4.0
	while s + LONG < seg.range.y:
		for row in 3:
			var out := 9.0 + row * (DEEP + 0.7) + maxf(0.0, (_road_level(seg, side, s) - path.field_level) * 2.0)
			var a := _frame(seg, side, s, out)
			var b := _frame(seg, side, s + LONG - 0.7, out)
			if side > 0:
				var was := a
				a = b
				b = was
			var middle := (a.origin + b.origin) / 2 - a.basis.z * DEEP / 2
			if not path.net.call("is_clear", middle, DEEP / 2 + 2.0):
				continue
			var k: Kit = _chunk(middle).land
			var up := Vector3.UP * (0.03 + 0.012 * row)
			var c: Color = PADDIES[_rng.randi() % PADDIES.size()]
			var corners := [a.origin + up, b.origin + up, b.origin - b.basis.z * DEEP + up, a.origin - a.basis.z * DEEP + up]
			k.quad(corners[0], corners[1], corners[2], corners[3], S.CANVAS, c)
			for i in 4:
				_bund(k, corners[i], corners[(i + 1) % 4])
		s += LONG


func _bund(k: Kit, a: Vector3, b: Vector3) -> void:
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP) * 0.38
	var top := Vector3.UP * 0.22
	k.quad(a + side, b + side, b + side * 0.4 + top, a + side * 0.4 + top, S.BARK, EARTH)
	k.quad(a + side * 0.4 + top, b + side * 0.4 + top, b - side * 0.4 + top, a - side * 0.4 + top, S.BARK, Color(0.42, 0.44, 0.22))
	k.quad(b - side, a - side, a - side * 0.4 + top, b - side * 0.4 + top, S.BARK, EARTH)


## Một bụi chuối: ba tới năm thân, tàu lá cong.
func _make_banana() -> Kit:
	var k := Kit.new()
	for stem in _rng.randi_range(3, 5):
		var foot := Vector3(_rng.randf_range(-0.9, 0.9), 0, _rng.randf_range(-0.9, 0.9))
		var tall := _rng.randf_range(1.5, 2.7)
		var tip := foot + Vector3(_rng.randf_range(-0.25, 0.25), tall, _rng.randf_range(-0.25, 0.25))
		k.ao = 0.6
		k.tube(PackedVector3Array([foot, foot.lerp(tip, 0.5), tip]), PackedFloat32Array([0.15, 0.12, 0.07]), 6, S.BARK, Color(0.52, 0.55, 0.3))
		var leaves := _rng.randi_range(7, 9)
		for i in leaves:
			var a := TAU * i / leaves + _rng.randf_range(-0.25, 0.25)
			var out := Vector3(cos(a), 0, sin(a))
			var across := out.cross(Vector3.UP)
			var long := _rng.randf_range(1.7, 2.5)
			var rise := _rng.randf_range(0.45, 1.25)
			var tone := Color(0.3, 0.47, 0.13).lerp(Color(0.5, 0.55, 0.2), _rng.randf() * 0.6)
			if _rng.randf() < 0.12:
				tone = Color(0.55, 0.45, 0.24)
			var before := []
			for n in 5:
				var t := n / 4.0
				# Tàu lá vươn lên rồi rũ xuống.
				var spine := tip + out * long * t + Vector3.UP * long * (rise * t - 1.15 * t * t)
				var half: float = [0.05, 0.27, 0.33, 0.24, 0.03][n]
				var fold := Vector3.DOWN * half * 0.35
				var now := [spine - across * half + fold, spine, spine + across * half + fold]
				if n > 0:
					k.ao = 0.7 + 0.3 * t
					k.sheet(before[0], before[1], now[1], now[0], S.PLAIN, tone.darkened(0.08), F.MATTE, 0.75)
					k.sheet(before[1], before[2], now[2], now[1], S.PLAIN, tone, F.MATTE, 0.75)
				before = now
	return k


## Một bụi tre: [lá, thân]. Thân mọc sát nhau rồi ngả ra.
func _make_bamboo() -> Array:
	var leaves := Kit.new()
	var wood := Kit.new()
	for i in 22:
		var a := _rng.randf() * TAU
		var out := Vector3(cos(a), 0, sin(a))
		var foot := out * _rng.randf_range(0.1, 0.9)
		var tall := _rng.randf_range(6.5, 10.0)
		var lean := _rng.randf_range(0.8, 3.2)
		var line := PackedVector3Array()
		for n in 5:
			var t := n / 4.0
			line.append(foot + out * lean * t * t + Vector3.UP * tall * (t - 0.1 * t * t * t))
		wood.ao = 0.6
		wood.tube(line, PackedFloat32Array([0.05, 0.048, 0.04, 0.03, 0.012]), 4, S.PLAIN, Color(0.42, 0.47, 0.2).lerp(Color(0.6, 0.55, 0.28), _rng.randf()))
		for n in 13:
			var t := _rng.randf_range(0.35, 1.02)
			var p := foot + out * lean * t * t + Vector3.UP * tall * (t - 0.1 * t * t * t) + Vector3(_rng.randfn(), _rng.randfn() * 0.4, _rng.randfn()) * 0.42
			var face := (out + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * 0.7).normalized()
			var half := _rng.randf_range(0.45, 0.8)
			var u := face.cross(Vector3.UP).normalized() * half
			var w := face.cross(u).normalized() * half * 0.8
			var normal := (out * 0.8 + Vector3.UP * 0.6 + face * 0.3).normalized()
			var cell := Vector2(0.5 * (n % 2), 0.0)
			var color := Color(0.78, 0.8, 0.5, clampf(0.35 + 0.65 * t * minf(1.0, foot.length() + 0.4), 0.3, 1.0))
			leaves.points.append_array(PackedVector3Array([p - u - w, p + u - w, p + u + w, p - u + w]))
			leaves.normals.append_array(PackedVector3Array([normal, normal, normal, normal]))
			leaves.uvs.append_array(PackedVector2Array([cell + Vector2(0, 0.5), cell + Vector2(0.5, 0.5), cell + Vector2(0.5, 0), cell]))
			leaves.kinds.append_array(PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
			leaves.colors.append_array(PackedColorArray([color, color, color, color]))
	return [leaves, wood]
