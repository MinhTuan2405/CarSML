extends Node3D
## Cảnh hai bên: biển, giá long môn, cột đèn, cọc tiêu, cột km, cây, nhà, đồng ruộng, núi. Cột và thân cây gần
## đường chặn cả xe lẫn camera sau xe; mặt biển, xà ngang chỉ chắn camera. Cọc tiêu, cột km, cây và nhà ở xa thì không va chạm. Vị trí sinh từ RoadPath và một hạt giống
## cố định lúc vào cảnh, nên lần nào cũng giống nhau. Node và hình va chạm thì do bộ tải (`stream`) dựng quanh xe theo từng cụm, không có
## bộ tải thì dựng hết ngay.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")

const SEED := 11
const LAMP_SPACING := 40.0
const LAMP_RADIUS := 0.13
const TRUNK_RADIUS := 0.17
const TRUNK_HEIGHT := 4.4
const TREE_CHUNK := 100.0
const TREE_KINDS := 4
## Quá tầm này thì cây chuyển sang lưới ít tam giác.
const TREE_NEAR := 150.0
const TREE_FAR := 900.0
## Cây ở xa đường gộp theo khu dài chừng này cho đỡ lệnh vẽ. Khu dài hơn khúc nên tâm lệch thêm tối đa TREE_AREA / 4.
const TREE_AREA := 400.0
const LAMP_FAR := 1200.0
const LAMP_HEAD_FAR := 600.0
const SMALL_POST_FAR := 500.0
const HOUSE_FAR := 1200.0
const WINDOW_FAR := 500.0
const SIGN_FAR := 1000.0
const KM_FAR := 250.0
const BARK := Color(0.25, 0.19, 0.14)
## Nửa trái của ảnh lá là cụm lá, giữa nửa phải là ô trắng đục cho thân cây.
const LEAF_SHARE := 0.5
const BARK_UV := Vector2(0.75, 0.5)

var path: RoadPath
var stream: Stream
var _pieces := []
var _rng := RandomNumberGenerator.new()
var _font: Font = load("res://tex/font.ttf")
var _steel := Mat.flat(Color(0.5, 0.52, 0.54), 0.45, 0.6)
var _green := Mat.flat(Color(0.01, 0.23, 0.12), 0.45)
var _white := Mat.flat(Color(0.86, 0.86, 0.83))


func _init(road_path: RoadPath, loader: Stream = null) -> void:
	path = road_path
	stream = loader


func _ready() -> void:
	_rng.seed = SEED
	_lamps()
	for g: Dictionary in path.data.gantries:
		_piece("Gantry", [path.upright(g.at, 0)], SIGN_FAR, _gantry.bind(g.at, g.text, g.get("arrow", false)), Lod.FIXED)
	for b: Dictionary in path.data.boards:
		_piece("Board", [path.upright(b.at, 0)], SIGN_FAR, _board.bind(b.at, b.text), Lod.FIXED)
	if path.data.start_pose == null:
		_ground_line(path.start)
		_ground_line(path.finish)
	_small_posts()
	_fields()
	_trees()
	_houses()
	_mountains()
	if stream:
		stream.add(_pieces)
	else:
		Stream.build_all(_pieces)
	_pieces = []


## Một cụm cho bộ tải: `build` chạy ở luồng chính, nhận node chứa và danh sách hình va chạm để thêm vào.
func _piece(label: String, places: Array, end: float, build: Callable, kind := Lod.FAR) -> void:
	var p := Stream.Piece.new()
	p.label = "%s_%d" % [label, _pieces.size()]
	p.parent = self
	p.area = Mat.area_of(places)
	p.end = end
	p.kind = kind
	p.make = func(_none: Variant) -> Array:
		return [func(root: Node3D) -> void:
			var solids := []
			build.call(root, solids)
			Solids.roadside(root, solids)]
	_pieces.append(p)


## Như `_part`, thêm hình va chạm; `high` là phần trên cao, xe không với tới.
func _solid_part(root: Node3D, solids: Array, size: Vector3, at: Vector3, material: Material, high := false) -> void:
	_part(root, size, at, material)
	solids.append([size, root.transform.translated_local(at)] + ([Solids.HIGH] if high else []))


func _lamps() -> void:
	# Cột và hai cần là một lưới, để mỗi cụm đèn chỉ còn hai lệnh vẽ.
	var st := SurfaceTool.new()
	st.append_from(Mat.cylinder(LAMP_RADIUS, 0.07, 10.0, null, 10), 0, Transform3D(Basis(), Vector3(0, 5, 0)))
	for d: float in [-1.0, 1.0]:
		st.append_from(Mat.cylinder(0.05, 0.045, 2.6, null), 0, Transform3D(Basis(Vector3.BACK, d * -1.25), Vector3(d * 1.2, 10.25, 0)))
	st.set_material(_steel)
	var pole := st.commit()
	var head := Mat.box(Vector3(0.75, 0.09, 0.26), Mat.flat(Color(0.3, 0.32, 0.34)))
	var s := LAMP_SPACING / 2
	while s < path.length:
		var poles := []
		var heads := []
		for i in 5:
			var at := path.upright(minf(s, path.length), path.median_center(s))
			# Cột đứng giữa dải phân cách; tuyến qua phố hay đường dẫn thì chỗ không có dải phân cách bỏ trống.
			if not path.has_barrier(s):
				s += LAMP_SPACING
				continue
			poles.append(at)
			for d: float in [-1.0, 1.0]:
				heads.append(at.translated_local(Vector3(d * 2.5, 10.6, 0)))
			s += LAMP_SPACING
		if poles.is_empty():
			continue
		_piece("Lamps", poles, LAMP_FAR, func(root: Node3D, solids: Array) -> void:
			Lod.give(Mat.many(root, pole, poles), LAMP_FAR)
			Lod.give(Mat.many(root, head, heads), LAMP_HEAD_FAR)
			for at: Transform3D in poles:
				solids.append(Solids.pole(LAMP_RADIUS, 10.0, at)))


## Giá long môn vắt qua chiều đi của người chơi, biển xanh ở giữa.
func _gantry(parent: Node3D, solids: Array, s: float, text: String, arrow: bool) -> void:
	var root := Node3D.new()
	root.transform = path.upright(s, 0)
	parent.add_child(root)
	var right := path.edge_at(s, 1.0) + 1.0
	for x: float in [0.0, right]:
		_solid_part(root, solids, Vector3(0.3, 7.6, 0.3), Vector3(x, 3.8, 0), _steel)
	for y: float in [6.3, 7.4]:
		_solid_part(root, solids, Vector3(right, 0.16, 0.16), Vector3(right / 2, y, 0), _steel, true)
	var braces := []
	for i in int(right):
		braces.append(Transform3D(Basis(Vector3.BACK, 0.75 * (1 if i % 2 else -1)), Vector3(0.6 + i, 6.85, 0)))
	Mat.many(root, Mat.box(Vector3(0.07, 1.45, 0.07), _steel), braces)
	var arrow_room := 1.2 if arrow else 0.0
	var width := maxf(5.0, 1.6 + _text_width(text, 0.99) + arrow_room)
	var at := Vector3(path.lane_x(s, 1) + path.lane_width / 2, 6.9, 0.25)
	_sign(root, solids, at, Vector2(width, 2.3), text, 0.99, -arrow_room / 2)
	if arrow:
		# Mũi tên đi thẳng là lưới, vì phông chữ của game không có ký tự mũi tên.
		var tip := at + Vector3(width / 2 - 1.1, 0, 0.045)
		_part(root, Vector3(0.15, 0.65, 0.02), tip + Vector3.DOWN * 0.2, _white)
		var head := PrismMesh.new()
		head.size = Vector3(0.6, 0.45, 0.02)
		head.material = _white
		Mat.mesh_node(root, head, Transform3D(Basis(), tip + Vector3.UP * 0.32))


## Biển đứng cạnh hộ lan bên phải.
func _board(parent: Node3D, solids: Array, s: float, text: String) -> void:
	var root := Node3D.new()
	root.transform = path.upright(s, path.walk_at(s, 1.0) + 1.8)
	parent.add_child(root)
	var size := Vector2(0.8 + _text_width(text, 0.6), 1.3)
	for x: float in [-size.x * 0.32, size.x * 0.32]:
		_solid_part(root, solids, Vector3(0.12, 3.9, 0.12), Vector3(x, 1.45, 0), _steel)
	_sign(root, solids, Vector3(0, 2.9, 0.1), size, text, 0.6)


func _sign(root: Node3D, solids: Array, at: Vector3, size: Vector2, text: String, letter: float, text_x := 0.0) -> void:
	_solid_part(root, solids, Vector3(size.x, size.y, 0.06), at, _green, true)
	var w := size - Vector2.ONE * 0.16
	for d: float in [-1.0, 1.0]:
		_part(root, Vector3(w.x, 0.05, 0.02), at + Vector3(0, d * w.y / 2, 0.035), _white)
		_part(root, Vector3(0.05, w.y + 0.05, 0.02), at + Vector3(d * w.x / 2, 0, 0.035), _white)
	var l := Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = 160
	l.pixel_size = letter / 160.0
	l.outline_size = 0
	l.shaded = true
	l.modulate = Color(0.95, 0.95, 0.95)
	l.position = at + Vector3(text_x, 0, 0.04)
	root.add_child(l)


func _text_width(text: String, letter: float) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 160).x * letter / 160.0


func _part(root: Node3D, size: Vector3, at: Vector3, material: Material) -> void:
	Mat.mesh_node(root, Mat.box(size, material), Transform3D(Basis(), at))


## Vạch ngang chiều đi của người chơi ở điểm đầu và điểm cuối.
func _ground_line(s: float) -> void:
	var from := path.lane_x(s, 1) - path.lane_width / 2 + 0.1
	var to := path.lane_x(s, path.lanes) + path.lane_width / 2 - 0.1
	var i := Mat.mesh_node(self, Mat.box(Vector3(to - from, 0.02, 0.6), _white), path.frame(s).translated_local(Vector3((from + to) / 2, 0.003, 0)))
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Cọc tiêu phản quang ở lề mỗi 50 m và cột kilomet.
func _small_posts() -> void:
	var post := Mat.box(Vector3(0.12, 1.0, 0.12), _white)
	var band := Mat.box(Vector3(0.13, 0.14, 0.13), Mat.flat(Color(0.8, 0.06, 0.04), 0.4))
	var s := 25.0
	while s < path.length:
		var posts := []
		var bands := []
		while posts.size() < 16 and s < path.length:
			for d: float in [-1.0, 1.0]:
				var x := d * (path.edge_at(s, d) + 0.35)
				if path.has_rail(s, d) and path.is_clear(path.at(s, x), 0.1):
					posts.append(path.upright(s, x, 0.4))
					bands.append(path.upright(s, x, 0.78))
			s += 50.0
		if posts.is_empty():
			continue
		_piece("SmallPosts", posts, SMALL_POST_FAR, func(root: Node3D, _solids: Array) -> void:
			Lod.give(Mat.many(root, post, posts), SMALL_POST_FAR)
			Lod.give(Mat.many(root, band, bands), SMALL_POST_FAR))
	var km := int(path.data.first_km)
	s = path.start
	while s < path.length:
		if not path.has_rail(s, 1.0):
			# Trong phố và đường làng không có cột kilomet của cao tốc.
			km += 1
			s += 1000.0
			continue
		var place := path.upright(s, path.walk_at(s, 1.0) + 0.9)
		_piece("Km", [place], KM_FAR, _km_stone.bind(place, km))
		km += 1
		s += 1000.0


func _km_stone(parent: Node3D, _solids: Array, place: Transform3D, km: int) -> void:
	var root := Node3D.new()
	root.transform = place
	parent.add_child(root)
	_part(root, Vector3(0.55, 0.75, 0.2), Vector3(0, 0.3, 0), _white)
	_part(root, Vector3(0.55, 0.28, 0.2), Vector3(0, 0.81, 0), Mat.flat(Color(0.75, 0.06, 0.05), 0.5))
	var l := Label3D.new()
	l.text = "KM\n%d" % km
	l.font = _font
	l.font_size = 60
	l.pixel_size = 0.0038
	l.outline_size = 0
	l.shaded = true
	l.modulate = Color(0.08, 0.08, 0.08)
	l.position = Vector3(0, 0.3, 0.105)
	root.add_child(l)


func _fields() -> void:
	const SIZE := 9000.0
	var rice := Mat.pbr("aerial_grass_rock", Vector3(0.09, 0.02, 1) * SIZE, Color(0.55, 0.95, 0.2), false)
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE, SIZE)
	plane.material = rice
	var i := Mat.mesh_node(self, plane, Transform3D(Basis(), path.at(path.length / 2, 0) * Vector3(1, 0, 1) + Vector3.UP * path.field_level))
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _trees() -> void:
	var leaves := _leaf_material()
	var bark := Mat.flat(BARK, 0.95)
	var areas := {}
	var near := []
	var far := []
	for k in TREE_KINDS:
		var pair := _tree_meshes(leaves, bark)
		near.append(pair[0])
		far.append(pair[1])
	var s := 0.0
	while s < path.length:
		# Mỗi khúc chỉ dùng hai trong bốn dáng cây để bớt lệnh vẽ.
		for k: int in [0, 1]:
			var kind := (int(s / TREE_CHUNK) + k * 2) % TREE_KINDS
			var close := []
			var distant := []
			for i in 16:
				var d := 1.0 if _rng.randf() < 0.5 else -1.0
				_add_tree(close, _tree_at(s, d * (path.edge_at(s, d) + path.toe(s) + _rng.randf_range(1.5, 11.0))))
			for i in 28:
				var d := 1.0 if _rng.randf() < 0.5 else -1.0
				_add_tree(distant, _tree_at(s, d * _rng.randf_range(90, 330)))
			var area := Vector2i(int(s / TREE_AREA), kind)
			areas.get_or_add(area, []).append_array(distant)
			if close.is_empty():
				continue
			_piece("Trees", close, TREE_FAR, _show_trees.bind(near[kind], far[kind], close))
		s += TREE_CHUNK
	for area: Vector2i in areas:
		if areas[area].is_empty():
			continue
		var places: Array = areas[area]
		_shuffle(places)
		_piece("FarTrees", places, TREE_FAR + TREE_AREA / 4, func(root: Node3D, _solids: Array) -> void:
			var node := Mat.many(root, far[area.y], places)
			Lod.give(node, TREE_FAR + TREE_AREA / 4)
			Lod.thin(node))


## Cây gần đường: có thân chắn camera nên mức đồ họa nào cũng vẽ đủ cây, chỉ đổi sang bản nhẹ sớm hơn.
func _show_trees(root: Node3D, solids: Array, near: Mesh, far: Mesh, places: Array) -> void:
	var high := Mat.many(root, near, places)
	high.layers = Layers.DETAIL
	high.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Lod.give(high, TREE_NEAR, Lod.NEAR)
	# Bóng của cây gần, và cây gần trong gương, dùng lưới thưa.
	var shade := Mat.many(root, far, places)
	shade.layers = Layers.DETAIL
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	Lod.give(shade, TREE_NEAR, Lod.NEAR)
	var in_mirror := Mat.many(root, far, places)
	in_mirror.layers = Layers.MIRROR_ONLY
	Lod.give(in_mirror, TREE_NEAR, Lod.NEAR)
	Lod.give(Mat.many(root, far, places), TREE_FAR, Lod.FAR, TREE_NEAR)
	for at: Transform3D in places:
		var scale := at.basis.get_scale().y
		solids.append(Solids.pole(TRUNK_RADIUS * scale, TRUNK_HEIGHT * scale, at))


## Xếp lẫn, để mức thấp bỏ bớt phần cuối (Lod.thin) thì cả khu thưa đều. Số ngẫu nhiên riêng, không làm các vật sau đổi chỗ.
static func _shuffle(places: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + places.size()
	for i in range(places.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var was: Transform3D = places[i]
		places[i] = places[j]
		places[j] = was


## Cây rơi vào đường khác của mạng thì bỏ. Số ngẫu nhiên đã lấy rồi nên các cây sau không đổi chỗ.
func _add_tree(list: Array, at: Transform3D) -> void:
	if path.is_clear(at.origin, 3.0):
		list.append(at)


func _tree_at(s: float, x: float) -> Transform3D:
	var at := s + _rng.randf() * TREE_CHUNK
	var scale := _rng.randf_range(0.7, 1.4)
	return Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * scale), path.at(at, x) * Vector3(1, 0, 1) + Vector3.UP * (path.ground(at, x) - 0.1))


## Một dáng cây ở hai mức chi tiết: cùng các cụm lá, mức xa ít phiến lá hơn và phiến to hơn.
## Mức xa gộp thân vào lưới lá (thân lấy màu từ ô trắng của ảnh lá) để mỗi cụm cây chỉ tốn một lệnh vẽ.
func _tree_meshes(leaves: Material, bark: Material) -> Array:
	var clumps := []
	for b in 9:
		clumps.append([Vector3(_rng.randf_range(-1.6, 1.6), _rng.randf_range(3.0, 5.8), _rng.randf_range(-1.6, 1.6)), _rng.randf_range(0.9, 1.5)])
	var out := []
	for level: Array in [[80, 0.36, 8, false], [16, 0.75, 4, true]]:
		var half: float = level[1]
		var mesh := ArrayMesh.new()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for c: Array in clumps:
			for k in level[0]:
				var d := Vector3(_rng.randfn(), _rng.randfn() * 0.8, _rng.randfn()).normalized()
				var p: Vector3 = c[0] + d * c[1] * _rng.randf_range(0.5, 1.0)
				var u := d.cross(_random_vector()).normalized() * half
				var w := u.cross(_random_vector()).normalized() * half
				# Mặt trước của phiến lá luôn quay ra ngoài tán: Godot lật pháp tuyến ở mặt sau, làm lá tối thui.
				if u.cross(w).dot(d) > 0.0:
					w = -w
				# Pháp tuyến tỏa từ tâm tán nên cả tán sáng tối như một khối.
				var n := (d + (p - Vector3(0, 4.2, 0)) * 0.35 + Vector3.UP * 0.5).normalized()
				# Lá nằm sâu trong tán tối hơn lá ngoài rìa.
				var depth := clampf((p - Vector3(0, 4.4, 0)).length() / 2.8, 0, 1)
				st.set_color(Color.WHITE * lerpf(0.4, 1.0, depth * depth))
				for q: Array in [[-1, -1], [1, -1], [1, 1], [-1, -1], [1, 1], [-1, 1]]:
					st.set_normal(n)
					st.set_uv(Vector2((q[0] + 1) * LEAF_SHARE, q[1] + 1) / 2.0)
					st.add_vertex(p + u * q[0] + w * q[1])
		var trunk := Mat.cylinder(TRUNK_RADIUS, 0.08, TRUNK_HEIGHT, null, level[2])
		if level[3]:
			_add_trunk(st, trunk)
			st.commit(mesh)
			mesh.surface_set_material(0, leaves)
			out.append(mesh)
			continue
		st.commit(mesh)
		mesh.surface_set_material(0, leaves)
		st.clear()
		st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, 2.2, 0)))
		st.commit(mesh)
		mesh.surface_set_material(1, bark)
		out.append(mesh)
	return out


func _add_trunk(st: SurfaceTool, trunk: Mesh) -> void:
	var a := trunk.surface_get_arrays(0)
	# Màu đỉnh là màu tuyến tính, khác albedo_color.
	st.set_color(BARK.srgb_to_linear())
	st.set_uv(BARK_UV)
	for i: int in a[Mesh.ARRAY_INDEX]:
		st.set_normal(a[Mesh.ARRAY_NORMAL][i])
		st.add_vertex(a[Mesh.ARRAY_VERTEX][i] + Vector3(0, 2.2, 0))


func _random_vector() -> Vector3:
	return Vector3(_rng.randf(), _rng.randf(), _rng.randf()) - Vector3.ONE * 0.5


## Ảnh cụm lá vẽ bằng code, nền trong suốt.
func _leaf_material() -> StandardMaterial3D:
	const SIZE := 256
	var im := Image.create(SIZE * 2, SIZE, false, Image.FORMAT_RGBA8)
	im.fill(Color(0.2, 0.3, 0.08, 0))
	im.fill_rect(Rect2i(SIZE * 3 / 2 - 8, SIZE / 2 - 8, 16, 16), Color.WHITE)
	for i in 330:
		var c := Vector2(SIZE, SIZE) / 2 + Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * 118
		var turn := _rng.randf() * TAU
		var color := Color.from_hsv(_rng.randf_range(0.2, 0.3), _rng.randf_range(0.45, 0.7), _rng.randf_range(0.2, 0.5))
		for y in range(-11, 12):
			for x in range(-11, 12):
				var q := Vector2(x, y).rotated(turn)
				if q.x * q.x / 110.0 + q.y * q.y / 14.0 < 1.0:
					im.set_pixel(clampi(int(c.x) + x, 0, SIZE - 1), clampi(int(c.y) + y, 0, SIZE - 1), color.lightened(clampf(q.y * 0.05, 0, 1)))
	im.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(im)
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	m.backlight_enabled = true
	m.backlight = Color(0.16, 0.22, 0.06)
	return m


## Xóm nhà rải xa đường: nhà ống mái bằng và nhà mái ngói, khác nhau về cỡ, màu, số tầng.
func _houses() -> void:
	var wall := StandardMaterial3D.new()
	wall.vertex_color_use_as_albedo = true
	wall.roughness = 0.9
	var roof := wall.duplicate()
	var unit := Mat.box(Vector3.ONE, wall)
	var prism := PrismMesh.new()
	prism.size = Vector3.ONE
	prism.material = roof
	var dark := Mat.box(Vector3.ONE, Mat.flat(Color(0.12, 0.15, 0.18), 0.25))
	const WALLS := [Color(0.93, 0.88, 0.74), Color(0.86, 0.9, 0.9), Color(0.95, 0.93, 0.88), Color(0.78, 0.86, 0.74), Color(0.93, 0.79, 0.62), Color(0.7, 0.8, 0.88)]
	const ROOFS := [Color(0.55, 0.2, 0.13), Color(0.62, 0.27, 0.17), Color(0.42, 0.17, 0.14), Color(0.35, 0.4, 0.45)]
	var s := 60.0
	while s < path.length:
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var center := _rng.randf_range(110, 260)
		var walls := []
		var wall_colors := []
		var roofs := []
		var roof_colors := []
		var windows := []
		for i in _rng.randi_range(4, 10):
			var tube := _rng.randf() < 0.55
			var floors := _rng.randi_range(2, 3) if tube else 1
			var w := _rng.randf_range(4.5, 6.0) if tube else _rng.randf_range(8, 11)
			var deep := _rng.randf_range(10, 15) if tube else _rng.randf_range(6, 8)
			var h := floors * 3.4
			var at := path.upright(clampf(s + _rng.randf_range(-60, 60), 0, path.length), side * (center + _rng.randf_range(-35, 35)))
			var turn := side * -PI / 2 + _rng.randf_range(-0.3, 0.3)
			var color: Color = WALLS[_rng.randi() % WALLS.size()]
			var roof_color: Color = Color.WHITE if tube else ROOFS[_rng.randi() % ROOFS.size()]
			if not path.is_clear(at.origin, deep / 2 + 6.0):
				continue
			at.origin.y = path.field_level
			at = at.rotated_local(Vector3.UP, turn)
			walls.append(at * Transform3D(Basis.from_scale(Vector3(w, h, deep)), Vector3(0, h / 2, 0)))
			wall_colors.append(color)
			if tube:
				# Tum trên mái.
				walls.append(at * Transform3D(Basis.from_scale(Vector3(w * 0.6, 2.4, 3.5)), Vector3(0, h + 1.2, -deep * 0.2)))
				wall_colors.append(wall_colors[-1])
			else:
				roofs.append(at * Transform3D(Basis(Vector3.UP, PI / 2) * Basis.from_scale(Vector3(deep + 1.2, 2.4, w + 0.8)), Vector3(0, h + 1.2, 0)))
				roof_colors.append(roof_color)
			for f in floors:
				for x: float in [-0.25, 0.25]:
					windows.append(at * Transform3D(Basis.from_scale(Vector3(w * 0.28, 1.6, 0.1)), Vector3(x * w, f * 3.4 + 1.7, deep / 2)))
					windows.append(at * Transform3D(Basis.from_scale(Vector3(w + 0.1, 1.5, deep * 0.12)), Vector3(0, f * 3.4 + 1.8, x * deep)))
		s += _rng.randf_range(90, 170)
		if walls.is_empty():
			continue
		_piece("Houses", walls, HOUSE_FAR, func(root: Node3D, _solids: Array) -> void:
			Lod.give(Mat.many(root, unit, walls, wall_colors), HOUSE_FAR)
			if not roofs.is_empty():
				Lod.give(Mat.many(root, prism, roofs, roof_colors), HOUSE_FAR)
			var n := Mat.many(root, dark, windows)
			n.layers = Layers.DETAIL
			Lod.give(n, WINDOW_FAR))


## Núi đá vôi ở chân trời, hai bên và cuối tuyến.
func _mountains() -> void:
	var rock := Mat.pbr("aerial_grass_rock", Vector3.ONE * 0.012, Color(0.3, 0.45, 0.28))
	# Gộp núi theo khu để đỡ lượt vẽ; mỗi khu vẫn đủ nhỏ để bỏ qua khi khuất sau lưng.
	const AREA := 900.0
	var areas := {}
	for i in 190:
		var s := _rng.randf_range(-300, path.length + 300)
		var x := (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(430, 1050)
		if i % 5 == 0:
			s = path.length + _rng.randf_range(200, 1000)
			x *= _rng.randf_range(0.0, 1.0)
		var h := _rng.randf_range(50, 130)
		var w := h * _rng.randf_range(0.8, 1.5)
		var offset := Vector3(i * 91, 0, i * 37)
		var end := path.frame(clampf(s, 0, path.length))
		var at := end * Vector3(x, 0, clampf(s, 0, path.length) - s)
		at.y = path.field_level
		if not path.is_clear(at, w + 150.0):
			continue
		var area := Vector2i(floori(at.x / AREA), floori(at.z / AREA))
		areas.get_or_add(area, []).append([at, h, w, offset])
	for area: Vector2i in areas:
		var hills: Array = areas[area]
		var p := Stream.Piece.new()
		p.label = "Mountains_%d_%d" % [area.x, area.y]
		p.parent = self
		p.area = Mat.area_of(hills.map(func(m: Array) -> Transform3D: return Transform3D(Basis(), m[0]))).grow(150.0)
		p.early = true
		p.make = func(_none: Variant) -> Array:
			var mesh := _hills(hills)
			return [func(root: Node3D) -> void:
				var m := Mat.mesh_node(root, mesh)
				m.material_override = rock
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF]
		_pieces.append(p)


## Lưới của các quả núi [chỗ đặt, cao, nửa rộng, chỗ lấy nhiễu]; chạy ở luồng phụ.
static func _hills(list: Array) -> ArrayMesh:
	const GRID := 20
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 0.011
	noise.fractal_octaves = 4
	# Một SurfaceTool cho mọi quả: `append_from` đọc lại lưới từ máy chủ hình ảnh, ở luồng phụ là đợi luồng chính, và có thể đợi mãi.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in list.size():
		var m: Array = list[n]
		var h: float = m[1]
		var w: float = m[2]
		var at: Vector3 = m[0]
		var offset: Vector3 = m[3]
		for z in GRID + 1:
			for c in GRID + 1:
				var u := Vector2(c, z) / GRID * 2.0 - Vector2.ONE
				var p := Vector3(u.x * w, 0, u.y * w)
				var dome := clampf(1.0 - pow(u.length(), 3.0), 0, 1)
				p.y = h * dome * (0.78 + 0.45 * noise.get_noise_3dv(p * 1.6 + offset)) - 3.0
				st.add_vertex(p + at)
		for z in GRID:
			for c in GRID:
				var o := n * (GRID + 1) * (GRID + 1) + z * (GRID + 1) + c
				for k: int in [o, o + 1, o + GRID + 1, o + 1, o + GRID + 2, o + GRID + 1]:
					st.add_index(k)
	st.generate_normals()
	return st.commit()
