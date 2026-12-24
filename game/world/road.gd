extends Node3D
## Mặt đường, nút giao, vạch, bó vỉa, hộ lan, taluy và va chạm của cả mạng đường. Hình dạng do lõi Rust sinh từ dữ liệu
## (crates/core/src/road/mesh.rs); file này chỉ gắn vật liệu và đưa vào cảnh.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")

## Cột hộ lan: cỡ, và tâm cột cao hơn mặt đường chừng này.
const POST := Vector3(0.1, 0.95, 0.12)
const POST_CENTER := 0.295
const POST_RANGE := 260.0

var path: RoadPath


func _init(road_path: RoadPath) -> void:
	path = road_path


func _ready() -> void:
	var net := path.net
	var steel := Mat.flat(Color(0.62, 0.64, 0.66), 0.42, 0.55)
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var materials := _materials(steel)
	for part: Dictionary in net.call("parts"):
		var i := Mat.mesh_node(self, _mesh(part))
		i.name = "%s_%d" % [part.material, part.chunk]
		i.material_override = materials[part.material][0]
		i.cast_shadow = materials[part.material][1]
	var post := Mat.box(POST, steel)
	for clump: Array in net.call("posts"):
		var places := clump.map(func(at: Transform3D) -> Transform3D: return at.translated(Vector3.UP * POST_CENTER))
		Mat.many(self, post, places).visibility_range_end = POST_RANGE
	var solid: Dictionary = net.call("collision")
	_solid("Ground", solid.ground)
	_solid("Barriers", solid.walls)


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
	arrays[Mesh.ARRAY_VERTEX] = part.vertices
	arrays[Mesh.ARRAY_NORMAL] = part.normals
	if part.has("uvs"):
		# UV theo mét trên mặt bằng, chung cho mọi mảnh nên vân nhựa liền qua mép đoạn đường và nút giao.
		arrays[Mesh.ARRAY_TEX_UV] = part.uvs
		var tangents := PackedFloat32Array([1, 0, 0, 1])
		while tangents.size() < part.vertices.size() * 4:
			tangents.append_array(tangents)
		arrays[Mesh.ARRAY_TANGENT] = tangents.slice(0, part.vertices.size() * 4)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Va chạm khớp với hình: mặt đường và taluy là một lưới, hộ lan là một lưới liền suốt tuyến.
## Lưới liền thì xe cà dọc lan can không vấp vào mối nối.
func _solid(node_name: String, faces: PackedVector3Array) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	if not faces.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var owner_shape := CollisionShape3D.new()
		owner_shape.shape = shape
		body.add_child(owner_shape)
	add_child(body)
