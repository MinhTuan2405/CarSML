extends Node3D
## Đèn tín hiệu của một mạng đường: cột ở mỗi vạch dừng, cột nhắc lại bên kia nút, bóng sáng và số đếm giây.
## Lõi Rust quyết định màu (`CarSmlRoads.signal_states`), chỉ theo `time`; lưu chuyến thì lưu `time` là đủ để mở lại đúng pha.
## Hỏi đèn của một làn: `light_for`.

const Junction := preload("res://world/town/junction.gd")
const Kit := preload("res://world/town/kit.gd")
const TownMaterials := preload("res://world/town/materials.gd")
const Layers := preload("res://world/layers.gd")

const RADIUS := 0.15
const HALO := 1.5
const RANGE := 450.0
const MAX_ARM := 6.5
## Loại bóng trong lamp.gdshader.
enum { ROUND, ARROW, NUMBER }
const ORDER := ["red", "yellow", "green"]

## Đồng hồ của đèn, giây.
var time := 0.0
## Các cụm đèn của lõi, kèm `bulbs`: {màu: [Transform3D]} (+z là hướng chiếu), cụm ở vạch dừng trước, cụm nhắc lại sau.
var heads: Array = []

var _net: RefCounted
var _lamps := MultiMesh.new()
var _halos := MultiMesh.new()
## [cụm, màu hoặc -1 với số đếm, loại, hướng mũi tên] của từng bóng.
var _bulbs: Array[Array] = []
var _shown := PackedInt32Array()
## Chỉ tạo khi mạng có đèn: thân không gắn vào cây cảnh thì Godot báo rò lúc thoát.
var _blocks: StaticBody3D


func _init(net: RefCounted) -> void:
	_net = net
	name = "Signals"


func _ready() -> void:
	heads = _net.call("signal_heads")
	if heads.is_empty():
		return
	_blocks = StaticBody3D.new()
	_blocks.collision_layer = Layers.CAMERA_ONLY
	_blocks.collision_mask = 0
	var spots := {}
	for spot: Dictionary in _net.call("spots"):
		if spot.kind == "signal":
			spots["%s/%d" % [spot.segment, spot.lane_sign]] = spot
	var kits := {}
	var places: Array[Transform3D] = []
	var i := 0
	while i < heads.size():
		# Các cụm của cùng một vạch dừng đứng liền nhau, cụm chính đứng đầu.
		var group := [i]
		while i + group.size() < heads.size() and not heads[i + group.size()].main:
			group.append(i + group.size())
		var node: String = heads[i].node
		if not kits.has(node):
			kits[node] = Kit.new()
		_stop_post(kits[node], spots["%s/%d" % [heads[i].segment, heads[i].lane_sign]], group, places)
		_repeater(kits[node], group, places)
		i += group.size()
	for node: String in kits:
		var body := MeshInstance3D.new()
		body.name = "Posts_" + node
		body.mesh = kits[node].commit(TownMaterials.surface())
		body.visibility_range_end = RANGE
		add_child(body)
	_fill(_lamps, "lamp", Vector2.ONE, places)
	_fill(_halos, "lamp_halo", Vector2.ONE * HALO, places)
	add_child(_blocks)
	_show()


func _physics_process(delta: float) -> void:
	time += delta


func _process(_delta: float) -> void:
	_show()


## Đèn mà làn này thấy ở vạch dừng phía trước, xem `CarSmlRoads.signal_at`. Rỗng khi không có đèn.
func light_for(segment: String, lane: int, turn := "") -> Dictionary:
	return _net.call("signal_at", segment, lane, turn, time)


## Các vạch dừng có đèn dọc một tuyến, theo thứ tự đi qua: {s: lý trình của vạch trên tuyến, segment, lane, turn}.
## Hỏi màu bằng `light_for(segment, lane, turn)`.
func on_route(path: RefCounted) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lines: Array = _net.call("stop_lines")
	var links: Array = _net.call("links")
	for i in path.segments.size() - 1:
		var name: String = path.segments[i].trim_prefix("-")
		var way := -1 if path.segments[i].begins_with("-") else 1
		var next: String = path.segments[i + 1].trim_prefix("-")
		var found := links.filter(func(l: Dictionary) -> bool: return l.from == name and signi(l.from_lane) == way and l.to == next)
		for line: Dictionary in lines:
			if line.segment != name or line.lane_sign != way or found.is_empty():
				continue
			if light_for(name, found[0].from_lane, found[0].turn).is_empty():
				continue
			# Tuyến có thể qua cùng một nút nhiều lần, nên dò từ cuối đoạn này.
			var at: Vector2 = path.locate((line.from + line.to) / 2, path.starts[i + 1] - 15.0)
			out.append({"s": at.x, "segment": name, "lane": found[0].from_lane, "turn": found[0].turn})
	return out


func _show() -> void:
	if heads.is_empty():
		return
	var states: PackedFloat64Array = _net.call("signal_states", time)
	for i in _bulbs.size():
		var b := _bulbs[i]
		var light := int(states[b[0] * 2])
		var left := states[b[0] * 2 + 1]
		var value: int = b[3]
		var on: bool = b[1] == light
		if b[2] == NUMBER:
			# Đếm khi đỏ và xanh; vàng quá ngắn để đọc số.
			value = clampi(ceili(left), 0, 99) if left < INF else 0
			on = light != 1 and value > 0
		var packed := (light + value * 4 + 1000) if on else 0
		if _shown[i] == packed:
			continue
		_shown[i] = packed
		var custom := Color(light, value, b[2], 1.0 if on else 0.0)
		_lamps.set_instance_custom_data(i, custom)
		_halos.set_instance_custom_data(i, custom)


func _fill(many: MultiMesh, shader: String, size: Vector2, places: Array[Transform3D]) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	var material := ShaderMaterial.new()
	material.shader = load("res://world/signs/%s.gdshader" % shader)
	quad.material = material
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = places.size()
	for i in places.size():
		# Quầng giữ cỡ của nó; ô bóng mang cỡ trong khung.
		many.set_instance_transform(i, places[i] if shader == "lamp" else places[i].orthonormalized())
		many.set_instance_custom_data(i, Color(0, 0, 0, 0))
	_shown.resize(places.size())
	_shown.fill(-1)
	var node := MultiMeshInstance3D.new()
	node.name = shader.to_pascal_case()
	node.multimesh = many
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## Khung của junction.gd: +z ra đường, người lái tới từ +x.
static func _post_frame(spot: Transform3D) -> Transform3D:
	return Transform3D(Basis(spot.basis.z, Vector3.UP, -spot.basis.x), spot.origin)


func _stop_post(kit: Kit, spot: Dictionary, group: Array, places: Array[Transform3D]) -> void:
	var at := _post_frame(spot.transform)
	var middle: float = (spot.lanes.x + spot.lanes.y) / 2
	var reach := clampf(absf(spot.x - middle), 1.8, MAX_ARM)
	var bulbs := Junction.add_signal(kit, at, reach, "")
	_add(group[0], bulbs, at.basis.x, places)
	_number(group[0], at * Vector3(0.126, 5.95, reach - 0.875), at.basis.x, Vector2(0.44, 0.36), places)
	for n in range(1, group.size()):
		# Cụm mũi tên treo trên cần phía trong bảng đếm giây, và một cụm trên thân cột cho người đứng sát vạch.
		var spots := {"red": [], "yellow": [], "green": []}
		var turned := at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 5.85, reach - 1.0 - 0.65 * n))
		Junction.add_head(kit, turned, RADIUS, spots)
		Junction.add_head(kit, at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.14, 3.15, 0.55 * n)), RADIUS, spots)
		kit.stamp(_bracket(0.55 * n), at)
		_add(group[n], spots, at.basis.x, places)
	_block_pole(0.11, 6.1, at.origin)


func _repeater(kit: Kit, group: Array, places: Array[Transform3D]) -> void:
	var at := _post_frame(heads[group[0]].repeater)
	_add(group[0], Junction.add_repeater(kit, at, ""), at.basis.x, places)
	var extra := Kit.new()
	extra.box(Vector3(0.0, 2.28, -0.27), Vector3(0.12, 2.68, 0.27), Kit.Surface.PLAIN, Color(0.05, 0.05, 0.055), Kit.Finish.GLOSS)
	kit.stamp(extra, at)
	_number(group[0], at * Vector3(0.126, 2.48, 0), at.basis.x, Vector2(0.44, 0.34), places)
	for n in range(1, group.size()):
		var spots := {"red": [], "yellow": [], "green": []}
		Junction.add_head(kit, at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 3.3, 0.55 * n)), RADIUS, spots)
		kit.stamp(_bracket(0.55 * n), at)
		_add(group[n], spots, at.basis.x, places)
	_block_pole(0.075, 3.9, at.origin)


## Hai thanh ngắn giữ cụm đèn phụ cạnh thân cột.
static func _bracket(reach: float) -> Kit:
	var k := Kit.new()
	for y: float in [2.95, 3.45]:
		k.bar(Vector3(0, y, 0), Vector3(0.04, y, reach), 0.02, Color(0.62, 0.64, 0.65), Kit.Finish.METAL)
	return k


## Ghi các bóng của một cụm; `facing` là hướng chiếu.
func _add(head: int, bulbs: Dictionary, facing: Vector3, places: Array[Transform3D]) -> void:
	var basis := Basis(Vector3.UP.cross(facing), Vector3.UP, facing)
	var turns: PackedStringArray = heads[head].turns
	var kind := ROUND if heads[head].main else ARROW
	var arrow := 1 if "left" in turns or "u_turn" in turns else (2 if "right" in turns else 0)
	var all: Dictionary = heads[head].get_or_add("bulbs", {"red": [], "yellow": [], "green": []})
	for color in ORDER.size():
		for p: Vector3 in bulbs[ORDER[color]]:
			# Kính của bóng nhô ra 3,5 cm.
			var at := Transform3D(basis.scaled_local(Vector3.ONE * RADIUS * 2), p + facing * 0.04)
			_bulbs.append([head, color, kind, arrow if kind == ARROW else 0])
			places.append(at)
			all[ORDER[color]].append(Transform3D(basis, at.origin))


func _number(head: int, at: Vector3, facing: Vector3, size: Vector2, places: Array[Transform3D]) -> void:
	_bulbs.append([head, -1, NUMBER, 0])
	places.append(Transform3D(Basis(Vector3.UP.cross(facing) * size.x, Vector3.UP * size.y, facing), at))


func _block_pole(radius: float, height: float, foot: Vector3) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var id := _blocks.create_shape_owner(_blocks)
	_blocks.shape_owner_set_transform(id, Transform3D(Basis(), foot + Vector3.UP * height / 2))
	_blocks.shape_owner_add_shape(id, shape)
