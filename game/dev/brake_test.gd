extends "res://dev/test_steps.gd"
## Bảo vệ: V02-01 "test mục 18 phần treo và lốp đạt": khi phanh gấp tải trọng chuyển về phía trước.
## Phanh gấp từ 100 km/h trong cảnh chơi, trên bãi phẳng: thân xe chúi, bánh trước lên hốc, bánh sau thòng xuống, và quãng phanh khớp
## test lõi. Hình xe (node của cảnh) phải chúi thật chứ không chỉ con số trong CarSim.

const Main := preload("res://main.tscn")

const FIELD := Vector3(0, 400, 0)
## Số đo của test lõi `brakes_from_100_in_a_realistic_distance` (cargo test -p carsml-core --test driving -- --nocapture), m.
## Chỉnh thông số xe làm số đó đổi thì sửa ở đây.
const CORE_DISTANCE := 36.5

var _throttle := 1.0
var _brake := 0.0


func drive(car: Node3D, _delta: float) -> Dictionary:
	return {"throttle": _throttle, "brake": _brake, "steer": 0.0, "handbrake": 0.0, "gear": "" if car.state.selector == "D" else "D"}


func _ready() -> void:
	var main: Node3D = Main.instantiate()
	main.road = "cao_toc_mau"
	add_child(main)
	check("scene_opens", main.error, "")
	if failures:
		finish()
		return
	main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	main.set_process(false)
	add_flat_ground(FIELD)
	await frames(3)
	var car: Node3D = main.car
	car.driver = self
	car.reset(Transform3D(Basis(), FIELD))
	_brake = 1.0
	_throttle = 0.0
	await seconds(1.0)
	var level := _nose_down(car)
	_brake = 0.0
	_throttle = 1.0
	check("reaches_100", await wait_for(func() -> bool: return car.state.speed_kmh >= 100.0, 30.0), true)
	_throttle = 0.0
	_brake = 1.0
	var from: float = car.state.distance_m
	var dive := 0.0
	var front := 0.0
	var rear := 0.0
	var abs_seen := false
	while car.state.speed_kmh > 0.01:
		await frames(1)
		dive = maxf(dive, _nose_down(car) - level)
		front = maxf(front, car.state.wheel_travel[0])
		rear = minf(rear, car.state.wheel_travel[2])
		abs_seen = abs_seen or car.state.abs_active
	var distance: float = car.state.distance_m - from
	print("[DRIVE] phanh 100-0 km/h: %.2f m (lõi %.2f m), xe chúi %.2f độ, treo trước nén %.0f mm, sau giãn %.0f mm" % [distance, CORE_DISTANCE, dive, front * 1000, -rear * 1000])
	check("distance_matches_core_within_5_percent", absf(distance / CORE_DISTANCE - 1.0) < 0.05, true)
	check("nose_dives", dive > 0.7 and dive < 3.0, true)
	check("front_sinks_rear_rises", front > 0.015 and rear < -0.015, true)
	check("abs_works", abs_seen, true)
	await seconds(3.0)
	check("levels_out_after_stopping", absf(_nose_down(car) - level) < 0.05, true)
	finish()


## Góc chúi của node xe trong cảnh, độ.
func _nose_down(car: Node3D) -> float:
	return rad_to_deg(asin(clampf(car.global_basis.z.y, -1.0, 1.0)))
