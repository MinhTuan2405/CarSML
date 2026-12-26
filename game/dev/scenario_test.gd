extends "res://dev/route_test.gd"
## Bảo vệ: V04-05, Xong khi: bốn tình huống gọi được bằng mã, người lái cẩn thận (chậm 1 giây) thoát được bằng xe thật trong cảnh thật: không va chạm, không leo
## vỉa hè, không vượt đèn đỏ; cùng seed thì cùng một diễn biến; không phản ứng thì va chạm. Việc 2: xe hỏng nháy đèn báo nguy, xe đỗ là vật cứng. Việc 5: câu báo sau
## tình huống, công tắc trong Cài đặt.
## hnhp_scenarios  Cả bốn tình huống lần lượt trong một cảnh. Nhiều seed và mọi cách diễn ra: lõi, traffic_scenarios.rs.

const Stage := preload("res://dev/scenario_stage.gd")
const LatePilot := preload("res://dev/late_pilot.gd")
const FOUR := ["phanh_gap", "cat_dau", "nguoi_bang_ngang", "xe_hong"]
## Một lượt không quá chừng này giây.
const LONGEST := 130.0

var _main: Node3D
var _touched := []
var _told := []


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = HNHP
	add_child(_main)
	check("scene_opens", _main.error, "")
	if not failures:
		_main.traffic.hit.connect(func(id: int, speed: float) -> void: _touched.append([id, speed]))
		_main.traffic.struck.connect(func(what: Dictionary) -> void: _touched.append(what))
		_main.traffic.scenario.connect(func(what: Dictionary) -> void: _told.append(what))
		_main.traffic.level = "thua"
		check("unknown_name", Stage.open(_main, "khong_co"), {})
		_parked()
		for id: String in FOUR:
			var safe := await _play(id, false)
			check("%s_is_handled" % id, [safe.began, safe.ended, safe.touched, safe.kerb, safe.red], [true, true, [], false, []])
			check("%s_is_explained" % id, safe.banner.begins_with("Vừa rồi"), true)
			if id == "xe_hong":
				check("both_signals_blink", safe.hazards, true)
			# Cũng cảnh ấy mà không phản ứng thì phải chạm: thoát được ở trên là nhờ người lái, không phải xe kia tự né hộ.
			var careless := await _play(id, true)
			check("%s_unhandled_is_a_crash" % id, [careless.began, careless.touched.is_empty()], [true, false])
			if id == "nguoi_bang_ngang":
				# Hai lượt cùng seed: mọi xe và mọi người ở đúng một chỗ, tới từng bit.
				check("same_seed_same_run", (await _play(id, true)).print, careless.print)
		_switch()
	finish()


## Lái qua một tình huống. `careless`: từ lúc nó bắt đầu thì không nhìn gì nữa.
func _play(id: String, careless: bool) -> Dictionary:
	_touched.clear()
	_told.clear()
	var start := Stage.open(_main, id, 1)
	var path: RoadPath = _main.path
	var car: Node3D = _main.car
	var pilot := LatePilot.new(path, _main.place.x, _main.signals, _main.traffic)
	car.driver = pilot
	var out := {"began": false, "ended": false, "touched": [], "kerb": false, "red": [], "banner": "", "hazards": false, "print": 0}
	var lights: Array = _main.signals.on_route(path)
	var was: float = _main.place.x + RoutePilot.NOSE
	var spent := 0.0
	var both := 0
	while spent < LONGEST and not out.ended and _touched.is_empty():
		await frames(1)
		spent += 1.0 / 60
		for what: Dictionary in _told:
			out["ended" if what.ended else "began"] = true
		pilot.eyes.blind = careless and out.began
		var s: float = _main.place.x
		# Mép ngoài của thân xe còn trong lòng đường.
		out.kerb = out.kerb or absf(_main.place.y) + 0.94 > absf(path.edge_at(s, signf(_main.place.y)))
		for l: Dictionary in lights:
			if was < l.s and s + RoutePilot.NOSE >= l.s and _main.signals.light_for(l.segment, l.lane, l.turn).light == "red":
				out.red.append(l.segment)
		was = s + RoutePilot.NOSE
		var now: Dictionary = _main.traffic.core.call("scenario")
		if now.get("playing", false) and not now.cars.is_empty():
			var actor: Dictionary = _main.traffic.core.call("car", now.cars[0])
			both += int(actor.get("left_lamp", false) and actor.get("right_lamp", false))
	out.hazards = both > 30
	out.touched = _touched.duplicate(true)
	out.print = _main.traffic.core.call("print_of_everything")
	await frames(2)
	out.banner = _main.hud.banner_text()
	print("[DRIVE] %s chỗ %d%s: %.0f giây, %s" % [id, start.place, ", không phản ứng" if careless else "", spent, out])
	return out


## Xe đỗ có hình, có thân cứng, nằm trên vỉa hè.
func _parked() -> void:
	var parked: Array = _main.traffic.parked.get_children()
	check("parked_cars", parked.size() >= 4, true)
	for body: StaticBody3D in parked:
		var at: Vector2 = _main.path.locate(body.position)
		check("%s_is_off_the_road" % body.name, absf(at.y) - 1.09 > absf(_main.path.edge_at(at.x, signf(at.y))), true)
		_query.shape = _box
		_box.size = Vector3(0.5, 0.5, 0.5)
		_query.transform = Transform3D(Basis(), body.position + Vector3(0, 1, 0))
		_query.collision_mask = 0xFFFFFFFF
		var hits: Array[Dictionary] = _main.get_world_3d().direct_space_state.intersect_shape(_query)
		check("%s_is_solid" % body.name, hits.any(func(h: Dictionary) -> bool: return h.collider == body), true)


## Bài thử thì tình huống tắt sẵn, để không xen vào bài về chuyện khác. Khi chơi thì công tắc trong Cài đặt bật tắt ngay ở cảnh đang chạy; tắt rồi thì lõi không
## bắt đầu cái nào: `comes_by_itself_and_not_too_often` của lõi.
func _switch() -> void:
	var is_on := func() -> bool: return _main.traffic.core.call("scenarios_on")
	var seen := [is_on.call()]
	_main.traffic.surprises = true
	seen.append(is_on.call())
	for on: bool in [false, true]:
		Settings.set_value("scenarios", on)
		seen.append(is_on.call())
		_main.traffic.restart()
		seen.append(is_on.call())
	_main.traffic.surprises = false
	check("off_in_tests_and_follows_the_setting", seen, [false, true, false, false, true, true])
