extends "res://dev/test_steps.gd"
## Bảo vệ: V02-07 "cần số ở đúng vị trí từng số", tiếng vào số và nghiến số.
## Tiếng hộp số và cần số trong cabin, lái bằng phím thật trên bãi phẳng: mỗi sự kiện của lõi phát đúng một tiếng, đúng khung hình đó;
## cần số đi theo rãnh tới đúng ô. Đếm số lần phát, không đo âm thanh (tools/record_car_audio.sh gearbox đo).

const Main := preload("res://main.tscn")
const Shifter := preload("res://player/shifter.gd")

const FIELD := Vector3(0, 400, 0)
const GAS := KEY_W
const BRAKE := KEY_S
const CLUTCH := KEY_CTRL
const UP := KEY_E
const DOWN := KEY_Q
const START := KEY_X

var _main: Node3D
var _car: Node3D
var _count := {}
## Theo dõi mọi khung hình: tiếng phát sai lúc, cần nhảy cóc, cần cắt ngang rãnh.
var _late := 0
var _biggest_step := 0.0
var _off_track := 0
var _last := {}


func _ready() -> void:
	Settings.set_value("gearbox", "manual")
	for id: String in ["aid_clutch", "aid_start", "aid_stall", "aid_hill", "aid_shift"]:
		Settings.set_value(id, false)
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_main.set_process(false)
	_main.keyboard.gear_assist = false
	add_flat_ground(FIELD)
	await frames(3)
	_car = _main.car
	get_tree().process_frame.connect(_watch)
	_place()
	await _check_grind()
	await _check_every_manual_gear()
	await _check_stall()
	await _check_wrong_gear_at_speed()
	await _check_automatic()
	check("sounds_play_in_the_frame_of_the_event", _late, 0)
	check("lever_moves_smoothly_along_the_gate", [_biggest_step < 1.0, _off_track], [true, 0])
	print("[DRIVE] cần số: bước dài nhất trong một khung hình %.2f ô" % _biggest_step)
	finish()


func _place() -> void:
	_car.reset(Transform3D(Basis(), FIELD))
	_main.keyboard.release()
	_last.clear()
	_mark()


## Chạy đầu mỗi khung hình, nên thấy kết quả trọn vẹn của khung hình trước.
func _watch() -> void:
	var s: Dictionary = _car.state
	var now := {"manual": s.manual, "gear": s.gear, "selector": s.selector, "grinds": s.grinds, "engine": s.engine, "sounds": _sounds(), "at": _car.shifter.at}
	if not _last.is_empty() and _last.manual == s.manual:
		var moved: bool = now.gear != _last.gear if s.manual else now.selector != _last.selector
		var expected := {
			"starts": int(now.engine == "cranking" and _last.engine != "cranking"), "shifts": int(moved),
			"grinds": now.grinds - _last.grinds, "stalls": int(now.engine == "stalled" and _last.engine != "stalled"),
		}
		for key: String in expected:
			_late += int(now.sounds[key] - _last.sounds[key] != expected[key])
		_biggest_step = maxf(_biggest_step, now.at.distance_to(_last.at))
		# Đang sang cột thì phải ở gần hàng ngang.
		if absf(now.at.x - _last.at.x) > 0.05 and absf(now.at.y - (0.0 if s.manual else -1.0)) > 0.9:
			_off_track += 1
	_last = now


func _sounds() -> Dictionary:
	var g: GearboxAudio = _car.gearbox_audio
	return {"starts": _car.audio.starts_played, "shifts": g.shifts_played, "grinds": g.grinds_played, "stalls": g.stalls_played}


func _mark() -> void:
	_count = _sounds()


## Số tiếng đã phát từ lần `_mark` trước: [đề, vào số, nghiến, chết máy].
func _played() -> Array:
	var now := _sounds()
	var out := ["starts", "shifts", "grinds", "stalls"].map(func(k: String) -> int: return now[k] - _count[k])
	_mark()
	return out


func _lever_at(slot: Vector2) -> bool:
	return _car.shifter.at.distance_to(slot) < 0.01


func _start_engine() -> void:
	key(CLUTCH, true)
	await seconds(0.3)
	await tap(START)
	await wait_for(func() -> bool: return _car.state.engine == "running", 3.0)
	await seconds(0.5)


func _check_grind() -> void:
	await tap(UP)
	await seconds(0.6)
	check("engine_off_gear_refused_silently", [_car.state.gear, _played()], [0, [0, 0, 0, 0]])
	await _start_engine()
	key(CLUTCH, false)
	await seconds(0.5)
	check("starter_heard_once", _played(), [1, 0, 0, 0])
	# Bàn phím xin lại số ở mọi khung hình trong 0,35 giây: vẫn chỉ một tiếng nghiến.
	await tap(UP)
	await seconds(0.8)
	check("no_clutch_grinds_once", [_car.state.gear, _car.state.refusal, _played(), _lever_at(Shifter.NEUTRAL)], [0, "clutch", [0, 0, 1, 0], true])
	await tap(UP)
	await seconds(0.8)
	check("second_try_grinds_again", _played(), [0, 0, 1, 0])
	Settings.set_value("aid_clutch", true)
	await tap(UP)
	await seconds(0.5)
	check("auto_clutch_never_grinds", [_car.state.gear, _played()], [1, [0, 1, 0, 0]])
	await tap(DOWN)
	Settings.set_value("aid_clutch", false)
	await seconds(0.5)
	check("back_to_neutral", [_car.state.gear, _played(), _lever_at(Shifter.NEUTRAL)], [0, [0, 1, 0, 0], true])


func _check_every_manual_gear() -> void:
	key(BRAKE, true)
	key(CLUTCH, true)
	await seconds(0.3)
	for gear: int in [1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1, 0, -1]:
		await tap(UP if gear > _car.state.gear else DOWN)
		await seconds(0.5)
		check("lever_in_%d" % gear, [_car.state.gear, _lever_at(Shifter.MANUAL.get(gear, Shifter.NEUTRAL)), _played()], [gear, true, [0, 1, 0, 0]])
	await tap(UP)
	await seconds(0.4)
	key(BRAKE, false)
	key(CLUTCH, false)
	_mark()


func _check_stall() -> void:
	key(CLUTCH, true)
	await seconds(0.3)
	await tap(UP)
	await seconds(0.3)
	key(CLUTCH, false)
	await wait_for(func() -> bool: return _car.state.engine == "stalled", 3.0)
	await seconds(1.0)
	check("stall_heard_once", [_car.state.engine, _played()], ["stalled", [0, 1, 0, 1]])
	await _start_engine()
	check("restart_heard_once", _played(), [1, 0, 0, 0])
	await tap(START)
	await seconds(0.3)
	check("switching_off_is_not_a_stall", [_car.state.engine, _played()], ["off", [0, 0, 0, 0]])
	key(CLUTCH, false)


func _check_wrong_gear_at_speed() -> void:
	_place()
	await _start_engine()
	await tap(UP)
	await seconds(0.2)
	key(GAS, true)
	await seconds(0.3)
	key(CLUTCH, false)
	await wait_for(func() -> bool: return _car.state.speed_kmh > 30.0, 12.0)
	for gear in [2, 3]:
		key(GAS, false)
		key(CLUTCH, true)
		await seconds(0.2)
		await tap(UP)
		await seconds(0.1)
		key(CLUTCH, false)
		key(GAS, true)
		await wait_for(func() -> bool: return _car.state.speed_kmh > 25.0 + 25.0 * gear, 12.0)
	check("clean_shifts_do_not_grind", [_car.state.gear, _played()], [3, [1, 3, 0, 0]])
	key(GAS, false)
	key(CLUTCH, true)
	await seconds(0.2)
	print("[DRIVE] về số sai ở %.0f km/h" % _car.state.speed_kmh)
	await tap(DOWN)
	await seconds(0.3)
	check("third_to_second_is_clean", [_car.state.gear, _played()], [2, [0, 1, 0, 0]])
	await tap(DOWN)
	await seconds(0.3)
	check("first_gear_at_speed_grinds", [_car.state.gear, _played()], [1, [0, 1, 1, 0]])
	await tap(DOWN)
	await seconds(0.3)
	check("neutral_is_clean", [_car.state.gear, _played()], [0, [0, 1, 0, 0]])
	await tap(DOWN)
	await seconds(0.8)
	check("reverse_while_moving_grinds", [_car.state.gear, _car.state.refusal, _played()], [0, "moving", [0, 0, 1, 0]])
	key(CLUTCH, false)


func _check_automatic() -> void:
	Settings.set_value("gearbox", "auto")
	await frames(3)
	check("switching_gearbox_is_silent", [_car.state.selector, _lever_at(Shifter.AUTO.P), _played()], ["P", true, [0, 0, 0, 0]])
	if _car.state.engine != "running":
		key(BRAKE, true)
		await seconds(0.3)
		await tap(START)
		await seconds(1.5)
	await tap(KEY_4)
	await seconds(0.3)
	_mark()
	key(BRAKE, true)
	await seconds(0.3)
	for c: Array in [[KEY_2, "R"], [KEY_3, "N"], [KEY_4, "D"], [KEY_4, "S"], [KEY_4, "D"], [KEY_1, "P"], [KEY_4, "D"]]:
		if _car.state.selector == c[1]:
			continue
		await tap(c[0])
		await seconds(0.4)
		check("lever_in_%s" % c[1], [_car.state.selector, _lever_at(Shifter.AUTO[c[1]]), _played()], [c[1], true, [0, 1, 0, 0]])
	key(BRAKE, false)
	key(GAS, true)
	await wait_for(func() -> bool: return _car.state.gear >= 3, 15.0)
	check("own_shifts_of_the_automatic_are_silent", [_car.state.gear >= 3, _lever_at(Shifter.AUTO.D), _played()], [true, true, [0, 0, 0, 0]])
	await tap(UP)
	await seconds(0.4)
	check("lever_in_M", [_car.state.selector, _lever_at(Shifter.AUTO.M), _played()], ["M", true, [0, 1, 0, 0]])
	key(GAS, false)
	if _car.model:
		var auto: Node3D = _car.model.find_child("ShiftAuto", true, false)
		var manual: Node3D = _car.model.find_child("ShiftManual", true, false)
		check("only_the_automatic_lever_is_visible", [auto.visible, manual.visible], [true, false])
	_place()
	await seconds(0.5)
	check("reset_is_silent", [_car.state.selector, _lever_at(Shifter.AUTO.P), _played()], ["P", true, [0, 0, 0, 0]])
