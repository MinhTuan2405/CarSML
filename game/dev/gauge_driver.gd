extends RefCounted
## Kịch bản thử đồng hồ và tiếng xe: đứng ở P, vào D chạy tới 60 rồi 100 km/h, phanh dừng, vào R lùi, dừng, về N rồi P.
## `phase` là tên đoạn đang chạy; `settled` là đã giữ đúng tốc độ của đoạn đó đủ lâu để đọc số.

const Autopilot := preload("res://dev/autopilot.gd")

## [tên, số, tốc độ km/h, giây giữ khi đã đạt]
const PHASES := [["dung", "P", 0.0, 1.5], ["60", "D", 60.0, 1.5], ["100", "D", 100.0, 1.5], ["dung_d", "D", 0.0, 1.0], ["lui", "R", 12.0, 1.0], ["dung_r", "R", 0.0, 0.5], ["mo", "N", 0.0, 0.5], ["do", "P", 0.0, 0.5]]

var phase := ""
var settled := false
var finished := false

var _pilot: Autopilot
var _index := 0
var _held := 0.0


func _init(path: RefCounted) -> void:
	_pilot = Autopilot.new(path, null)


func drive(car: Node3D, delta: float) -> Dictionary:
	var p: Array = PHASES[_index]
	var kmh: float = absf(car.state.speed_kmh)
	phase = p[0]
	var there: bool = car.state.selector == p[1] and absf(kmh - p[2]) < 1.5
	_held = _held + delta if there else 0.0
	settled = _held > p[3] * 0.6
	if _held > p[3]:
		if _index + 1 < PHASES.size():
			_index += 1
			_held = 0.0
			settled = false
		else:
			finished = true
	var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": p[1] if car.state.selector != p[1] else ""}
	if p[2] == 0.0 or c.gear != "":
		return c
	if p[1] == "D":
		_pilot.target_kmh = p[2]
		c = _pilot.drive(car, delta)
		c.throttle = clampf((p[2] - kmh) * 0.12 + 0.12, 0, 1)
		return c
	c.throttle = clampf((p[2] - kmh) * 0.06, 0, 0.4)
	c.brake = 0.0
	return c
