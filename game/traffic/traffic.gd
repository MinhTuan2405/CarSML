extends Node3D
## Vài xe chạy đều theo làn để đường không trống. Xe giảm tốc khi phía trước cùng làn có xe chậm hơn, kể cả xe người
## chơi; không chuyển làn. AI giao thông thật là v0.4.

const RoadPath := preload("res://world/road_path.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")

## Cỡ thân xe [rộng, cao, dài], m, đo từ model. Dùng cho va chạm nên phải có cả khi chưa dựng model.
const SIZES := {
	"citybus": Vector3(2.54, 2.52, 9.96), "hatchback": Vector3(1.74, 1.35, 3.96), "minivan": Vector3(1.86, 1.76, 4.6),
	"pickup": Vector3(2.06, 1.7, 5.18), "postvan": Vector3(2.18, 1.98, 5.34), "sedan": Vector3(1.94, 1.34, 4.36),
	"suv": Vector3(2.06, 1.73, 4.62),
}
const CLEARANCE := 0.2
const ACCELERATION := 1.2
const BRAKING := 7.0
## Khoảng cách giữ với xe trước: mét cố định cộng số giây.
const GAP := 6.0
const HEADWAY := 1.5
const PLAYER_HALF := Vector2(0.95, 2.5)
## Mỗi xe nhìn đường lại sau chừng này giây, lệch nhau để không dồn vào một khung hình.
const THINK_PERIOD := 0.1
const END_MARGIN := 20.0
## Dò từng bước này (m) để tìm chỗ có làn và còn trống.
const SEARCH_STEP := 5.0
## Người chơi cách đường của xe giao thông dưới mức này (m) thì theo dõi từng khung hình.
const NEAR := 40.0
const LOOK_FRAMES := 15
## Xe ở xa hơn mức này chỉ còn vài điểm ảnh.
const FAR := 900.0
const AWAY := Vector2(0, 1e6)

var running := true
## Xe người chơi, để xe sau biết mà nhường. `player_at` là (lý trình, lệch ngang), main.gd cập nhật mỗi khung hình.
var player: Node3D
var player_at := Vector2.ZERO

var _path: RoadPath
## Tuyến của người chơi, nơi ghi danh sách xe. Xe có thể chạy trên tuyến khác (`traffic_route`), xem `path_for`.
var _trip: RoadPath
var _look := 0
var _cars: Array[Dictionary] = []


func _init(road_path: RoadPath) -> void:
	_trip = road_path
	_path = path_for(road_path)
	if _path != _trip:
		player_at = AWAY


## Đường mà xe giao thông của tuyến này chạy.
static func path_for(trip: RoadPath) -> RoadPath:
	var id: Variant = trip.data.get("traffic_route")
	if id == null:
		return trip
	var own := RoadPath.new()
	own.net = trip.net
	var error := own.use_route(id)
	assert(error == "", error)
	return own


## Người chơi đang ở đâu. `on_trip` là vị trí trên tuyến của người chơi.
func see_player(at: Vector3, on_trip: Vector2) -> void:
	if _path == _trip:
		player_at = on_trip
		return
	_look -= 1
	# Còn xa cao tốc thì thỉnh thoảng mới dò cả tuyến; đã ở gần thì dò quanh chỗ cũ.
	if absf(player_at.y) < NEAR:
		player_at = _path.locate(at, player_at.x)
	elif _look <= 0:
		_look = LOOK_FRAMES
		player_at = _path.locate(at)


## `gap_ahead` cho chỗ đang đứng của người chơi, theo chiều đi của tuyến.
func gap_for_player(half_length: float) -> Dictionary:
	return gap_ahead(player_at.x, player_at.y, 1.0, half_length)


func _ready() -> void:
	for t: Dictionary in _trip.data.traffic:
		add_car(t)
	restart()


## Thêm một xe theo khuôn `traffic` của file đường; gọi `restart` sau khi thêm xong.
func add_car(t: Dictionary) -> void:
	# Không dùng AnimatableBody3D: nó làm Jolt thức ở mọi nhịp và chia việc cho mọi luồng dù không có gì để giải (V02-09). Xe
	# người chơi chỉ dò hình dạng, không cần vận tốc của vật; không có vật rắn nào trong cảnh bị xe này đẩy.
	var body := StaticBody3D.new()
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	var size: Vector3 = SIZES[t.model]
	var box := BoxShape3D.new()
	box.size = size - Vector3(0, CLEARANCE, 0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = (size.y + CLEARANCE) / 2
	body.add_child(shape)
	var file := "res://models/%s.glb" % t.model
	if ResourceLoader.exists(file):
		var model: Node3D = load(file).instantiate()
		# Model quay mặt về +Z, đường chạy theo -Z.
		model.rotation.y = PI
		body.add_child(model)
		for part: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
			Lod.give(part, FAR)
	else:
		Mat.mesh_node(body, Mat.box(box.size, Mat.flat(Color(0.5, 0.5, 0.55))), Transform3D(Basis(), shape.position))
	add_child(body)
	_cars.append({"body": body, "lane": int(t.lane), "length": size.z, "width": size.x, "cruise": t.kmh / 3.6, "ahead": t.ahead})


## Xếp xe quanh lý trình `from`, mặc định là điểm đầu. Chỗ khác thì xe đi sau vào ở tốc độ đã nhường người chơi, vì có thể người chơi
## đang đứng ngay trước mũi nó.
func restart(from := _path.start) -> void:
	if _path != _trip:
		# Người chơi ở xa đường này thì xếp xe từ điểm đầu của nó.
		player_at = _path.locate(player.position) if player else AWAY
		from = player_at.x if absf(player_at.y) < NEAR else _path.start
	for c in _cars:
		c.s = wrapf(from + c.ahead, END_MARGIN, _path.length - END_MARGIN)
		c.speed = c.cruise
		if not _path.has_lanes(c.s, signf(c.lane)):
			_enter(c)
	for c in _cars:
		if from != _path.start:
			c.speed = _wanted_speed(c, signf(c.lane))
		c.want = c.cruise
		c.think = THINK_PERIOD * _cars.find(c) / _cars.size()
		_place(c)


func _process(delta: float) -> void:
	if not running:
		return
	for c in _cars:
		var way := signf(c.lane)
		c.think -= delta
		if c.think <= 0.0:
			c.think += THINK_PERIOD
			c.want = _wanted_speed(c, way)
		c.speed = move_toward(c.speed, c.want, (ACCELERATION if c.want > c.speed else BRAKING) * delta)
		c.s += way * c.speed * delta
		if c.s > _path.length - END_MARGIN:
			c.s = END_MARGIN
		elif c.s < END_MARGIN:
			c.s = _path.length - END_MARGIN
		if not _path.has_lanes(c.s, way):
			_enter(c)
		_place(c)


## Tuyến qua đường một chiều thì xe ngược chiều không có làn ở đó: đưa xe tới chỗ kế tiếp, theo chiều nó chạy, có làn và còn trống.
func _enter(c: Dictionary) -> void:
	var way := signf(c.lane)
	for i in ceili(_path.length / SEARCH_STEP):
		c.s = wrapf(c.s + way * SEARCH_STEP, END_MARGIN, _path.length - END_MARGIN)
		if _path.has_lanes(c.s, way) and _is_free(c):
			return


func _is_free(c: Dictionary) -> bool:
	var x := _path.lane_x(c.s, c.lane)
	for other in _cars:
		if other != c and other.lane * c.lane > 0 and absf(_path.lane_x(c.s, other.lane) - x) < 2.4 and absf(other.s - c.s) < (other.length + c.length) / 2 + GAP:
			return false
	return player == null or absf(player_at.y - x) > 2.4 or absf(player_at.x - c.s) > c.length + GAP


func _wanted_speed(c: Dictionary, way: float) -> float:
	var ahead := gap_ahead(c.s, _path.lane_x(c.s, c.lane), way, c.length / 2, c)
	if ahead.gap > GAP + HEADWAY * c.speed + 20.0:
		return c.cruise
	return clampf(ahead.speed + (ahead.gap - GAP - HEADWAY * c.speed) * 0.4, 0.0, c.cruise)


## Khoảng trống (m) và tốc độ (m/s) của xe gần nhất phía trước, tính từ mũi xe đang hỏi. `way` là 1 hoặc -1 theo chiều chạy.
func gap_ahead(s: float, x: float, way: float, half_length: float, asking: Variant = null) -> Dictionary:
	var best := {"gap": INF, "speed": INF}
	for c in _cars:
		if c != asking and signf(c.lane) == way and absf(_path.lane_x(s, c.lane) - x) < 2.4:
			_nearer(best, (c.s - s) * way - c.length / 2 - half_length, c.speed)
	if asking != null and player:
		# Xe người chơi nằm chéo thì chiếm bề ngang nhiều hơn; nhường theo đúng phần đường nó đang chắn.
		var way_out := _path.upright(player_at.x, 0).basis.inverse() * -player.basis.z
		var wide := absf(way_out.z) * PLAYER_HALF.x + absf(way_out.x) * PLAYER_HALF.y
		var deep := absf(way_out.z) * PLAYER_HALF.y + absf(way_out.x) * PLAYER_HALF.x
		if absf(player_at.y - x) < wide + asking.width / 2 + 0.3:
			_nearer(best, (player_at.x - s) * way - deep - half_length, player.state.speed * -way_out.z * way)
	return best


func _nearer(best: Dictionary, gap: float, speed: float) -> void:
	if gap > -2.0 and gap < best.gap:
		best.gap = gap
		best.speed = speed


func _place(c: Dictionary) -> void:
	var f := _path.frame(c.s)
	f.origin = f * Vector3(_path.lane_x(c.s, c.lane), 0, 0)
	if c.lane < 0:
		f.basis = f.basis * Basis(Vector3.UP, PI)
	c.body.transform = f
