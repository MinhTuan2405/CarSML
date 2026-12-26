extends Node3D
## Đèn tín hiệu của một mạng đường: cột ở mỗi vạch dừng, cột nhắc lại bên kia nút, bóng sáng và số đếm giây.
## Lõi Rust quyết định màu (`CarSmlRoads.signal_states`), chỉ theo `time`; lưu chuyến thì lưu `time` là đủ để mở lại đúng pha.
## Hỏi đèn của một làn: `light_for`.
## Chỗ của mọi bóng tính lúc vào cảnh; cột, bóng, quầng của mỗi nút là một phần của bộ tải (`stream`), không có thì dựng hết ngay.

const Mat := preload("res://world/materials.gd")
const Junction := preload("res://world/town/junction.gd")
const Kit := preload("res://world/town/kit.gd")
const TownMaterials := preload("res://world/town/materials.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")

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
var _stream: Stream
## Nút -> {first, count: khoảng của nó trong `_bulbs`, lamps, halos: MultiMesh khi đang có trong cảnh}.
var _groups := {}
## [cụm, màu hoặc -1 với số đếm, loại, hướng mũi tên] của từng bóng.
var _bulbs: Array[Array] = []
var _shown := PackedInt32Array()
var _materials := {}


## Cột và bóng của một nút, dựng ở luồng phụ.
class Built:
	extends RefCounted
	var kit := Kit.new()
	var solids := []
	## Như `_bulbs`, và chỗ của từng bóng.
	var bulbs: Array[Array] = []
	var places: Array[Transform3D] = []


func _init(net: RefCounted, loader: Stream = null) -> void:
	_net = net
	_stream = loader
	name = "Signals"


func _ready() -> void:
	heads = _net.call("signal_heads")
	if heads.is_empty():
		return
	TownMaterials.surface()
	for shader: String in ["lamp", "lamp_halo"]:
		var material := ShaderMaterial.new()
		material.shader = load("res://world/signs/%s.gdshader" % shader)
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (HALO if shader == "lamp_halo" else 1.0)
		quad.material = material
		_materials[shader] = quad
	var spots := {}
	for spot: Dictionary in _net.call("spots"):
		if spot.kind == "signal":
			spots["%s/%d" % [spot.segment, spot.lane_sign]] = spot
	# Nút -> [[các cụm của một vạch dừng, cụm chính đứng đầu], chỗ đặt đèn].
	var stops := {}
	var i := 0
	while i < heads.size():
		var group := [i]
		while i + group.size() < heads.size() and not heads[i + group.size()].main:
			group.append(i + group.size())
		stops.get_or_add(heads[i].node, []).append([group, spots["%s/%d" % [heads[i].segment, heads[i].lane_sign]]])
		i += group.size()
	var nodes := stops.keys()
	var built := []
	built.resize(nodes.size())
	var task := WorkerThreadPool.add_group_task(func(n: int) -> void: built[n] = _build(stops[nodes[n]]), nodes.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var pieces := []
	for n in nodes.size():
		var made: Built = built[n]
		_groups[nodes[n]] = {"first": _bulbs.size(), "count": made.bulbs.size(), "lamps": null, "halos": null}
		for b in made.bulbs.size():
			_note(made.bulbs[b], made.places[b])
		_bulbs.append_array(made.bulbs)
		var p := Stream.Piece.new()
		p.label = "Signals_" + String(nodes[n])
		p.parent = self
		p.area = Mat.area_of(made.places)
		p.end = RANGE
		p.kind = Lod.FIXED
		p.make = func(_none: Variant) -> Array: return _steps(nodes[n], _build(stops[nodes[n]]))
		pieces.append(p)
	_shown.resize(_bulbs.size())
	_shown.fill(-1)
	if _stream:
		_stream.add(pieces)
	else:
		Stream.build_all(pieces)
	_show()


func _build(stops: Array) -> Built:
	var out := Built.new()
	for s: Array in stops:
		_stop_post(out, s[1], s[0])
		_repeater(out, s[0])
	return out


## Ghi bóng vào cụm của nó, cho test và ảnh chụp tìm.
func _note(bulb: Array, place: Transform3D) -> void:
	var all: Dictionary = heads[bulb[0]].get_or_add("bulbs", {"red": [], "yellow": [], "green": []})
	if bulb[2] != NUMBER:
		all[ORDER[bulb[1]]].append(place.orthonormalized())


func _steps(node: String, made: Built) -> Array:
	var mesh := made.kit.commit(TownMaterials.surface())
	return [
		func(root: Node3D) -> void:
			var body := MeshInstance3D.new()
			body.name = "Posts"
			body.mesh = mesh
			Lod.give(body, RANGE, Lod.FIXED)
			root.add_child(body)
			Solids.roadside(root, made.solids),
		func(root: Node3D) -> void:
			var group: Dictionary = _groups[node]
			group.lamps = _fill(root, "lamp", made.places)
			group.halos = _fill(root, "lamp_halo", made.places)
			# Bóng mới chưa hiện gì: xóa điều đã nhớ để `_show` đặt lại đúng màu của giây này.
			for b: int in range(group.first, group.first + group.count):
				_shown[b] = -1
			_show()]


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
	for group: Dictionary in _groups.values():
		if not is_instance_valid(group.lamps):
			continue
		for n: int in group.count:
			var i: int = group.first + n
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
			group.lamps.multimesh.set_instance_custom_data(n, custom)
			group.halos.multimesh.set_instance_custom_data(n, custom)


func _fill(root: Node3D, shader: String, places: Array[Transform3D]) -> MultiMeshInstance3D:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = _materials[shader]
	many.instance_count = places.size()
	for i in places.size():
		# Quầng giữ cỡ của nó; ô bóng mang cỡ trong khung.
		many.set_instance_transform(i, places[i] if shader == "lamp" else places[i].orthonormalized())
		many.set_instance_custom_data(i, Color(0, 0, 0, 0))
	var node := MultiMeshInstance3D.new()
	node.name = shader.to_pascal_case()
	node.multimesh = many
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	return node


## Khung của junction.gd: +z ra đường, người lái tới từ +x.
static func _post_frame(spot: Transform3D) -> Transform3D:
	return Transform3D(Basis(spot.basis.z, Vector3.UP, -spot.basis.x), spot.origin)


func _stop_post(to: Built, spot: Dictionary, group: Array) -> void:
	var kit := to.kit
	var at := _post_frame(spot.transform)
	# Khai kiểu trước khi tính: phép tính không kiểu ở luồng phụ đã làm game sập đúng tại đây (V04-13).
	var lanes: Vector2 = spot.lanes
	var x: float = spot.x
	var reach := clampf(absf(x - (lanes.x + lanes.y) / 2), 1.8, MAX_ARM)
	var bulbs := Junction.add_signal(kit, at, reach, "")
	_add(to, group[0], bulbs, at.basis.x)
	_number(to, group[0], at * Vector3(0.126, 5.95, reach - 0.875), at.basis.x, Vector2(0.44, 0.36))
	for n in range(1, group.size()):
		# Cụm mũi tên treo trên cần phía trong bảng đếm giây, và một cụm trên thân cột cho người đứng sát vạch.
		var spots := {"red": [], "yellow": [], "green": []}
		var turned := at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 5.85, reach - 1.0 - 0.65 * n))
		Junction.add_head(kit, turned, RADIUS, spots)
		Junction.add_head(kit, at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.14, 3.15, 0.55 * n)), RADIUS, spots)
		kit.stamp(_bracket(0.55 * n), at)
		_add(to, group[n], spots, at.basis.x)
	to.solids.append(Solids.pole(0.11, 6.1, Transform3D(Basis(), at.origin)))


func _repeater(to: Built, group: Array) -> void:
	var kit := to.kit
	var at := _post_frame(heads[group[0]].repeater)
	_add(to, group[0], Junction.add_repeater(kit, at, ""), at.basis.x)
	var extra := Kit.new()
	extra.box(Vector3(0.0, 2.28, -0.27), Vector3(0.12, 2.68, 0.27), Kit.Surface.PLAIN, Color(0.05, 0.05, 0.055), Kit.Finish.GLOSS)
	kit.stamp(extra, at)
	_number(to, group[0], at * Vector3(0.126, 2.48, 0), at.basis.x, Vector2(0.44, 0.34))
	for n in range(1, group.size()):
		var spots := {"red": [], "yellow": [], "green": []}
		Junction.add_head(kit, at * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.12, 3.3, 0.55 * n)), RADIUS, spots)
		kit.stamp(_bracket(0.55 * n), at)
		_add(to, group[n], spots, at.basis.x)
	to.solids.append(Solids.pole(0.075, 3.9, Transform3D(Basis(), at.origin)))


## Hai thanh ngắn giữ cụm đèn phụ cạnh thân cột.
static func _bracket(reach: float) -> Kit:
	var k := Kit.new()
	for y: float in [2.95, 3.45]:
		k.bar(Vector3(0, y, 0), Vector3(0.04, y, reach), 0.02, Color(0.62, 0.64, 0.65), Kit.Finish.METAL)
	return k


## Ghi các bóng của một cụm; `facing` là hướng chiếu.
func _add(to: Built, head: int, bulbs: Dictionary, facing: Vector3) -> void:
	var basis := Basis(Vector3.UP.cross(facing), Vector3.UP, facing)
	var turns: PackedStringArray = heads[head].turns
	var kind := ROUND if heads[head].main else ARROW
	var arrow := 1 if "left" in turns or "u_turn" in turns else (2 if "right" in turns else 0)
	for color in ORDER.size():
		for p: Vector3 in bulbs[ORDER[color]]:
			# Kính của bóng nhô ra 3,5 cm.
			var at := Transform3D(basis.scaled_local(Vector3.ONE * RADIUS * 2), p + facing * 0.04)
			to.bulbs.append([head, color, kind, arrow if kind == ARROW else 0])
			to.places.append(at)


func _number(to: Built, head: int, at: Vector3, facing: Vector3, size: Vector2) -> void:
	to.bulbs.append([head, -1, NUMBER, 0])
	to.places.append(Transform3D(Basis(Vector3.UP.cross(facing) * size.x, Vector3.UP * size.y, facing), at))
