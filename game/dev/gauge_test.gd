extends Node
## Bảo vệ: V01-07 "số trên đồng hồ khớp giá trị trong lõi mô phỏng"; V01-10 (tiếng xe theo trạng thái máy).
## Test đồng hồ và tiếng xe trong cảnh chơi, chạy headless, không cần model:
##   godot --headless --audio-driver Dummy --fixed-fps 60 --path game res://dev/gauge_test.tscn
## Mỗi khung hình so điều bảng đồng hồ đang hiện (`Dashboard.reading()`) với `CarSim.get_state()` hỏi thẳng lõi.

const Main := preload("res://main.tscn")
const GaugeDriver := preload("res://dev/gauge_driver.gd")

const TIME_LIMIT := 90.0
## Rút xăng xuống mức này ở giữa bài để kim xăng có cái mà đổi.
const FUEL_AFTER := 12.5

var _main: Node3D
var _driver: GaugeDriver
var _failures := 0
var _frames := 0
var _seconds := 0.0
var _speed_error := 0.0
var _number_error := 0.0
var _rpm_error := 0.0
var _fuel_error := 0.0
var _trip_error := 0.0
var _wrong_gear := 0
var _gears := {}
var _phases := {}
var _silent := 0
var _loudest := 0.0
var _top_rpm := 0.0


func _ready() -> void:
	# Chạy sau mọi node khác, để đọc bảng khi khung hình này đã cập nhật xong.
	process_priority = 1000
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	_check("scene_opens", _main.error == "", _main.error)
	if _failures:
		_finish()
		return
	_main.traffic.free()
	_main.set_process(false)
	_driver = GaugeDriver.new(_main.path)
	_main.car.driver = _driver
	_check("scene_has_dashboard", _main.car.dashboard != null, "")
	_check("scene_has_car_audio", _main.car.audio != null and _main.car.audio.is_inside_tree(), "")
	if _failures:
		_finish()


func _process(delta: float) -> void:
	if _failures:
		return
	_seconds += delta
	_frames += 1
	var shown: Dictionary = _main.car.dashboard.reading()
	var real: Dictionary = _main.car.get("_sim").call("get_state")
	_speed_error = maxf(_speed_error, absf(shown.speed_needle_kmh - absf(real.speed_kmh)))
	_number_error = maxf(_number_error, absf(shown.speed_number - absf(real.speed_kmh)))
	_rpm_error = maxf(_rpm_error, absf(shown.rpm_needle - real.rpm))
	_fuel_error = maxf(_fuel_error, absf(shown.fuel_l - real.fuel_l))
	_trip_error = maxf(_trip_error, absf(_km(shown.trip_text) - real.distance_m / 1000.0))
	var gear := "D%d" % real.gear if real.selector == "D" and real.gear > 0 else str(real.selector)
	if shown.gear_text != gear or shown.selector != real.selector:
		_wrong_gear += 1
	_gears[shown.gear_text] = true
	_top_rpm = maxf(_top_rpm, real.rpm)
	_watch_audio()
	if _driver.settled and not _phases.has(_driver.phase):
		_phases[_driver.phase] = true
		print("[DRIVE] %-7s bảng: kim %5.1f km/h, số %3d, %4.0f v/ph, %s, %.2f l, %s | lõi: %6.1f km/h, %4.0f v/ph, %s%d, %.2f l, %.0f m" % [
			_driver.phase, shown.speed_needle_kmh, shown.speed_number, shown.rpm_needle, shown.gear_text, shown.fuel_l, shown.trip_text,
			real.speed_kmh, real.rpm, real.selector, real.gear, real.fuel_l, real.distance_m])
		if _driver.phase == "100":
			_main.car.get("_sim").call("set_fuel", FUEL_AFTER)
	if _driver.finished or _seconds > TIME_LIMIT:
		_report()


## Máy đã qua lúc đề thì phải có tiếng: bus máy, các vòng lặp đang phát, ít nhất một lớp nghe được.
func _watch_audio() -> void:
	var audio: CarAudio = _main.car.audio
	_loudest = maxf(_loudest, audio.engine_level)
	if _seconds < 2.0:
		return
	var heard := false
	for p: AudioStreamPlayer3D in audio.get_children():
		heard = heard or (p.name.begins_with("engine_") and p.playing and p.volume_db > -30.0)
	if not heard or not audio.is_engine_running():
		_silent += 1


func _km(text: String) -> float:
	return text.get_slice(" ", 0).replace(",", ".").to_float()


func _report() -> void:
	print("[DRIVE] %d khung hình, %.1f s mô phỏng, số đã qua %s, vòng tua cao nhất %.0f" % [_frames, _seconds, _gears.keys(), _top_rpm])
	_check("scenario_completes", _driver.finished and _phases.size() == GaugeDriver.PHASES.size(), "%s" % [_phases.keys()])
	_check("speed_needle_within_1_kmh", _speed_error < 1.0, "lệch nhất %.4f" % _speed_error)
	_check("speed_number_within_1_kmh", _number_error < 1.0, "lệch nhất %.3f" % _number_error)
	_check("rpm_within_50", _rpm_error < 50.0, "lệch nhất %.3f" % _rpm_error)
	_check("gear_always_matches", _wrong_gear == 0, "%d khung sai" % _wrong_gear)
	_check("all_selectors_and_several_gears_seen", _gears.has_all(["P", "R", "N", "D1", "D2", "D3"]), "")
	_check("fuel_matches", _fuel_error < 0.01, "lệch nhất %.5f l" % _fuel_error)
	_check("trip_matches", _trip_error < 0.051, "lệch nhất %.3f km" % _trip_error)
	_check("engine_always_heard", _silent == 0, "%d khung câm" % _silent)
	_check("engine_louder_when_driving", _loudest > 0.35, "%.2f" % _loudest)
	_finish()


func _finish() -> void:
	set_process(false)
	# Trả luồng âm thanh trước khi thoát, không thì Godot báo rò tài nguyên.
	_main.queue_free()
	# Chờ bằng đồng hồ thật: `--fixed-fps` làm hẹn giờ của Godot hết trước khi luồng âm thanh kịp chạy.
	var until := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
	print("[DRIVE] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures else 0)


func _check(check: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("[DRIVE] %s %s %s" % ["PASS" if ok else "FAIL", check, detail])
