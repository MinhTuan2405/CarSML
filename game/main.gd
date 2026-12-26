extends Node3D
## Cảnh chơi: ghép đường, cảnh, xe người chơi, gương, giao thông và giao diện, theo dõi vị trí trên tuyến.
## Mỗi phần nằm ở file riêng; file này chỉ nối chúng lại.

signal arrived
## Xe vừa được đưa về điểm đầu.
signal restarted

const RoadPath := preload("res://world/road_path.gd")
const Surroundings := preload("res://world/environment.gd")
const Road := preload("res://world/road.gd")
const Stream := preload("res://world/stream.gd")
const Lod := preload("res://world/lod.gd")
const Roadside := preload("res://world/roadside.gd")
const RouteScenery := preload("res://world/route_scenery.gd")
const Yard := preload("res://world/yard.gd")
const Signs := preload("res://world/signs/signs.gd")
const Signals := preload("res://world/signs/signals.gd")
const Traffic := preload("res://traffic/traffic.gd")
const ScenarioNote := preload("res://traffic/scenario_note.gd")
const PlayerCar := preload("res://player/player_car.gd")
const CarCamera := preload("res://player/car_camera.gd")
const Mirrors := preload("res://player/mirrors.gd")
const Gps := preload("res://player/gps.gd")
const Keyboard := preload("res://player/keyboard.gd")
const Hud := preload("res://ui/hud.gd")
const Navigator := preload("res://player/navigator.gd")
const Hint := preload("res://ui/hint.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const PerfOverlay := preload("res://ui/perf_overlay.gd")
const Texts := preload("res://ui/texts.gd")

## Tuyến mặc định của chuyến mới.
const ROAD := "ha_noi_hai_phong_01"
## Lý trình lưu và lý trình dò lại lệch hơn mức này (m) thì không còn là cùng một đường.
const SAME_STATION := 5.0
## Xa tuyến trong file hơn mức này (m) thì dò lại cả tuyến theo nhịp chậm.
const FAR_FROM_SCENE := 30.0

## File trong data/roads/ và tuyến trong file (rỗng là tuyến đầu tiên). Đổi trước khi thêm cảnh vào cây.
var road := _argument("--road", ROAD)
var route := _argument("--route", "")
## Các đoạn sẽ đi khi người chơi chọn đường khác tuyến trong file; rỗng là đi đúng tuyến. Đổi trước khi thêm cảnh, hoặc gọi `set_way`.
var way := PackedStringArray()
## Đường đang được chỉ. Đi sai thì `navigator` đổi sang đường mới; cảnh hai bên vẫn theo tuyến trong file. Xe khác chạy khắp mạng.
var path := RoadPath.new()
var navigator: Navigator
var surroundings := Surroundings.new()
var traffic: Traffic
## Tải cảnh theo đoạn quanh xe.
var stream := Stream.new()
## Phố và ngoại thành hai bên đường; null khi tuyến không có.
var scenery: RouteScenery
## Cọc, xe đỗ, hàng rào, nhà của sân tập; null khi mạng không có khóa `yard`.
var yard: Yard
var signs: Signs
## Đèn tín hiệu; `signals.time` là đồng hồ đèn, lưu cùng chuyến đi.
var signals: Signals
var car := PlayerCar.new()
var camera := CarCamera.new()
var mirrors := Mirrors.new()
var gps := Gps.new()
var keyboard := Keyboard.new()
var hud := Hud.new()
var hint := Hint.new()
var key_guide := KeyGuide.new()
var perf_overlay := PerfOverlay.new()
## Vị trí xe trên tuyến: (lý trình, lệch ngang).
var place := Vector2.ZERO
var has_arrived := false
## Nội dung lỗi khi không mở được cảnh.
var error := ""

var _mirror_sky: Environment

## Tuyến trong file, cảnh hai bên dựng theo nó.
var _scene_path := path
## Vị trí xe trên tuyến đó: (lý trình, lệch ngang).
var _scene_place := Vector2.ZERO
var _scene_wait := 0.0

## Thời gian của chuyến, giây, đếm từ lúc xe lăn bánh.
var seconds := 0.0


func _ready() -> void:
	add_child(hud)
	add_child(perf_overlay)
	error = path.load_file(road, route)
	if error == "":
		error = _build()
	if error != "":
		push_error(error)
		hud.show_banner("Không mở được đường chạy:\n" + error)
		set_process(false)


func _build() -> String:
	Lod.level = Settings.graphics()
	stream.follow(car)
	traffic = Traffic.new(path)
	signs = Signs.new(path.net, stream)
	signs.lit_by(car, surroundings.sun)
	signals = Signals.new(path.net, stream)
	traffic.signals = signals
	if RouteScenery.wanted(path):
		scenery = RouteScenery.new(path, signs, stream)
	if Yard.wanted(path):
		yard = Yard.new(path, stream)
	# Biển đứng trước phố, để phố biết chỗ nào không được trồng cây, dựng cột. Bộ tải đứng trước xe, để mặt đường có trước khi xe chạy.
	for n: Node in [surroundings, signs, signals, scenery, yard, Roadside.new(path, stream), Road.new(path, stream), stream]:
		if n:
			add_child(n)
	# Luồng phụ tính cảnh quanh điểm đầu trong lúc luồng chính dựng các xe.
	stream.start_around(start_transform().origin)
	add_child(traffic)
	stream.settle(start_transform().origin)
	add_child(car)
	var problem := car.setup(start_transform())
	if problem != "":
		return problem
	navigator = Navigator.new(path)
	problem = set_way(way)
	if problem != "":
		return problem
	car.driver = keyboard
	camera.setup(car, keyboard, traffic)
	hud.car = car
	hud.camera = camera
	hud.net = path.net
	hud.sky = surroundings
	var cabin_light := OmniLight3D.new()
	cabin_light.position = Vector3(0, 1.35, 0.1)
	cabin_light.omni_range = 2.2
	cabin_light.light_energy = 0.35
	cabin_light.light_color = Color(0.9, 0.95, 1)
	cabin_light.light_cull_mask = PlayerCar.Layers.PLAYER_FULL
	car.add_child(cabin_light)
	# Gương và GPS đứng sau xe trong cây để thấy vị trí xe của chính khung hình đang vẽ.
	for n: Node in [mirrors, gps, keyboard, hint, key_guide]:
		add_child(n)
	keyboard.camera_pressed.connect(camera.switch)
	keyboard.restart_pressed.connect(restart)
	keyboard.hint.connect(hint.show_hint)
	keyboard.guide_pressed.connect(key_guide.open)
	keyboard.overlay_pressed.connect(perf_overlay.toggle)
	keyboard.hud_pressed.connect(func() -> void:
		var note := hud.toggle()
		if note != "":
			hint.show_hint(note))
	_mirror_sky = surroundings.mirror_environment()
	mirrors.setup(car, _mirror_sky)
	apply_quality(Lod.level)
	gps.setup(car, navigator)
	hud.nav.gps = gps
	keyboard.gps_pressed.connect(gps.press)
	_track()
	traffic.player = car
	add_child(ScenarioNote.new(traffic, hud))
	traffic.restart()
	return ""


## Áp một mức đồ họa (một dòng của Settings.GRAPHICS) vào cảnh đang chạy, không dựng lại gì.
func apply_quality(g: Dictionary) -> void:
	Lod.level = g
	surroundings.apply_quality(g)
	mirrors.apply_quality(g)
	stream.refresh()
	Lod.refresh(traffic)
	for c: Camera3D in find_children("*", "Camera3D", true, false):
		# Gương đã có tầm nhìn riêng, chỉ rút ngắn chứ không nới ra.
		var own: float = c.get_meta("own_far", c.far)
		c.set_meta("own_far", own)
		c.far = minf(own, g.view_distance)


func start_transform() -> Transform3D:
	var pose: Variant = path.data.start_pose
	if pose != null:
		return Transform3D(Basis(Vector3.UP, -pose.heading), Vector3(pose.at[0], pose.at[1], pose.at[2]))
	return path.upright(path.start, path.lane_x(path.start, path.start_lane))


## Từ điểm đầu đi qua các đoạn này (rỗng là đúng tuyến trong file). Gọi `restart` sau đó. Trả nội dung lỗi.
func set_way(segments: PackedStringArray) -> String:
	var problem := navigator.choose(segments)
	path = navigator.path
	return problem


## Đưa xe về điểm đầu, dừng ở số P.
func restart() -> void:
	navigator.go_home()
	path = navigator.path
	keyboard.release()
	car.reset(start_transform())
	camera.snap()
	traffic.restart()
	has_arrived = false
	seconds = 0.0
	place.x = path.start
	_track()
	hud.show_banner("")
	restarted.emit()


## Xe vừa được đặt vào giữa một chuyến đã lưu (system/trip_save.gd): các phần khác theo tới chỗ đó.
## `station` là lý trình lúc lưu, âm là không biết; `segments` là các đoạn đang đi khi khác tuyến trong file.
func resume_at(trip_seconds: float, station := -1.0, segments := PackedStringArray()) -> void:
	keyboard.release()
	# Dữ liệu đường đã đổi, không còn đi được như cũ: về tuyến trong file, GPS sẽ tự tìm đường lại từ chỗ xe đứng.
	if set_way(segments) != "":
		set_way(PackedStringArray())
		station = -1.0
	camera.snap()
	has_arrived = false
	seconds = trip_seconds
	# Tuyến có thể qua một nút giao nhiều lần, nên dò quanh lý trình đã lưu. Ra chỗ khác hẳn nghĩa là dữ liệu đường đã đổi từ lúc lưu:
	# dò cả tuyến.
	if station >= 0.0 and absf(path.locate(car.position, station).x - station) > SAME_STATION:
		station = -1.0
	place.x = station
	_track()
	_track_scene(INF)
	traffic.restart()
	hud.show_banner("")


func _process(delta: float) -> void:
	_track()
	if navigator.update(car, place.x, delta):
		path = navigator.path
		place.x = navigator.station
		_track()
	_track_scene(delta)
	gps.refresh(delta)
	if not has_arrived:
		seconds += delta if absf(car.state.speed_kmh) > 0.1 or seconds > 0.0 else 0.0
		if navigator.on_route() and place.x >= path.finish:
			has_arrived = true
			navigator.arrive()
			hud.show_banner("Đã đến điểm cuối   %d:%02d\nNhấn %s để chạy lại" % [int(seconds) / 60, int(seconds) % 60, KeyGuide.keys_of("restart")[0]])
			arrived.emit()
	if navigator.on_route() and (place.x < path.limit_min or place.x > path.limit_max):
		restart()
	elif navigator.at_map_edge():
		restart()
		hint.show_hint(Texts.t("gps_map_edge"))


func _track() -> void:
	place = path.locate(car.position, place.x if place.x > 0.0 else -1.0)
	path.follow(place)
	stream.route = path
	stream.station = place.x


## Cảnh hai bên theo tuyến trong file, nên cần biết người chơi ở đâu trên tuyến đó. `delta` là INF: xe vừa được đặt chỗ khác.
func _track_scene(delta: float) -> void:
	_scene_wait -= delta
	if path == _scene_path:
		_scene_place = place
	else:
		var near := _scene_place.x
		if delta == INF or (absf(_scene_place.y) > FAR_FROM_SCENE and _scene_wait <= 0.0):
			# Đang ở đường khác: thỉnh thoảng dò cả tuyến, để thấy xe ngay khi quay lại.
			_scene_wait = 0.5
			near = -1.0
		_scene_place = _scene_path.locate(car.position, near)
	if scenery:
		scenery.follow(_scene_place.x, surroundings, _mirror_sky)


## Tham số khi phát triển: `-- --road <mã file> [--route <mã tuyến>]`.
static func _argument(flag: String, otherwise: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else otherwise
