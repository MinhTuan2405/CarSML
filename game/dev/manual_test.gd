extends "res://dev/test_steps.gd"
## Bảo vệ: V02-02 "đề-pa đúng thì đi, nhả côn nhanh thì chết máy".
## Xe số sàn lái bằng phím thật, trên bãi phẳng: đề-pa đúng thì đi, nhả côn nhanh thì chết máy, đề lại rồi đi tiếp. Cả đồng hồ, tiếng
## máy và câu nhắc phải theo trạng thái máy. Rồi tới các hỗ trợ và việc đổi hộp số trong cài đặt.

const Main := preload("res://main.tscn")

const FIELD := Vector3(0, 400, 0)
const AIDS := ["aid_clutch", "aid_start", "aid_stall", "aid_hill", "aid_shift"]
const GAS := KEY_W
const BRAKE := KEY_S
const CLUTCH := KEY_CTRL
const UP := KEY_E
const DOWN := KEY_Q
const START := KEY_X

var _main: Node3D
var _car: Node3D


func _ready() -> void:
	# Chỉ đổi trong bộ nhớ: bài này không gọi Settings.start nên không đụng tới cài đặt đã lưu.
	Settings.set_value("gearbox", "manual")
	_set_aids(false)
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_main.set_process(false)
	add_flat_ground(FIELD)
	await frames(3)
	_car = _main.car
	_place()
	check("settings_choose_the_manual_car", [_car.vehicle, _car.state.manual, _car.state.engine], ["sedan_d_mt", true, "off"])
	check("hud_line_is_for_the_manual_car", _main.hud.keys.text().contains("Ctrl: Côn") and not _main.hud.keys.text().contains("P R N D"), true)
	await _check_start_and_move_off()
	await _check_stall_and_recover()
	await _check_shifting()
	await _check_aids()
	await _check_automatic()
	finish()


func _set_aids(on: bool, but: Array = []) -> void:
	for id: String in AIDS:
		Settings.set_value(id, on != (id in but))


func _place() -> void:
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()


func _hint() -> String:
	return _main.hint.label.text if _main.hint.label.visible else ""


func _start_engine() -> void:
	key(CLUTCH, true)
	await seconds(0.3)
	await tap(START)
	await wait_for(func() -> bool: return _car.state.engine == "running", 3.0)
	await seconds(0.6)


## Đề-pa như người thật: giữ côn, vào số 1, giữ ga, nhả côn. Trả vòng tua thấp nhất, cú giật mạnh nhất
## (gia tốc lúc côn còn trượt, m/s²) và câu nhắc đầu tiên hiện ra.
func _move_off(gas: bool) -> Dictionary:
	key(CLUTCH, true)
	await seconds(0.3)
	if _car.state.gear != 1:
		await tap(UP)
		await seconds(0.2)
	if gas:
		key(GAS, true)
		await seconds(0.4)
	key(CLUTCH, false)
	await frames(2)
	var out := {"rpm": INF, "jerk": 0.0, "hint": ""}
	var last: float = _car.state.speed
	for i in 240:
		await frames(1)
		out.rpm = minf(out.rpm, _car.state.rpm)
		if _car.state.clutch_grip < 1.0 or _car.state.engine != "running" or not gas:
			out.jerk = maxf(out.jerk, (_car.state.speed - last) * 60.0)
		if out.hint == "":
			out.hint = _hint()
		last = _car.state.speed
	return out


func _check_start_and_move_off() -> void:
	key(GAS, true)
	await seconds(0.5)
	check("gas_with_engine_off_explains", _hint(), "Máy chưa nổ. Giữ côn (Ctrl) rồi nhấn X để nổ máy")
	key(GAS, false)
	check("dashboard_says_engine_off", [_car.dashboard.reading().engine_text, _car.audio.is_engine_running()], ["Máy tắt", false])
	await _start_engine()
	key(CLUTCH, false)
	await seconds(0.5)
	check("ctrl_and_x_start_the_engine", [_car.state.engine, _car.dashboard.reading().engine_text, _car.audio.is_engine_running()], ["running", "", true])
	await tap(UP)
	await seconds(0.6)
	check("gear_refused_without_clutch", [_car.state.gear, "Giữ côn" in _hint()], [0, true])
	var m := await _move_off(true)
	print("[DRIVE] đề-pa đúng: vòng tua thấp nhất %.0f, giật %.1f m/s², sau 4 s %.1f km/h" % [m.rpm, m.jerk, _car.state.speed_kmh])
	check("good_start_moves_off", [_car.state.engine, _car.state.gear, _car.state.speed_kmh > 15.0, m.rpm > 700.0, m.jerk < 4.5], ["running", 1, true, true, true])
	check("dashboard_shows_gear_1", _car.dashboard.reading().gear_text, "1")
	key(GAS, false)


func _check_stall_and_recover() -> void:
	key(BRAKE, true)
	await seconds(4.0)
	key(BRAKE, false)
	check("braking_to_a_stop_in_gear_stalls", [_car.state.engine, absf(_car.state.speed) < 0.05], ["stalled", true])
	_place()
	await _start_engine()
	var m := await _move_off(false)
	print("[DRIVE] nhả côn nhanh: giật %.1f m/s², máy %s, câu nhắc: %s" % [m.jerk, _car.state.engine, m.hint])
	check("dumped_clutch_jerks_and_stalls", [_car.state.engine, m.jerk > 6.0, absf(_car.state.speed) < 0.05], ["stalled", true, true])
	check("stall_is_shown_and_heard", [m.hint.begins_with("Chết máy"), _car.dashboard.reading().engine_text, _car.audio.is_engine_running()], [true, "Chết máy", false])
	await _start_engine()
	m = await _move_off(true)
	check("restarts_and_drives_on", [_car.state.engine, _car.state.speed_kmh > 15.0], ["running", true])


## Đang chạy số 1 và giữ ga.
func _check_shifting() -> void:
	for gear in [2, 3]:
		key(GAS, false)
		key(CLUTCH, true)
		await seconds(0.15)
		await tap(UP)
		await seconds(0.1)
		key(CLUTCH, false)
		key(GAS, true)
		await seconds(3.0)
		check("shifts_into_%d" % gear, [_car.state.gear, _car.state.engine, _car.state.clutch_grip], [gear, "running", 1.0])
	check("speeds_up_through_the_gears", _car.state.speed_kmh > 45.0, true)
	key(GAS, false)
	key(CLUTCH, true)
	key(BRAKE, true)
	await seconds(4.0)
	for i in 4:
		await tap(DOWN)
		await seconds(0.1)
	key(BRAKE, false)
	check("lever_goes_down_to_reverse", [_car.state.gear, _car.state.selector, _car.dashboard.reading().gear_text], [-1, "R", "R"])
	key(GAS, true)
	await seconds(0.4)
	key(CLUTCH, false)
	await seconds(3.0)
	check("reverses", [_car.state.engine, _car.state.speed_kmh < -5.0], ["running", true])
	key(GAS, false)
	key(BRAKE, true)
	key(CLUTCH, true)
	await seconds(2.0)
	key(BRAKE, false)
	key(CLUTCH, false)


func _check_aids() -> void:
	# Chỉ chống chết máy.
	_set_aids(false, ["aid_stall"])
	_place()
	await _start_engine()
	await _move_off(false)
	check("anti_stall_survives_a_dump", [_car.state.engine, _car.state.speed_kmh > 4.0], ["running", true])
	# Kiểu "Người mới": không cần đụng tới côn.
	_set_aids(true, ["aid_shift"])
	_place()
	await seconds(0.3)
	check("auto_start_has_engine_running", _car.state.engine, "running")
	key(GAS, true)
	await seconds(0.5)
	check("neutral_is_explained", _hint().begins_with("Đang ở mo"), true)
	await tap(UP)
	await seconds(3.0)
	check("auto_clutch_moves_off", [_car.state.gear, _car.state.speed_kmh > 15.0], [1, true])
	await tap(UP)
	await seconds(2.0)
	check("auto_clutch_shifts", [_car.state.gear, _car.state.engine], [2, "running"])
	key(GAS, false)
	key(BRAKE, true)
	await seconds(5.0)
	check("auto_clutch_stops_without_stalling", [_car.state.engine, absf(_car.state.speed) < 0.05], ["running", true])
	key(BRAKE, false)
	# Thêm tự sang số: lái như số tự động.
	_set_aids(true)
	_place()
	key(GAS, true)
	await seconds(8.0)
	check("simple_gearbox_drives_with_gas_alone", [_car.state.gear >= 2, _car.state.speed_kmh > 50.0], [true, true])
	key(GAS, false)


## Đổi sang số tự động lúc đang chạy: xe đứng tại chỗ, rồi thử S và tự chọn số.
func _check_automatic() -> void:
	_main.keyboard.gear_assist = false
	await frames(2)
	var at: Vector3 = _car.position
	Settings.set_value("gearbox", "auto")
	await frames(2)
	check("switching_gearbox_stops_in_place", [_car.vehicle, _car.state.manual, _car.state.selector, _car.position.distance_to(at) < 1.0, absf(_car.state.speed) < 0.1], ["sedan_d", false, "P", true, true])
	check("hud_line_is_for_the_automatic_car", _main.hud.keys.text().contains("1 2 3 4: P R N D"), true)
	key(BRAKE, true)
	await seconds(0.6)
	await tap(KEY_4)
	check("d_is_d", _car.state.selector, "D")
	await tap(KEY_4)
	check("d_again_is_sport", [_car.state.selector, _car.dashboard.reading().gear_text], ["S", "S1"])
	await tap(KEY_4)
	check("d_again_is_d", _car.state.selector, "D")
	key(BRAKE, false)
	key(GAS, true)
	await wait_for(func() -> bool: return _car.state.speed_kmh > 60.0, 15.0)
	var gear: int = _car.state.gear
	await tap(UP)
	check("e_takes_over_the_gears", [_car.state.selector, _car.state.gear], ["M", gear + 1])
	await tap(DOWN)
	check("q_goes_down", _car.state.gear, gear)
	await tap(KEY_1)
	await seconds(0.6)
	check("park_refused_while_moving", [_car.state.selector, _hint()], ["M", "Dừng hẳn xe rồi mới vào được số P"])
	key(GAS, false)
