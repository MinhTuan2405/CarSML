extends "res://dev/net_test.gd"
## Test xe do máy lái trên tuyến đang chơi, chạy qua `--drive-test <bài>`:
## hnhp_traffic  Tài xế máy đi hết tuyến giữa dòng xe: không chạm xe nào, không vượt đèn đỏ, tới đích; gặp xe trên mọi loại đường, cả hai chiều;
##               gặp xe máy trong phố, đại lộ, ngoại thành và không gặp chiếc nào trên cao tốc, đường dẫn.
## hnhp_queue    Đứng nhìn từng ngã tư qua hai chu kỳ đèn: xe dừng trước vạch khi đỏ, đi khi xanh; hình trong cảnh nằm đúng chỗ lõi nói.
## hnhp_posts    Cho dòng xe đông chạy khắp mạng với mọi cột, thân cây, nhà đã dựng: không xe nào sinh ra hay chạy lấn vào chúng, kể cả xe buýt ôm cua.
## hnhp_hit      Người chơi đạp ga húc vào đuôi một xe đang đứng: không xuyên qua, cảnh báo cú chạm, xe kia đứng lại rồi đi tiếp.

const Solids := preload("res://world/solids.gd")
const RoutePilot := preload("res://dev/route_pilot.gd")

const HNHP := "ha_noi_hai_phong_01"
const JUNCTIONS := ["nga_tu_1", "nga_tu_2", "nga_tu_3"]
const LONGEST := 900.0
## Bài hnhp_posts: số xe, số phút mô phỏng, và chỗ hở ít nhất giữa thân xe với vật ven đường, m.
const CROWD := 150
const CROWD_BIKES := 120
const MINUTES := 20
const POST_ROOM := 0.1
## Các mức hở để báo thân xe người chơi đi sát vật ven đường tới đâu, m.
const ROOMS: Array[float] = [0.0, 0.1, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0]
## Thân xe người chơi không kể gương, gầm cách mặt đường 0,2 m.
const PLAYER_SIZE := Vector3(1.879, 1.44, 4.963)
## Loại đường theo đầu mã đoạn trong file mạng đường.
const KINDS := {
	"street": ["pho_dau", "pho_bai", "pho_1", "pho_2", "ngang_"], "avenue": ["dai_lo_"], "suburb": ["duong_ngoai", "pho_xa_"],
	"ramp": ["duong_len", "loi_ra"], "expressway": ["ct_"],
}
## Hình vẽ ở giữa hai nhịp nên trễ hơn lõi nhiều nhất một nhịp, giây. Lúc đổi làn lõi chiếu xe sang làn mới, lệch thêm vài cm.
const TICK := 0.05
const DRAWN := 0.1
## Tài xế máy bám xe trước thì không phải phanh gấp hơn mức này, m/s².
const HARDEST := 8.0
## Chu kỳ đèn dài nhất trên tuyến không quá mức này, giây.
const CYCLES := 170.0

var _main: Node3D
var _hits := []
var _hidden := []
var _box := BoxShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	super()
	file = HNHP


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = HNHP
	add_child(_main)
	check("scene_opens", _main.error, "")
	if not failures:
		_main.traffic.hit.connect(func(id: int, speed: float) -> void: _hits.append([_main.place.x, speed, _main.traffic.core.call("car", id)]))
		_main.traffic.blind_spot.connect(func(id: int, side: int) -> void: _hidden.append([id, side]))
		if (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1] == "hnhp_queue":
			await _queues()
		elif (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1] == "hnhp_posts":
			await _posts()
		elif (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1] == "hnhp_hit":
			await _hit()
		else:
			await _among_traffic()
	finish()


func _among_traffic() -> void:
	var path: RoadPath = _main.path
	var car: Node3D = _main.car
	car.driver = RoutePilot.new(path, -1.0, _main.signals, _main.traffic)
	var lights: Array = _main.signals.on_route(path)
	var red := []
	var met := {}
	var was: float = path.start
	var seconds_spent := 0.0
	var speed := 0.0
	var hardest := 0.0
	var hardest_at := 0.0
	var next_mark := 0.0
	var room: float = INF
	var near := {}
	await frames(30)
	while not _main.has_arrived and seconds_spent < LONGEST:
		await frames(1)
		seconds_spent += 1.0 / 60
		var s: float = _main.place.x
		var v: float = car.state.speed
		if minf(v, speed) > 1.0 and (speed - v) * 60.0 > hardest:
			hardest = (speed - v) * 60.0
			hardest_at = s
		speed = v
		for r in ROOMS:
			var beside := _beside(car.global_transform, PLAYER_SIZE, r)
			if beside != "":
				if r < room:
					near = {"cách dưới": r, "vật": beside, "lý trình": s}
				room = minf(room, r)
				break
		for l: Dictionary in lights:
			if was < l.s and s + RoutePilot.NOSE >= l.s and _main.signals.light_for(l.segment, l.lane, l.turn).light == "red":
				red.append(l.segment)
		was = s + RoutePilot.NOSE
		if Engine.get_process_frames() % 30 == 0:
			_meet(met)
		if s >= next_mark:
			print("[DRIVE] t=%5.1fs s=%4.0f %5.1f km/h, %d xe" % [seconds_spent, s, v * 3.6, _main.traffic.cars().size()])
			next_mark = s + 500.0
	print("[DRIVE] %.0f giây, chậm gấp nhất %.1f m/s² ở %.0f, chạm %s, đã gặp %s" % [seconds_spent, hardest, hardest_at, _hits, met])
	print("[DRIVE] chỗ sát vật ven đường nhất: %s" % [near if near else "không thấy vật nào"])
	print("[DRIVE] xe máy ở điểm mù quá một giây: %d lần" % _hidden.size())
	check("keeps_off_the_posts", room > POST_ROOM and room < INF, true)
	check("reaches_finish", _main.has_arrived, true)
	check("touches_no_car", _hits, [])
	check("never_crosses_on_red", red, [])
	check("no_car_cuts_in", hardest < HARDEST, true)
	for kind: String in ["street", "avenue", "suburb", "ramp", "expressway"]:
		check("meets_cars_on_%s" % kind, met.get(kind, {}).size() > 0, true)
	for kind: String in ["street", "avenue", "suburb"]:
		check("meets_bikes_on_%s" % kind, met.get(kind + "_bikes", {}).size() > 0, true)
	for kind: String in ["ramp", "expressway"]:
		check("no_bikes_on_%s" % kind, met.get(kind + "_bikes", {}).size(), 0)
	check("reports_bikes_in_the_blind_spot", _hidden.size() > 0 and _hidden.all(func(h: Array) -> bool: return h[1] in [-1, 1]), true)
	for kind: String in ["street", "avenue", "suburb", "expressway"]:
		check("oncoming_cars_on_%s" % kind, met.get(kind + "_oncoming", {}).size() > 0, true)


## Các xe đang trong tầm nhìn của người chơi, xếp theo loại đường.
func _meet(met: Dictionary) -> void:
	for id: int in _main.traffic.cars():
		var body: Node3D = _main.traffic.cars()[id]
		if body.position.distance_to(_main.car.position) > 150.0:
			continue
		var on: Dictionary = _main.traffic.core.call("car", id)
		for kind: String in KINDS:
			if KINDS[kind].any(func(start: String) -> bool: return on.get("segment", "").begins_with(start)):
				var oncoming: bool = body.basis.z.dot(_main.car.basis.z) < -0.7
				met.get_or_add(kind + ("_oncoming" if oncoming else ""), {})[id] = true
				if _main.traffic.is_bike(id):
					met.get_or_add(kind + "_bikes", {})[id] = true


func _queues() -> void:
	# Người chơi ngồi trong bãi, không vướng ai.
	_main.car.driver = Still.new()
	var lines: Array = _main.path.net.call("stop_lines").filter(func(l: Dictionary) -> bool: return l.node in JUNCTIONS)
	check("finds_the_stop_lines", lines.size(), 12)
	for l: Dictionary in lines:
		var node: Dictionary = _main.path.net.call("nodes").filter(func(n: Dictionary) -> bool: return n.id == l.node)[0]
		var ahead: Vector3 = Vector3.UP.cross(l.to - l.from).normalized()
		l.ahead = ahead * signf(ahead.dot(node.at - l.from))
	var noses := {}
	var waited := {}
	var passed := {}
	var red := []
	var apart := 0.0
	var bikes := {}
	var bikes_apart := -INF
	var tilted := 0.0
	for i in int(CYCLES * 60):
		await frames(1)
		var cars: Dictionary = _main.traffic.cars()
		check_quiet("one_node_per_car", cars.size(), _main.traffic.core.call("count"))
		for id: int in cars:
			var body: Node3D = cars[id]
			var on: Dictionary = _main.traffic.core.call("car", id)
			apart = maxf(apart, body.position.distance_to(on.at.origin) - on.speed * TICK)
			if _main.traffic.is_bike(id) and body.get_child_count() > 1:
				# Hình xe nghiêng quanh vệt bánh, nên chân xe luôn ở đúng chỗ của thân.
				bikes_apart = maxf(bikes_apart, body.get_child(1).global_position.distance_to(on.at.origin) - on.speed * TICK)
			tilted = maxf(tilted, body.basis.y.angle_to(on.at.basis.y))
			var nose: Vector3 = body.transform * Vector3(0, 0, -_main.traffic.size_of(id).z / 2)
			var was: Vector3 = noses.get(id, nose)
			noses[id] = nose
			for l: Dictionary in lines:
				if nose.distance_to(l.from) > 25.0:
					continue
				var light := _light(l, on)
				if light == "red" and on.speed < 0.1 and on.get("segment", "") == l.segment and _beyond(l, nose) < 0.0 and _beyond(l, nose) > -8.0:
					waited.get_or_add(l.node, {})[id] = true
					if _main.traffic.is_bike(id):
						bikes.get_or_add(l.node, {})[id] = true
				if _beyond(l, was) < 0.0 and _beyond(l, nose) >= 0.0 and _between(l, nose) and on.get("segment", l.segment) == l.segment and _faces(l, body):
					passed.get_or_add(l.node, {})[id] = true
					if light == "red":
						red.append("%s xe %d ở giây %.1f" % [l.segment, id, _main.signals.time])
	var tell := func(of: Dictionary) -> Array: return JUNCTIONS.map(func(n: String) -> int: return of.get(n, {}).size())
	print("[DRIVE] %.0f giây: xe dừng ở vạch khi đèn đỏ %s, xe qua vạch %s, hình lệch lõi nhiều nhất %.3f m, riêng xe máy %.3f m; xe máy đứng ở vạch %s" % [
			CYCLES, tell.call(waited), tell.call(passed), apart, bikes_apart, tell.call(bikes)])
	check("cars_wait_at_red_at_every_junction", tell.call(waited).min() > 0, true)
	check("cars_go_at_every_junction", tell.call(passed).min() > 0, true)
	check("no_car_crosses_on_red", red, [])
	check("cars_are_drawn_where_the_core_says", [apart < DRAWN, tilted < 0.02], [true, true])
	check("bikes_wait_at_red_at_every_junction", tell.call(bikes).min() > 0, true)
	check("bikes_are_drawn_where_the_core_says", bikes_apart > -INF and bikes_apart < DRAWN, true)
	check("nobody_touches_the_parked_player", _hits, [])


func _posts() -> void:
	_main.car.driver = Still.new()
	_main.set_process(false)
	_main.stream.load_everything()
	# Chỉ cần lõi: bỏ các thân xe trong cảnh để phép dò chỉ thấy vật ven đường.
	var traffic: Node3D = _main.traffic
	traffic.amount = 0
	traffic.restart()
	traffic.running = false
	await frames(3)
	var core: RefCounted = traffic.core
	var kinds: Array = core.call("kinds")
	var bad := {}
	var lanes := {}
	var looked := 0
	# Mọi loại xe qua mọi đường rẽ, vì chạy ngẫu nhiên thì có chỗ rẽ hiếm khi có xe buýt.
	var turns := 0
	for k in kinds.size():
		for turn: Dictionary in core.call("turns", k):
			turns += 1
			for at: Transform3D in turn.at:
				var beside := _beside(at, kinds[k].size, POST_ROOM)
				if beside != "":
					bad["%s: %s rẽ %s/%d>%s/%d" % [beside, kinds[k].model, turn.from, turn.from_lane, turn.to, turn.to_lane]] = at.origin
	check("every_turn_is_swept", turns >= kinds.size() * 30, true)
	core.call("no_player")
	core.call("start", 11, 0.0)
	core.call("set_target", CROWD)
	core.call("set_bikes", CROWD_BIKES)
	core.call("populate")
	check("the_road_is_full", core.call("count"), CROWD + CROWD_BIKES)
	for tick in MINUTES * 60 * 20:
		# Hai nhịp một lần: xe nhanh nhất đi chưa tới 3 m, ngắn hơn thân xe, nên không cột nào lọt giữa hai lần dò.
		if tick % 2 == 0:
			var now: Dictionary = core.call("near", Vector3.ZERO, INF, 1.0)
			for i in now.ids.size():
				looked += 1
				var beside := _beside(now.at[i], kinds[now.kinds[i]].size, POST_ROOM)
				var on: Dictionary = core.call("car", now.ids[i])
				if beside != "":
					bad["%s: %s" % [beside, on.get("segment", on.get("junction"))]] = "%s ở %s" % [on.model, now.at[i].origin]
				if on.has("segment"):
					lanes["%s/%d" % [on.segment, on.lane]] = true
		core.call("step", tick * TICK)
		if tick % 200 == 0:
			await frames(1)
	print("[DRIVE] quét %d lượt rẽ của %d loại xe; %d phút giao thông, dò %d lần, xe đã chạy trên %d làn" % [turns, kinds.size(), MINUTES, looked, lanes.size()])
	for where: String in bad:
		print("[DRIVE] lấn: %s, %s" % [where, bad[where]])
	check("no_car_runs_into_the_roadside", bad.size(), 0)
	# Ca âm: dựng một cột giữa làn thì phép dò phải thấy.
	var at: Transform3D = core.call("near", Vector3.ZERO, INF, 1.0).at[0]
	Solids.roadside(self, [Solids.pole(0.1, 5.0, at)])
	await frames(2)
	check("the_checker_sees_a_post_in_the_lane", _beside(at, kinds[0].size, 0.0) != "", true)


## Vật rắn ven đường nằm trong thân xe nới rộng thêm `room` mét; rỗng là không có. Mặt đường và xe khác không tính.
func _beside(at: Transform3D, size: Vector3, room: float) -> String:
	_box.size = Vector3(size.x + room * 2, size.y - 0.3, size.z + room * 2)
	_query.shape = _box
	_query.collision_mask = SOLID
	_query.transform = at.orthonormalized().translated_local(Vector3.UP * (size.y + 0.3) / 2)
	for hit: Dictionary in get_viewport().find_world_3d().direct_space_state.intersect_shape(_query, 8):
		var body: Node = hit.collider
		if not body.name.begins_with("Ground") and body.get_parent() != _main.traffic:
			return "%s/%s" % [body.get_parent().name, body.name]
	return ""


func _hit() -> void:
	var path: RoadPath = _main.path
	var traffic: Node3D = _main.traffic
	var s: float = path.starts[path.segments.find("dai_lo_1")] + 60.0
	_main.car.driver = Still.new()
	_main.car.reset(path.upright(s, path.lane_x(s, 1)))
	_main.place.x = s
	_main._track()
	_main.stream.settle(_main.car.position)
	var ids := []
	traffic.amount = 1
	traffic.staged = func() -> void:
		var ahead := s + 35.0
		var on: Dictionary = path.net.call("locate", path.at(ahead, path.lane_x(ahead, 1)), path.heading(ahead))
		ids.append(traffic.core.call("place", "suv", on.segment, on.lane, on.s, 0.0))
		traffic.core.call("direct", ids[0], 0.01, "")
	traffic.restart()
	traffic.staged = Callable()
	var id: int = ids[0]
	var body: Node3D = traffic.cars()[id]
	_main.car.driver = Rammer.new()
	check("feels_the_hit", await wait_for(func() -> bool: return not _hits.is_empty(), 15.0), true)
	check("knows_which_car", [_hits[0][2].model, _hits[0][1] > 3.0], ["suv", true])
	await seconds(1.0)
	var to: Vector3 = body.transform.affine_inverse() * _main.car.position
	print("[DRIVE] húc ở %.1f m/s, tâm hai xe cách nhau %.2f m" % [_hits[0][1], to.length()])
	check("does_not_go_through", to.z > traffic.size_of(id).z / 2 + 2.0, true)
	check("the_car_stands_after_the_hit", traffic.core.call("car", id).speed < 0.1, true)
	_main.car.driver = Still.new()
	traffic.core.call("direct", id, 12.0, "")
	check("then_drives_on", await wait_for(func() -> bool: return traffic.core.call("car", id).get("speed", 9.0) > 3.0, 40.0), true)


## Chỉ ghi khi sai, để điều kiện xét ở mọi khung hình không làm đầy log.
func check_quiet(what: String, actual: Variant, expected: Variant) -> void:
	if actual != expected:
		check(what, actual, expected)


## Đèn của làn xe đang chạy ở vạch này; hướng rẽ chưa biết nên lấy hướng nào cũng được đi thì coi là được đi.
func _light(l: Dictionary, on: Dictionary) -> String:
	var lane: int = on.get("lane", l.lane_sign)
	if signi(lane) != int(l.lane_sign):
		return ""
	var seen := ["left", "straight", "right"].map(func(turn: String) -> String: return _main.signals.light_for(l.segment, lane, turn).get("light", ""))
	for color: String in ["green", "yellow", "red"]:
		if color in seen:
			return color
	return ""


## Đã qua vạch bao nhiêu mét, âm là chưa tới.
func _beyond(l: Dictionary, p: Vector3) -> float:
	return (p - l.from).dot(l.ahead)


func _between(l: Dictionary, p: Vector3) -> bool:
	var across: Vector3 = l.to - l.from
	var t: float = (p - l.from).dot(across) / across.length_squared()
	return t > 0.0 and t < 1.0


func _faces(l: Dictionary, body: Node3D) -> bool:
	return -body.basis.z.dot(l.ahead) > 0.7


class Still:
	func drive(_car: Node3D, _delta: float) -> Dictionary:
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 1.0, "gear": ""}


## Vào số D rồi đạp hết ga, không nhìn ai.
class Rammer:
	func drive(car: Node3D, _delta: float) -> Dictionary:
		var ready: bool = car.state.selector == "D"
		return {"throttle": 1.0 if ready else 0.0, "brake": 0.0 if ready else 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "" if ready else "D"}
