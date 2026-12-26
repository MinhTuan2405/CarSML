extends "res://dev/route_test.gd"
## Bảo vệ: V04-01, V04-02 trong cảnh thật: không chạm xe, dừng đèn đỏ, xe máy không vào cao tốc; mục 25. V04-03: phố có người đi trên vỉa hè và qua
## vạch, tài xế máy đi hết tuyến không chạm ai và nhường người qua đường; hình người đúng chỗ lõi nói, chân không trượt.
## Test xe do máy lái trên tuyến đang chơi, chạy qua `--drive-test <bài>`:
## hnhp_traffic  Tài xế máy đi hết tuyến giữa dòng xe: không chạm xe nào, không vượt đèn đỏ, tới đích; gặp xe trên mọi loại đường, cả hai chiều;
##               gặp xe máy trong phố, đại lộ, ngoại thành và không gặp chiếc nào trên cao tốc, đường dẫn. Không chạm người đi bộ nào.
##               Tình huống bất ngờ tự xảy ra ít nhất một lần (V04-05).
##               Chạy ở mức mặc định của người chơi mới; không xe nào hiện ra hay biến mất ở chỗ thấy được (V04-04).
## hnhp_queue    Đứng nhìn từng ngã tư qua hai chu kỳ đèn: xe dừng trước vạch khi đỏ, đi khi xanh; hình trong cảnh nằm đúng chỗ lõi nói. Sau đó, vẫn cảnh
##               này, một người đi bộ ngay cạnh người chơi: hình đúng chỗ, chân không trượt; rồi đèn sang xanh lúc còn người trên vạch: tài xế máy
##               dừng cho họ qua hết, còn tài xế không nhìn người thì chạm và game ghi lại. Rồi người chơi đạp ga húc vào đuôi một xe đang đứng: không xuyên qua, cảnh báo cú chạm, xe kia đứng lại rồi đi tiếp.
##               Cuối cùng đổi mức mật độ mười lần khi đang chạy (V04-04).

const CarModel := preload("res://traffic/car_model.gd")
const BikeModel := preload("res://traffic/bike_model.gd")

const JUNCTIONS := ["nga_tu_1", "nga_tu_2", "nga_tu_3"]
const LONGEST := 900.0
## Các mức hở để báo thân xe người chơi đi sát vật ven đường tới đâu, m.
const ROOMS: Array[float] = [0.0, 0.1, 0.25, 0.5, 1.0, 1.5, 2.0, 3.0]
## Thân xe người chơi không kể gương, gầm cách mặt đường 0,2 m.
const PLAYER_SIZE := Vector3(1.879, 1.44, 4.963)
## Loại đường theo đầu mã đoạn trong file mạng đường.
const KINDS := {
	"street": ["pho_dau", "pho_bai", "pho_1", "pho_2", "ngang_"], "avenue": ["dai_lo_"], "suburb": ["duong_ngoai", "pho_xa_"],
	"ramp": ["duong_len", "loi_ra"], "expressway": ["ct_"],
}
## Hình vẽ ở giữa hai nhịp (TICK) nên trễ hơn lõi nhiều nhất một nhịp, giây. Lúc đổi làn lõi chiếu xe sang làn mới, lệch thêm vài cm.
const DRAWN := 0.1
## Tài xế máy bám xe trước thì không phải phanh gấp hơn mức này, m/s².
const HARDEST := 8.0
## Trong khoảng này xe nào cũng phải có thân trong cảnh, m; ngắn hơn tầm vẽ một chút vì hình vẽ trễ hơn lõi một nhịp.
const NEAR := 880.0
## Chu kỳ đèn dài nhất trên tuyến không quá mức này, giây.
const CYCLES := 170.0
## Bàn chân trụ được trượt nhiều nhất chừng này, m/s [ước]: bằng một phần tám tốc độ đi, dưới mức mắt thấy từ ghế lái.
const MOST_SLIDE := 0.15
## Còn người trên vạch trước mũi xe thì xe phải xuống dưới mức này, m/s [ước]: gần như dừng, hãm lại ngay được.
const MOST_WHILE_CROSSING := 2.0
const Walkers := preload("res://traffic/walkers.gd")

var _main: Node3D
## Tình huống tự xảy ra: [giây của chuyến, mã].
var _sudden := []
var _hits := []
var _hidden := []
## Loại xe -> số hình đã dựng trước khi thử đổi mức.
var _most_before := {}
var _struck := []


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = HNHP
	add_child(_main)
	check("scene_opens", _main.error, "")
	if not failures:
		_main.traffic.scenario.connect(func(what: Dictionary) -> void:
			if not what.ended:
				_sudden.append([roundi(_main.seconds), what.id]))
		_main.traffic.hit.connect(func(id: int, speed: float) -> void: _hits.append([_main.place.x, speed, _main.traffic.core.call("car", id)]))
		_main.traffic.struck.connect(func(what: Dictionary) -> void: _struck.append(what))
		_main.traffic.blind_spot.connect(func(id: int, side: int) -> void: _hidden.append([id, side]))
		if (OS.get_cmdline_args() + OS.get_cmdline_user_args())[-1] == "hnhp_queue":
			await _queues()
			await _person_beside()
			await _late_on_the_crosswalk()
			await _hit()
			await _change_levels()
		else:
			await _among_traffic()
	finish()


func _among_traffic() -> void:
	var path: RoadPath = _main.path
	var car: Node3D = _main.car
	# Mức mặc định: không dòng Xong khi nào đòi đông hơn; các mức kia chạy ở lõi, `drive_among` của traffic_long.rs (V04-12).
	check("runs_at_the_usual_level", _main.traffic.level, Settings.SCHEMA.density.default)
	# Như người chơi mới: tình huống bất ngờ bật sẵn.
	_main.traffic.surprises = true
	_main.traffic.core.call("log_passages")
	_main.traffic.core.call("passages")
	var passed := {"vào": 0, "ra": 0, "sau nhà": 0}
	var in_view := []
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
	var gave_way := {}
	var walking := {}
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
		var pilot: RoutePilot = car.driver
		if pilot._sense.giving_way_to >= 0:
			gave_way[pilot._sense.giving_way_to] = roundf(s)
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
			var around: Dictionary = _main.traffic.core.call("people", car.position, 80.0, 1.0)
			for i in around.ids.size():
				walking.get_or_add(around.doings[i], {})[around.ids[i]] = true
		_count_passages(passed, in_view)
		if s >= next_mark:
			print("[DRIVE] t=%5.1fs s=%4.0f %5.1f km/h, %d xe" % [seconds_spent, s, v * 3.6, _main.traffic.cars().size()])
			next_mark = s + 500.0
	print("[DRIVE] %.0f giây, chậm gấp nhất %.1f m/s² ở %.0f, chạm %s, đã gặp %s" % [seconds_spent, hardest, hardest_at, _hits, met])
	print("[DRIVE] chỗ sát vật ven đường nhất: %s" % [near if near else "không thấy vật nào"])
	print("[DRIVE] xe máy ở điểm mù quá một giây: %d lần" % _hidden.size())
	print("[DRIVE] xe hiện ra và biến mất: %s" % passed)
	check("cars_come_and_go", passed["vào"] > 100 and passed["ra"] > 100, true)
	check("nothing_pops_in_or_out_of_view", in_view, [])
	print("[DRIVE] người đi bộ trong 80 m: %d đi trên vỉa hè, %d chờ qua đường, %d qua đường ; nhường khi đang chạy (người: lý trình) %s; chạm %s" % [
			walking.get(Walkers.WALK, {}).size(), walking.get(Walkers.WAIT, {}).size(), walking.get(Walkers.CROSS, {}).size(), gave_way, _struck])
	check("touches_nobody", _struck, [])
	print("[DRIVE] tình huống tự xảy ra (giây, mã): ", _sudden)
	check("sudden_things_happen_by_themselves", _sudden.is_empty(), false)
	check("meets_people_on_the_sidewalk_and_crossing", [walking.get(Walkers.WALK, {}).size() > 20, walking.get(Walkers.CROSS, {}).size() > 0], [true, true])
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


## V04-04 "không thấy xe xuất hiện hoặc biến mất ngay trước người chơi": mỗi lần như vậy phải ở ngoài tầm vẽ, hoặc sau dãy nhà theo lõi; dãy nhà của
## lõi so với nhà thật ở `_check_screens` của hnhp_scene.
func _count_passages(passed: Dictionary, in_view: Array) -> void:
	for p: Dictionary in _main.traffic.core.call("passages"):
		passed["vào" if p.entered else "ra"] += 1
		var far: float = _main.camera.global_position.distance_to(p.at.origin)
		passed["sau nhà"] += int(p.hidden == "Houses")
		if p.hidden == "" or (p.hidden == "Far" and far < (BikeModel.FAR if p.bike else CarModel.FAR)):
			in_view.append("%.0f m, %s" % [far, p])


## Đổi mức mười lần khi đang chạy: không dựng thừa hình, không sót node, xe thêm bớt ở chỗ khuất.
func _change_levels() -> void:
	var traffic: Node3D = _main.traffic
	traffic.amount = -1
	traffic.level = "vang"
	traffic.restart()
	traffic.core.call("log_passages")
	traffic.core.call("passages")
	var bodies: int = traffic.get_child_count()
	for kind: int in traffic._models:
		_most_before[kind] = traffic._models[kind].size()
	for body: Node in traffic.cars().values():
		if body.model:
			_most_before[body.get_meta("kind")] = _most_before.get(body.get_meta("kind"), 0) + 1
	var most := {}
	var counts := []
	var passed := {"vào": 0, "ra": 0, "sau nhà": 0}
	var in_view := []
	for level: String in ["un_tac", "vang", "cao_diem", "thua", "dong", "binh_thuong", "un_tac", "thua", "dong", "vang"]:
		Settings.set_value("density", level)
		traffic.set_level(level)
		for i in 240:
			await frames(1)
			_count_passages(passed, in_view)
			var used := {}
			for body: Node in traffic.cars().values():
				if body.model:
					var kind: int = body.get_meta("kind")
					used[kind] = used.get(kind, 0) + 1
			for kind: int in used:
				most[kind] = maxi(most.get(kind, 0), used[kind])
		counts.append(traffic.core.call("count"))
	var made := {}
	for body: Node in traffic.cars().values():
		if body.model:
			made[body.get_meta("kind")] = made.get(body.get_meta("kind"), 0) + 1
	for kind: int in traffic._models:
		made[kind] = made.get(kind, 0) + traffic._models[kind].size()
	Settings.set_value("density", Settings.SCHEMA.density.default)
	print("[DRIVE] đổi mức mười lần, số xe sau mỗi lần %s; %s; hình đã dựng theo loại %s" % [counts, passed, made])
	check("levels_change_the_traffic", counts[0] > counts[1] and counts[6] > counts[0], true)
	check("no_new_bodies", traffic.get_child_count(), bodies)
	# Mỗi loại chỉ dựng đúng bằng số hình đã dùng cùng lúc nhiều nhất từ lúc mở cảnh.
	check("no_model_is_left_behind", made.keys().filter(func(k: int) -> bool: return made[k] > maxi(most[k], _most_before.get(k, 0))), [])
	check("changes_stay_out_of_view", in_view, [])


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
	var kinds: Array = _main.traffic.core.call("kinds")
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
		var near: Dictionary = _main.traffic.core.call("near", _main.car.global_position, NEAR, 1.0)
		check_quiet("one_node_per_car_in_view", Array(near.ids).all(func(id: int) -> bool: return cars.has(id)), true)
		# Các ngã tư ở xa hơn tầm vẽ thì hỏi lõi.
		var all: Dictionary = _main.traffic.core.call("near", _main.car.global_position, INF, 1.0)
		for n in all.ids.size():
			var id: int = all.ids[n]
			var at: Transform3D = all.at[n]
			var kind: Dictionary = kinds[all.kinds[n]]
			var on: Dictionary = _main.traffic.core.call("car", id)
			var body: Node3D = cars.get(id)
			if body:
				apart = maxf(apart, body.position.distance_to(on.at.origin) - on.speed * TICK)
				if kind.bike and body.get_child_count() > 1:
					# Hình xe nghiêng quanh vệt bánh, nên chân xe luôn ở đúng chỗ của thân.
					bikes_apart = maxf(bikes_apart, body.get_child(1).global_position.distance_to(on.at.origin) - on.speed * TICK)
				tilted = maxf(tilted, body.basis.y.angle_to(on.at.basis.y))
			var nose: Vector3 = at * Vector3(0, 0, -kind.size.z / 2)
			var was: Vector3 = noses.get(id, nose)
			noses[id] = nose
			for l: Dictionary in lines:
				if nose.distance_to(l.from) > 25.0:
					continue
				var light := _light(l, on)
				if light == "red" and on.speed < 0.1 and on.get("segment", "") == l.segment and _beyond(l, nose) < 0.0 and _beyond(l, nose) > -8.0:
					waited.get_or_add(l.node, {})[id] = true
					if kind.bike:
						bikes.get_or_add(l.node, {})[id] = true
				if _beyond(l, was) < 0.0 and _beyond(l, nose) >= 0.0 and _between(l, nose) and on.get("segment", l.segment) == l.segment and _faces(l, at):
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


## Một người đi trên vỉa hè cạnh xe người chơi: hình ở đúng chỗ lõi nói, và bàn chân đang trụ đứng yên trên mặt đất.
func _person_beside() -> void:
	var core: RefCounted = _main.traffic.core
	var path: RoadPath = _main.path
	var s: float = path.starts[path.segments.find("pho_1")] + 60.0
	_main.car.reset(path.upright(s, path.lane_x(s, 1)))
	_main.place.x = s
	_main._track()
	var ids := []
	_main.traffic.staged = func() -> void:
		var on: Dictionary = path.net.call("locate", path.at(s, path.lane_x(s, 1)), path.heading(s))
		ids.append(core.call("place_walker", "nguoi_nam_tre", on.segment, 1, on.s - 8.0, 2.0))
		core.call("send_walker", ids[0], on.segment, 1, on.s + 25.0)
	_main.traffic.people = 0
	_main.traffic.restart()
	_main.traffic.staged = Callable()
	check("someone_walks_beside_the_player", [ids[0] > 0, _main.traffic.walkers.shown().has(ids[0])], [true, true])
	if not _main.traffic.walkers.shown().has(ids[0]):
		return
	var model: Node3D = _main.traffic.walkers.shown()[ids[0]]
	var from := model.position
	var apart := 0.0
	var was: Array[Vector3] = []
	var slide := 0.0
	var steps := 0
	for i in 60 * 6:
		await frames(1)
		var on: Dictionary = core.call("walker", ids[0])
		if on.is_empty():
			break
		apart = maxf(apart, model.global_position.distance_to(on.at.origin) - on.speed * TICK)
		var feet: Array[Vector3] = model.feet()
		# Hai giây đầu còn đang lấy đà.
		if i > 120 and on.speed > 0.5 and not feet.is_empty() and was.size() == feet.size():
			# Bàn chân thấp hơn là chân trụ.
			var moved := INF
			for f in feet.size():
				moved = minf(moved, Vector2(feet[f].x - was[f].x, feet[f].z - was[f].z).length())
			slide += moved
			steps += 1
		was = feet
	var bodies: Array = _main.traffic.get_children().filter(func(n: Node) -> bool: return n.name.begins_with("Walker") and not n.get_child(0).disabled)
	var walked := from.distance_to(model.position)
	print("[DRIVE] người cạnh xe: đi %.1f m, hình lệch lõi %.3f m, chân trụ trượt trung bình %.3f m/s" % [walked, apart, slide / maxf(steps, 1) * 60.0])
	check("people_are_drawn_where_the_core_says", [walked > 4.0, apart < DRAWN], [true, true])
	check("a_person_nearby_is_solid", bodies.size(), 1)
	# Clone mới chưa dựng model thì không có xương để đo.
	if steps > 0:
		check("feet_do_not_slide", slide / steps * 60.0 < MOST_SLIDE, true)


## Đường không có xe nào khác. Một người vừa xuống tới lòng đường thì đèn của người chơi sang xanh, xe đang đứng cách vạch một quãng bắt đầu đi.
func _late_on_the_crosswalk() -> void:
	var core: RefCounted = _main.traffic.core
	var path: RoadPath = _main.path
	var start: float = path.starts[path.segments.find("pho_1")]
	var line: Dictionary = _main.signals.on_route(path).filter(func(l: Dictionary) -> bool: return l.segment == "pho_1")[0]
	for sees: bool in [true, false]:
		_struck.clear()
		_wait_for("pho_1", "red", 18.0)
		var s: float = line.s - RoutePilot.NOSE - 14.0
		_main.car.driver = Still.new()
		_main.car.reset(path.upright(s, path.drive_x(s)))
		_main.place.x = s
		_main._track()
		var ids := []
		_main.traffic.amount = 0
		_main.traffic.people = 0
		_main.traffic.staged = func() -> void:
			# Vạch nằm ngay sau vạch dừng; đứng sát bờ bên phải, sang bờ bên trái.
			var on: Dictionary = path.net.call("locate", path.at(line.s, path.lane_x(line.s - 1.0, 1)), path.heading(line.s - 1.0))
			ids.append(core.call("place_walker", "nguoi_ba", on.segment, 1, on.s, 0.5))
			core.call("send_walker", ids[0], on.segment, -1, on.s - 30.0)
		_main.traffic.restart()
		_main.traffic.staged = Callable()
		var id: int = ids[0]
		# Đợi họ xuống hẳn lòng đường: đèn đổi lúc còn trên bờ thì họ ở lại.
		var stepped_down := func() -> bool:
			var on: Dictionary = core.call("walker", id)
			return on.get("crossing", false) and path.locate(on.at.origin, line.s).y < path.edge_at(line.s, 1)
		check("someone_steps_on_the_crosswalk", await wait_for(stepped_down, 20.0), true)
		_wait_for("pho_1", "green", 15.0)
		var pilot := RoutePilot.new(path, s, _main.signals, _main.traffic)
		if not sees:
			pilot._sense = null
		_main.car.driver = pilot
		var slowest := INF
		var passed_on := false
		var fastest := 0.0
		for i in 60 * 14:
			await frames(1)
			var v: float = _main.car.state.speed
			fastest = maxf(fastest, v)
			var crossing: bool = core.call("walker", id).get("crossing", false)
			if crossing and _main.place.x > s + 6.0:
				slowest = minf(slowest, v)
			passed_on = passed_on or _main.place.x > line.s + 5.0
			if passed_on or not _struck.is_empty():
				break
		print("[DRIVE] đèn xanh mà còn người trên vạch, tài xế %s: nhanh nhất %.1f m/s, chậm nhất %.1f m/s lúc họ còn trên vạch, chạm %s" % [
				"nhìn người" if sees else "không nhìn", fastest, slowest, _struck])
		if sees:
			check("gives_way_to_someone_crossing", [_struck.size(), fastest > 3.0, slowest < MOST_WHILE_CROSSING, passed_on], [0, true, true, true])
		else:
			check("a_touch_is_reported", [_struck.size(), _struck.size() == 1 and _struck[0].on_crosswalk, _struck.size() == 1 and _struck[0].id == id], [1, true, true])
	_main.traffic.amount = -1
	_main.traffic.people = -1


## Vặn đồng hồ đèn tới lúc hướng đi thẳng của đoạn vừa sang màu này và còn ít nhất chừng ấy giây. Chỉ dùng khi đường không có xe.
func _wait_for(segment: String, color: String, left: float) -> void:
	while true:
		var light: Dictionary = _main.signals.light_for(segment, 1, "straight")
		if light.light == color and light.left >= left:
			return
		_main.signals.time += 0.5


func _hit() -> void:
	var path: RoadPath = _main.path
	var traffic: Node3D = _main.traffic
	var s: float = path.starts[path.segments.find("dai_lo_1")] + 60.0
	_hits.clear()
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


func _faces(l: Dictionary, at: Transform3D) -> bool:
	return -at.basis.z.dot(l.ahead) > 0.7


class Still:
	func drive(_car: Node3D, _delta: float) -> Dictionary:
		return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 1.0, "gear": ""}


## Vào số D rồi đạp hết ga, không nhìn ai.
class Rammer:
	func drive(car: Node3D, _delta: float) -> Dictionary:
		var ready: bool = car.state.selector == "D"
		return {"throttle": 1.0 if ready else 0.0, "brake": 0.0 if ready else 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "" if ready else "D"}
