extends Node3D
## Màn hình giữa táp-lô: bản đồ mạng đường quanh xe, đường đang được chỉ, và các dải chữ (gps_face.gd). Chỗ xe, chỉ dẫn kế và đường mới
## lấy từ navigator.gd. Vẽ lại tối đa 1 / `REFRESH` lần mỗi giây, và chỉ khi có gì đổi.
## Đường vẽ một lần cho mỗi mức phóng, sau đó chỉ xoay và dời.

const Navigator := preload("res://player/navigator.gd")
const RoadMap := preload("res://ui/road_map.gd")
const Face := preload("res://player/gps_face.gd")
const Texts := preload("res://ui/texts.gd")
const Distance := preload("res://ui/distance_text.gd")

const SIZE := Vector2i(520, 660)
const REFRESH := 0.08
## Các mức phóng, điểm ảnh mỗi mét.
const ZOOMS := [0.25, 0.62, 1.3]
## Chỗ mũi tên xe khi hướng xe lên trên, và khi hướng bắc lên trên.
const CAR := Vector2(260, 480)
const CAR_NORTH := Vector2(260, 370)
## Phần bản đồ không bị dải chữ che, dùng khi xem cả tuyến.
const CLEAR := Rect2(60, 200, 400, 330)
const LAND := Color("1c3a30")
const ROAD := Color("8fa89c")
const ROAD_BORDER := Color("12261f")
const WAY := Color("2fd07b")
const WAY_BORDER := Color("0b4a2b")
const GOAL := Color("f2a71b")
## Đường đang chỉ lấy một điểm mỗi chừng này mét.
const WAY_STEP := 6

## Các công tắc của người chơi, `press` đổi.
var power := true
var guidance := true
var north_up := false
var overview := false
var zoom := 1

## Số lần đã vẽ lại, để đo.
var renders := 0

var _navigator: Navigator
var _car: Node3D
var _map: RoadMap
var _viewport := SubViewport.new()
var _back := ColorRect.new()
var _roads := Node2D.new()
var _way := Node2D.new()
var _names := Control.new()
var _face := Face.new()
var _font: Font = load("res://tex/font.ttf")
var _way_path: RefCounted
var _way_line := PackedVector2Array()
var _way_box := Rect2()
## Bản đồ (mét) -> màn hình.
var _view := Transform2D()
var _drawn_scale := 0.0
var _wait := 0.0
var _shown := []


func setup(car: Node3D, navigator: Navigator) -> void:
	_car = car
	_navigator = navigator
	add_child(_viewport)
	for n: Node in [_back, _roads, _way, _names, _face]:
		_viewport.add_child(n)
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.disable_3d = true
	_map = RoadMap.new(navigator.path.net)
	_back.size = SIZE
	_back.color = LAND
	_roads.draw.connect(func() -> void: _map.draw(_roads, _drawn_scale, ROAD_BORDER, ROAD))
	_way.draw.connect(_draw_way)
	_names.size = SIZE
	_names.draw.connect(_draw_names)
	_face.size = SIZE
	if car.model != null:
		_mount(car)
	# Có hình đúng ngay cả khi cảnh còn đứng yên, chưa ai gọi refresh.
	refresh(0.0)


func _mount(car: Node3D) -> void:
	var screen: Node3D = car.model.find_child("Screen", true, false)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _viewport.get_texture()
	m.albedo_color = Color(0.8, 0.8, 0.8)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.158, 0.2)
	quad.material = m
	var i := MeshInstance3D.new()
	i.name = "GpsScreen"
	i.mesh = quad
	i.layers = car.Layers.PLAYER_FULL
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Lệch trái 3 mm: viền màn hình của model che bên phải nhiều hơn bên trái.
	i.position = screen.position * Vector3(-1, 1, -1) + Vector3(-0.003, 0, 0.012)
	i.rotation.x = -atan2(0.081, 0.198)
	car.add_child(i)


## Phím của màn hình này, xem nhóm "Màn hình GPS" trong ui/key_guide.gd. Màn hình đang tắt thì phím nào cũng chỉ bật nó lên.
func press(action: String) -> void:
	if not power or action == "gps_power":
		power = not power
	else:
		match action:
			"gps_zoom":
				zoom = (zoom + 1) % ZOOMS.size()
				overview = false
			"gps_turn":
				north_up = not north_up
				overview = false
			"gps_overview":
				overview = not overview
			"gps_guidance":
				guidance = not guidance
	_wait = 0.0


## Điều màn hình đang nói, cũng là nguồn của HUD: `mode` (off, map, guide, busy, no_way, off_road, arrived), `move` (chỉ dẫn kế), `distance`, `street`
## (dòng dưới khoảng cách), `lanes` và `good` (rỗng khi chưa tới lúc chọn làn), `left`, `minutes`, `clock`.
func content() -> Dictionary:
	if not power:
		return {"mode": "off"}
	if not guidance:
		return {"mode": "map"}
	var r := _navigator.reading
	var out := {"mode": "guide", "left": "", "minutes": "", "clock": ""}
	match _navigator.state:
		Navigator.State.ARRIVED:
			return {"mode": "arrived", "street": _navigator.path.data.destination, "left": "", "minutes": "", "clock": ""}
		Navigator.State.NO_WAY:
			out.mode = "no_way"
			return out
		Navigator.State.OFF_ROAD:
			out.mode = "off_road"
			return out
	if _navigator.is_recalculating():
		out.mode = "busy"
		if _navigator.state == Navigator.State.SEARCHING:
			return out
	var move: Dictionary = r.move
	out.move = move
	out.distance = Texts.t("gps_here") if r.move_meters < 5.0 else Distance.meters(r.move_meters)
	out.street = move.name
	if move.kind == "arrive":
		out.street = _navigator.path.data.destination
	elif move.kind == "merge" or move.name == "":
		out.street = Texts.t("gps_" + move.kind)
	# Báo làn trước nút khoảng 15 giây chạy.
	var near: float = r.move_meters < maxf(250.0, _car.state.get("speed", 0.0) * 15.0)
	out.lanes = move.lanes if near else 0
	out.good = move.good
	out.left = Distance.meters(r.meters)
	out.minutes = Distance.duration(r.seconds)
	out.clock = Distance.arrival(r.seconds)
	return out


## Gọi mỗi khung hình.
func refresh(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = REFRESH
	var now := content()
	if _way_path != _navigator.path:
		_take_way()
	_view = _view_now()
	# Đứng yên và không có chữ nào đổi thì khỏi vẽ.
	var shown := [now, _view, _car.position.snappedf(0.05), _way_path, overview]
	if shown == _shown:
		return
	_shown = shown
	renders += 1
	var scale_ := _view.get_scale().x
	if not is_equal_approx(scale_, _drawn_scale):
		_drawn_scale = scale_
		_roads.queue_redraw()
		_way.queue_redraw()
	# Đường đã vẽ sẵn theo tỉ lệ này, nên chỉ còn xoay và dời.
	var turned := Transform2D(_view.get_rotation(), _view.origin)
	_roads.transform = turned
	_way.transform = turned
	var on: bool = now.mode != "off"
	for n: CanvasItem in [_roads, _names]:
		n.visible = on
	_way.visible = on and now.mode not in ["map", "no_way"]
	_back.color = LAND if on else Color("05080c")
	_names.queue_redraw()
	_face.show_content(now)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _take_way() -> void:
	_way_path = _navigator.path
	_way_line = PackedVector2Array()
	var s := _navigator.path.start
	while s < _navigator.path.finish:
		_way_line.append(_flat(_navigator.path.at(s, 0.0)))
		s += WAY_STEP
	_way_line.append(_flat(_navigator.path.at(_navigator.path.finish, 0.0)))
	_way_box = Rect2(_way_line[0], Vector2.ZERO)
	for p in _way_line:
		_way_box = _way_box.expand(p)
	_way.queue_redraw()


func _view_now() -> Transform2D:
	var car := _flat(_car.position)
	if overview:
		return RoadMap.fit(_way_box.expand(car), CLEAR)
	var scale_: float = ZOOMS[zoom]
	var turn := 0.0 if north_up else _car.rotation.y
	var at := CAR_NORTH if north_up else CAR
	return Transform2D(turn, Vector2.ONE * scale_, 0.0, at - car.rotated(turn) * scale_)


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _draw_way() -> void:
	var line := RoadMap.sized(_way_line, _drawn_scale)
	RoadMap.stroke(_way, line, WAY_BORDER, 28.0)
	RoadMap.stroke(_way, line, WAY, 19.0)
	_way.draw_circle(line[-1], 19.0, Color.WHITE, true, -1.0, true)
	_way.draw_circle(line[-1], 13.0, GOAL, true, -1.0, true)


## Tên đường luôn nằm ngang, nên vẽ lại theo chỗ mới; và mũi tên xe.
func _draw_names() -> void:
	var at := _view * _flat(_car.position)
	if not overview:
		var car := Rect2(at - Vector2(40, 40), Vector2(80, 80))
		_map.draw_names(_names, _font, 28, _view, Rect2(8, 150, SIZE.x - 16, SIZE.y - 240), Color.WHITE, Color("12261f"), [car])
	var turn := _view.get_rotation() - _car.rotation.y
	var size := 0.7 if overview else 1.0
	_names.draw_set_transform(at, turn, Vector2.ONE * size)
	_names.draw_circle(Vector2.ZERO, 44, Color(0.1, 0.35, 0.8, 0.35), true, -1.0, true)
	_names.draw_colored_polygon(PackedVector2Array([Vector2(0, -42), Vector2(32, 34), Vector2(0, 18), Vector2(-32, 34)]), Color.WHITE)
	_names.draw_colored_polygon(PackedVector2Array([Vector2(0, -30), Vector2(22, 25), Vector2(0, 12), Vector2(-22, 25)]), Color("2f6fe0"))
	_names.draw_set_transform(Vector2.ZERO)
