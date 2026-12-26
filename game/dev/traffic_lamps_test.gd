extends "res://dev/net_test.gd"
## Bảo vệ: V04-06 "sáng đèn phanh lúc phanh, nháy xi nhan trước khi đổi làn, bật đèn lúc trời tối".
## Test đèn của xe do máy lái trên tuyến đang chơi, chạy qua `--drive-test hnhp_lamps`; không cần game/models/.
## - Xe đang chạy phải phanh: đèn phanh của hình bật trong một nhịp lõi, tắt sau khi hết phanh đúng thời gian trễ; đứng yên thì vẫn sáng.
## - Xe đổi làn trên cao tốc: xi nhan đúng bên từ trước khi dịch ngang, nháy đúng nhịp, xong thì tắt.
## - Trời tối: đèn chiếu gần, đèn hậu của mọi xe bật, số nguồn sáng rọi đường không quá mức; trời sáng lại thì tắt.
## - Cho cả dòng xe chạy nhiều phút: xi nhan bật trước bao lâu, đèn phanh có nhấp nháy không.

const CarLamps := preload("res://traffic/car_lamps.gd")
const CarBeams := preload("res://traffic/car_beams.gd")

const HNHP := "ha_noi_hai_phong_01"
const FRAME := 1.0 / 60
const TICK := 0.05
## Trễ của đèn phanh trong crates/godot/src/traffic_lamps.rs, giây, và ngưỡng coi là đang phanh, m/s².
const HOLD := 0.6
const BRAKE_ON := 0.8
const BRAKE_OFF := 0.3
## Nhịp xi nhan của crates/core/src/lights.rs, Hz.
const BLINK_HZ := 1.5
## Đã dịch ngang quá mức này, m, là bắt đầu sang làn.
const MOVED := 0.1
## Phần thống kê: số phút mô phỏng, và xi nhan phải bật trước lúc sang làn ít nhất chừng này giây.
## Đây là mức tối thiểu, không phải số của lõi: lõi báo sớm hơn thì bài vẫn đạt.
const MINUTES := 8
const LEAST_WARNING := 2.9
## Đèn phanh sáng hay tắt ngắn hơn mức này, giây, thì mắt thấy là nhấp nháy. Tài xế nhả rồi đạp lại ngay vẫn có thật, nên cho phép một phần nhỏ.
const FLICKER := 0.25
const FLICKER_SHARE := 0.02

var _main: Node3D


func _init() -> void:
	super()
	file = HNHP


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = HNHP
	add_child(_main)
	check("scene_opens", _main.error, "")
	if not failures:
		_main.traffic.amount = 0
		await _braking()
		await _changing_lane()
		_main.traffic.amount = -1
		await _night()
		_whole_flow()
	finish()


func _put(segment: String, along: float) -> void:
	var path: RefCounted = _main.path
	var s: float = path.starts[path.segments.find(segment)] + along
	var here: Vector3 = path.at(s, path.drive_x(s))
	_main.car.driver = null
	_main.car.reset(Transform3D(Basis.looking_at((path.at(s + 2.0, path.drive_x(s + 2.0)) - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()


## Xếp đúng các xe [loại, đoạn, làn, lý trình trên đoạn của mạng, m/s], ngoài ra đường trống. Trả id.
func _stage(cars: Array) -> Array[int]:
	var ids: Array[int] = []
	_main.traffic.staged = func() -> void:
		for c: Array in cars:
			ids.append(_main.traffic.core.callv("place", c))
	_main.traffic.restart()
	_main.traffic.staged = Callable()
	return ids


func _lit(id: int) -> Vector4:
	return _main.traffic.cars()[id].get_child(1).lamps.lit


func _braking() -> void:
	_put("ct_2", 60.0)
	var id := _stage([["sedan", "ct_2", 1, 160.0, 22.0]])[0]
	await seconds(1.0)
	check("no_brake_lamp_while_cruising", [_lit(id).y, _main.traffic.core.call("car", id).acceleration > -BRAKE_ON], [0.0, true])
	_main.traffic.core.call("direct", id, 8.0, "")
	var late_on := -1.0
	var late_off := -1.0
	var braking := false
	var since := 0.0
	for i in 60 * 20:
		await frames(1)
		var a: float = _main.traffic.core.call("car", id).acceleration
		var on := _lit(id).y > 1.5
		since += FRAME
		if not braking and a < -BRAKE_ON:
			braking = true
			since = 0.0
		elif braking and a > -BRAKE_OFF:
			braking = false
			since = 0.0
		if on and late_on < 0.0:
			late_on = since if braking else 99.0
		elif not on and late_on >= 0.0 and not braking:
			late_off = since
			break
	print("[DRIVE] đèn phanh sáng sau %.3f giây, tắt sau khi nhả phanh %.3f giây" % [late_on, late_off])
	check("brake_lamp_within_one_tick", late_on >= 0.0 and late_on <= TICK, true)
	check("brake_lamp_off_after_hold", absf(late_off - HOLD) <= TICK + FRAME, true)
	_main.traffic.core.call("direct", id, 0.0, "")
	await wait_for(func() -> bool: return _main.traffic.core.call("car", id).speed == 0.0, 30.0)
	await seconds(3.0)
	check("brake_lamp_while_standing", [_main.traffic.core.call("car", id).speed, _lit(id).y], [0.0, 2.0])


func _changing_lane() -> void:
	_put("ct_2", 60.0)
	var ids := _stage([["sedan", "ct_2", 2, 100.0, 22.5], ["postvan", "ct_2", 2, 138.0, 15.0]])
	var id := ids[0]
	_main.traffic.core.call("direct", ids[1], 15.0, "")
	await frames(1)
	var x0: float = _main.path.locate(_main.traffic.cars()[id].position, _main.place.x).x
	x0 = _offset(id, x0)
	var t := 0.0
	var first := -1.0
	var moved := -1.0
	var done := -1.0
	var wrong := 0
	var flashes: Array[float] = []
	var was := false
	while t < 60.0 and (done < 0.0 or t < done + 1.0):
		await frames(1)
		t += FRAME
		var lit := _lit(id)
		wrong += int(lit.w > 0.0)
		if lit.z > 0.0 and not was:
			flashes.append(t)
			if first < 0.0:
				first = t
		was = lit.z > 0.0
		if moved < 0.0 and absf(_offset(id, -1.0) - x0) > MOVED:
			moved = t
		if moved >= 0.0 and done < 0.0 and _main.traffic.core.call("car", id).signal == 0:
			done = t
	var apart := (flashes[-1] - flashes[0]) / maxf(1.0, flashes.size() - 1) if flashes else 0.0
	print("[DRIVE] xi nhan sáng ở %.2f, dịch ngang ở %.2f, xong ở %.2f, %d lần nháy cách nhau %.3f giây" % [first, moved, done, flashes.size(), apart])
	check("signals_left_before_moving_left", first > 0.0 and moved - first >= LEAST_WARNING, true)
	check("no_signal_on_the_other_side", wrong, 0)
	check("blinks_at_the_shared_rate", flashes.size() >= 4 and absf(apart - 1.0 / BLINK_HZ) < 0.04, true)
	check("signal_off_when_done", [done > 0.0, was], [true, false])


func _offset(id: int, near: float) -> float:
	return _main.path.locate(_main.traffic.cars()[id].position, near).y


func _night() -> void:
	_put("dai_lo_1", 60.0)
	_main.traffic.restart()
	await seconds(1.0)
	print("[DRIVE] %d xe có hình" % _dressed().size())
	check("lamps_off_by_day", [_dressed().size() > 5, _dressed().all(func(l: Vector4) -> bool: return l.x == 0.0 and l.y != 1.0), _main.traffic.beams.count()], [true, true, 0])
	var bikes := _dressed(true)
	check("bike_headlamps_on_all_day", [bikes.size() > 5, bikes.all(func(l: Vector4) -> bool: return l.x == 1.0 and l.y != 1.0)], [true, true])
	_main.surroundings.set_night(true)
	await seconds(1.0)
	var most := 0
	for i in 60 * 10:
		await frames(1)
		most = maxi(most, _main.traffic.beams.count())
	check("low_beam_and_tail_lamps_at_night", _dressed().all(func(l: Vector4) -> bool: return l.x == 1.0 and l.y >= 1.0), true)
	check("beams_on_the_road", most > 0 and most <= CarBeams.MOST, true)
	_main.surroundings.set_night(false)
	await frames(3)
	check("lamps_off_again", [_dressed().all(func(l: Vector4) -> bool: return l.x == 0.0), _main.traffic.beams.count()], [true, 0])


## Đèn của các ô tô đang có hình; `bikes` là lấy xe máy.
func _dressed(bikes := false) -> Array:
	return _main.traffic.cars().values().filter(func(b: Node) -> bool: return b.get_child_count() > 1 and _main.traffic.is_bike(b.get_meta("id")) == bikes).map(func(b: Node) -> Vector4: return b.get_child(1).lamps.lit)


## Chỉ chạy lõi, không vẽ. Lúc đổi làn lõi chuyển xe sang làn mới đúng ở nhịp bắt đầu dịch ngang, nên đó là mốc để tính xi nhan sớm bao lâu.
func _whole_flow() -> void:
	var core: RefCounted = ClassDB.instantiate("CarSmlTraffic")
	core.call("open", _main.path.net)
	core.call("start", 7, 0.0)
	core.call("set_target", core.call("wanted_cars"))
	# Chỉ ô tô: xe máy dạt ngang trong làn và qua mép làn theo luật khác, thử ở traffic_bikes.rs.
	core.call("set_bikes", 0)
	core.call("populate")
	var last := {}
	var change: Array[float] = []
	var turn: Array[float] = []
	var short_brakes := 0
	var brakes := 0
	var short_signals := 0
	var signals := 0
	var silent := 0
	for tick in roundi(MINUTES * 60 / TICK):
		core.call("step", tick * TICK)
		var t := tick * TICK
		var now: Dictionary = core.call("near", Vector3.ZERO, INF, 1.0)
		for i in now.ids.size():
			var id: int = now.ids[i]
			var brake: bool = now.lamps[i] & CarLamps.BRAKE != 0
			var signal_now: int = now.signals[i]
			var on: Dictionary = {}
			if signal_now != 0 or tick % 4 == 0 or not last.has(id):
				on = core.call("car", id)
			if not last.has(id):
				last[id] = {"brake": brake, "brake_t": -9.0, "signal": signal_now, "signal_t": -9.0, "on": on}
				continue
			var was: Dictionary = last[id]
			if brake != was.brake:
				brakes += 1
				short_brakes += int(t - was.brake_t < FLICKER)
				was.brake = brake
				was.brake_t = t
			if signal_now != was.signal:
				if was.signal != 0:
					signals += 1
					short_signals += int(t - was.signal_t < 0.5 / BLINK_HZ)
				was.signal = signal_now
				was.signal_t = t
			if on.is_empty():
				continue
			if on.has("junction") and was.on.has("segment") and signal_now != 0:
				turn.append(t - was.signal_t)
			elif on.has("lane") and was.on.has("lane") and on.segment == was.on.segment and on.lane != was.on.lane:
				if signal_now == 0:
					silent += 1
				else:
					change.append(t - was.signal_t)
			was.on = on
	change.sort()
	turn.sort()
	for s: Array in [["đổi làn", change], ["rẽ ở nút", turn]]:
		var all: Array = s[1]
		print("[DRIVE] xi nhan trước khi %s: %d lần, sớm ít nhất %.2f, giữa %.2f, nhiều nhất %.2f giây; %d lần dưới 2 giây" % [s[0], all.size(),
			all[0], all[all.size() / 2], all[-1], all.filter(func(x: float) -> bool: return x < 2.0).size()])
	print("[DRIVE] đèn phanh đổi %d lần, %d lần ngắn dưới %.2f giây; xi nhan %d lượt, %d lượt chưa trọn một lần sáng" % [brakes, short_brakes, FLICKER, signals, short_signals])
	check("flow_has_enough_cases", [change.size() > 10, turn.size() > 10, brakes > 200], [true, true, true])
	check("always_signals_before_changing_lane", [silent, change[0] >= LEAST_WARNING], [0, true])
	check("brake_lamps_do_not_flicker", short_brakes <= brakes * FLICKER_SHARE, true)
