extends RefCounted
## Một tuyến đi, nhìn như một con đường duy nhất: đọc từ data/roads/<id>.json qua lõi Rust (`CarSmlRoads`, định dạng ở
## data/roads/README.md). Mọi thứ đặt trên đường đều hỏi file này.
## `s` là lý trình (m) dọc tuyến, `x` là lệch ngang so với đường gốc của tuyến, dương về bên phải chiều đi của người chơi.
## Tuyến có thể đi qua nhiều đoạn và nút giao. Mặt cắt đổi theo `s` thì dùng `lane_x`, `edge_at`...; các biến `rail`, `edge`...
## là mặt cắt ở điểm đầu, đúng cho mọi `s` khi `uniform`; tuyến khác thì `follow` cập nhật chúng theo chỗ xe đang ở.

const STEP := 1.0
## Tôn sóng nhô ra khỏi lưng tôn chừng này.
const RAIL_BULGE := 0.085
## Số cột của `sides` ở mỗi bên: median, inner_line, outer_line, border, edge.
const SIDE_VALUES := 5
## Phần xe chạy hẹp hơn mức này (m) thì chưa phải một làn.
const MIN_LANE := 3.0
const OCCUPIED_CELL := 16.0

## Cả mạng đường (`CarSmlRoads`): lưới, định vị theo làn, tìm đường. Xem crates/godot/src/roads.rs.
var net: RefCounted
## Tuyến trong file dữ liệu: `id`, `name`, `destination`, `grip`, `gantries`, `boards`, `traffic`, `first_km`...
var data: Dictionary
var length := 0.0
var start := 0.0
var start_lane := 1
var finish := 0.0
## Ra khỏi khoảng này thì trò chơi đưa xe về điểm đầu.
var limit_min := 0.0
var limit_max := 0.0
## Mặt cắt không đổi suốt tuyến và hai bên như nhau.
var uniform := true
## Vị trí ngang của các mép, tính cho bên phải.
var median := 0.0
var inner_line := 0.0
var outer_line := 0.0
var rail := 0.0
var edge := 0.0
## Mặt va chạm của hộ lan ngoài và của dải phân cách, chỗ gân tôn nhô ra nhất. Không có hộ lan thì là ±INF.
var rail_face := 0.0
var median_face := 0.0
var lane_width := 0.0
var lanes := 0
var field_level := 0.0
## Tên các đoạn đi qua, "-" đứng trước là đi ngược; `starts` là lý trình bắt đầu mỗi đoạn.
var segments := PackedStringArray()
var starts := PackedFloat64Array()

var _alone := true
var _points := PackedVector3Array()
var _headings := PackedFloat64Array()
var _drive := PackedFloat64Array()
var _speeds := PackedFloat64Array()
var _sides := PackedFloat64Array()
var _walks := PackedFloat64Array()
var _rails := PackedByteArray()
var _lanes := {}
## Ô vuông -> [(x, z, bán kính)] của những thứ đã đặt cạnh đường.
var _occupied := {}


## Đọc file đường `id`, lấy tuyến `route` (rỗng là tuyến đầu tiên). Trả chuỗi rỗng khi được, không thì trả nội dung lỗi.
func load_file(id: String, route := "") -> String:
	net = ClassDB.instantiate("CarSmlRoads")
	var problems: Array = net.call("load_file", id)
	if not problems.is_empty():
		var lines := problems.slice(0, 8).map(func(p: Dictionary) -> String: return p.text)
		if problems.size() > lines.size():
			lines.append("và %d lỗi khác" % (problems.size() - lines.size()))
		return "roads/%s.json:\n%s" % [id, "\n".join(lines)]
	return use_route(route)


## Đổi sang tuyến khác của cùng mạng.
func use_route(route := "") -> String:
	var ids: PackedStringArray = net.call("route_ids")
	if ids.is_empty():
		return "file đường không có tuyến nào"
	var found: Dictionary = net.call("route", route if route != "" else ids[0])
	if found.is_empty():
		return "không có tuyến \"%s\"" % route
	data = JSON.parse_string(found.info)
	start = data.start
	start_lane = int(data.start_lane)
	finish = data.finish
	limit_min = data.limits[0]
	limit_max = data.limits[1]
	field_level = net.call("field_level")
	_measure(found)
	return ""


## Đường khác của cùng mạng tới cùng đích: bảng của `guide_start` hoặc `rerouted`. File này giữ nguyên, để cảnh và xe giao thông dựng
## theo nó không bị xáo.
func detour(found: Dictionary) -> RefCounted:
	var other: RefCounted = get_script().new()
	other._take_detour(self, found)
	return other


func _take_detour(from: RefCounted, found: Dictionary) -> void:
	net = from.net
	data = from.data.duplicate()
	data.merge({"start": found.start, "finish": found.finish, "limits": found.limits}, true)
	start = found.start
	finish = found.finish
	limit_min = found.limits[0]
	limit_max = found.limits[1]
	field_level = from.field_level
	start_lane = from.start_lane
	_measure(found)
	start_lane = mini(start_lane, lanes)


func _measure(found: Dictionary) -> void:
	segments = found.segments
	starts = found.starts
	_points = found.points
	_headings = found.headings
	_drive = found.drive
	_speeds = found.speeds
	_sides = found.sides
	_walks = found.walks
	_rails = found.rails
	_lanes = found.lanes
	length = (_points.size() - 1) * STEP
	uniform = found.uniform
	_alone = uniform and net.call("segments").size() == 1
	_take_section(start, 1.0)
	# Làn vượt quá số làn ở chỗ đó trùng với làn ngoài cùng.
	lanes = 1
	while _lanes.has(lanes + 1) and absf(_sample(_lanes[lanes + 1], start) - _sample(_lanes[lanes], start)) > 0.1:
		lanes += 1
	lane_width = (outer_line - inner_line) / lanes


## Bản đã xuất đọc thư mục data cạnh file exe, khi phát triển thì đọc ở gốc repo (giống CarSim).
static func data_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("data")
	return ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()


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
	if not uniform:
		return net.call("ground_height", at(s, x))
	var road := frame(s).origin.y
	return lerpf(road, field_level, clampf((absf(x) - edge) / toe(s), 0.0, 1.0))


## Bề ngang của mái taluy, dốc 1:2.
func toe(s: float) -> float:
	return (frame(s).origin.y - field_level) * 2.0


## Tim làn ở mặt cắt đang ghi trong các biến của file này. Tuyến có mặt cắt đổi thì dùng `lane_x`.
func lane_center(lane: int) -> float:
	return signf(lane) * (inner_line + (absi(lane) - 0.5) * lane_width)


## Tim làn tại lý trình s. Làn vượt quá số làn đang có thì lấy làn ngoài cùng.
func lane_x(s: float, lane: int) -> float:
	if uniform:
		return lane_center(lane)
	return _sample(_lanes[lane], s)


## Ở lý trình s có làn chạy chiều `way` không (1 cùng chiều tuyến, -1 ngược lại). Đường dẫn một chiều thì không có làn ngược.
func has_lanes(s: float, way: float) -> bool:
	return uniform or _side(s, way, 2) - _side(s, way, 1) > MIN_LANE


## Lệch ngang nên chạy để đi hết tuyến: đúng làn trước khi rẽ, nhập, tách.
func drive_x(s: float) -> float:
	return _sample(_drive, s)


## Độ cong của đường gốc, 1/m, dương là cong phải.
func curvature(s: float) -> float:
	var i := clampi(roundi(s / STEP), 2, _headings.size() - 3)
	return (_headings[i + 2] - _headings[i - 2]) / (4.0 * STEP)


func speed_limit(s: float) -> float:
	return _speeds[clampi(int(s / STEP), 0, _speeds.size() - 1)]


## Mép nhựa, tính cho bên `side` (1 phải, -1 trái), luôn là số dương khi đường gốc nằm trong mặt đường.
func edge_at(s: float, side: float) -> float:
	return edge if uniform else _side(s, side, 4)


## Lưng hộ lan hoặc mép bó vỉa.
func border_at(s: float, side: float) -> float:
	return rail if uniform else _side(s, side, 3)


## Mép ngoài cùng, kể cả vỉa hè.
func walk_at(s: float, side: float) -> float:
	var i := clampi(roundi(s / STEP), 0, _points.size() - 1)
	return _walks[i * 2 + (0 if side > 0.0 else 1)]


## Giữa dải phân cách; khác 0 ở chỗ đường gốc của tuyến còn đang dịch về tim đường.
func median_center(s: float) -> float:
	return 0.0 if uniform else (_side(s, 1.0, 0) - _side(s, -1.0, 0)) / 2.0


func has_rail(s: float, side: float) -> bool:
	return _flags(s) & (1 if side > 0.0 else 2) != 0


func has_barrier(s: float) -> bool:
	return _flags(s) & 4 != 0


## Điểm `p` cách mọi mặt đường ít nhất `margin` mét. Mạng chỉ có một đoạn, mặt cắt không đổi, thì mọi thứ đặt theo mặt cắt đã đúng chỗ.
func is_clear(p: Vector3, margin: float) -> bool:
	return _alone or (net.call("is_clear", p, margin) and not _is_occupied(p, margin))


## Ghi nhận một chỗ đã có nhà, cây (hình tròn trên mặt bằng), để thứ đặt sau tránh ra.
func occupy(p: Vector3, radius: float) -> void:
	for x in range(floori((p.x - radius) / OCCUPIED_CELL), floori((p.x + radius) / OCCUPIED_CELL) + 1):
		for z in range(floori((p.z - radius) / OCCUPIED_CELL), floori((p.z + radius) / OCCUPIED_CELL) + 1):
			_occupied.get_or_add(Vector2i(x, z), []).append(Vector3(p.x, p.z, radius))


func _is_occupied(p: Vector3, margin: float) -> bool:
	if _occupied.is_empty():
		return false
	for x in range(floori((p.x - margin) / OCCUPIED_CELL), floori((p.x + margin) / OCCUPIED_CELL) + 1):
		for z in range(floori((p.z - margin) / OCCUPIED_CELL), floori((p.z + margin) / OCCUPIED_CELL) + 1):
			for c: Vector3 in _occupied.get(Vector2i(x, z), []):
				if Vector2(c.x - p.x, c.y - p.z).length() < c.z + margin:
					return true
	return false


## Đưa mặt cắt tại chỗ xe đang ở vào các biến `rail`, `edge`...
func follow(place: Vector2) -> void:
	if not uniform:
		_take_section(place.x, 1.0 if place.y >= 0.0 else -1.0)


func _take_section(s: float, side: float) -> void:
	median = _side(s, side, 0)
	inner_line = _side(s, side, 1)
	outer_line = _side(s, side, 2)
	rail = _side(s, side, 3)
	edge = _side(s, side, 4)
	rail_face = rail - RAIL_BULGE if has_rail(s, side) else INF
	median_face = median if has_barrier(s) else -INF


func _flags(s: float) -> int:
	return _rails[clampi(roundi(s / STEP), 0, _rails.size() - 1)]


func _side(s: float, side: float, value: int) -> float:
	var t := clampf(s / STEP, 0.0, _points.size() - 1.001)
	var i := int(t)
	var column := value + (0 if side > 0.0 else SIDE_VALUES)
	return lerpf(_sides[i * SIDE_VALUES * 2 + column], _sides[(i + 1) * SIDE_VALUES * 2 + column], t - i)


func _sample(values: PackedFloat64Array, s: float) -> float:
	var t := clampf(s / STEP, 0.0, values.size() - 1.001)
	var i := int(t)
	return lerpf(values[i], values[i + 1], t - i)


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


## Hướng của tuyến tại s, rad: 0 là -Z, dương là quay phải.
func heading(s: float) -> float:
	return _sample(_headings, s)
