extends "res://dev/trip_test.gd"
## Lưu chuyến và giao thông trên mạng đường có nút giao (data/roads/thu_nut_giao.json), chạy qua `--drive-test <bài>`:
## net_trip  Lưu ngay sau khi rẽ phải ở ngã tư, dựng lại cảnh, vào đúng chỗ, lái tiếp tới đích. Rồi lưu giữa ngã tư ở lượt qua thứ
##           hai của tuyến đi thẳng: mở lại vẫn phải ở lượt hai. Chuyến của tuyến khác thì bị từ chối.
## net_traffic  Mạng thử không có xe trong dữ liệu nên bài này thêm vào, rồi `Traffic.restart` ở mọi chỗ trên cả ba tuyến.

const RoadPath := preload("res://world/road_path.gd")
const Traffic := preload("res://traffic/traffic.gd")
const NetPilot := preload("res://dev/net_pilot.gd")
const TripFormat := "trip.json"

const NET := "thu_nut_giao"
const CARS := [
	{"model": "suv", "lane": 1, "ahead": 58, "kmh": 60}, {"model": "citybus", "lane": 2, "ahead": 46, "kmh": 50},
	{"model": "sedan", "lane": 2, "ahead": -26, "kmh": 60}, {"model": "hatchback", "lane": 1, "ahead": -40, "kmh": 60},
	{"model": "pickup", "lane": 2, "ahead": 420, "kmh": 50}, {"model": "minivan", "lane": -1, "ahead": 90, "kmh": 60},
	{"model": "postvan", "lane": -2, "ahead": 140, "kmh": 50}, {"model": "sedan", "lane": -1, "ahead": 420, "kmh": 60},
	{"model": "citybus", "lane": -2, "ahead": 700, "kmh": 50},
]
## Khoảng cách giữa hai lần thử xếp xe, m.
const RESTART_STEP := 25.0


func _ready() -> void:
	_road = NET
	if (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1] == "net_traffic":
		await _traffic()
	else:
		await _after_a_turn()
		await _second_pass()
		_clean()
	finish()


func _pilot() -> NetPilot:
	return NetPilot.new(_main.path, _main.place.x, _main.signals)


func _here() -> Vector2:
	return _main.path.locate(_main.car.position, _main.place.x)


func _segment() -> String:
	return _main.path.segments[_main.path.starts.bsearch(_main.place.x, false) - 1]


func _after_a_turn() -> void:
	_route = "qua_cao_toc"
	await _open()
	if _main.error != "":
		return
	_trips.begin()
	_main.car.driver = _pilot()
	var turned: float = _main.path.starts[1] + 45.0
	check("turns_right_at_the_crossroads", await wait_for(func() -> bool: return _main.place.x > turned, 60.0), true)
	check("on_the_street_after_the_turn", _segment(), "pho_dong")
	_main.car.driver = Steady.new()
	await frames(5)
	_trips.save()
	var then := _picture()
	# `place` của cảnh tính trước khi xe chạy trong khung hình đó, nên đo lại theo chỗ xe đang đứng.
	var place := _here()
	check("saved_while_moving", then.speed > 15.0, true)
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_folder.path_join("trip.json")))
	check("signal_clock_saved", absf(file.trip.signal_seconds - _main.signals.time) < 0.05 and _main.signals.time > 1.0, true)
	check("file_names_road_and_route", [file.trip.road, file.trip.route_id, file.trip.route], [NET, "qua_cao_toc", "Phố Nam ra cao tốc rồi xuống lối ra"])
	await seconds(1)
	var later := _picture()
	var lights: PackedFloat64Array = _main.path.net.call("signal_states", _main.signals.time)

	await _close()
	await _open()
	# Xe giao thông có mặt lúc mở lại, để `resume` phải xếp xe quanh người chơi trên tuyến của mạng.
	_main.path.data.traffic = CARS
	check("trip_is_found", [_trips.saved.get("route"), _trips.broken], ["Phố Nam ra cao tốc rồi xuống lối ra", false])
	check("resumes", _trips.resume(), true)
	_main.car.driver = Steady.new()
	_compare("reopened", _picture(), then)
	check("same_place_on_the_route", _here().distance_to(place) < 0.01, true)
	check("same_segment", _segment(), "pho_dong")
	_check_traffic("resumed", _main.path, _main.traffic, _main.car, true)
	await seconds(1)
	_compare("one_second_later", _picture(), later)
	var now: PackedFloat64Array = _main.path.net.call("signal_states", _main.signals.time)
	check("lights_in_the_same_phase", range(now.size()).all(func(i: int) -> bool: return absf(now[i] - lights[i]) < 0.05), true)

	# Tài xế của mạng không biết nhường xe, nên phần còn lại chạy trên đường trống.
	_main.traffic.amount = 0
	_main.traffic.restart()
	_main.car.driver = _pilot()
	var ends := {"four_wheels": true}
	var arrived := func() -> bool:
		ends.four_wheels = ends.four_wheels and _main.car.state.wheels_on_ground == 4
		return _main.has_arrived
	check("drives_on_to_the_finish", await wait_for(arrived, 300.0), true)
	check("wheels_stay_on_the_road", ends.four_wheels, true)
	check("finish_is_on_the_exit", _segment(), "loi_ra")
	print("[DRIVE] tới đích sau %.0f giây, %.0f m tính cả phần trước khi lưu, tuyến dài %.0f m" % [_main.seconds, _trips.distance, _main.path.finish - _main.path.start])
	# Đường xe chạy cắt góc ở khúc rẽ nên không dài đúng bằng đường gốc.
	check("whole_trip_counted", absf(_trips.distance - (_main.path.finish - _main.path.start)) < 40.0, true)
	await frames(2)
	check("finished_trip_is_deleted", _files(), [])
	await _close()


## Tuyến đi thẳng qua ngã tư hai lần, hai hướng cắt nhau. Đặt xe vào giữa ngã tư ở lượt hai rồi lưu.
func _second_pass() -> void:
	_route = "di_thang"
	await _open()
	var path: RoadPath = _main.path
	# Ngã tư nằm ở gốc tọa độ của mạng thử.
	var first := path.locate(Vector3.ZERO, path.starts[1]).x
	var second := path.locate(Vector3.ZERO, path.starts[3]).x
	check("route_passes_the_crossroads_twice", second - first > 500.0, true)
	for lap: Array in [["first", first], ["second", second]]:
		_trips.begin()
		_put_at(lap[1])
		_main.car.driver = _pilot()
		var from: float = lap[1]
		await wait_for(func() -> bool: return _main.place.x > from, 20.0)
		_trips.save()
		var place := _here()
		check(lap[0] + "_pass_saved_in_the_crossroads", place.x - from < 3.0, true)
		await _close()
		await _open()
		check(lap[0] + "_pass_resumes", _trips.resume(), true)
		check(lap[0] + "_pass_kept", absf(_main.place.x - place.x) < 0.1, true)
		_main.car.driver = _pilot()
		await seconds(6)
		check(lap[0] + "_pass_drives_on", _main.place.x - place.x > 15.0 and _main.place.x - place.x < 120.0, true)
		check(lap[0] + "_pass_keeps_the_lane", absf(_main.place.y - _main.path.drive_x(_main.place.x)) < 0.6, true)
	_trips.save()
	# Lý trình không khớp chỗ xe đang ở (dữ liệu đường đã đổi) thì dò cả tuyến theo vị trí.
	var here := _here()
	_main.resume_at(1.0, here.x - 300.0)
	check("wrong_station_falls_back_to_position", absf(_main.place.x - here.x) < 0.1, true)
	await _close()
	_route = "re_trai"
	await _open()
	check("trip_of_another_route_is_refused", [_trips.saved, _trips.broken], [{}, true])
	await _close()


## Đặt xe trước chỗ đó 25 m, đã đủ đà để tới nơi bằng ga của tài xế.
func _put_at(s: float) -> void:
	var from := s - 25.0
	var path: RoadPath = _main.path
	var here := path.at(from, path.drive_x(from))
	var ahead := path.at(from + 2.0, path.drive_x(from + 2.0))
	_main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
	_main.place.x = from
	_main._track()
	# Đèn vừa xanh, để xe lăn thẳng vào nút.
	for l: Dictionary in _main.signals.on_route(path):
		if l.s > from:
			while _main.signals.light_for(l.segment, l.lane, l.turn).light != "green":
				_main.signals.time += 1.0
			break


func _traffic() -> void:
	var path := RoadPath.new()
	check("loads", path.load_file(NET), "")
	var player := FakePlayer.new()
	add_child(player)
	for route: String in path.net.call("route_ids"):
		path.use_route(route)
		var traffic := Traffic.new(path)
		add_child(traffic)
		traffic.running = false
		path.data.traffic = CARS
		traffic.player = player
		var bad := 0
		var tries := 0
		var fewest := CARS.size()
		var s := path.start + 1.0
		while s < path.finish:
			player.global_transform = path.upright(s, path.drive_x(s))
			traffic.restart()
			tries += 1
			fewest = mini(fewest, traffic.cars().size())
			bad += int(not _check_traffic("%s_%.0f" % [route, s], path, traffic, player, false))
			s += RESTART_STEP
		print("[DRIVE] %s: xếp xe ở %d chỗ, %d chỗ sai, ít nhất %d xe" % [route, tries, bad, fewest])
		check(route + "_restart_anywhere", [bad, fewest > 0], [0, true])
		# Chạy tiếp không có người chơi: xe chỉ đi trong làn hoặc trong nút.
		traffic.player = null
		traffic.running = true
		traffic.restart()
		var off := {}
		var touching := 0
		for i in 60 * 60:
			traffic._process(1.0 / 60)
			if i % 6 == 0:
				for problem: String in _off_lane(path, traffic):
					off[problem] = true
				touching += int(not _overlaps(traffic).is_empty())
		print("[DRIVE] %s: chạy 60 giây, xe ra khỏi làn: %s, số lần dò thấy xe đè nhau: %d" % [route, off.keys().slice(0, 5), touching])
		check(route + "_cars_stay_on_their_lanes", off.size(), 0)
		check(route + "_cars_never_touch", touching, 0)
		traffic.free()
	player.free()
	await frames(2)


class FakePlayer extends Node3D:
	var state := {"speed": 0.0}


## Mọi xe nằm trên làn đúng chiều của nó, không xe nào đè lên xe khác hay lên xe người chơi.
func _check_traffic(what: String, path: RoadPath, traffic: Traffic, player: Node3D, tell: bool) -> bool:
	var problems := _off_lane(path, traffic) + _overlaps(traffic, player)
	if tell or not problems.is_empty():
		print("[DRIVE] %s: %d xe, %s" % [what, traffic.cars().size(), problems if problems else "không xe nào sai chỗ"])
	if tell:
		check(what + "_traffic_in_place", [problems.size(), traffic.cars().size() > 0], [0, true])
	return problems.is_empty()


func _off_lane(path: RoadPath, traffic: Traffic) -> Array:
	var problems := []
	for id: int in traffic.cars():
		var at: Transform3D = traffic.cars()[id].transform
		var forward := -at.basis.z
		var here: Dictionary = path.net.call("locate", at.origin, atan2(forward.x, -forward.z))
		if here.is_empty() or (here.junction == "" and here.lane == 0):
			problems.append("xe %d ở %s không có làn" % [id, at.origin.round()])
	return problems


func _overlaps(traffic: Traffic, player: Node3D = null) -> Array:
	var boxes := []
	if player:
		boxes.append(["người chơi", player.global_transform, Vector3(1.88, 1.4, 4.96)])
	for id: int in traffic.cars():
		boxes.append(["xe %d" % id, traffic.cars()[id].transform, traffic.size_of(id)])
	var problems := []
	for i in boxes.size():
		for j in i:
			if _touch(boxes[i], boxes[j]):
				problems.append("%s đè lên %s" % [boxes[i][0], boxes[j][0]])
	return problems


## Hai hộp nhìn từ trên xuống có chồng nhau không: không trục nào của hai hộp tách được chúng ra.
static func _touch(a: Array, b: Array) -> bool:
	var apart: Vector3 = b[1].origin - a[1].origin
	if absf(apart.y) > 3.0 or apart.length() > 14.0:
		return false
	for axis: Vector3 in [a[1].basis.x, a[1].basis.z, b[1].basis.x, b[1].basis.z]:
		var reach := 0.0
		for box: Array in [a, b]:
			reach += (absf(axis.dot(box[1].basis.x)) * box[2].x + absf(axis.dot(box[1].basis.z)) * box[2].z) / 2
		if absf(apart.dot(axis)) >= reach:
			return false
	return true
