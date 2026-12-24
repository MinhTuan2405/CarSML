extends RefCounted
## Góc nhìn theo sau xe, tính trong hệ tọa độ thế giới. player/car_camera.gd dùng góc này.
##
## Tránh xuyên vật: camera lùi ra từ điểm ngay trên nóc xe (luôn trống), gặp vật cản thì dừng trước nó. Dò bằng hai hình:
## - Cây cột từ gần mặt đường lên tới camera, cho mọi thứ trừ xe chạy: hộ lan chỉ cao 0.8 m nhưng camera cũng không được
##   sang phía bên kia.
## - Quả cầu quanh camera, cho mọi thứ: xe con phía sau thấp hơn camera thì được bay qua, xe buýt thì không.
## Mỗi hình có thêm bản to hơn để kéo camera lại từ từ trước khi bản nhỏ chạm. Khi đang xoay để nhìn quanh thì dò trước cả
## chỗ sắp tới. Cột đèn, biển, cây (lớp CAMERA_ONLY) mảnh và lướt qua rất nhanh, nên khi nhìn ngang thì dò trước cả quãng
## đường sắp chạy tới. Khi camera nằm ngang hông xe, tức là trong làn bên cạnh, thì dò thêm xe đang chạy tới dọc làn đó.

const Layers := preload("res://world/layers.gd")
const Glide := preload("res://player/glide.gd")
const DriverCamera := preload("res://player/driver_camera.gd")
const Look := DriverCamera.Look

const FOV := 58.0
const DISTANCE := 6.2
const HEIGHT := 2.2
## Điểm nhìn: phía trước xe chừng này mét, cao chừng này mét.
const AIM_AHEAD := 4.0
const AIM_HEIGHT := 1.0
## Hướng camera xoay quanh xe, độ. Nhìn sau quay cùng chiều với đầu tài xế, để đổi góc giữa chừng không bị lật vòng.
const YAW := {Look.AHEAD: 0.0, Look.LEFT: 85.0, Look.RIGHT: -85.0, Look.BACK: -180.0}
const ORBIT_SPEED := 6.0
const ORBIT_SLOW := 2.0
## Khoảng cách giữa hai hướng dò trên cung sắp xoay qua, rad. Hình dò rộng 1.7 m nên ở xa 6 m vẫn gối lên nhau.
const SWEEP_STEP := 0.25
## Camera xoay theo đuôi xe chậm hơn xe một chút, 1/s.
const FOLLOW := 6.0
const RADIUS := 0.3
const SOFT_RADIUS := 0.85
## Chân cột cách mặt đường, để không vướng mặt đường khi qua đỉnh dốc.
const CLEARANCE := 0.35
## Vị trí xe khác trong thế giới vật lý trễ tới một nhịp so với hình vẽ, nên chừa thêm, m.
const MOVER_MARGIN := 0.6
const PULL_IN := 10.0
const LET_OUT := 4.0
## Dò xe chạy tới ở làn bên: xa chừng này mét về hai phía, bắt đầu từ ngoài làn của mình.
const LANE_LOOK := 10.0
const LANE_START := 1.9
## Nhìn ngang thì tránh trước những cột mà xe sẽ chạy tới trong chừng này giây, đủ để camera lại gần êm.
const FORESEE := 0.6
## Xe dời xa hơn chừng này trong một khung hình là vừa được đặt lại chỗ khác.
const TELEPORT := 8.0

var _movers: Array[RID] = []
var _orbit := Glide.new(0.0, ORBIT_SPEED)
var _heading := 0.0
var _distance := Glide.new(DISTANCE, PULL_IN)
var _last := Vector3.INF
var _pole := _query(_capsule(RADIUS))
var _soft_pole := _query(_capsule(SOFT_RADIUS))
var _ball := _query(_sphere(RADIUS))
var _soft_ball := _query(_sphere(SOFT_RADIUS))
var _lane := _query(BoxShape3D.new())
var _coming := _query(BoxShape3D.new())
var _velocity := Vector3.ZERO


## `movers` là các xe khác trên đường.
func _init(movers: Array[RID]) -> void:
	_movers = movers
	_pole.exclude = movers
	_soft_pole.exclude = movers
	_lane.collision_mask = Layers.SOLID
	_coming.collision_mask = Layers.CAMERA_ONLY


## Đặt camera ngay vào chỗ của nó ở khung hình tới, không trôi từ chỗ cũ.
func snap() -> void:
	_last = Vector3.INF


func view(car: Node3D, look: Look, delta: float) -> Transform3D:
	var at := car.global_transform
	var heading := at.basis.get_euler().y
	var placed := _last.distance_to(at.origin) > TELEPORT
	_velocity = Vector3.ZERO if placed or delta <= 0.0 else (at.origin - _last) / delta
	_last = at.origin
	if placed:
		_heading = heading
		_orbit.jump(YAW[look])
	_heading = lerp_angle(_heading, heading, 1.0 - exp(-FOLLOW * delta))
	var behind := angle_difference(heading, _heading)
	var goal := deg_to_rad(YAW[look])
	var orbit := deg_to_rad(_orbit.value)
	var soft := _room(car, behind + orbit, true)
	if absf(goal - orbit) > 0.02:
		# Dò cả cung sắp xoay qua, đủ dày để không lọt một cây cột.
		var steps := ceili(absf(goal - orbit) / SWEEP_STEP)
		for i in range(1, steps + 1):
			soft = minf(soft, _room(car, behind + lerpf(orbit, goal, float(i) / steps), true))
		# Sắp xoay qua chỗ hẹp thì lại gần trước, xoay sau.
		_orbit.rate = lerpf(ORBIT_SPEED, ORBIT_SLOW, clampf((_distance.value - soft) / 1.5, 0.0, 1.0))
	orbit = deg_to_rad(_orbit.follow(YAW[look], delta))
	if placed:
		_distance.jump(soft)
	_distance.rate = PULL_IN if soft < _distance.value else LET_OUT
	var distance := minf(_distance.follow(soft, delta), _room(car, behind + orbit, false))
	_distance.value = distance
	var facing := at.basis * Basis(Vector3.UP, behind + orbit)
	var eye := at * Vector3(0, HEIGHT, 0) + facing.z * distance
	var aim := at.origin + at.basis.y * AIM_HEIGHT - facing.z * AIM_AHEAD
	return Transform3D(Basis.looking_at(aim - eye, at.basis.y), eye)


## Camera lùi được bao xa khi đứng ở góc `turn` quanh xe (rad, 0 là ngay sau đuôi). `soft` là dò rộng để biết trước.
func _room(car: Node3D, turn: float, soft: bool) -> float:
	var at := car.global_transform
	var out := (at.basis * Basis(Vector3.UP, turn)).z
	var space := car.get_world_3d().direct_space_state
	var radius := SOFT_RADIUS if soft else RADIUS
	var foot := at * Vector3(0, (HEIGHT + radius + CLEARANCE) / 2, 0)
	var top := at * Vector3(0, HEIGHT, 0)
	var room := minf(DISTANCE, _reach(space, _soft_pole if soft else _pole, Transform3D(at.basis, foot), out * DISTANCE))
	room = minf(room, _reach(space, _soft_ball if soft else _ball, Transform3D(at.basis, top), out * DISTANCE) - MOVER_MARGIN)
	var sideways := absf(sin(turn))
	if soft and sideways > 0.3:
		_lane.shape.size = Vector3(RADIUS, RADIUS, LANE_LOOK * sideways) * 2
		room = minf(room, LANE_START + _reach(space, _lane, Transform3D(at.basis, top + out * LANE_START), out * (DISTANCE - LANE_START)) - MOVER_MARGIN)
		# Từ sau camera một chút tới chỗ camera sẽ ở sau FORESEE giây.
		var run := _velocity.dot(-at.basis.z) * FORESEE * sideways
		_coming.shape.size = Vector3(SOFT_RADIUS * 2, HEIGHT, SOFT_RADIUS * 2 + absf(run))
		var middle := at * Vector3(0, HEIGHT / 2 + CLEARANCE, -run / 2) + out * LANE_START
		room = minf(room, LANE_START + _reach(space, _coming, Transform3D(at.basis, middle), out * (DISTANCE - LANE_START)))
	return maxf(room, 0.0)


## Đi theo `motion` được bao xa thì chạm, m; INF khi đường trống.
func _reach(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, from: Transform3D, motion: Vector3) -> float:
	query.transform = from
	query.motion = motion
	var safe := space.cast_motion(query)[0]
	if safe < 1.0:
		return safe * motion.length()
	# Hình đã chạm vật ngay từ chỗ xuất phát thì Jolt cũng trả 1.0, phải hỏi riêng.
	return INF if space.intersect_shape(query, 1).is_empty() else 0.0


static func _query(shape: Shape3D) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = Layers.SOLID | Layers.CAMERA_ONLY
	return q


static func _capsule(radius: float) -> CapsuleShape3D:
	var c := CapsuleShape3D.new()
	c.radius = radius
	c.height = HEIGHT + radius - CLEARANCE
	return c


static func _sphere(radius: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = radius
	return s
