extends "res://dev/test_steps.gd"
## Bảo vệ: V02-07 "test trong game đề-pa lên dốc đạt".
## Đề-pa lên dốc bằng xe số sàn trong cảnh chơi, có và không có hỗ trợ khởi hành ngang dốc, tài xế nhả phanh rồi mới nhả côn.
## Hai dốc: chỗ dốc nhất của tuyến mẫu, và một dốc 10 % dựng riêng vì tuyến mẫu quá thoải để hỗ trợ có việc làm.
## Test dùng chính xe người chơi nên đếm luôn được tiếng đề, vào số, nghiến số, chết máy.

const Main := preload("res://main.tscn")

const RAMP := Vector3(0, 400, 0)
const RAMP_GRADE := 0.10
## Lõi chỉ giữ phanh hộ trên dốc từ 2 % (HILL_SLOPE trong crates/core/src/vehicle/sim.rs).
const AID_GRADE := 0.02
## Nhả phanh xong chừng này giây mới bắt đầu nhả côn.
const SLOW_FOOT := 1.2


## Tài xế: phanh và côn, đề, vào số 1, nhả phanh, chờ, rồi nhả côn tới điểm bám và giữ ga.
class HillDriver:
	const HOLD := 0.48
	var released := false
	var _clutch := 1.0
	var _wait := 0.0
	var _ready := 0.0

	func drive(car: Node3D, delta: float) -> Dictionary:
		var s: Dictionary = car.state
		var c := {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "", "clutch": 1.0}
		if s.engine != "running":
			c.start = not released and s.engine in ["off", "on"]
			return c
		if s.gear == 0:
			c.gear = "1"
			return c
		_ready += delta
		if _ready < 1.0:
			return c
		released = true
		c.brake = 0.0
		_wait += delta
		if _wait > SLOW_FOOT:
			var bitten: bool = s.input_rpm > 900.0
			_clutch = move_toward(minf(_clutch, 0.72), 0.0 if bitten else HOLD, (1.0 if bitten else 0.5) * delta)
			c.throttle = clampf((2000.0 - s.rpm) / 700.0, 0.1, 0.6)
		c.clutch = _clutch
		return c


var _main: Node3D
var _car: Node3D


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_main.set_process(false)
	_car = _main.car
	check("loads_manual_car", _car.use_vehicle("sedan_d_mt"), "")
	var tilt := Basis(Vector3.RIGHT, atan(RAMP_GRADE))
	add_flat_ground(RAMP)
	get_child(-1).transform = Transform3D(tilt, RAMP)
	await frames(3)

	var path: Object = _main.path
	var steepest := 0.0
	var s := 0.0
	for i in range(int(path.start), int(path.finish)):
		var g: float = (path.frame(i + 1).origin.y - path.frame(i).origin.y) / path.STEP
		if g > steepest:
			steepest = g
			s = i
	print("[DRIVE] dốc nhất của tuyến: %.2f %% ở lý trình %.0f; dốc dựng riêng: %.0f %%" % [steepest * 100, s, RAMP_GRADE * 100])
	var road: Transform3D = path.upright(s, path.lane_center(1))
	var ramp := Transform3D(Basis(), RAMP)

	var road_free := await _climb("tuyến, không hỗ trợ", road, false)
	var road_aid := await _climb("tuyến, có hỗ trợ", road, true)
	var ramp_free := await _climb("dốc 10 %, không hỗ trợ", ramp, false)
	var ramp_aid := await _climb("dốc 10 %, có hỗ trợ", ramp, true)
	check("aid_holds_only_from_2_percent", [road_free.held, road_aid.held, ramp_free.held, ramp_aid.held], [false, steepest >= AID_GRADE, false, true])
	check("road_slope_barely_rolls", road_free.back < 0.15 and road_aid.back < 0.15, true)
	check("ramp_with_aid_does_not_roll_back", ramp_aid.back < 0.05, true)
	check("ramp_without_aid_rolls_back", ramp_free.back > 0.5, true)
	finish()


## Đặt xe, đề-pa, chạy 8 giây sau khi nhả phanh. Trả {back: tụt xa nhất (m), held: hỗ trợ có giữ phanh}.
func _climb(title: String, at: Transform3D, aid: bool) -> Dictionary:
	_car.set_aids({"hill_start": aid})
	_car.reset(at)
	var driver := HillDriver.new()
	# Một nhịp không ai lái, để phần tiếng thấy máy đã tắt sau khi đặt xe.
	_car.driver = null
	await frames(2)
	_car.driver = driver
	var sounds := _sounds()
	await wait_for(func() -> bool: return driver.released, 8.0)
	var from: Vector3 = _car.position
	var ahead: Vector3 = -_car.transform.basis.z
	var out := {"back": 0.0, "held": false}
	for i in 8 * 60:
		await frames(1)
		out.back = maxf(out.back, -(_car.position - from).dot(ahead))
		out.held = out.held or _car.state.hill_hold
	var climbed: float = (_car.position - from).dot(ahead)
	print("[DRIVE] %s: tụt nhiều nhất %.1f cm, sau 8 s đi được %.1f m, %.1f km/h" % [title, out.back * 100, climbed, _car.state.speed_kmh])
	check("moves_off (%s)" % title, [_car.state.engine, climbed > 5.0, _car.state.speed_kmh > 5.0], ["running", true, true])
	check("sounds (%s)" % title, _since(sounds), {"starts": 1, "shifts": 1, "grinds": 0, "stalls": 0})
	return out


func _sounds() -> Dictionary:
	var g: GearboxAudio = _car.gearbox_audio
	return {"starts": _car.audio.starts_played, "shifts": g.shifts_played, "grinds": g.grinds_played, "stalls": g.stalls_played}


func _since(before: Dictionary) -> Dictionary:
	var now := _sounds()
	for key: String in now:
		now[key] -= before[key]
	return now
