extends RefCounted
## Tài xế máy: lái xe theo làn bằng đúng các đầu vào mà người chơi có. Dùng cho test, đo FPS và chụp ảnh dọc đường.

const RoadPath := preload("res://world/road_path.gd")
const Traffic := preload("res://traffic/traffic.gd")

const WHEELBASE := 2.941
const MAX_STEER := deg_to_rad(35.0)
const HALF_LENGTH := 2.5

var target_kmh := 90.0
var lane := 1
## Tới lý trình này thì phanh dừng hẳn.
var stop_at := INF

var _path: RoadPath
var _traffic: Traffic
var _s := -1.0


func _init(path: RoadPath, traffic: Traffic) -> void:
	_path = path
	_traffic = traffic


func drive(car: Node3D, _delta: float) -> Dictionary:
	var state: Dictionary = car.state
	var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": ""}
	if state.selector != "D":
		c.gear = "D"
		return c
	var at := _path.locate(car.position, _s)
	_s = at.x
	var v: float = state.speed
	var x := _path.lane_x(at.x, lane)
	# Bám điểm nhìn trước trên tim làn.
	var ahead := 7.0 + 0.45 * maxf(v, 0.0)
	var goal: Vector3 = car.global_transform.affine_inverse() * _path.at(at.x + ahead, _path.lane_x(at.x + ahead, lane))
	c.steer = clampf(atan(2.0 * WHEELBASE * goal.x / Vector2(goal.x, goal.z).length_squared()) / MAX_STEER, -1, 1)
	var want := target_kmh / 3.6
	var front: Dictionary = _traffic.gap_ahead(at.x, x, signf(lane), HALF_LENGTH) if _traffic else {"gap": INF, "speed": INF}
	if front.gap < INF:
		want = minf(want, maxf(0.0, front.speed + (front.gap - 8.0 - 1.2 * v) * 0.4))
	if stop_at < INF:
		want = minf(want, sqrt(maxf(0.0, (stop_at - at.x) * 2.0 * 2.5)))
	c.throttle = clampf((want - v) * 0.35 + 0.12, 0, 1) if want > 0.3 else 0.0
	c.brake = clampf((v - want - 0.8) * 0.25, 0, 1) if want > 0.3 else 0.6
	return c
