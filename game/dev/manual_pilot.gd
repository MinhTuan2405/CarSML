extends RefCounted
## Tài xế máy của xe số sàn: việc lái, ga, phanh do autopilot.gd quyết định; ở đây thêm chân côn, cần số và nút khởi động như một người
## lái biết việc, không dùng hỗ trợ nào.

const Autopilot := preload("res://dev/autopilot.gd")

const UP_RPM := 2300.0
const DOWN_RPM := 1250.0
## Bàn đạp côn: chỗ bắt đầu nhả và chỗ giữ khi đề-pa; phần hành trình mỗi giây khi nhả.
const FREE := 0.74
const HOLD := 0.5
const RELEASE := 0.4
const CLOSE := 1.0
const AFTER_SHIFT := 2.5
const PRESS := 8.0
const LAUNCH_RPM := 1600.0
const LAUNCHED := 3.2

var cruise: Autopilot
## Đếm lần đề máy và lần sang số, để test xem.
var starts := 0
var shifts := 0

var _clutch := 1.0
## Số đang muốn vào khi đang đạp côn sang số; 0 là không sang số.
var _to := 0


func _init(autopilot: Autopilot) -> void:
	cruise = autopilot


func drive(car: Node3D, delta: float) -> Dictionary:
	var s: Dictionary = car.state
	var c := cruise.drive(car, delta)
	c.gear = ""
	if s.engine != "running":
		_clutch = 1.0
		_to = 0
		c.merge({"throttle": 0.0, "brake": 0.5, "clutch": _clutch, "start": s.engine != "cranking"}, true)
		starts += int(c.start)
		return c
	if s.gear < 1:
		_to = 1
	elif _to == 0 and s.gear < s.gears and s.rpm > UP_RPM and _clutch == 0.0:
		_to = s.gear + 1
	elif _to == 0 and s.gear > 1 and s.rpm < DOWN_RPM and _clutch == 0.0:
		_to = s.gear - 1
	var stopping: bool = s.gear == 1 and s.speed < 2.0 and c.throttle == 0.0
	if _to != 0 or stopping:
		c.throttle = 0.0
		_clutch = move_toward(_clutch, 1.0, PRESS * delta)
		if _to != 0 and _clutch == 1.0:
			if s.gear == _to:
				_to = 0
				shifts += 1
				print("[DRIVE] vào số %d ở %.0f km/h, %.0f vòng/phút" % [s.gear, s.speed_kmh, s.rpm])
				_clutch = FREE
			else:
				c.gear = str(_to)
	elif s.gear == 1 and s.speed < LAUNCHED:
		# Đề-pa: ga giữ vòng tua, côn dừng ở điểm bám cho xe bắt kịp máy.
		_clutch = move_toward(minf(_clutch, FREE), HOLD, RELEASE * delta)
		c.throttle = clampf((LAUNCH_RPM - s.rpm) / 1000.0, 0.05, 0.4)
	else:
		_clutch = move_toward(_clutch, 0.0, (CLOSE if s.gear == 1 else AFTER_SHIFT) * delta)
	# Côn chưa dính thì giữ ga nhẹ, không để máy rú.
	if s.clutch_grip < 1.0 and s.speed > LAUNCHED:
		c.throttle = minf(c.throttle, 0.15)
	c.clutch = _clutch
	return c
