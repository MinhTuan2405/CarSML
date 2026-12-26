extends RefCounted
## Vẽ mặt một biển vào `SignKit`, gốc ở tâm biển. Biển hình cố định lấy ô ảnh; biển có chữ xếp chữ theo `layout` của thư viện:
## directions (I.414), name (tên đường, tên phố), expressway_start (IE.452), exit_distance (IE.454), exit_direction (IE.464b),
## exit_lane (IE.464a), exit_here (IE.474), merge (IE.467b, số mét ở `text`), text và length (biển phụ). Số đo cm của nhóm cao tốc theo phụ lục P của QCVN 41:2024/BGTVT.

const Library := preload("res://world/signs/library.gd")
const SignKit := preload("res://world/signs/sign_kit.gd")

## Chữ, vạch nằm trước mặt nền chừng này, m; lớp sau nằm trước lớp trước.
const LIFT := 0.0025


## Bề rộng, cao của biển (m). `item` là một biển của `CarSmlRoads.spots`, `min_kmh` cho IE.452.
static func size_of(item: Dictionary, size: String) -> Vector2:
	var sign := Library.sign_of(item.code)
	var u := Library.unit(sign, size)
	var fixed := Vector2(sign.dimensions.width, sign.dimensions.height) * u
	var layout: String = sign.get("layout", "")
	match layout:
		"expressway_start":
			return Vector2(maxf(3.6, 0.2 + 1.2 + 0.33 + _widest(item.text, 0.33) + 0.33 + 0.7 + 0.2), _start_top(item) + 1.6)
		"exit_distance":
			var top := 0.2 + 1.5 + 0.4 + SignKit.text_width(item.text[0], 0.4) + 0.4 + SignKit.text_width(_km(item), 0.33) + 0.4
			return Vector2(maxf(top, 0.2 + 1.5 + 0.4 + _widest(item.text.slice(1), 0.4) + 0.4), 1.4 + _exit_low(item))
		"exit_direction":
			return Vector2(0.4 + _widest(item.text, 0.4) + 1.35, 0.4 + 0.8 * _count(item.text))
		"exit_lane":
			return Vector2(0.8 + _widest(item.text, 0.4), 1.2 + 1.0)
		"name":
			# Tên dài thì biển dài thêm.
			return Vector2(maxf(fixed.x, SignKit.text_width(item.text[0], fixed.y * 0.38) + fixed.y * 0.5), fixed.y)
	return fixed


static func draw(kit: SignKit, item: Dictionary, size: String, min_kmh := 0.0) -> void:
	var sign := Library.sign_of(item.code)
	var u := Library.unit(sign, size)
	var whole := size_of(item, size)
	var ground := Library.color(sign.colors.ground)
	var layout: String = sign.get("layout", "")
	if layout == "":
		var code: String = item.code
		if sign.has("value"):
			code += "/%d" % int(item.value)
		kit.plate(_outline(sign.shape, whole, u), Library.tile("faces", code), u)
		return
	var ink := Library.color(sign.colors.symbol)
	kit.plate(_outline(sign.shape, whole, u), {}, 1.0, ground)
	match layout:
		"directions":
			_frame(kit, whole, 0.1 * u, 0.2 * u, ink, ground)
			_directions(kit, item, whole, u, ink, ground)
		"name":
			_frame(kit, whole, whole.y * 0.03, whole.y * 0.035, ink, ground)
			# Chữ có dấu chồng (Ố, Ậ) cao thêm gần nửa chữ, nên hạ chân chữ xuống chút.
			var cap := whole.y * 0.38
			kit.text(item.text[0], 0, -cap * 0.65, cap, LIFT * 3, ink, ground, 0.5, whole.x - whole.y * 0.4)
		"text", "length":
			var border := Library.color(sign.colors.border)
			var behind: String = sign.colors.ground
			_frame(kit, whole, 0.0 if behind == "white" else 0.1 * u, 0.2 * u, border, ground)
			var arrows := layout == "length"
			var cap := (2.2 if arrows else 2.8) * u
			kit.text(item.extra_text, 0, -cap / 2, cap, LIFT * 3, ink, ground, 0.5, whole.x - (5.0 if arrows else 1.6) * u)
			if arrows:
				for side: float in [-5.8, 5.8]:
					kit.mark("tall_up", side * u, 0, 5.0 * u, LIFT * 3, ink, ground)
		"expressway_start":
			_expressway_start(kit, item, whole, min_kmh, ink, ground)
		"exit_distance":
			_exit_distance(kit, item, whole, ink, ground)
		"exit_direction":
			_exit_direction(kit, item, whole, ink, ground)
		"exit_lane":
			_section(kit, 0, whole.y / 2 - 0.6, whole.x, 1.2, ink, ground)
			_section(kit, 0, -whole.y / 2 + 0.5, whole.x, 1.0, ink, ground)
			kit.text(item.text[0], 0, whole.y / 2 - 0.8, 0.4, LIFT * 3, ink, ground, 0.5)
			kit.mark("up_right", 0, -whole.y / 2 + 0.5, 0.75, LIFT * 3, ink, ground)
		"merge":
			_merge(kit, item, whole, ink, ground)
		"exit_here":
			_section(kit, 0, 0.5, whole.x, 1.8, ink, ground)
			_section(kit, 0, -0.9, whole.x, 1.0, ink, ground)
			kit.text("LỐI RA", 0, 0.55, 0.4, LIFT * 3, ink, ground, 0.5)
			kit.text("EXIT", 0, -0.05, 0.3, LIFT * 3, ink, ground, 0.5)
			kit.mark("up_right", 0, -0.9, 0.86, LIFT * 3, ink, ground)


## Đường bao ngược chiều kim đồng hồ, gốc ở tâm biển (tam giác: giữa chiều cao).
static func _outline(shape: String, size: Vector2, u: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	match shape:
		"circle":
			for i in 56:
				out.append(Vector2.from_angle(TAU * i / 56) * size.x / 2)
		"octagon":
			for i in 8:
				out.append(Vector2.from_angle(TAU * (i + 0.5) / 8) * size.x / 2 / cos(PI / 8))
		"diamond":
			for i in 4:
				out.append(Vector2.from_angle(TAU * i / 4) * size.x / 2)
		"triangle_up", "triangle_down":
			# Góc bo bán kính 0,5 z; gốc ở trọng tâm, như ô ảnh.
			var flip := 0.0 if shape == "triangle_up" else PI
			var r := 0.5 * u
			for i in 3:
				var a := PI / 2 + TAU * i / 3 + flip
				var center := Vector2.from_angle(a) * (size.y * 2 / 3 - 2 * r)
				for j in 5:
					out.append(center + Vector2.from_angle(a + lerpf(-PI / 3, PI / 3, j / 4.0)) * r)
		"arrow_right":
			var nose := size.y / 2 / tan(PI / 3)
			out = [Vector2(-size.x / 2, -size.y / 2), Vector2(size.x / 2 - nose, -size.y / 2), Vector2(size.x / 2, 0), Vector2(size.x / 2 - nose, size.y / 2), Vector2(-size.x / 2, size.y / 2)]
		_:
			out = [-size / 2, Vector2(size.x, -size.y) / 2, size / 2, Vector2(-size.x, size.y) / 2]
	return out


## Khoảng từ gốc của biển tới mép dưới và mép trên.
static func reach_of(item: Dictionary, size: String) -> Vector2:
	var s := size_of(item, size)
	var shape: String = Library.sign_of(item.code).shape
	match shape:
		"triangle_up":
			return Vector2(s.y / 3, s.y * 2 / 3 - 0.5 * Library.unit(Library.sign_of(item.code), size))
		"triangle_down":
			return Vector2(s.y * 2 / 3 - 0.5 * Library.unit(Library.sign_of(item.code), size), s.y / 3)
	return Vector2(s.y, s.y) / 2


static func _frame(kit: SignKit, size: Vector2, inset: float, width: float, ink: Color, ground: Color) -> void:
	kit.rect(0, 0, size.x - 2 * inset, size.y - 2 * inset, LIFT, ink)
	kit.rect(0, 0, size.x - 2 * (inset + width), size.y - 2 * (inset + width), LIFT * 2, ground)


## Một ngăn viền trắng của biển cao tốc: tâm (x, y), cỡ tính cả viền.
static func _section(kit: SignKit, x: float, y: float, w: float, h: float, ink: Color, ground: Color) -> void:
	kit.rect(x, y, w - 0.06, h - 0.02, LIFT, ink)
	kit.rect(x, y, w - 0.14, h - 0.10, LIFT * 2, ground)


static func _widest(lines: PackedStringArray, cap: float) -> float:
	var w := 0.0
	for l in lines:
		w = maxf(w, SignKit.text_width(l, cap))
	return w


## Số dòng, đã khai kiểu: phép tính trên giá trị không kiểu ở luồng phụ có thể làm game sập (V04-13).
static func _count(lines: PackedStringArray) -> int:
	return lines.size()


static func _km(item: Dictionary) -> String:
	return "%d km" % int(item.km)


static func _directions(kit: SignKit, item: Dictionary, size: Vector2, u: float, ink: Color, ground: Color) -> void:
	const CAP := 2.0
	var groups: Array = item.groups
	var lines := 0
	for g: Dictionary in groups:
		lines += _count(g.lines)
	# Mỗi dòng 3 z; phần còn lại chia đều cho lề của từng hướng. Nhiều dòng quá thì thu chữ.
	var row := minf(3.0, 18.8 / (lines + 0.4 * groups.size()))
	var cap := CAP * row / 3.0
	var pad := (19.4 - row * lines) / groups.size()
	var top := 9.7
	for i in groups.size():
		var g: Dictionary = groups[i]
		var high := pad + row * _count(g.lines)
		if i > 0:
			kit.rect(0, top * u, size.x - 0.6 * u, 0.4 * u, LIFT * 3, ink)
		var arrow_name: String = g.arrow
		var on_right := arrow_name == "right" or arrow_name == "up_right"
		var arrow := minf(4.4, high - 0.8)
		var x := 12.6 if on_right else -12.6
		kit.mark(arrow_name, x * u, (top - high / 2) * u, arrow * u, LIFT * 3, ink, ground)
		var left := -14.6 if on_right else -9.4
		for j in _count(g.lines):
			var base := top - pad / 2 - row * j - (row + cap) / 2
			kit.text(g.lines[j], left * u, base * u, cap * u, LIFT * 3, ink, ground, 0.0, 24.0 * u)
		top -= high


## Chiều cao ngăn trên của IE.452: các dòng cao 33 cm, dòng cuối 25 cm, cách nhau và cách mép bằng chiều cao chữ.
static func _start_top(item: Dictionary) -> float:
	return 0.33 + 0.66 * (_count(item.text) - 1) + 0.5


static func _expressway_start(kit: SignKit, item: Dictionary, size: Vector2, min_kmh: float, ink: Color, ground: Color) -> void:
	var top := _start_top(item)
	var y := size.y / 2 - top / 2
	_section(kit, 0, y, size.x, top, ink, ground)
	_section(kit, 0, -size.y / 2 + 0.8, size.x, 1.6, ink, ground)
	var yellow := Library.color("flash_yellow")
	var black := Library.color("black")
	var box := -size.x / 2 + 0.2 + 0.6
	kit.rect(box, y, 1.2, 0.55, LIFT * 3, yellow)
	kit.text(item.number, box, y - 0.15, 0.3, LIFT * 4, black, yellow, 0.5, 1.05)
	var center := (box + 0.6 + size.x / 2 - 0.9) / 2
	var base := size.y / 2 - 0.33
	var last := _count(item.text) - 1
	for i in last + 1:
		var cap := 0.33 if i < last else 0.25
		base -= cap
		kit.text(item.text[i], center, base, cap, LIFT * 3, ink, ground, 0.5)
		base -= cap
	var icon := size.x / 2 - 0.2 - 0.35
	kit.rect(icon, y, 0.7, 1.0, LIFT * 3, ink)
	kit.rect(icon, y, 0.64, 0.94, LIFT * 4, ground)
	kit.mark("road", icon, y, 0.94, LIFT * 5, ink, ground)
	# Tốc độ tối đa: đúng hình P.127; tối thiểu: đĩa xanh lam, số trắng.
	var low := -size.y / 2 + 0.8
	var frame := kit.frame
	var side := size.x / 6 if min_kmh > 0.0 else 0.0
	kit.frame = frame * Transform3D(Basis(), Vector3(-side, low, 0.022))
	kit.plate(_outline("circle", Vector2(1.0, 1.0), 1.0), Library.tile("faces", "P.127/%d" % int(item.value)), 0.1)
	kit.frame = frame
	if min_kmh > 0.0:
		var blue := Library.color("blue")
		kit.mark("disc", side, low, 1.0, LIFT * 3, blue, ground)
		kit.text("%d" % int(min_kmh), side, low - 0.19, 0.38, LIFT * 4, ink, blue, 0.5)


static func _exit_low(item: Dictionary) -> float:
	return maxf(2.2, 0.4 + 0.8 * (_count(item.text) - 1))


static func _exit_distance(kit: SignKit, item: Dictionary, size: Vector2, ink: Color, ground: Color) -> void:
	var low := _exit_low(item)
	var y := size.y / 2 - 0.7
	_section(kit, 0, y, size.x, 1.4, ink, ground)
	_section(kit, 0, -size.y / 2 + low / 2, size.x, low, ink, ground)
	var x := -size.x / 2 + 0.2 + 0.75
	var yellow := Library.color("flash_yellow")
	var black := Library.color("black")
	kit.rect(x, y, 1.5, 1.0, LIFT * 3, black)
	kit.rect(x, y, 1.44, 0.94, LIFT * 4, yellow)
	kit.text("LỐI RA", x, y + 0.02, 0.29, LIFT * 5, black, yellow, 0.5, 1.3)
	kit.text("EXIT", x, y - 0.37, 0.24, LIFT * 5, black, yellow, 0.5, 1.3)
	kit.text(item.text[0], x + 0.75 + 0.4, y - 0.2, 0.4, LIFT * 3, ink, ground)
	kit.text(_km(item), size.x / 2 - 0.4, y - 0.2, 0.33, LIFT * 3, ink, ground, 1.0)
	var middle := -size.y / 2 + low / 2
	kit.mark("fork", x, middle, 1.84, LIFT * 3, ink, ground)
	var lines: PackedStringArray = item.text.slice(1)
	for i in lines.size():
		var base := middle + 0.4 * lines.size() - 0.6 - 0.8 * i
		kit.text(lines[i], x + 0.75 + 0.4, base, 0.4, LIFT * 3, ink, ground)


## IE.467b, từ trên xuống: lề 33, hình 200, lề 33, chữ 33, cách 25, chữ 25, lề 33; ngăn dưới 100 với số cao 40.
static func _merge(kit: SignKit, item: Dictionary, size: Vector2, ink: Color, ground: Color) -> void:
	var top := size.y / 2
	_section(kit, 0, top - 1.91, size.x, 3.82, ink, ground)
	_section(kit, 0, 0.5 - top, size.x, 1.0, ink, ground)
	var frame := kit.frame
	kit.frame = frame * Transform3D(Basis(), Vector3(0, top - 1.33, 0.022))
	kit.plate(_outline("rect", Vector2(2.0, 2.0), 1.0), Library.tile("faces", item.code), 0.01)
	kit.frame = frame
	kit.text("NHẬP LÀN", 0, top - 2.99, 0.33, LIFT * 3, ink, ground, 0.5, 2.2)
	kit.text("MERGE LANE", 0, top - 3.49, 0.25, LIFT * 3, ink, ground, 0.5, 2.2)
	# Chữ m thấp hơn số.
	var wide := SignKit.text_width(item.text[0], 0.4)
	var all := wide + 0.15 + SignKit.text_width("m", 0.36)
	kit.text(item.text[0], -all / 2, 0.3 - top, 0.4, LIFT * 3, ink, ground)
	kit.text("m", all / 2, 0.3 - top, 0.36, LIFT * 3, ink, ground, 1.0)


static func _exit_direction(kit: SignKit, item: Dictionary, size: Vector2, ink: Color, ground: Color) -> void:
	# Nét chữ V trắng rộng 25 cm, lùi vào 8,5 cm so với mũi biển.
	var h := size.y / 2
	var slope := 1.0 / tan(PI / 3)
	var tip := size.x / 2 - 0.085 / sin(PI / 3)
	var thick := 0.25 / sin(PI / 3)
	var frame := kit.frame
	for side: float in [1.0, -1.0]:
		var reach := h - 0.1
		var p := [Vector2(tip, 0), Vector2(tip - reach * slope, reach * side), Vector2(tip - reach * slope - thick, reach * side), Vector2(tip - thick, 0)]
		if side < 0.0:
			p.reverse()
		kit.sheet(PackedVector2Array(p), LIFT, ink)
	kit.frame = frame
	for i in _count(item.text):
		kit.text(item.text[i], -size.x / 2 + 0.4, h - 0.8 - 0.8 * i, 0.4, LIFT * 3, ink, ground)
