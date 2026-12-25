extends Node3D
## Bản gần của một xe máy (`bike_model.gd`): xe tách rời từng phần để bánh quay, ghi đông lái; một hoặc hai người có xương, tay theo ghi
## đông, dừng thì chống chân. Không đổ bóng và không có quầng sáng: hai việc đó ở `bike_model.gd`.

const Layers := preload("res://world/layers.gd")
const CarLamps := preload("res://traffic/car_lamps.gd")
const LAMPS := ["Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R"]

## Ghi đông quay nhiều nhất, độ: giới hạn của clip lái.
const MOST_STEER := 30.0
## Đặt chân xuống hay nhấc lên trong chừng này giây.
const FOOT_TIME := 0.3

## Vật liệu đã đổi màu, dùng chung cho mọi xe.
static var _colors := {}
## File model đã nạp; không giữ lại thì mỗi lần ráp phải đọc từ đĩa.
static var _scenes := {}
## Lưới đèn theo loại xe, xem `glass_of`.
static var _glass := {}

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
var _lamps: Array[MeshInstance3D] = []


func _init(model: String, driver_id: String, passenger_id: String) -> void:
	_model = model
	driver = driver_id
	passenger = passenger_id
	_bike = instance(model)
	add_child(_bike)
	# Đèn dùng lưới đã gộp trong `glass_of`; bản xa ở `bike_model.gd`. Đèn của bản xa có thể là con của nó.
	drop(_bike.find_child("Far", true, false))
	for part: Node in _bike.find_children("*Lamp_*", "MeshInstance3D", true, false):
		drop(part)
	steer = _bike.find_child("Steer", true, false)
	_rest = steer.basis
	for part: Array in [["back", _bike], ["front", steer]]:
		var lamp := MeshInstance3D.new()
		lamp.mesh = glass_of(model)[part[0]]
		part[1].add_child(lamp)
		_lamps.append(lamp)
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


## Như `lit` của `CarLamps`.
func light(lit: Vector4) -> void:
	for lamp in _lamps:
		lamp.set_instance_shader_parameter("lit", lit)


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


## Lưới đèn của một loại xe: "back" là phần đứng yên theo thân, "front" là đèn trước trong trục của ghi đông, "halo" là quầng của cả hai.
## Màu kính lấy từ vật liệu của model, dồn vào một ảnh nhỏ để cả xe dùng chung một vật liệu.
static func glass_of(model: String) -> Dictionary:
	if _glass.has(model):
		return _glass[model]
	var bike := instance(model)
	var front: Transform3D = bike.find_child("Steer", true, false).transform
	var image := Image.create_empty(LAMPS.size() * 8, 8, false, Image.FORMAT_RGB8)
	for n in LAMPS.size():
		var lamp: MeshInstance3D = bike.find_child(LAMPS[n], true, false)
		image.fill_rect(Rect2i(n * 8, 0, 8, 8), (lamp.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color)
	var texture := ImageTexture.create_from_image(image)
	_glass[model] = {
		"back": _glass_part(bike, LAMPS.slice(1), texture, Transform3D()).glass,
		"front": _glass_part(bike, LAMPS.slice(0, 1), texture, Transform3D()).glass,
		"halo": _glass_part(bike, LAMPS, texture, front).halo,
	}
	bike.free()
	return _glass[model]


## `front` là chỗ của ghi đông, cho đèn trước.
static func _glass_part(bike: Node3D, names: Array, texture: Texture2D, front: Transform3D) -> Dictionary:
	var mesh := ArrayMesh.new()
	for name: String in names:
		var lamp: MeshInstance3D = bike.find_child(name, true, false)
		var a := lamp.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var uvs := PackedVector2Array()
		uvs.resize(points.size())
		uvs.fill(Vector2((LAMPS.find(name) + 0.5) / LAMPS.size(), 0.5))
		a[Mesh.ARRAY_VERTEX] = (front if name == LAMPS[0] else Transform3D()) * lamp.transform * points
		a[Mesh.ARRAY_TEX_UV] = uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		var material := StandardMaterial3D.new()
		material.resource_name = name
		material.albedo_texture = texture
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	var holder := Node3D.new()
	var source := MeshInstance3D.new()
	source.name = "Lamps"
	source.mesh = mesh
	holder.add_child(source)
	var made := CarLamps.prepare(holder)
	holder.free()
	return made
