extends RefCounted
## Tài xế máy cho sân tập. `Path` đi theo các cung tròn và đoạn thẳng của cầu sau, tiến và lùi, bằng xe số tự động; `Clutch` lái xe số sàn
## thẳng tới các chỗ dừng. Cả hai chỉ trả ga, phanh, lái, số như người lái, không đặt lại vị trí xe.

const WHEELBASE := 2.941
const MAX_STEER := deg_to_rad(35.0)
## Từ cầu sau tới giữa thân xe, m: nửa chiều dài trừ phần nhô sau.
const TO_CENTER := 4.963 / 2 - (4.963 - 0.873 - 2.941)


const IDLE := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 0.0, "gear": "", "clutch": 0.0}


## Chặng: [mét (âm là lùi), bán kính (dương là vòng sang phải, 0 là thẳng)]. Hết chặng cuối thì dừng và về P.
class Path:
	extends RefCounted
	const SPEED := 1.6
	const SLOWING := 0.6

	var done := false
	var _legs: Array
	var _at := -1
	## Đầu chặng: chỗ cầu sau và hướng (rad, dương là quay phải) mà kế hoạch muốn.
	var _from := Vector2.ZERO
	var _heading := 0.0
	var _still := 0.0

	func _init(start: Transform3D, legs: Array) -> void:
		_legs = legs
		_heading = -start.basis.get_euler().y
		_from = Vector2(start.origin.x, start.origin.z) - ahead(_heading) * TO_CENTER
		_at = 0

	static func ahead(heading: float) -> Vector2:
		return Vector2(sin(heading), -cos(heading))

	## Quay `degrees` (dương là đầu xe sang phải) theo cung `radius`.
	static func turn(degrees: float, radius: float, forward: bool) -> Array:
		var way := 1.0 if forward else -1.0
		return [absf(deg_to_rad(degrees)) * radius * way, radius * signf(degrees) * way]

	## Chỗ và hướng của kế hoạch sau khi đi `s` mét của chặng (cùng dấu với chặng).
	func _plan(leg: Array, s: float) -> Array:
		if leg[1] == 0.0:
			return [_from + ahead(_heading) * s, _heading]
		var h: float = _heading + s / leg[1]
		var right := Vector2(cos(_heading), sin(_heading))
		var center: Vector2 = _from + right * leg[1]
		return [center - Vector2(cos(h), sin(h)) * leg[1], h]

	func drive(car: Node3D, delta: float) -> Dictionary:
		var c: Dictionary = IDLE.duplicate()
		var s: Dictionary = car.state
		if done:
			c.brake = 1.0
			c.gear = "P" if s.selector != "P" else ""
			return c
		var leg: Array = _legs[_at]
		var way := signf(leg[0])
		var heading := -car.rotation.y
		var rear := Vector2(car.position.x, car.position.z) - ahead(heading) * TO_CENTER
		# Đã đi bao nhiêu mét của chặng.
		var gone: float
		if leg[1] == 0.0:
			gone = (rear - _from).dot(ahead(_heading))
		else:
			var center: Vector2 = _from + Vector2(cos(_heading), sin(_heading)) * leg[1]
			var out := (center - rear) * signf(leg[1])
			gone = wrapf(atan2(out.y, out.x) - _heading, -PI, PI) * leg[1]
		var plan := _plan(leg, gone)
		var side: Vector2 = Vector2(cos(plan[1]), sin(plan[1]))
		var off: float = (rear - plan[0]).dot(side)
		var twist := wrapf(heading - plan[1], -PI, PI)
		var bend: float = (0.0 if leg[1] == 0.0 else 1.0 / leg[1]) - 0.35 * off - way * 1.1 * twist
		c.steer = clampf(atan(bend * WHEELBASE) / MAX_STEER, -1.0, 1.0)
		var left: float = absf(leg[0]) - gone * way
		var gear := "D" if way > 0.0 else "R"
		if left <= 0.02:
			c.brake = 1.0
			_still = _still + delta if absf(s.speed) < 0.02 else 0.0
			if _still > 0.3:
				var end := _plan(leg, leg[0])
				_from = end[0]
				_heading = end[1]
				_still = 0.0
				_at += 1
				done = _at == _legs.size()
			return c
		# Vào số và đánh lái xong mới đi.
		var wheels: float = -(s.wheel_steer[0] + s.wheel_steer[1]) / 2.0
		if s.selector != gear or (absf(s.speed) < 0.05 and absf(wheels - c.steer * MAX_STEER) > 0.05):
			c.brake = 1.0
			c.gear = gear if s.selector != gear else ""
			return c
		var error: float = minf(SPEED, sqrt(2.0 * SLOWING * left) + 0.05) - s.speed * way
		c.throttle = clampf(error * 0.25, 0.0, 0.3)
		c.brake = clampf(-error * 0.5, 0.0, 1.0)
		return c


## Xe số sàn chạy thẳng bằng số 1, dừng ở từng `stops` (z của giữa thân xe), chạy tiếp, giữ làn `x`.
class Clutch:
	extends RefCounted
	const FREE := 0.74
	const HOLD := 0.48
	const LAUNCH_RPM := 1900.0
	const SPEED := 2.6

	## Cách làm sai: "dump" nhả côn đột ngột ở lần khởi hành thứ hai; "slide" không dùng phanh tay khi đề-pa.
	var fault := ""
	var starts := 0

	var _stops: Array
	var _x := 0.0
	var _clutch := 1.0
	var _moving := false
	var _wait := 0.0
	var _launches := 0

	func _init(x: float, stops: Array, wrong := "") -> void:
		_x = x
		_stops = stops.duplicate()
		fault = wrong

	func drive(car: Node3D, delta: float) -> Dictionary:
		var c: Dictionary = IDLE.duplicate()
		var s: Dictionary = car.state
		var left: float = car.position.z - _stops[0] if not _stops.is_empty() else INF
		c.steer = clampf((_x - car.position.x) * 0.08 + car.rotation.y * 0.8, -0.4, 0.4)
		if not _moving:
			# Đứng: phanh, côn; nổ máy, vào số 1, chờ rồi khởi hành.
			_clutch = 1.0
			c.merge({"brake": 1.0, "clutch": 1.0}, true)
			_wait += delta
			if s.engine in ["off", "on", "stalled"]:
				c.start = _wait > 0.5
				starts += int(c.start)
				_wait = 0.0 if c.start else _wait
			elif s.engine == "running" and s.gear != 1:
				c.gear = "1"
			elif s.engine == "running" and _wait > 2.2:
				_moving = true
				_launches += 1
				_wait = 0.0
			return c
		var stopping: bool = left < 0.5 * s.speed * s.speed / 1.6 + 0.05
		if stopping:
			_clutch = 1.0
			c.merge({"brake": 0.35 if s.speed > 0.4 else 0.6, "clutch": 1.0}, true)
			if absf(s.speed) < 0.03:
				_moving = false
				_wait = 0.0
				_stops.pop_front()
			return c
		if fault == "dump" and _launches == 2:
			_clutch = 0.0
			return c
		if s.engine != "running":
			_moving = false
			return c
		var bitten: bool = s.input_rpm > 850.0
		_wait += delta
		_clutch = move_toward(minf(_clutch, FREE), 0.0 if bitten else HOLD, (0.8 if bitten else 0.35) * delta)
		if fault == "slide" and _wait < 1.2:
			# Nhả phanh rồi mới tìm bàn đạp ga.
			_clutch = 1.0
		c.clutch = _clutch
		c.throttle = clampf((LAUNCH_RPM - s.rpm) / 900.0, 0.05, 0.5) if not bitten else clampf((SPEED - s.speed) * 0.35, 0.0, 0.5)
		# Giữ phanh tay cho tới khi côn đã kéo được xe.
		if fault != "slide" and s.speed < 0.3 and _clutch > HOLD + 0.02:
			c.handbrake = 1.0
		return c
