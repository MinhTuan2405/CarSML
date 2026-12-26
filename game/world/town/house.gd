extends RefCounted
## Dựng lưới một nhà ống từ kế hoạch của house_plan.gd. Tọa độ nhà: x từ 0 tới `width`, mặt tiền ở z = 0, đường ở phía +z.
## Phần khối (tường, sàn, mái, cửa) vào `base`, luôn vẽ; phần nhỏ (lan can, cục nóng, hàng hóa) vào `detail`, chỉ vẽ khi gần.

const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const HousePlan := preload("res://world/town/house_plan.gd")
const Shopfront := preload("res://world/town/shopfront.gd")
const Materials := preload("res://world/town/materials.gd")
const S := Kit.Surface
const F := Kit.Finish

const FRAME_WHITE := Color(0.86, 0.86, 0.84)
const ALUMINIUM := Color(0.62, 0.64, 0.66)
const GLASS := Color(0.2, 0.25, 0.27)
const CONCRETE := Color(0.72, 0.7, 0.66)
## Cửa lùi vào tường chừng này, để mặt tiền có chiều sâu và bóng đổ.
const REVEAL := 0.17
const BALCONY := 0.95
const PARAPET := 0.95
const CLOTHES := [Color("b8433a"), Color("e8e4da"), Color("3a5c8c"), Color("d9b24a"), Color("5a8a6b"), Color("262a33"), Color("d48aa0"), Color("7d97b5")]

var base := Kit.new()
var detail := Kit.new()
var pictures := Kit.new()
var leaves := Kit.new()

var _p: HousePlan.Typed
var _rng := RandomNumberGenerator.new()
var _w := 0.0
var _d := 0.0
var _top := 0.0
var _wall := Color.WHITE
var _wall_surface := S.PLASTER


## `corner`: "" nhà giữa dãy, "left" hoặc "right" nếu mặt bên đó cũng quay ra đường.
func _init(plan: HousePlan.Typed, corner := "", number := {}) -> void:
	_p = plan
	_rng.seed = plan.seed
	_w = plan.width
	_d = plan.depth
	_top = plan.tall()
	_wall = plan.wall
	_wall_surface = S.OLD_PLASTER if plan.worn > 0.72 else S.PLASTER
	for k: Kit in [base, detail, pictures, leaves]:
		k.shift = _rng.randf() * 20.0
	_shell(corner)
	_face(_w, true)
	Shopfront.new(self, _p, _rng, _w).build(number)
	if corner != "":
		# Mặt bên: quay khung sao cho z vẫn hướng ra đường.
		var turned := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(_w, 0, 0)) if corner == "right" else Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(0, 0, -_d))
		_set_frame(turned)
		_face(_d, false)
		_side_ground(_d, corner)
		_set_frame(Transform3D.IDENTITY)
	_roof(corner)


func _set_frame(frame: Transform3D) -> void:
	for k: Kit in [base, detail, pictures, leaves]:
		k.frame = frame


## Tường bên, tường sau, mái bằng. Tường bên của nhà ống thường để trát thô, ố mốc vì ít ai thấy.
func _shell(corner: String) -> void:
	var surface: int = [S.CONCRETE, S.OLD_PLASTER, S.BRICK][posmod(_rng.randi(), 3)] if _rng.randf() < 0.75 else _wall_surface
	var color := Color.WHITE if surface == S.BRICK else (_wall.lerp(CONCRETE, 0.75) if surface != _wall_surface else _wall)
	if corner != "left":
		base.quad(Vector3(0, 0, -_d), Vector3(0, 0, 0), Vector3(0, _top, 0), Vector3(0, _top, -_d), surface, color)
	if corner != "right":
		base.quad(Vector3(_w, 0, 0), Vector3(_w, 0, -_d), Vector3(_w, _top, -_d), Vector3(_w, _top, 0), surface, color)
	base.quad(Vector3(_w, 0, -_d), Vector3(0, 0, -_d), Vector3(0, _top, -_d), Vector3(_w, _top, -_d), S.CONCRETE, CONCRETE)
	base.quad(Vector3(0, _top, 0), Vector3(_w, _top, 0), Vector3(_w, _top, -_d), Vector3(0, _top, -_d), S.CONCRETE, CONCRETE * 0.85)


## Các tầng trên của một mặt nhà rộng `width`.
func _face(width: float, front: bool) -> void:
	var bays := maxi(1, roundi(width / 4.4))
	for floor_index in range(1, _p.floors):
		var y: float = _p.ground_height + (floor_index - 1) * _p.floor_height
		for b in bays:
			var x0 := width * b / bays
			var x1 := width * (b + 1) / bays
			# Mặt bên của nhà góc chỉ có ban công ở gian đầu, còn lại là cửa sổ.
			var kind: String = _p.face if front or b == (0 if _p.seed & 1 else bays - 1) else "cua_so"
			_bay(kind, x0, x1, y, floor_index)
		# Gờ phân tầng.
		if _p.face != "kinh":
			base.box(Vector3(-0.0, y - 0.1, 0), Vector3(width, y + 0.1, 0.09), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)


func _bay(kind: String, x0: float, x1: float, y: float, floor_index: int) -> void:
	match kind:
		"ban_cong": _balcony_bay(x0, x1, y, floor_index)
		"ban_cong_go": _balcony_bay(x0, x1, y, floor_index, true)
		"cua_so": _window_bay(x0, x1, y)
		"hien_lom": _loggia_bay(x0, x1, y)
		"kinh": _glass_bay(x0, x1, y)


## Mảng tường phẳng tại độ sâu `z`, khoét các ô `holes` (Rect2 trong mặt phẳng x, y), kèm má cửa.
func wall(x0: float, x1: float, y0: float, y1: float, z: float, holes: Array, surface: int, color: Color, reveal := REVEAL) -> void:
	var xs := PackedFloat64Array([x0, x1])
	var ys := PackedFloat64Array([y0, y1])
	for h: Rect2 in holes:
		xs.append_array(PackedFloat64Array([h.position.x, h.end.x]))
		ys.append_array(PackedFloat64Array([h.position.y, h.end.y]))
	xs.sort()
	ys.sort()
	for j in ys.size() - 1:
		if ys[j + 1] - ys[j] < 0.002:
			continue
		var from := -1.0
		for i in xs.size():
			var open: bool = i == xs.size() - 1
			if not open:
				if xs[i + 1] - xs[i] < 0.002:
					continue
				var middle := Vector2((xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2)
				open = holes.any(func(h: Rect2) -> bool: return h.has_point(middle))
			if not open and from < 0.0:
				from = xs[i]
			elif open and from >= 0.0:
				base.quad(Vector3(from, ys[j], z), Vector3(xs[i], ys[j], z), Vector3(xs[i], ys[j + 1], z), Vector3(from, ys[j + 1], z), surface, color)
				from = -1.0
	for h: Rect2 in holes:
		var a := h.position
		var b := h.end
		var inner := z - reveal
		base.quad(Vector3(a.x, a.y, z), Vector3(a.x, a.y, inner), Vector3(a.x, b.y, inner), Vector3(a.x, b.y, z), surface, color)
		base.quad(Vector3(b.x, a.y, inner), Vector3(b.x, a.y, z), Vector3(b.x, b.y, z), Vector3(b.x, b.y, inner), surface, color)
		base.quad(Vector3(a.x, b.y, inner), Vector3(b.x, b.y, inner), Vector3(b.x, b.y, z), Vector3(a.x, b.y, z), surface, color)
		base.quad(Vector3(a.x, a.y, z), Vector3(b.x, a.y, z), Vector3(b.x, a.y, inner), Vector3(a.x, a.y, inner), S.CONCRETE, CONCRETE)


func _window_bay(x0: float, x1: float, y: float) -> void:
	var width := x1 - x0
	var count := 2 if width > 3.2 else 1
	var w := 1.0 if _p.old else minf(1.35, (width - 1.0) / count)
	var tall := 1.55 if _p.old else 1.45
	var holes := []
	for i in count:
		var middle := x0 + width * (i + 0.5) / count
		holes.append(Rect2(middle - w / 2, y + 0.92, w, tall))
	wall(x0, x1, y, y + _p.floor_height, 0, holes, _wall_surface, _wall)
	for h: Rect2 in holes:
		if _p.old:
			_shuttered_window(h, 0.0)
			base.box(Vector3(h.position.x - 0.12, h.end.y, 0), Vector3(h.end.x + 0.12, h.end.y + 0.12, 0.08), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)
		else:
			glazing(h, 0.0, 2, FRAME_WHITE)
			_iron_bars(h, 0.03)
		# Ô văng bê tông che mưa.
		if not _p.old:
			base.box(Vector3(h.position.x - 0.2, h.end.y + 0.12, 0), Vector3(h.end.x + 0.2, h.end.y + 0.2, 0.55), S.CONCRETE, CONCRETE, F.MATTE, Kit.BACK)
	if _rng.randf() < 0.6:
		detail.stamp(Props.get_kit("ac"), Transform3D(Basis(), Vector3((x0 + x1) / 2, y + 0.2, 0.0)))
	elif _rng.randf() < 0.4:
		_plant_shelf(holes[0], 0.0)


## Cửa kính có khung, `panes` cánh, lùi vào sau mặt tường `z`; có nhà kéo rèm.
func glazing(h: Rect2, z: float, panes: int, color: Color, curtains := true) -> void:
	var a := h.position
	var b := h.end
	var back := z - REVEAL + 0.02
	base.quad(Vector3(a.x, a.y, back), Vector3(b.x, a.y, back), Vector3(b.x, b.y, back), Vector3(a.x, b.y, back), S.PLAIN, GLASS, F.GLASS)
	if curtains and _rng.randf() < 0.55:
		var c: Color = [Color("c9b99a"), Color("a9b7b4"), Color("d8d2c4"), Color("9c6b5a")][posmod(_rng.randi(), 4)]
		var share := _rng.randf_range(0.25, 0.8)
		var wide := h.size.x * share
		var from := a.x if _rng.randf() < 0.5 else b.x - wide
		base.quad(Vector3(from, a.y, back + 0.004), Vector3(from + wide, a.y, back + 0.004), Vector3(from + wide, b.y, back + 0.004), Vector3(from, b.y, back + 0.004), S.CANVAS, c.darkened(0.35), F.GLASS)
	var t := 0.05
	var front := back + 0.05
	for i in panes + 1:
		var x := lerpf(a.x + t / 2, b.x - t / 2, float(i) / panes)
		detail.box(Vector3(x - t / 2, a.y, back), Vector3(x + t / 2, b.y, front), S.PLAIN, color, F.GLOSS, Kit.BACK | Kit.ENDS)
	for y: float in [a.y + t / 2, b.y - t / 2] + ([a.y + h.size.y * 0.72] if h.size.y > 1.9 else []):
		detail.box(Vector3(a.x, y - t / 2, back), Vector3(b.x, y + t / 2, front - 0.005), S.PLAIN, color, F.GLOSS, Kit.BACK)


## Cửa sổ gỗ chớp kiểu cũ: hai cánh, mở hẳn ra tường hoặc khép.
func _shuttered_window(h: Rect2, z: float) -> void:
	var a := h.position
	var b := h.end
	var half := h.size.x / 2
	var open := _rng.randf() < 0.45
	if open:
		glazing(h, z, 2, _p.wood)
		_iron_bars(h, z - 0.04)
	for side: float in [-1.0, 1.0]:
		var hinge := Vector3(a.x if side < 0 else b.x, a.y, z)
		var angle := _rng.randf_range(2.3, 2.95) if open else _rng.randf_range(0.0, 0.12)
		# Cánh quay quanh bản lề; khép thì nằm lùi trong hốc cửa.
		var turn := Transform3D(Basis(Vector3.UP, side * angle), hinge + (Vector3(0, 0, 0.02) if open else Vector3(0, 0, -0.06)))
		_shutter_leaf(turn, -side * half, h.size.y)


func _shutter_leaf(at: Transform3D, wide: float, tall: float) -> void:
	var c: Color = _p.wood
	var p := func(x: float, y: float, z: float) -> Vector3: return at * Vector3(x, y, z)
	var l := minf(0.0, wide)
	var r := maxf(0.0, wide)
	base.sheet(p.call(l, 0, 0), p.call(r, 0, 0), p.call(r, tall, 0), p.call(l, tall, 0), S.LOUVER, c, F.MATTE, 1.0)
	for x: float in [l + 0.03, r - 0.03]:
		detail.bar(p.call(x, 0, 0), p.call(x, tall, 0), 0.055, c.lightened(0.05))
	for y: float in [0.03, tall * 0.5, tall - 0.03]:
		detail.bar(p.call(l, y, 0), p.call(r, y, 0), 0.055, c.lightened(0.05))


## Song sắt trước cửa sổ.
func _iron_bars(h: Rect2, z: float) -> void:
	var c: Color = _p.metal
	var count := int(h.size.x / 0.13)
	for i in range(1, count):
		var x := h.position.x + h.size.x * i / count
		detail.bar(Vector3(x, h.position.y, z), Vector3(x, h.end.y, z), 0.014, c, F.GLOSS)
	for k: float in [0.02, 0.35, 0.98]:
		var y := h.position.y + h.size.y * k
		detail.bar(Vector3(h.position.x, y, z), Vector3(h.end.x, y, z), 0.02, c, F.GLOSS)


## Chuồng cọp nhỏ trước cửa sổ để chậu cây.
func _plant_shelf(h: Rect2, z: float) -> void:
	var y := h.position.y - 0.05
	detail.box(Vector3(h.position.x - 0.05, y - 0.05, z), Vector3(h.end.x + 0.05, y, z + 0.35), S.PLAIN, _p.metal, F.GLOSS, Kit.BACK)
	detail.bar(Vector3(h.position.x - 0.05, y + 0.3, z + 0.35), Vector3(h.end.x + 0.05, y + 0.3, z + 0.35), 0.02, _p.metal, F.GLOSS)
	for i in 3:
		pot(Vector3(h.position.x + 0.15 + i * (h.size.x - 0.3) / 2, y, z + 0.18), 0.45)


func pot(at: Vector3, size: float) -> void:
	var kind := posmod(_rng.randi(), 5)
	detail.stamp(Props.get_kit("pot", posmod(_rng.randi(), 5)), Transform3D(Basis.from_scale(Vector3.ONE * clampf(size * 1.4, 0.6, 1.4)), at), detail.ao)
	Props.plant(leaves, at + Vector3.UP * size * 0.42, size * _rng.randf_range(0.9, 1.4), 0 if kind < 2 else (1 if kind < 4 else 2), _rng.randf() * TAU, Color.WHITE.darkened(_rng.randf() * 0.25))


func _balcony_bay(x0: float, x1: float, y: float, floor_index: int, wooden := false) -> void:
	var width := x1 - x0
	var w := minf(width - 1.1, 2.4) if width > 3.8 else width - 0.9
	var left := x0 + (0.45 if (_p.seed + floor_index) & 1 else width - w - 0.45)
	if width < 3.8:
		left = x0 + (width - w) / 2
	var door := Rect2(left, y + 0.06, w, 2.45)
	wall(x0, x1, y, y + _p.floor_height, 0, [door], _wall_surface, _wall)
	if _p.old or wooden:
		_wooden_doors(door)
	else:
		glazing(door, 0.0, 3 if w > 1.8 else 2, _p.wood if _rng.randf() < 0.4 else FRAME_WHITE)
	var out: float = 0.75 if wooden else BALCONY
	var low := Vector3(x0 + 0.02, y - 0.14, 0)
	var high := Vector3(x1 - 0.02, y + 0.02, out)
	base.box(low, high, S.CONCRETE if _p.old else S.PLASTER, _p.trim, F.MATTE, Kit.BACK)
	_railing(low.x, high.x, y + 0.02, out, "song_sat" if wooden else _p.railing)
	# Mỗi ban công bày một kiểu: chậu cây, dây phơi, cục nóng.
	if _rng.randf() < 0.65:
		for i in _rng.randi_range(2, 4):
			pot(Vector3(lerpf(low.x + 0.25, high.x - 0.25, _rng.randf()), y + 0.02, out - 0.22), _rng.randf_range(0.4, 0.75))
	if _rng.randf() < 0.35:
		_laundry(low.x + 0.25, high.x - 0.25, y + 2.15, out * 0.6)
	if _rng.randf() < 0.55:
		var x := x0 + 0.5 if left > x0 + width - w - 0.5 else x1 - 0.55
		detail.stamp(Props.get_kit("ac"), Transform3D(Basis(), Vector3(x, y + _p.floor_height - 0.95, 0.0)))
	if _p.railing == "hoa_sat" and floor_index >= 1 and _rng.randf() < 0.5:
		_cage(low.x, high.x, y, out)


func _wooden_doors(h: Rect2) -> void:
	var count := 4 if h.size.x > 1.9 else 2
	var back := -REVEAL + 0.02
	var w := h.size.x / count
	for i in count:
		var x := h.position.x + i * w
		var glassy := h.size.y * 0.42
		var pane := posmod(i, 3) > 0
		base.quad(Vector3(x, h.position.y, back), Vector3(x + w, h.position.y, back), Vector3(x + w, h.position.y + glassy, back), Vector3(x, h.position.y + glassy, back), S.LOUVER, _p.wood)
		base.quad(Vector3(x, h.position.y + glassy, back), Vector3(x + w, h.position.y + glassy, back), Vector3(x + w, h.end.y, back), Vector3(x, h.end.y, back),
			S.PLAIN if pane else S.LOUVER, GLASS if pane else _p.wood, F.GLASS if pane else F.MATTE)
		for k: float in [0.035, w - 0.035]:
			detail.box(Vector3(x + k - 0.035, h.position.y, back), Vector3(x + k + 0.035, h.end.y, back + 0.05), S.PLAIN, _p.wood, F.GLOSS, Kit.BACK | Kit.ENDS)
	for y: float in [h.position.y + 0.05, h.position.y + h.size.y * 0.42, h.end.y - 0.05]:
		detail.box(Vector3(h.position.x, y - 0.04, back), Vector3(h.end.x, y + 0.04, back + 0.045), S.PLAIN, _p.wood, F.GLOSS, Kit.BACK)


## Lan can quanh ban công từ x0 tới x1, nhô ra `out`.
func _railing(x0: float, x1: float, y: float, out: float, kind: String) -> void:
	var z := out - 0.05
	var corners := PackedVector3Array([Vector3(x0 + 0.04, y, 0), Vector3(x0 + 0.04, y, z), Vector3(x1 - 0.04, y, z), Vector3(x1 - 0.04, y, 0)])
	match kind:
		"tuong":
			base.box(Vector3(x0, y, z - 0.05), Vector3(x1, y + 0.85, z + 0.05), _wall_surface, _wall, F.MATTE, Kit.BOTTOM)
			for x: float in [x0, x1 - 0.1]:
				base.box(Vector3(x, y, 0), Vector3(x + 0.1, y + 0.85, z), _wall_surface, _wall, F.MATTE, Kit.BOTTOM | Kit.BACK | Kit.FRONT)
			base.box(Vector3(x0 - 0.03, y + 0.85, z - 0.08), Vector3(x1 + 0.03, y + 0.92, z + 0.08), S.PLASTER, _p.trim)
			# Ô thoáng trang trí.
			for i in 5:
				var x := lerpf(x0 + 0.5, x1 - 0.5, i / 4.0)
				detail.box(Vector3(x - 0.12, y + 0.22, z + 0.05), Vector3(x + 0.12, y + 0.62, z + 0.056), S.PLAIN, Color(0.16, 0.15, 0.14), F.MATTE, Kit.BACK)
			return
		"kinh":
			for i in 3:
				base.sheet(corners[i] + Vector3.UP * 0.12, corners[i + 1] + Vector3.UP * 0.12, corners[i + 1] + Vector3.UP * 0.85, corners[i] + Vector3.UP * 0.85, S.PLAIN, Color(0.33, 0.45, 0.45), F.GLASS)
		"con_tien":
			for i in 3:
				var a: Vector3 = corners[i]
				var b: Vector3 = corners[i + 1]
				var count := maxi(2, int(a.distance_to(b) / 0.2))
				for k in range(0, count + 1):
					var p := a.lerp(b, float(k) / count)
					detail.lathe([[0.045, 0.0], [0.03, 0.1], [0.06, 0.28], [0.03, 0.5], [0.045, 0.72]], 6, Transform3D(Basis(), p), S.PLASTER, _p.trim)
				base.box(a.min(b) + Vector3(-0.07, 0.72, -0.07), a.max(b) + Vector3(0.07, 0.84, 0.07), S.PLASTER, _p.trim)
			return
		_:
			for i in 3:
				var a: Vector3 = corners[i]
				var b: Vector3 = corners[i + 1]
				var count := maxi(2, int(a.distance_to(b) / 0.12))
				for k in range(0, count):
					var p := a.lerp(b, float(k) / count)
					detail.bar(p, p + Vector3.UP * 0.88, 0.016, _p.metal, F.GLOSS)
					if kind == "hoa_sat" and posmod(k, 3) == 1:
						var q := a.lerp(b, float(k + 1) / count)
						detail.bar(p + Vector3.UP * 0.25, q + Vector3.UP * 0.6, 0.014, _p.metal, F.GLOSS)
						detail.bar(p + Vector3.UP * 0.6, q + Vector3.UP * 0.25, 0.014, _p.metal, F.GLOSS)
	for i in 3:
		for h: float in [0.1, 0.9]:
			base.bar(corners[i] + Vector3.UP * h, corners[i + 1] + Vector3.UP * h, 0.045 if h > 0.5 else 0.025, ALUMINIUM if kind == "kinh" else _p.metal, F.METAL if kind == "kinh" else F.GLOSS)


## Chuồng cọp: song sắt kín từ lan can lên sàn tầng trên.
func _cage(x0: float, x1: float, y: float, out: float) -> void:
	var z := out - 0.05
	var top: float = y + _p.floor_height - 0.15
	var count := int((x1 - x0) / 0.14)
	for k in count + 1:
		var x := lerpf(x0 + 0.05, x1 - 0.05, float(k) / count)
		detail.bar(Vector3(x, y + 0.9, z), Vector3(x, top, z), 0.014, _p.metal, F.GLOSS)
	for h: float in [1.6, 2.4]:
		detail.bar(Vector3(x0 + 0.05, y + h, z), Vector3(x1 - 0.05, y + h, z), 0.02, _p.metal, F.GLOSS)


func _laundry(x0: float, x1: float, y: float, z: float) -> void:
	detail.bar(Vector3(x0, y, z), Vector3(x1, y, z), 0.02, ALUMINIUM, F.METAL)
	var x := x0 + 0.1
	while x < x1 - 0.35:
		var w := _rng.randf_range(0.28, 0.5)
		var h := _rng.randf_range(0.45, 0.85)
		var c: Color = CLOTHES[posmod(_rng.randi(), CLOTHES.size())]
		var sway := _rng.randf_range(-0.05, 0.08)
		detail.sheet(Vector3(x + 0.03, y - h, z + sway), Vector3(x + w - 0.03, y - h, z + sway), Vector3(x + w, y - 0.02, z), Vector3(x, y - 0.02, z), S.CANVAS, c, F.MATTE, 0.8)
		x += w + _rng.randf_range(0.05, 0.2)


## Hiên lõm: cả tầng lùi vào 1,1 m, hai cột hai bên.
func _loggia_bay(x0: float, x1: float, y: float) -> void:
	var deep := 1.1
	var top: float = y + _p.floor_height
	for x: float in [x0, x1 - 0.28]:
		base.box(Vector3(x, y, -deep), Vector3(x + 0.28, top, 0.0), _wall_surface, _wall, F.MATTE, Kit.BACK | Kit.ENDS)
	base.box(Vector3(x0, top - 0.42, -deep), Vector3(x1, top, 0.02), _wall_surface, _p.trim, F.MATTE, Kit.BACK | Kit.TOP)
	base.ao = 0.55
	detail.ao = 0.7
	base.quad(Vector3(x0, y + 0.02, 0), Vector3(x1, y + 0.02, 0), Vector3(x1, y + 0.02, -deep), Vector3(x0, y + 0.02, -deep), S.FLOOR, Color(0.7, 0.55, 0.45))
	var door := Rect2(x0 + 0.55, y + 0.06, x1 - x0 - 1.1, 2.4)
	wall(x0 + 0.28, x1 - 0.28, y, top - 0.42, -deep, [door], _wall_surface, _wall)
	var was := detail.frame
	glazing(door, -deep, 4, _p.wood)
	_set_frame(was)
	if _rng.randf() < 0.5:
		detail.stamp(Props.get_kit("ac"), Transform3D(Basis(Vector3.UP, PI / 2), Vector3(x0 + 0.28, top - 1.15, -0.55)), 0.8)
	if _rng.randf() < 0.4:
		_laundry(x0 + 0.4, x1 - 0.4, y + 2.2, -0.4)
	base.ao = 1.0
	detail.ao = 1.0
	_railing(x0 + 0.26, x1 - 0.26, y + 0.02, 0.0, _p.railing if _p.railing != "tuong" else "song_sat")
	for i in _rng.randi_range(0, 3):
		pot(Vector3(lerpf(x0 + 0.5, x1 - 0.5, _rng.randf()), y + 0.02, -0.28), _rng.randf_range(0.5, 0.8))


## Mặt kính hiện đại: ô kính lớn, đố nhôm, lam đứng, mảng ốp gạch.
func _glass_bay(x0: float, x1: float, y: float) -> void:
	var width := x1 - x0
	var tiles := width * 0.24
	var hole := Rect2(x0 + tiles + 0.12, y + 0.35, width - tiles - 0.3, _p.floor_height - 0.65)
	wall(x0, x1, y, y + _p.floor_height, 0, [hole], S.TILE if _p.seed & 1 else _wall_surface, _wall)
	glazing(hole, 0.0, 3, Color(0.2, 0.21, 0.22))
	for i in 5:
		var x := x0 + 0.16 + i * tiles / 5
		base.box(Vector3(x, y - 0.05, 0), Vector3(x + 0.05, y + _p.floor_height - 0.05, 0.16), S.PLAIN, _p.wood, F.GLOSS, Kit.BACK | Kit.ENDS)
	base.box(Vector3(x0, y - 0.08, 0), Vector3(x1, y + 0.12, 0.2), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)
	if _rng.randf() < 0.5:
		detail.stamp(Props.get_kit("ac"), Transform3D(Basis(), Vector3(hole.end.x - 0.6, y - 0.1 + _p.floor_height - 0.65, 0.05)))


## Tầng trệt phía mặt bên của nhà góc: gian đầu cũng là cửa hàng có biển và mái hiên, các gian sau là cửa cuốn, cửa sổ, cửa phụ.
func _side_ground(length: float, corner: String) -> void:
	var y1: float = _p.ground_height
	var bays := maxi(2, roundi(length / 3.7))
	var step := length / bays
	var holes: Array[Rect2] = []
	var kinds := PackedStringArray()
	for b in bays:
		# Gian sát góc phố là gian đầu với nhà góc phải, gian cuối với nhà góc trái.
		var from_corner := b if corner == "right" else bays - 1 - b
		var x := step * b
		if from_corner == bays - 1:
			kinds.append("door")
			holes.append(Rect2(x + step / 2 - 0.55, 0.04, 1.1, 2.4))
		elif from_corner == 1 and posmod(_p.seed, 3) == 0:
			kinds.append("window")
			holes.append(Rect2(x + step / 2 - 0.8, 1.15, 1.6, 1.35))
		else:
			kinds.append("shop")
			holes.append(Rect2(x + 0.3, 0.02, step - 0.6, y1 - 0.95))
	base.ao = 0.85
	wall(0, length, 0, y1, 0, holes, _wall_surface, _wall)
	for i in holes.size():
		var h: Rect2 = holes[i]
		var a := h.position
		var b := h.end
		var z := -0.12
		match kinds[i]:
			"door":
				base.quad(Vector3(a.x, a.y, z), Vector3(b.x, a.y, z), Vector3(b.x, b.y, z), Vector3(a.x, b.y, z), S.PLAIN, _p.metal, F.GLOSS)
				for k: float in [0.25, 0.5, 0.75]:
					detail.box(Vector3(a.x + 0.08, a.y + h.size.y * k, z), Vector3(b.x - 0.08, a.y + h.size.y * k + 0.05, -0.09), S.PLAIN, _p.metal, F.GLOSS, Kit.BACK)
			"window":
				glazing(h, 0.0, 2, FRAME_WHITE)
				_iron_bars(h, 0.04)
			"shop":
				if (_p.seed + i) & 1:
					glazing(h, 0.0, 4, FRAME_WHITE if _p.seed & 1 else Color(0.25, 0.26, 0.27), false)
					base.quad(Vector3(a.x + 0.1, 0.2, z - 0.02), Vector3(b.x - 0.9, 0.2, z - 0.02), Vector3(b.x - 0.9, 1.7, z - 0.02), Vector3(a.x + 0.1, 1.7, z - 0.02), S.GOODS, Color(0.55, 0.55, 0.55), F.GLASS)
				else:
					base.quad(Vector3(a.x, a.y, z), Vector3(b.x, a.y, z), Vector3(b.x, b.y, z), Vector3(a.x, b.y, z), S.SHUTTER, _p.metal, F.GLOSS)
				_side_cover(a.x - 0.2, b.x + 0.2, y1 - 0.8, 1.35)
	var bare := 0.0
	for i in holes.size():
		if kinds[i] == "window":
			continue
		_dado(bare, holes[i].position.x)
		bare = holes[i].end.x
	_dado(bare, length)
	if _p.shop != "":
		var wide := minf(length * 0.62, 5.2)
		var x := 0.25 if corner == "right" else length - wide - 0.25
		var out: float = 0.98 if _p.seed & 1 == int(corner == "right") else 0.1
		base.box(Vector3(x, y1 - 0.62, out), Vector3(x + wide, y1 - 0.62 + wide / 4.92, out + 0.14), S.PLAIN, Color(0.42, 0.42, 0.43), F.GLOSS, Kit.FRONT)
		pictures.picture(Vector3(x, y1 - 0.62, out + 0.14), Vector3(x + wide, y1 - 0.62, out + 0.14), Vector3(x + wide, y1 - 0.62 + wide / 4.92, out + 0.14), Vector3(x, y1 - 0.62 + wide / 4.92, out + 0.14), _p.sign.rect)
	for at: float in [0.12, length * 0.52]:
		detail.tube(PackedVector3Array([Vector3(at, 0.1, 0.07), Vector3(at, _top, 0.07)]), PackedFloat32Array([0.05, 0.05]), 6, S.PLAIN, Color(0.62, 0.62, 0.6))
	base.ao = 1.0


## Chân tường ốp gạch giữa hai cửa.
func _dado(x0: float, x1: float) -> void:
	if x1 - x0 > 0.05:
		base.box(Vector3(x0, 0, 0), Vector3(x1, 0.8, 0.03), S.TILE, _p.trim.darkened(0.25), F.MATTE, Kit.BACK | Kit.BOTTOM)


func _side_cover(x0: float, x1: float, y: float, out: float) -> void:
	base.sheet(Vector3(x0, y - 0.45, out), Vector3(x1, y - 0.45, out), Vector3(x1, y, 0.02), Vector3(x0, y, 0.02), S.CANVAS, _p.cover_color, F.MATTE, 0.5)
	base.sheet(Vector3(x0, y - 0.66, out + 0.02), Vector3(x1, y - 0.66, out + 0.02), Vector3(x1, y - 0.45, out), Vector3(x0, y - 0.45, out), S.CANVAS, _p.cover_color.darkened(0.08), F.MATTE, 0.7)
	for x: float in [x0 + 0.03, x1 - 0.03]:
		detail.bar(Vector3(x, y - 0.95, 0.02), Vector3(x, y - 0.46, out - 0.03), 0.028, Props.GREY, F.METAL)


func _roof(corner: String) -> void:
	var kind: String = _p.roof
	if kind == "mai_ngoi":
		_tiled_roof()
		return
	_parapet(corner)
	match kind:
		"mai_ton":
			_tin_roof()
		"tum":
			_stair_room()
			_tank()
		"san_thuong":
			_stair_room()
			_tank()
			if _rng.randf() < 0.6:
				for i in 5:
					pot(Vector3(_rng.randf_range(0.4, _w - 0.4), _top, -_rng.randf_range(0.3, 0.6)), _rng.randf_range(0.7, 1.3))
			if _rng.randf() < 0.5:
				_laundry(0.5, _w - 0.5, _top + 2.0, -2.2)
	if _rng.randf() < 0.35:
		_antenna(Vector3(_w * 0.7, _top + 0.9, -1.2))
	if _rng.randf() < 0.3:
		_flag()


func _parapet(corner: String) -> void:
	var h := PARAPET
	var t := 0.12
	var pattern := posmod(_rng.randi(), 3)
	base.box(Vector3(0, _top - 0.14, 0), Vector3(_w, _top + 0.1, 0.22), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)
	if pattern == 0:
		base.box(Vector3(0, _top, -t), Vector3(_w, _top + h, 0), _wall_surface, _wall, F.MATTE, Kit.BOTTOM)
		base.box(Vector3(-0.0, _top + h, -t - 0.04), Vector3(_w, _top + h + 0.08, 0.05), S.PLASTER, _p.trim, F.MATTE, Kit.BOTTOM)
	else:
		base.box(Vector3(0, _top, -t), Vector3(_w, _top + 0.3, 0), _wall_surface, _wall, F.MATTE, Kit.BOTTOM)
		_railing(0.0, _w, _top + 0.28, 0.03, "con_tien" if pattern == 1 and _p.old else ("song_sat" if _p.railing == "tuong" else _p.railing))
	for x: float in [0.0, _w - t]:
		base.box(Vector3(x, _top, -_d), Vector3(x + t, _top + h, -t), S.OLD_PLASTER, CONCRETE, F.MATTE, Kit.BOTTOM | Kit.FRONT)
	# Trán nhà cũ: mảng giật cấp giữa mặt tiền.
	if _p.old and corner == "" and pattern == 0:
		var m := _w / 2
		base.box(Vector3(m - 0.9, _top + h, -t), Vector3(m + 0.9, _top + h + 0.45, 0.02), _wall_surface, _wall, F.MATTE, Kit.BOTTOM)
		base.box(Vector3(m - 1.0, _top + h + 0.45, -t - 0.03), Vector3(m + 1.0, _top + h + 0.54, 0.07), S.PLASTER, _p.trim)
		base.box(Vector3(m - 0.35, _top + h + 0.1, 0.02), Vector3(m + 0.35, _top + h + 0.36, 0.05), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)


func _stair_room() -> void:
	var from := -_rng.randf_range(2.6, 4.5)
	var w := _w * _rng.randf_range(0.5, 0.75)
	var x := 0.0 if _p.seed & 1 else _w - w
	var y := _top + 2.5
	base.box(Vector3(x, _top, from - 3.4), Vector3(x + w, y, from), S.OLD_PLASTER, _wall.lerp(CONCRETE, 0.4), F.MATTE, Kit.BOTTOM)
	base.box(Vector3(x - 0.25, y, from - 3.6), Vector3(minf(x + w + 0.25, _w), y + 0.1, from + 0.45), S.CONCRETE, CONCRETE)
	base.quad(Vector3(x + 0.4, _top + 0.02, from + 0.01), Vector3(x + 1.25, _top + 0.02, from + 0.01), Vector3(x + 1.25, _top + 2.05, from + 0.01), Vector3(x + 0.4, _top + 2.05, from + 0.01), S.PLAIN, _p.metal, F.GLOSS)


func _tank() -> void:
	var on_top := _rng.randf() < 0.7
	var kit := Props.get_kit("tank" if _rng.randf() < 0.65 else "tank_up")
	base.stamp(kit, Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.2, 0.2)), Vector3(_w * (0.35 if _p.seed & 1 else 0.65), _top + (2.6 if on_top else 0.0), -_rng.randf_range(4.8, 5.6) if on_top else -1.5)))


## Mái tôn dốc trên khung thép, che cả sân thượng và nhô ra khỏi mặt tiền.
func _tin_roof() -> void:
	var c: Color = _p.tin
	var front := 0.65
	var back := -_d * 0.7
	var y0 := _top + 2.35
	var y1 := y0 + _rng.randf_range(0.5, 1.1)
	base.sheet(Vector3(-0.05, y0, front), Vector3(_w + 0.05, y0, front), Vector3(_w + 0.05, y1, back), Vector3(-0.05, y1, back), S.TIN, c, F.GLOSS, 0.4)
	base.box(Vector3(-0.05, y0 - 0.16, front - 0.02), Vector3(_w + 0.05, y0 + 0.03, front + 0.02), S.PLAIN, c.darkened(0.15), F.GLOSS)
	for x: float in [0.1, _w - 0.1]:
		base.bar(Vector3(x, _top, -0.1), Vector3(x, y0 + 0.05, -0.1), 0.08, Color(0.45, 0.47, 0.48), F.GLOSS)
		base.bar(Vector3(x, _top + 1.75, -0.1), Vector3(x, y0 - 0.02, front - 0.1), 0.04, Color(0.45, 0.47, 0.48), F.GLOSS)
		base.bar(Vector3(x, _top, -4.0), Vector3(x, y0 + 0.4, -4.0), 0.08, Color(0.45, 0.47, 0.48), F.GLOSS)
	# Phía trong mái tối: một vách lùi sâu.
	base.ao = 0.4
	base.quad(Vector3(0, _top, -4.2), Vector3(_w, _top, -4.2), Vector3(_w, y0 + 0.35, -4.2), Vector3(0, y0 + 0.35, -4.2), S.OLD_PLASTER, _wall.lerp(CONCRETE, 0.5))
	base.ao = 1.0
	if _rng.randf() < 0.6:
		_laundry(0.4, _w - 0.4, _top + 2.0, -0.8)


## Mái ngói hai dốc, nóc chạy song song mặt đường.
func _tiled_roof() -> void:
	var out := 0.55
	var ridge := -minf(4.2, _d * 0.4)
	var rise := 1.9
	var y0 := _top - 0.12
	var y1 := y0 + rise
	base.sheet(Vector3(-0.08, y0, out), Vector3(_w + 0.08, y0, out), Vector3(_w + 0.08, y1, ridge), Vector3(-0.08, y1, ridge), S.ROOF_TILE, Color.WHITE, F.MATTE, 0.5)
	base.quad(Vector3(_w + 0.08, y0, ridge * 2 - out), Vector3(-0.08, y0, ridge * 2 - out), Vector3(-0.08, y1, ridge), Vector3(_w + 0.08, y1, ridge), S.ROOF_TILE, Color.WHITE)
	for x: float in [0.0, _w]:
		var a := Vector3(x, _top, 0)
		var b := Vector3(x, _top, ridge * 2)
		var c := Vector3(x, y1 - 0.05, ridge)
		if x > 0.0:
			base.quad(a, b, c, c, S.OLD_PLASTER, CONCRETE)
		else:
			base.quad(b, a, c, c, S.OLD_PLASTER, CONCRETE)
	base.tube(PackedVector3Array([Vector3(-0.1, y1 + 0.02, ridge), Vector3(_w + 0.1, y1 + 0.02, ridge)]), PackedFloat32Array([0.13, 0.13]), 6, S.ROOF_TILE, Color(0.8, 0.72, 0.7))
	base.box(Vector3(-0.08, y0 - 0.12, out - 0.05), Vector3(_w + 0.08, y0 + 0.0, out - 0.01), S.PLAIN, _p.wood)
	base.box(Vector3(0, _top - 0.4, 0), Vector3(_w, _top - 0.18, 0.12), S.PLASTER, _p.trim, F.MATTE, Kit.BACK)


func _antenna(at: Vector3) -> void:
	detail.bar(at, at + Vector3.UP * 2.6, 0.03, ALUMINIUM, F.METAL)
	for i in 6:
		detail.bar(at + Vector3(-0.35 + i * 0.03, 2.5, -0.5 + i * 0.2), at + Vector3(0.35 - i * 0.03, 2.5, -0.5 + i * 0.2), 0.014, ALUMINIUM, F.METAL)
	detail.bar(at + Vector3(0, 2.5, -0.55), at + Vector3(0, 2.5, 0.6), 0.02, ALUMINIUM, F.METAL)


## Cờ đỏ sao vàng cắm chéo ở tầng hai, như phố ngày lễ.
func _flag() -> void:
	var foot := Vector3(0.25, _p.ground_height + 0.7, 0.08)
	var tip := foot + Vector3(0, 1.5, 1.25)
	detail.bar(foot, tip, 0.03, Color(0.75, 0.72, 0.65))
	var rect: Rect2 = Materials.signs("flag")[0].rect
	# Lá cờ rủ: bốn dải uốn nhẹ.
	var along := (foot - tip).normalized()
	for i in 4:
		var u0 := i / 4.0
		var u1 := (i + 1) / 4.0
		var a := _flag_point(tip, along, 0.0, u0)
		var b := _flag_point(tip, along, 0.0, u1)
		var c := _flag_point(tip, along, 1.0, u0)
		var d := _flag_point(tip, along, 1.0, u1)
		var part := Rect2(rect.position.x + rect.size.x * u0, rect.position.y, rect.size.x / 4, rect.size.y)
		pictures.picture(c, d, b, a, part)
		pictures.picture(d, c, a, b, Rect2(part.end.x, part.position.y, -part.size.x, part.size.y))


func _flag_point(tip: Vector3, along: Vector3, down: float, out: float) -> Vector3:
	return tip + along * (0.05 + down * 0.75) + Vector3(out * 0.95, -out * 0.42 - 0.1 * sin(out * PI), 0.09 * sin(out * 5.0 + down))
