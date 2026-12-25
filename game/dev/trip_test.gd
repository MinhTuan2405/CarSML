extends "res://dev/test_steps.gd"
## Bảo vệ: V03-07 "thoát giữa đường, mở lại đúng vị trí và trạng thái xe"; mục 44.
## Lưu chuyến đi trong cảnh chơi thật: lái tới giữa tuyến, lưu, bỏ cả cảnh, dựng lại từ file, so trạng thái, chạy tiếp trùng với xe
## không dừng, rồi lái tới đích. Kèm xe số sàn và file hỏng. Phần menu ở trip_menu_test.gd, mạng đường có nút giao ở net_trip_test.gd.
## File lưu nằm ở thư mục tạm riêng, xóa khi xong, không đụng user:// của máy.

const Main := preload("res://main.tscn")
const TripSave := preload("res://system/trip_save.gd")
const Autopilot := preload("res://dev/autopilot.gd")
const ManualPilot := preload("res://dev/manual_pilot.gd")
const MIDDLE := 1500.0
const LIMIT := 150.0


## Giữ nguyên bàn đạp và vô lăng, để hai lần chạy nhận cùng một đầu vào mỗi khung hình.
class Steady:
	func drive(_car: Node3D, _delta: float) -> Dictionary:
		return {"throttle": 0.4, "brake": 0.0, "steer": 0.01, "handbrake": 0.0, "gear": ""}


var _folder := OS.get_temp_dir().path_join("carsml-trip-%d" % OS.get_process_id())
## File đường và tuyến của cảnh; rỗng là tuyến đầu tiên.
var _road := "cao_toc_mau"
var _route := ""
var _main: Node3D
var _trips: TripSave


func _ready() -> void:
	await _open()
	if _main.error == "":
		await _automatic()
		await _manual()
		await _broken()
	await _close()
	_clean()
	finish()


func _clean() -> void:
	for file in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder.path_join(file))
	DirAccess.remove_absolute(_folder)
	check("test_leaves_no_files", DirAccess.dir_exists_absolute(_folder), false)


func _open() -> void:
	_main = Main.instantiate()
	_main.road = _road
	_main.route = _route
	add_child(_main)
	check("scene_opens", _main.error, "")
	_trips = TripSave.new(_folder)
	add_child(_trips)
	_trips.setup(_main)
	await frames(3)


func _close() -> void:
	_trips.free()
	_main.free()
	await frames(5)


func _files() -> Array:
	return Array(DirAccess.get_files_at(_folder)) if DirAccess.dir_exists_absolute(_folder) else []


## Điều phải còn nguyên sau khi mở lại.
func _picture() -> Dictionary:
	var s: Dictionary = _main.car.state
	var l: Dictionary = _main.car.lights.state
	return {
		"at": _main.car.transform, "speed": s.speed_kmh, "velocity": s.velocity, "rpm": s.rpm, "wheels": s.wheel_speed, "fuel": s.fuel_l,
		"odometer": s.distance_m, "seconds": _main.seconds, "distance": _trips.distance,
		"switches": [_main.car.vehicle, s.selector, s.gear, s.engine, l.headlamps, l.high, l.turn, l.hazard, l.wiper_mode],
	}


func _compare(what: String, now: Dictionary, then: Dictionary) -> void:
	var a: Transform3D = now.at
	var b: Transform3D = then.at
	var off := a.origin.distance_to(b.origin)
	# Không dùng góc giữa hai quaternion: với số 32 bit, hai hướng giống hệt nhau cũng ra 0,04 độ.
	var turned := rad_to_deg(maxf(a.basis.z.distance_to(b.basis.z), a.basis.x.distance_to(b.basis.x)))
	print("[DRIVE] %s: lệch %.3f mm, hướng lệch %.5f độ, tốc độ %.4f và %.4f km/h, %s" % [what, off * 1000.0, turned, now.speed, then.speed, now.switches])
	check(what + "_position_within_1cm", off < 0.01, true)
	check(what + "_heading", turned < 0.01, true)
	check(what + "_speed", absf(now.speed - then.speed) < 0.01 and now.velocity.distance_to(then.velocity) < 0.01, true)
	check(what + "_engine_and_wheels", absf(now.rpm - then.rpm) < 1.0 and absf(now.wheels[0] - then.wheels[0]) < 0.01, true)
	check(what + "_fuel_and_distance", absf(now.fuel - then.fuel) < 1e-4 and absf(now.odometer - then.odometer) < 0.01, true)
	check(what + "_switches", now.switches, then.switches)


func _automatic() -> void:
	check("no_trip_at_first", [_trips.saved, _trips.broken], [{}, false])
	_trips.begin()
	_trips.save()
	check("standing_at_start_is_not_a_trip", _files(), [])
	_main.car.driver = Autopilot.new(_main.path, _main.traffic)
	for control: String in ["headlamps", "headlamps", "high", "wiper", "wiper"]:
		_main.car.lights.press(control)
	check("reaches_middle", await wait_for(func() -> bool: return _main.place.x > MIDDLE, LIMIT), true)
	print("[DRIVE] tự lưu %d lần trong %.0f giây, luồng chính bận %d µs ở lần cuối" % [_trips.saves, _main.seconds, _trips.last_usec])
	check("autosaves_every_30_seconds", _trips.saves, int(_main.seconds / TripSave.PERIOD))
	check("autosave_on_disk", "trip.json" in _files(), true)
	_main.car.lights.press("turn_left")
	await frames(10)
	_main.car.driver = Steady.new()
	await frames(5)
	_trips.save()
	var then := _picture()
	print("[DRIVE] lưu chờ ghi xong: %.1f ms" % (_trips.last_usec / 1000.0))
	check("saved_while_driving_fast", then.speed > 40.0, true)
	await seconds(2)
	var later := _picture()

	await _close()
	await _open()
	check("trip_is_found", [_trips.saved.get("route"), _trips.saved.get("moving"), _trips.broken], ["Cao tốc mẫu", true, false])
	check("resumes", _trips.resume(), true)
	_main.car.driver = Steady.new()
	_compare("reopened", _picture(), then)
	check("trip_time_and_length_kept", [_main.seconds, _trips.distance], [then.seconds, then.distance])
	check("place_on_route_found", _main.place.x > MIDDLE, true)
	var gap: float = _main.traffic.gap_ahead(_main.place.x, _main.place.y, 1.0, 2.5).gap
	check("no_car_on_top_of_player", gap > 5.0, true)
	await seconds(2)
	_compare("two_seconds_later", _picture(), later)

	_main.car.driver = Autopilot.new(_main.path, _main.traffic)
	check("drives_on_to_the_finish", await wait_for(func() -> bool: return _main.has_arrived, LIMIT), true)
	print("[DRIVE] tới đích sau %.0f giây, %.0f m tính cả phần trước khi lưu" % [_main.seconds, _trips.distance])
	check("whole_trip_counted", absf(_trips.distance - (_main.path.finish - _main.path.start)) < 30.0, true)
	await frames(2)
	check("finished_trip_is_deleted", _files(), [])
	_trips.save()
	check("nothing_saved_after_the_finish", _files(), [])
	_main.restart()
	check("next_run_is_a_new_trip", [_trips.state, _trips.distance], [TripSave.State.DRIVING, 0.0])


## Lưu bằng xe số sàn lúc đang cắt côn; trong menu người chơi đổi sang số tự động rồi tiếp tục: xe của chuyến thắng.
func _manual() -> void:
	Settings.set_value("gearbox", "manual")
	check("manual_car_loaded", _main.car.vehicle, "sedan_d_mt")
	_main.restart()
	_main.car.driver = ManualPilot.new(Autopilot.new(_main.path, _main.traffic))
	var shifting := func() -> bool: return _main.car.state.gear >= 3 and _main.car.state.clutch_grip < 0.5
	check("manual_reaches_third_gear", await wait_for(shifting, 60.0), true)
	_trips.leave()
	var then := _picture()
	_main.restart()
	Settings.set_value("gearbox", "auto")
	await frames(5)
	check("manual_resumes", _trips.resume(), true)
	_compare("manual", _picture(), then)
	check("setting_follows_the_trip", Settings.value("gearbox"), "manual")
	_main.car.driver = ManualPilot.new(Autopilot.new(_main.path, _main.traffic))
	await seconds(5)
	check("manual_drives_on", _main.car.state.speed_kmh > 20.0 and _main.car.state.engine == "running", true)
	# Đổi hộp số giữa chuyến thì đồng hồ của xe về 0 nhưng chuyến vẫn đếm tiếp.
	var before: float = _trips.distance
	Settings.set_value("gearbox", "auto")
	_main.car.driver = Autopilot.new(_main.path, _main.traffic)
	await seconds(5)
	check("distance_survives_gearbox_change", _trips.distance > before and _main.car.state.distance_m < _trips.distance, true)


func _broken() -> void:
	_trips.save()
	_trips.save()
	check("two_files", _files(), ["trip.backup.json", "trip.json"])
	_damage("trip.json")
	_trips.look()
	check("backup_is_used", [_trips.saved.is_empty(), _trips.broken], [false, false])
	_damage("trip.backup.json")
	_trips.look()
	check("both_broken_is_reported", [_trips.saved, _trips.broken], [{}, true])
	check("broken_files_are_kept", _files(), ["trip.broken-1.json", "trip.broken-2.json"])
	_main.restart()
	await seconds(1)
	check("new_trip_after_broken_files", [_trips.state, _main.car.state.is_empty(), _trips.broken], [TripSave.State.DRIVING, false, false])


## Cắt mất nửa sau của file.
func _damage(file: String) -> void:
	var path := _folder.path_join(file)
	var bytes := FileAccess.get_file_as_bytes(path)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes.slice(0, bytes.size() / 2))
	f.close()
