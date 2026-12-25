extends RefCounted
## Mắt của tài xế máy khi có xe khác và người đi bộ trên đường: xe trước trên phần đường sắp đi, có xe nào sẽ cắt ngang không, có ai đang qua đường không. Chỉ đọc chỗ các xe
## đang được vẽ, như người lái nhìn đường.

const RoadPath := preload("res://world/road_path.gd")
const Walkers := preload("res://traffic/walkers.gd")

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
## Dừng cách người qua đường chừng này, m; hở ngang dưới mức này thì coi như họ ở trước mũi xe; họ sẽ tới làn mình sau khi mình qua khỏi chừng
## này giây thì cứ đi.
const PEOPLE_GAP := 2.5
const PEOPLE_ROOM := 0.9
const PEOPLE_TIME := 2.0
const PEOPLE_LOOK := 70.0
## Nhìn xe chạy cạnh mình trước chừng này giây khi rẽ hay sang làn, chỗ hở quanh thân xe lúc đó, m, và chậm hơn nó chừng này để nó qua trước, m/s [ước].
const BESIDE_TIME := 3.0
const BESIDE_ROOM := 0.3
const BESIDE_SLOWER := 3.0

var _path: RoadPath
var _traffic: Node3D
## Gia tốc phanh cần có để không chạm xe trước, theo lần hỏi `speed_behind` gần nhất, m/s².
var needed := 0.0
## Người đang bắt mình chậm lại theo lần hỏi `speed_behind` gần nhất; -1 là không có ai.
var giving_way_to := -1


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
		# Xe trên cầu vượt hay dưới hầm chui không phải xe trước.
		if along <= 0.0 or absf(body.position.y - _path.at(at.x, 0.0).y) > 2.0:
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
	best = minf(best, _speed_beside(s, x, v))
	return minf(best, _speed_for_people(s, x, v, best))


## Đường mình sắp đi (rẽ, sang làn) cắt vào xe đang chạy cùng chiều ở bên cạnh thì chậm lại cho nó qua, như người lái nhìn gương trước khi tạt ngang.
func _speed_beside(s: float, x: float, v: float) -> float:
	var best := INF
	var here := _path.upright(s, x)
	for id: int in _traffic.cars():
		var body: Node3D = _traffic.cars()[id]
		var to := here.affine_inverse() * body.position
		var size: Vector3 = _traffic.size_of(id)
		# Chỉ xe ở bên cạnh: xe cùng hàng dọc với mình là xe trước hoặc xe sau, xe trước đã xét ở trên.
		if absf(to.x) < HALF.x + size.x / 2 or absf(to.x) > 6.0 or absf(to.z) > HALF.y + size.z / 2 + 6.0 or absf(to.y) > 2.0:
			continue
		var forward := -body.basis.z
		if forward.dot(-here.basis.z) < 0.8:
			continue
		var fast := _speed(id)
		for i in range(1, int(BESIDE_TIME * 4) + 1):
			var at := s + maxf(v, 2.0) * i / 4.0
			# Đang lệch khỏi làn định đi thì về dần, không nhảy ngay sang.
			var mine := _path.upright(at, lerpf(x, _path.drive_x(at), i / (BESIDE_TIME * 4)))
			var off := body.basis.inverse() * (mine.origin - (body.position + forward * fast * i / 4.0))
			var turn := absf((body.basis.inverse() * -mine.basis.z).x)
			if absf(off.x) < size.x / 2 + lerpf(HALF.x, HALF.y, turn) + BESIDE_ROOM and absf(off.z) < size.z / 2 + lerpf(HALF.y, HALF.x, turn) + BESIDE_ROOM:
				best = minf(best, maxf(0.0, fast - BESIDE_SLOWER))
				needed = maxf(needed, 2.0)
				break
	return best


## Có người ngay trước mũi xe đang ở `at`, hay sắp bước tới đó. Cho lúc xe từ bãi băng qua vỉa hè, chưa vào làn nào.
func someone_before(at: Transform3D) -> bool:
	var now: Dictionary = _traffic.core.call("people", at.origin, 14.0, 1.0)
	for i in now.ids.size():
		var pose: Transform3D = now.at[i]
		for later: float in [0.0, 1.0, 2.0]:
			var to: Vector3 = at.affine_inverse() * (pose.origin - pose.basis.z * now.speeds[i] * later)
			if to.z < 0.0 and to.z > -HALF.y - PEOPLE_GAP - 1.5 and absf(to.x) < HALF.x + PEOPLE_ROOM:
				return true
	return false


## Như trên, vì người đang qua đường: ai đang ở trước mũi xe, hay sẽ bước tới đó trước khi mình qua khỏi, hay đang đứng ở vạch xin nhường.
func _speed_for_people(s: float, x: float, v: float, usual: float) -> float:
	giving_way_to = -1
	var best := INF
	var now: Dictionary = _traffic.core.call("people", _path.at(s, x), PEOPLE_LOOK, 1.0)
	for i in now.ids.size():
		var asks: bool = now.ids[i] in now.asks
		if now.doings[i] != Walkers.CROSS and not asks:
			continue
		var pose: Transform3D = now.at[i]
		var at := _path.locate(pose.origin, s)
		var along := at.x - s
		if along <= 0.0 or absf(pose.origin.y - _path.at(at.x, 0.0).y) > 2.0:
			continue
		var off := at.y - _path.drive_x(at.x)
		var room := HALF.x + PEOPLE_ROOM
		var way: Vector3 = _path.upright(at.x, 0.0).basis.inverse() * -pose.basis.z
		if asks and (way.x * off > -0.7 * absf(off) or v * v / 2.0 / maxf(along - HALF.y - PEOPLE_GAP, 0.1) > 2.0):
			# Chờ sang đường khác, hoặc mình tới gần quá rồi, dừng thì phải phanh gấp.
			continue
		if absf(off) > room and not asks:
			var across: float = -signf(off) * way.x * now.speeds[i]
			var reaches := (absf(off) - room) / across if across > 0.2 else INF
			if reaches > (along + HALF.y) / maxf(v, 3.0) + PEOPLE_TIME:
				continue
		var gap := along - HALF.y - PEOPLE_GAP
		var speed := sqrt(maxf(0.0, gap) * 2.0 * 2.0)
		if speed < best:
			best = speed
			if speed < minf(usual, v):
				giving_way_to = now.ids[i]
		needed = maxf(needed, v * v / 2.0 / maxf(gap + PEOPLE_GAP / 2, 0.2))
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
