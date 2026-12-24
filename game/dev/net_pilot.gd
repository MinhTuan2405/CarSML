extends RefCounted
## Tài xế máy cho mạng đường: đi theo làn mà lõi chọn (`path.drive_x`), giữ giới hạn tốc độ, tự chậm lại trước chỗ cong.
## Chỉ dùng các đầu vào mà người chơi có, như autopilot.gd. Không biết đèn, biển, nhường đường: đó là việc của v0.4.

const RoadPath := preload("res://world/road_path.gd")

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
var hold := 0.6

var _path: RoadPath
var _s := -1.0


## `from` là lý trình lúc bắt đầu lái, khi không phải ở điểm đầu.
func _init(path: RoadPath, from := -1.0) -> void:
	_path = path
	_s = from


func drive(car: Node3D, _delta: float) -> Dictionary:
	var state: Dictionary = car.state
	var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": ""}
	if state.selector != "D":
		c.gear = "D"
		return c
	if _s < 0.0:
		_s = _path.start
	_s = _path.locate(car.position, _s).x
	var v: float = state.speed
	var ahead := aim + 0.4 * maxf(v, 0.0)
	var goal: Vector3 = car.global_transform.affine_inverse() * _path.at(_s + ahead, _path.drive_x(_s + ahead))
	c.steer = clampf(atan(2.0 * WHEELBASE * goal.x / Vector2(goal.x, goal.z).length_squared()) / MAX_STEER, -1, 1)
	var want := _wanted_speed()
	if stop_at < INF:
		want = minf(want, sqrt(maxf(0.0, (stop_at - _s) * 2.0 * 2.5)))
	c.throttle = clampf((want - v) * 0.35 + 0.12, 0, 1) if want > 0.3 else 0.0
	c.brake = clampf((v - want - 0.4) * 0.3, 0, 1) if want > 0.3 else hold
	return c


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
