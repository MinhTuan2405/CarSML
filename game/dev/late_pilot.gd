extends "res://dev/route_pilot.gd"
## `RoutePilot` phản ứng chậm 1 giây với xe và người (`late_sense.gd`), chạy đúng tốc độ giới hạn, đạp phanh được hết sức khi cần.

const LateSense := preload("res://dev/late_sense.gd")

var eyes: LateSense


func _init(path: RoadPath, from: float, signals: Node3D, traffic: Node3D) -> void:
	super(path, from, signals, traffic)
	eyes = LateSense.new(path, traffic)
	_sense = eyes


func drive(car: Node3D, delta: float) -> Dictionary:
	eyes.time += delta
	return super(car, delta)
