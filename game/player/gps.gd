extends Node3D
## Màn hình giữa táp-lô: bản đồ chạy theo xe, vẽ từ chính dữ liệu đường. Vẽ lại vài lần mỗi giây là đủ.

const RoadPath := preload("res://world/road_path.gd")

const SIZE := Vector2i(520, 660)
const REFRESH := 0.2
## Mỗi mét trên đường là bao nhiêu điểm ảnh.
const SCALE := 0.62
const CAR := Vector2(260, 500)

var _path: RoadPath
var _viewport := SubViewport.new()
var _map := Control.new()
var _font: Font = load("res://tex/font.ttf")
var _s := 0.0
var _wait := 0.0


func setup(car: Node3D, road_path: RoadPath) -> void:
	add_child(_viewport)
	_viewport.add_child(_map)
	_path = road_path
	if car.model == null:
		return
	var screen: Node3D = car.model.find_child("Screen", true, false)
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.disable_3d = true
	_map.size = SIZE
	_map.draw.connect(_draw_map)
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


func show_position(s: float, delta: float) -> void:
	_s = s
	_wait -= delta
	if _wait <= 0.0 and _viewport.is_inside_tree():
		_wait = REFRESH
		_map.queue_redraw()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _draw_map() -> void:
	_map.draw_rect(Rect2(Vector2.ZERO, SIZE), Color("1c3a30"))
	var here := _path.upright(_s, 0).affine_inverse()
	var line := PackedVector2Array()
	var s := maxf(_s - 300.0, 0.0)
	while s < minf(_s + 900.0, _path.length):
		var p := here * _path.at(s, 0)
		line.append(CAR + Vector2(p.x, p.z) * SCALE)
		s += 10.0
	_map.draw_polyline(line, Color("0d5a34"), 34, true)
	_map.draw_polyline(line, Color("2fd07b"), 20, true)
	var goal := here * _path.at(_path.finish, 0)
	_map.draw_circle(CAR + Vector2(goal.x, goal.z) * SCALE, 17, Color("f2a71b"))
	_map.draw_colored_polygon(PackedVector2Array([CAR + Vector2(0, -38), CAR + Vector2(30, 37), CAR + Vector2(0, 20), CAR + Vector2(-30, 37)]), Color.WHITE)
	_map.draw_rect(Rect2(0, 0, SIZE.x, 104), Color("0f1a26"))
	_map.draw_string(_font, Vector2(28, 66), _path.data.destination, HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Color.WHITE)
	_map.draw_string(_font, Vector2(300, 66), distance_text(_path.finish - _s), HORIZONTAL_ALIGNMENT_RIGHT, 192, 34, Color("f2a71b"))


static func distance_text(meters: float) -> String:
	if meters <= 0.0:
		return "Đã đến"
	if meters < 1000.0:
		return "%d m" % (int(meters / 10.0) * 10)
	return ("%.1f km" % (meters / 1000.0)).replace(".", ",")
