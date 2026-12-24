extends RefCounted
## Một con số đuổi theo đích: bắt đầu êm, dừng êm, không vượt quá đích, kết quả gần như không phụ thuộc FPS.

var value: float
## Độ nhanh, 1/s: khoảng 4/rate giây thì tới nơi.
var rate: float

var _speed := 0.0


func _init(start: float, speed: float) -> void:
	value = start
	rate = speed


func follow(target: float, delta: float) -> float:
	# Lời giải đúng của lò xo tắt dần tới hạn trong một khung hình.
	var off := value - target
	var push := _speed + rate * off
	var fade := exp(-rate * delta)
	value = target + (off + push * delta) * fade
	_speed = (push - rate * (off + push * delta)) * fade
	return value


func jump(to: float) -> void:
	value = to
	_speed = 0.0
