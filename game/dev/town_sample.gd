extends Node3D
## Ngã tư đô thị mẫu, chuẩn hình cho các đoạn phố của game. Mọi thứ trên phố lấy từ world/town/; ở đây chỉ có mặt đường phẳng
## tạm, cách ghép tám dãy phố quanh ngã tư, và xe người chơi như cảnh chơi thật.
##
## Chạy: godot --path game -- --town-sample     lái bằng bàn phím, xuất phát ở nhánh nam, đầu xe hướng bắc (-z)
## Phố chính chạy dọc z, phố ngang chạy dọc x, tim ngã tư ở gốc tọa độ.

const Surroundings := preload("res://world/environment.gd")
const PlayerCar := preload("res://player/player_car.gd")
const CarCamera := preload("res://player/car_camera.gd")
const Mirrors := preload("res://player/mirrors.gd")
const Keyboard := preload("res://player/keyboard.gd")
const Hud := preload("res://ui/hud.gd")
const Hint := preload("res://ui/hint.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const PerfOverlay := preload("res://ui/perf_overlay.gd")
const Layers := preload("res://world/layers.gd")
const Kit := preload("res://world/town/kit.gd")
const Strip := preload("res://world/town/strip.gd")
const Junction := preload("res://world/town/junction.gd")
const Poles := preload("res://world/town/poles.gd")
const Materials := preload("res://world/town/materials.gd")
const Atmosphere := preload("res://world/town/atmosphere.gd")

const SEED := 2024
## Nửa bề rộng mặt đường, bề rộng vỉa hè của phố chính và phố ngang; bán kính góc phố.
const MAIN := 6.0
const CROSS := 4.5
const MAIN_WALK := 4.0
const CROSS_WALK := 3.5
const RADIUS := 5.0
## Mỗi nhánh dài tới đây thì gặp một phố chắn ngang, để tầm mắt luôn kết thúc ở một dãy nhà.
const MAIN_LENGTH := 125.0
const CROSS_LENGTH := 75.0
const END_ROAD := 8.0
const END_LENGTH := 32.0
const LANE := 2.9
## Mũi xe cách vạch dừng khoảng 1 m.
const STOP_Z := 14.6
const START_Z := 48.0

var surroundings := Surroundings.new()
## Cảnh mẫu không có xe khác chạy; node rỗng để camera và phần đo dùng chung cách gọi với main.gd.
var traffic := Node3D.new()
var car := PlayerCar.new()
var camera := CarCamera.new()
var mirrors := Mirrors.new()
var keyboard := Keyboard.new()
var hud := Hud.new()
var hint := Hint.new()
var key_guide := KeyGuide.new()
var perf_overlay := PerfOverlay.new()
var strips: Array[Node3D] = []
var error := ""
## Giây để dựng xong lưới.
var build_seconds := 0.0
## Gốc giống `place` của main.gd: x là quãng đường tính từ điểm xuất phát.
var place := Vector2.ZERO

## Đè lên `options` của mọi dãy phố; test dùng để bỏ cây, cột.
var street := {}
var _seed := SEED
var _solids: Array[Array] = []


func _init(seed_value := SEED) -> void:
	_seed = seed_value


func _ready() -> void:
	add_child(hud)
	add_child(perf_overlay)
	add_child(surroundings)
	add_child(traffic)
	build_town()
	add_child(car)
	error = car.setup(start_transform())
	if error != "":
		push_error(error)
		hud.show_banner("Không mở được cảnh mẫu:\n" + error)
		set_process(false)
		return
	car.driver = keyboard
	camera.setup(car, keyboard, traffic)
	hud.car = car
	hud.camera = camera
	var cabin_light := OmniLight3D.new()
	cabin_light.position = Vector3(0, 1.35, 0.1)
	cabin_light.omni_range = 2.2
	cabin_light.light_energy = 0.35
	cabin_light.light_color = Color(0.9, 0.95, 1)
	cabin_light.light_cull_mask = Layers.PLAYER_FULL
	car.add_child(cabin_light)
	for n: Node in [mirrors, keyboard, hint, key_guide]:
		add_child(n)
	keyboard.camera_pressed.connect(camera.switch)
	keyboard.restart_pressed.connect(restart)
	keyboard.hint.connect(hint.show_hint)
	keyboard.guide_pressed.connect(key_guide.open)
	keyboard.overlay_pressed.connect(perf_overlay.toggle)
	var behind := surroundings.mirror_environment()
	mirrors.setup(car, behind)
	Atmosphere.apply(surroundings, behind)


func start_transform() -> Transform3D:
	return Transform3D(Basis(), Vector3(LANE, 0, START_Z))


func stop_transform() -> Transform3D:
	return Transform3D(Basis(), Vector3(LANE, 0, STOP_Z))


func restart() -> void:
	keyboard.release()
	car.reset(start_transform())
	camera.snap()


func _process(_delta: float) -> void:
	place = Vector2(START_Z - car.position.z, car.position.x)


## Dựng phố. Tách riêng để test gọi không cần xe.
func build_town() -> void:
	var from := Time.get_ticks_usec()
	Strip.warm_up()
	_plan_strips()
	# Mỗi dãy tính lưới ở một luồng, xong hết mới đưa vào cảnh.
	var job := WorkerThreadPool.add_group_task(func(i: int) -> void: strips[i].prepare(), strips.size())
	WorkerThreadPool.wait_for_group_task_completion(job)
	for s in strips:
		add_child(s)
	_ground()
	_corners()
	_link_poles()
	_collision()
	build_seconds = (Time.get_ticks_usec() - from) / 1e6


func _plan_strips() -> void:
	var seen := {}
	var near_main := CROSS + RADIUS
	var near_cross := MAIN + RADIUS
	# Nhà góc quay mặt chính ra phố chính, mặt bên ra phố ngang; dãy phố ngang bắt đầu sau lưng nhà góc.
	var lead := RADIUS - CROSS_WALK
	var behind := -(MAIN_WALK + Strip.CORNER_DEPTH - RADIUS)
	var number := 1
	for side: int in [Strip.RIGHT, Strip.LEFT]:
		var x := MAIN * side
		_add(Vector3(x, 0, -near_main), Vector3(x, 0, -MAIN_LENGTH), side, "trung_tam", {"sidewalk": MAIN_WALK, "seen": seen, "corner_from": true, "lead_from": lead, "first_number": number})
		_add(Vector3(x, 0, MAIN_LENGTH), Vector3(x, 0, near_main), side, "trung_tam", {"sidewalk": MAIN_WALK, "seen": seen, "corner_to": true, "lead_to": lead, "first_number": number})
		number += 1
	for side: int in [Strip.RIGHT, Strip.LEFT]:
		var z := CROSS * side
		_add(Vector3(near_cross, 0, z), Vector3(CROSS_LENGTH, 0, z), side, "dan_cu", {"sidewalk": CROSS_WALK, "seen": seen, "lead_from": behind, "first_number": number})
		_add(Vector3(-CROSS_LENGTH, 0, z), Vector3(-near_cross, 0, z), side, "dan_cu", {"sidewalk": CROSS_WALK, "seen": seen, "lead_to": behind, "first_number": number})
		number += 1
	for way: float in [-1.0, 1.0]:
		var z := way * (MAIN_LENGTH + END_ROAD)
		_add(Vector3(-END_LENGTH, 0, z), Vector3(END_LENGTH, 0, z), Strip.LEFT if way < 0 else Strip.RIGHT, "trung_tam", {"sidewalk": MAIN_WALK, "seen": seen, "bikes": false})
		var x := way * (CROSS_LENGTH + END_ROAD)
		_add(Vector3(x, 0, END_LENGTH), Vector3(x, 0, -END_LENGTH), Strip.RIGHT if way > 0 else Strip.LEFT, "dan_cu", {"sidewalk": CROSS_WALK, "seen": seen, "bikes": false})


func _add(from: Vector3, to: Vector3, side: int, zone: String, options: Dictionary) -> void:
	strips.append(Strip.create(from, to, side, _seed + strips.size() * 101, zone, options.merged(street, true)))


## Mặt đường phẳng: hai phố giao nhau, bốn phố chắn ở cuối, miếng vá, vạch kẻ.
func _ground() -> void:
	var k := Kit.new()
	var flat := func(x0: float, z0: float, x1: float, z1: float, y: float, kind: Vector2) -> void:
		k.quad(Vector3(x0, y, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3(x0, y, z0), 0, Color.WHITE)
		for i in range(k.kinds.size() - 4, k.kinds.size()):
			k.kinds[i] = kind
			# Bề ngang của làn: tim đường là 0.
			if kind.y > 0.0:
				var p := k.points[i]
				k.uvs[i] = Vector2(p.x if x1 - x0 < z1 - z0 else p.z, 0)
	var m := CROSS + RADIUS
	var c := MAIN + RADIUS
	for way: float in [-1.0, 1.0]:
		flat.call(-MAIN, minf(way * m, way * MAIN_LENGTH), MAIN, maxf(way * m, way * MAIN_LENGTH), 0.0, Vector2(0, MAIN))
		flat.call(minf(way * c, way * CROSS_LENGTH), -CROSS, maxf(way * c, way * CROSS_LENGTH), CROSS, 0.0, Vector2(0, CROSS))
		var z := [way * MAIN_LENGTH, way * (MAIN_LENGTH + END_ROAD)]
		flat.call(-END_LENGTH, z.min(), END_LENGTH, z.max(), 0.0, Vector2.ZERO)
		var x := [way * CROSS_LENGTH, way * (CROSS_LENGTH + END_ROAD)]
		flat.call(x.min(), -END_LENGTH, x.max(), END_LENGTH, 0.0, Vector2.ZERO)
	flat.call(-c, -m, c, m, 0.0, Vector2.ZERO)
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed
	for i in 16:
		# Miếng vá sau khi đào đường, dọc theo chiều đường.
		var at := Vector2(rng.randf_range(-MAIN + 1.0, MAIN - 2.0), rng.randf_range(-90, 90))
		flat.call(at.x, at.y, at.x + rng.randf_range(0.7, 1.4), at.y + rng.randf_range(1.5, 6.0), 0.003, Vector2(2, 0))
	for turn in 4:
		var main := turn % 2 == 0
		var reach := (CROSS if main else MAIN) + 1.5
		var at := Transform3D(Basis(Vector3.UP, turn * PI / 2), Vector3.ZERO).translated_local(Vector3(0, 0, reach))
		Junction.add_markings(k, at, MAIN if main else CROSS, (MAIN_LENGTH if main else CROSS_LENGTH) - reach - 4.0)
	var node := MeshInstance3D.new()
	node.name = "Road"
	node.mesh = k.commit(Materials.asphalt())
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _corners() -> void:
	var k := Kit.new()
	var pictures := Kit.new()
	for i in 4:
		# Góc phần tư: 0 đông bắc, rồi ngược chiều kim đồng hồ.
		var x := 1.0 if i in [0, 3] else -1.0
		var z := -1.0 if i in [0, 1] else 1.0
		var turned := i % 2 == 1
		var at := Transform3D(Basis(Vector3.UP, i * PI / 2), Vector3(x * MAIN, 0, z * CROSS))
		_solids.append_array(Junction.add_corner(k, at, RADIUS, MAIN_WALK if turned else CROSS_WALK, CROSS_WALK if turned else MAIN_WALK))
	# Cột đèn ở bên phải mỗi chiều đi vào, ngay sau vạch dừng.
	for turn in 4:
		var main := turn % 2 == 0
		var half := MAIN if main else CROSS
		var before := (CROSS if main else MAIN) + 5.4
		var arm := Transform3D(Basis(Vector3.UP, turn * PI / 2), Vector3.ZERO)
		# Trong khung của nhánh, xe đi theo -z ở phía x > 0; cột quay cần ra tim đường.
		var foot := arm * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(half + 0.75, Strip.CURB, before))
		Junction.add_signal(k, foot, 3.4 if main else 2.6, "red" if main else "green")
		# Cụm nhắc lại ở góc bên kia ngã tư, để xe đứng ngay vạch dừng vẫn thấy đèn.
		var across := arm * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(half + 0.75, Strip.CURB, -before + 1.2))
		Junction.add_repeater(k, across, "red" if main else "green")
		for at: Transform3D in [foot, across]:
			var pole := CylinderShape3D.new()
			pole.radius = 0.11
			pole.height = 4.0
			_solids.append([pole, at.translated_local(Vector3.UP * 2)])
	for way: float in [-1.0, 1.0]:
		var at := Transform3D(Basis(Vector3.UP, 0.0 if way > 0 else PI), Vector3(way * (MAIN + 1.9), Strip.CURB, way * (CROSS + 1.9)))
		Junction.add_street_names(k, pictures, at, "PHỐ BẾN GẠO", "PHỐ CÂY SẤU")
	# Rào tôn công trường bịt bốn đầu phố chắn.
	for way: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			_fence(k, Vector3(side * END_LENGTH, 0, way * MAIN_LENGTH), Vector3(side * END_LENGTH, 0, way * (MAIN_LENGTH + END_ROAD)))
			_fence(k, Vector3(way * CROSS_LENGTH, 0, side * END_LENGTH), Vector3(way * (CROSS_LENGTH + END_ROAD), 0, side * END_LENGTH))
	var node := MeshInstance3D.new()
	node.name = "Corners"
	node.mesh = k.commit(Materials.surface())
	add_child(node)
	var names := MeshInstance3D.new()
	names.name = "StreetNames"
	names.mesh = pictures.commit(Materials.sign_board())
	add_child(names)


func _fence(k: Kit, a: Vector3, b: Vector3) -> void:
	k.sheet(a, b, b + Vector3.UP * 2.2, a + Vector3.UP * 2.2, Kit.Surface.TIN, Color("3f6f9c"), Kit.Finish.GLOSS, 1.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(maxf(0.3, absf(a.x - b.x)), 2.2, maxf(0.3, absf(a.z - b.z)))
	_solids.append([shape, Transform3D(Basis(), (a + b) / 2 + Vector3.UP * 1.1)])


## Dây vắt qua ngã tư: nối cột cuối nhánh này với cột đầu nhánh kia.
func _link_poles() -> void:
	if strips.any(func(s: Node3D) -> bool: return s.poles.is_empty()):
		return
	var wires := Kit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed + 7
	for pair: Array in [[1, 0], [3, 2], [5, 4], [7, 6]]:
		Poles.link(wires, strips[pair[0]].poles[-1], strips[pair[1]].poles[0], rng)
	# Vài sợi rẽ sang phố ngang.
	for pair: Array in [[0, 4], [1, 4], [2, 7], [3, 5]]:
		var a: Dictionary = strips[pair[0]].poles[-1 if pair[0] in [1, 3] else 0]
		var b: Dictionary = strips[pair[1]].poles[-1 if pair[1] in [5, 7] else 0]
		for i in 6:
			var from: Vector3 = a.telecom[i]
			Poles.add_span(wires, from, b.telecom[i + 3], from.distance_to(b.telecom[i + 3]) * rng.randf_range(0.02, 0.05), 0.009, 0.05, i)
	var node := MeshInstance3D.new()
	node.name = "Wires"
	node.mesh = wires.commit(Materials.wire())
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _collision() -> void:
	var slab := BoxShape3D.new()
	slab.size = Vector3(400, 2, 400)
	_solids.append([slab, Transform3D(Basis(), Vector3.DOWN)])
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = Layers.SOLID
	body.collision_mask = 0
	for s in _solids:
		var id := body.create_shape_owner(body)
		body.shape_owner_set_transform(id, s[1])
		body.shape_owner_add_shape(id, s[0])
	add_child(body)
