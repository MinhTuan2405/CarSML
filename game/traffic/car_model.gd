extends Node3D
## Hình của một xe do máy lái. Ở gần thì dùng bản có bánh tách khỏi thân để bánh quay; ở xa thì dùng nguyên model, có sẵn các mức lưới
## thưa dần. File model là một khối liền nên `prepare` cắt bánh ra một lần cho mỗi loại lúc mở cảnh.

const Lod := preload("res://world/lod.gd")
const Mat := preload("res://world/materials.gd")
const CarLamps := preload("res://traffic/car_lamps.gd")

## Xe ở xa hơn mức này chỉ còn vài điểm ảnh.
const FAR := 900.0
## Gần hơn mức này (m) thì thấy bánh quay.
const SPIN_NEAR := 45.0
## Bánh nằm ngoài khoảng này tính từ tâm xe theo bề ngang, m; phần giữa hai bánh là gầm xe.
const WHEEL_INSIDE := 0.35
const SLACK := 0.012

## Từng loại: {"scene": PackedScene, "body": ArrayMesh, "axles": [[ArrayMesh, tâm trục], ...]}; không có `body` là không cắt được;
## "lamps": kết quả của `CarLamps.prepare`.
static var _ready_made := {}

## Đèn, dùng chung cho hình ở gần và ở xa.
var lamps: CarLamps

var _whole: Node3D
var _near: Node3D
var _axles: Array[MeshInstance3D] = []
var _kind: Dictionary
var _spin := 0.0


## `kind` là một dòng của `CarSmlTraffic.kinds()`.
func _init(kind: Dictionary) -> void:
	_kind = kind
	# Model quay mặt về +Z, đường chạy theo -Z.
	rotation.y = PI
	prepare(kind)
	if _ready_made.has(kind.model):
		_whole = _ready_made[kind.model].scene.instantiate()
		add_child(_whole)
		# Kính đèn vẽ bằng lưới đã gộp trong `lamps`.
		var split := _whole.find_child("Lamps", true, false)
		if split:
			split.free()
		for part: GeometryInstance3D in _whole.find_children("*", "GeometryInstance3D", true, false):
			Lod.give(part, FAR)
	else:
		var size: Vector3 = kind.size
		Mat.mesh_node(self, Mat.box(size - Vector3(0, 0.2, 0), Mat.flat(Color(0.5, 0.5, 0.55))), Transform3D(Basis(), Vector3(0, size.y / 2 + 0.1, 0)))
	lamps = CarLamps.new(_ready_made.get(kind.model, {}).get("lamps", {}))
	add_child(lamps)


## Đọc model và cắt bánh. Khoảng 12 ms mỗi loại nên làm lúc mở cảnh, không để tới khi đang lái. Chưa dựng model thì bỏ qua.
static func prepare(kind: Dictionary) -> void:
	var file := "res://models/%s.glb" % kind.model
	if _ready_made.has(kind.model) or not ResourceLoader.exists(file):
		return
	var scene: PackedScene = load(file)
	var whole := scene.instantiate()
	var source := _body_of(whole)
	_ready_made[kind.model] = cut_wheels(source.mesh, kind.wheel_radius, kind.wheelbase)
	_ready_made[kind.model].scene = scene
	_ready_made[kind.model].lamps = CarLamps.prepare(whole)
	whole.free()


## Lưới thân xe, không phải lưới `Lamps`.
static func _body_of(whole: Node3D) -> MeshInstance3D:
	return whole.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m.name != &"Lamps")[0]


## `rolled` là số mét xe đi trong khung hình này, `distance` là khoảng cách tới người nhìn.
func show_at(distance: float, rolled: float) -> void:
	if _whole == null:
		return
	var near := distance < SPIN_NEAR * (1.1 if _near and _near.visible else 1.0)
	if near and _near == null:
		_build_near()
	near = near and not _axles.is_empty()
	if _near:
		_near.visible = near
	_whole.visible = not near
	if near:
		_spin = fposmod(_spin + rolled / float(_kind.wheel_radius), TAU)
		for axle in _axles:
			axle.rotation.x = _spin


func _build_near() -> void:
	_near = Node3D.new()
	add_child(_near)
	var source := _body_of(_whole)
	var cut: Dictionary = _ready_made[_kind.model]
	if not cut.has("body"):
		return
	var body := MeshInstance3D.new()
	body.mesh = cut.body
	_near.add_child(body)
	for a: Array in cut.axles:
		var axle := MeshInstance3D.new()
		axle.mesh = a[0]
		axle.position = a[1]
		_near.add_child(axle)
		_axles.append(axle)
	for part: MeshInstance3D in _near.get_children():
		part.layers = source.layers
		part.cast_shadow = source.cast_shadow


## Tách lưới thành thân và hai trục bánh. Tam giác thuộc bánh khi cả ba đỉnh nằm trong hình trụ của lốp ở trục đó. Rỗng nếu không thấy
## đủ hai trục.
static func cut_wheels(mesh: Mesh, radius: float, wheelbase: float) -> Dictionary:
	var surfaces: Array[Array] = []
	for i in mesh.get_surface_count():
		surfaces.append(mesh.surface_get_arrays(i))
	var centers := _axle_centers(surfaces, radius, wheelbase)
	if centers.size() != 2:
		return {}
	var body := ArrayMesh.new()
	var axles: Array[Array] = [[ArrayMesh.new(), centers[0]], [ArrayMesh.new(), centers[1]]]
	var most := (radius + SLACK) * (radius + SLACK)
	for i in surfaces.size():
		var points: PackedVector3Array = surfaces[i][Mesh.ARRAY_VERTEX]
		var index: PackedInt32Array = surfaces[i][Mesh.ARRAY_INDEX]
		var owner := PackedByteArray()
		owner.resize(points.size())
		for n in points.size():
			var p := points[n]
			if absf(p.x) < WHEEL_INSIDE:
				continue
			for a in 2:
				if Vector2(p.y - centers[a].y, p.z - centers[a].z).length_squared() < most:
					owner[n] = a + 1
		var parts: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		for n in range(0, index.size(), 3):
			var o := owner[index[n]]
			if owner[index[n + 1]] != o or owner[index[n + 2]] != o:
				o = 0
			parts[o].append_array(index.slice(n, n + 3))
		_add(body, surfaces[i], parts[0], Vector3.ZERO, mesh.surface_get_material(i))
		for a in 2:
			_add(axles[a][0], surfaces[i], parts[a + 1], centers[a], mesh.surface_get_material(i))
	if axles.any(func(a: Array) -> bool: return a[0].get_surface_count() == 0):
		return {}
	return {"body": body, "axles": axles}


## Trục bánh là chỗ lốp chạm đất: các đỉnh thấp nhất ở nửa trước và nửa sau xe.
static func _axle_centers(surfaces: Array[Array], radius: float, wheelbase: float) -> Array[Vector3]:
	var low := [[], []]
	for arrays in surfaces:
		for p: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			if p.y < 0.02 and absf(p.x) > WHEEL_INSIDE and absf(absf(p.z) - wheelbase / 2) < 0.4:
				low[int(p.z > 0.0)].append(p.z)
	var out: Array[Vector3] = []
	for side: Array in low:
		if not side.is_empty():
			out.append(Vector3(0, radius, (side.min() + side.max()) / 2))
	return out


static func _add(to: ArrayMesh, arrays: Array, index: PackedInt32Array, center: Vector3, material: Material) -> void:
	if index.is_empty():
		return
	# Chỉ giữ các đỉnh được dùng, để bánh không mang theo cả thân xe.
	var seen := {}
	var order := PackedInt32Array()
	var fresh := PackedInt32Array()
	for n in index:
		if not seen.has(n):
			seen[n] = order.size()
			order.append(n)
		fresh.append(seen[n])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for kind in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		if arrays[kind] == null:
			continue
		var from: Variant = arrays[kind]
		var picked: Variant = PackedVector3Array() if from is PackedVector3Array else PackedVector2Array()
		for n in order:
			picked.append(from[n] - center if kind == Mesh.ARRAY_VERTEX else from[n])
		out[kind] = picked
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tangents := PackedFloat32Array()
		for n in order:
			tangents.append_array(arrays[Mesh.ARRAY_TANGENT].slice(n * 4, n * 4 + 4))
		out[Mesh.ARRAY_TANGENT] = tangents
	out[Mesh.ARRAY_INDEX] = fresh
	to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	to.surface_set_material(to.get_surface_count() - 1, material)
