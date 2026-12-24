extends RefCounted
## Cây bóng mát ven phố: gốc quét vôi, cành tỏa, tán rộng. Vài dáng, mỗi dáng ba bản: gần, xa, và khối đặc chỉ để đổ bóng.

const Kit := preload("res://world/town/kit.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface

const KINDS := 4
const TRUNK_RADIUS := 0.2
const BARK := Color(0.62, 0.55, 0.47)
const LIME := Color(0.9, 0.89, 0.85)
const LIME_HEIGHT := 1.15
## Số phiến lá và nửa cạnh phiến (m) của bản gần, bản xa.
const LEVELS := [[900, 0.66], [170, 1.35]]

## Khối đổ bóng của một chùm lá so với bán kính chùm.
const BLOB := 1.05

static var _made := {}


## [bản gần, bản xa, khối đổ bóng] của dáng `kind`. Khối đổ bóng không có lá đục lỗ, nên vẽ vào bản đồ bóng rẻ hơn nhiều; dùng cho gương và
## cây ở xa, nơi không nhìn ra đốm nắng.
static func get_meshes(kind: int) -> Array:
	if not _made.has(kind):
		_made[kind] = _build(kind)
	return _made[kind]


static func _build(kind: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 700 + kind
	var fork := rng.randf_range(3.3, 4.0)
	var lean := Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.1, 0.35))
	var middle := Vector3(0, rng.randf_range(7.3, 8.2), 0) + lean * 1.6
	var size := Vector3(rng.randf_range(3.6, 4.3), rng.randf_range(2.7, 3.2), rng.randf_range(3.6, 4.3))
	var limbs := []
	var clumps := []
	var count := 5 + kind % 2
	for i in count:
		var a := TAU * (i + rng.randf_range(-0.25, 0.25)) / count
		var tip := middle + Vector3(cos(a) * size.x * 0.68, rng.randf_range(-1.1, 0.9), sin(a) * size.z * 0.68)
		limbs.append(tip)
		clumps.append([tip, rng.randf_range(1.45, 1.9)])
	for i in 11:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.75
		clumps.append([middle + Vector3(cos(a) * size.x * r, size.y * (0.75 - 0.6 * r) * rng.randf_range(0.5, 1.0), sin(a) * size.z * r), rng.randf_range(1.3, 1.85)])
	var out := []
	for level: Array in LEVELS:
		var near: bool = level[0] == LEVELS[0][0]
		var wood := Kit.new()
		_wood(wood, fork, lean, limbs, near)
		var leaves := Kit.new()
		_leaves(leaves, rng, clumps, middle, size, level[0], level[1])
		var mesh := leaves.commit(Materials.foliage())
		out.append(wood.commit(Materials.surface(), mesh))
	out.append(_shadow(fork, lean, clumps))
	return out


## Thân và mỗi chùm lá một khối tám mặt; khe giữa các chùm vẫn lọt nắng.
static func _shadow(fork: float, lean: Vector3, clumps: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blobs := clumps.map(func(c: Array) -> Array: return [c[0], Vector3(1.0, 0.72, 1.0) * c[1] * BLOB])
	blobs.append([(lean * 0.5 + Vector3.UP * fork * 0.5), Vector3(TRUNK_RADIUS * 1.4, fork * 0.75, TRUNK_RADIUS * 1.4)])
	for b: Array in blobs:
		for x: float in [-1.0, 1.0]:
			for y: float in [-1.0, 1.0]:
				for z: float in [-1.0, 1.0]:
					var face := [Vector3(x, 0, 0), Vector3(0, y, 0), Vector3(0, 0, z)]
					if x * y * z > 0.0:
						face.reverse()
					for p: Vector3 in face:
						st.add_vertex(b[0] + p * b[1])
	var mesh := st.commit()
	mesh.surface_set_material(0, StandardMaterial3D.new())
	return mesh


static func _wood(k: Kit, fork: float, lean: Vector3, limbs: Array, near: bool) -> void:
	var sides := 10 if near else 5
	var top := lean + Vector3.UP * fork
	var bend := Vector3(lean.x * 0.2, LIME_HEIGHT, lean.z * 0.2)
	k.ao = 0.75
	k.tube(PackedVector3Array([Vector3(0, -0.1, 0), Vector3(lean.x * 0.03, 0.25, lean.z * 0.03), bend]), PackedFloat32Array([TRUNK_RADIUS * 1.55, TRUNK_RADIUS * 1.12, TRUNK_RADIUS]), sides, S.BARK, LIME)
	k.tube(PackedVector3Array([bend, lean * 0.6 + Vector3.UP * fork * 0.62, top]), PackedFloat32Array([TRUNK_RADIUS, TRUNK_RADIUS * 0.88, TRUNK_RADIUS * 0.85]), sides, S.BARK, BARK)
	k.ao = 0.55
	for tip: Vector3 in limbs:
		var half := top.lerp(tip, 0.5) + Vector3.UP * 0.35
		k.tube(PackedVector3Array([top - Vector3.UP * 0.12, half, tip]), PackedFloat32Array([TRUNK_RADIUS * 0.6, TRUNK_RADIUS * 0.4, 0.03]), 6 if near else 3, S.BARK, BARK)
		if near:
			var side := (tip - top).cross(Vector3.UP).normalized()
			for d: float in [-1.0, 1.0]:
				k.tube(PackedVector3Array([half, half.lerp(tip, 0.9) + side * d * 0.75 + Vector3.UP * 0.45]), PackedFloat32Array([0.06, 0.015]), 4, S.BARK, BARK)


static func _leaves(k: Kit, rng: RandomNumberGenerator, clumps: Array, middle: Vector3, size: Vector3, count: int, half: float) -> void:
	for i in count:
		var c: Array = clumps[i % clumps.size()]
		var d := Vector3(rng.randfn(), rng.randfn() * 0.75, rng.randfn()).normalized()
		var p: Vector3 = c[0] + d * c[1] * rng.randf_range(0.45, 1.0) * Vector3(1, 0.72, 1)
		# Phiến lá gần vuông góc với hướng tỏa, xô lệch ngẫu nhiên.
		var face := (d + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * 0.45).normalized()
		var u := face.cross(Vector3(rng.randfn(), rng.randfn(), rng.randfn())).normalized() * half
		var w := face.cross(u)
		var away := (p - middle) / size
		# Pháp tuyến tỏa từ tâm tán, nên cả tán sáng tối như một khối có chiều sâu.
		var n := (away * 1.1 + d * 0.5 + Vector3.UP * 0.35).normalized()
		var depth := clampf(away.length() * 0.95 - 0.12 + 0.25 * maxf(0.0, away.y), 0.12, 1.0)
		var tone := 0.92 + 0.12 * sin(float(i % clumps.size()) * 2.3)
		var color := Color(tone * 0.7, tone * 0.67, tone * 0.62, depth)
		var cell := Vector2(0.5 * (i % 2), 0.0)
		k.points.append_array(PackedVector3Array([p - u - w, p + u - w, p + u + w, p - u + w]))
		k.normals.append_array(PackedVector3Array([n, n, n, n]))
		k.uvs.append_array(PackedVector2Array([cell + Vector2(0, 0.5), cell + Vector2(0.5, 0.5), cell + Vector2(0.5, 0), cell]))
		k.kinds.append_array(PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
		k.colors.append_array(PackedColorArray([color, color, color, color]))
