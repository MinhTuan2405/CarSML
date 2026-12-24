extends RefCounted
## Vật liệu và cách dựng lưới dùng chung cho cảnh.


## `triplanar` tắt thì lưới phải có UV; rẻ hơn ba lần cho mặt phẳng lớn.
static func pbr(name: String, scale: Vector3, tint := Color.WHITE, triplanar := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://tex/%s-col.jpg" % name)
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load("res://tex/%s-nor.jpg" % name)
	m.roughness_texture = load("res://tex/%s-rough.jpg" % name)
	m.uv1_triplanar = triplanar
	m.uv1_world_triplanar = triplanar
	m.uv1_scale = scale
	return m


static func flat(color: Color, roughness := 0.6, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


static func box(size: Vector3, material: Material) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	b.material = material
	return b


static func cylinder(bottom: float, top: float, height: float, material: Material, sides := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = bottom
	c.top_radius = top
	c.height = height
	c.radial_segments = sides
	c.rings = 0
	c.material = material
	return c


static func mesh_node(parent: Node, mesh: Mesh, at := Transform3D()) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.mesh = mesh
	i.transform = at
	parent.add_child(i)
	return i


static func many(parent: Node, mesh: Mesh, places: Array, colors := []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = places.size()
	for i in places.size():
		mm.set_instance_transform(i, places[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	parent.add_child(n)
	return n


## Khung bao trên mặt bằng (x, z) của các vị trí.
static func area_of(places: Array) -> Rect2:
	if places.is_empty():
		return Rect2()
	var first: Vector3 = places[0].origin
	var out := Rect2(first.x, first.z, 0, 0)
	for at: Transform3D in places:
		out = out.expand(Vector2(at.origin.x, at.origin.z))
	return out
