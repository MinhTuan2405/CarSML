extends RefCounted
## Mắt của tài xế máy khi có xe khác trên đường: xe trước trên phần đường sắp đi, và có xe nào sẽ cắt ngang không. Chỉ đọc chỗ các xe
## đang được vẽ, như người lái nhìn đường.

const RoadPath := preload("res://world/road_path.gd")

const HALF := Vector2(0.94, 2.48)
## Hở ngang dưới mức này (m) thì coi như chắn đường.
const SIDE_ROOM := 0.35
const LOOK := 140.0
## Khoảng cách và số giây giữ với xe trước.
const GAP := 4.0
const HEADWAY := 1.3
## Nhìn trước chừng này giây khi băng qua nút, và chỗ hở quanh thân xe lúc đó, m.
const HORIZON := 7.0
const CLEAR := 1.0
## Không biết trước mình sẽ đề-pa nhanh hay chậm (còn tùy xe trước), nên thử cả hai: tăng tốc 1,5 và 5 m/s².
const PICK_UPS: Array[float] = [1.5, 5.0]

var _path: RoadPath
var _traffic: Node3D
## Gia tốc phanh cần có để không chạm xe trước, theo lần hỏi `speed_behind` gần nhất, m/s².
var needed := 0.0


func _init(path: RoadPath, traffic: Node3D) -> void:
	_path = path
	_traffic = traffic


## Tốc độ nên chạy vì xe trước. `s` là lý trình, `v` là tốc độ; `x` là lệch ngang đang có.
func speed_behind(s: float, x: float, v: float) -> float:
	var best := INF
	needed = 0.0
	for id: int in _traffic.cars():
		var body: Node3D = _traffic.cars()[id]
		if _path.at(s, x).distance_to(body.position) > LOOK:
			continue
		var at := _path.locate(body.position, s)
		var along := at.x - s
		if along <= 0.0:
			continue
		var size: Vector3 = _traffic.size_of(id)
		var way := _path.upright(at.x, 0.0).basis.inverse() * -body.basis.z
		var wide := (absf(way.z) * size.x + absf(way.x) * size.z) / 2 + HALF.x + SIDE_ROOM
		var deep := (absf(way.z) * size.z + absf(way.x) * size.x) / 2 + HALF.y
		# Đang sang làn thì xét cả làn đang ở lẫn làn sắp tới.
		if absf(at.y - _path.drive_x(at.x)) > wide and absf(at.y - x) > wide:
			continue
		var speed := maxf(0.0, _speed(id) * -way.z)
		var gap := along - deep - GAP
		best = minf(best, maxf(0.0, speed + (gap - HEADWAY * v) * 0.35) if gap > 0.0 else 0.0)
		needed = maxf(needed, pow(maxf(0.0, v - speed), 2) / 2.0 / maxf(gap + GAP / 2, 0.2))
	return best


## Từ lý trình `s`, tốc độ `v`, đi tiếp ngay thì trong vài giây có đụng xe nào đang băng ngang không. Xe đang đứng thì coi như nhường.
## `joining`: đang từ lề nhập vào, nên xe chạy cùng chiều tới từ phía sau cũng phải tính.
func crosses(s: float, v: float, top := 7.0, joining := false) -> bool:
	return PICK_UPS.any(func(gain: float) -> bool: return _crosses(s, v, top, joining, gain))


func _crosses(s: float, v: float, top: float, joining: bool, gain: float) -> bool:
	var mine: Array[Transform3D] = []
	var at := s
	var speed := v
	for i in int(HORIZON * 2):
		speed = minf(speed + gain / 2, maxf(top, v))
		at += speed / 2
		mine.append(_path.upright(at, _path.drive_x(at)))
	for id: int in _traffic.cars():
		var body: Node3D = _traffic.cars()[id]
		var fast := _speed(id)
		if fast < 0.5 or body.position.distance_to(mine[0].origin) > LOOK:
			continue
		var size: Vector3 = _traffic.size_of(id)
		var forward := -body.basis.z
		# Cùng hướng với mình ở chỗ này là xe trước, không phải xe cắt ngang.
		if not joining and forward.dot(-_path.upright(s, 0.0).basis.z) > 0.8:
			continue
		for i in mine.size():
			var to := body.basis.inverse() * (mine[i].origin - (body.position + forward * fast * (i + 1) / 2.0))
			var turn := absf((body.basis.inverse() * -mine[i].basis.z).x)
			var wide := size.x / 2 + lerpf(HALF.x, HALF.y, turn) + CLEAR
			var deep := size.z / 2 + lerpf(HALF.y, HALF.x, turn) + CLEAR + fast * 0.5
			if absf(to.x) < wide and absf(to.z) < deep and absf(to.y) < 3.0:
				return true
	return false


func _speed(id: int) -> float:
	return _traffic.core.call("car", id).get("speed", 0.0)
