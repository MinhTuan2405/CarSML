extends RefCounted
## Tài xế cố tình đâm: chạy thẳng theo làn tới đủ tốc độ rồi đánh lái về một phía và giữ ga.

const Autopilot := preload("res://dev/autopilot.gd")

var kmh: float
## Dương là đâm sang phải, độ lớn là phần góc lái.
var steer: float
var hitting := false

var _cruise: Autopilot


func _init(cruise: Autopilot, speed_kmh: float, steer_input: float) -> void:
	_cruise = cruise
	kmh = speed_kmh
	steer = steer_input
	_cruise.target_kmh = speed_kmh + 5.0


func drive(car: Node3D, delta: float) -> Dictionary:
	if car.state.speed_kmh >= kmh:
		hitting = true
	if not hitting:
		return _cruise.drive(car, delta)
	return {"throttle": 0.6, "brake": 0.0, "steer": steer, "handbrake": 0.0, "gear": ""}
