extends Node3D
## Mặt đường, taluy, dải phân cách, hộ lan, vạch kẻ và va chạm của chúng, dựng từ RoadPath.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")

## Chiều dài một đoạn lưới. Dài hơn thì ít lệnh vẽ hơn nhưng vẽ thừa nhiều hơn phần khuất.
const CHUNK := 400.0
## Cột hộ lan tắt theo tầm nhìn nên chia ngắn hơn.
const POST_CHUNK := 200.0
const STEP := 4.0
const POST_SPACING := 4.0
## Vạch đứt: dài 6 m, nhịp 15 m.
const DASH := 6.0
const DASH_PERIOD := 15.0
const LINE_WIDTH := 0.2
const RAIL_TOP := 0.8
## Mặt cắt tôn sóng hai gân: [nhô về phía xe, độ cao].
const W_BEAM := [[0.0, 0.46], [0.02, 0.49], [0.075, 0.51], [0.085, 0.55], [0.02, 0.6], [0.0, 0.62], [0.02, 0.64], [0.085, 0.69], [0.075, 0.73], [0.02, 0.76], [0.0, 0.79]]

var path: RoadPath


func _init(road_path: RoadPath) -> void:
	path = road_path


func _ready() -> void:
	var p := path
	var asphalt := Mat.pbr("clean_asphalt", Vector3.ONE * 0.28, Color(0.62, 0.62, 0.65), false)
	var grass := Mat.pbr("aerial_grass_rock", Vector3.ONE * 0.06, Color(0.5, 0.68, 0.28))
	var concrete := Mat.flat(Color(0.42, 0.42, 0.4), 0.95)
	var white := Mat.flat(Color(0.86, 0.86, 0.83))
	var steel := Mat.flat(Color(0.62, 0.64, 0.66), 0.42, 0.55)
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shade := Mat.flat(Color.BLACK)
	shade.cull_mode = BaseMaterial3D.CULL_DISABLED
	var post := Mat.box(Vector3(0.1, 0.95, 0.12), steel)

	var strips := [
		[asphalt, [[-p.edge, 0.0], [p.edge, 0.0]], true],
		[concrete, _median_profile(), true],
	]
	var lines := []
	for side: float in [-1.0, 1.0]:
		for x: float in [p.inner_line, p.outer_line]:
			lines.append([[side * x - LINE_WIDTH / 2, 0.012], [side * x + LINE_WIDTH / 2, 0.012]])
	var s := 0.0
	while s < p.length - 1.0:
		var end := minf(s + CHUNK, p.length)
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for profile: Array in lines:
			_ribbon(tool, profile, s, end)
		_dashes(tool, s, end)
		_commit(tool, white, false)
		for strip: Array in strips:
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			_ribbon(tool, strip[1], s, end)
			_commit(tool, strip[0], strip[2])
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for side: float in [-1.0, 1.0]:
			_verge(tool, side, s, end)
		_commit(tool, grass, false)
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for r: Array in _rails():
			var profile := []
			for q: Array in W_BEAM:
				profile.append([r[0] - r[1] * q[0], q[1]])
			_ribbon(tool, profile, s, end)
		_commit(tool, steel, false)
		# Tôn sóng tự đổ bóng lên gân của nó thì mép bóng răng cưa. Bóng do một dải phẳng nằm sau lưng tôn đổ thay.
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for r: Array in _rails():
			_ribbon(tool, [[r[0] + r[1] * 0.03, 0.5], [r[0] + r[1] * 0.03, 0.75]], s, end)
		_commit(tool, shade, true, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		s = end
	_posts(post)
	_collision()


func _posts(post: Mesh) -> void:
	var s := 0.0
	while s < path.length - 1.0:
		var end := minf(s + POST_CHUNK, path.length)
		var posts := []
		for r: Array in _rails():
			var at := s
			while at < end - 0.1:
				posts.append(path.upright(at, r[0] + r[1] * 0.06, RAIL_TOP - 0.03 - 0.475))
				at += POST_SPACING
		Mat.many(self, post, posts).visibility_range_end = 260.0
		s = end


## Bốn hàng hộ lan: [vị trí ngang của mặt tôn, chiều từ làn xe ra lan can].
func _rails() -> Array:
	var m := path.median_face - RoadPath.RAIL_BULGE
	return [[-path.rail, -1.0], [-m, 1.0], [m, -1.0], [path.rail, 1.0]]


func _median_profile() -> Array:
	var w := path.median - 0.12
	return [[-w, 0.0], [-w, 0.22], [-w + 0.06, 0.26], [w - 0.06, 0.26], [w, 0.22], [w, 0.0]]


## Kéo mặt cắt `profile` (các điểm [x, y] từ trái sang phải) dọc đường.
func _ribbon(tool: SurfaceTool, profile: Array, from: float, to: float) -> void:
	var n := maxi(1, int(ceil((to - from) / STEP - 0.001)))
	var frames: Array[Transform3D] = []
	for i in n + 1:
		frames.append(path.frame(lerpf(from, to, float(i) / n)))
	# Pháp tuyến trong mặt cắt, lấy trung bình hai cạnh kề để gân tôn trông tròn.
	var normals := []
	for j in profile.size():
		var a: Array = profile[maxi(j - 1, 0)]
		var b: Array = profile[mini(j + 1, profile.size() - 1)]
		normals.append(Vector3(a[1] - b[1], b[0] - a[0], 0).normalized())
	for i in n:
		for j in profile.size() - 1:
			for q: Array in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var v: Array = profile[j + q[1]]
				# UV theo mét, chạy dọc theo đường.
				tool.set_uv(Vector2(v[0], lerpf(from, to, float(i + q[0]) / n)))
				tool.set_tangent(Plane(frames[i + q[0]].basis.x, 1.0))
				tool.set_normal(frames[i + q[0]].basis * normals[j + q[1]])
				tool.add_vertex(frames[i + q[0]] * Vector3(v[0], v[1], 0))


func _dashes(tool: SurfaceTool, from: float, to: float) -> void:
	var s := ceilf(from / DASH_PERIOD) * DASH_PERIOD
	while s < to:
		for side: float in [-1.0, 1.0]:
			for i in range(1, path.lanes):
				var x := side * (path.inner_line + i * path.lane_width)
				_ribbon(tool, [[x - LINE_WIDTH * 0.375, 0.012], [x + LINE_WIDTH * 0.375, 0.012]], s, minf(s + DASH, path.length))
		s += DASH_PERIOD


## Lề cỏ và mái taluy, từ mép nhựa xuống đồng.
func _verge(tool: SurfaceTool, side: float, from: float, to: float) -> void:
	var n := maxi(1, int(ceil((to - from) / STEP - 0.001)))
	var rows := []
	for i in n + 1:
		var s := lerpf(from, to, float(i) / n)
		var f := path.frame(s)
		var toe := path.toe(s) + 0.2
		rows.append([f * Vector3(side * path.edge, -0.01, 0), f * Vector3(side * (path.edge + toe), 0, 0) * Vector3(1, 0, 1) + Vector3.UP * (path.field_level - 0.1)])
	for i in n:
		var a: Vector3 = rows[i][0]
		var b: Vector3 = rows[i][1]
		var c: Vector3 = rows[i + 1][0]
		var d: Vector3 = rows[i + 1][1]
		var normal := (c - a).cross(b - a).normalized() * -side
		for v: Vector3 in ([a, c, d, a, d, b] if side > 0 else [b, d, c, b, c, a]):
			tool.set_normal(normal)
			tool.add_vertex(v)


func _commit(tool: SurfaceTool, material: Material, shadows: bool, mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON) -> void:
	var i := Mat.mesh_node(self, tool.commit())
	i.material_override = material
	i.cast_shadow = mode if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tool.clear()


## Va chạm khớp với hình: mặt nhựa và taluy là một lưới, mỗi hàng hộ lan là một lưới liền suốt tuyến.
## Lưới liền thì xe cà dọc lan can không vấp vào mối nối.
func _collision() -> void:
	var ground := SurfaceTool.new()
	ground.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ribbon(ground, [[-path.edge, 0.0], [path.edge, 0.0]], 0, path.length)
	# Tia dò của bánh xe thỉnh thoảng lọt đúng khe giữa hai tam giác. Lớp thứ hai cùng độ cao, lệch nửa nhịp, bịt các khe đó.
	_ribbon(ground, [[-path.edge, 0.0], [0.3, 0.0], [path.edge, 0.0]], STEP / 2, path.length - STEP / 2)
	for side: float in [-1.0, 1.0]:
		_verge(ground, side, 0, path.length)
	_solid("Ground", ground)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: Array in _rails():
		var front: float = r[0] - r[1] * RoadPath.RAIL_BULGE
		if (r[1] > 0.0) == (r[0] > 0.0):
			# Hộ lan ngoài: hộp từ mặt tôn ra tới lưng cột.
			var back: float = r[0] + r[1] * 0.12
			_ribbon(walls, _wall_profile(minf(front, back), maxf(front, back)), 0, path.length)
	var face := path.median_face
	_ribbon(walls, _wall_profile(-face, face), 0, path.length)
	_solid("Barriers", walls)


func _wall_profile(left: float, right: float) -> Array:
	return [[left, -0.3], [left, RAIL_TOP], [right, RAIL_TOP], [right, -0.3]]


func _solid(node_name: String, tool: SurfaceTool) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(tool.commit().get_faces())
	var owner_shape := CollisionShape3D.new()
	owner_shape.shape = shape
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	body.add_child(owner_shape)
	add_child(body)
