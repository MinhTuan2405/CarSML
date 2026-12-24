extends Node3D
## Xem mạng đường từ trên xuống: tên nút, tên và tốc độ từng đoạn, chiều từng làn, liên kết làn qua nút, vạch dừng, chỗ đặt
## đèn và biển, ô đỗ, lỗi dữ liệu. Chạy: godot --path game -- --road-view [mã file trong data/roads]
## Kéo chuột để dời, lăn để phóng, F về toàn cảnh, L tắt mở lớp chú thích, R đọc lại file sau khi sửa.

const RoadPath := preload("res://world/road_path.gd")
const Road := preload("res://world/road.gd")
const Surroundings := preload("res://world/environment.gd")

const HEIGHT := 400.0
const TURNS := {
	"straight": Color("4fc3f7"), "left": Color("ffb74d"), "right": Color("81c784"), "u_turn": Color("e57373"),
	"merge": Color("ba68c8"), "diverge": Color("f06292"), "through": Color("b0bec5"),
}
const FORWARD := Color("fff176")
const BACKWARD := Color("ff8a65")
const PROBLEM := Color("ff1744")
## Mũi tên trên làn cách nhau chừng này điểm ảnh.
const ARROW_GAP := 110.0
## Gần hơn mức này (mét trên một điểm ảnh) thì mới ghi số làn.
const DETAIL := 0.35

var file := "thu_nut_giao"
var overlay := true

var _net: RefCounted
var _road: Node3D
var _camera := Camera3D.new()
var _sheet := Control.new()
var _font: Font = load("res://tex/font.ttf")
var _problems: Array = []
var _nodes: Array = []
var _segments: Array = []
var _lanes: Array = []
var _links: Array = []
var _stops: Array = []
var _spots: Array = []
var _stalls: Array = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var i := args.find("--road-view")
	if i >= 0 and i + 1 < args.size():
		file = args[i + 1]
	add_child(Surroundings.new())
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.rotation.x = -PI / 2
	_camera.near = 1.0
	_camera.far = HEIGHT * 2
	add_child(_camera)
	_camera.current = true
	var layer := CanvasLayer.new()
	add_child(layer)
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.draw.connect(_draw_sheet)
	layer.add_child(_sheet)
	reload()
	fit()


func reload() -> void:
	show_text(FileAccess.get_file_as_string(RoadPath.data_dir().path_join("roads/%s.json" % file)))


## Dữ liệu hỏng thì giữ hình của lần đọc được gần nhất và ghi lỗi lên trên.
func show_text(text: String) -> void:
	var net: RefCounted = ClassDB.instantiate("CarSmlRoads")
	_problems = net.call("load_text", text)
	if _problems.is_empty():
		_net = net
		_nodes = net.call("nodes")
		_segments = net.call("segments")
		_lanes = net.call("lanes")
		_links = net.call("links").filter(func(l: Dictionary) -> bool: return not l.points.is_empty())
		_stops = net.call("stop_lines")
		_spots = net.call("spots")
		_stalls = net.call("stalls")
		if _road:
			_road.free()
		var path := RoadPath.new()
		path.net = net
		_road = Road.new(path)
		add_child(_road)
	_sheet.queue_redraw()


## Điều đang hiện, cho test.
func shown() -> Dictionary:
	var names := _nodes.map(func(n: Dictionary) -> String: return n.id)
	names.sort()
	return {
		"nodes": names, "lanes": _lanes.size(), "links": _links.size(), "speeds": _segments.size(),
		"problems": _problems.map(func(p: Dictionary) -> String: return p.text),
	}


## Nhìn trọn mạng.
func fit() -> void:
	if _segments.is_empty():
		return
	var box := AABB(_segments[0].points[0], Vector3.ZERO)
	for s: Dictionary in _segments:
		for p: Vector3 in s.points:
			box = box.expand(p)
	var view := get_viewport().get_visible_rect().size
	look(box.get_center(), maxf(box.size.z, box.size.x * view.y / view.x) * 1.12 + 40.0)


## `size` là số mét theo chiều cao khung hình.
func look(center: Vector3, size: float) -> void:
	_camera.position = Vector3(center.x, HEIGHT, center.z)
	_camera.size = size
	_sheet.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var move: Vector2 = event.relative * _meters_per_pixel()
		look(_camera.position - Vector3(move.x, 0, move.y), _camera.size)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var factor := 0.85 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.85
		look(_camera.position, clampf(_camera.size * factor, 15.0, 8000.0))
	elif event is InputEventKey and event.pressed:
		match event.physical_keycode:
			KEY_F:
				fit()
			KEY_R:
				reload()
			KEY_L:
				overlay = not overlay
				_sheet.queue_redraw()
			KEY_ESCAPE:
				get_tree().quit()


func _meters_per_pixel() -> float:
	return _camera.size / get_viewport().get_visible_rect().size.y


func _at(p: Vector3) -> Vector2:
	return _camera.unproject_position(p)


func _draw_sheet() -> void:
	if overlay:
		_draw_lanes()
		_draw_marks()
		_draw_names()
	_draw_problems()


func _draw_lanes() -> void:
	var close := _meters_per_pixel() < DETAIL
	for lane: Dictionary in _lanes:
		var line := _project(lane.points)
		var color := FORWARD if lane.lane > 0 else BACKWARD
		_sheet.draw_polyline(line, Color(color, 0.75), 1.5, true)
		var arrows := _arrows(line, color)
		if close and not arrows.is_empty():
			_label(arrows[arrows.size() / 2] + Vector2(6, -6), str(lane.lane), 13, color)
	for link: Dictionary in _links:
		var line := _project(link.points)
		_sheet.draw_polyline(line, TURNS[link.turn], 2.0, true)
		_arrow(line[line.size() / 2], line[line.size() / 2] - line[line.size() / 2 - 1], TURNS[link.turn])


func _draw_marks() -> void:
	for stop: Dictionary in _stops:
		_sheet.draw_line(_at(stop.from), _at(stop.to), Color.RED, 3.0)
	for spot: Dictionary in _spots:
		_sheet.draw_circle(_at(spot.transform.origin), 4.0, Color.RED if spot.kind == "signal" else Color.DODGER_BLUE)
	if _meters_per_pixel() < DETAIL:
		for stall: Dictionary in _stalls:
			var t: Transform3D = stall.transform
			_arrow(_at(t.origin), _at(t * Vector3.FORWARD) - _at(t.origin), Color.WHITE)


func _draw_names() -> void:
	for s: Dictionary in _segments:
		var middle: Vector3 = s.points[s.points.size() / 2]
		var limits := PackedStringArray()
		for i in range(1, s.speeds.size(), 2):
			limits.append("%d" % s.speeds[i])
		_label(_at(middle) + Vector2(10, 22), "%s  %s km/h" % [s.id, " → ".join(limits)], 15, Color.WHITE)
	for n: Dictionary in _nodes:
		_sheet.draw_arc(_at(n.at), 9.0, 0, TAU, 24, Color.CYAN, 2.0, true)
		_label(_at(n.at) + Vector2(12, -10), "%s (cao %.1f m)" % [n.id, n.at.y], 17, Color.CYAN)
	var y := 26.0
	for row: Array in [["làn chiều xuôi", FORWARD], ["làn chiều ngược", BACKWARD], ["qua nút: thẳng", TURNS.straight], ["rẽ trái", TURNS.left], ["rẽ phải", TURNS.right], ["vạch dừng, chỗ đèn", Color.RED], ["chỗ biển", Color.DODGER_BLUE]]:
		_sheet.draw_rect(Rect2(16, y - 10, 22, 8), row[1])
		_label(Vector2(46, y), row[0], 15, Color.WHITE)
		y += 22.0


func _draw_problems() -> void:
	if _problems.is_empty():
		return
	for p: Dictionary in _problems:
		if p.has("at"):
			var at := _at(Vector3(p.at.x, 0, p.at.y))
			for d: float in [-1.0, 1.0]:
				_sheet.draw_line(at + Vector2(-12, -12 * d), at + Vector2(12, 12 * d), PROBLEM, 4.0)
	var size := _sheet.size
	var rows := mini(_problems.size(), 12)
	var top := size.y - 50.0 - rows * 24.0
	_sheet.draw_rect(Rect2(0, top, size.x, size.y - top), Color(0.15, 0, 0, 0.85))
	_label(Vector2(20, top + 26), "%s.json có %d lỗi:" % [file, _problems.size()], 18, PROBLEM)
	for i in rows:
		_label(Vector2(20, top + 52 + i * 24), _problems[i].text, 16, Color.WHITE)


func _project(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(_at(p))
	return out


## Mũi tên dọc đường gấp khúc. Trả vị trí các mũi tên.
func _arrows(line: PackedVector2Array, color: Color) -> PackedVector2Array:
	var out := PackedVector2Array()
	var left := ARROW_GAP / 2
	for i in range(1, line.size()):
		var d := line[i] - line[i - 1]
		left -= d.length()
		if left <= 0.0:
			_arrow(line[i], d, color)
			out.append(line[i])
			left = ARROW_GAP
	return out


func _arrow(at: Vector2, way: Vector2, color: Color) -> void:
	if way.length() < 1e-3:
		return
	var f := way.normalized() * 6.0
	var r := f.orthogonal() * 0.7
	_sheet.draw_colored_polygon(PackedVector2Array([at + f, at - f + r, at - f - r]), color)


func _label(at: Vector2, text: String, size: int, color: Color) -> void:
	_sheet.draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, 0.85))
	_sheet.draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
