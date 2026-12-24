extends RefCounted
## Tài xế máy cho mạng đường: đi theo làn mà lõi chọn (`path.drive_x`), giữ giới hạn tốc độ, tự chậm lại trước chỗ cong.
## Chỉ dùng các đầu vào mà người chơi có, như autopilot.gd. Đưa `signals` vào thì dừng ở vạch khi đèn đỏ.
## Đưa `traffic` vào thì bám xe trước, và chờ xe băng ngang ở vạch dừng; không có thì coi như đường trống.

const RoadPath := preload("res://world/road_path.gd")
const TrafficSense := preload("res://dev/traffic_sense.gd")

const WHEELBASE := 2.941
const MAX_STEER := deg_to_rad(35.0)
## Gia tốc ngang chấp nhận khi vào cong và gia tốc phanh, m/s².
const SIDE := 2.2
const BRAKING := 2.0
const PREVIEW := 90.0

## Tới lý trình này thì phanh dừng hẳn.
var stop_at := INF
var top_kmh := 100.0
## Điểm ngắm cách xe chừng này khi đứng yên; ngắn thì bám làn sát hơn ở chỗ rẽ gắt.
var aim := 4.0
var braking := BRAKING
## Lực đạp phanh ở mét cuối trước chỗ dừng.
var hold := 0.3

## Mũi xe dừng trước vạch chừng này, m; mũi xe cách gốc xe NOSE.
const GAP := 0.8
const NOSE := 2.5
## Đèn vàng mà phải phanh gấp hơn mức này mới kịp dừng thì đi luôn, m/s².
const HARD := 3.5

var _path: RoadPath
var _signals: Node3D
var _lights: Array[Dictionary] = []
## Lý trình của vạch dừng đang phải chờ, INF là không chờ.
var _wait_at := INF
var _s := -1.0
var _sense: TrafficSense


## `from` là lý trình lúc bắt đầu lái, khi không phải ở điểm đầu.
func _init(path: RoadPath, from := -1.0, signals: Node3D = null, traffic: Node3D = null) -> void:
	_path = path
	_s = from
	_signals = signals
	if signals:
		_lights = signals.on_route(path)
	if traffic:
		_sense = TrafficSense.new(path, traffic)


func drive(car: Node3D, _delta: float) -> Dictionary:
	var state: Dictionary = car.state
	var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": ""}
	if state.selector != "D":
		c.gear = "D"
		return c
	if _s < 0.0:
		_s = _path.start
	var here := _path.locate(car.position, _s)
	_s = here.x
	var v: float = state.speed
	var ahead := aim + 0.4 * maxf(v, 0.0)
	var goal: Vector3 = car.global_transform.affine_inverse() * _path.at(_s + ahead, _path.drive_x(_s + ahead))
	c.steer = clampf(atan(2.0 * WHEELBASE * goal.x / Vector2(goal.x, goal.z).length_squared()) / MAX_STEER, -1, 1)
	var want := _wanted_speed()
	_watch_light(v)
	var stop := minf(stop_at, _wait_at)
	if stop < INF:
		want = minf(want, sqrt(maxf(0.0, (stop - _s) * 2.0 * 2.5)))
	var free := want
	if _sense:
		want = minf(want, _sense.speed_behind(_s, here.y, v))
	c.throttle = clampf((want - v) * 0.35 + 0.12, 0, 1) if want > 0.3 else 0.0
	c.brake = clampf((v - want - 0.4) * 0.3, 0, 1) if want > 0.3 else hold
	# Chỉ xe trước mới bắt chậm lại thì phanh vừa đủ, không đạp hết.
	if want < free and v > 1.0:
		c.brake = minf(c.brake, maxf(0.3, _sense.needed / 7.0))
	return c


func _watch_light(v: float) -> void:
	_wait_at = INF
	for l: Dictionary in _lights:
		var left: float = l.s - NOSE - _s
		if left < 0.0:
			continue
		var light: Dictionary = _signals.light_for(l.segment, l.lane, l.turn)
		if light.light != "green" and (light.light == "red" or v * v / 2.0 / maxf(left, 0.1) < HARD):
			_wait_at = l.s - NOSE - GAP
		elif _sense and left < maxf(6.0, v * v / 2.0 / BRAKING) and v * v / 2.0 / maxf(left, 0.1) < HARD and _sense.crosses(_s, v):
			_wait_at = l.s - NOSE - GAP
		return


func _wanted_speed() -> float:
	var best := top_kmh / 3.6
	var d := 0.0
	while d < PREVIEW:
		var s := _s + d
		var bend := absf(_path.curvature(s))
		# Làn nằm phía trong khúc cong thì cong gắt hơn đường gốc.
		bend /= maxf(0.2, 1.0 - _path.curvature(s) * _path.drive_x(s))
		var here := minf(_path.speed_limit(s) / 3.6, sqrt(SIDE / maxf(bend, 1e-4)))
		best = minf(best, sqrt(here * here + 2.0 * braking * d))
		d += 2.0
	return best
