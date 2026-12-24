extends Node3D
## Màn hình giữa táp-lô: bản đồ chạy theo xe, vẽ từ chính dữ liệu đường. Vẽ lại vài lần mỗi giây là đủ.
## Đường chỉ vẽ một lần cho cả tuyến, sau đó xoay và dời theo xe; chữ chỉ vẽ lại khi đổi.

const RoadPath := preload("res://world/road_path.gd")

const SIZE := Vector2i(520, 660)
const REFRESH := 0.2
## Mỗi mét trên đường là bao nhiêu điểm ảnh.
const SCALE := 0.62
const CAR := Vector2(260, 500)
const POINT_STEP := 10.0

var _path: RoadPath
var _viewport := SubViewport.new()
var _back := ColorRect.new()
var _road := Node2D.new()
var _front := Control.new()
var _font: Font = load("res://tex/font.ttf")
var _distance := ""
var _wait := 0.0


func setup(car: Node3D, road_path: RoadPath) -> void:
	add_child(_viewport)
	for n: Node in [_back, _road, _front]:
		_viewport.add_child(n)
	_path = road_path
	if car.model == null:
		return
	var screen: Node3D = car.model.find_child("Screen", true, false)
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.disable_3d = true
	_back.size = SIZE
	_back.color = Color("1c3a30")
	_road.draw.connect(_draw_road)
	_front.size = SIZE
	_front.draw.connect(_draw_front)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _viewport.get_texture()
	m.albedo_color = Color(0.8, 0.8, 0.8)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.158, 0.2)
	quad.material = m
	var i := MeshInstance3D.new()
	i.mesh = quad
	i.layers = car.Layers.PLAYER_FULL
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	i.position = screen.position * Vector3(-1, 1, -1) + Vector3(0, 0, 0.012)
	i.rotation.x = -atan2(0.081, 0.198)
	car.add_child(i)
	# Có hình đúng ngay cả khi cảnh còn đứng yên, chưa ai gọi show_position.
	show_position(road_path.start, 0.0)


func show_position(s: float, delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or not _viewport.is_inside_tree():
		return
	_wait = REFRESH
	var here := _path.upright(s, 0).affine_inverse()
	var turn := Transform2D(_flat(here.basis.x), _flat(here.basis.z), CAR + _flat(here.origin) * SCALE)
	var distance := distance_text(_path.finish - s)
	if turn == _road.transform and distance == _distance:
		return
	_road.transform = turn
	if distance != _distance:
		_distance = distance
		_front.queue_redraw()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## Cả tuyến trong tọa độ thế giới nhân SCALE.
func _draw_road() -> void:
	var line := PackedVector2Array()
	var s := 0.0
	while s < _path.length:
		line.append(_flat(_path.at(s, 0)) * SCALE)
		s += POINT_STEP
	_road.draw_polyline(line, Color("0d5a34"), 34, true)
	_road.draw_polyline(line, Color("2fd07b"), 20, true)
	_road.draw_circle(_flat(_path.at(_path.finish, 0)) * SCALE, 17, Color("f2a71b"))


## Phần đứng yên trên màn hình: mũi tên xe, điểm đến, quãng đường còn lại.
func _draw_front() -> void:
	_front.draw_colored_polygon(PackedVector2Array([CAR + Vector2(0, -38), CAR + Vector2(30, 37), CAR + Vector2(0, 20), CAR + Vector2(-30, 37)]), Color.WHITE)
	_front.draw_rect(Rect2(0, 0, SIZE.x, 104), Color("0f1a26"))
	_front.draw_string(_font, Vector2(28, 66), _path.data.destination, HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Color.WHITE)
	_front.draw_string(_font, Vector2(300, 66), _distance, HORIZONTAL_ALIGNMENT_RIGHT, 192, 34, Color("f2a71b"))


static func distance_text(meters: float) -> String:
	if meters <= 0.0:
		return "Đã đến"
	if meters < 1000.0:
		return "%d m" % (int(meters / 10.0) * 10)
	return ("%.1f km" % (meters / 1000.0)).replace(".", ",")
