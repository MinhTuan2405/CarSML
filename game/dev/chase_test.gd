extends "res://dev/camera_test.gd"
## Bảo vệ: V02-08 "không khung hình nào camera nằm trong vật cản hay trong thân xe; tốc độ và số đọc được".
## Camera sau xe, dùng cách xem từng khung hình của camera_test.gd.
## chase         tài xế máy lái hết tuyến có giao thông, đổi góc 20 lần ở cạnh cột đèn, dưới giá long môn, sát hộ lan;
##               tốc độ và số ở góc màn hình so với lõi ở mọi khung hình.
## chase_blocks  hình va chạm của cột, biển, cây: đúng chỗ, phần trên cao chỉ camera chạm, camera tránh được. Trong game hộ lan chặn camera trước
##               khi nó tới các cột này, nên bài này bỏ hộ lan đi để cột là thứ duy nhất chắn camera.

const Main_ := preload("res://main.gd")

## [lý trình, làn] đổi góc hai lần liền: ra ghế lái rồi trở lại. Làn 3 là làn dừng khẩn cấp, sát hộ lan.
## Cột đèn ở 20 + 40k m, giá long môn ở 640 và 2600 m.
const SWITCHES := [[580.0, 1], [636.0, 1], [820.0, 1], [1100.0, 1], [1380.0, 3], [1500.0, 3], [1700.0, 3], [2098.0, 1], [2300.0, 1], [2594.0, 1]]
const SWITCH_SECONDS := 0.9
const TIME_LIMIT := 200.0
const HYSTERESIS := 0.61

var _hud_wrong := 0
var _first_hud := ""
var _outside_frames := 0
var _gears := {}


func _run() -> void:
	if OS.get_cmdline_user_args()[-1] == "chase":
		await _check_route()
		await _check_hud_texts()
	else:
		_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
		for t: Node in _main.traffic.get_children():
			t.collision_layer = 0
		_main.stream.load_everything()
		await _check_shapes()
		_main.find_child("Barriers", true, false).collision_layer = 0
		_walls = false
		await _check_parked_by_poles()
		await _check_passing_poles()


func _look_at_frame(name_of_step: String) -> void:
	super(name_of_step)
	_look_at_hud()


func _look_at_hud() -> void:
	var hud: CanvasLayer = _main.hud
	var state: Dictionary = _car.state
	if hud.drive.is_visible_in_tree() == _camera.in_cabin:
		_note_hud("hiện=%s khi in_cabin=%s" % [hud.drive.visible, _camera.in_cabin])
	if _camera.in_cabin:
		return
	_outside_frames += 1
	_gears[hud.gear.text] = true
	var gear := str(state.selector)
	if state.gear > 0:
		gear = str(state.gear) if state.manual else gear + str(state.gear)
	if absf(hud.speed.text.to_int() - absf(state.speed_kmh)) > HYSTERESIS or hud.gear.text != gear:
		_note_hud("màn hình %s %s, lõi %.2f %s" % [hud.speed.text, hud.gear.text, state.speed_kmh, gear])


func _note_hud(text: String) -> void:
	_hud_wrong += 1
	if _first_hud == "":
		_first_hud = text


func _check_route() -> void:
	var pilot := Autopilot.new(_main.path, _main.traffic)
	_car.driver = pilot
	_press_c()
	var left := SWITCHES.duplicate()
	var switched := 0
	var back_at := INF
	var t := 0.0
	var near_rail := INF
	while not _main.has_arrived and t < TIME_LIMIT:
		await frames(1)
		t += 1.0 / 60
		_look_at_frame("s=%.0f" % _main.place.x)
		near_rail = minf(near_rail, _main.path.rail_face - _main.place.y - 0.94)
		if not left.is_empty():
			# Sang làn sớm để tới chỗ đổi góc thì đã ở đúng làn.
			# Từng làn một, để không lạng quá đà vào hộ lan.
			if absf(_main.place.y - _main.path.lane_center(pilot.lane)) < 0.3:
				pilot.lane = move_toward(pilot.lane, left[0][1], 1)
			pilot.target_kmh = 70.0 if left[0][1] == 3 else 90.0
			if _main.place.x >= left[0][0]:
				left.pop_front()
				_press_c()
				switched += 1
				back_at = t + SWITCH_SECONDS
		if t >= back_at:
			back_at = INF
			_press_c()
			switched += 1
	print("[DRIVE] %.0f s, %d khung hình ở sau xe, số đã qua %s, hông xe cách hộ lan gần nhất %.2f m, sai chữ: %s" % [t, _outside_frames, _gears.keys(), near_rail, _first_hud])
	check("reaches_finish", _main.has_arrived, true)
	check("switches", switched, 20)
	check("mostly_behind_car", _outside_frames > t * 60 * 0.8, true)
	check("drove_close_to_rail", near_rail < 1.5, true)
	check("hud_matches_core", _hud_wrong, 0)
	_report("route")


## Chữ ở P, R, N, S, số tay, số sàn, máy tắt, chết máy.
func _check_hud_texts() -> void:
	var sim: Object = _car._sim
	_car.driver = null
	_main.set_process(false)
	_car.reset(_main.path.upright(1500.0, _main.path.lane_center(1)))
	_camera.snap()
	_gears.clear()
	sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
	for gear: String in ["P", "R", "N", "D", "S"]:
		sim.call("request_gear", gear)
		await seconds(0.5)
		_look_at_hud()
		check("hud_shows_%s" % gear, _main.hud.gear.text.left(1), gear)
	# Tắt hỗ trợ trước, không thì xe số sàn tự nổ máy.
	_car.set_aids({})
	check("loads_manual_car", _car.use_vehicle("sedan_d_mt"), "")
	await frames(3)
	check("hud_shows_engine_off", _main.hud.engine.text, "Máy tắt")
	# Nổ máy, vào số 1, nhả côn đột ngột khi đang phanh (côn chỉ có tác dụng từ lần `set_input` kế tiếp) thì chết máy.
	sim.call("set_clutch", 1.0)
	sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
	sim.call("press_start")
	await seconds(3.0)
	check("hud_clears_engine_text", _main.hud.engine.text, "")
	sim.call("request_gear", "1")
	await seconds(0.8)
	_look_at_hud()
	check("hud_shows_manual_gear", _main.hud.gear.text, "1")
	sim.call("set_clutch", 0.0)
	sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
	await seconds(1.5)
	check("hud_shows_stall", _main.hud.engine.text, "Chết máy")
	check("hud_texts_match_core", [_hud_wrong, _first_hud], [0, ""])


## Mỗi loại vật có hình đúng chỗ vẽ: cột ở cả lớp của camera lẫn lớp xe va vào, mặt biển trên cao chỉ ở lớp của camera.
func _check_shapes() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var p: Object = _main.path
	var places := {
		"lamp": p.upright(820.0, 0, 1.5).origin, "last_lamp": p.upright(3500.0, 0, 1.5).origin,
		"gantry_left": p.upright(640.0, 0, 3.0).origin, "gantry_right": p.upright(2600.0, p.edge + 1.0, 1.5).origin,
		"gantry_sign": p.upright(640.0, p.inner_line + p.lane_width, 6.9).origin + p.upright(640.0, 0).basis.z * 0.25,
		"board": p.upright(2100.0, p.edge + 1.8, 2.9).origin + p.upright(2100.0, 0).basis.z * 0.1,
	}
	var space := _car.get_world_3d().direct_space_state
	var point := PhysicsPointQueryParameters3D.new()
	for what: String in places:
		var found := []
		for mask: int in [Layers.CAMERA_ONLY, SOLID]:
			point.collision_mask = mask
			point.position = places[what]
			found.append(space.intersect_point(point, 1).size())
		check("shape_%s" % what, found, [1, 0] if what in ["gantry_sign", "board"] else [1, 1])
	# Thân cây: so với chỗ đặt trong lưới cây gần đang vẽ.
	var trunks := 0
	var missing := 0
	for n: Node in _main.find_children("*", "MultiMeshInstance3D", true, false):
		if n.layers == Layers.DETAIL and n.visibility_range_end == Main_.Roadside.TREE_NEAR and n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			for i in n.multimesh.instance_count:
				trunks += 1
				point.collision_mask = SOLID
				point.position = n.multimesh.get_instance_transform(i) * Vector3(0, 2, 0)
				missing += int(space.intersect_point(point, 1).is_empty())
	var shapes := 0
	for n: StaticBody3D in _main.find_children("*", "StaticBody3D", true, false):
		shapes += n.get_shape_owners().size() if n.collision_layer & Layers.CAMERA_ONLY else 0
	print("[DRIVE] %d thân cây gần đường, %d hình va chạm cho camera" % [trunks, shapes])
	check("tree_trunks_have_shapes", [trunks > 500, missing], [true, 0])


## Đỗ cạnh cột ở dải phân cách, xoay camera quanh xe qua cột, nhiều chỗ đứng.
func _check_parked_by_poles() -> void:
	_press_c()
	for s: float in [640.0, 820.0]:
		for offset: float in [-3.0, 0.0, 3.0]:
			for x: float in [1.6, 3.4]:
				_car.driver = null
				_car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
				_car.reset(_main.path.upright(s + offset, x))
				_main._track()
				_camera.snap()
				await frames(2)
				_has_last = false
				_move = Vector3.ZERO
				var id := "cột ở %.0f, xe lệch %.0f, cách %.1f" % [s, offset, x]
				for code: Key in [KEY_COMMA, KEY_SLASH, KEY_PERIOD]:
					key(code, true)
					await _watch(1.2, id)
					key(code, false)
					await _watch(0.8, id)
	_report("parked_by_poles")


## Nhìn sang phải khi chạy dọc dải phân cách thì camera ở phía dải phân cách: cứ 40 m một cột đèn lướt qua giữa xe và camera.
func _check_passing_poles() -> void:
	for kmh: float in [50.0, 100.0]:
		_car.reset(_main.path.upright(700.0, _main.path.lane_center(1)))
		_main._track()
		_camera.snap()
		var pilot := Autopilot.new(_main.path, null)
		pilot.target_kmh = kmh
		_car.driver = pilot
		await wait_for(func() -> bool: return _car.state.speed_kmh > kmh - 3.0, 30.0)
		key(KEY_PERIOD, true)
		_has_last = false
		_move = Vector3.ZERO
		await _watch(8.0, "lướt qua cột ở %.0f km/h" % kmh)
		key(KEY_PERIOD, false)
		await _watch(1.0, "thôi nhìn")
		_report("passing_poles_at_%d" % kmh)
