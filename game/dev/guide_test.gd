extends "res://dev/test_steps.gd"
## Bảo vệ: V03-05 "rẽ sai thì GPS dẫn lại được đến đích"; mục 33.
## Test chỉ đường trong cảnh thật, trên data/roads/thu_chi_duong.json, chạy qua `--drive-test <bài>`. Tài xế máy chỉ dùng ga, phanh, vô lăng:
## guide_right        Đi đúng: không tính lại lần nào, chỉ dẫn đổi đúng lúc qua nút, quãng còn lại giảm về 0.
## guide_wrong_turn   Đi thẳng ở ngã tư thay vì rẽ phải, rồi theo đường mới của GPS: tới đích.
## guide_missed_exit  Bỏ lỡ lối ra 1, GPS dẫn ra lối ra 2: tới đích.
## guide_no_way       Rẽ vào phố cụt: GPS nói không có đường, hết đường thì xe được đưa về điểm đầu; chạy ngoài đồng thì không treo.

const Main := preload("res://main.tscn")
const RoadPath := preload("res://world/road_path.gd")
const NetPilot := preload("res://dev/net_pilot.gd")
const Navigator := preload("res://player/navigator.gd")

const NET := "thu_chi_duong"
## Tài xế cố tình đi các đoạn này, thay cho tuyến.
const WRONG := {
	"guide_wrong_turn": ["pho_nam", "-pho_vong"],
	"guide_missed_exit": ["pho_nam", "pho_dong", "duong_dan", "ct_2", "ct_3", "ct_4", "ct_5"],
	"guide_no_way": ["pho_nam", "-pho_tay"],
}
## Đường mới phải là đường này.
const NEW_WAY := {
	"guide_wrong_turn": ["-pho_vong", "duong_dan", "ct_2", "ct_3", "ct_4", "loi_ra", "pho_dich"],
	"guide_missed_exit": ["ct_5", "ct_6", "loi_ra_2", "-pho_ngang", "pho_dich"],
}
## Dò theo hình chiếu nên quãng còn lại có thể nhích lên chút ở góc cua, m.
const WOBBLE := 1.0

var _main: Node3D
var _nav: Navigator


func _ready() -> void:
	var mode: String = (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1]
	_main = Main.instantiate()
	_main.road = NET
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures == 0:
		_nav = _main.navigator
		if mode == "guide_right":
			await _right()
		elif mode == "guide_no_way":
			await _no_way()
		else:
			await _wrong(mode)
	_main.queue_free()
	var until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	finish()


func _right() -> void:
	_main.car.driver = NetPilot.new(_main.path, -1.0, _main.signals)
	var kinds: Array = _main.path.net.call("guide_moves").map(func(m: Dictionary) -> String: return m.kind)
	check("moves", kinds, ["right", "ramp", "merge", "exit", "straight", "arrive"])
	await _follow(300.0)
	# Đường vẽ theo tim đường, xe ở làn ngoài cách đó hơn 5 m.
	var off := _off_the_drawn_way()
	print("[DRIVE] mũi tên xe cách đường đã vẽ %.1f m" % off)
	check("car_is_drawn_on_the_way", off < 8.0, true)
	check("no_recalculation", _nav.reroutes, 0)
	check("still_the_route_of_the_file", _nav.segments, PackedStringArray())


## Mũi tên xe cách đường xanh đã vẽ trên màn hình GPS bao xa, quy ra mét.
func _off_the_drawn_way() -> float:
	var gps: Node3D = _main.gps
	var scale_: float = gps._drawn_scale
	var line: PackedVector2Array = gps._way.transform * gps.RoadMap.sized(gps._way_line, scale_)
	var car: Vector2 = gps._view * Vector2(_main.car.position.x, _main.car.position.z)
	var best := INF
	for i in line.size() - 1:
		best = minf(best, car.distance_to(Geometry2D.get_closest_point_to_segment(car, line[i], line[i + 1])))
	return best / scale_


func _wrong(mode: String) -> void:
	_main.car.driver = _wrong_pilot(WRONG[mode])
	var seen := {}
	var turned := func() -> bool:
		seen[_main.gps.content().mode] = true
		return _nav.reroutes > 0
	check("notices_and_finds_a_way", await wait_for(turned, 200.0), true)
	if _nav.reroutes == 0:
		return
	var kept := 0
	print("[DRIVE] tính lại: %.2f ms ở luồng phụ, luồng chính bận %d µs, tại %s" % [_nav.last_ms, _nav.last_usec, _main.car.position])
	check("new_way", Array(_nav.segments), NEW_WAY[mode])
	check("main_scene_uses_it", [_main.path == _nav.path, _main.has_arrived], [true, false])
	_main.car.driver = NetPilot.new(_main.path, _main.place.x, _main.signals)
	while _main.gps.content().mode == "busy":
		kept += 1
		await frames(1)
	check("message_stays_readable", kept > 50 and kept < 120, true)
	await _follow(300.0)
	check("recalculates_once", _nav.reroutes, 1)


## Lái theo đường đang được chỉ tới đích, và kiểm những gì GPS nói dọc đường.
func _follow(limit: float) -> void:
	var moves: Array = _main.path.net.call("guide_moves")
	var worst := {"rise": 0.0, "late": 0.0, "early": 0.0, "wheels": 4}
	var now := {"left": INF, "index": -1, "skipped": 0, "lanes": {}}
	var step := func() -> bool:
		var r: Dictionary = _nav.reading
		worst.rise = maxf(worst.rise, r.meters - now.left)
		now.left = r.meters
		worst.wheels = mini(worst.wheels, _main.car.state.wheels_on_ground)
		var i := moves.find_custom(func(m: Dictionary) -> bool: return m.at == r.move.at)
		if i != now.index:
			if now.index >= 0:
				# Đổi chỉ dẫn khi xe đã vào nút trước và chưa đi xa khỏi nút đó.
				var past: float = _main.place.x - moves[now.index].at
				print("[DRIVE] s=%.0f: qua '%s', kế là '%s' còn %.0f m" % [_main.place.x, moves[now.index].kind, r.move.kind, r.move_meters])
				worst.early = maxf(worst.early, -past)
				worst.late = maxf(worst.late, past)
				now.skipped += int(i != now.index + 1)
			now.index = i
		var shown: Dictionary = _main.gps.content()
		if shown.get("lanes", 0) > 0:
			now.lanes[r.move.kind] = [shown.lanes, Array(shown.good)]
		return _main.has_arrived
	check("arrives", await wait_for(step, limit), true)
	print("[DRIVE] tới sau %.0f s, %s, làn đã gợi ý %s" % [_main.seconds, worst, now.lanes])
	check("next_move_changes_in_order", [now.skipped, now.index], [0, moves.size() - 1])
	check("next_move_changes_at_the_node", worst.early < 3.0 and worst.late < 45.0, true)
	check("distance_only_goes_down", worst.rise < WOBBLE, true)
	check("distance_ends_at_zero", now.left < 3.0, true)
	check("wheels_stay_on_the_road", worst.wheels, 4)
	check("hints_the_lane_before_the_exit", now.lanes.get("exit"), [3, [3]])
	var here: Dictionary = _main.path.net.call("locate", _main.car.position, -_main.car.rotation.y)
	check("is_at_the_destination", here.segment, "pho_dich")
	await frames(20)
	var shown: Dictionary = _main.gps.content()
	check("gps_says_arrived", [shown.mode, shown.street], ["arrived", "Phố Đích"])


func _no_way() -> void:
	_main.car.driver = _wrong_pilot(WRONG.guide_no_way)
	check("says_no_way", await wait_for(func() -> bool: return _nav.state == Navigator.State.NO_WAY, 120.0), true)
	check("gps_shows_it", _main.gps.content().mode, "no_way")
	check("saves_without_a_station", _nav.station_to_save(100.0), -1.0)
	var back := [false]
	_main.restarted.connect(func() -> void: back[0] = true)
	check("back_to_start_at_the_end_of_the_road", await wait_for(func() -> bool: return back[0], 120.0), true)
	await frames(10)
	check("on_route_again", [_nav.state, absf(_main.place.x - _main.path.start) < 1.0], [Navigator.State.ON_ROUTE, true])
	# Bãi trống xa đường: không tìm đường, không nhảy về đâu; quay lại đường thì chỉ tiếp.
	_main.car.driver = _main.keyboard
	_main.car.reset(Transform3D(Basis.IDENTITY, Vector3(150, _main.path.field_level, 150)))
	await seconds(1)
	check("off_road_is_told", _main.gps.content().mode, "off_road")
	_main.car.reset(_main.start_transform())
	await seconds(1)
	check("back_on_the_road", [_nav.state, _nav.reroutes], [Navigator.State.ON_ROUTE, 0])


func _wrong_pilot(ways: Array) -> NetPilot:
	var found: Dictionary = _main.path.net.call("route_through", PackedStringArray(ways), 1)
	check("wrong_way_is_drivable", found.error, "")
	found.merge({"start": _main.path.start, "finish": INF, "limits": [-INF, INF]})
	return NetPilot.new(_main.path.detour(found), -1.0, _main.signals)
