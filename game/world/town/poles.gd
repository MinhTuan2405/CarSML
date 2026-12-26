extends RefCounted
## Cột điện bê tông ly tâm và dây: xà, sứ, hộp công tơ, cuộn cáp thừa, bó dây viễn thông chùng, dây vào từng nhà.

const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface
const F := Kit.Finish

const HEIGHT := 9.2
const FOOT := 0.19
const TIP := 0.12
const CONCRETE := Color(0.8, 0.78, 0.73)
const CABLE := Color(0.05, 0.05, 0.055)
## Số dây hạ thế trên xà và số dây viễn thông dưới thấp, nối từ cột này sang cột kia.
const POWER := 4
const TELECOM := 13


## Điểm mắc dây của cột tại `at`, trong hệ ngoài: {power: [Vector3], telecom: [Vector3]}. Lấy số ngẫu nhiên trước mọi thứ khác của cột, nên gọi
## riêng với cùng seed thì ra đúng các điểm mà `add_pole` dùng.
static func sockets(at: Transform3D, rng: RandomNumberGenerator) -> Dictionary:
	var power := []
	for i in POWER:
		power.append(at * Vector3(0, HEIGHT - 0.35 + 0.05 + 0.12, -0.65 + i * 0.43))
	# Bó dây viễn thông mắc quanh cột, cao thấp lộn xộn.
	var telecom := []
	for i in TELECOM:
		var a := rng.randf_range(-1.3, 1.3)
		telecom.append(at * (Vector3(rng.randf_range(-0.05, 0.05), rng.randf_range(5.35, 6.7), 0.0) + Vector3(sin(a) * 0.05, 0, cos(a) * 0.2)))
	return {"power": power, "telecom": telecom}


## Một cột tại `at` (gốc ở mặt vỉa hè, +z ra đường). Trả các điểm mắc dây như `sockets`.
static func add_pole(base: Kit, detail: Kit, pictures: Kit, wires: Kit, at: Transform3D, rng: RandomNumberGenerator, lamp := true) -> Dictionary:
	var ends := sockets(at, rng)
	var telecom: Array = ends.telecom
	var k := Kit.new()
	k.tube(PackedVector3Array([Vector3(0, -0.05, 0), Vector3(0, HEIGHT * 0.5, 0), Vector3(0, HEIGHT, 0)]), PackedFloat32Array([FOOT, (FOOT + TIP) / 2, TIP]), 12, S.CONCRETE, CONCRETE)
	k.box(Vector3(-0.33, 0, -0.33), Vector3(0.33, 0.12, 0.33), S.KERB, CONCRETE.darkened(0.1), F.MATTE, Kit.BOTTOM)
	# Hai tầng xà sắt ngang đường, sứ trên xà.
	for y: float in [HEIGHT - 0.35, HEIGHT - 1.25]:
		k.box(Vector3(-0.045, y - 0.045, -0.75), Vector3(0.045, y + 0.045, 0.75), S.PLAIN, Color(0.42, 0.43, 0.43), F.METAL)
		k.bar(Vector3(0, y - 0.45, 0.1), Vector3(0, y, 0.6), 0.04, Color(0.42, 0.43, 0.43), F.METAL)
		k.bar(Vector3(0, y - 0.45, -0.1), Vector3(0, y, -0.6), 0.04, Color(0.42, 0.43, 0.43), F.METAL)
	base.stamp(k, at)
	var fine := Kit.new()
	for i in POWER:
		var p := Vector3(0, HEIGHT - 0.35 + 0.05, -0.65 + i * 0.43)
		fine.lathe([[0.03, 0.0], [0.05, 0.03], [0.035, 0.06], [0.05, 0.09], [0.03, 0.13], [0.0, 0.14]], 7, Transform3D(Basis(), p), S.PLAIN, Color(0.45, 0.2, 0.12), F.GLOSS)
	if rng.randf() < 0.75:
		fine.stamp(Props.get_kit("meters"), Transform3D(Basis(Vector3.UP, PI * 0.5 * (1 if rng.randf() < 0.5 else -1)), Vector3(0, rng.randf_range(2.35, 2.9), 0)).translated_local(Vector3(0, 0, FOOT - 0.02)))
	# Ống luồn cáp ngầm chạy dọc thân cột, đai thép.
	for x: float in [-0.08, 0.06]:
		fine.bar(Vector3(x, 0.0, -FOOT - 0.02), Vector3(x * 0.7, 5.6, -FOOT + 0.02), 0.05, Color(0.2, 0.2, 0.21))
	for y: float in [1.9, 3.4, 4.8, 6.0]:
		fine.lathe([[FOOT - y * 0.0076 + 0.012, 0.0], [FOOT - y * 0.0076 + 0.011, 0.05]], 12, Transform3D(Basis(), Vector3(0, y, 0)), S.PLAIN, Color(0.55, 0.56, 0.57), F.METAL)
	if lamp:
		base.stamp(Props.get_kit("lamp"), at * Transform3D(Basis(), Vector3(0, 7.2, 0.1)))
	detail.stamp(fine, at)
	# Cuộn cáp thừa buộc trên cột: vài vòng tròn méo chồng nhau, và những đầu dây buông.
	for c in rng.randi_range(2, 4):
		var middle := Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(4.6, 5.6), 0.22 + 0.03 * c)
		var radius := rng.randf_range(0.2, 0.36)
		for loop in 4:
			var ring := PackedVector3Array()
			var tilt := rng.randf_range(-0.2, 0.2)
			for i in 15:
				var a := TAU * i / 14
				ring.append(at * (middle + Vector3(cos(a) * radius * (1 + 0.05 * loop), sin(a) * radius * 1.25 - 0.02 * loop, 0.02 * loop + sin(a) * tilt * 0.2)))
			add_wire(wires, ring, 0.008)
	# Bó cáp to chạy dọc thân cột từ chùm dây xuống tủ, vài sợi bung ra ngoài.
	for i in 6:
		var path := PackedVector3Array()
		var out := rng.randf_range(0.0, 0.03) + (0.07 if i == 5 else 0.0)
		var beside := rng.randf_range(0.03, 0.13) * (1 if rng.randf() < 0.7 else -1)
		for n in 12:
			var t := n / 11.0
			var y := lerpf(6.2, rng.randf_range(0.3, 0.5), t)
			# Hai đầu bó chụm sát thân cột.
			var loose := sin(t * PI)
			path.append(at * Vector3(lerpf(beside * 0.5, beside, loose) + sin(t * 7.0 + i * 1.7) * 0.03 * loose, y, FOOT - 0.01 + out * loose * (1.0 + 1.5 * absf(sin(t * 6.0 + i)))))
		add_wire(wires, path, rng.randf_range(0.013, 0.026))
	for i in rng.randi_range(5, 9):
		var from: Vector3 = telecom[posmod(rng.randi(), TELECOM)]
		var foot := Vector3(rng.randf_range(-0.14, 0.14), rng.randf_range(2.6, 4.4), rng.randf_range(0.17, 0.2))
		var path := PackedVector3Array()
		for n in 9:
			var t := n / 8.0
			path.append(from.lerp(at * foot, t) + at.basis * (Vector3(sin(t * 5.0 + i) * 0.09, 0, sin(t * PI) * 0.12)))
		add_wire(wires, path, rng.randf_range(0.006, 0.011))
	# Tờ rơi quảng cáo dán ngang tầm mắt.
	var posters := Materials.signs("poster")
	for i in rng.randi_range(1, 3):
		var y := 1.25 + i * 0.35
		var z := FOOT - 0.002 * y + 0.006
		var w := 0.13
		var turn := at * Transform3D(Basis(Vector3.UP, rng.randf_range(-0.9, 0.9)), Vector3.ZERO)
		pictures.picture(turn * Vector3(-w, y, z), turn * Vector3(w, y, z), turn * Vector3(w, y + 0.18, z), turn * Vector3(-w, y + 0.18, z), posters[posmod(rng.randi(), posters.size())].rect)
	return ends


## Mắc dây giữa hai cột: dây điện căng, dây viễn thông mỗi sợi chùng một kiểu, vài sợi xoắn vào nhau.
## Có `detail` thì treo măng sông cáp vào sợi to, sát hai cột: chỉ nơi thật sự có dây.
static func link(wires: Kit, a: Dictionary, b: Dictionary, rng: RandomNumberGenerator, detail: Kit = null) -> void:
	var span: float = a.power[0].distance_to(b.power[0])
	for i in POWER:
		add_span(wires, a.power[i], b.power[i], span * rng.randf_range(0.012, 0.018), 0.011)
	var common := span * 0.022
	for i in TELECOM:
		var sag := common + span * absf(rng.randfn(0.0, 0.011))
		var thick := 0.008
		if i < 3:
			thick = 0.018
			sag = common * 1.1
		var to: Vector3 = b.telecom[posmod(i + 1, TELECOM) if i & 3 == 0 else i]
		add_span(wires, a.telecom[i], to, sag, thick, rng.randf_range(0.0, 0.05), i)
		if detail and i < 2:
			var t := rng.randf_range(0.5, 1.4) / span
			t = t if i == 0 else 1.0 - t
			var ahead := (_on_span(a.telecom[i], to, sag, t + 0.01) - _on_span(a.telecom[i], to, sag, t - 0.01)).normalized()
			var side := ahead.cross(Vector3.UP).normalized()
			detail.stamp(Props.get_kit("splice"), Transform3D(Basis(ahead, side.cross(ahead), side), _on_span(a.telecom[i], to, sag, t)))


static func _on_span(a: Vector3, b: Vector3, sag: float, t: float) -> Vector3:
	return a.lerp(b, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)


## Một sợi chùng `sag` mét ở giữa. `wobble`: lượn ngang, để bó dây không đều như kẻ chỉ.
static func add_span(wires: Kit, a: Vector3, b: Vector3, sag: float, radius: float, wobble := 0.0, turn := 0) -> void:
	var count := clampi(int(a.distance_to(b) / 2.6), 5, 16)
	var side := (b - a).cross(Vector3.UP).normalized()
	var path := PackedVector3Array()
	for i in count + 1:
		var t := float(i) / count
		path.append(_on_span(a, b, sag, t) + side * sin(t * 9.0 + turn) * wobble * sin(t * PI))
	add_wire(wires, path, radius)


## Dây qua các điểm. Đỉnh nằm ở lõi dây, NORMAL là hướng tỏa ra, wire.gdshader mới nở dây tới bán kính.
static func add_wire(wires: Kit, path: PackedVector3Array, radius: float) -> void:
	const SIDES := 3
	var rings: Array[PackedVector3Array] = []
	for i in path.size():
		var ahead := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
		var right := ahead.cross(Vector3.UP if absf(ahead.y) < 0.95 else Vector3.RIGHT).normalized()
		var up := right.cross(ahead)
		var ring := PackedVector3Array()
		for n in SIDES:
			var a := TAU * n / SIDES
			ring.append(right * cos(a) + up * sin(a))
		rings.append(ring)
	var kind := Vector2(radius, 0)
	var kinds := PackedVector2Array([kind, kind, kind, kind])
	var colors := PackedColorArray([CABLE, CABLE, CABLE, CABLE])
	var uv := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	for i in path.size() - 1:
		for n in SIDES:
			var m := posmod(n + 1, SIDES)
			wires.points.append_array(PackedVector3Array([path[i], path[i], path[i + 1], path[i + 1]]))
			wires.normals.append_array(PackedVector3Array([rings[i][n], rings[i][m], rings[i + 1][m], rings[i + 1][n]]))
			wires.uvs.append_array(uv)
			wires.kinds.append_array(kinds)
			wires.colors.append_array(colors)
