extends RefCounted
## Tim đường và mặt cắt ngang, đọc từ data/roads/<id>.json. Mọi thứ đặt trên đường đều hỏi file này.
## `s` là lý trình (m) dọc tim đường, `x` là lệch ngang, dương về bên phải chiều đi của người chơi.
## Điểm đầu nằm ở gốc tọa độ, đường hướng về -Z.

const STEP := 1.0
## Tôn sóng nhô ra khỏi lưng tôn chừng này.
const RAIL_BULGE := 0.085

var data: Dictionary
var length := 0.0
var start := 0.0
var finish := 0.0
## Ra khỏi khoảng này thì trò chơi đưa xe về điểm đầu.
var limit_min := 0.0
var limit_max := 0.0
## Vị trí ngang của các mép, tính cho bên phải.
var median := 0.0
var inner_line := 0.0
var outer_line := 0.0
var rail := 0.0
var edge := 0.0
## Mặt va chạm của hộ lan ngoài và của dải phân cách, chỗ gân tôn nhô ra nhất.
var rail_face := 0.0
var median_face := 0.0
var lane_width := 0.0
var lanes := 0
var field_level := 0.0

var _points := PackedVector3Array()
var _headings := PackedFloat64Array()


## Trả chuỗi rỗng khi được, không thì trả nội dung lỗi.
func load_file(id: String) -> String:
	var path := data_dir().path_join("roads/%s.json" % id)
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		return "không đọc được %s" % path
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return "%s không phải JSON hợp lệ" % path
	data = parsed
	start = data.start
	finish = data.finish
	limit_min = data.limits[0]
	limit_max = data.limits[1]
	var c: Dictionary = data.section
	lanes = int(c.lanes)
	lane_width = c.lane_width
	median = c.median_half_width
	inner_line = median + c.inner_strip
	outer_line = inner_line + lanes * lane_width
	rail = outer_line + c.emergency_lane + c.outer_strip
	edge = rail + 0.4
	rail_face = rail - RAIL_BULGE
	median_face = median
	field_level = c.field_level
	_trace()
	if not (0.0 < limit_min and limit_min < start and start < finish and finish < limit_max and limit_max < length):
		return "%s: cần 0 < limits[0] < start < finish < limits[1] < %d" % [path, length]
	return ""


## Bản đã xuất đọc thư mục data cạnh file exe, khi phát triển thì đọc ở gốc repo (giống CarSim).
static func data_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("data")
	return ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()


func _trace() -> void:
	var x := 0.0
	var z := 0.0
	var heading := 0.0
	var k0: float = _curvature(data.initial_radius)
	_points = PackedVector3Array([Vector3.ZERO])
	_headings = PackedFloat64Array([0.0])
	for part: Array in data.alignment:
		var n := int(round(part[0] / STEP))
		var k1 := _curvature(part[1])
		for i in n:
			var k := lerpf(k0, k1, (i + 0.5) / n)
			var mid := heading + k * STEP / 2
			x += sin(mid) * STEP
			z -= cos(mid) * STEP
			heading += k * STEP
			_points.append(Vector3(x, 0, z))
			_headings.append(heading)
		k0 = k1
	length = (_points.size() - 1) * STEP
	# Dời cả tuyến để điểm đầu trùng gốc tọa độ, đường hướng -Z.
	var i0 := int(start / STEP)
	var turn := Basis(Vector3.UP, _headings[i0])
	var from := _points[i0]
	var h0 := _headings[i0]
	for i in _points.size():
		_points[i] = turn * (_points[i] - from)
		_points[i].y = _height(i * STEP)
		_headings[i] -= h0


func _curvature(radius: float) -> float:
	return 0.0 if radius == 0.0 else 1.0 / radius


func _height(s: float) -> float:
	var p: Array = data.profile
	for i in range(1, p.size()):
		if s <= p[i][0]:
			return lerpf(p[i - 1][1], p[i][1], smoothstep(p[i - 1][0], p[i][0], s))
	return p[-1][1]


## Hệ trục tại lý trình s: gốc ở tim đường, X sang phải, Y lên, -Z theo chiều đi.
func frame(s: float) -> Transform3D:
	var t := clampf(s / STEP, 0.0, _points.size() - 1.001)
	var i := int(t)
	var f := t - i
	var forward := (_points[i + 1] - _points[i]).normalized()
	var flat := Basis(Vector3.UP, -lerpf(_headings[i], _headings[i + 1], f))
	var right := flat.x
	var up := right.cross(forward).normalized()
	return Transform3D(Basis(right, up, -forward), _points[i].lerp(_points[i + 1], f))


func at(s: float, x: float, y := 0.0) -> Vector3:
	return frame(s) * Vector3(x, y, 0)


## Đặt một vật thẳng đứng cạnh đường; `flip` thì quay mặt về phía xe đang tới.
func upright(s: float, x: float, y := 0.0, flip := false) -> Transform3D:
	var f := frame(s)
	var i := int(clampf(s / STEP, 0.0, _points.size() - 1.0))
	return Transform3D(Basis(Vector3.UP, -_headings[i] + (PI if flip else 0.0)), f * Vector3(x, 0, 0) + Vector3.UP * y)


## Độ cao mặt đất (đường, taluy, đồng ruộng) tại vị trí ngang x.
func ground(s: float, x: float) -> float:
	var road := frame(s).origin.y
	return lerpf(road, field_level, clampf((absf(x) - edge) / toe(s), 0.0, 1.0))


## Bề ngang của mái taluy, dốc 1:2.
func toe(s: float) -> float:
	return (frame(s).origin.y - field_level) * 2.0


func lane_center(lane: int) -> float:
	return signf(lane) * (inner_line + (absi(lane) - 0.5) * lane_width)


## Tìm (s, x) của một điểm. `hint` là lý trình lần trước, chỉ dò quanh đó; âm thì dò cả tuyến.
func locate(p: Vector3, hint := -1.0) -> Vector2:
	var lo := 0
	var hi := _points.size() - 1
	var skip := 16
	if hint >= 0.0:
		lo = maxi(0, int(hint / STEP) - 40)
		hi = mini(hi, int(hint / STEP) + 40)
		skip = 1
	var best := lo
	for i in range(lo, hi + 1, skip):
		if _flat_distance(i, p) < _flat_distance(best, p):
			best = i
	if skip > 1:
		return locate(p, best * STEP)
	var f := frame(best * STEP)
	var d := p - f.origin
	return Vector2(best * STEP + d.dot(-f.basis.z), d.dot(f.basis.x))


func _flat_distance(i: int, p: Vector3) -> float:
	return Vector2(_points[i].x - p.x, _points[i].z - p.z).length_squared()
