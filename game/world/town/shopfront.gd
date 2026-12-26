extends RefCounted
## Tầng trệt của một nhà: cửa hàng mở, cửa cuốn, cửa xếp, mặt kính hay cổng sắt; mái hiên, biển hiệu và hàng bày trong ngoài.

const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const HousePlan := preload("res://world/town/house_plan.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface
const F := Kit.Finish

const ROOM := 3.6
const SIDE := 0.26
const LAMP := Color(1.0, 0.97, 0.88)
const GOODS := [Color("c43a30"), Color("e0b23a"), Color("2f6ea6"), Color("3d8a4e"), Color("e9e4d6"), Color("d97b33"), Color("7a4a8c")]

var _h: RefCounted
var _p: HousePlan.Typed
var _rng: RandomNumberGenerator
var _w: float
var _base: Kit
var _detail: Kit
## Ô cửa: từ mép trái, mép phải tới độ cao này.
var _l := 0.0
var _r := 0.0
var _t := 0.0


func _init(house: RefCounted, plan: HousePlan.Typed, rng: RandomNumberGenerator, width: float) -> void:
	_h = house
	_p = plan
	_rng = rng
	_w = width
	_base = house.base
	_detail = house.detail
	_l = SIDE
	_r = width - SIDE
	_t = plan.ground_height - 0.75


func build(number: Dictionary) -> void:
	var opening := Rect2(_l, 0.0, _r - _l, _t)
	var surface: int = S.TILE if posmod(_p.seed, 3) == 0 else S.PLASTER
	_base.ao = 0.85
	_h.wall(0, _w, 0, _p.ground_height, 0, [opening], surface, _p.wall if surface == S.PLASTER else _p.trim, 0.2)
	match _p.ground:
		"mo":
			_room()
			_roller(_t - 0.02, _t - 0.3)
		"nua_cuon":
			_room()
			_roller(_t, _t * _rng.randf_range(0.45, 0.65))
		"cuon":
			_roller(_t, 0.03)
			_notice()
		"xep":
			_folding_gate()
		"kinh":
			_glass_front()
		"cong":
			_iron_gate()
	_base.ao = 1.0
	var shop: bool = _p.shop != ""
	var out := _sign() if shop else 0.0
	if _p.cover != "" and (shop or _rng.randf() < 0.5):
		_cover(out)
	if _p.blade:
		_blade()
	if number:
		_h.pictures.picture(Vector3(0.05, 2.2, 0.012), Vector3(0.21, 2.2, 0.012), Vector3(0.21, 2.31, 0.012), Vector3(0.05, 2.31, 0.012), number.rect)
	# Bậc thềm và dốc dắt xe.
	_base.box(Vector3(_l, -0.02, -0.2), Vector3(_r, 0.06, 0.12), S.FLOOR, Color(0.72, 0.6, 0.52), F.MATTE, Kit.BACK | Kit.BOTTOM)
	_detail.quad(Vector3(_w / 2 - 0.35, 0.0, 0.5), Vector3(_w / 2 + 0.35, 0.0, 0.5), Vector3(_w / 2 + 0.35, 0.07, 0.1), Vector3(_w / 2 - 0.35, 0.07, 0.1), S.PLAIN, Color(0.4, 0.36, 0.33), F.GLOSS)
	if _rng.randf() < 0.6:
		_detail.tube(PackedVector3Array([Vector3(_w - 0.1, 0.1, 0.06), Vector3(_w - 0.1, _p.tall(), 0.06)]), PackedFloat32Array([0.045, 0.045]), 6, S.PLAIN, Color(0.66, 0.66, 0.63))


func _roller(top: float, bottom: float) -> void:
	var c: Color = _p.metal
	var z := -0.14
	_base.quad(Vector3(_l, bottom, z), Vector3(_r, bottom, z), Vector3(_r, top, z), Vector3(_l, top, z), S.SHUTTER, c, F.GLOSS)
	_base.box(Vector3(_l, bottom - 0.03, z - 0.02), Vector3(_r, bottom + 0.05, z + 0.03), S.PLAIN, c.darkened(0.25), F.GLOSS, Kit.LEFT | Kit.RIGHT)
	for x: float in [_l, _r - 0.07]:
		_detail.box(Vector3(x, 0, z - 0.02), Vector3(x + 0.07, _t, z + 0.05), S.PLAIN, c.darkened(0.3), F.GLOSS, Kit.ENDS | Kit.BACK)


## Tờ rơi dán trên cửa cuốn.
func _notice() -> void:
	var posters := Materials.signs("poster")
	for i in _rng.randi_range(1, 3):
		var x := _rng.randf_range(_l + 0.2, _r - 0.8)
		var y := _rng.randf_range(0.9, 1.7)
		var w := _rng.randf_range(0.3, 0.55)
		var rect: Rect2 = posters[posmod(_rng.randi(), posters.size())].rect
		_h.pictures.picture(Vector3(x, y, -0.125), Vector3(x + w, y, -0.125), Vector3(x + w, y + w * 0.67, -0.125), Vector3(x, y + w * 0.67, -0.125), rect)


## Cửa xếp Đài Loan: các nan gập hình răng cưa, phía trên là ô thoáng.
func _folding_gate() -> void:
	var c: Color = _p.metal
	var top := _t - 0.45
	var pitch := 0.11
	var count := int((_r - _l) / pitch)
	for i in count:
		var x0 := _l + (_r - _l) * i / count
		var x1 := _l + (_r - _l) * (i + 1) / count
		var z0 := -0.1 if i & 1 else -0.15
		var z1 := -0.15 if i & 1 else -0.1
		_base.quad(Vector3(x0, 0.02, z0), Vector3(x1, 0.02, z1), Vector3(x1, top, z1), Vector3(x0, top, z0), S.PLAIN, c.darkened(0.1 * (i & 1)), F.GLOSS)
	for y: float in [0.5, 1.3, 2.1]:
		for i in range(0, count - 2, 2):
			var x := _l + (_r - _l) * i / count
			_detail.bar(Vector3(x, y - 0.12, -0.09), Vector3(x + pitch * 2, y + 0.12, -0.09), 0.014, c.darkened(0.3), F.GLOSS)
	_base.box(Vector3(_l, top, -0.18), Vector3(_r, top + 0.08, -0.06), S.PLAIN, c.darkened(0.2), F.GLOSS, Kit.BACK)
	_h.glazing(Rect2(_l, top + 0.08, _r - _l, _t - top - 0.08), 0.0, 4, c, false)


func _glass_front() -> void:
	var c := Color(0.25, 0.26, 0.27) if _p.seed & 1 else Color(0.78, 0.79, 0.79)
	_h.glazing(Rect2(_l, 0.08, _r - _l, _t - 0.08), 0.0, 4, c, false)
	# Hàng bày sát kính: nhìn qua kính thấy lờ mờ.
	_base.ao = 0.5
	var z := -0.146
	_base.quad(Vector3(_l + 0.05, 0.12, z), Vector3(_l + (_r - _l) * 0.46, 0.12, z), Vector3(_l + (_r - _l) * 0.46, 1.9, z), Vector3(_l + 0.05, 1.9, z), S.GOODS, Color(0.5, 0.5, 0.5), F.GLASS)
	_base.ao = 0.85
	_detail.box(Vector3(_l + (_r - _l) * 0.52, 0.95, -0.1), Vector3(_l + (_r - _l) * 0.55, 1.35, -0.05), S.PLAIN, Props.INOX, F.METAL)
	_base.box(Vector3(_l + 0.1, _t - 0.35, -0.14), Vector3(_r - 0.1, _t - 0.3, -0.1), S.PLAIN, LAMP, F.LIGHT)


## Cổng sắt nhà ở: hai cánh đặc nửa dưới, song nửa trên.
func _iron_gate() -> void:
	var c: Color = _p.metal
	var z := -0.12
	var top := minf(_t, 2.7)
	var middle := (_l + _r) / 2
	_base.ao = 0.4
	_base.quad(Vector3(_l, 0, -1.2), Vector3(_r, 0, -1.2), Vector3(_r, _t, -1.2), Vector3(_l, _t, -1.2), S.PLASTER, _p.wall.darkened(0.3))
	_base.quad(Vector3(_l, 0.02, 0), Vector3(_r, 0.02, 0), Vector3(_r, 0.02, -1.2), Vector3(_l, 0.02, -1.2), S.FLOOR, Color(0.7, 0.6, 0.5))
	_base.ao = 0.85
	for side: Array in [[_l, middle - 0.01], [middle + 0.01, _r]]:
		var x0: float = side[0]
		var x1: float = side[1]
		_base.box(Vector3(x0, 0.08, z - 0.03), Vector3(x1, 1.35, z), S.PLAIN, c, F.GLOSS)
		for k: float in [0.0, 0.5, 1.0]:
			var x := lerpf(x0 + 0.03, x1 - 0.03, k)
			_base.box(Vector3(x - 0.03, 0.05, z - 0.04), Vector3(x + 0.03, top, z + 0.02), S.PLAIN, c.darkened(0.12), F.GLOSS)
		for y: float in [0.1, 1.35, top - 0.04]:
			_base.box(Vector3(x0, y - 0.03, z - 0.04), Vector3(x1, y + 0.03, z + 0.022), S.PLAIN, c.darkened(0.12), F.GLOSS)
		var count := int((x1 - x0) / 0.12)
		for i in range(1, count):
			var x := lerpf(x0, x1, float(i) / count)
			_detail.bar(Vector3(x, 1.38, z), Vector3(x, top, z), 0.018, c, F.GLOSS)
			if i & 1:
				_detail.lathe([[0.0, 0.0], [0.02, 0.02], [0.0, 0.09]], 4, Transform3D(Basis(), Vector3(x, top, z)), S.PLAIN, Color(0.75, 0.6, 0.2), F.METAL)


## Gian hàng thật phía sau cửa: sàn, hai vách, trần có đèn tuýp, kệ hàng, đồ theo loại cửa hàng.
func _room() -> void:
	var b := _base
	var tint: Color = [Color("e8e4d8"), Color("cfe0dc"), Color("e6d3b0"), Color("d8e4ea")][posmod(_rng.randi(), 4)]
	b.ao = 0.42
	b.quad(Vector3(_l, 0.05, 0), Vector3(_r, 0.05, 0), Vector3(_r, 0.05, -ROOM), Vector3(_l, 0.05, -ROOM), S.FLOOR, Color(0.8, 0.72, 0.64))
	b.ao = 0.3
	b.quad(Vector3(_l, 0, 0), Vector3(_l, 0, -ROOM), Vector3(_l, _t, -ROOM), Vector3(_l, _t, 0), S.PLASTER, tint)
	b.quad(Vector3(_r, 0, -ROOM), Vector3(_r, 0, 0), Vector3(_r, _t, 0), Vector3(_r, _t, -ROOM), S.PLASTER, tint)
	b.quad(Vector3(_l, _t, -ROOM), Vector3(_r, _t, -ROOM), Vector3(_r, _t, 0), Vector3(_l, _t, 0), S.PLASTER, tint.darkened(0.2))
	b.ao = 0.28
	b.quad(Vector3(_l, 0, -ROOM), Vector3(_r, 0, -ROOM), Vector3(_r, _t, -ROOM), Vector3(_l, _t, -ROOM), S.PLASTER, tint)
	var middle := (_l + _r) / 2
	for z: float in [-1.2, -2.6]:
		b.box(Vector3(middle - 0.6, _t - 0.09, z - 0.025), Vector3(middle + 0.6, _t - 0.05, z + 0.025), S.PLAIN, LAMP, F.LIGHT)
	_detail.ao = 0.42
	b.ao = 0.4
	match _p.shop:
		"an": _eatery()
		"ca_phe": _cafe()
		"sua_xe": _garage()
		"vat_lieu": _hardware()
		"thoi_trang": _clothes()
		_: _shelves()
	b.ao = 0.85
	_detail.ao = 1.0


func _shelf(x: float, z: float, width: float, turn: float, height := 2.0) -> void:
	var at := Transform3D(Basis(Vector3.UP, turn), Vector3(x, 0.05, z))
	var a := at * Vector3(-width / 2, 0, 0)
	var c := at * Vector3(width / 2, 0, 0)
	var up := Vector3.UP * height
	_base.quad(a, c, c + up, a + up, S.GOODS, Color.WHITE)
	var back := at.basis * Vector3(0, 0, -0.32)
	_base.quad(a + back, a, a + up, a + up + back, S.PLAIN, Color(0.55, 0.53, 0.5))
	_base.quad(c, c + back, c + up + back, c + up, S.PLAIN, Color(0.55, 0.53, 0.5))
	_base.quad(a + up, c + up, c + up + back, a + up + back, S.PLAIN, Color(0.5, 0.48, 0.45))


func _shelves() -> void:
	_shelf(_l + 0.34, -1.9, 2.8, PI / 2)
	_shelf(_r - 0.34, -1.9, 2.8, -PI / 2)
	_shelf((_l + _r) / 2, -ROOM + 0.34, _r - _l - 0.9, 0.0, 2.2)
	# Quầy kính ngay cửa.
	var x := _l + 0.95 if _p.seed & 1 else _r - 0.95
	_base.box(Vector3(x - 0.6, 0.05, -0.85), Vector3(x + 0.6, 0.6, -0.4), S.PLAIN, Color(0.75, 0.74, 0.7), F.GLOSS, Kit.BOTTOM)
	_base.box(Vector3(x - 0.6, 0.6, -0.85), Vector3(x + 0.6, 1.0, -0.4), S.GOODS, Color(0.7, 0.7, 0.7), F.GLASS, Kit.BOTTOM)
	if _p.shop != "tap_hoa" and _p.shop != "dich_vu":
		return
	# Dây bim bim, túi treo ở mép cửa, và thùng hàng tràn ra thềm.
	for i in 9:
		var hx := lerpf(_l + 0.15, _r - 0.15, i / 8.0)
		for k in _rng.randi_range(2, 6):
			var y := _t - 0.35 - k * 0.2
			var c: Color = GOODS[posmod(_rng.randi(), GOODS.size())]
			_detail.sheet(Vector3(hx - 0.07, y - 0.17, -0.25), Vector3(hx + 0.07, y - 0.17, -0.25), Vector3(hx + 0.07, y, -0.22), Vector3(hx - 0.07, y, -0.22), S.PLAIN, c, F.GLOSS)
	_detail.ao = 0.8
	for i in _rng.randi_range(3, 6):
		var at := Vector3(lerpf(_l + 0.3, _r - 0.3, _rng.randf()), 0.05, _rng.randf_range(0.1, 0.5))
		var kind: String = ["carton", "bottles", "basket", "carton"][posmod(_rng.randi(), 4)]
		for k in _rng.randi_range(1, 3) if kind != "basket" else 1:
			_detail.stamp(Props.get_kit(kind), Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.25, 0.25)), at + Vector3.UP * k * (0.3 if kind == "carton" else 0.21)), 0.8)


func _table_set(at: Vector3, chairs: int, color: int, name := "stool") -> void:
	_detail.stamp(Props.get_kit("table"), Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.15, 0.15)), at), _detail.ao)
	for i in chairs:
		var a := TAU * i / chairs + _rng.randf_range(-0.3, 0.3)
		var p := at + Vector3(cos(a) * 0.62, 0, sin(a) * 0.5)
		_detail.stamp(Props.get_kit(name, color), Transform3D(Basis(Vector3.UP, -a - PI / 2 + _rng.randf_range(-0.4, 0.4)), p), _detail.ao)


func _eatery() -> void:
	var color := posmod(_rng.randi(), 3)
	for z: float in [-1.4, -2.7]:
		for x: float in [_l + 0.75, _r - 0.75]:
			_table_set(Vector3(x, 0.05, z), 4, color)
	# Tranh, bảng giá trên vách trong.
	_base.quad(Vector3(_l + 0.9, 1.5, -ROOM + 0.02), Vector3(_r - 0.9, 1.5, -ROOM + 0.02), Vector3(_r - 0.9, 2.2, -ROOM + 0.02), Vector3(_l + 0.9, 2.2, -ROOM + 0.02), S.PLAIN, Color("b8332b"))
	_detail.ao = 0.85
	var side := 1.0 if _p.seed & 1 else -1.0
	_detail.stamp(Props.get_kit("stand"), Transform3D(Basis(), Vector3(_w / 2 + side * (_w / 2 - 0.95), 0.05, 0.15)), 0.85)
	_detail.stamp(Props.get_kit("gas"), Transform3D(Basis(), Vector3(_w / 2 + side * (_w / 2 - 0.35), 0.05, -0.35)), 0.6)
	_p.outdoor = {"kind": "stool", "color": color}


func _cafe() -> void:
	_shelf((_l + _r) / 2, -ROOM + 0.34, _r - _l - 1.4, 0.0, 2.1)
	_base.box(Vector3(_l + 0.4, 0.05, -2.6), Vector3(_r - 1.0, 1.05, -2.1), S.LOUVER, _p.wood, F.MATTE, Kit.BOTTOM)
	_base.box(Vector3(_l + 0.35, 1.05, -2.65), Vector3(_r - 0.95, 1.1, -2.05), S.PLAIN, _p.wood.darkened(0.3), F.GLOSS)
	var color := posmod(_rng.randi(), 3)
	for x: float in [_l + 0.7, _r - 0.7]:
		_table_set(Vector3(x, 0.05, -1.0), 3, color, "chair")
	for i in 3:
		var x := lerpf(_l + 0.6, _r - 0.6, i / 2.0)
		_detail.bar(Vector3(x, _t, -0.8), Vector3(x, _t - 0.6, -0.8), 0.01, Props.DARK)
		_base.lathe([[0.0, 0.0], [0.07, 0.03], [0.05, 0.12], [0.0, 0.14]], 6, Transform3D(Basis(), Vector3(x, _t - 0.75, -0.8)), S.PLAIN, Color(1.0, 0.78, 0.45), F.LIGHT)
	_p.outdoor = {"kind": "chair", "color": color}


func _garage() -> void:
	_base.quad(Vector3(_l + 0.5, 0.9, -ROOM + 0.03), Vector3(_r - 0.5, 0.9, -ROOM + 0.03), Vector3(_r - 0.5, 2.4, -ROOM + 0.03), Vector3(_l + 0.5, 2.4, -ROOM + 0.03), S.GOODS, Color(0.65, 0.62, 0.58))
	_shelf(_l + 0.34, -2.2, 2.0, PI / 2, 1.8)
	# Lốp treo hàng trên cao, xếp chồng bên cửa.
	for i in 7:
		_detail.stamp(Props.get_kit("tire"), Transform3D(Basis(Vector3.UP, 1.05) * Basis(Vector3.RIGHT, PI / 2), Vector3(lerpf(_l + 0.35, _r - 0.35, i / 6.0), _t - 0.55, -0.5)), 0.6)
	_detail.ao = 0.85
	var x := _r - 0.4 if _p.seed & 1 else _l + 0.4
	for i in 7:
		_detail.stamp(Props.get_kit("tire"), Transform3D(Basis(Vector3.UP, i * 0.7), Vector3(x + 0.02 * posmod(i, 3), 0.05 + i * 0.11, 0.25)), 0.85)
	_base.box(Vector3(_r - 1.4, 0.05, -2.2), Vector3(_r - 0.7, 0.95, -1.7), S.PLAIN, Color("a8322b"), F.GLOSS, Kit.BOTTOM)
	_p.outdoor = {"kind": "repair"}


func _hardware() -> void:
	_shelf(_r - 0.34, -1.9, 2.6, -PI / 2)
	_shelf((_l + _r) / 2, -ROOM + 0.34, _r - _l - 0.9, 0.0, 2.2)
	for column in 2:
		for i in 7:
			_detail.stamp(Props.get_kit("bag"), Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.08, 0.08)), Vector3(_l + 0.45 + column * 0.68, 0.05 + i * 0.13, -0.6)), 0.6)
	# Ống nhựa, thép cây dựng nghiêng vào vách.
	for i in 12:
		var x := _r - 0.25 - 0.05 * posmod(i, 6)
		var c: Color = [Color(0.75, 0.76, 0.76), Color(0.2, 0.45, 0.7), Color(0.45, 0.25, 0.16)][i >> 2]
		_detail.bar(Vector3(x, 0.05, 0.3 - 0.06 * (0 if i < 6 else 1)), Vector3(x + 0.04, 2.75, -0.1), 0.035, c, F.GLOSS)
	_detail.ao = 0.85
	for i in 8:
		_detail.lathe([[0.13, 0.0], [0.13, 0.26], [0.0, 0.26]], 10, Transform3D(Basis(), Vector3(_l + 0.3 + (i & 3) * 0.3, 0.05 + (i >> 2) * 0.27, 0.2)), S.PLAIN, GOODS[posmod(i * 3 + _p.seed, GOODS.size())], F.GLOSS)


func _clothes() -> void:
	var clothes: Array = _h.CLOTHES
	for x: float in [_l + 0.45, _r - 0.45]:
		_detail.bar(Vector3(x, 1.7, -0.3), Vector3(x, 1.7, -3.0), 0.03, Props.INOX, F.METAL)
		for i in 20:
			var z := -0.35 - i * 0.13
			var c: Color = clothes[posmod(_rng.randi(), clothes.size())]
			var long := _rng.randf_range(0.6, 1.1)
			_detail.sheet(Vector3(x - 0.2, 1.68 - long, z), Vector3(x + 0.2, 1.68 - long, z), Vector3(x + 0.16, 1.68, z), Vector3(x - 0.16, 1.68, z), S.CANVAS, c, F.MATTE, 0.9)
	_shelf((_l + _r) / 2, -ROOM + 0.34, _r - _l - 1.6, 0.0, 2.2)
	_detail.ao = 0.9
	for i in 5:
		var x := lerpf(_l + 0.3, _r - 0.3, i / 4.0)
		var c: Color = clothes[posmod(i * 3 + _p.seed, clothes.size())]
		_detail.sheet(Vector3(x - 0.2, _t - 1.05, -0.12), Vector3(x + 0.2, _t - 1.05, -0.12), Vector3(x + 0.17, _t - 0.35, -0.1), Vector3(x - 0.17, _t - 0.35, -0.1), S.CANVAS, c, F.MATTE, 0.8)


## Biển chính chắn trên cửa. Nhà có ban công thì biển gắn vào mép ban công. Trả độ nhô ra của mặt biển.
func _sign() -> float:
	var balcony: bool = _p.floors > 1 and _p.face in ["ban_cong", "ban_cong_go"]
	var z := (0.76 if _p.face == "ban_cong_go" else 0.96) if balcony else 0.1
	var width := _w - 0.24
	var tall := clampf(width / 4.92, 0.7, 0.95)
	var y: float = _p.ground_height - 0.72 + (0.12 if balcony else 0.0)
	var x0 := 0.12
	var x1 := x0 + width
	var deep := 0.16
	var tilt := 0.05
	_base.box(Vector3(x0, y, z), Vector3(x1, y + tall, z + deep), S.PLAIN, Color(0.42, 0.42, 0.43), F.GLOSS, Kit.FRONT)
	_h.pictures.picture(Vector3(x0, y, z + deep), Vector3(x1, y, z + deep), Vector3(x1, y + tall, z + deep + tilt), Vector3(x0, y + tall, z + deep + tilt), _p.sign.rect)
	for x: float in [x0, x1]:
		_detail.bar(Vector3(x, y, z + deep), Vector3(x, y + tall, z + deep + tilt), 0.035, Props.INOX, F.METAL)
	for edge: Vector2 in [Vector2(y, z + deep), Vector2(y + tall, z + deep + tilt)]:
		_detail.bar(Vector3(x0, edge.x, edge.y), Vector3(x1, edge.x, edge.y), 0.035, Props.INOX, F.METAL)
	if balcony:
		# Trần dưới ban công, để không thấy hộp biển lơ lửng.
		_base.ao = 0.55
		_base.quad(Vector3(0, y + 0.6, 0), Vector3(_w, y + 0.6, 0), Vector3(_w, y + 0.6, z), Vector3(0, y + 0.6, z), S.PLASTER, _p.trim)
		_base.quad(Vector3(0, y + 0.6, z), Vector3(_w, y + 0.6, z), Vector3(_w, y + 0.6, 0), Vector3(0, y + 0.6, 0), S.PLASTER, _p.trim)
		_base.ao = 1.0
	# Đèn hắt trên biển.
	for i in 3:
		var x := lerpf(x0 + 0.5, x1 - 0.5, i / 2.0)
		_detail.bar(Vector3(x, y + tall, z + 0.05), Vector3(x, y + tall + 0.12, z + deep + 0.3), 0.018, Props.DARK)
		_detail.block(Vector3(x, y + tall + 0.1, z + deep + 0.32), Vector3(0.16, 0.05, 0.1), S.PLAIN, Props.DARK)
	return z + deep


## Mái hiên: bạt một màu, bạt sọc hoặc tôn; dốc ra đường, có diềm và tay chống.
func _cover(out: float) -> void:
	var y1: float = _p.ground_height - 0.74
	var from := maxf(0.02, out - 0.1)
	if _p.shop == "":
		y1 += 0.3
	var to: float = from * 0.3 + _p.cover_depth
	var y0: float = y1 - 0.32 - 0.12 * (to - from)
	var c: Color = _p.cover_color
	if _p.cover == "ton":
		_base.sheet(Vector3(0.05, y0, to), Vector3(_w - 0.05, y0, to), Vector3(_w - 0.05, y1, from), Vector3(0.05, y1, from), S.TIN, _p.tin, F.GLOSS, 0.5)
		for i in 4:
			var x := lerpf(0.1, _w - 0.1, i / 3.0)
			_detail.bar(Vector3(x, y1 - 0.03, from), Vector3(x, y0 - 0.03, to), 0.03, Props.GREY, F.GLOSS)
	else:
		var stripes := int((_w - 0.1) / 0.3) if _p.cover == "bat_soc" else 6
		var valance := 0.2
		for i in stripes:
			var x0 := lerpf(0.05, _w - 0.05, float(i) / stripes)
			var x1 := lerpf(0.05, _w - 0.05, float(i + 1) / stripes)
			var color := Color("ddd8ca") if _p.cover == "bat_soc" and i & 1 else c
			# Bạt chùng ở giữa, nên chia hai đoạn.
			var z := (from + to) / 2
			var sag := (y0 + y1) / 2 - 0.05
			_base.sheet(Vector3(x0, sag, z), Vector3(x1, sag, z), Vector3(x1, y1, from), Vector3(x0, y1, from), S.CANVAS, color, F.MATTE, 0.5)
			_base.sheet(Vector3(x0, y0, to), Vector3(x1, y0, to), Vector3(x1, sag, z), Vector3(x0, sag, z), S.CANVAS, color, F.MATTE, 0.5)
			var drop := valance + 0.04 * (i & 1)
			_base.sheet(Vector3(x0, y0 - drop, to + 0.02), Vector3(x1, y0 - drop, to + 0.02), Vector3(x1, y0, to), Vector3(x0, y0, to), S.CANVAS, color.darkened(0.08), F.MATTE, 0.7)
	_detail.bar(Vector3(0.05, y0, to), Vector3(_w - 0.05, y0, to), 0.035, Props.GREY, F.METAL)
	for x: float in [0.08, _w - 0.08]:
		_detail.bar(Vector3(x, y0 - 0.45, 0.02), Vector3(x, y0, to - 0.02), 0.028, Props.GREY, F.METAL)


## Biển vẫy hai mặt, treo vuông góc với nhà ở tầng hai.
func _blade() -> void:
	if _p.floors < 2:
		return
	var y: float = _p.ground_height + 0.75
	var x := _w - 0.12 if _p.seed & 1 else 0.12
	var near := 0.98 if _p.face in ["ban_cong", "ban_cong_go"] else 0.18
	var w := 0.62
	var h := 0.94
	var rect: Rect2 = _p.blade.rect
	_base.box(Vector3(x - 0.05, y, near), Vector3(x + 0.05, y + h, near + w), S.PLAIN, Color(0.7, 0.7, 0.68), F.GLOSS, Kit.LEFT | Kit.RIGHT)
	_h.pictures.picture(Vector3(x + 0.051, y, near + w), Vector3(x + 0.051, y, near), Vector3(x + 0.051, y + h, near), Vector3(x + 0.051, y + h, near + w), rect)
	_h.pictures.picture(Vector3(x - 0.051, y, near), Vector3(x - 0.051, y, near + w), Vector3(x - 0.051, y + h, near + w), Vector3(x - 0.051, y + h, near), rect)
	for k: float in [0.12, 0.88]:
		_detail.bar(Vector3(x, y + h * k, 0.0), Vector3(x, y + h * k, near + 0.02), 0.03, Props.GREY, F.METAL)
