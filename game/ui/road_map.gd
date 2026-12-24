extends RefCounted
## Bản đồ 2D của một mạng đường: các đường trên mặt bằng (x đông, y nam, mét) và cách vẽ chúng. Màn hình GPS trong xe và màn hình chọn
## tuyến cùng dùng, nên file mạng nào cũng hiện được.

## Vẽ từ dưới lên: đường nhỏ trước.
const CLASSES := ["street", "ramp", "expressway"]
## Bề rộng theo điểm ảnh, không theo mét, để nhìn xa vẫn thấy.
const WIDTHS := {"street": 9.0, "ramp": 9.0, "expressway": 15.0}
## Lấy một điểm mỗi chừng này mét.
const STEP := 6

## Mỗi đường: `class`, `name`, `line` (PackedVector2Array), `middle` (chỗ đặt tên).
var roads: Array[Dictionary] = []
var bounds := Rect2()


## `net` là `CarSmlRoads` đã đọc xong file.
func _init(net: RefCounted) -> void:
	for segment: Dictionary in net.call("segments"):
		var line := flat(segment.points, STEP)
		if roads.is_empty():
			bounds = Rect2(line[0], Vector2.ZERO)
		for p in line:
			bounds = bounds.expand(p)
		roads.append({"class": segment.get("class"), "name": segment.name, "line": line, "middle": line[line.size() / 2]})
	roads.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return CLASSES.find(a["class"]) < CLASSES.find(b["class"]))


static func flat(points: PackedVector3Array, step: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, points.size(), step):
		out.append(Vector2(points[i].x, points[i].z))
	var last := points[-1]
	out.append(Vector2(last.x, last.z))
	return out


## Vẽ mọi đường, `scale` điểm ảnh mỗi mét. Viền trước, ruột sau, để ngã tư liền nhau.
func draw(on: CanvasItem, scale: float, border: Color, fill: Color, wide := 1.0) -> void:
	var lines := roads.map(func(r: Dictionary) -> PackedVector2Array: return sized(r.line, scale))
	for pass_: Array in [[border, 5.0], [fill, 0.0]]:
		for i in roads.size():
			stroke(on, lines[i], pass_[0], (WIDTHS[roads[i]["class"]] + pass_[1]) * wide)


## Đường tính bằng mét -> điểm ảnh.
static func sized(line: PackedVector2Array, scale: float) -> PackedVector2Array:
	return Transform2D(0.0, Vector2.ONE * scale, 0.0, Vector2.ZERO) * line


## Đường gấp khúc có đầu bo tròn.
static func stroke(on: CanvasItem, line: PackedVector2Array, color: Color, width: float) -> void:
	on.draw_polyline(line, color, width, true)
	for end: Vector2 in [line[0], line[-1]]:
		on.draw_circle(end, width / 2, color, true, -1.0, true)


## Tên đường đặt ở `place` (điểm bản đồ -> điểm màn hình), bỏ tên nằm ngoài `area` hoặc đè lên tên khác hay lên `taken`.
func draw_names(on: CanvasItem, font: Font, size: int, place: Transform2D, area: Rect2, color: Color, outline: Color, taken: Array[Rect2] = []) -> void:
	var seen := {}
	var used := taken.duplicate()
	for i in range(roads.size() - 1, -1, -1):
		var road := roads[i]
		if road.name == "" or seen.has(road.name):
			continue
		var wide := font.get_string_size(road.name, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
		var at: Vector2 = place * road.middle
		var box := Rect2(at - wide / 2, wide).grow(4)
		if not area.encloses(box) or used.any(func(r: Rect2) -> bool: return r.intersects(box)):
			continue
		seen[road.name] = true
		used.append(box)
		label(on, font, size, at, road.name, color, outline)


## Chữ có viền, tâm ở `at`.
static func label(on: CanvasItem, font: Font, size: int, at: Vector2, text: String, color: Color, outline: Color) -> void:
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var foot := at + Vector2(-wide / 2, (font.get_ascent(size) - font.get_descent(size)) / 2)
	on.draw_string_outline(font, foot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 4), outline)
	on.draw_string(font, foot, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Tỉ lệ và chỗ đặt để `box` (mét) vừa khít `area` (điểm ảnh).
static func fit(box: Rect2, area: Rect2) -> Transform2D:
	var scale := minf(area.size.x / maxf(box.size.x, 1.0), area.size.y / maxf(box.size.y, 1.0))
	return Transform2D(0.0, Vector2.ONE * scale, 0.0, area.get_center() - box.get_center() * scale)
