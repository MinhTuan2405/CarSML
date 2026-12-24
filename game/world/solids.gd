extends RefCounted
## Hình va chạm viết thành dữ liệu, để luồng phụ tính được mà chỉ luồng chính mới tạo hình và thân vật lý.
## Mỗi mục: [hình, vị trí], hình là Vector3 (hộp), Vector2 (trụ: bán kính, cao) hoặc PackedVector3Array (khối lồi).


## Trụ cao `height`, chân ở gốc của `foot`, luôn thẳng đứng theo trục y của nó.
static func pole(radius: float, height: float, foot: Transform3D) -> Array:
	return [Vector2(radius, height), Transform3D(foot.basis.orthonormalized(), foot.origin).translated_local(Vector3.UP * height / 2)]


static func box(at: Transform3D, center: Vector3, size: Vector3) -> Array:
	return [size, at.translated_local(center)]


static func shape_of(what: Variant) -> Shape3D:
	if what is Vector3:
		var b := BoxShape3D.new()
		b.size = what
		return b
	if what is Vector2:
		var c := CylinderShape3D.new()
		c.radius = what.x
		c.height = what.y
		return c
	var hull := ConvexPolygonShape3D.new()
	hull.points = what
	return hull


## Một thân tĩnh chứa mọi hình, gắn vào `parent`. Vào cảnh sau khi đã đủ hình nên thế giới vật lý chỉ dựng nó một lần.
static func body(parent: Node, solids: Array, layer: int, label := "Solid") -> StaticBody3D:
	if solids.is_empty():
		return null
	var out := StaticBody3D.new()
	out.name = label
	out.collision_layer = layer
	out.collision_mask = 0
	for s: Array in solids:
		var id := out.create_shape_owner(out)
		out.shape_owner_set_transform(id, s[1])
		out.shape_owner_add_shape(id, shape_of(s[0]))
	parent.add_child(out)
	return out
