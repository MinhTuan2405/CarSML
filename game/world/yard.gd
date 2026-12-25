extends Node3D
## Sân tập lái: cọc tiêu, xe đỗ, hàng rào, nhà điều hành, cây, dãy nhà phố phía ngoài. Chỗ của mọi thứ lấy từ khóa `yard` của file đường
## (data/roads/README.md); vạch kẻ nằm sẵn trong lưới mặt đường.
##
## Cọc không có va chạm: xe chạm thì nó đổ (`topple`), còn việc chạm có bị tính lỗi không là của bài tập (`crates/core/src/lesson`).
## Thêm vào cảnh TRƯỚC roadside.gd, để cây và nhà rải của roadside tránh ra.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")
const Kit := preload("res://world/town/kit.gd")
const Strip := preload("res://world/town/strip.gd")
const Trees := preload("res://world/town/trees.gd")
const Materials := preload("res://world/town/materials.gd")
const CarModel := preload("res://traffic/car_model.gd")
const S := Kit.Surface
const F := Kit.Finish

const SEED := 601
const CONE_HEIGHT := 0.7
const CONE_BASE := 0.18
const CONE_COLOR := Color(0.93, 0.27, 0.06)
## Cọc đổ: giây, góc nằm và quãng bị đẩy đi, m.
const FALL_SECONDS := 0.35
const FALL_ANGLE := deg_to_rad(82.0)
const PUSH := 0.35
const FENCE_WALL := 0.55
const FENCE_TOP := 1.9
const FENCE_POST := 3.0
const TREE_SPACING := 9.0
const TREE_NEAR := 60.0
const TREE_FAR := 500.0
const HOUSE_END := 400.0
## Dãy nhà: bề rộng vỉa hè, và con đường trước mặt nó ở ngoài hàng rào.
const WALK := 3.0
const LANE := 7.0

var path: RoadPath
var stream: Stream
## Ô đỗ theo mã: {transform, size}, xem `CarSmlRoads.yard`.
var stalls := {}
var cones: Array[Node3D] = []
## Thân va chạm của các xe đỗ.
var cars: Array[StaticBody3D] = []

var _data: Dictionary
var _stands: Array[Transform3D] = []
var _down := {}


static func wanted(road_path: RoadPath) -> bool:
	return not road_path.net.call("yard").is_empty()


func _init(road_path: RoadPath, loader: Stream) -> void:
	path = road_path
	stream = loader
	_data = path.net.call("yard")
	for s: Dictionary in _data.stalls:
		stalls[s.id] = s
	for b: Dictionary in _data.buildings:
		path.occupy(b.transform.origin, maxf(b.size.x, b.size.z))
	for row: PackedVector2Array in _data.houses:
		var n := ceili(row[0].distance_to(row[1]) / 8.0)
		for i in n + 1:
			var at := row[0].lerp(row[1], float(i) / n)
			path.occupy(Vector3(at.x, 0, at.y), 20.0)


func _ready() -> void:
	name = "Yard"
	_cones()
	_cars()
	_fences()
	for b: Dictionary in _data.buildings:
		_office(b)
	_trees()
	for row: PackedVector2Array in _data.houses:
		_houses(row)


## Cọc thứ `i` đổ theo hướng `push` trên mặt bằng.
func topple(i: int, push: Vector3) -> void:
	if _down.has(i):
		return
	var way := (push * Vector3(1, 0, 1)).normalized() if push.length() > 0.01 else Vector3.RIGHT
	var stand := _stands[i]
	# Lật quanh mép đế phía bị đẩy tới.
	var edge := way * CONE_BASE
	var tween := create_tween()
	_down[i] = tween
	tween.tween_method(func(t: float) -> void:
		var turn := Basis(Vector3.UP.cross(way), FALL_ANGLE * t * t)
		cones[i].transform = Transform3D(turn * stand.basis, stand.origin + way * PUSH * t + edge + turn * -edge), 0.0, 1.0, FALL_SECONDS)


## Dựng lại mọi cọc đã đổ.
func stand_up() -> void:
	for i: int in _down:
		_down[i].kill()
		cones[i].transform = _stands[i]
	_down.clear()


func is_down(i: int) -> bool:
	return _down.has(i)


func _cones() -> void:
	var k := Kit.new()
	k.block(Vector3(0, 0.02, 0), Vector3(0.36, 0.04, 0.36), S.PLAIN, Color(0.08, 0.08, 0.09))
	var radius := func(y: float) -> float: return lerpf(0.13, 0.025, (y - 0.04) / (CONE_HEIGHT - 0.04))
	for band: Array in [[0.04, 0.25, CONE_COLOR], [0.25, 0.37, Color.WHITE], [0.37, 0.48, CONE_COLOR], [0.48, 0.57, Color.WHITE], [0.57, CONE_HEIGHT, CONE_COLOR]]:
		k.lathe([[radius.call(band[0]), band[0]], [radius.call(band[1]), band[1]]], 14, Transform3D.IDENTITY, S.PLAIN, band[2])
	k.lathe([[0.025, CONE_HEIGHT - 0.001], [0.0, CONE_HEIGHT]], 14, Transform3D.IDENTITY, S.PLAIN, CONE_COLOR)
	var mesh := k.commit(Materials.surface())
	for at: Vector3 in _data.cones:
		_stands.append(Transform3D(Basis(), at))
		cones.append(Mat.mesh_node(self, mesh, _stands[-1]))


func _cars() -> void:
	var kinds := {}
	var core: Object = ClassDB.instantiate("CarSmlTraffic")
	var error: String = core.call("open", path.net)
	if error != "":
		push_error("Sân tập: " + error)
		return
	for kind: Dictionary in core.call("kinds"):
		kinds[kind.model] = kind
	for c: Dictionary in _data.cars:
		if not kinds.has(c.model):
			push_error("Sân tập: không có loại xe '%s'" % c.model)
			continue
		var root := Node3D.new()
		root.transform = c.transform
		add_child(root)
		var model := CarModel.new(kinds[c.model])
		root.add_child(model)
		model.show_at(0.0, 0.0)
		var body := Solids.body(self, [Solids.box(c.transform, Vector3(0, c.size.y / 2 + 0.1, 0), c.size - Vector3(0, 0.2, 0))], Layers.SOLID, "ParkedCar")
		cars.append(body)


func _fences() -> void:
	var k := Kit.new()
	var solids := []
	const WALL := Color(0.82, 0.79, 0.7)
	const STEEL := Color(0.16, 0.3, 0.42)
	for line: PackedVector3Array in _data.fences:
		for i in line.size() - 1:
			var a := line[i]
			var b := line[i + 1]
			var length := a.distance_to(b)
			var at := Transform3D(Basis(Vector3.UP, atan2(a.z - b.z, b.x - a.x)), a)
			k.frame = at
			k.box(Vector3(0, -0.3, -0.1), Vector3(length, FENCE_WALL, 0.1), S.PLASTER, WALL)
			k.box(Vector3(0, FENCE_WALL, -0.13), Vector3(length, FENCE_WALL + 0.06, 0.13), S.CONCRETE, WALL.darkened(0.1))
			var posts := ceili(length / FENCE_POST)
			for p in posts + 1:
				var x := length * p / posts
				k.box(Vector3(x - 0.14, -0.3, -0.14), Vector3(x + 0.14, FENCE_TOP + 0.12, 0.14), S.PLASTER, WALL)
				k.box(Vector3(x - 0.18, FENCE_TOP + 0.12, -0.18), Vector3(x + 0.18, FENCE_TOP + 0.2, 0.18), S.CONCRETE, WALL.darkened(0.15))
			for y: float in [FENCE_WALL + 0.2, FENCE_TOP - 0.15]:
				k.bar(Vector3(0, y, 0), Vector3(length, y, 0), 0.04, STEEL, F.GLOSS)
			var bars := int(length / 0.18)
			for n in bars:
				var x := length * (n + 0.5) / bars
				k.bar(Vector3(x, FENCE_WALL + 0.06, 0), Vector3(x, FENCE_TOP, 0), 0.022, STEEL, F.GLOSS)
			solids.append(Solids.box(at, Vector3(length / 2, FENCE_TOP / 2, 0), Vector3(length, FENCE_TOP, 0.28)))
	k.frame = Transform3D.IDENTITY
	Mat.mesh_node(self, k.commit(Materials.surface())).name = "Fence"
	Solids.body(self, solids, Layers.SOLID, "FenceBlocks")


## Nhà một tầng: hàng hiên có cột, cửa kính, mái tôn, chữ trên diềm. Mặt tiền nhìn về -Z của `transform`.
func _office(b: Dictionary) -> void:
	var k := Kit.new()
	var size: Vector3 = b.size
	const WALL := Color(0.93, 0.87, 0.68)
	const TRIM := Color(0.95, 0.94, 0.9)
	const GLASS := Color(0.2, 0.25, 0.27)
	const PORCH := 1.8
	# Kit nhìn từ đường vào thì z ra phía đường, nên quay lại nửa vòng.
	var at: Transform3D = b.transform * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	at.origin.y = path.field_level
	k.frame = at
	var w := size.x / 2
	var front := size.z / 2 - PORCH
	k.box(Vector3(-w - 0.4, 0, -size.z / 2 - 0.3), Vector3(w + 0.4, 0.4, size.z / 2 + 0.3), S.CONCRETE, Color(0.75, 0.73, 0.68))
	k.box(Vector3(-w, 0.4, -size.z / 2), Vector3(w, size.y - 0.7, front), S.PLASTER, WALL)
	k.box(Vector3(-w, 0.4, front), Vector3(w, 0.95, front + 0.03), S.TILE, Color(0.62, 0.36, 0.28))
	var bays := maxi(3, roundi(size.x / 3.4))
	for i in bays:
		var x := lerpf(-w, w, (i + 0.5) / bays)
		var is_door := i == bays / 2
		var half := 0.95 if is_door else 0.8
		var low := 0.42 if is_door else 1.3
		k.box(Vector3(x - half - 0.08, low - 0.08, front), Vector3(x + half + 0.08, 3.0, front + 0.06), S.PLAIN, TRIM, F.GLOSS)
		for side: float in [-1.0, 1.0]:
			var x0 := x + minf(0.0, side * half)
			k.box(Vector3(x0 + 0.04, low + 0.05, front + 0.06), Vector3(x0 + half - 0.04, 2.92, front + 0.075), S.PLAIN, GLASS, F.GLASS)
	for i in bays + 1:
		var x := lerpf(-w + 0.18, w - 0.18, float(i) / bays)
		k.box(Vector3(x - 0.16, 0.4, size.z / 2 - 0.4), Vector3(x + 0.16, size.y - 0.7, size.z / 2 - 0.08), S.PLASTER, TRIM)
	k.box(Vector3(-w - 0.35, size.y - 0.7, -size.z / 2 - 0.3), Vector3(w + 0.35, size.y, size.z / 2 + 0.25), S.PLASTER, TRIM)
	k.box(Vector3(-w - 0.45, size.y, -size.z / 2 - 0.4), Vector3(w + 0.45, size.y + 0.08, size.z / 2 + 0.35), S.TIN, Color(0.5, 0.22, 0.17), F.METAL)
	k.frame = Transform3D.IDENTITY
	Mat.mesh_node(self, k.commit(Materials.surface())).name = "Office"
	Solids.body(self, [Solids.box(at, Vector3(0, size.y / 2, 0), size)], Layers.SOLID, "OfficeBlock")
	var sign_ := Label3D.new()
	sign_.text = b.text
	sign_.font = load("res://tex/font.ttf")
	sign_.font_size = 120
	sign_.pixel_size = 0.0042
	sign_.outline_size = 0
	sign_.shaded = true
	sign_.modulate = Color(0.62, 0.1, 0.08)
	sign_.transform = at * Transform3D(Basis(), Vector3(0, size.y - 0.35, size.z / 2 + 0.27))
	add_child(sign_)


## Cây dọc phía ngoài hàng rào dài nhất, trừ phía đã có dãy nhà và trước nhà điều hành.
func _trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var places := {}
	for line: PackedVector3Array in _data.fences:
		for i in line.size() - 1:
			var ahead := line[i + 1] - line[i]
			var out := ahead.normalized().cross(Vector3.UP)
			# Mặt sân nằm về phía gốc tọa độ, nên phía ngoài là phía kia.
			if out.dot(line[i] + ahead / 2) < 0.0:
				out = -out
			var s := TREE_SPACING / 2
			while s < ahead.length():
				var at := line[i] + ahead.normalized() * s + out * rng.randf_range(2.2, 3.4)
				s += TREE_SPACING * rng.randf_range(0.85, 1.2)
				if not path.is_clear(at, 0.4):
					continue
				at.y = path.field_level
				places.get_or_add(rng.randi() % Trees.KINDS, []).append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU) * rng.randf_range(0.75, 1.0), at))
	for kind: int in places:
		var meshes := Trees.get_meshes(kind)
		var near := Mat.many(self, meshes[0], places[kind])
		near.layers = Layers.DETAIL
		Lod.give(near, TREE_NEAR, Lod.NEAR)
		var mirror := Mat.many(self, meshes[1], places[kind])
		mirror.layers = Layers.MIRROR_ONLY
		mirror.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.give(mirror, TREE_NEAR, Lod.NEAR)
		Lod.give(Mat.many(self, meshes[1], places[kind]), TREE_FAR, Lod.FAR, TREE_NEAR)


## Dãy nhà phố nhìn vào sân, và con đường trước mặt nó.
func _houses(row: PackedVector2Array) -> void:
	var y := path.field_level + 0.02
	var from := Vector3(row[0].x, y, row[0].y)
	var to := Vector3(row[1].x, y, row[1].y)
	var ahead := (to - from).normalized()
	# Nhà đứng ở phía xa sân.
	var side := Strip.LEFT if ahead.cross(Vector3.UP).dot(from) < 0.0 else Strip.RIGHT
	var inward := -ahead.cross(Vector3.UP) * side
	var road := Mat.box(Vector3(LANE, 0.02, from.distance_to(to) + 60.0), Mat.pbr("clean_asphalt", Vector3.ONE * 0.2, Color(0.75, 0.75, 0.75)))
	Mat.mesh_node(self, road, Transform3D(Basis.looking_at(ahead), (from + to) / 2 + inward * LANE / 2 - Vector3.UP * 0.01))
	Strip.warm_up()
	var strip := Strip.create(from, to, side, SEED, "ven_do", {"sidewalk": WALK, "view_end": HOUSE_END, "bikes": false})
	strip.name = "Strip"
	strip.streamed = true
	strip.plan()
	add_child(strip)
	stream.add(strip.pieces())
