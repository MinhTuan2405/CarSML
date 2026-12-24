extends RefCounted
## Đồ vật nhỏ trên phố, mỗi thứ là một `Kit` dựng sẵn để đóng dấu vào lưới của đoạn phố (`kit.stamp`).
## Gốc ở giữa đáy, mặt trước hướng +z. Dựng một lần, giữ lại dùng tiếp.

const Kit := preload("res://world/town/kit.gd")
const S := Kit.Surface
const F := Kit.Finish

## Hộp bao thùng rác, cho va chạm.
const BIN := Vector3(0.6, 1.04, 0.72)

const INOX := Color(0.8, 0.81, 0.82)
const WHITE := Color(0.88, 0.87, 0.84)
const DARK := Color(0.12, 0.12, 0.13)
const GREY := Color(0.5, 0.51, 0.52)
const RUST := Color(0.42, 0.27, 0.18)
const STOOLS := [Color(0.75, 0.1, 0.09), Color(0.08, 0.28, 0.62), Color(0.05, 0.42, 0.3)]

static var _made := {}


## Dựng sẵn hết. Gọi ở luồng chính trước khi dựng phố trong luồng phụ.
static func warm_up() -> void:
	for name: String in ["ac", "tank", "tank_up", "table", "stand", "cage", "tire", "bag", "carton", "bin", "meters", "splice", "lamp", "manhole", "drain", "basket", "bottles", "gas"]:
		get_kit(name)
	for i in STOOLS.size():
		get_kit("stool", i)
		get_kit("chair", i)
	for i in 5:
		get_kit("pot", i)


static func get_kit(name: String, variant := 0) -> Kit:
	var key := "%s%d" % [name, variant]
	if not _made.has(key):
		var k := Kit.new()
		# Callable không giữ đối tượng RefCounted, nên phải có biến giữ.
		var maker: RefCounted = new()
		var make := Callable(maker, "_" + name)
		if make.get_argument_count() == 2:
			make.call(k, variant)
		else:
			make.call(k)
		_made[key] = k
	return _made[key]


## Cục nóng điều hòa trên giá đỡ, lưng dựa tường tại z = 0.
func _ac(k: Kit) -> void:
	k.box(Vector3(-0.4, 0.06, 0.08), Vector3(0.4, 0.62, 0.38), S.PLAIN, Color(0.82, 0.81, 0.77), F.GLOSS)
	var ring := PackedVector3Array()
	for i in 14:
		var a := TAU * i / 14
		ring.append(Vector3(-0.1 + cos(a) * 0.23, 0.34 + sin(a) * 0.23, 0.386))
	k.cap(ring, S.PLAIN, Color(0.16, 0.17, 0.18))
	for i in 5:
		var y := 0.18 + i * 0.08
		var half := sqrt(maxf(0.0, 0.0529 - (y - 0.34) * (y - 0.34)))
		k.box(Vector3(-0.1 - half, y - 0.006, 0.386), Vector3(-0.1 + half, y + 0.006, 0.394), S.PLAIN, Color(0.6, 0.6, 0.58), F.MATTE, Kit.BACK)
	k.box(Vector3(0.2, 0.12, 0.38), Vector3(0.36, 0.56, 0.386), S.LOUVER, Color(0.75, 0.74, 0.7), F.MATTE, Kit.BACK)
	for x: float in [-0.28, 0.28]:
		k.box(Vector3(x - 0.02, 0.02, 0.0), Vector3(x + 0.02, 0.06, 0.42), S.PLAIN, RUST)
		k.bar(Vector3(x, -0.25, 0.01), Vector3(x, 0.03, 0.36), 0.025, RUST)
	k.tube(PackedVector3Array([Vector3(0.4, 0.2, 0.2), Vector3(0.5, 0.16, 0.12), Vector3(0.52, -0.3, 0.04), Vector3(0.5, -0.9, 0.03)]), PackedFloat32Array([0.022, 0.022, 0.022, 0.022]), 5, S.PLAIN, Color(0.78, 0.77, 0.72))


## Bồn nước inox nằm ngang trên chân.
func _tank(k: Kit) -> void:
	var rings := [[0.0, -0.86], [0.3, -0.84], [0.5, -0.74], [0.52, -0.5], [0.545, -0.48], [0.52, -0.46], [0.52, 0.0], [0.545, 0.02], [0.52, 0.04], [0.52, 0.5], [0.545, 0.52], [0.52, 0.54], [0.5, 0.74], [0.3, 0.84], [0.0, 0.86]]
	k.lathe(rings, 14, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, 1.0, 0)), S.PLAIN, INOX, F.METAL)
	k.lathe([[0.18, 0.0], [0.18, 0.1], [0.0, 0.12]], 10, Transform3D(Basis(), Vector3(0, 1.48, 0)), S.PLAIN, INOX, F.METAL)
	for x: float in [-0.55, 0.55]:
		for z: float in [-0.38, 0.38]:
			k.bar(Vector3(x, 0, z * 1.15), Vector3(x, 0.72, z), 0.05, GREY, F.METAL)
		k.box(Vector3(x - 0.03, 0.5, -0.42), Vector3(x + 0.03, 0.55, 0.42), S.PLAIN, GREY, F.METAL)


## Bồn inox đứng.
func _tank_up(k: Kit) -> void:
	k.lathe([[0.42, 0.35], [0.45, 0.4], [0.45, 0.8], [0.47, 0.82], [0.45, 0.84], [0.45, 1.25], [0.47, 1.27], [0.45, 1.29], [0.45, 1.6], [0.36, 1.78], [0.14, 1.86], [0.14, 1.94], [0.0, 1.95]], 14, Transform3D(), S.PLAIN, INOX, F.METAL)
	for a in 4:
		var p := Vector3(cos(a * PI / 2 + 0.78), 0, sin(a * PI / 2 + 0.78)) * 0.42
		k.bar(p * 1.1, p + Vector3.UP * 0.42, 0.045, GREY, F.METAL)


## Ghế nhựa thấp.
func _stool(k: Kit, i: int) -> void:
	var c: Color = STOOLS[i]
	k.box(Vector3(-0.14, 0.25, -0.14), Vector3(0.14, 0.28, 0.14), S.PLAIN, c, F.GLOSS)
	for x: float in [-1, 1]:
		for z: float in [-1, 1]:
			k.bar(Vector3(x * 0.155, 0, z * 0.155), Vector3(x * 0.115, 0.26, z * 0.115), 0.035, c, F.GLOSS)
	k.box(Vector3(-0.135, 0.12, -0.135), Vector3(0.135, 0.145, 0.135), S.PLAIN, c.darkened(0.15), F.GLOSS, Kit.ENDS)


## Ghế nhựa có tựa.
func _chair(k: Kit, i: int) -> void:
	var c: Color = STOOLS[i]
	k.box(Vector3(-0.2, 0.4, -0.2), Vector3(0.2, 0.43, 0.2), S.PLAIN, c, F.GLOSS)
	for x: float in [-1, 1]:
		k.bar(Vector3(x * 0.21, 0, 0.21), Vector3(x * 0.18, 0.41, 0.18), 0.035, c, F.GLOSS)
		k.bar(Vector3(x * 0.21, 0, -0.23), Vector3(x * 0.18, 0.85, -0.2), 0.035, c, F.GLOSS)
	k.box(Vector3(-0.18, 0.56, -0.21), Vector3(0.18, 0.85, -0.185), S.PLAIN, c, F.GLOSS)


## Bàn inox thấp.
func _table(k: Kit) -> void:
	k.box(Vector3(-0.4, 0.54, -0.28), Vector3(0.4, 0.57, 0.28), S.PLAIN, INOX, F.METAL)
	for x: float in [-1, 1]:
		for z: float in [-1, 1]:
			k.bar(Vector3(x * 0.34, 0, z * 0.22), Vector3(x * 0.34, 0.55, z * 0.22), 0.028, INOX, F.METAL)
	k.lathe([[0.03, 0.0], [0.035, 0.12], [0.02, 0.18]], 6, Transform3D(Basis(), Vector3(0.18, 0.57, 0.05)), S.PLAIN, Color(0.65, 0.12, 0.05), F.GLOSS)
	k.lathe([[0.05, 0.0], [0.05, 0.11], [0.0, 0.11]], 6, Transform3D(Basis(), Vector3(-0.15, 0.57, -0.08)), S.PLAIN, Color(0.85, 0.82, 0.7))


## Tủ kính bán hàng ăn: thân inox, trên là kính.
func _stand(k: Kit) -> void:
	k.box(Vector3(-0.65, 0.12, -0.3), Vector3(0.65, 0.85, 0.3), S.PLAIN, INOX, F.METAL, Kit.BOTTOM)
	k.box(Vector3(-0.62, 0.85, -0.27), Vector3(0.62, 1.4, 0.25), S.PLAIN, Color(0.28, 0.33, 0.34), F.GLASS, Kit.BOTTOM)
	for x: float in [-0.64, 0.64]:
		for z: float in [-0.28, 0.27]:
			k.bar(Vector3(x, 0.85, z), Vector3(x, 1.44, z), 0.028, INOX, F.METAL)
	k.box(Vector3(-0.67, 1.4, -0.31), Vector3(0.67, 1.45, 0.31), S.PLAIN, INOX, F.METAL)
	# Đồ ăn bày sau kính, dựng nhô sát mặt kính để thấy được.
	for i in 6:
		k.block(Vector3(-0.5 + i * 0.2, 0.98 + 0.03 * (i % 2), 0.255), Vector3(0.15, 0.12, 0.02), S.PLAIN, [Color(0.75, 0.5, 0.2), Color(0.7, 0.2, 0.12), Color(0.35, 0.5, 0.15)][i % 3])
	k.lathe([[0.24, 0.0], [0.26, 0.3], [0.26, 0.34], [0.05, 0.38], [0.0, 0.42]], 10, Transform3D(Basis(), Vector3(-1.0, 0.45, 0)), S.PLAIN, INOX, F.METAL)
	k.box(Vector3(-1.25, 0, -0.25), Vector3(-0.75, 0.45, 0.25), S.PLAIN, DARK, F.MATTE, Kit.BOTTOM)


## Lồng chim treo.
func _cage(k: Kit) -> void:
	for i in 10:
		var a := TAU * i / 10
		var p := Vector3(cos(a) * 0.16, 0, sin(a) * 0.16)
		k.bar(p, p + Vector3.UP * 0.26, 0.008, RUST)
		k.bar(p + Vector3.UP * 0.26, Vector3(0, 0.38, 0), 0.008, RUST)
	k.lathe([[0.0, 0.0], [0.17, 0.0], [0.17, 0.03]], 10, Transform3D(), S.PLAIN, RUST)


## Lốp xe máy nằm ngang, dày 10 cm.
func _tire(k: Kit) -> void:
	k.lathe([[0.2, 0.02], [0.27, 0.0], [0.3, 0.03], [0.3, 0.08], [0.27, 0.11], [0.2, 0.09], [0.19, 0.055], [0.2, 0.02]], 12, Transform3D(), S.PLAIN, Color(0.05, 0.05, 0.055))


## Bao xi măng, bao gạo.
func _bag(k: Kit) -> void:
	k.box(Vector3(-0.32, 0, -0.2), Vector3(0.32, 0.13, 0.2), S.CANVAS, Color(0.72, 0.69, 0.6))
	k.box(Vector3(-0.2, 0.13, -0.12), Vector3(0.2, 0.134, 0.12), S.PLAIN, Color(0.1, 0.3, 0.55), F.MATTE, Kit.BOTTOM)


func _carton(k: Kit) -> void:
	k.box(Vector3(-0.23, 0, -0.16), Vector3(0.23, 0.3, 0.16), S.PLAIN, Color(0.6, 0.45, 0.29), F.MATTE, Kit.BOTTOM)
	k.box(Vector3(-0.23, 0.299, -0.025), Vector3(0.23, 0.302, 0.025), S.PLAIN, Color(0.75, 0.66, 0.48), F.GLOSS, Kit.BOTTOM)


## Thùng rác nhựa 240 lít có bánh xe.
func _bin(k: Kit) -> void:
	var c := Color(0.08, 0.36, 0.17)
	var rings: Array[PackedVector3Array] = []
	for r: Array in [[0.08, 0.2, 0.22, 0.02], [0.1, 0.22, 0.25, 0.02], [0.94, 0.28, 0.33, 0.0]]:
		rings.append(_rounded(r[0], r[1], r[2], r[3]))
	k.loft(rings, S.PLAIN, c, F.GLOSS)
	k.box(Vector3(-0.3, 0.94, -0.36), Vector3(0.3, 1.0, 0.36), S.PLAIN, c.darkened(0.1), F.GLOSS)
	k.box(Vector3(-0.27, 1.0, -0.3), Vector3(0.27, 1.04, 0.32), S.PLAIN, c, F.GLOSS, Kit.BOTTOM)
	k.bar(Vector3(-0.24, 0.98, -0.42), Vector3(0.24, 0.98, -0.42), 0.035, c.darkened(0.2))
	for x: float in [-0.24, 0.24]:
		k.lathe([[0.0, -0.03], [0.1, -0.03], [0.1, 0.03], [0.0, 0.03]], 10, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(x, 0.1, -0.24)), S.PLAIN, DARK)


func _rounded(y: float, half_x: float, half_z: float, lean: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in 12:
		var a := -TAU * i / 12
		var c := cos(a)
		var s := sin(a)
		ring.append(Vector3(signf(c) * pow(absf(c), 0.45) * half_x, y, signf(s) * pow(absf(s), 0.45) * half_z + lean))
	return ring


## Cụm hộp công tơ điện treo trên cột, lưng tại z = 0.
func _meters(k: Kit) -> void:
	k.box(Vector3(-0.36, -0.03, 0.0), Vector3(0.36, 0.0, 0.05), S.PLAIN, GREY, F.METAL)
	k.box(Vector3(-0.36, 1.12, 0.0), Vector3(0.36, 1.15, 0.05), S.PLAIN, GREY, F.METAL)
	for row in 2:
		for i in 2:
			var x := -0.35 + i * 0.36
			var y := 0.02 + row * 0.56
			var c := Color(0.72, 0.72, 0.68).darkened(0.12 * ((row + i) % 2))
			k.box(Vector3(x, y, 0.03), Vector3(x + 0.33, y + 0.5, 0.25), S.PLAIN, c)
			k.box(Vector3(x + 0.07, y + 0.24, 0.25), Vector3(x + 0.26, y + 0.42, 0.256), S.PLAIN, Color(0.15, 0.17, 0.18), F.GLASS, Kit.BACK)
			k.box(Vector3(x + 0.1, y + 0.08, 0.25), Vector3(x + 0.22, y + 0.15, 0.254), S.PLAIN, Color(0.75, 0.62, 0.1), F.MATTE, Kit.BACK)
	for i in 5:
		var x := -0.28 + i * 0.14
		k.tube(PackedVector3Array([Vector3(x, 0.02, 0.14), Vector3(x * 0.8, -0.25 - 0.05 * (i % 3), 0.16), Vector3(x * 0.3, -0.12, 0.05), Vector3(x * 0.2, 1.6, 0.03)]), PackedFloat32Array([0.013, 0.013, 0.013, 0.013]), 4, S.PLAIN, DARK)


## Măng xông cáp viễn thông: ống đen treo dưới bó dây.
func _splice(k: Kit) -> void:
	k.lathe([[0.0, -0.28], [0.05, -0.27], [0.075, -0.2], [0.075, 0.2], [0.05, 0.27], [0.0, 0.28]], 8, Transform3D(Basis(Vector3.BACK, PI / 2), Vector3.ZERO), S.PLAIN, DARK)


## Cần đèn đường gắn vào cột tại gốc, vươn ra +z.
func _lamp(k: Kit) -> void:
	k.tube(PackedVector3Array([Vector3(0, 0, 0.0), Vector3(0, 0.35, 0.25), Vector3(0, 0.75, 1.0), Vector3(0, 0.92, 2.0)]), PackedFloat32Array([0.035, 0.035, 0.032, 0.03]), 6, S.PLAIN, GREY, F.METAL)
	k.box(Vector3(-0.13, 0.87, 1.9), Vector3(0.13, 0.96, 2.55), S.PLAIN, Color(0.42, 0.44, 0.46), F.GLOSS)
	k.box(Vector3(-0.1, 0.855, 2.1), Vector3(0.1, 0.87, 2.5), S.PLAIN, Color(0.9, 0.9, 0.85), F.GLOSS, Kit.TOP)
	k.box(Vector3(-0.14, -0.06, -0.02), Vector3(0.14, 0.06, 0.03), S.PLAIN, GREY, F.METAL)


func _manhole(k: Kit) -> void:
	k.box(Vector3(-0.45, 0, -0.45), Vector3(0.45, 0.012, 0.45), S.KERB, Color(0.62, 0.6, 0.57), F.MATTE, Kit.BOTTOM)
	k.box(Vector3(-0.35, 0.012, -0.35), Vector3(0.35, 0.02, 0.35), S.PLAIN, Color(0.25, 0.24, 0.23), F.GLOSS, Kit.BOTTOM)
	for i in 6:
		k.box(Vector3(-0.31, 0.02, -0.3 + i * 0.11), Vector3(0.31, 0.027, -0.26 + i * 0.11), S.PLAIN, Color(0.36, 0.34, 0.32), F.GLOSS, Kit.BOTTOM)


## Hố ga thu nước sát bó vỉa: khung gang và song chắn, nằm trên mặt đường.
func _drain(k: Kit) -> void:
	k.box(Vector3(-0.45, 0, -0.17), Vector3(0.45, 0.008, 0.17), S.PLAIN, Color(0.03, 0.03, 0.03), F.MATTE, Kit.BOTTOM)
	for z: float in [-0.17, 0.14]:
		k.box(Vector3(-0.45, 0.0, z), Vector3(0.45, 0.02, z + 0.03), S.PLAIN, Color(0.3, 0.28, 0.26), F.GLOSS, Kit.BOTTOM)
	for i in 13:
		var x := -0.45 + i * 0.0725
		k.box(Vector3(x, 0.0, -0.15), Vector3(x + 0.03, 0.018, 0.15), S.PLAIN, Color(0.3, 0.28, 0.26), F.GLOSS, Kit.BOTTOM)


func _basket(k: Kit) -> void:
	k.lathe([[0.17, 0.0], [0.25, 0.22], [0.27, 0.22]], 10, Transform3D(), S.CANVAS, Color(0.62, 0.47, 0.26))
	k.lathe([[0.25, 0.2], [0.18, 0.28], [0.0, 0.33]], 10, Transform3D(), S.PLAIN, Color(0.72, 0.42, 0.1))


## Két nước ngọt.
func _bottles(k: Kit) -> void:
	k.box(Vector3(-0.21, 0, -0.15), Vector3(0.21, 0.2, 0.15), S.PLAIN, Color(0.72, 0.1, 0.08), F.GLOSS, Kit.BOTTOM)
	for x in 4:
		for z in 3:
			k.lathe([[0.034, 0.2], [0.03, 0.24], [0.013, 0.29]], 5, Transform3D(Basis(), Vector3(-0.15 + x * 0.1, 0, -0.1 + z * 0.1)), S.PLAIN, Color(0.12, 0.3, 0.14), F.GLASS)


func _gas(k: Kit) -> void:
	k.lathe([[0.13, 0.0], [0.15, 0.05], [0.15, 0.42], [0.1, 0.52], [0.05, 0.53], [0.05, 0.6], [0.0, 0.6]], 10, Transform3D(), S.PLAIN, Color(0.6, 0.6, 0.62), F.GLOSS)


## Chậu cây: phần chậu. Lá do `plant` thêm vào lưới lá.
func _pot(k: Kit, i: int) -> void:
	var c: Color = [Color(0.55, 0.28, 0.17), Color(0.75, 0.74, 0.7), Color(0.16, 0.24, 0.42), Color(0.42, 0.4, 0.38), Color(0.6, 0.35, 0.22)][i]
	var r := 0.14 + 0.03 * (i % 3)
	k.lathe([[r * 0.65, 0.0], [r * 0.95, r * 1.5], [r * 1.12, r * 1.5], [r * 1.12, r * 1.75], [r * 0.92, r * 1.75], [r * 0.85, r * 1.55], [0.0, r * 1.6]], 10, Transform3D(), S.PLAIN if i % 2 else S.KERB, c, F.GLOSS if i == 2 else F.MATTE)


## Thêm cây cảnh vào lưới lá: ba phiến chéo nhau. `kind`: 0 lá dài, 1 bụi lá, 2 hoa giấy.
static func plant(leaves: Kit, at: Vector3, size: float, kind: int, turn: float, color := Color.WHITE) -> void:
	var cell: Vector2 = [Vector2(0.0, 0.5), Vector2(0.0, 0.0), Vector2(0.5, 0.5)][kind]
	var low := 0.0 if kind == 0 else -0.25
	for i in 3:
		var side := Vector3.RIGHT.rotated(Vector3.UP, turn + i * PI / 3) * size / 2
		leaves.picture(at - side + Vector3.UP * low * size, at + side + Vector3.UP * low * size, at + side + Vector3.UP * (low + 1.0) * size,
			at - side + Vector3.UP * (low + 1.0) * size, Rect2(cell, Vector2(0.5, 0.5)), color)
