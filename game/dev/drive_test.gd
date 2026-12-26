extends Node
## Bảo vệ: V01-06 "đi từ đầu đến cuối không rơi khỏi đường, không vướng vật vô hình" (route, crash), V02-02 (manual), V01-08 (keys).
## Test tự động, chạy headless: godot --headless --fixed-fps 60 --path game -- --drive-test route|manual|crash|keys|controls|camera|brake|manual_keys|lights|gamepad|gamepad_parts|chase|chase_blocks|hill|shifter|trip
## route  Tài xế máy lái từ điểm đầu tới điểm cuối bằng `CarSim.set_input`, có giao thông: phải tới đích, không rời mặt
##        đường, không khựng vì vật vô hình, không đụng xe khác.
## manual  Cùng tuyến với xe số sàn, tắt hết hỗ trợ: tài xế máy tự nổ máy, đạp côn, sang số (manual_pilot.gd).
## crash  Nhiều xe lao chéo vào hộ lan ngoài và dải phân cách ở cả hai chiều đường: phải chạm, bị chặn, không xuyên, không
##        rơi. Chạy cùng lúc trên đường không có giao thông; chúng không đụng nhau vì CarSim chỉ va với vật trong thế giới
##        vật lý.
## keys   Giả lập nhấn phím qua hệ thống input của Godot: vào D, chạy, lái hai bên, phanh dừng, vào R, lùi.
## gamepad  Lái hết tuyến chỉ bằng sự kiện tay cầm giả (gamepad_test.gd); gamepad_parts thử từng phần của tay cầm.
## wheel, wheel_parts  Vô lăng, bàn đạp, cần chữ H giả lập: wheel_test.gd.
## chase  Lái hết tuyến ở camera sau xe, đổi góc 20 lần; chase_blocks: camera tránh cột, biển, giá long môn (chase_test.gd).
## controls, camera, brake, manual_keys, lights  Nằm ở controls_test.gd, camera_test.gd, brake_test.gd, manual_test.gd, lights_test.gd.
## net_merge, net_straight, net_left, net_seams, net_view  Mạng đường có nút giao: net_test.gd.
## net_trip, net_traffic  Lưu giữa tuyến trên mạng rồi đi tiếp; xếp xe giao thông quanh chỗ mở lại: net_trip_test.gd.
## hnhp_drive, hnhp_scene, hnhp_seams, hnhp_trip, hnhp_guide, hnhp_signs  Tuyến đang chơi Hà Nội - Hải Phòng: route_test.gd, route_*_test.gd.
## hnhp_lamps  Đèn phanh, xi nhan, đèn ban đêm của xe do máy lái: traffic_lamps_test.gd.
## hnhp_hud  HUD lúc lái: giới hạn tốc độ, cảnh báo, thẻ phím, phím bật tắt: hud_test.gd.
## hnhp_scenarios  Bốn tình huống bất ngờ: người lái chậm 1 giây thoát được, cùng seed cùng diễn biến: scenario_test.gd.
## signs  Biển báo, đèn tín hiệu: đủ tấm, đúng hướng, không khuất: signs_test.gd.
## poles, poles_ct  Đâm vào từng loại cột, cây ven đường: pole_test.gd.
## hill, shifter  Đề-pa lên dốc bằng số sàn; tiếng hộp số và cần số: hill_test.gd, shifter_test.gd.
## lessons  Năm bài ở sân tập: đạt, trượt, tập lại: lesson_test.gd.
## open_leave  Mở và rời cảnh lái nhiều lượt, chạy tay bằng scripts/test-open-leave.sh: open_leave.gd.
## trip  Lưu giữa tuyến, dựng lại cảnh từ file, chạy tiếp tới đích; số sàn; file hỏng: trip_test.gd.

const Main := preload("res://main.tscn")
const PlayerCar := preload("res://player/player_car.gd")
const Autopilot := preload("res://dev/autopilot.gd")
const ManualPilot := preload("res://dev/manual_pilot.gd")
const CrashDriver := preload("res://dev/crash_driver.gd")

const OTHER_TESTS := {
	"controls": "res://dev/controls_test.gd", "camera": "res://dev/camera_test.gd", "brake": "res://dev/brake_test.gd",
	"manual_keys": "res://dev/manual_test.gd", "lights": "res://dev/lights_test.gd",
	"chase": "res://dev/chase_test.gd", "chase_blocks": "res://dev/chase_test.gd",
	"gamepad": "res://dev/gamepad_test.gd", "gamepad_parts": "res://dev/gamepad_test.gd",
	"wheel": "res://dev/wheel_test.gd", "wheel_parts": "res://dev/wheel_test.gd",
	"poles": "res://dev/pole_test.gd", "poles_ct": "res://dev/pole_test.gd",
	"hill": "res://dev/hill_test.gd", "shifter": "res://dev/shifter_test.gd",
	"net_merge": "res://dev/net_test.gd", "net_straight": "res://dev/net_test.gd", "net_left": "res://dev/net_test.gd",
	"net_seams": "res://dev/net_test.gd", "net_view": "res://dev/net_test.gd",
	"net_trip": "res://dev/net_trip_test.gd", "net_traffic": "res://dev/net_trip_test.gd",
	"lessons": "res://dev/lesson_test.gd",
	"trip": "res://dev/trip_test.gd", "signs": "res://dev/signs_test.gd",
	"guide_right": "res://dev/guide_test.gd", "guide_wrong_turn": "res://dev/guide_test.gd", "guide_missed_exit": "res://dev/guide_test.gd",
	"guide_no_way": "res://dev/guide_test.gd",
	"stream_fast": "res://dev/stream_test.gd", "stream_lanes": "res://dev/stream_test.gd", "stream_rebuild": "res://dev/stream_test.gd",
	"stream_quit": "res://dev/stream_test.gd", "open_leave": "res://dev/open_leave.gd",
	"town": "res://dev/town_test.gd", "town_drive": "res://dev/town_test.gd",
	"hnhp_scene": "res://dev/route_test.gd", "hnhp_drive": "res://dev/route_test.gd", "hnhp_seams": "res://dev/route_test.gd", "hnhp_trip": "res://dev/route_trip_test.gd", "hnhp_guide": "res://dev/route_guide_test.gd", "hnhp_signs": "res://dev/route_signs_test.gd",
	"hnhp_traffic": "res://dev/traffic_test.gd", "hnhp_queue": "res://dev/traffic_test.gd", "hnhp_lamps": "res://dev/traffic_lamps_test.gd",
	"hnhp_hud": "res://dev/hud_test.gd",
	"hnhp_scenarios": "res://dev/scenario_test.gd",
}
const TIME_LIMIT := 200.0
const HALF_WIDTH := 1.879 / 2
const HALF_LENGTH := 4.963 / 2
## Thân xe được lấn vào mặt hộ lan nhiều nhất chừng này, m.
const MAX_OVERLAP := 0.05
## Phanh gấp trên đường khô khoảng 1.1 g. Chậm lại nhanh hơn mức này là đã đụng vật gì đó.
const MAX_DECELERATION := 14.0
const CRASH_SECONDS := 9.0

## [tên, lý trình bắt đầu, làn, tốc độ km/h lúc bẻ lái, lái]. Làn âm là chiều ngược lại, xe vẫn chạy theo chiều của làn.
## Lý trình chọn để cú đâm rơi vào đoạn thẳng, đoạn cong phải (R 1400), cong trái (R 1100), dốc.
const CRASHES := [
	["rail_right_straight", 600.0, 2, 60.0, 0.12],
	["rail_right_fast", 600.0, 1, 125.0, 0.06],
	["rail_right_graze", 700.0, 2, 90.0, 0.012],
	["rail_right_steep", 700.0, 1, 45.0, 0.6],
	["median_straight", 640.0, 2, 80.0, -0.1],
	["median_fast", 600.0, 2, 125.0, -0.06],
	["median_curve_right", 1380.0, 1, 100.0, -0.05],
	["rail_curve_left", 2020.0, 2, 100.0, 0.05],
	["rail_right_slope", 1240.0, 2, 90.0, 0.08],
	["far_rail_straight", 1150.0, -2, 100.0, 0.06],
	["far_rail_curve", 2560.0, -2, 100.0, 0.05],
	["far_median", 1150.0, -1, 100.0, -0.08],
]

## [giây bắt đầu, phím, nhấn hay nhả]
const KEYS := [
	[0.2, KEY_4, true], [0.3, KEY_4, false], [0.5, KEY_S, true], [1.0, KEY_4, true], [1.1, KEY_4, false], [1.2, KEY_S, false],
	[1.3, KEY_W, true], [7.0, KEY_D, true], [7.5, KEY_D, false], [8.5, KEY_LEFT, true], [9.4, KEY_LEFT, false], [10.0, KEY_W, false],
	[10.1, KEY_DOWN, true], [16.0, KEY_2, true], [16.1, KEY_2, false], [16.5, KEY_DOWN, false], [16.6, KEY_UP, true],
	[18.0, KEY_UP, false], [18.0, KEY_SPACE, true],
]
const KEYS_END := 22.0

var _main: Node3D
var _failures := 0
var _mode := ""
var _seconds := 0.0
var _crashes: Array[Dictionary] = []
var _speed := 0.0
var _hardest := 0.0
var _hardest_at := 0.0
var _off_road := 0
var _ground_error := 0.0
var _top_kmh := 0.0
var _smallest_gap := INF
var _top_gear := 0
var _stalls := 0
var _next_mark := 0.0
var _keys := []
var _seen := {"d_without_brake": false, "top": 0.0, "right": 0.0, "left": 0.0, "stopped": false, "reverse": 0.0}


func _ready() -> void:
	_mode = (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1]
	print("[DRIVE] godot=%s physics=%s" % [Engine.get_version_info().string, ProjectSettings.get_setting("physics/3d/physics_engine")])
	if OTHER_TESTS.has(_mode):
		set_process(false)
		var script: GDScript = load(OTHER_TESTS[_mode])
		# Bài hỏng cú pháp thì thoát ngay, đừng chờ tới hết giờ.
		if script == null or not script.can_instantiate():
			get_tree().quit(1)
			return
		add_child(script.new())
		return
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	_check("scene_opens", _main.error, "")
	if _failures:
		_finish()
		return
	if _mode == "keys":
		_keys = KEYS.duplicate()
		# Bài này thử luật gạt số bằng tay. Hỗ trợ sang số có test riêng trong controls_test.gd.
		_main.keyboard.gear_assist = false
		_main.traffic.free()
		_main.set_process(false)
	elif _mode == "crash":
		_main.traffic.free()
		_main.set_process(false)
		# Mỗi xe đâm ở một chỗ, xa xe người chơi.
		_main.stream.load_everything()
		for c: Array in CRASHES:
			_add_crash(c)
	else:
		_main.car.driver = Autopilot.new(_main.path, _main.traffic)
		if _mode == "manual":
			_main.car.driver = ManualPilot.new(_main.car.driver)
			_main.car.set_aids({})
			_check("loads_manual_car", _main.car.use_vehicle("sedan_d_mt"), "")
			_check("engine_is_off_at_first", _main.car.state.engine, "off")


func _add_crash(c: Array) -> void:
	var car := PlayerCar.new()
	_main.add_child(car)
	var lane: int = c[2]
	car.setup(_main.path.upright(c[1], _main.path.lane_center(lane), 0.0, lane < 0), false)
	# Xe đâm chạy trên đường trống: tài xế của nó không tính xe khác.
	var cruise := Autopilot.new(_main.path, null)
	cruise.lane = lane
	car.driver = CrashDriver.new(cruise, c[3], c[4])
	_crashes.append({"name": c[0], "car": car, "s": c[1], "left": CRASH_SECONDS, "closest": INF, "fall": 0.0, "hit_kmh": 0.0, "speed": 0.0, "jolts": 0, "travel": 0.0})


func _process(delta: float) -> void:
	if _failures:
		return
	# Cảnh hỏng thì dừng ngay, khỏi chạy hết giờ.
	if _main.car.state.is_empty() or _main.car.position.y < -20.0:
		_check("car_alive", false, true)
		_finish()
		return
	_seconds += delta
	if _mode == "keys":
		if _seconds < KEYS_END:
			_press_keys()
		else:
			_report_keys()
		return
	if _mode != "crash":
		_watch_player(delta)
		if _main.has_arrived or _seconds > TIME_LIMIT:
			_report_route()
		return
	var running := false
	for c in _crashes:
		_watch_crash(c, delta)
		running = running or c.left > 0.0
	if not running or _seconds > TIME_LIMIT:
		_report_crashes()


func _press_keys() -> void:
	while not _keys.is_empty() and _keys[0][0] <= _seconds:
		var k: Array = _keys.pop_front()
		var e := InputEventKey.new()
		e.keycode = k[1]
		e.physical_keycode = k[1]
		e.pressed = k[2]
		Input.parse_input_event(e)
	var state: Dictionary = _main.car.state
	if _seconds < 0.5 and state.selector == "D":
		_seen.d_without_brake = true
	_seen.top = maxf(_seen.top, state.speed_kmh)
	_seen.right = minf(_seen.right, state.steering_wheel)
	_seen.left = maxf(_seen.left, state.steering_wheel)
	if _seconds > 12.0 and _seconds < 16.0 and absf(state.speed_kmh) < 0.1:
		_seen.stopped = true
	_seen.reverse = minf(_seen.reverse, state.speed_kmh)


func _report_keys() -> void:
	print("[DRIVE] phím: %s, cuối cùng %.1f km/h ở số %s" % [_seen, _main.car.state.speed_kmh, _main.car.state.selector])
	_check("park_needs_brake", _seen.d_without_brake, false)
	_check("w_drives", _seen.top > 40.0, true)
	_check("d_steers_right_then_left_arrow_steers_left", _seen.right < -0.05 and _seen.left > 0.05, true)
	_check("s_stops", _seen.stopped, true)
	_check("reverses_in_r", _seen.reverse < -5.0, true)
	_check("space_holds_car", absf(_main.car.state.speed_kmh) < 0.5, true)
	_finish()


func _watch_player(delta: float) -> void:
	var car: Node3D = _main.car
	var at: Vector2 = _main.place
	var v: float = car.state.speed
	if (_speed - v) / delta > _hardest:
		_hardest = (_speed - v) / delta
		_hardest_at = at.x
	_speed = v
	_top_kmh = maxf(_top_kmh, car.state.speed_kmh)
	_top_gear = maxi(_top_gear, car.state.gear)
	_stalls += int(car.state.engine == "stalled")
	var lateral := absf(at.y)
	if car.state.wheels_on_ground < 4 or lateral + HALF_WIDTH > _main.path.rail or lateral - HALF_WIDTH < _main.path.median:
		_off_road += 1
	_ground_error = maxf(_ground_error, absf(car.position.y - _main.path.ground(at.x, at.y)))
	_smallest_gap = minf(_smallest_gap, _main.traffic.gap_ahead(at.x, at.y, 1.0, HALF_LENGTH).gap)
	if at.x >= _next_mark:
		print("[DRIVE] t=%5.1fs s=%4.0f x=%5.2f y=%5.2f %5.1f km/h số %s%d" % [_seconds, at.x, at.y, car.position.y, car.state.speed_kmh, car.state.selector, car.state.gear])
		_next_mark = at.x + 260.0


## Theo dõi góc thân xe gần hộ lan nhất, tính bằng khoảng hở tới mặt hộ lan của chiều đường đó.
func _watch_crash(c: Dictionary, delta: float) -> void:
	if c.left <= 0.0:
		return
	var car: Node3D = c.car
	var at: Vector2 = _main.path.locate(car.position, c.s)
	c.travel += absf(at.x - c.s)
	c.s = at.x
	c.fall = maxf(c.fall, absf(car.position.y - _main.path.ground(at.x, at.y)))
	if car.state.wheels_on_ground < 4:
		c.fall = maxf(c.fall, 9.9)
	for corner in [Vector3(-HALF_WIDTH, 0, -HALF_LENGTH), Vector3(HALF_WIDTH, 0, -HALF_LENGTH), Vector3(-HALF_WIDTH, 0, HALF_LENGTH), Vector3(HALF_WIDTH, 0, HALF_LENGTH)]:
		var x := absf(_main.path.locate(car.transform * corner, at.x).y)
		c.closest = minf(c.closest, minf(_main.path.rail_face - x, x - _main.path.median_face))
	if car.driver.hitting:
		c.left -= delta
		if c.hit_kmh == 0.0 and c.closest < 0.02:
			c.hit_kmh = maxf(c.speed * 3.6, car.state.speed_kmh)
			c.travel = 0.0
			c.jolts = 0
		if (c.speed - car.state.speed) / delta > 30.0:
			c.jolts += 1
	c.speed = car.state.speed


func _report_route() -> void:
	print("[DRIVE] %.1f s mô phỏng, nhanh nhất %.1f km/h, chậm gấp nhất %.1f m/s² ở s=%.0f, gần xe trước nhất %.1f m" % [_seconds, _top_kmh, _hardest, _hardest_at, _smallest_gap])
	if _mode == "manual":
		print("[DRIVE] số sàn: đề %d lần, sang số %d lần, số cao nhất %d" % [_main.car.driver.starts, _main.car.driver.shifts, _top_gear])
		_check("starts_once_and_never_stalls", [_main.car.driver.starts, _stalls], [1, 0])
		_check("uses_the_gears", _top_gear >= 5, true)
	_check("reaches_finish", _main.has_arrived, true)
	_check("stays_on_road", _off_road, 0)
	_check("follows_ground_within_5cm", _ground_error < 0.05, true)
	_check("no_invisible_obstacle", _hardest < MAX_DECELERATION, true)
	_check("keeps_clear_of_traffic", _smallest_gap > 3.0, true)
	_finish()


func _report_crashes() -> void:
	for c in _crashes:
		print("[DRIVE] %-20s chạm ở %5.1f km/h, lấn sâu nhất %4.1f cm, sau đó đi tiếp %3.0f m, giật %d lần, còn %5.1f km/h, lệch mặt đất %.3f m" % [c.name, c.hit_kmh, maxf(0.0, -c.closest) * 100, c.travel, c.jolts, c.car.state.speed_kmh, c.fall])
		_check(c.name + "_blocked", c.hit_kmh > 0.0 and c.closest > -MAX_OVERLAP and c.fall < 0.1 and c.left <= 0.0, true)
	# Cà dọc hộ lan thì phải trượt đi tiếp, không vấp vào mối nối.
	_check("graze_keeps_sliding", _crashes[2].car.state.speed_kmh > 50.0 and _crashes[2].travel > 100.0, true)
	_finish()


func _finish() -> void:
	set_process(false)
	# Trả luồng âm thanh của xe trước khi thoát, không thì Godot báo rò tài nguyên. Chờ bằng đồng hồ thật.
	_main.queue_free()
	var until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("[DRIVE] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures else 0)


func _check(check: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		_failures += 1
	print("[DRIVE] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", check, actual, expected])
