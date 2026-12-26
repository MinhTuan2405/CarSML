extends "res://dev/trip_test.gd"
## Bảo vệ: V03-07 "thoát giữa đường, mở lại đúng vị trí và trạng thái xe"; V03-06 (chỉ tải đoạn quanh xe).
## `--drive-test hnhp_trip`: trên tuyến đang chơi, lái từ ô đỗ qua ngã tư đầu, lưu khi đang chạy giữa phố, dựng lại cảnh, vào đúng chỗ rồi
## lái tiếp. Lưu cả lúc xe còn ở trong ô đỗ và lúc đang trên cao tốc giữa các xe khác; mở lại ở đó thì chỉ dựng các đoạn quanh xe.
## Xe ở mức Thưa: dòng Xong khi không đòi đường đông (V04-12).

const RoutePilot := preload("res://dev/route_pilot.gd")
const Stream := preload("res://world/stream.gd")


func _ready() -> void:
	Settings.set_value("density", "thua")
	_road = "ha_noi_hai_phong_01"
	await _open()
	if _main.error == "":
		await _in_town()
		await _in_the_stall()
		await _on_the_expressway()
	await _close()
	_clean()
	finish()


func _here() -> Vector2:
	return _main.path.locate(_main.car.position, _main.place.x)


func _segment() -> String:
	return _main.path.segments[_main.path.starts.bsearch(_main.place.x, false) - 1]


func _reopen(what: String) -> void:
	await _close()
	await _open()
	check(what + "_found", [_trips.saved.get("route"), _trips.broken], ["Hà Nội - Hải Phòng, chặng 1", false])
	check(what + "_resumes", _trips.resume(), true)


func _in_town() -> void:
	_trips.begin()
	_main.car.driver = RoutePilot.new(_main.path, -1.0, _main.signals, _main.traffic)
	var target: float = _main.path.starts[_main.path.segments.find("pho_2")] + 60.0
	await check_within("drives_into_town", func() -> bool: return _main.place.x > target, 180.0)
	_main.car.driver = Steady.new()
	await frames(5)
	_trips.save()
	var then := _picture()
	var place := _here()
	var lights: float = _main.signals.time
	check("saved_while_moving", then.speed > 5.0, true)
	await seconds(1)
	var later := _picture()
	await _reopen("town")
	_main.car.driver = Steady.new()
	_compare("reopened", _picture(), then)
	check("same_place_in_town", [_segment(), _here().distance_to(place) < 0.01], ["pho_2", true])
	check("signals_keep_their_time", absf(_main.signals.time - lights) < 0.05, true)
	check("town_light_after_reopening", _main.scenery.town_amount(_main.place.x), 1.0)
	check("remaining_distance_kept", absf((_main.path.finish - _main.place.x) - (_main.path.finish - place.x)) < 0.1, true)
	await seconds(1)
	_compare("one_second_later", _picture(), later)
	# Có xe đang chờ đèn ở phía trước nên tài xế phải nhìn xe, không thì húc vào đuôi hàng. Xe rẽ phải chờ người qua đường
	# (V04-03) nên hàng có thể mất ba lượt xanh mới tới mình.
	var pilot := RoutePilot.new(_main.path, _main.place.x, _main.signals, _main.traffic)
	_main.car.driver = pilot
	target = _main.path.starts[_main.path.segments.find("dai_lo_1")] + 30.0
	await check_within("drives_on_past_the_next_light", func() -> bool: return _main.place.x > target, 300.0)


## Chưa ra tới đường: chuyến ngắn hơn mức tối thiểu thì không lưu, nhích vài mét trong bãi thì lưu và mở lại vẫn ở trong bãi.
func _in_the_stall() -> void:
	_main.restart()
	_trips.begin()
	_trips.save()
	check("nothing_to_save_in_the_stall", _files(), [])
	var pilot := RoutePilot.new(_main.path, -1.0, _main.signals)
	_main.car.driver = pilot
	await check_within("leaves_the_stall", func() -> bool: return _trips.distance > 5.5, 20.0)
	_trips.save()
	var place := _here()
	await _reopen("parking")
	check("same_place_in_the_parking", _here().distance_to(place) < 0.3, true)


func _on_the_expressway() -> void:
	_trips.begin()
	var path: Object = _main.path
	var s: float = path.starts[path.segments.find("ct_2")] + 400.0
	var here: Vector3 = path.at(s, path.drive_x(s))
	_main.car.reset(Transform3D(Basis.looking_at((path.at(s + 2.0, path.drive_x(s + 2.0)) - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()
	_main.traffic.restart()
	_main.car.driver = RoutePilot.new(path, s, null, _main.traffic)
	await seconds(12)
	_trips.save()
	var place := _here()
	await _reopen("expressway")
	check("same_place_on_the_expressway", [_segment(), _here().distance_to(place) < 0.3], ["ct_2", true])
	var near := 0
	for body: Node3D in _main.traffic.cars().values():
		near += int(body.position.distance_to(_main.car.position) < 6.0)
	check("traffic_is_back", _main.traffic.core.call("count") > 50, true)
	check("no_car_on_top_of_the_player", near, 0)
	# Đợi theo đồng hồ thật: luồng phụ dựng cảnh theo giờ thật, còn headless thì tua nhanh giờ trong game.
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	var stream: Stream = _main.stream
	var far := func() -> Array:
		return stream.pieces.filter(func(p: Stream.Piece) -> bool: return p.state >= Stream.SHOWN and p.gap > p.reach + Stream.KEEP + 1.0).map(func(p: Stream.Piece) -> String: return p.label)
	var until := Time.get_ticks_msec() + 40000
	await frames(Stream.SCAN_FRAMES + 1)
	while Time.get_ticks_msec() < until and not (stream.is_idle() and far.call().is_empty()):
		await frames(1)
		OS.delay_usec(4000)
	print("[DRIVE] mở lại giữa cao tốc: giữ %d trên %d đoạn" % [stream.shown, stream.pieces.size()])
	check("only_pieces_around_the_car", far.call().slice(0, 5), [])
	check("a_small_part_of_the_network", stream.shown > 0 and stream.shown < stream.pieces.size() / 2, true)
	check("four_wheels_on_ground", _main.car.state.wheels_on_ground, 4)
