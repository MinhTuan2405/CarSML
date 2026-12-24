extends RefCounted
## Tài xế máy cho góc phố mẫu: giữ làn thẳng dọc phố chính về phía -z, hoặc đánh lái hẳn sang một bên để thử đâm vào nhà.

const WHEELBASE := 2.941
const MAX_STEER := deg_to_rad(35.0)

var lane: float
var target_kmh: float
## Qua vạch z này thì giữ nguyên góc lái `swerve` (phần của góc lái lớn nhất); mặc định không bao giờ.
var swerve_z := -INF
var swerve := 0.0


func _init(lane_x: float, speed_kmh: float) -> void:
	lane = lane_x
	target_kmh = speed_kmh


func drive(car: Node3D, _delta: float) -> Dictionary:
	var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": ""}
	if car.state.selector != "D":
		c.gear = "D"
		return c
	var v: float = car.state.speed
	if car.position.z < swerve_z:
		c.steer = swerve
	else:
		var goal: Vector3 = car.global_transform.affine_inverse() * Vector3(lane, 0, car.position.z - 7.0 - 0.45 * maxf(v, 0.0))
		c.steer = clampf(atan(2.0 * WHEELBASE * goal.x / Vector2(goal.x, goal.z).length_squared()) / MAX_STEER, -1, 1)
	var want := target_kmh / 3.6
	c.throttle = clampf((want - v) * 0.35 + 0.12, 0, 1)
	c.brake = clampf((v - want - 0.8) * 0.25, 0, 1)
	return c
