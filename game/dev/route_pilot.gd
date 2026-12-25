extends "res://dev/net_pilot.gd"
## Tài xế máy cho cả tuyến đang chơi: ra khỏi ô đỗ, theo đèn ở nút có đèn, dừng hẳn ở vạch dừng không có đèn rồi đi tiếp, còn lại như net_pilot.gd.

const WAIT := 1.0
const PARKING_KMH := 9.0
## Lệch khỏi làn quá mức này thì coi như chưa ra tới đường.
const JOINED := 0.4
## Bắt đầu ôm cua khi còn cách tim làn chừng này: bán kính quay của xe ở góc lái lớn.
const TURN_IN := 6.2

## Lý trình các vạch dừng không có đèn, và khoảng từ mũi xe tới vạch ở mỗi lần đã dừng.
var stops: Array[float] = []
var gaps: Array[float] = []
var joined := true

var _next := 0
var _stood := 0.0


func _init(path: RoadPath, from := -1.0, signals: Node3D = null, traffic: Node3D = null) -> void:
	super(path, from, signals, traffic)
	aim = 2.6
	hold = 0.35
	braking = 1.4
	for s in stop_stations(path):
		if not _lights.any(func(l: Dictionary) -> bool: return absf(l.s - s) < 1.0):
			stops.append(s)
	joined = path.data.start_pose == null or from >= 0.0
	var at := maxf(from, path.start)
	while _next < stops.size() and stops[_next] < at + NOSE:
		_next += 1


## Lý trình mọi vạch dừng nằm ngang làn mà tuyến đi.
static func stop_stations(path: RoadPath) -> Array[float]:
	var out: Array[float] = []
	for l: Dictionary in path.net.call("stop_lines"):
		var middle := path.locate((l.from + l.to) / 2)
		if not l.segment in path.segments and not ("-" + l.segment) in path.segments:
			continue
		if absf(path.drive_x(middle.x) - middle.y) < l.from.distance_to(l.to) / 2:
			out.append(middle.x)
	out.sort()
	return out


func drive(car: Node3D, delta: float) -> Dictionary:
	stop_at = stops[_next] - NOSE - GAP if _next < stops.size() else INF
	var c := super.drive(car, delta)
	var v: float = car.state.speed
	if not joined:
		var here := _path.locate(car.position, _s)
		var lane := _path.drive_x(here.x)
		# Đi thẳng khỏi ô đỗ tới khi đủ gần làn thì mới ôm cua ra đường.
		if here.y - lane > TURN_IN:
			c.steer = 0.0
		joined = absf(here.y - lane) < JOINED
		c.throttle = clampf((PARKING_KMH / 3.6 - v) * 0.35, 0, 0.4) if c.gear == "" else 0.0
		c.brake = 1.0 if c.gear != "" else clampf((v * 3.6 - PARKING_KMH - 1.0) * 0.1, 0, 0.5)
		# Còn trong bãi mà đường đang có xe tới thì đứng chờ.
		var waits: bool = _sense and here.y - lane > TURN_IN and _sense.crosses(here.x, v, PARKING_KMH / 3.6, true)
		if waits or (_sense and _sense.someone_before(car.global_transform)):
			c.throttle = 0.0
			c.brake = 0.6
		return c
	if _next < stops.size() and absf(v) < 0.05 and stop_at - _s < 1.5:
		_stood += delta
		if _stood > WAIT and not (_sense and _sense.crosses(_s, v)):
			_stood = 0.0
			gaps.append(stops[_next] - _path.locate(car.position, _s).x - NOSE)
			_next += 1
	return c
