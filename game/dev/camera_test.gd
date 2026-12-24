extends "res://dev/test_steps.gd"
## Test camera: đổi góc khi đang chạy 80 km/h không nhảy hình; camera ngoài không nằm trong hay sau hộ lan, dải phân cách,
## xe khác, mặt đất.

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const CrashDriver := preload("res://dev/crash_driver.gd")
const Traffic := preload("res://traffic/traffic.gd")

## So với xe, mỗi khung hình 1/60 giây camera được dời, quay nhiều nhất chừng này. Đi 7 m trong 0.9 giây thì
## nhanh nhất khoảng 0.25 m; quay đầu từ trước ra sau nhanh nhất khoảng 11 độ.
const MAX_STEP := 0.35
const MAX_TURN := 12.0
## Giữ phím nhìn quanh ở camera ngoài thì camera chạy nửa vòng tròn bán kính 6 m nên dời nhanh hơn. Khi đó nhảy hình lộ ra ở
## độ thay đổi của bước dời giữa hai khung hình liền nhau.
const MAX_ORBIT_STEP := 0.8
const MAX_JERK := 0.3
## Mép khung nhìn gần nhất chỉ cách camera vài cm, nên camera cách vật 10 cm là không bao giờ thấy ruột vật.
const MARGIN := 0.1

var _main: Node3D
var _car: Node3D
var _camera: Camera3D
var _probe := PhysicsShapeQueryParameters3D.new()
var _last := Transform3D()
var _has_last := false
var _step := 0.0
var _jerk := 0.0
var _move := Vector3.ZERO
var _worst_at := ""
var _turn := 0.0
var _blocked := 0
var _first_blocked := ""
var _nearest := INF
var _farthest := 0.0


func _ready() -> void:
	_main = Main.instantiate()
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
	_probe.collision_mask = SOLID
	await _check_switch_while_driving()
	await _check_traffic()
	for t: Node in _main.traffic.get_children():
		t.collision_layer = 0
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	await _check_parked_by_walls()
	await _check_crashes()
	finish()


## Xem camera từng khung hình trong `t` giây.
func _watch(t: float, name_of_step: String) -> void:
	for i in roundi(t * 60):
		await frames(1)
		_look_at_frame(name_of_step)


func _look_at_frame(name_of_step: String) -> void:
	# Tính theo hướng cố định của thế giới, chỉ trừ vị trí xe: xe bị hộ lan hất xoay thì đó không phải camera giật.
	var now := _camera.global_transform
	now.origin -= _car.position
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
	var p: Object = _main.path
	var car_at: Vector2 = p.locate(_car.position, _main.place.x)
	var at: Vector2 = p.locate(eye, car_at.x)
	var x := at.y * signf(car_at.y)
	var gap := minf(x - p.median_face, p.rail_face - x)
	_nearest = minf(_nearest, gap)
	if gap < MARGIN:
		return "sang bên kia hộ lan hay dải phân cách, x=%.2f" % at.y
	if eye.y < p.ground(at.x, at.y) + 0.3:
		return "sát hoặc dưới mặt đất"
	var space := _car.get_world_3d().direct_space_state
	# Xe khác: xét theo vị trí đang vẽ, vì thế giới vật lý trễ một nhịp.
	for t: Dictionary in _main.traffic._cars:
		if t.body.collision_layer == 0:
			continue
		var size: Vector3 = Vector3(t.width, t.body.get_child(0).shape.size.y + Traffic.CLEARANCE, t.length)
		var inside: Vector3 = t.body.global_transform.affine_inverse() * eye
		if absf(inside.x) < size.x / 2 + MARGIN and absf(inside.z) < size.z / 2 + MARGIN and inside.y < size.y + MARGIN:
			return "trong xe khác"
	_probe.transform = Transform3D(Basis(), eye)
	if not space.intersect_shape(_probe, 1).is_empty():
		return "chạm vật cản"
	var ray := PhysicsRayQueryParameters3D.create(_car.global_transform * Vector3(0, 1.6, 0), eye, SOLID)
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
	var bus: Dictionary
	for t: Dictionary in _main.traffic._cars:
		if t.length > 9.0 and t.lane == 2:
			bus = t
	_car.driver = null
	_car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	_car.reset(_main.path.upright(bus.s + 60.0, _main.path.lane_center(2)))
	_main._track()
	_camera.snap()
	await frames(2)
	_has_last = false
	_move = Vector3.ZERO
	await _watch(9.0, "xe buýt tới sau lưng")
	var gap: float = _main.place.x - bus.s - bus.length / 2
	print("[DRIVE] xe buýt dừng cách tâm xe %.1f m, camera lùi %.1f m" % [gap, _camera.position.z])
	for code: Key in [KEY_COMMA, KEY_PERIOD, KEY_SLASH]:
		key(code, true)
		await _watch(1.0, "nhìn quanh trước xe buýt")
		key(code, false)
		await _watch(0.8, "thôi nhìn")
	_report("bus_behind")
	# Đứng ở làn trong, xe buýt và các xe khác chạy qua sát hông; camera nhìn trái thì ở phía làn xe buýt.
	_car.reset(_main.path.upright(bus.s + 40.0, _main.path.lane_center(1) + 0.6))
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
