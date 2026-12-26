extends "res://dev/test_steps.gd"
## Bảo vệ: V03-05 "rẽ sai thì GPS dẫn lại được đến đích".
## `--drive-test hnhp_guide`: trên tuyến đang chơi, tài xế rẽ phải ở ngã tư thứ hai trong phố thay vì đi thẳng, rồi theo đường mới của GPS về
## lại tuyến; đoạn cao tốc sau đó giống hệt hnhp_drive nên xe nhảy tới gần đích rồi chạy nốt. Tài xế phải nhìn xe và người: không thì húc vào
## đuôi hàng chờ đèn, kẹt giữa các xe đang nhường nó, và cùng seed mà mỗi lượt một thời gian. Xe ở mức Thưa: dòng Xong khi không đòi đường đông (V04-12). Đo luôn thời gian tính lại đường từ nhiều chỗ trên mạng.

const Main := preload("res://main.tscn")
const RoadPath := preload("res://world/road_path.gd")
const RoutePilot := preload("res://dev/route_pilot.gd")
const ROAD := "ha_noi_hai_phong_01"
const WRONG := ["pho_dau", "pho_bai", "pho_1", "pho_2", "dai_lo_1", "ngang_2_nam", "pho_vong_nam"]
const NEW_WAY := ["ngang_2_nam", "pho_vong_nam", "-ngang_3_nam", "dai_lo_3"]
## Tìm ở luồng phụ, nhưng lâu hơn mức này (ms) thì câu "đang tìm đường" đứng lâu hơn ý định.
const SLOWEST := 250.0
## Chạy nốt chừng này mét cuối, đủ để GPS báo tới nơi.
const LAST := 400.0
## Hạn từ ô đỗ tới chỗ rẽ sai, giây [ước]. Ít phải chờ thì 158 giây. Trên quãng này có ba đèn, chu kỳ 50 giây, và người qua vạch giữ xe rẽ đứng đầu
## hàng, nên hàng dài có thể mất năm lượt xanh ở một đèn: 14 seed thì 13 seed mất 158 đến 325 giây, một seed 383 giây.
const TO_WRONG_TURN := 600.0

var _main: Node3D


func _ready() -> void:
	Settings.set_value("density", "thua")
	_main = Main.instantiate()
	_main.road = ROAD
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures == 0:
		await _wrong_turn()
		await _search_times()
	_main.queue_free()
	await seconds(0.5)
	finish()


func _wrong_turn() -> void:
	var found: Dictionary = _main.path.net.call("route_through", PackedStringArray(WRONG), 1)
	check("wrong_way_is_drivable", found.error, "")
	found.merge({"start": _main.path.start, "finish": INF, "limits": [-INF, INF]})
	_main.car.driver = RoutePilot.new(_main.path.detour(found), -1.0, _main.signals, _main.traffic)
	var nav: RefCounted = _main.navigator
	await check_within("notices_and_finds_a_way", func() -> bool: return nav.reroutes > 0, TO_WRONG_TURN)
	if nav.reroutes == 0:
		return
	print("[DRIVE] tính lại %.1f ms ở luồng phụ, luồng chính bận %d µs, tại %s, đường mới %s" % [nav.last_ms, nav.last_usec, _main.car.position, nav.segments])
	check("new_way", Array(nav.segments).slice(0, NEW_WAY.size()), NEW_WAY)
	_main.car.driver = RoutePilot.new(_main.path, _main.place.x, _main.signals, _main.traffic)
	var worst := {"wheels": 4, "scene": 0.0}
	var step := func() -> bool:
		worst.wheels = mini(worst.wheels, _main.car.state.wheels_on_ground)
		# Cảnh và xe giao thông theo tuyến trong file: về lại tuyến thì chỗ của xe trên đó phải khớp.
		if _main.place.x > _main.path.starts[3] + 100.0:
			worst.scene = maxf(worst.scene, absf(_main._scene_place.y - _main.place.y))
		return _main.has_arrived
	var back: float = _main.path.starts[3] + 400.0
	await check_within("back_on_the_route", func() -> bool: return step.call() or _main.place.x > back, 400.0)
	var path: RoadPath = _main.path
	var s := path.finish - LAST
	_main.car.reset(path.upright(s, path.drive_x(s)))
	_main.place.x = s
	_main._track()
	_main._track_scene(INF)
	_main.stream.settle(_main.car.position)
	# Xe đang ở chỗ mới thì rải lại xe quanh đó, như `main.resume_at`.
	_main.traffic.restart()
	_main.car.driver = RoutePilot.new(path, s, _main.signals, _main.traffic)
	await check_within("arrives", step, 120.0)
	print("[DRIVE] tới sau %.0f s, %s" % [_main.seconds, worst])
	check("road_is_there_before_the_car", _main.stream.late, 0)
	check("recalculates_once", nav.reroutes, 1)
	check("wheels_stay_on_the_road", worst.wheels, 4)
	check("scene_follows_on_the_route_of_the_file", worst.scene < 0.5, true)
	await frames(20)
	check("gps_says_arrived", _main.gps.content().mode, "arrived")


## Tìm từ giữa mỗi đoạn, mỗi chiều có làn, trên một mạng nạp riêng.
func _search_times() -> void:
	var path := RoadPath.new()
	check("network_loads", path.load_file(ROAD), "")
	path.net.call("guide_start", path.data.id, PackedStringArray())
	var times: Array[float] = []
	var ways := 0
	for seg: Dictionary in path.net.call("segments"):
		var middle: int = seg.points.size() / 2
		var ahead: Vector3 = (seg.points[middle + 1] - seg.points[middle]).normalized()
		for turn: float in [1.0, -1.0]:
			var side := ahead.cross(Vector3.UP) * turn
			path.net.call("reroute", seg.points[middle] + side * 3.0, atan2(ahead.x * turn, -ahead.z * turn))
			var found := {}
			while found.is_empty():
				await get_tree().process_frame
				found = path.net.call("rerouted")
			times.append(found.ms)
			ways += int(found.error == "")
	times.sort()
	print("[DRIVE] tính lại từ %d chỗ, %d chỗ có đường: giữa %.1f ms, lâu nhất %.1f ms" % [times.size(), ways, times[times.size() / 2], times[-1]])
	check("some_places_have_a_way", ways > 10, true)
	check("search_is_short", times[-1] < SLOWEST, true)
