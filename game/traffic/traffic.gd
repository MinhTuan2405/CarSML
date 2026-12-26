extends Node3D
## Xe do máy lái trên đường. Lõi Rust (`CarSmlTraffic`) quyết định mọi chuyển động theo nhịp cố định; file này đưa đồng hồ đèn và chỗ của
## người chơi vào lõi, rồi vẽ các xe ở giữa hai nhịp và đặt thân va chạm.
##
## Mạng đường ghi `traffic` thì lõi giữ số xe theo mức mật độ `level` (data/traffic/density.toml). Mạng không ghi thì xếp đúng danh sách
## `traffic` của tuyến. Mỗi con trực tiếp là thân va chạm của một xe (hay của một người đi bộ ở gần), tạo sẵn một lần để camera biết hết; xe ngoài
## tầm vẽ thì không có thân. Hình người đi bộ ở `walkers.gd`.

const RoadPath := preload("res://world/road_path.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const CarModel := preload("res://traffic/car_model.gd")
const BikeModel := preload("res://traffic/bike_model.gd")
const CarBeams := preload("res://traffic/car_beams.gd")
const Walkers := preload("res://traffic/walkers.gd")
const Parked := preload("res://traffic/parked.gd")

## Gầm xe cách mặt đường chừng này, m: hộp va chạm bắt đầu từ đó.
const CLEARANCE := 0.2
const PLAYER_HALF := Vector2(0.94, 2.48)
## Trong khoảng này mới có hộp va chạm, m.
const SOLID_RANGE := 150.0
## Mức đồ họa giới hạn số xe được vẽ (`cars_drawn`) thì chỉ vẽ các xe gần nhất, nhưng không bao giờ bỏ xe gần hơn mức này, m `[ước]`: hơn quãng
## phanh ở 100 km/h.
const ALWAYS_DRAWN := 200.0
## Tầm vẽ co giãn theo giới hạn đó nhanh nhất chừng này m/s, để xe không nhấp nháy ở mép.
const REACH_SPEED := 40.0
## Khung hình bị khựng lâu thì mô phỏng bù nhiều nhất chừng này giây.
const MOST_CATCH_UP := 0.25
## Mỗi khung hình dựng thêm nhiều nhất chừng này hình xe; xe mới vào tầm nhìn còn ở rất xa.
const BUILDS_PER_FRAME := 1
## Tài xế máy của bài thử coi là cùng làn khi hai thân xe cách nhau theo bề ngang dưới mức này, m.
const SAME_LANE := 0.4
const LOOK_AHEAD := 200.0
## Xi nhan của người chơi (`CarLights`) theo cách lõi giao thông ghi.
const SIGNALS := {"left": -1, "right": 1}

## Thân va chạm của một xe, giữ sẵn các phần của nó: có hơn hai trăm xe nên mỗi khung hình không tìm lại từng node.
class Shell extends StaticBody3D:
	var shape := CollisionShape3D.new()
	## `CarModel` hoặc `BikeModel`; null là chưa có hình.
	var model: Node3D
	var bike := false
	## Khung hình cuối cùng xe này còn trong lõi.
	var seen := 0


var running := true
## Xe người chơi, để các xe khác nhường và tránh. main.gd gán.
var player: Node3D
## Đèn tín hiệu, giữ đồng hồ đèn. Mạng không có đèn thì để trống.
var signals: Node3D
## Mức mật độ, `id` trong data/traffic/density.toml. Đổi bằng `set_level`: xe thêm bớt dần ở chỗ khuất.
var level: String = Settings.value("density")
## Số xe muốn có, thay cho mức mật độ; -1 là theo mức. Đổi rồi gọi `restart`. Cho bài thử và chụp ảnh.
var amount := -1
## Số xe máy muốn có; -1 là theo mức, nhưng đã đặt `amount` thì mặc định không có xe máy nào.
var bikes := -1
## Số người đi bộ muốn có trên mọi vỉa hè; -1 là theo từng khu trong file, nhưng đã đặt `amount` thì mặc định không có ai.
var people := -1
## Gọi trong `restart` trước khi rải xe, để cảnh chụp ảnh đặt vài xe vào chỗ định trước.
var staged := Callable()
## Tình huống bất ngờ có được tự xảy ra không, nếu Cài đặt cũng bật. Bài thử, ảnh chụp, đo FPS thì không, trừ khi chính nó cần và tự bật: một xe phanh gấp
## hay tạt đầu làm sai số đo của bài về chuyện khác.
var surprises := not _is_test():
	set(on):
		surprises = on
		if running and core:
			core.call("set_scenarios", _wants_scenarios())
## Dựng sẵn một tình huống ở lần `restart` tới: kết quả của `core.scenario_start`. Dùng một lần.
var rehearsal := {}
## Người chơi đã chạm vào xe `id` ở tốc độ tương đối `speed`, m/s.
signal hit(id: int, speed: float)
## Xe máy `id` đã ở trong điểm mù của người chơi quá một giây; `side` -1 là bên trái. Lõi chỉ báo, chưa ai dùng (V04-05, v0.5).
signal blind_spot(id: int, side: int)
## Xe người chơi vừa chạm một người đi bộ: `id`, `at`, `speed` (m/s), `on_crosswalk`, `light` (đèn của xe ở vạch đó, rỗng là không có đèn). Chỉ ghi
## lại, không kết luận lỗi của ai (mục 27); người đó đứng lại rồi lùi về mép đường.
signal struck(what: Dictionary)
## Tình huống bất ngờ vừa bắt đầu hay vừa xong: `id` (mã đầy đủ trong data/scenarios), `name`, `place`, `ended`.
signal scenario(what: Dictionary)

var core: RefCounted
## Đèn xe rọi mặt đường lúc trời tối. Đứng cạnh node này trong cây chứ không phải con: mỗi con trực tiếp là thân một xe.
var beams := CarBeams.new()
## Khung hình vừa rồi: thời gian lõi chạy các nhịp, và thời gian đặt hình các xe, micro giây; cho dev/route_bench.gd.
var core_usec := 0
var draw_usec := 0
## Hình người đi bộ, cũng đứng cạnh node này. Thân va chạm của họ là con của node này.
var walkers: Walkers
## Xe đỗ trên vỉa hè, cũng đứng cạnh node này.
var parked: Parked
var _path: RoadPath
var _kinds: Array[Dictionary] = []
var _tick := 0.05
var _late := 0.0
var _clock := 0.0
var _seed := 0
var _frame := 0
## Thân xe đang dùng: id -> Shell; các thân đang rảnh; hình đang rảnh theo loại.
var _bodies := {}
var _idle: Array[Shell] = []
var _models := {}
## Đang vẽ tới bao xa, m; ngắn hơn tầm của mức đồ họa khi số xe bị giới hạn.
var _reach := 0.0


func _init(road_path: RoadPath) -> void:
	_path = road_path
	core = ClassDB.instantiate("CarSmlTraffic")


func _ready() -> void:
	var error: String = core.call("open", _path.net)
	if error != "":
		push_error("Không mở được giao thông: " + error)
		running = false
		return
	_kinds.assign(core.call("kinds"))
	_tick = core.call("tick")
	for kind in _kinds:
		if kind.bike:
			BikeModel.prepare(kind)
		else:
			CarModel.prepare(kind)
	walkers = Walkers.new(core)
	walkers.prepare(self)
	parked = Parked.new(core, _kinds)
	Settings.changed.connect(_on_setting)
	_seed = 1 if _is_test() else randi()
	var most: int = core.call("levels").most if by_level() else 0
	for i in maxi(most, _path.data.traffic.size()):
		_add_body()


## Chạy thử, chụp ảnh, đo FPS thì mỗi lần phải ra cùng một dòng xe.
static func _is_test() -> bool:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	return load("res://boot.gd").MODES.keys().any(func(flag: String) -> bool: return args.has(flag))


func _wants_scenarios() -> bool:
	return surprises and Settings.value("scenarios")


func _on_setting(key: String) -> void:
	if key == "scenarios" and running:
		core.call("set_scenarios", _wants_scenarios())


## Lần `restart` tới dùng seed này, để ra cùng một dòng xe và cùng một tình huống.
func reseed(number: int) -> void:
	_seed = number - 1


## Đưa mọi xe, mọi người về đúng lúc lưu chuyến (`CarSmlTrip`). Gọi sau `restart`. Không được thì giữ các xe vừa rải, trả lý do.
func resume(trip: Object) -> String:
	var error: String = trip.call("restore_traffic", core)
	if error == "":
		core.call("set_scenarios", _wants_scenarios())
		_late = 0.0
		for id: int in _bodies.keys():
			_release(id)
		walkers.restart(_seed)
		_draw(1.0, 0.0, 1000)
	return error


## Mạng này có xe theo mức mật độ không.
func by_level() -> bool:
	return core.call("has_density", _path.net)


## Đổi mức mật độ khi đang chạy: số xe về mức mới dần dần, không xe nào hiện ra hay biến mất trước mắt người chơi.
func set_level(to: String) -> void:
	level = to
	if running and by_level() and amount < 0 and bikes < 0:
		core.call("set_density", level)


func _target() -> int:
	return amount if amount >= 0 else int(core.call("wanted_cars"))


func _wanted_bikes() -> int:
	if bikes >= 0:
		return bikes
	return 0 if amount >= 0 else int(core.call("wanted_bikes"))


func _wanted_people() -> int:
	if people >= 0:
		return people
	return 0 if amount >= 0 else -1


func _add_body() -> void:
	# Không dùng AnimatableBody3D: nó làm Jolt thức ở mọi nhịp và chia việc cho mọi luồng dù không có gì để giải (V02-09). Xe
	# người chơi chỉ dò hình dạng, không cần vận tốc của vật; không có vật rắn nào trong cảnh bị xe này đẩy.
	var body := Shell.new()
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	body.shape.shape = BoxShape3D.new()
	body.shape.disabled = true
	body.add_child(body.shape)
	body.visible = false
	add_child(body)
	_idle.append(body)


## Bỏ hết xe rồi xếp lại, chừa chỗ quanh người chơi. Gọi lúc mở cảnh, về điểm đầu, và sau khi đặt xe người chơi sang chỗ khác.
func restart() -> void:
	if _kinds.is_empty():
		return
	_seed += 1
	_late = 0.0
	core.call("start", _seed, _time())
	_tell_player()
	if staged.is_valid():
		staged.call()
	if by_level():
		core.call("set_density", level)
	if amount >= 0 or bikes >= 0:
		var count := Vector2i(_target(), _wanted_bikes())
		core.call("set_target", count.x)
		core.call("set_bikes", count.y)
	elif not by_level():
		_place_list()
		core.call("set_target", core.call("count"))
		core.call("set_bikes", 0)
	core.call("set_people", _wanted_people())
	core.call("set_scenarios", _wants_scenarios())
	if rehearsal.is_empty() or not core.call("rehearse", rehearsal.case, rehearsal.place):
		core.call("populate")
	rehearsal = {}
	walkers.restart(_seed)
	for id: int in _bodies.keys():
		_release(id)
	_reach = 0.0
	_draw(1.0, 0.0, 1000)


## Xếp các xe trong danh sách `traffic` của tuyến, quanh người chơi hoặc quanh điểm đầu.
func _place_list() -> void:
	var from := _path.start
	if player:
		var here := _path.locate(player.position)
		if absf(here.y) < 40.0:
			from = here.x
	for t: Dictionary in _path.data.traffic:
		var way := signf(t.lane)
		var s := wrapf(from + t.ahead, 20.0, _path.length - 20.0)
		if not _path.has_lanes(s, way):
			continue
		var at := _path.at(s, _path.lane_x(s, int(t.lane)))
		var on: Dictionary = _path.net.call("locate", at, _path.heading(s) + (PI if way < 0.0 else 0.0))
		if on.is_empty() or on.junction != "" or on.lane == 0 or (player and player.position.distance_to(at) < 15.0):
			continue
		var id: int = core.call("place", t.model, on.segment, on.lane, on.s, 0.0)
		core.call("direct", id, t.kmh / 3.6, "")


func _process(delta: float) -> void:
	if not running or _kinds.is_empty():
		return
	_clock += delta
	_late = minf(_late + delta, MOST_CATCH_UP)
	var from := Time.get_ticks_usec()
	_tell_player()
	while _late >= _tick:
		_late -= _tick
		core.call("step", _time() - _late)
	core_usec = Time.get_ticks_usec() - from
	for e: Dictionary in core.call("events"):
		if e.kind == "hit":
			hit.emit(e.id, e.speed)
		elif e.kind == "blind_spot":
			blind_spot.emit(e.id, e.side)
		elif e.kind == "struck":
			struck.emit(e)
		elif e.kind == "scenario":
			scenario.emit(e)
		else:
			print("[TRAFFIC] xe %d đứng %.0f giây vì %s: %s" % [e.id, e.seconds, e.why, core.call("car", e.id)])
	from = Time.get_ticks_usec()
	_draw(_late / _tick, delta, BUILDS_PER_FRAME)
	draw_usec = Time.get_ticks_usec() - from


func _time() -> float:
	return signals.time if signals else _clock


func _tell_player() -> void:
	var far := Lod.scale(Lod.FAR)
	core.call("set_sight", CarModel.FAR * far, BikeModel.FAR * far)
	if player:
		core.call("set_player", player.global_transform, player.state.get("velocity", Vector3.ZERO), PLAYER_HALF)
		# Người chơi giả của vài bài thử không có đèn.
		var lights: Object = player.get("lights")
		core.call("set_player_signal", SIGNALS.get(lights.state.get("turn", ""), 0) if lights else 0)
	else:
		core.call("no_player")


## Đặt mọi xe vào chỗ của nó ở giữa hai nhịp. `builds` là số hình xe được dựng thêm trong lần này.
func _draw(blend: float, delta: float, builds: int) -> void:
	var eye := player.global_position if player else _path.at(_path.start, 0.0)
	_set_reach(eye, delta)
	var now: Dictionary = core.call("near", eye, _reach, blend)
	# Lấy ra biến có kiểu một lần: đọc từ Dictionary ở mỗi xe thì tốn gấp mấy lần.
	var ids: PackedInt32Array = now.ids
	var kinds: PackedInt32Array = now.kinds
	var places: Array[Transform3D] = now.at
	var speeds: PackedFloat32Array = now.speeds
	var bends: PackedFloat32Array = now.bends
	var lamps: PackedInt32Array = now.lamps
	var dark := is_dark()
	var lit := []
	_frame += 1
	for i in ids.size():
		var id := ids[i]
		var body: Shell = _bodies.get(id)
		if body == null:
			body = _take(id, kinds[i])
		body.seen = _frame
		var at := places[i]
		var distance := eye.distance_to(at.origin)
		var solid := distance <= SOLID_RANGE
		if body.shape.disabled == solid:
			body.shape.disabled = not solid
		body.transform = at
		if body.model == null:
			if builds <= 0:
				continue
			builds -= int(_dress(body))
		if body.bike:
			body.model.ride(speeds[i], bends[i], delta, distance)
		body.model.show_at(distance, speeds[i] * delta)
		body.model.lamps.show_lamps(lamps[i], dark)
		if dark and distance < CarBeams.NEAR:
			lit.append([distance, id, body, size_of(id).z / 2])
	if _bodies.size() > ids.size():
		for id: int in _bodies.keys():
			if _bodies[id].seen != _frame:
				_release(id)
	if walkers.get_parent() == null:
		get_parent().add_child(walkers)
	walkers.follow(eye, blend, delta, builds)
	if parked.get_parent() == null:
		get_parent().add_child(parked)
	if dark and beams.get_parent() == null:
		get_parent().add_child(beams)
	beams.follow(lit, delta)


## Tầm vẽ của lần này: tầm của mức đồ họa, hoặc gần hơn cho vừa số xe mà mức ấy cho vẽ.
func _set_reach(eye: Vector3, delta: float) -> void:
	var full := CarModel.FAR * Lod.scale(Lod.FAR)
	var most: int = Lod.level.get("cars_drawn", 0)
	var to := clampf(core.call("reach_of", eye, most), minf(ALWAYS_DRAWN, full), full) if most > 0 else full
	_reach = move_toward(_reach, to, REACH_SPEED * delta) if _reach > 0.0 else to


## Trời có đang tối không; cảnh không có trời riêng thì coi là ban ngày.
func is_dark() -> bool:
	var sky: Variant = get_parent().get("surroundings")
	return sky != null and sky.is_night()


func _take(id: int, kind: int) -> Shell:
	if _idle.is_empty():
		_add_body()
	var body: Shell = _idle.pop_back()
	var size: Vector3 = _kinds[kind].size
	body.shape.shape.size = size - Vector3(0, CLEARANCE, 0)
	body.shape.position.y = (size.y + CLEARANCE) / 2
	body.bike = _kinds[kind].bike
	body.set_meta("kind", kind)
	body.set_meta("id", id)
	body.visible = true
	_bodies[id] = body
	return body


## Gắn hình cho xe; trả true khi phải dựng mới.
func _dress(body: Shell) -> bool:
	var kind: int = body.get_meta("kind")
	var idle: Array = _models.get(kind, [])
	var fresh := idle.is_empty()
	var model: Node3D = (BikeModel.new(_kinds[kind]) if body.bike else CarModel.new(_kinds[kind])) if fresh else idle.pop_back()
	if body.bike:
		model.dress(hash([_seed, body.get_meta("id")]))
	body.add_child(model)
	body.model = model
	# Mức đồ họa có thể đã đổi trong lúc hình này nằm chờ.
	Lod.refresh(model)
	return fresh


func _release(id: int) -> void:
	var body: Shell = _bodies[id]
	_bodies.erase(id)
	if body.model:
		body.remove_child(body.model)
		_models.get_or_add(body.get_meta("kind"), []).append(body.model)
		body.model = null
	body.shape.disabled = true
	body.visible = false
	_idle.append(body)


func _exit_tree() -> void:
	for kind: int in _models:
		for model: Node in _models[kind]:
			model.free()
	_models.clear()
	BikeModel.clear()
	if beams.get_parent() == null:
		beams.free()
	if walkers and walkers.get_parent() == null:
		walkers.free()
	if parked and parked.get_parent() == null:
		parked.free()


## Các xe trong tầm vẽ: id -> thân xe (StaticBody3D, đặt ở chỗ đang vẽ). Thêm về một xe thì hỏi `core.car(id)`; mọi xe trên mạng thì `core.near`.
func cars() -> Dictionary:
	return _bodies


func is_bike(id: int) -> bool:
	return _kinds[_bodies[id].get_meta("kind")].bike


func size_of(id: int) -> Vector3:
	return _kinds[_bodies[id].get_meta("kind")].size


## Khoảng trống (m) và tốc độ (m/s) của xe gần nhất phía trước, tính từ mũi xe đang đứng ở (lý trình `s`, lệch ngang `x`) của `path`.
## `way` là 1 hoặc -1 theo chiều chạy. Cho tài xế máy của bài thử; xe do máy lái không dùng hàm này.
func gap_ahead(s: float, x: float, way: float, half_length: float, path := _path) -> Dictionary:
	var best := {"gap": INF, "speed": INF}
	var here := path.at(s, x)
	for id: int in _bodies:
		var body: StaticBody3D = _bodies[id]
		if absf(body.position.y - here.y) > 4.0 or here.distance_to(body.position) > LOOK_AHEAD:
			continue
		var at := path.locate(body.position, s)
		var along := (at.x - s) * way
		if along < 0.0:
			continue
		# Xe nằm chéo thì chiếm bề ngang nhiều hơn.
		var size := size_of(id)
		var forward := path.upright(at.x, 0.0).basis.inverse() * -body.basis.z
		var wide := (absf(forward.z) * size.x + absf(forward.x) * size.z) / 2
		var deep := (absf(forward.z) * size.z + absf(forward.x) * size.x) / 2
		if absf(at.y - x) > wide + PLAYER_HALF.x + SAME_LANE:
			continue
		var gap := along - deep - half_length
		if gap < best.gap:
			best.gap = gap
			best.speed = maxf(0.0, core.call("car", id).speed * -forward.z * way)
	return best
