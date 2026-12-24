extends Node3D
## Hình của một xe máy do máy lái, có một hoặc hai người ngồi. Cùng cách gọi với `car_model.gd`, thêm `dress` và `ride`.
##
## - Bản xa: xe và người đã nướng thành một lưới đứng yên, dùng chung cho mọi xe cùng kiểu, nên cả đàn chỉ tốn vài lệnh vẽ. Bản này cũng là
##   vật đổ bóng và là hình trong gương của xe ở gần.
## - Bản gần (dưới `NEAR` mét): xe có bánh quay, ghi đông lái; người có xương, tay theo ghi đông, dừng thì chống chân. Mượn từ kho chung
##   `_rigs`, đi xa thì trả lại.
##
## Kiểu xe, người, màu lấy từ một số seed nên mỗi xe giữ nguyên vẻ ngoài suốt đời nó. Model và quy ước: data/people/README.md. Chưa dựng
## model thì vẽ khối đơn giản, mọi phần khác chạy như thường.

const Lod := preload("res://world/lod.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const CarLamps := preload("res://traffic/car_lamps.gd")
const Rig := preload("res://traffic/bike_rig.gd")

const DRIVERS := ["lai_nam", "lai_nu"]
## Để `scripts/build-windows.sh` biết bản phát hành cần các file này.
const FILES := ["res://models/xe_so.glb", "res://models/xe_ga.glb", "res://models/lai_nam.glb", "res://models/lai_nu.glb"]
## Phần xe chở hai người [ước].
const TWO_UP := 0.25
## Gần hơn mức này (m) thì dùng bản có xương; xa hơn `FAR` thì xe chỉ còn vài điểm ảnh; bóng đổ thì tới `SHADOW`.
const NEAR := 25.0
const FAR := 500.0
const SHADOW := 90.0
## Mỗi khung hình ráp mới nhiều nhất chừng này bản gần; chưa có thì vẫn vẽ bản xa.
const RIGS_PER_FRAME := 1
## Nghiêng nhiều nhất khi ôm cua, rad.
const MOST_LEAN := 0.42
## Nghiêng và lái theo kịp trong chừng này giây.
const SETTLE := 0.18
## Chậm hơn mức này, m/s, quá `REST` giây thì chống chân; nhanh hơn `MOVING` thì nhấc chân lên.
const STANDING := 0.05
const MOVING := 0.4
const REST := 0.3
## Sơn xe và áo, trùng bảng gợi ý trong data/people/models.json.
const PAINTS: Array[Color] = [Color("9d1519"), Color("1d2733"), Color("d6d7d6"), Color("28517d"), Color("4b4f52"), Color("1f3d2e")]
const SHIRTS: Array[Color] = [Color("4a6f9e"), Color("9c4438"), Color("d8d4c8"), Color("3d4a3f"), Color("6b6f78"), Color("c79a3a"), Color("2b2f3a")]

## Lưới bản xa theo kiểu, lưới đèn theo loại xe, và các bản gần đang rảnh theo kiểu.
static var _meshes := {}
static var _glass := {}
static var _rigs := {}
static var _built_at := -1
static var _built := 0

## Đèn: của cả hai bản, trừ đèn trước nằm trên ghi đông.
var lamps: Lamps
## Đang chở hai người, và đang chống chân, cho bài thử và chụp ảnh.
var two_up := false
var resting := false

var _kind: Dictionary
var _lean := Node3D.new()
var _far := MeshInstance3D.new()
var _rig: Rig
var _driver := ""
var _passenger := ""
var _paint := Color.WHITE
var _shirts: Array[Color] = []
var _bend := 0.0
var _angle := 0.0
var _still := 0.0
var _spin := 0.0


static func _has_models(kind: Dictionary) -> bool:
	return ([kind.model] + DRIVERS).all(func(id: String) -> bool: return ResourceLoader.exists("res://models/%s.glb" % id))


## Nướng mọi bản xa của loại xe này. Gọi lúc mở cảnh.
static func prepare(kind: Dictionary) -> void:
	if _glass.has(kind.model) or not _has_models(kind):
		return
	_glass[kind.model] = _lamps_of(kind.model)
	for driver: String in DRIVERS:
		for passenger: String in [""] + DRIVERS:
			for rest: bool in [false, true]:
				_far_mesh(kind.model, driver, passenger, rest)


## `kind` là một dòng của `CarSmlTraffic.kinds()`.
func _init(kind: Dictionary) -> void:
	_kind = kind
	# Model quay mặt về +Z, đường chạy theo -Z.
	rotation.y = PI
	add_child(_lean)
	prepare(kind)
	lamps = Lamps.new(_glass.get(kind.model, {}))
	_lean.add_child(lamps)
	if _glass.has(kind.model):
		Lod.give(_far, FAR)
		_lean.add_child(_far)
	else:
		_far.free()
		_far = null
		var size: Vector3 = kind.size
		Mat.mesh_node(_lean, Mat.box(Vector3(0.3, 0.7, size.z), Mat.flat(Color(0.35, 0.1, 0.1))), Transform3D(Basis(), Vector3(0, 0.45, 0)))
		Mat.mesh_node(_lean, Mat.box(Vector3(0.45, size.y - 0.75, 0.4), Mat.flat(Color(0.3, 0.4, 0.55))), Transform3D(Basis(), Vector3(0, (size.y + 0.75) / 2, -0.1)))


## Chọn người, màu cho xe theo `seed_number`. Gọi mỗi lần hình này được gắn cho một xe khác.
func dress(seed_number: int) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = seed_number
	_give_back()
	_driver = DRIVERS[random.randi() % 2]
	two_up = random.randf() < TWO_UP
	_passenger = DRIVERS[random.randi() % 2] if two_up else ""
	_paint = PAINTS[random.randi() % PAINTS.size()]
	_shirts = [SHIRTS[random.randi() % SHIRTS.size()], SHIRTS[random.randi() % SHIRTS.size()]]
	_bend = 0.0
	_angle = 0.0
	_still = 0.0
	resting = false
	_lean.rotation.z = 0.0
	_set_far_mesh()


func _set_far_mesh() -> void:
	if _far == null:
		return
	_far.mesh = _far_mesh(_kind.model, _driver, _passenger, resting)
	var shirt := 0
	for i in _far.mesh.get_surface_count():
		var source := _far.mesh.surface_get_material(i)
		if source.resource_name == "Paint":
			_far.set_surface_override_material(i, Rig.color_of(source, _paint))
		elif source.resource_name == "Shirt":
			_far.set_surface_override_material(i, Rig.color_of(source, _shirts[shirt]))
			shirt += 1


## Tốc độ (m/s) và độ quay của thân xe (rad mỗi mét, dương là sang phải) ở khung hình này.
func ride(speed: float, bend: float, delta: float) -> void:
	_bend = lerpf(_bend, bend, 1.0 - exp(-delta / SETTLE))
	_lean.rotation.z = clampf(atan(speed * speed * _bend / 9.8), -MOST_LEAN, MOST_LEAN)
	_angle = clampf(-rad_to_deg(atan(_bend * float(_kind.wheelbase))), -Rig.MOST_STEER, Rig.MOST_STEER)
	_still = _still + delta if speed < STANDING else 0.0
	var rest := _still > REST or (resting and speed < MOVING)
	if rest != resting:
		resting = rest
		_set_far_mesh()


## `rolled` là số mét xe đi trong khung hình này, `distance` là khoảng cách tới người nhìn.
func show_at(distance: float, rolled: float) -> void:
	_spin = fposmod(_spin + rolled / float(_kind.wheel_radius), TAU)
	if _far == null:
		return
	if distance < NEAR and _rig == null:
		_borrow()
	elif distance > NEAR * 1.12 and _rig:
		_give_back()
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if distance < SHADOW else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _rig:
		_rig.move(_angle, _spin, resting, get_process_delta_time())
		lamps.front.transform = _rig.steer.transform
	else:
		lamps.front.transform = lamps.rest


func _borrow() -> void:
	var key := [_kind.model, _driver, _passenger]
	var idle: Array = _rigs.get_or_add(key, [])
	if idle.is_empty():
		var frame := Engine.get_process_frames()
		if frame != _built_at:
			_built_at = frame
			_built = 0
		if _built >= RIGS_PER_FRAME:
			return
		_built += 1
		idle.append(Rig.new(_kind.model, _driver, _passenger))
	_rig = idle.pop_back()
	_rig.color(_paint, _shirts)
	_lean.add_child(_rig)
	_rig.start(_angle, resting)
	# Bản xa vẫn đổ bóng và vẫn là hình trong gương.
	_far.layers = Layers.MIRROR_ONLY


func _give_back() -> void:
	if _rig == null:
		return
	_lean.remove_child(_rig)
	_rigs[[_kind.model, _rig.driver, _rig.passenger]].append(_rig)
	_rig = null
	_far.layers = Layers.WORLD


func is_near() -> bool:
	return _rig != null


func _exit_tree() -> void:
	_give_back()


## Bỏ các bản gần đang rảnh; gọi khi cảnh đóng, lúc không còn xe nào.
static func clear() -> void:
	for idle: Array in _rigs.values():
		for rig: Node in idle:
			rig.free()
	_rigs.clear()


## Xe và người ở một dáng, gộp thành một lưới đứng yên.
static func _far_mesh(model: String, driver: String, passenger: String, rest: bool) -> ArrayMesh:
	var key := [model, driver, passenger, rest]
	if _meshes.has(key):
		return _meshes[key]
	var out := ArrayMesh.new()
	var bike := Rig.instance(model)
	var body: MeshInstance3D = bike.find_child("Far", true, false)
	_append(out, body.mesh, body.mesh)
	bike.free()
	for p: Array in [[driver, ("chong_chan_" if rest else "lai_") + model, 0.0 if rest else 0.5], [passenger, "ngoi_sau_" + model, 0.0]]:
		if p[0] == "":
			continue
		var person := Rig.instance(p[0])
		Rig.pose(person, p[1], p[2])
		var mesh: MeshInstance3D = person.find_child("Far", true, false)
		_append(out, _baked(mesh), mesh.mesh)
		person.free()
	_meshes[key] = out
	return out


## Lưới của `skin` ở đúng dáng bộ xương đang giữ.
static func _baked(skin: MeshInstance3D) -> ArrayMesh:
	var bones: Skeleton3D = skin.get_parent()
	var pose: Array[Transform3D] = []
	for b in skin.skin.get_bind_count():
		var bone := skin.skin.get_bind_bone(b)
		if bone < 0:
			bone = bones.find_bone(skin.skin.get_bind_name(b))
		pose.append(bones.get_bone_global_pose(bone) * skin.skin.get_bind_pose(b))
	var out := ArrayMesh.new()
	for i in skin.mesh.get_surface_count():
		var a := skin.mesh.surface_get_arrays(i)
		var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var ids: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per := weights.size() / points.size()
		for v in points.size():
			var at := Vector3.ZERO
			var normal := Vector3.ZERO
			for k in range(v * per, v * per + per):
				if weights[k] > 0.0:
					at += pose[ids[k]] * points[v] * weights[k]
					normal += pose[ids[k]].basis * normals[v] * weights[k]
			points[v] = at
			normals[v] = normal.normalized()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = a[Mesh.ARRAY_TEX_UV]
		arrays[Mesh.ARRAY_INDEX] = a[Mesh.ARRAY_INDEX]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


static func _append(to: ArrayMesh, from: Mesh, materials: Mesh) -> void:
	for i in from.get_surface_count():
		to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from.surface_get_arrays(i))
		to.surface_set_material(to.get_surface_count() - 1, materials.surface_get_material(i))


## Lưới đèn của một loại xe: {"back": phần đứng yên theo thân, "front": đèn trước trong trục của ghi đông, "rest": chỗ của ghi đông lúc đi thẳng}.
## Màu kính lấy từ vật liệu của model, dồn vào một ảnh nhỏ để cả xe dùng chung một vật liệu.
static func _lamps_of(model: String) -> Dictionary:
	var bike := Rig.instance(model)
	var steer: Node3D = bike.find_child("Steer", true, false)
	var names := ["Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R"]
	var image := Image.create_empty(names.size() * 8, 8, false, Image.FORMAT_RGB8)
	for n in names.size():
		var lamp: MeshInstance3D = bike.find_child(names[n], true, false)
		image.fill_rect(Rect2i(n * 8, 0, 8, 8), (lamp.mesh.surface_get_material(0) as StandardMaterial3D).albedo_color)
	var glass := ImageTexture.create_from_image(image)
	var made := {"rest": steer.transform}
	for part: Array in [["back", names.slice(1)], ["front", names.slice(0, 1)]]:
		var mesh := ArrayMesh.new()
		for name: String in part[1]:
			var lamp: MeshInstance3D = bike.find_child(name, true, false)
			var a := lamp.mesh.surface_get_arrays(0)
			var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var uvs := PackedVector2Array()
			uvs.resize(points.size())
			uvs.fill(Vector2((names.find(name) + 0.5) / names.size(), 0.5))
			a[Mesh.ARRAY_VERTEX] = lamp.transform * points
			a[Mesh.ARRAY_TEX_UV] = uvs
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			var material := StandardMaterial3D.new()
			material.resource_name = name
			material.albedo_texture = glass
			mesh.surface_set_material(mesh.get_surface_count() - 1, material)
		var holder := Node3D.new()
		var source := MeshInstance3D.new()
		source.name = "Lamps"
		source.mesh = mesh
		holder.add_child(source)
		made[part[0]] = CarLamps.prepare(holder)
		holder.free()
	bike.free()
	return made


## Đèn xe máy: đèn trước là một phần riêng vì quay theo ghi đông, và luôn bật cả ban ngày.
class Lamps extends CarLamps:
	var front: CarLamps
	var rest: Transform3D


	func _init(made: Dictionary) -> void:
		super(made.get("back", {}))
		rest = made.get("rest", Transform3D())
		front = CarLamps.new(made.get("front", {}))
		front.transform = rest
		add_child(front)
		for part: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
			Lod.give(part, FAR, Lod.FIXED)


	func show_lamps(lamps: int, dark: bool) -> void:
		super(lamps, dark)
		lit.x = 1.0
		front.show_low(dark)

