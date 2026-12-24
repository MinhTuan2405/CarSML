extends RefCounted
## Rung tay cầm theo điều xe đang chịu: ABS nhả phanh, va chạm, cà vào hộ lan hay dải phân cách.
## Lõi không báo va chạm ra ngoài, nên ở đây nhận ra bằng vận tốc đổi đột ngột và bằng khoảng cách từ góc xe tới mặt hộ lan.

const HALF := Vector2(1.879 / 2, 4.963 / 2)
## Lốp chỉ đổi vận tốc được chừng 11 m/s²; nhanh hơn mức này là đã đụng vật gì đó.
const HIT := 25.0
## Đổi vận tốc chừng này (m/s) trong một cú là rung hết cỡ.
const HARD_HIT := 6.0
const HIT_SECONDS := 0.3
## Góc xe cách mặt hộ lan dưới mức này (m) và xe đang chạy là đang cà.
const TOUCHING := 0.03
const MOVING := 1.0
const PULSE := 0.12
## Phanh gần đứng hẳn thì ABS không còn đáng báo.
const ABS_SPEED := 2.0

## Việc đang làm tay cầm rung: "", "abs", "hit", "scrape". Test đọc ở đây.
var cause := ""

var _last := Vector3.INF
var _hit_left := 0.0


## Quên vận tốc cũ; gọi khi xe được đặt lại chỗ khác.
func release() -> void:
	_last = Vector3.INF
	_hit_left = 0.0
	cause = ""


func update(pad: Node, car: Node3D, delta: float) -> void:
	var v: Vector3 = car.state.velocity
	var jolt := (v - _last).length() if _last.is_finite() else 0.0
	_last = v
	_hit_left -= delta
	cause = ""
	if delta <= 0.0 or not Settings.value("pad_rumble"):
		return
	# Vận tốc đổi theo nhịp 60 Hz của lõi nên khung hình ngắn hơn vẫn chia cho một nhịp.
	if jolt / maxf(delta, 1.0 / 60.0) > HIT:
		cause = "hit"
		_hit_left = HIT_SECONDS
		var force := clampf(jolt / HARD_HIT, 0.35, 1.0)
		pad.shake(force, force, HIT_SECONDS)
	elif _hit_left > 0.0:
		# Đang rung vì cú đụng, đừng đè cái nhẹ hơn lên.
		cause = "hit"
	elif v.length() > MOVING and _touches_rail(car):
		cause = "scrape"
		pad.shake(0.5, 0.25, PULSE)
	elif car.state.abs_active and absf(car.state.speed) > ABS_SPEED:
		cause = "abs"
		pad.shake(0.3, 0.0, PULSE)


func _touches_rail(car: Node3D) -> bool:
	var road: Node = car.get_parent()
	if road == null or not "place" in road:
		return false
	var path: RefCounted = road.path
	var across := absf(road.place.y)
	if across + HALF.length() < path.rail_face and across - HALF.length() > path.median_face:
		return false
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var x: float = absf(path.locate(car.transform * Vector3(corner.x * HALF.x, 0, corner.y * HALF.y), road.place.x).y)
		if minf(path.rail_face - x, x - path.median_face) < TOUCHING:
			return true
	return false
