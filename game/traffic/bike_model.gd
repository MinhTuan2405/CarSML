extends MeshInstance3D
## Hình của một xe máy do máy lái, có một hoặc hai người ngồi. Cùng cách gọi với `car_model.gd`, thêm `dress` và `ride`.
##
## - Bản xa là chính node này: xe, người, đèn nướng thành một mặt lưới đứng yên, dùng chung cho mọi xe cùng kiểu, nên mỗi xe chỉ một node và
##   một lệnh vẽ. Bản này cũng là vật đổ bóng và là hình trong gương của xe ở gần.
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
const FAR_SHADER := preload("res://traffic/bike_far.gdshader")

const DRIVERS := ["lai_nam", "lai_nu"]
## Để `scripts/build-windows.sh` biết bản phát hành cần các file này.
const FILES := ["res://models/xe_so.glb", "res://models/xe_ga.glb", "res://models/lai_nam.glb", "res://models/lai_nu.glb"]
## Phần xe chở hai người [ước].
const TWO_UP := 0.25
## Gần hơn mức này (m) thì dùng bản có xương; xa hơn `FAR` thì xe chỉ còn vài điểm ảnh; bóng đổ thì tới `SHADOW`.
const NEAR := 25.0
const FAR := 500.0
const SHADOW := 90.0
## Xa hơn mức này (m) thì không thấy xe nghiêng, chống chân; đèn thì vẫn đổi.
const LIVELY := 130.0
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
## Mã phần trong UV2.x của bản xa, trùng `bike_far.gdshader`: người và áo của người ngồi sau thì cộng 2.
const PARTS := {"Parts": 0, "Paint": 1, "Person": 2, "Mask": 2, "Shirt": 3, "Lamp_Low": 6, "Lamp_Tail": 7, "Lamp_Turn_L": 8, "Lamp_Turn_R": 9, "MirrorShell": 10, "MirrorGlass": 11}
## Bản rút gọn của model vẽ mỗi gương chiếu hậu là một hộp đen dẹt không có cần. Phần `Parts` cao hơn mức này (m) là hai hộp đó, và được
## thay bằng gương dựng ở `_add_mirror`.
const MIRRORS_ABOVE := 1.15
const MIRROR_SIDES := 10

## Lưới bản xa và vật liệu theo kiểu, và các bản gần đang rảnh theo kiểu.
static var _meshes := {}
static var _paints := {}
static var _rigs := {}
static var _built_at := -1
static var _built := 0

## Đèn đang sáng, như `CarLamps.lit`. Đèn trước luôn bật, cả ban ngày.
var lit := Vector4(1, 0, 0, 0)
## `traffic.gd` gọi đèn qua đây như với ô tô.
var lamps: Node = self
## Đang chở hai người, và đang chống chân, cho bài thử và chụp ảnh.
var two_up := false
var resting := false

var _kind: Dictionary
var _drawn := false
var _rig: Rig
var _halo: MeshInstance3D
var _driver := ""
var _passenger := ""
var _paint := Color.WHITE
var _shirts: Array[Color] = []
var _bend := 0.0
var _lean := 0.0
var _angle := 0.0
var _still := 0.0
var _spin := 0.0
var _code := -1
var _dark := false


static func _has_models(kind: Dictionary) -> bool:
	return ([kind.model] + DRIVERS).all(func(id: String) -> bool: return ResourceLoader.exists("res://models/%s.glb" % id))


## Nướng mọi bản xa của loại xe này. Gọi lúc mở cảnh.
static func prepare(kind: Dictionary) -> void:
	if not _has_models(kind):
		return
	for driver: String in DRIVERS:
		for passenger: String in [""] + DRIVERS:
			for rest: bool in [false, true]:
				_far_mesh(kind.model, driver, passenger, rest)


## `kind` là một dòng của `CarSmlTraffic.kinds()`.
func _init(kind: Dictionary) -> void:
	_kind = kind
	_drawn = _has_models(kind)
	_stand(0.0)
	if _drawn:
		prepare(kind)
		Lod.give(self, FAR)
	else:
		var size: Vector3 = kind.size
		Mat.mesh_node(self, Mat.box(Vector3(0.3, 0.7, size.z), Mat.flat(Color(0.35, 0.1, 0.1))), Transform3D(Basis(), Vector3(0, 0.45, 0)))
		Mat.mesh_node(self, Mat.box(Vector3(0.45, size.y - 0.75, 0.4), Mat.flat(Color(0.3, 0.4, 0.55))), Transform3D(Basis(), Vector3(0, (size.y + 0.75) / 2, -0.1)))


## Model quay mặt về +Z, đường chạy theo -Z; nghiêng quanh vệt bánh, dương là sang phải.
func _stand(lean: float) -> void:
	_lean = lean
	basis = Basis(Vector3.UP, PI) * Basis(Vector3.BACK, lean)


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
	_stand(0.0)
	if not _drawn:
		return
	mesh = _far_mesh(_kind.model, _driver, _passenger, false)
	set_instance_shader_parameter("paint", _paint)
	set_instance_shader_parameter("shirt", _shirts[0])
	set_instance_shader_parameter("shirt_behind", _shirts[1])
	set_instance_shader_parameter("lit", lit)


## Tốc độ (m/s) và độ quay của thân xe (rad mỗi mét, dương là sang phải) ở khung hình này; `distance` là khoảng cách tới người nhìn.
func ride(speed: float, bend: float, delta: float, distance: float) -> void:
	if distance > LIVELY:
		return
	_bend = lerpf(_bend, bend, 1.0 - exp(-delta / SETTLE))
	var lean := clampf(atan(speed * speed * _bend / 9.8), -MOST_LEAN, MOST_LEAN)
	if absf(lean - _lean) > 0.002:
		_stand(lean)
	_angle = clampf(-rad_to_deg(atan(_bend * float(_kind.wheelbase))), -Rig.MOST_STEER, Rig.MOST_STEER)
	_still = _still + delta if speed < STANDING else 0.0
	var rest := _still > REST or (resting and speed < MOVING)
	if rest != resting:
		resting = rest
		if _drawn:
			mesh = _far_mesh(_kind.model, _driver, _passenger, rest)


## `rolled` là số mét xe đi trong khung hình này, `distance` là khoảng cách tới người nhìn.
func show_at(distance: float, rolled: float) -> void:
	if not _drawn:
		return
	if distance < NEAR and _rig == null:
		_borrow()
	elif distance > NEAR * 1.12 and _rig:
		_give_back()
	var shadow := SHADOW_CASTING_SETTING_ON if distance < SHADOW else SHADOW_CASTING_SETTING_OFF
	if cast_shadow != shadow:
		cast_shadow = shadow
	if _rig:
		_spin = fposmod(_spin + rolled / float(_kind.wheel_radius), TAU)
		_rig.move(_angle, _spin, resting, get_process_delta_time())


## Như `CarLamps.show_lamps`, nhưng đèn trước luôn sáng; quầng thì chỉ lúc trời tối.
func show_lamps(code: int, dark: bool) -> void:
	if code == _code and dark == _dark:
		return
	_code = code
	_dark = dark
	lit = Vector4(1.0, 2.0 if code & CarLamps.BRAKE else float(dark), float(code & CarLamps.LEFT != 0), float(code & CarLamps.RIGHT != 0))
	if not _drawn:
		return
	set_instance_shader_parameter("lit", lit)
	if _rig:
		_rig.light(lit)
	if dark and _halo == null:
		_halo = MeshInstance3D.new()
		_halo.mesh = Rig.glass_of(_kind.model).halo
		_halo.cast_shadow = SHADOW_CASTING_SETTING_OFF
		add_child(Lod.give(_halo, FAR, Lod.FIXED))
	if _halo:
		_halo.visible = dark
		_halo.set_instance_shader_parameter("lit", lit)


func _borrow() -> void:
	var idle: Array = _rigs.get_or_add([_kind.model, _driver, _passenger], [])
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
	_rig.light(lit)
	add_child(_rig)
	_rig.start(_angle, resting)
	# Bản xa vẫn đổ bóng và vẫn là hình trong gương.
	layers = Layers.MIRROR_ONLY


func _give_back() -> void:
	if _rig == null:
		return
	remove_child(_rig)
	_rigs[[_kind.model, _rig.driver, _rig.passenger]].append(_rig)
	_rig = null
	layers = Layers.WORLD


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


## Xe và người ở một dáng, gộp thành một mặt lưới đứng yên, có sẵn các mức thưa dần.
static func _far_mesh(model: String, driver: String, passenger: String, rest: bool) -> Mesh:
	var key := [model, driver, passenger, rest]
	if _meshes.has(key):
		return _meshes[key]
	var made := {"points": PackedVector3Array(), "normals": PackedVector3Array(), "uvs": PackedVector2Array(), "codes": PackedVector2Array(), "index": PackedInt32Array()}
	var paint := ShaderMaterial.new()
	paint.shader = FAR_SHADER
	var bike := Rig.instance(model)
	for part: MeshInstance3D in bike.find_children("Far*", "MeshInstance3D", true, false):
		_append(made, part.mesh, part.mesh, 0, part.name == &"Far")
		for i in part.mesh.get_surface_count():
			var material: StandardMaterial3D = part.mesh.surface_get_material(i)
			if material.resource_name == "Parts":
				paint.set_shader_parameter("parts", material.albedo_texture)
				paint.set_shader_parameter("parts_orm", material.roughness_texture)
	bike.free()
	for p: Array in [[driver, ("chong_chan_" if rest else "lai_") + model, 0.0 if rest else 0.5, "driver", 0], [passenger, "ngoi_sau_" + model, 0.0, "passenger", 2]]:
		if p[0] == "":
			continue
		var person := Rig.instance(p[0])
		Rig.pose(person, p[1], p[2])
		var skin: MeshInstance3D = person.find_child("Far", true, false)
		_append(made, _baked(skin), skin.mesh, p[4])
		paint.set_shader_parameter(p[3], (skin.mesh.surface_get_material(0) as StandardMaterial3D).albedo_texture)
		person.free()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = made.points
	arrays[Mesh.ARRAY_NORMAL] = made.normals
	arrays[Mesh.ARRAY_TEX_UV] = made.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = made.codes
	arrays[Mesh.ARRAY_INDEX] = made.index
	var out := ImporterMesh.new()
	# Hai dáng của cùng kiểu dùng chung vật liệu.
	out.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _paints.get_or_add([model, driver, passenger], paint))
	out.generate_lods(25.0, 60.0, [])
	_meshes[key] = out.get_mesh()
	return _meshes[key]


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


## Thêm mọi mặt lưới của `from` vào `made`; tên vật liệu cho biết là phần nào. `mirrors`: đây là thân xe, thay hai gương.
static func _append(made: Dictionary, from: Mesh, materials: Mesh, shift: int, mirrors := false) -> void:
	for i in from.get_surface_count():
		var arrays := from.surface_get_arrays(i)
		var name := materials.surface_get_material(i).resource_name
		var code: int = PARTS[name] + (shift if name in ["Person", "Mask", "Shirt"] else 0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs := PackedVector2Array()
		if arrays[Mesh.ARRAY_TEX_UV] != null:
			uvs = arrays[Mesh.ARRAY_TEX_UV]
		uvs.resize(points.size())
		if name == "Lamp_Low":
			uvs = _across(points)
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if mirrors and name == "Parts":
			index = _swap_mirrors(made, points, index)
		_add(made, points, arrays[Mesh.ARRAY_NORMAL], uvs, code, index)


static func _add(made: Dictionary, points: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, code: int, index: PackedInt32Array) -> void:
	var first: int = made.points.size()
	var codes := PackedVector2Array()
	codes.resize(points.size())
	codes.fill(Vector2(code, 0))
	var moved := PackedInt32Array()
	for n in index:
		moved.append(first + n)
	made.points.append_array(points)
	made.normals.append_array(normals)
	made.uvs.append_array(uvs)
	made.codes.append_array(codes)
	made.index.append_array(moved)


## Chỗ của từng đỉnh trên mặt đèn nhìn từ trước: (0, 0) là giữa, dài 1 là mép, để shader vẽ tim đèn và choá.
static func _across(points: PackedVector3Array) -> PackedVector2Array:
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	var out := PackedVector2Array()
	for p in points:
		var from := (p - box.get_center()) / (box.size / 2)
		out.append(Vector2(from.x, from.y))
	return out


## Trả danh sách tam giác đã bỏ hai hộp gương, và dựng gương mới vào `made` đúng chỗ của chúng.
static func _swap_mirrors(made: Dictionary, points: PackedVector3Array, index: PackedInt32Array) -> PackedInt32Array:
	var kept := PackedInt32Array()
	var boxes := {}
	for n in range(0, index.size(), 3):
		var corners := [points[index[n]], points[index[n + 1]], points[index[n + 2]]]
		if corners.any(func(p: Vector3) -> bool: return p.y < MIRRORS_ABOVE):
			kept.append_array(index.slice(n, n + 3))
			continue
		for p: Vector3 in corners:
			var side := signf(p.x)
			boxes[side] = (boxes[side] as AABB).expand(p) if boxes.has(side) else AABB(p, Vector3.ZERO)
	if boxes.size() != 2:
		push_warning("Bản xa của xe máy không có hai gương ở chỗ mong đợi, xem MIRRORS_ABOVE")
	for side: float in boxes:
		_add_mirror(made, boxes[side].get_center(), side)
	return kept


## Một gương như bản gần (`_steer` trong tools/people/bikes.py): vỏ bầu dục, mặt kính nhìn về phía người lái, cần nối xuống ghi đông.
static func _add_mirror(made: Dictionary, at: Vector3, side: float) -> void:
	# Hướng của lưng vỏ, tức là phía trước xe.
	var ahead := Vector3(side * 0.20, -0.06, 1.0).normalized()
	var across := Vector3.UP.cross(ahead).normalized()
	var up := ahead.cross(across)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var index := PackedInt32Array()
	# Lưng vỏ khum: mép, vành giữa, rồi đỉnh.
	for ring: Array in [[0.054, 0.0, 0.25], [0.040, 0.021, 0.8]]:
		for n in MIRROR_SIDES:
			var out := across * cos(TAU * n / MIRROR_SIDES) * 1.35 + up * sin(TAU * n / MIRROR_SIDES)
			points.append(at + out * ring[0] + ahead * ring[1])
			normals.append((out.normalized() * (1.0 - ring[2]) + ahead * ring[2]).normalized())
	points.append(at + ahead * 0.030)
	normals.append(ahead)
	for n in MIRROR_SIDES:
		var next := (n + 1) % MIRROR_SIDES
		index.append_array([n, n + MIRROR_SIDES, next, next, n + MIRROR_SIDES, next + MIRROR_SIDES, n + MIRROR_SIDES, 2 * MIRROR_SIDES, next + MIRROR_SIDES])
	# Cần: ống ba cạnh qua bốn điểm, tính từ tâm gương.
	var stem: Array[Vector3] = [Vector3(-side * 0.087, -0.195, -0.065), Vector3(-side * 0.077, -0.115, -0.040), Vector3(-side * 0.037, -0.035, -0.005), Vector3.ZERO]
	var first := points.size()
	for p in stem:
		for n in 3:
			var out := Vector3(cos(TAU * n / 3), 0, sin(TAU * n / 3))
			points.append(at + p + out * 0.007)
			normals.append(out)
	for ring in stem.size() - 1:
		for n in 3:
			var a := first + ring * 3 + n
			var b := first + ring * 3 + (n + 1) % 3
			index.append_array([a, b, a + 3, b, b + 3, a + 3])
	_add(made, points, normals, _blank(points), PARTS.MirrorShell, index)
	# Mặt kính, quay ngược lại phía người lái.
	points = [at - ahead * 0.002]
	index.clear()
	for n in MIRROR_SIDES:
		points.append(at - ahead * 0.002 + (across * cos(TAU * n / MIRROR_SIDES) * 1.35 + up * sin(TAU * n / MIRROR_SIDES)) * 0.054)
		index.append_array([0, 1 + n, 1 + (n + 1) % MIRROR_SIDES])
	normals = PackedVector3Array()
	normals.resize(points.size())
	normals.fill(-ahead)
	_add(made, points, normals, _blank(points), PARTS.MirrorGlass, index)


static func _blank(points: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(points.size())
	return out
