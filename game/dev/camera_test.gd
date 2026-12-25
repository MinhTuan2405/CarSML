extends "res://dev/test_steps.gd"
## Bảo vệ: V01-09 "đổi góc không giật, camera ngoài không xuyên vật"; V02-04 "chỉnh xong đổi đúng góc nhìn".
## Test camera: đổi góc khi đang chạy 80 km/h chỉ dời camera lúc màn hình tối hẳn; camera ngoài không nằm trong hay sau hộ lan, dải phân cách,
## xe khác, mặt đất, cũng không nằm trong thân xe mình. Chỉnh ghế, gương: đúng chiều, đúng lượng, đúng giới hạn.

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const CrashDriver := preload("res://dev/crash_driver.gd")
const Seat := preload("res://player/seat.gd")

## So với xe, mỗi khung hình 1/60 giây camera được dời, quay nhiều nhất chừng này, trừ khung hình đổi góc. Quay đầu từ trước ra sau nhanh nhất khoảng 11 độ.
const MAX_STEP := 0.35
const MAX_TURN := 12.0
## Giữ phím nhìn quanh ở camera ngoài thì camera chạy nửa vòng tròn bán kính 6 m nên dời nhanh hơn. Khi đó nhảy hình lộ ra ở
## độ thay đổi của bước dời giữa hai khung hình liền nhau.
const MAX_ORBIT_STEP := 0.8
const MAX_JERK := 0.3
## Mép khung nhìn gần nhất chỉ cách camera vài cm, nên camera cách vật 10 cm là không bao giờ thấy ruột vật.
const MARGIN := 0.1
const Layers := preload("res://world/layers.gd")
## Hộp chứa cả thân xe và hai gương: nửa bề ngang, chiều cao, nửa chiều dài, m.
const BODY := Vector3(1.05, 1.5, 2.5)
## Ở ghế lái thì mắt không rời chỗ ngồi quá chừng này, kể cả lúc nghiêng người nhìn sau.
const SEAT_REACH := 0.45

var _main: Node3D
var _car: Node3D
var _camera: Camera3D
var _probe := PhysicsShapeQueryParameters3D.new()
var _last := Transform3D()
var _was_in_cabin := true
var _new_view := false
var _has_last := false
var _step := 0.0
var _jerk := 0.0
var _move := Vector3.ZERO
var _worst_at := ""
var _turn := 0.0
var _blocked := 0
var _first_blocked := ""
var _nearest := INF
## Hộ lan và dải phân cách đang chắn camera; bài thử cột thì bỏ chúng đi.
var _walls := true
var _farthest := 0.0


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_car = _main.car
	_camera = _main.camera
	var ball := SphereShape3D.new()
	ball.radius = MARGIN
	_probe.shape = ball
	_probe.collision_mask = SOLID | Layers.CAMERA_ONLY
	await _run()
	finish()


func _run() -> void:
	await _check_seat()
	await _check_mirrors()
	await _check_switch_while_driving()
	await _check_traffic()
	for t: Node in _main.traffic.get_children():
		t.collision_layer = 0
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	await _check_parked_by_walls()
	await _check_crashes()


## Xem camera từng khung hình trong `t` giây.
func _watch(t: float, name_of_step: String) -> void:
	for i in roundi(t * 60):
		await frames(1)
		_look_at_frame(name_of_step)


func _look_at_frame(name_of_step: String) -> void:
	# Tính theo hướng cố định của thế giới, chỉ trừ vị trí xe: xe bị hộ lan hất xoay thì đó không phải camera giật.
	var now := _camera.global_transform
	now.origin -= _car.position
	if _camera.in_cabin != _was_in_cabin:
		# Đổi góc là nhảy sang chỗ khác, chỉ được phép khi người chơi không thấy gì.
		_was_in_cabin = _camera.in_cabin
		if _has_last and _camera.cover < 1.0:
			_blocked += 1
			_first_blocked = "%s: đổi góc khi màn hình chưa tối hẳn" % name_of_step
		_has_last = false
		_move = Vector3.ZERO
		_new_view = true
	if _has_last and _new_view:
		# Bước đầu ở góc mới chưa có bước trước để so.
		_new_view = false
		_move = now.origin - _last.origin
	if _has_last:
		var move := now.origin - _last.origin
		_step = maxf(_step, move.length())
		if move.distance_to(_move) > _jerk:
			_jerk = move.distance_to(_move)
			_worst_at = name_of_step
			if _jerk > MAX_JERK:
				print("[DRIVE] giật %.2f m ở s=%.0f, %s -> %s, %s" % [_jerk, _main.place.x, _last.origin, now.origin, name_of_step])
		_move = move
		_turn = maxf(_turn, rad_to_deg(now.basis.get_rotation_quaternion().angle_to(_last.basis.get_rotation_quaternion())))
	_last = now
	_has_last = true
	_farthest = maxf(_farthest, _camera.position.z)
	var problem := _problem()
	if problem != "":
		_blocked += 1
		if _first_blocked == "":
			_first_blocked = "%s: %s" % [name_of_step, problem]


## Lý do camera đang ở chỗ sai, rỗng khi ổn.
func _problem() -> String:
	var eye := _camera.global_position
	var local := _camera.position
	if _camera.in_cabin:
		if local.distance_to(Seat.EYE) > SEAT_REACH:
			return "rời ghế lái mà chưa ra ngoài"
	elif absf(local.x) < BODY.x + MARGIN and local.y < BODY.y + MARGIN and absf(local.z) < BODY.z + MARGIN:
		return "trong thân xe mình"
	var p: Object = _main.path
	var car_at: Vector2 = p.locate(_car.position, _main.place.x)
	var at: Vector2 = p.locate(eye, car_at.x)
	var x := at.y * signf(car_at.y)
	var gap := minf(x - p.median_face, p.rail_face - x)
	_nearest = minf(_nearest, gap)
	if _walls and gap < MARGIN:
		return "sang bên kia hộ lan hay dải phân cách, x=%.2f" % at.y
	if eye.y < p.ground(at.x, at.y) + 0.3:
		return "sát hoặc dưới mặt đất"
	var space := _car.get_world_3d().direct_space_state
	# Xe khác: xét theo vị trí đang vẽ, vì thế giới vật lý trễ một nhịp.
	for id: int in _main.traffic.cars():
		var body: Node3D = _main.traffic.cars()[id]
		if body.collision_layer == 0:
			continue
		var size: Vector3 = _main.traffic.size_of(id)
		var inside: Vector3 = body.global_transform.affine_inverse() * eye
		if absf(inside.x) < size.x / 2 + MARGIN and absf(inside.z) < size.z / 2 + MARGIN and inside.y < size.y + MARGIN:
			return "trong xe khác"
	_probe.transform = Transform3D(Basis(), eye)
	if not space.intersect_shape(_probe, 1).is_empty():
		return "chạm vật cản"
	var ray := PhysicsRayQueryParameters3D.create(_car.global_transform * Vector3(0, 1.6, 0), eye, _probe.collision_mask)
	if not _camera.in_cabin and not space.intersect_ray(ray).is_empty():
		return "có vật chắn giữa xe và camera"
	return ""


func _report(what: String, max_step := MAX_ORBIT_STEP) -> void:
	print("[DRIVE] %s: mỗi khung dời nhiều nhất %.3f m, đổi bước dời %.3f m (%s), quay %.1f độ; cách hộ lan gần nhất %.2f m; lùi xa nhất %.1f m; %d khung sai %s" % [what, _step, _jerk, _worst_at, _turn, _nearest, _farthest, _blocked, _first_blocked])
	check(what + "_never_inside_or_behind", _blocked, 0)
	check(what + "_moves_smoothly", _step < max_step and _jerk < MAX_JERK and _turn < MAX_TURN, true)
	_step = 0.0
	_jerk = 0.0
	_worst_at = ""
	_turn = 0.0
	_blocked = 0
	_first_blocked = ""
	_nearest = INF
	_farthest = 0.0
	_has_last = false
	_move = Vector3.ZERO


func _press_c() -> void:
	key(KEY_C, true)
	key(KEY_C, false)


func _shell_visible() -> bool:
	return _car.model == null or _car.model.find_child("Outside", true, false).visible


## Mỗi chiều chỉnh ghế phải dời mắt đúng hướng, dừng trước trần, kính, tựa đầu; camera thật phải theo.
func _check_seat() -> void:
	var seat: Seat = Seat.new()
	_camera.use_seat(seat)
	await seconds(0.5)
	var rest := _camera.transform
	# [khóa, số, dấu mong đợi của độ dời mắt (y lên, z ra sau), dấu của góc ngẩng]
	for c: Array in [["seat_height", 0.05, 1, 0, 0], ["seat_height", -0.05, -1, 0, 0], ["seat_forward", 0.05, 0, -1, 0], ["seat_forward", -0.03, 0, 1, 0],
			["seat_recline", 4.0, -1, 1, 0], ["seat_recline", -4.0, 1, -1, 0], ["head_tilt", 5.0, 0, 0, 1], ["head_tilt", -5.0, 0, 0, -1]]:
		seat.reset()
		seat.set_value(c[0], c[1])
		await frames(2)
		var move := _camera.position - rest.origin
		var up := (-_camera.basis.z).y - (-rest.basis.z).y
		check("seat_%s_%s" % [c[0], c[1]], [signf(snappedf(move.x, 0.0001)), signf(snappedf(move.y, 0.0001)), signf(snappedf(move.z, 0.0001)), signf(snappedf(up, 0.0001))], [0.0, float(c[2]), float(c[3]), float(c[4])])
		if c[0] in ["seat_height", "seat_forward"]:
			check("seat_%s_%s_amount" % [c[0], c[1]], is_equal_approx(move.length(), absf(c[1])), true)
	# Đẩy mọi thứ tới cùng, theo nhiều thứ tự: mắt không bao giờ ra khỏi khoảng trống đã đo.
	var outside := 0
	var keys := ["seat_height", "seat_forward", "seat_recline"]
	for mask in 8:
		for first in 3:
			seat.reset()
			for i in 6:
				var key_: String = keys[(first + i) % 3]
				seat.set_value(key_, 99.0 if mask >> ((first + i) % 3) & 1 else -99.0)
				await frames(1)
				var at := Vector2(_camera.position.z, _camera.position.y)
				outside += int(not Seat.EYE_ROOM.grow(0.001).has_point(at))
	check("seat_never_leaves_cabin_space", outside, 0)
	seat.reset()
	await frames(2)
	check("seat_reset_restores_view", _camera.transform.is_equal_approx(rest), true)


## Kính quay a độ thì hướng nhìn trong gương quay 2a độ, đúng phía; góc mở giữ nguyên nên vẫn còn điểm mù.
func _check_mirrors() -> void:
	var mirrors: Node3D = _main.mirrors
	var seat: Seat = Seat.new()
	mirrors.seat = seat
	for part: String in mirrors.SETUP:
		var rest: Transform3D = mirrors.view(part)
		for c: Array in [["_x", 3.0], ["_x", -3.0], ["_y", 3.0], ["_y", -3.0]]:
			seat.reset()
			seat.set_value(part + c[0], c[1])
			var now: Transform3D = mirrors.view(part)
			var side := (-now.basis.z).x - (-rest.basis.z).x
			var up := (-now.basis.z).y - (-rest.basis.z).y
			var moved := side if c[0] == "_x" else up
			check("%s%s_%s" % [part, c[0], c[1]], [signf(moved), absf(rad_to_deg((-now.basis.z).angle_to(-rest.basis.z)) - 6.0) < 0.1, now.origin == rest.origin], [signf(c[1]), true, true])
		seat.set_value(part + "_x", 99.0)
		check(part + "_has_a_limit", seat.values[part + "_x"], Seat.RANGES[part + "_x"].max)
	# Camera thật trong gương phải theo, và mỗi khung hình vẫn chỉ vẽ một gương. Clone chưa có model thì không có mặt gương.
	if not mirrors.viewports.is_empty():
		var cameras: Array = mirrors._cameras
		for part: String in mirrors.SETUP:
			seat.set_value(part + "_x", 4.0)
		await frames(6)
		var before: Array = cameras.map(func(c: Camera3D) -> Basis: return c.global_basis)
		seat.reset()
		var drawn: int = mirrors.renders
		await frames(30)
		check("one_mirror_per_frame", mirrors.renders - drawn, 30)
		check("mirror_cameras_follow", range(3).all(func(i: int) -> bool: return not before[i].is_equal_approx(cameras[i].global_basis)), true)
		var fov: Array = cameras.map(func(c: Camera3D) -> float: return c.fov)
		check("mirror_keeps_its_field", fov, mirrors.SETUP.values().map(func(s: Dictionary) -> float: return s.fov))
	seat.reset()


func _check_switch_while_driving() -> void:
	var pilot := Autopilot.new(_main.path, _main.traffic)
	pilot.target_kmh = 82.0
	_car.driver = pilot
	check("reaches_80_kmh", await wait_for(func() -> bool: return _car.state.speed_kmh > 79.0, 40.0), true)
	check("starts_in_cabin", _camera.in_cabin and not _camera.outside, true)
	var seat := _camera.position
	_press_c()
	await _watch(2.0, "ra ngoài")
	check("behind_car", _camera.position.z > 4.0 and not _camera.in_cabin and _shell_visible(), true)
	check("full_distance_on_open_road", _farthest > 6.0, true)
	_press_c()
	await _watch(2.0, "vào trong")
	check("back_in_seat", _camera.position.distance_to(seat) < 0.001 and _camera.in_cabin, true)
	check("shell_hidden_in_cabin", _car.model == null or not _shell_visible(), true)
	# Bấm dồn dập giữa chừng, và vừa đổi góc vừa quay đầu nhìn.
	for wait: float in [0.3, 0.2, 0.5, 0.1, 0.45, 1.2]:
		_press_c()
		await _watch(wait, "bấm dồn")
	_report("switch_at_80", MAX_STEP)
	for code: Key in [KEY_COMMA, KEY_PERIOD, KEY_SLASH]:
		for round_trip in 2:
			key(code, true)
			await _watch(0.4, "nhìn quanh")
			_press_c()
			await _watch(1.0, "nhìn quanh và đổi góc")
			key(code, false)
			await _watch(0.8, "thôi nhìn")
	check("still_driving", _car.state.speed_kmh > 40.0, true)
	_report("switch_and_look_at_80")


## Xe buýt cao hơn camera: để nó tới sát sau lưng, rồi chạy ngang hông nó và nhìn quanh.
func _check_traffic() -> void:
	if not _camera.outside:
		_press_c()
	var bus: Node3D
	for id: int in _main.traffic.cars():
		if _main.traffic.size_of(id).z > 9.0 and _main.traffic.core.call("car", id).lane == 2:
			bus = _main.traffic.cars()[id]
	var station := func() -> float: return _main.path.locate(bus.position).x
	var half: float = bus.get_child(0).shape.size.z / 2
	_car.driver = null
	_car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	_car.reset(_main.path.upright(station.call() + 60.0, _main.path.lane_center(2)))
	_main._track()
	_camera.snap()
	await frames(2)
	_has_last = false
	_move = Vector3.ZERO
	await _watch(9.0, "xe buýt tới sau lưng")
	var gap: float = _main.place.x - station.call() - half
	print("[DRIVE] xe buýt dừng cách tâm xe %.1f m, camera lùi %.1f m" % [gap, _camera.position.z])
	for code: Key in [KEY_COMMA, KEY_PERIOD, KEY_SLASH]:
		key(code, true)
		await _watch(1.0, "nhìn quanh trước xe buýt")
		key(code, false)
		await _watch(0.8, "thôi nhìn")
	_report("bus_behind")
	# Đứng ở làn trong, xe buýt và các xe khác chạy qua sát hông; camera nhìn trái thì ở phía làn xe buýt.
	_car.reset(_main.path.upright(station.call() + 40.0, _main.path.lane_center(1) + 0.6))
	_main._track()
	_camera.snap()
	key(KEY_COMMA, true)
	await frames(2)
	_has_last = false
	_move = Vector3.ZERO
	await _watch(8.0, "xe buýt chạy qua")
	key(KEY_COMMA, false)
	await _watch(1.0, "thôi nhìn")
	_report("bus_passing")


## Đỗ sát hộ lan và dải phân cách, quay đuôi ra đó ở nhiều góc, rồi nhìn quanh và đổi góc.
func _check_parked_by_walls() -> void:
	_car.driver = null
	for side: float in [-1.0, 1.0]:
		for yaw: float in [0.0, 25.0, 60.0, 90.0, 120.0, 180.0, -25.0, -60.0, -90.0, -120.0]:
			var a := deg_to_rad(yaw)
			var half := absf(cos(a)) * 0.95 + absf(sin(a)) * 2.5 + 0.05
			var x: float = _main.path.rail_face - half if side > 0 else _main.path.median_face + half
			var start: Transform3D = _main.path.upright(1500.0, x)
			start.basis = start.basis * Basis(Vector3.UP, a)
			_car.reset(start)
			_main._track()
			_camera.snap()
			await frames(2)
			_has_last = false
			_move = Vector3.ZERO
			var id := "%s, quay %d độ" % ["hộ lan ngoài" if side > 0 else "dải phân cách", yaw]
			await _watch(0.3, id)
			for code: Key in [KEY_COMMA, KEY_PERIOD, KEY_SLASH]:
				key(code, true)
				await _watch(0.6, id + ", nhìn quanh")
				key(code, false)
				await _watch(0.5, id)
			_press_c()
			await _watch(1.0, id + ", vào trong")
			_press_c()
			await _watch(1.0, id + ", ra ngoài")
	_report("parked_by_walls")


## Đâm rồi cà dọc hộ lan và dải phân cách.
func _check_crashes() -> void:
	for c: Array in [[600.0, 2, 60.0, 0.12], [700.0, 1, 45.0, 0.6], [640.0, 2, 80.0, -0.1], [600.0, 2, 110.0, -0.06], [2020.0, 2, 100.0, 0.05]]:
		_car.reset(_main.path.upright(c[0], _main.path.lane_center(c[1])))
		_main._track()
		_camera.snap()
		var pilot := Autopilot.new(_main.path, null)
		pilot.lane = c[1]
		var crash := CrashDriver.new(pilot, c[2], c[3])
		_car.driver = crash
		await wait_for(func() -> bool: return crash.hitting, 20.0)
		_has_last = false
		_move = Vector3.ZERO
		await _watch(6.0, "đâm ở %d km/h, lái %.2f" % [c[2], c[3]])
		_has_last = false
		_move = Vector3.ZERO
	_report("crash_into_walls")
