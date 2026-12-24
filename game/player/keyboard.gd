extends Node
## Bàn phím tối thiểu để lái thử. Bộ phím đầy đủ và làm mượt theo tốc độ là V01-08.
##   W/↑ ga, S/↓ phanh, A D/← → lái, Space phanh tay, 1 2 3 4 = P R N D

## Mỗi giây chân ga, chân phanh, vô lăng đi được bao nhiêu phần hành trình.
const PEDAL_RATE := 3.0
const STEER_RATE := 1.6
## Ở tốc độ này (km/h) góc lái tối đa còn một nửa, để giữ phím không làm xe trượt đầu ngay.
const STEER_HALF_KMH := 35.0
const GEARS := {KEY_1: "P", KEY_2: "R", KEY_3: "N", KEY_4: "D"}

var _throttle := 0.0
var _brake := 0.0
var _steer := 0.0
var _gear := ""


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and not key.echo and GEARS.has(key.physical_keycode):
		_gear = GEARS[key.physical_keycode]


func drive(car: Node3D, delta: float) -> Dictionary:
	_throttle = move_toward(_throttle, _pressed(KEY_W, KEY_UP), PEDAL_RATE * delta)
	_brake = move_toward(_brake, _pressed(KEY_S, KEY_DOWN), PEDAL_RATE * delta)
	var most := 1.0 / (1.0 + pow(absf(car.state.speed_kmh) / STEER_HALF_KMH, 2.0))
	var want := (_pressed(KEY_D, KEY_RIGHT) - _pressed(KEY_A, KEY_LEFT)) * most
	_steer = move_toward(_steer, want, STEER_RATE * maxf(most, 0.15) * delta)
	var gear := _gear
	_gear = ""
	return {"throttle": _throttle, "brake": _brake, "steer": _steer, "handbrake": 1.0 if Input.is_physical_key_pressed(KEY_SPACE) else 0.0, "gear": gear}


func _pressed(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0
