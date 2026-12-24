extends "res://dev/test_steps.gd"
## Chụp xe do máy lái trên tuyến đang chơi (cần GPU). Chạy: tools/shoot.sh traffic. TRAFFIC_VIEWS=ten1,ten2 để chỉ chụp vài ảnh.
## Mỗi cảnh xếp vài xe gần người chơi rồi để lõi tự lái tới lúc đáng chụp; các xe còn lại rải trên mạng như lúc chơi.

const Main := preload("res://main.tscn")
const NetPilot := preload("res://dev/net_pilot.gd")
## Chờ điều đáng chụp xảy ra nhiều nhất chừng này giây.
const PATIENCE := 60.0

var _main: Node3D
var _above := Camera3D.new()
var _dir: String
var _only: PackedStringArray


func _init(dir: String) -> void:
	super()
	_dir = dir
	_only = OS.get_environment("TRAFFIC_VIEWS").split(",", false)


func _ready() -> void:
	_main = Main.instantiate()
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_main.hud.visible = false
	add_child(_above)
	_above.fov = 50.0
	_above.far = _main.camera.far
	_above.cull_mask = _main.camera.cull_mask
	for shot: Array in [["cho_den_do", _red], ["nguoc_chieu", _oncoming], ["doi_lan", _lane_change], ["nhap_lan", _merge], ["nga_tu_tren_cao", _crossroads],
			["can_canh", _close], ["den_phanh", _brake_lamps], ["xi_nhan", _turn_signal], ["dem_pho", _night_street], ["dem_cao_toc", _night_highway],
			["dem_guong", _night_mirrors], ["den_can_canh", _lamps_close]]:
		if _only.is_empty() or shot[0] in _only:
			# Những giây chờ mô phỏng thì không cần vẽ; `_save` bật lại.
			RenderingServer.render_loop_enabled = false
			await shot[1].call()
	get_tree().quit()


## Đứng ở vạch dừng sau hai xe.
func _red() -> void:
	var line := _line("dai_lo_1")
	_put("dai_lo_1", line - 23.0)
	_wait_for_light("dai_lo_1", 1, "red", 12.0)
	_stage([["postvan", "dai_lo_1", 1, line - 4.5, 0.0], ["hatchback", "dai_lo_1", 1, line - 12.0, 0.0], ["suv", "dai_lo_1", 2, line - 4.0, 0.0]])
	await seconds(4.0)
	await _save("cho_den_do", true)


func _oncoming() -> void:
	_put("pho_2", 90.0)
	_stage([["suv", "pho_2", -1, 135.0, 10.0], ["hatchback", "pho_2", 1, 112.0, 0.0]])
	await seconds(1.6)
	await _save("nguoc_chieu")


## Xe con đi sau xe chậm trên cao tốc nên sang làn trong, ngay trước mũi người chơi.
func _lane_change() -> void:
	_put("ct_2", 60.0)
	await _cruise(80.0)
	var at := _along("ct_2")
	var ids := _stage([["sedan", "ct_2", 2, at + 24.0, 22.5], ["postvan", "ct_2", 2, at + 62.0, 15.0]])
	_main.traffic.core.call("direct", ids[1], 15.0, "")
	print("@@xe đổi làn: ", await wait_for(_leaves_lane.bind(ids[0], 2, 1), PATIENCE), " ", _main.traffic.core.call("car", ids[0]))
	await _save("doi_lan")


## Chạy trên đường dẫn sau một xe đang nhập vào cao tốc, làn bên có xe đi tới.
func _merge() -> void:
	_put("duong_len", 40.0)
	await _cruise(60.0)
	var at := _along("duong_len")
	var ids := _stage([["pickup", "duong_len", 1, at + 22.0, 17.0]])
	_main.traffic.core.call("direct", ids[0], 18.0, "")
	print("@@xe nhập làn: ", await wait_for(_leaves_lane.bind(ids[0], 3, 2), PATIENCE), " ", _main.traffic.core.call("car", ids[0]))
	await _save("nhap_lan")


## Nhìn từ trên xuống ngã tư lúc có hàng xe chờ ở cả hai chiều đại lộ.
func _crossroads() -> void:
	var line := _line("dai_lo_1")
	_put("dai_lo_1", line - 36.0)
	_wait_for_light("dai_lo_1", 1, "red", 14.0)
	_stage([["sedan", "dai_lo_1", 1, line - 5.0, 0.0], ["suv", "dai_lo_1", 1, line - 14.0, 0.0], ["citybus", "dai_lo_1", 2, line - 8.0, 0.0],
		["hatchback", "dai_lo_1", 2, line - 20.0, 0.0], ["minivan", "dai_lo_1", 1, line - 24.0, 0.0], ["sedan", "dai_lo_2", -1, 22.0, 0.0],
		["pickup", "dai_lo_2", -2, 24.0, 0.0], ["postvan", "dai_lo_2", -1, 32.0, 0.0]])
	await seconds(5.0)
	_main.car.set_seen_from_inside(false)
	var frame: Transform3D = _main.path.upright(_main.path.starts[_main.path.segments.find("dai_lo_2")], 0.0)
	_above.look_at_from_position(frame * Vector3(0, 66, 40), frame * Vector3(0, 0, 9))
	_above.make_current()
	await _save("nga_tu_tren_cao")
	_main.car.set_seen_from_inside(true)


## Xe đã đi được nửa đường từ làn này sang làn kia chưa. Xe rời mạng thì thôi chờ.
func _leaves_lane(id: int, from: int, to: int) -> bool:
	if not _main.traffic.cars().has(id):
		return true
	var at: Vector2 = _main.path.locate(_main.traffic.cars()[id].position, _main.place.x)
	var a: float = _main.path.lane_x(at.x, from)
	var b: float = _main.path.lane_x(at.x, to)
	return absf(a - b) > 2.0 and (at.y - a) / (b - a) > 0.45


## Chạy trên đường trống tới tốc độ này, để xe khác được xếp quanh người chơi đang chạy.
func _cruise(kmh: float) -> void:
	_main.traffic.amount = 0
	_main.traffic.restart()
	_main.car.driver = _pilot(kmh)
	await wait_for(func() -> bool: return _main.car.state.speed_kmh > kmh - 5.0, PATIENCE)
	_main.traffic.amount = -1


## Lý trình của người chơi trên đoạn đang đi.
func _along(segment: String) -> float:
	return _main.place.x - _main.path.starts[_main.path.segments.find(segment)]


## Lý trình của vạch dừng có đèn, tính trên đoạn.
func _line(segment: String) -> float:
	var path: RefCounted = _main.path
	var line: Dictionary = _main.signals.on_route(path).filter(func(l: Dictionary) -> bool: return l.segment == segment)[0]
	return line.s - path.starts[path.segments.find(segment)]


## Một xe chạy, nhìn gần: thân đúng chỗ, bánh tách khỏi thân và quay.
func _close() -> void:
	_put("dai_lo_1", 60.0)
	var ids := _stage([["sedan", "dai_lo_1", 2, 85.0, 9.0], ["citybus", "dai_lo_1", 2, 70.0, 9.0], ["pickup", "dai_lo_1", 1, 84.0, 9.0]])
	await seconds(1.0)
	for i in 3:
		var body: Node3D = _main.traffic.cars()[ids[i]]
		_above.look_at_from_position(body.transform * Vector3(-4.5 if i != 1 else -9.0, 1.4, -4.2), body.transform * Vector3(0, 0.6, -0.6))
		_above.make_current()
		await _save("can_canh_" + ["sedan", "citybus", "pickup"][i])


## Sau xe đang phanh rồi đứng ở đèn đỏ, rồi cùng góc đó khi xe đã đi.
func _brake_lamps() -> void:
	var line := _line("dai_lo_1")
	_put("dai_lo_1", line - 16.0)
	_wait_for_light("dai_lo_1", 1, "red", 10.0)
	var ids := _stage([["sedan", "dai_lo_1", 1, line - 30.0, 9.0], ["suv", "dai_lo_1", 2, line - 34.0, 9.0]])
	# Xếp xe chặn mắt người chơi thì `_put` lại phía sau chúng.
	_put("dai_lo_1", line - 41.0)
	_main.car.driver = _pilot(28.0)
	print("@@xe trước đang phanh: ", await wait_for(func() -> bool: return _state(ids[0]).brake_lamp and _state(ids[0]).speed > 1.0, PATIENCE), " ", _state(ids[0]))
	await seconds(0.3)
	await _save("den_phanh_dang_phanh")
	await wait_for(func() -> bool: return _state(ids[0]).speed == 0.0 and _main.car.state.speed < 0.1, PATIENCE)
	await _save("den_phanh_dung_cho", true)
	print("@@xe trước đã đi: ", await wait_for(func() -> bool: return _state(ids[0]).speed > 1.5 and not _state(ids[0]).brake_lamp, PATIENCE), " ", _state(ids[0]))
	_main.car.driver = null
	await _save("den_phanh_da_di")


## Xe trước báo xi nhan rồi mới sang làn: hai ảnh cách nhau nửa nhịp, xe còn ở nguyên làn.
func _turn_signal() -> void:
	_put("ct_2", 60.0)
	await _cruise(80.0)
	var at := _along("ct_2")
	var ids := _stage([["sedan", "ct_2", 2, at + 15.0, 22.5], ["postvan", "ct_2", 2, at + 53.0, 15.0]])
	_main.traffic.core.call("direct", ids[1], 15.0, "")
	print("@@xe trước báo sang làn: ", await wait_for(func() -> bool: return _state(ids[0]).left_lamp, PATIENCE), " ", _state(ids[0]))
	await seconds(0.1)
	await _save("xi_nhan_sang")
	await wait_for(func() -> bool: return not _state(ids[0]).left_lamp, PATIENCE)
	await _save("xi_nhan_tat")


## Phố lúc trời tối, xe ngược chiều bật đèn, xe trước có đèn hậu.
func _night_street() -> void:
	_put("dai_lo_1", 60.0)
	_dark(true)
	_stage([["suv", "dai_lo_1", -1, 100.0, 9.0], ["hatchback", "dai_lo_1", -2, 122.0, 9.0], ["sedan", "dai_lo_1", -1, 150.0, 9.0], ["citybus", "dai_lo_1", 2, 112.0, 9.0],
		["minivan", "dai_lo_1", 1, 82.0, 9.0]])
	await seconds(1.0)
	await _save("dem_pho")
	_dark(false)


func _night_highway() -> void:
	_put("ct_2", 60.0)
	_dark(true)
	await _cruise(80.0)
	var at := _along("ct_2")
	_stage([["sedan", "ct_2", 2, at + 24.0, 22.0], ["postvan", "ct_2", 1, at + 45.0, 22.0], ["pickup", "ct_2", 2, at + 80.0, 22.0], ["suv", "ct_2", -1, at + 130.0, 25.0],
		["hatchback", "ct_2", -2, at + 220.0, 25.0], ["sedan", "ct_2", -1, at + 330.0, 25.0], ["citybus", "ct_2", 1, at + 160.0, 20.0]])
	await seconds(0.7)
	await _save("dem_cao_toc")
	_dark(false)


## Xe đi sau bật đèn, nhìn trong ba gương.
func _night_mirrors() -> void:
	_put("ct_2", 160.0)
	_dark(true)
	await _cruise(80.0)
	var at := _along("ct_2")
	_stage([["sedan", "ct_2", 2, at - 22.0, 22.0], ["suv", "ct_2", 1, at - 34.0, 22.0]])
	await seconds(0.7)
	await _save("dem_guong", true)
	_dark(false)


## Mọi loại xe nhìn gần, mọi đèn cùng bật, lúc trời tối: đèn nào nằm đúng mặt kính nào. Đuôi xe đang đạp phanh.
func _lamps_close() -> void:
	_put("dai_lo_1", 20.0)
	var kinds: Array = _main.traffic.core.call("kinds").map(func(k: Dictionary) -> String: return k.model)
	var cars := []
	for i in kinds.size():
		cars.append([kinds[i], "dai_lo_1", 1 + i % 2, 60.0 + 7.0 * i, 0.0])
	_dark(true)
	var ids := _stage(cars)
	await seconds(0.2)
	_main.traffic.running = false
	for id in ids:
		_main.traffic.cars()[id].get_child(1).lamps.show_lamps(7, true)
	for end: String in ["dau", "duoi"]:
		for i in ids.size():
			var body: Node3D = _main.traffic.cars()[ids[i]]
			for other in ids:
				_main.traffic.cars()[other].visible = other == ids[i]
			var way := -1.0 if end == "dau" else 1.0
			var half: float = _main.traffic.size_of(ids[i]).z / 2
			_above.look_at_from_position(body.transform * Vector3(1.6, 1.6, way * (half + 4.0)), body.transform * Vector3(0, 0.8, way * half))
			_above.make_current()
			await _save("den_%s_%s" % [end, kinds[i]])
	for other in ids:
		_main.traffic.cars()[other].visible = true
	_main.traffic.running = true
	_dark(false)


func _state(id: int) -> Dictionary:
	return _main.traffic.core.call("car", id)


## Trời tối thì xe người chơi cũng bật đèn cốt.
func _dark(on: bool) -> void:
	_main.surroundings.set_night(on)
	while _main.car.lights.state.low != on:
		_main.car.lights.press("headlamps")
		_main.car.lights.advance(0.0, _main.car.state, {})


func _pilot(kmh: float) -> NetPilot:
	var pilot := NetPilot.new(_main.path, _main.place.x, _main.signals, _main.traffic)
	pilot.top_kmh = kmh
	return pilot


func _node(id: String) -> Vector3:
	return _main.path.net.call("nodes").filter(func(n: Dictionary) -> bool: return n.id == id)[0].at


## Đặt xe người chơi đứng ở lý trình của đoạn; âm là tính từ cuối đoạn.
func _put(segment: String, along: float) -> void:
	var path: RefCounted = _main.path
	var i: int = path.segments.find(segment)
	var s: float = path.starts[i] + along if along >= 0.0 else path.starts[i + 1] + along
	var here: Vector3 = path.at(s, path.drive_x(s))
	var ahead: Vector3 = path.at(s + 2.0, path.drive_x(s + 2.0))
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	_main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()
	_main.camera.make_current()
	_main.camera.snap()


func _wait_for_light(segment: String, lane: int, color: String, left: float) -> void:
	while _main.signals.light_for(segment, lane, "straight").light != color or _main.signals.light_for(segment, lane, "straight").left < left:
		_main.signals.time += 0.5


## Xếp lại xe trên mạng, trong đó các xe [loại, đoạn, làn, mét tính từ đầu đoạn như `_put`, m/s] có trước. Trả id của chúng.
func _stage(cars: Array) -> Array[int]:
	var traffic: Node3D = _main.traffic
	var path: RefCounted = _main.path
	var ids: Array[int] = []
	traffic.staged = func() -> void:
		for c: Array in cars:
			# Tuyến bắt đầu mỗi đoạn ở mép nút, còn lõi đếm từ tâm nút, nên đổi qua chỗ trên bản đồ.
			var s: float = path.starts[path.segments.find(c[1])] + c[3]
			var on: Dictionary = path.net.call("locate", path.at(s, path.lane_x(s, c[2])), path.heading(s) + (PI if c[2] < 0 else 0.0))
			ids.append(traffic.core.call("place", c[0], on.segment, c[2], on.s, c[4]))
	traffic.restart()
	traffic.staged = Callable()
	return ids


func _save(file: String, mirrors := false) -> void:
	RenderingServer.render_loop_enabled = true
	await frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	if mirrors:
		for v: Viewport in _main.mirrors.viewports:
			v.get_texture().get_image().save_png("%s/%s_%s.png" % [_dir, file, v.name])
