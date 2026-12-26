extends Node3D
## Mặt đường, nút giao, vạch, bó vỉa, hộ lan, taluy và va chạm của cả mạng đường. Hình dạng do lõi Rust sinh từ dữ liệu
## (crates/core/src/road/mesh.rs); file này chỉ gắn vật liệu và đưa vào cảnh. Có `stream` thì nạp theo khúc và theo ô va chạm quanh xe.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const Stream := preload("res://world/stream.gd")

## Cột hộ lan: cỡ, và tâm cột cao hơn mặt đường chừng này.
const POST := Vector3(0.1, 0.95, 0.12)
const POST_CENTER := 0.295
const POST_RANGE := 260.0

## Mặt va chạm chỉ cần quanh xe: đủ cho xe, cho camera sau xe, và cho xe chạy 5 giây ở tốc độ cao nhất.
const SOLID_END := 200.0
## Hộ lan quanh xe là một lưới liền duy nhất, dựng lại khi xe đi được WALL_STEP. Chia theo ô thì xe cà dọc lan can vấp ở mép ô.
const WALL_RADIUS := 170.0
const WALL_STEP := 80.0

var path: RoadPath
var stream: Stream

## Chỉ có khi nạp theo xe.
var _walls: CollisionShape3D
var _walls_at := Vector3.INF
## Đang giữ hộ lan của cả mạng, xem `Stream.load_everything`.
var _walls_whole := false


func _init(road_path: RoadPath, loader: Stream = null) -> void:
	path = road_path
	stream = loader


func _ready() -> void:
	var net := path.net
	var steel := Mat.flat(Color(0.62, 0.64, 0.66), 0.42, 0.55)
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var list := _part_pieces(_materials(steel)) + _post_pieces(steel)
	if stream:
		list.append_array(_solid_pieces())
		stream.add(list)
		stream.followers.append(_carry_walls)
	else:
		Stream.build_all(list)
		_body(self, "Ground", _faces(net.call("collision").ground))
	var barriers := _body(self, "Barriers", null if stream else _faces(net.call("collision").walls))
	if stream:
		_walls = CollisionShape3D.new()
		barriers.add_child(_walls)


func _part_pieces(materials: Dictionary) -> Array:
	var areas := {}
	for part: Dictionary in path.net.call("part_list"):
		areas[part.chunk] = areas[part.chunk].merge(part.area) if areas.has(part.chunk) else part.area
	var out := []
	for chunk: int in areas:
		var p := Stream.Piece.new()
		p.label = "Road_%d" % chunk
		p.parent = self
		p.area = areas[chunk]
		p.early = true
		p.fetch = func() -> Array: return path.net.call("parts_of", chunk)
		p.make = func(parts: Array) -> Array: return parts.map(_part_step.bind(materials))
		out.append(p)
	return out


func _part_step(part: Dictionary, materials: Dictionary) -> Callable:
	var mesh := _mesh(part)
	return func(root: Node3D) -> void:
		var i := Mat.mesh_node(root, mesh)
		i.name = "%s_%d" % [part.material, part.chunk]
		i.material_override = materials[part.material][0]
		i.cast_shadow = materials[part.material][1]


func _post_pieces(steel: Material) -> Array:
	var post := Mat.box(POST, steel)
	var out := []
	for clump: Array in path.net.call("posts"):
		var places := clump.map(func(at: Transform3D) -> Transform3D: return at.translated(Vector3.UP * POST_CENTER))
		var p := Stream.Piece.new()
		p.label = "Posts_%d" % out.size()
		p.parent = self
		p.area = Mat.area_of(places)
		p.end = POST_RANGE
		p.make = func(_none: Variant) -> Array: return [func(root: Node3D) -> void: Lod.give(Mat.many(root, post, places), POST_RANGE)]
		out.append(p)
	return out


func _solid_pieces() -> Array:
	var out := []
	for c: Dictionary in path.net.call("solid_cells"):
		var p := Stream.Piece.new()
		p.label = "Ground_%d_%d" % [c.cell.x, c.cell.y]
		p.parent = self
		p.area = c.area
		p.end = SOLID_END
		p.kind = Lod.FIXED
		p.solid = true
		p.fetch = func() -> PackedVector3Array: return path.net.call("ground_of", c.cell)
		p.make = func(faces: PackedVector3Array) -> Array: return [func(root: Node3D) -> void: _body(root, "Ground", _faces(faces))]
		out.append(p)
	return out


func _carry_walls(at: Vector3) -> void:
	if _walls_whole or not stream.hold_all and at.distance_to(_walls_at) < WALL_STEP:
		return
	_walls_whole = stream.hold_all
	_walls_at = at
	var faces: PackedVector3Array = path.net.call("walls_near", at.x, at.z, INF if stream.hold_all else WALL_RADIUS)
	# Đổi hình trên cùng một thân nên không có lúc nào hộ lan vắng mặt.
	_walls.shape = null if faces.is_empty() else _faces(faces)


## Tên vật liệu của lõi -> [vật liệu, cách đổ bóng].
func _materials(steel: Material) -> Dictionary:
	const ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var asphalt := Mat.pbr("clean_asphalt", Vector3.ONE * 0.28, Color(0.62, 0.62, 0.65), false)
	var slab := Mat.pbr("clean_asphalt", Vector3.ONE * 0.28, Color(1.25, 1.22, 1.15), false)
	var shade := Mat.flat(Color.BLACK)
	shade.cull_mode = BaseMaterial3D.CULL_DISABLED
	return {
		"asphalt": [asphalt, ON],
		"slab": [slab, ON],
		"white": [Mat.flat(Color(0.86, 0.86, 0.83)), OFF],
		"yellow": [Mat.flat(Color(0.86, 0.6, 0.08)), OFF],
		"concrete": [Mat.flat(Color(0.42, 0.42, 0.4), 0.95), ON],
		"sidewalk": [Mat.flat(Color(0.5, 0.47, 0.43), 0.95), ON],
		"grass": [Mat.pbr("aerial_grass_rock", Vector3.ONE * 0.06, Color(0.5, 0.68, 0.28)), OFF],
		"rail": [steel, OFF],
		# Tôn sóng tự đổ bóng lên gân của nó thì mép bóng răng cưa. Bóng do một dải phẳng nằm sau lưng tôn đổ thay.
		"rail_shade": [shade, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY],
	}


func _mesh(part: Dictionary) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices: PackedVector3Array = part.vertices
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = part.normals
	if part.has("uvs"):
		# UV theo mét trên mặt bằng, chung cho mọi mảnh nên vân nhựa liền qua mép đoạn đường và nút giao.
		arrays[Mesh.ARRAY_TEX_UV] = part.uvs
		var tangents := PackedFloat32Array([1, 0, 0, 1])
		while tangents.size() < vertices.size() * 4:
			tangents.append_array(tangents)
		arrays[Mesh.ARRAY_TANGENT] = tangents.slice(0, vertices.size() * 4)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Va chạm khớp với hình: mặt đường và taluy chia ô được vì hai lớp tam giác lệch nhau che mọi mép; hộ lan thì luôn là một lưới liền.
static func _faces(faces: PackedVector3Array) -> ConcavePolygonShape3D:
	if faces.is_empty():
		return null
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


static func _body(parent: Node, node_name: String, shape: Shape3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	if shape:
		var owner_shape := CollisionShape3D.new()
		owner_shape.shape = shape
		body.add_child(owner_shape)
	parent.add_child(body)
	return body
