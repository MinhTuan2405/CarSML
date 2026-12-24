extends Node3D
## Bản gần của một xe máy (`bike_model.gd`): xe tách rời từng phần để bánh quay, ghi đông lái; một hoặc hai người có xương, tay theo ghi
## đông, dừng thì chống chân. Không có đèn và không đổ bóng: hai việc đó ở `bike_model.gd`.

const Layers := preload("res://world/layers.gd")

## Ghi đông quay nhiều nhất, độ: giới hạn của clip lái.
const MOST_STEER := 30.0
## Đặt chân xuống hay nhấc lên trong chừng này giây.
const FOOT_TIME := 0.3

## Vật liệu đã đổi màu, dùng chung cho mọi xe.
static var _colors := {}
## File model đã nạp; không giữ lại thì mỗi lần ráp phải đọc từ đĩa.
static var _scenes := {}

var driver: String
var passenger: String
var steer: Node3D

var _bike: Node3D
var _people: Array[Node3D] = []
var _player: AnimationPlayer
var _model: String
var _wheels: Array[Node3D] = []
var _rest: Basis
var _resting := false
var _shown := INF
var _blend := 0.0


func _init(model: String, driver_id: String, passenger_id: String) -> void:
	_model = model
	driver = driver_id
	passenger = passenger_id
	_bike = instance(model)
	add_child(_bike)
	drop(_bike.find_child("Far", true, false))
	for lamp: Node in _bike.find_children("Lamp_*", "MeshInstance3D", true, false):
		drop(lamp)
	steer = _bike.find_child("Steer", true, false)
	_rest = steer.basis
	for name: String in ["WheelF", "WheelR"]:
		_wheels.append(_bike.find_child(name, true, false))
	for id: String in [driver, passenger]:
		if id == "":
			continue
		var person := instance(id)
		drop(person.find_child("Far", true, false))
		add_child(person)
		_people.append(person)
	for part: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		# Gương thấy bản xa; bóng cũng do bản xa đổ.
		part.layers = Layers.DETAIL
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func color(paint: Color, shirts: Array[Color]) -> void:
	_tint(_bike, "Paint", paint)
	for i in _people.size():
		_tint(_people[i], "Shirt", shirts[i])


func _tint(node: Node3D, material: String, to: Color) -> void:
	for part: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(i)
			if source.resource_name == material:
				part.set_surface_override_material(i, color_of(source, to))


## Vừa gắn vào xe: đặt ngay đúng dáng, không chuyển dần.
func start(angle: float, resting: bool) -> void:
	_resting = resting
	_blend = 0.0
	_shown = angle
	_player = pose(_people[0], ("chong_chan_" if resting else "lai_") + _model, 0.0 if resting else _clip_time(angle))
	if _people.size() > 1:
		pose(_people[1], "ngoi_sau_" + _model, 0.0)


func _clip_time(angle: float) -> float:
	return clampf(0.5 - angle / (2.0 * MOST_STEER), 0.0, 1.0)


func move(angle: float, spin: float, resting: bool, delta: float) -> void:
	for wheel in _wheels:
		wheel.rotation.x = spin
	steer.basis = _rest * Basis(Vector3.UP, deg_to_rad(angle))
	if resting != _resting:
		_resting = resting
		_blend = FOOT_TIME
		_shown = angle
		_player.play(("chong_chan_" if resting else "lai_") + _model, FOOT_TIME, 0.0)
		if not resting:
			_player.seek(_clip_time(angle))
	if _blend > 0.0:
		_blend -= delta
		_player.advance(delta)
	elif not resting and absf(angle - _shown) > 0.4:
		_shown = angle
		_player.seek(_clip_time(angle), true)


static func color_of(source: Material, color: Color) -> Material:
	var key := [source, color]
	if not _colors.has(key):
		var own: StandardMaterial3D = source.duplicate()
		own.albedo_color = color
		_colors[key] = own
	return _colors[key]


static func instance(id: String) -> Node3D:
	if not _scenes.has(id):
		_scenes[id] = load("res://models/%s.glb" % id)
	return _scenes[id].instantiate()


static func drop(node: Node) -> void:
	node.get_parent().remove_child(node)
	node.free()


static func pose(person: Node3D, clip: String, time: float) -> AnimationPlayer:
	var player: AnimationPlayer = person.find_child("AnimationPlayer", true, false)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(clip)
	player.seek(time, true)
	return player
