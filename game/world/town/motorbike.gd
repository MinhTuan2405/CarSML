extends RefCounted
## Xe máy đỗ vỉa hè, dựng bằng mã: xe số và xe ga, không theo mẫu của hãng nào. Đầu xe hướng -z, gốc trên mặt đất giữa hai bánh.
## Vỏ xe sơn màu của từng chiếc (`INSTANCE_CUSTOM` trong surface.gdshader).

const Kit := preload("res://world/town/kit.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface
const F := Kit.Finish

const BLACK := Color(0.09, 0.09, 0.095)
const RUBBER := Color(0.055, 0.055, 0.06)
const STEEL := Color(0.62, 0.63, 0.65)
const PAINTS := [Color("a3161a"), Color("15171b"), Color("d9dadb"), Color("1c3f7c"), Color("7d8287"), Color("5a1420"), Color("c9c3b2"), Color("12525c"), Color("2b2d31"), Color("b06a1f")]
const LENGTH := 1.86
const WIDTH := 0.62

static var _made := {}
static var _meshes := {}


## `kind`: 0 xe số, 1 xe ga. `fine` là bản nhìn gần.
static func get_kit(kind: int, fine: bool) -> Kit:
	var key := kind * 2 + int(fine)
	if not _made.has(key):
		var k := Kit.new()
		if kind == 0:
			_cub(k, fine)
		else:
			_scooter(k, fine)
		_made[key] = k
	return _made[key]


## Lưới của một kiểu xe, mọi dãy dùng chung.
static func get_mesh(kind: int, fine: bool) -> ArrayMesh:
	var key := kind * 2 + int(fine)
	if not _meshes.has(key):
		_meshes[key] = get_kit(kind, fine).commit(Materials.surface())
	return _meshes[key]


## Thân cong: các lát cắt bầu dục [y, z, nửa rộng, nửa dày] nối nhau. `square` nhỏ thì tiết diện vuông vắn hơn.
static func _hull(k: Kit, slices: Array, sides: int, color: Color, finish: int, square := 0.75, x := 0.0) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in slices.size():
		var a: Array = slices[maxi(i - 1, 0)]
		var b: Array = slices[mini(i + 1, slices.size() - 1)]
		var ahead := Vector3(0, b[0] - a[0], b[1] - a[1]).normalized()
		var up := ahead.cross(Vector3.RIGHT)
		var c: Array = slices[i]
		var ring := PackedVector3Array()
		for n in sides:
			var angle := TAU * n / sides
			var u := cos(angle)
			var v := sin(angle)
			ring.append(Vector3(x, c[0], c[1]) + Vector3.RIGHT * signf(u) * pow(absf(u), square) * c[2] + up * signf(v) * pow(absf(v), square) * c[3])
		rings.append(ring)
	k.loft(rings, S.PLAIN, color, finish)
	k.cap(rings[0], S.PLAIN, color, finish, true)
	k.cap(rings[-1], S.PLAIN, color, finish)


static func _wheel(k: Kit, z: float, radius: float, wide: float, fine: bool) -> void:
	var sides := 18 if fine else 9
	var at := Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, radius, z))
	var r := radius
	var w := wide / 2
	k.lathe([[r - 0.075, w * 0.7], [r - 0.03, w], [r, w * 0.4], [r, -w * 0.4], [r - 0.03, -w], [r - 0.075, -w * 0.7]], sides, at, S.PLAIN, RUBBER)
	k.lathe([[r - 0.095, -w * 0.6], [r - 0.07, -w * 0.72], [r - 0.07, w * 0.72], [r - 0.095, w * 0.6]] if fine else [[r - 0.09, w * 0.7], [r - 0.07, w * 0.72]], sides, at, S.PLAIN, STEEL, F.METAL)
	if not fine:
		k.lathe([[0.0, -0.01], [r - 0.08, -0.01]], sides, at, S.PLAIN, BLACK)
		k.lathe([[r - 0.08, 0.01], [0.0, 0.01]], sides, at, S.PLAIN, BLACK)
		return
	k.lathe([[0.0, -0.06], [0.06, -0.055], [0.06, 0.055], [0.0, 0.06]], 8, at, S.PLAIN, STEEL, F.METAL)
	for i in 6:
		var a := TAU * i / 6
		var out := Vector3(0, sin(a), cos(a))
		for x: float in [-0.012, 0.012]:
			k.bar(Vector3(x * 2, radius, z) + out * 0.05, Vector3(x, radius, z) + out * (r - 0.08), 0.018, Color(0.3, 0.3, 0.32), F.METAL)


## Chắn bùn cong theo bánh, từ góc `from` tới `to` (độ, 0 là phía trước, 90 là đỉnh bánh).
static func _fender(k: Kit, z: float, radius: float, wide: float, from: float, to: float, color: Color, finish: int) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in 7:
		var a := deg_to_rad(lerpf(from, to, i / 6.0))
		var out := Vector3(0, sin(a), -cos(a))
		var c := Vector3(0, radius, z)
		var w := wide / 2 * (1.0 - 0.25 * absf(i / 3.0 - 1.0))
		rings.append(PackedVector3Array([c + out * (radius + 0.01) + Vector3.RIGHT * w, c + out * (radius + 0.05) + Vector3.RIGHT * w * 0.7, c + out * (radius + 0.05) - Vector3.RIGHT * w * 0.7, c + out * (radius + 0.01) - Vector3.RIGHT * w]))
	k.loft(rings, S.PLAIN, color, finish)


static func _bars(k: Kit, y: float, z: float, fine: bool) -> void:
	for x: float in [-1.0, 1.0]:
		k.tube(PackedVector3Array([Vector3(0, y, z), Vector3(x * 0.2, y + 0.05, z + 0.02), Vector3(x * 0.33, y + 0.03, z + 0.1)]), PackedFloat32Array([0.014, 0.014, 0.016]), 5, S.PLAIN, STEEL, F.METAL)
		k.tube(PackedVector3Array([Vector3(x * 0.24, y + 0.046, z + 0.043), Vector3(x * 0.35, y + 0.028, z + 0.11)]), PackedFloat32Array([0.02, 0.02]), 6, S.PLAIN, BLACK)
		if fine:
			# Gương trên cần cong, và tay phanh.
			k.tube(PackedVector3Array([Vector3(x * 0.2, y + 0.05, z + 0.02), Vector3(x * 0.24, y + 0.17, z), Vector3(x * 0.3, y + 0.23, z)]), PackedFloat32Array([0.006, 0.006, 0.006]), 4, S.PLAIN, BLACK)
			var glass := Transform3D(Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(1.35, 1, 0.85)), Vector3(x * 0.32, y + 0.26, z + 0.01))
			k.lathe([[0.0, -0.02], [0.04, -0.014], [0.05, 0.0]], 10, glass, S.PLAIN, BLACK, F.GLOSS)
			k.lathe([[0.05, 0.0], [0.0, 0.002]], 10, glass, S.PLAIN, Color(0.45, 0.5, 0.55), F.METAL)
			k.bar(Vector3(x * 0.22, y + 0.04, z - 0.03), Vector3(x * 0.35, y + 0.02, z + 0.05), 0.01, STEEL, F.METAL)


static func _tail(k: Kit, y: float, z: float, fine: bool) -> void:
	k.box(Vector3(-0.07, y, z), Vector3(0.07, y + 0.07, z + 0.035), S.PLAIN, Color(0.55, 0.03, 0.02), F.GLASS)
	k.box(Vector3(-0.1, y - 0.3, z + 0.075), Vector3(0.1, y - 0.15, z + 0.085), S.PLAIN, Color(0.86, 0.86, 0.84))
	if fine:
		# Biển số để trống chữ: chỉ hai hàng vạch mờ.
		for row: float in [y - 0.2, y - 0.26]:
			k.box(Vector3(-0.07, row, z + 0.085), Vector3(0.07, row + 0.03, z + 0.087), S.PLAIN, Color(0.25, 0.25, 0.27), F.MATTE, Kit.BACK)
		for x: float in [-0.11, 0.11]:
			k.block(Vector3(x, y + 0.02, z + 0.0), Vector3(0.05, 0.04, 0.04), S.PLAIN, Color(0.8, 0.35, 0.04), F.GLASS)


static func _cub(k: Kit, fine: bool) -> void:
	var n := 12 if fine else 6
	_wheel(k, -0.62, 0.285, 0.07, fine)
	_wheel(k, 0.6, 0.285, 0.08, fine)
	_fender(k, -0.62, 0.285, 0.13, 25, 150, Color.WHITE, F.PAINT)
	_fender(k, 0.6, 0.285, 0.15, 60, 175, BLACK, F.GLOSS)
	for x: float in [-0.065, 0.065]:
		k.bar(Vector3(x, 0.285, -0.62), Vector3(x, 0.74, -0.42), 0.036, STEEL, F.METAL)
		k.bar(Vector3(x * 1.8, 0.29, 0.6), Vector3(x * 1.9, 0.66, 0.46), 0.045, BLACK, F.GLOSS)
	# Yếm: tấm cong chắn trước chân, rộng dần xuống dưới rồi thót lại.
	_hull(k, [[0.96, -0.36, 0.09, 0.05], [0.84, -0.4, 0.15, 0.06], [0.68, -0.38, 0.2, 0.055], [0.5, -0.31, 0.2, 0.05], [0.34, -0.22, 0.15, 0.045], [0.27, -0.14, 0.08, 0.03]], n, Color.WHITE, F.PAINT, 0.7)
	# Đầu xe và đèn pha.
	_hull(k, [[0.96, -0.24, 0.07, 0.06], [0.99, -0.31, 0.12, 0.085], [0.98, -0.4, 0.12, 0.085], [0.95, -0.46, 0.08, 0.06]], n, Color.WHITE, F.PAINT, 0.8)
	k.lathe([[0.0, 0.0], [0.06, 0.012], [0.072, 0.03]], 10, Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.2), Vector3(0, 0.955, -0.485)), S.PLAIN, Color(0.75, 0.78, 0.8), F.GLASS)
	_bars(k, 1.0, -0.3, fine)
	# Ống khung giữa bước chân qua, máy, bầu lọc.
	_hull(k, [[0.72, -0.34, 0.05, 0.05], [0.52, -0.16, 0.06, 0.065], [0.5, 0.05, 0.075, 0.08], [0.6, 0.2, 0.09, 0.1]], n, Color.WHITE, F.PAINT, 0.8)
	k.lathe([[0.0, -0.12], [0.1, -0.115], [0.115, -0.06], [0.115, 0.06], [0.1, 0.115], [0.0, 0.12]], 10, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, 0.31, 0.02)), S.PLAIN, Color(0.4, 0.41, 0.42), F.METAL)
	_hull(k, [[0.33, -0.05, 0.075, 0.075], [0.36, -0.2, 0.08, 0.08], [0.37, -0.27, 0.06, 0.06]], 8 if fine else 5, Color(0.36, 0.37, 0.38), F.METAL, 0.5)
	# Thân sau và yên.
	_hull(k, [[0.6, 0.1, 0.085, 0.09], [0.62, 0.28, 0.125, 0.115], [0.68, 0.52, 0.125, 0.095], [0.75, 0.78, 0.085, 0.06], [0.78, 0.9, 0.05, 0.035]], n, Color.WHITE, F.PAINT, 0.75)
	_hull(k, [[0.74, 0.0, 0.07, 0.03], [0.765, 0.12, 0.115, 0.05], [0.755, 0.32, 0.13, 0.05], [0.79, 0.52, 0.12, 0.05], [0.82, 0.72, 0.09, 0.035]], n, BLACK, F.MATTE, 0.7)
	k.tube(PackedVector3Array([Vector3(-0.1, 0.8, 0.62), Vector3(-0.11, 0.86, 0.82), Vector3(0, 0.87, 0.92), Vector3(0.11, 0.86, 0.82), Vector3(0.1, 0.8, 0.62)]), PackedFloat32Array([0.012, 0.012, 0.012, 0.012, 0.012]), 5, S.PLAIN, STEEL, F.METAL)
	# Ống xả bên phải, gác chân, chân chống nghiêng.
	k.tube(PackedVector3Array([Vector3(0.05, 0.28, -0.25), Vector3(0.09, 0.2, -0.05), Vector3(0.13, 0.24, 0.25), Vector3(0.145, 0.3, 0.42), Vector3(0.155, 0.36, 0.8)]), PackedFloat32Array([0.018, 0.018, 0.022, 0.045, 0.042]), 8 if fine else 5, S.PLAIN, STEEL, F.METAL)
	k.bar(Vector3(-0.28, 0.3, 0.02), Vector3(0.28, 0.3, 0.02), 0.028, BLACK)
	k.bar(Vector3(-0.1, 0.28, 0.12), Vector3(-0.24, 0.02, 0.18), 0.024, BLACK)
	_tail(k, 0.68, 0.86, fine)
	if fine:
		# Xích và hộp xích.
		k.box(Vector3(-0.11, 0.24, 0.06), Vector3(-0.08, 0.34, 0.62), S.PLAIN, BLACK, F.GLOSS)
		k.tube(PackedVector3Array([Vector3(-0.17, 0.42, -0.4), Vector3(0, 0.36, -0.42), Vector3(0.17, 0.42, -0.4)]), PackedFloat32Array([0.01, 0.01, 0.01]), 4, S.PLAIN, STEEL, F.METAL)


static func _scooter(k: Kit, fine: bool) -> void:
	var n := 14 if fine else 7
	_wheel(k, -0.63, 0.25, 0.1, fine)
	_wheel(k, 0.6, 0.25, 0.11, fine)
	_fender(k, -0.63, 0.25, 0.16, 15, 155, Color.WHITE, F.PAINT)
	for x: float in [-0.075, 0.075]:
		k.bar(Vector3(x, 0.25, -0.63), Vector3(x * 0.8, 0.62, -0.5), 0.04, STEEL, F.METAL)
	# Mặt trước: vỏ phồng, có mũi.
	_hull(k, [[0.3, -0.26, 0.14, 0.05], [0.42, -0.36, 0.2, 0.09], [0.58, -0.43, 0.215, 0.12], [0.74, -0.43, 0.185, 0.11], [0.88, -0.38, 0.12, 0.08], [0.95, -0.34, 0.07, 0.05]], n, Color.WHITE, F.PAINT, 0.75)
	# Ốp trong chỗ để chân, sàn.
	_hull(k, [[0.32, -0.2, 0.17, 0.035], [0.6, -0.31, 0.19, 0.03], [0.82, -0.31, 0.12, 0.03]], 8 if fine else 5, BLACK, F.GLOSS, 0.6)
	k.box(Vector3(-0.17, 0.23, -0.3), Vector3(0.17, 0.3, 0.16), S.PLAIN, BLACK, F.GLOSS)
	k.box(Vector3(-0.185, 0.2, -0.26), Vector3(0.185, 0.25, 0.2), S.PLAIN, Color.WHITE, F.PAINT)
	# Đầu xe.
	_hull(k, [[0.98, -0.2, 0.07, 0.05], [1.0, -0.28, 0.13, 0.075], [0.98, -0.38, 0.13, 0.08], [0.95, -0.45, 0.07, 0.05]], n, Color.WHITE, F.PAINT, 0.75)
	for x: float in [-0.085, 0.085]:
		k.lathe([[0.0, 0.0], [0.05, 0.012], [0.06, 0.035]], 9, Transform3D(Basis(Vector3.UP, -x * 5) * Basis(Vector3.RIGHT, -PI / 2 + 0.35 + PI) * Basis.from_scale(Vector3(1.2, 1, 0.7)), Vector3(x, 0.68, -0.555)), S.PLAIN, Color(0.75, 0.78, 0.8), F.GLASS)
	k.box(Vector3(-0.06, 0.93, -0.475), Vector3(0.06, 0.97, -0.45), S.PLAIN, Color(0.75, 0.78, 0.8), F.GLASS)
	_bars(k, 1.0, -0.26, fine)
	# Thân sau phồng ôm bánh, yên dài.
	_hull(k, [[0.4, 0.06, 0.12, 0.13], [0.48, 0.2, 0.17, 0.2], [0.55, 0.4, 0.185, 0.18], [0.63, 0.62, 0.16, 0.13], [0.72, 0.82, 0.1, 0.07], [0.76, 0.92, 0.05, 0.03]], n, Color.WHITE, F.PAINT, 0.78)
	_hull(k, [[0.68, 0.02, 0.09, 0.04], [0.73, 0.14, 0.15, 0.06], [0.73, 0.36, 0.165, 0.06], [0.78, 0.5, 0.15, 0.055], [0.81, 0.74, 0.11, 0.04]], n, BLACK, F.MATTE, 0.7)
	k.tube(PackedVector3Array([Vector3(-0.13, 0.76, 0.6), Vector3(-0.13, 0.85, 0.8), Vector3(0, 0.86, 0.9), Vector3(0.13, 0.85, 0.8), Vector3(0.13, 0.76, 0.6)]), PackedFloat32Array([0.014, 0.014, 0.014, 0.014, 0.014]), 5, S.PLAIN, STEEL, F.METAL)
	# Cụm máy và ống xả.
	k.box(Vector3(-0.17, 0.17, 0.2), Vector3(-0.07, 0.36, 0.72), S.PLAIN, Color(0.3, 0.31, 0.32), F.METAL)
	_hull(k, [[0.27, 0.22, 0.03, 0.035], [0.3, 0.38, 0.06, 0.07], [0.36, 0.76, 0.055, 0.065]], 8 if fine else 5, BLACK, F.GLOSS, 0.8, 0.17)
	k.bar(Vector3(-0.1, 0.22, 0.12), Vector3(-0.24, 0.02, 0.18), 0.024, BLACK)
	_tail(k, 0.66, 0.89, fine)
