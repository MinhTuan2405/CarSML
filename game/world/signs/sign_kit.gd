extends RefCounted
## Gom mọi mặt của biển và cột vào một lưới, một vật liệu. Khung của biển: x sang phải người xem, y lên, +z về phía người xem.

const Library := preload("res://world/signs/library.gd")

const METAL := Color(0.62, 0.64, 0.65)
const BACK := Color(0.5, 0.52, 0.53)
const TRACKING := 0.06

var frame := Transform3D.IDENTITY
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _colors := PackedColorArray()
var _custom := PackedByteArray()


func triangles() -> int:
	return _points.size() / 3


## Tam giác theo chiều kim đồng hồ khi nhìn từ phía pháp tuyến.
func _corner(p: Vector3, n: Vector3, uv: Vector2, ink: Color, ground: Color, film: bool) -> void:
	_points.append(frame * p)
	_normals.append((frame.basis * n).normalized())
	_uvs.append(uv)
	_colors.append(ink)
	_custom.append_array([ground.r8, ground.g8, ground.b8, 255 if film else 0])


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uv: Rect2, ink: Color, ground: Color, film: bool) -> void:
	var t := [uv.position + Vector2(0, uv.size.y), uv.end, uv.position + Vector2(uv.size.x, 0), uv.position]
	for i: int in [0, 2, 1, 0, 3, 2]:
		_corner([a, b, c, d][i], n, t[i], ink, ground, film)


## Một điểm trắng giữa ô `white` của tấm ảnh, để tô một màu.
static func _plain() -> Rect2:
	var r: Rect2 = Library.tile("marks", "white").rect
	return Rect2(r.get_center(), Vector2.ZERO)


## Hình chữ nhật một màu, tâm (x, y).
func rect(x: float, y: float, w: float, h: float, z: float, color: Color) -> void:
	_quad(Vector3(x - w / 2, y - h / 2, z), Vector3(x + w / 2, y - h / 2, z), Vector3(x + w / 2, y + h / 2, z), Vector3(x - w / 2, y + h / 2, z), Vector3.BACK, _plain(), color, color, true)


## Một hình của tấm ảnh trong ô vuông cạnh `size`, tâm (x, y).
func mark(name: String, x: float, y: float, size: float, z: float, ink: Color, ground: Color) -> void:
	var h := size / 2
	_quad(Vector3(x - h, y - h, z), Vector3(x + h, y - h, z), Vector3(x + h, y + h, z), Vector3(x - h, y + h, z), Vector3.BACK, Library.tile("marks", name).rect, ink, ground, true)


static func text_width(text: String, cap: float) -> float:
	var w := 0.0
	for c in text:
		w += _advance(c) + TRACKING
	return maxf(0.0, w - TRACKING) * cap


static func _advance(c: String) -> float:
	return 0.38 if c == " " else float(Library.tile("glyphs", c).advance)


## Một dòng chữ: chữ hoa cao `cap`, chân chữ ở `y`. `align` 0 là x ở mép trái, 0.5 là giữa, 1 là mép phải. Dài quá `limit` thì nén ngang.
func text(line: String, x: float, y: float, cap: float, z: float, ink: Color, ground: Color, align := 0.0, limit := INF) -> void:
	var box := Library.glyph_box()
	var width := text_width(line, cap)
	var squeeze := minf(1.0, limit / maxf(width, 1e-6))
	var edge: float = box.edge
	var drop: float = box.drop
	var tall: float = box.height
	var pen := x - width * squeeze * align
	for c in line:
		if c != " ":
			var g := Library.tile("glyphs", c)
			var wide: float = g.width
			var left := pen - edge * cap * squeeze
			var right := left + wide * cap * squeeze
			var low := y - drop * cap
			var high := low + tall * cap
			_quad(Vector3(left, low, z), Vector3(right, low, z), Vector3(right, high, z), Vector3(left, high, z), Vector3.BACK, g.rect, ink, ground, true)
		pen += (_advance(c) + TRACKING) * cap * squeeze


## Tấm biển: mặt trước theo `outline` (ngược chiều kim đồng hồ, lồi), lưng và cạnh bằng kim loại. `face` là ô ảnh (rỗng là tô màu `color`);
## `unit` đổi đơn vị của ô ảnh ra mét.
func plate(outline: PackedVector2Array, face: Dictionary, unit: float, color := Color.WHITE) -> void:
	const THICK := 0.02
	var half: float = face.get("half", 1.0)
	var uv := func(p: Vector2) -> Vector2:
		if face.is_empty():
			return _plain().position
		var r: Rect2 = face.rect
		return r.get_center() + Vector2(p.x, -p.y) / (half * unit) * r.size / 2
	var plain := _plain().position
	var ink := Color(color, 1.0 if face.is_empty() else 0.0)
	var n := outline.size()
	for i in range(1, n - 1):
		for j: int in [0, i + 1, i]:
			var p := outline[j]
			_corner(Vector3(p.x, p.y, 0), Vector3.BACK, uv.call(p), ink, color, true)
		for j: int in [0, i, i + 1]:
			_corner(Vector3(outline[j].x, outline[j].y, -THICK), Vector3.FORWARD, plain, BACK, BACK, false)
	for i in n:
		var a := outline[i]
		var b := outline[posmod(i + 1, n)]
		var out := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		_quad(Vector3(a.x, a.y, -THICK), Vector3(b.x, b.y, -THICK), Vector3(b.x, b.y, 0), Vector3(a.x, a.y, 0), out, _plain(), BACK, BACK, false)


## Thanh tròn từ a tới b.
func tube(a: Vector3, b: Vector3, radius: float, sides := 10, color := METAL) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized()
	var v := axis.cross(u)
	var plain := _plain().position
	for i in sides:
		var n0 := u * cos(TAU * i / sides) + v * sin(TAU * i / sides)
		var n1 := u * cos(TAU * (i + 1) / sides) + v * sin(TAU * (i + 1) / sides)
		var p := [a + n0 * radius, a + n1 * radius, b + n1 * radius, b + n0 * radius]
		var n := [n0, n1, n1, n0]
		for j: int in [0, 2, 1, 0, 3, 2]:
			_corner(p[j], n[j], plain, color, color, false)
		for j: int in [3, 2]:
			_corner(p[j], axis, plain, color, color, false)
		_corner(b, axis, plain, color, color, false)


func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_CUSTOM0] = _custom
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, Library.material())
	return mesh


## Đa giác lồi một màu, chỉ có mặt trước; `outline` ngược chiều kim đồng hồ.
func sheet(outline: PackedVector2Array, z: float, color: Color) -> void:
	var plain := _plain().position
	for i in range(1, outline.size() - 1):
		for j: int in [0, i + 1, i]:
			_corner(Vector3(outline[j].x, outline[j].y, z), Vector3.BACK, plain, color, color, true)
