extends RefCounted
## Đồ của một ngã tư: góc vỉa hè bo tròn, vạch đi bộ, vạch dừng, cột đèn tín hiệu, biển tên phố.
## Tất cả nhận khung `at`: gốc trên mặt đường, dựng vào các `Kit` của người gọi. Ở đây chỉ có hình: `lit` rỗng thì mọi bóng tối, còn
## bóng sáng theo chu kỳ do world/signs/signals.gd đặt vào các tâm bóng mà `add_signal` trả về.

const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const Strip := preload("res://world/town/strip.gd")
const Materials := preload("res://world/town/materials.gd")
const Solids := preload("res://world/solids.gd")
const S := Kit.Surface
const F := Kit.Finish

## Bán kính cột biển tên phố.
const NAME_POST := 0.035
const PAINT := Vector2(1.0, 0.0)
const PAINT_HEIGHT := 0.012
const LENSES := {"red": Color(1.0, 0.1, 0.05), "yellow": Color(1.0, 0.62, 0.05), "green": Color(0.05, 0.95, 0.45)}


## Góc vỉa hè giữa hai phố vuông góc. `at`: gốc ở giao điểm của hai đường bó vỉa kéo dài, x dọc phố này, -z dọc phố kia,
## vỉa hè nằm ở phần tư x > 0, z < 0. `walk_x`, `walk_z`: bề rộng vỉa hè của phố chạy dọc x và phố chạy dọc z.
## Trả các hình va chạm theo khuôn của world/solids.gd.
static func add_corner(k: Kit, at: Transform3D, radius: float, walk_x: float, walk_z: float) -> Array[Array]:
	const STEPS := 10
	var frames: Array[Transform3D] = []
	var center := Vector3(radius, 0, -radius)
	for i in STEPS + 1:
		# Từ điểm tiếp giáp trên phố z tới điểm tiếp giáp trên phố x, nhà nằm phía -z của khung.
		var a := lerpf(PI, PI * 1.5, float(i) / STEPS)
		var out := Vector3(cos(a), 0, -sin(a))
		var side := Vector3.UP.cross(out)
		frames.append(at * Transform3D(Basis(side, Vector3.UP, out), center + out * radius))
	Strip.add_curb(k, frames, Strip.CURB_WIDTH)
	# Phần lát gạch từ mép trong của bó vỉa tới góc nhà.
	var corner := Vector3(walk_z + 0.3, 0, -walk_x - 0.3)
	var lift := Vector3.UP * (Strip.CURB - 0.004)
	var rim := PackedVector3Array([at * (Vector3(corner.x, 0, -radius) + lift)])
	for f in frames:
		rim.append(f * (Vector3(0, 0, -Strip.CURB_WIDTH) + lift))
	rim.append(at * (Vector3(radius, 0, corner.z) + lift))
	k.ao = 0.85
	for i in rim.size() - 1:
		var n := at * (corner + lift)
		k.quad(rim[i], rim[i + 1], n, n, S.PAVING, Color.WHITE)
	k.ao = 1.0
	var solids: Array[Array] = []
	for i in STEPS:
		var hull := PackedVector3Array()
		for f: Transform3D in [frames[i], frames[i + 1]]:
			for p: Vector3 in [Vector3(0, -0.4, 0), Vector3(0, 0, 0), Vector3(0, Strip.CURB, -0.1)]:
				hull.append(f * p)
		hull.append(at * (corner + Vector3.UP * Strip.CURB))
		hull.append(at * (corner + Vector3.DOWN * 0.4))
		solids.append([hull, Transform3D.IDENTITY])
	return solids


## Một mảng sơn hình chữ nhật trên mặt đường.
static func add_paint(k: Kit, at: Transform3D, center: Vector2, size: Vector2) -> void:
	var h := size / 2
	var p := func(x: float, z: float) -> Vector3: return at * Vector3(center.x + x, PAINT_HEIGHT, center.y + z)
	k.quad(p.call(-h.x, h.y), p.call(h.x, h.y), p.call(h.x, -h.y), p.call(-h.x, -h.y), 0, Color.WHITE)
	for i in range(k.kinds.size() - 4, k.kinds.size()):
		k.kinds[i] = PAINT


## Vạch cho một nhánh: vạch đi bộ ngang đường và vạch dừng của chiều đi vào ngã tư.
## `at`: gốc ở tim đường ngay mép ngã tư, +z đi ra xa ngã tư. `half`: nửa bề rộng mặt đường.
static func add_markings(k: Kit, at: Transform3D, half: float, length: float) -> void:
	const STRIPE := 0.45
	const LONG := 3.2
	var x := -half + 0.65
	while x < half - 0.5:
		add_paint(k, at, Vector2(x, 0.9 + LONG / 2), Vector2(STRIPE, LONG))
		x += STRIPE * 2.05
	var stop := 0.9 + LONG + 1.1
	# Xe đi bên phải: người đi vào ngã tư nhìn theo -z nên làn của họ ở x > 0.
	add_paint(k, at, Vector2(half / 2 + 0.05, stop), Vector2(half - 0.5, 0.32))
	# Vạch liền sát ngã tư, rồi vạch đứt.
	add_paint(k, at, Vector2(0, stop + 9.0), Vector2(0.14, 18.0))
	var z := stop + 20.0
	while z < length:
		add_paint(k, at, Vector2(0, z + 1.5), Vector2(0.14, 3.0))
		z += 7.5


## Cột đèn tín hiệu: cụm đèn trên cần vươn ra đường và cụm nhỏ ngang tầm mắt. `at`: gốc trên vỉa hè, +z ra đường,
## người lái tới từ phía +x. `lit`: màu đang sáng, rỗng là tắt cả. Trả {màu: [Vector3]}: tâm các bóng.
static func add_signal(k: Kit, at: Transform3D, reach: float, lit: String) -> Dictionary:
	const GREY := Color(0.62, 0.64, 0.65)
	var post := Kit.new()
	post.tube(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 3.0, 0), Vector3(0, 6.1, 0)]), PackedFloat32Array([0.11, 0.095, 0.075]), 12, S.PLAIN, GREY, F.METAL)
	post.box(Vector3(-0.24, 0, -0.24), Vector3(0.24, 0.05, 0.24), S.PLAIN, GREY, F.METAL)
	post.tube(PackedVector3Array([Vector3(0, 5.55, 0), Vector3(0, 5.95, reach * 0.4), Vector3(0, 6.05, reach)]), PackedFloat32Array([0.07, 0.055, 0.045]), 8, S.PLAIN, GREY, F.METAL)
	post.bar(Vector3(0, 6.05, 0.0), Vector3(0, 5.95, reach * 0.45), 0.025, GREY, F.METAL)
	# Tủ điều khiển treo thân cột.
	post.box(Vector3(-0.17, 1.2, -0.34), Vector3(0.17, 1.85, -0.09), S.PLAIN, Color(0.7, 0.71, 0.68), F.GLOSS)
	var spots := {"red": [], "yellow": [], "green": []}
	_head(post, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 5.85, reach - 0.25)), 0.15, lit, spots)
	_head(post, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.14, 3.15, 0)), 0.15, lit, spots)
	# Bảng đếm giây cạnh cụm trên.
	post.box(Vector3(0.0, 5.7, reach - 1.15), Vector3(0.12, 6.2, reach - 0.6), S.PLAIN, Color(0.05, 0.05, 0.055), F.GLOSS)
	k.stamp(post, at)
	for name: String in spots:
		spots[name] = spots[name].map(func(p: Vector3) -> Vector3: return at * p)
	return spots


## Cột đèn nhắc lại, thấp, không có cần vươn. Khung và giá trị trả về như `add_signal`.
static func add_repeater(k: Kit, at: Transform3D, lit: String) -> Dictionary:
	const GREY := Color(0.62, 0.64, 0.65)
	var post := Kit.new()
	post.tube(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 3.9, 0)]), PackedFloat32Array([0.075, 0.06]), 10, S.PLAIN, GREY, F.METAL)
	post.box(Vector3(-0.18, 0, -0.18), Vector3(0.18, 0.04, 0.18), S.PLAIN, GREY, F.METAL)
	var spots := {"red": [], "yellow": [], "green": []}
	_head(post, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 3.3, 0)), 0.15, lit, spots)
	k.stamp(post, at)
	for name: String in spots:
		spots[name] = spots[name].map(func(p: Vector3) -> Vector3: return at * p)
	return spots


## Thêm một cụm chưa bật (thí dụ mũi tên rẽ trái), mặt đèn hướng +z của `at`; tâm các bóng ghi vào `spots`.
static func add_head(k: Kit, at: Transform3D, radius: float, spots: Dictionary) -> void:
	_head(k, at, radius, "", spots)


## Cụm ba bóng dọc, mặt đèn hướng +z của `at`.
static func _head(k: Kit, at: Transform3D, radius: float, lit: String, spots: Dictionary) -> void:
	const CASE := Color(0.045, 0.05, 0.05)
	var step := radius * 2.35
	var tall := step * 1.5 + 0.03
	var head := Kit.new()
	head.box(Vector3(-radius - 0.05, -tall, -0.12), Vector3(radius + 0.05, tall, 0.04), S.PLAIN, CASE, F.GLOSS)
	# Tấm nền đen viền trắng quanh cụm đèn.
	head.box(Vector3(-radius - 0.15, -tall - 0.1, -0.1), Vector3(radius + 0.15, tall + 0.1, -0.085), S.PLAIN, CASE, F.GLOSS)
	var i := 0
	for name: String in LENSES:
		var c := Vector3(0, step * (1 - i), 0.045)
		var on := name == lit
		var color: Color = LENSES[name]
		head.lathe([[radius, 0.0], [radius * 0.8, 0.02], [0.0, 0.035]], 18, Transform3D(Basis(Vector3.RIGHT, PI / 2), c), S.PLAIN, color if on else color.darkened(0.82), F.LIGHT if on else F.GLASS)
		# Chụp che nắng nửa trên.
		var rings: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
		for n in 9:
			var a := lerpf(-0.25, PI + 0.25, n / 8.0)
			var p := Vector3(cos(a), sin(a), 0) * (radius + 0.02)
			rings[0].append(c + p)
			rings[1].append(c + p + Vector3(0, 0, 0.2 * (0.35 + 0.65 * maxf(0.0, sin(a)))))
		for n in 8:
			head.sheet(rings[0][n + 1], rings[0][n], rings[1][n], rings[1][n + 1], S.PLAIN, CASE, F.GLOSS, 0.5)
		spots[name].append(at * c)
		i += 1
	k.stamp(head, at)


## Cột biển tên phố: hai biển vuông góc. `at`: gốc trên vỉa hè; biển thứ nhất nằm dọc trục x, biển thứ hai dọc trục z.
## Trả hình va chạm của cột.
static func add_street_names(k: Kit, pictures: Kit, at: Transform3D, along_x: String, along_z: String) -> Array:
	const GREY := Color(0.55, 0.57, 0.58)
	var post := Kit.new()
	post.tube(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 2.95, 0)]), PackedFloat32Array([NAME_POST, NAME_POST]), 8, S.PLAIN, GREY, F.METAL)
	post.lathe([[0.05, 0.0], [0.05, 0.03], [0.0, 0.05]], 8, Transform3D(Basis(), Vector3(0, 2.95, 0)), S.PLAIN, GREY, F.METAL)
	var plates := Kit.new()
	for i in 2:
		var rect := Materials.picture_of("street", along_z if i else along_x)
		var turn := Transform3D(Basis(Vector3.UP, PI / 2 * i), Vector3(0, 2.68 - 0.3 * i, 0))
		var w := 0.4
		var h := 0.125
		var shift := Vector3(0.44, 0, 0)
		post.frame = turn
		post.box(shift + Vector3(-w, -h, -0.008), shift + Vector3(w, h, 0.008), S.PLAIN, Color(0.05, 0.22, 0.55), F.GLOSS)
		post.frame = Transform3D.IDENTITY
		for d: float in [1.0, -1.0]:
			var z := 0.0095 * d
			var x := w * d
			plates.picture(turn * (shift + Vector3(-x, -h, z)), turn * (shift + Vector3(x, -h, z)), turn * (shift + Vector3(x, h, z)), turn * (shift + Vector3(-x, h, z)), rect)
	k.stamp(post, at)
	pictures.stamp(plates, at)
	return Solids.pole(NAME_POST, 2.95, at)
