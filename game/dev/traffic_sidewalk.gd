extends SceneTree
## Ghi `data/people/sidewalk_<mã file>.json`: hình chữ nhật của mọi vật trên vỉa hè (cây, cột, biển, xe đỗ, bàn ghế, chậu cây), để lõi biết chỗ nào
## người đi bộ không đi được. Lõi đọc file chứ không hỏi cảnh, vì cảnh tải theo đoạn, sau khi người đã đi rồi, và test lõi không có Godot.
## Chạy lại khi đổi mạng đường hay cách bày vỉa hè trong world/town/ (hnhp_scene báo FAIL khi file lệch với cảnh):
##   godot --headless --path game -s res://dev/traffic_sidewalk.gd

const Layers := preload("res://world/layers.gd")
const Props := preload("res://world/town/props.gd")
const Motorbike := preload("res://world/town/motorbike.gd")

const ROAD := "ha_noi_hai_phong_01"
## Vật nằm trong khoảng cao này so với mặt vỉa hè thì vướng người đi, m.
const LOW := 0.25
const HIGH := 1.75
const CURB := 0.15
## Hai mảnh cách nhau dưới mức này là một vật: bàn và ghế quanh nó.
const JOINED := 0.12
## Nửa bề rộng thân xe máy đỗ, và chỗ tay lái trong hệ của xe.
const BODY := 0.18
const BARS := Vector3(0, 0, -0.45)
## Lớn hơn mức này theo cả hai chiều là nhà, không phải đồ trên vỉa hè.
const HOUSE := 2.6


func _initialize() -> void:
	# Chạy bằng `-s` thì script này được đọc trước các autoload, nên cảnh phải nạp ở đây chứ không preload được.
	await process_frame
	var main: Node3D = load("res://main.tscn").instantiate()
	main.road = ROAD
	root.add_child(main)
	await process_frame
	if main.error != "":
		quit(1)
		return
	main.traffic.amount = 0
	main.traffic.restart()
	main.stream.load_everything()
	await physics_frame
	var posts := collect(main)
	var lines := posts.map(func(p: Array) -> String: return "  " + JSON.stringify(p))
	var file := FileAccess.open(path_of(ROAD), FileAccess.WRITE)
	file.store_string("{\n \"note\": \"game/dev/traffic_sidewalk.gd ghi file này; đừng sửa tay. Mỗi vật trên vỉa hè: x, z, hướng (độ), nửa dài, nửa rộng, bo tròn mép (m).\",\n \"posts\": [\n%s\n ]\n}\n" % ",\n".join(lines))
	file.close()
	print("[SIDEWALK] %d vật, ghi vào %s" % [posts.size(), path_of(ROAD)])
	main.queue_free()
	await process_frame
	await process_frame
	quit(0)


static func path_of(road: String) -> String:
	return load("res://world/road_path.gd").data_dir().path_join("people/sidewalk_%s.json" % road)


## Mọi vật, xếp theo chỗ đứng. `every` lớn hơn 1 thì chỉ xét từng ấy khúc phố một lần cho phần đồ đạc nhỏ (bài thử dùng cho nhanh).
static func collect(main: Node3D, every := 1) -> Array:
	var out := []
	var areas := []
	for strip: Node3D in main.scenery.strips:
		areas.append(_area(strip))
	for body: StaticBody3D in main.find_children("*", "StaticBody3D", true, false):
		# Xe và người đang đi (thân của họ cũng là StaticBody3D) không phải đồ trên vỉa hè. Xe đỗ của data/scenarios thì lõi đã biết từ file ấy.
		if body.collision_layer & Layers.SOLID == 0 or body.name in ["Ground", "Barriers"] or main.traffic.is_ancestor_of(body) or main.traffic.parked.is_ancestor_of(body):
			continue
		for id: int in body.get_shape_owners():
			var at: Transform3D = body.global_transform * body.shape_owner_get_transform(id)
			if areas.any(func(a: Rect2) -> bool: return a.has_point(Vector2(at.origin.x, at.origin.z))):
				_add_solid(out, body.shape_owner_get_shape(id, 0), at, main.path.net)
	var jobs := []
	for strip: Node3D in main.scenery.strips:
		for i: int in strip._chunks.size():
			if i % every == 0:
				jobs.append([strip, i, strip.global_transform, []])
	# Tính lưới một khúc phố chạy được ở luồng phụ (strip.gd); mỗi việc ghi vào mảng riêng của nó.
	var task := WorkerThreadPool.add_group_task(func(n: int) -> void: _add_things(jobs[n][3], jobs[n][0], jobs[n][1], jobs[n][2]), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for job: Array in jobs:
		out.append_array(job[3])
	out.sort()
	return out


static func _area(strip: Node3D) -> Rect2:
	var area := Rect2()
	for i: int in strip._points.size():
		var p: Vector3 = strip.global_transform * strip._points[i]
		var here := Rect2(p.x, p.z, 0, 0)
		area = here if i == 0 else area.merge(here)
	return area.grow(16.0)


static func _add_solid(out: Array, shape: Shape3D, at: Transform3D, net: Object) -> void:
	var size := Vector3.ZERO
	var round := 0.0
	if shape is BoxShape3D:
		size = shape.size
	elif shape is CylinderShape3D:
		size.y = shape.height
		round = shape.radius
	else:
		return
	# Dãy xe đỗ là một hộp chung; từng xe đã có ở `_add_things`.
	if minf(size.x, size.z) > HOUSE or is_equal_approx(size.z, Motorbike.LENGTH - 0.2) and is_equal_approx(size.y, 1.0):
		return
	var ground: float = net.call("ground_height", at.origin) + CURB
	if at.origin.y - size.y / 2 > ground + HIGH or at.origin.y + size.y / 2 < ground + LOW:
		return
	out.append(_post(at.origin, -at.basis.z, size.z / 2, size.x / 2, round))


## Xe máy đỗ và đồ không có hình va chạm: bàn ghế, chậu cây.
static func _add_things(out: Array, strip: Node3D, i: int, place: Transform3D) -> void:
	var prints: Array = strip.make_chunk(i).prints
	for kind: Array in prints[0]:
		for at: Transform3D in kind:
			var there := place * at
			# Thân xe hẹp; tay lái rộng bằng cả xe nhưng chỉ dài một gang, ở phía đầu xe (trục -z của model là đuôi).
			out.append(_post(there.origin, there.basis.z, Motorbike.LENGTH / 2 - BODY, BODY - 0.1, 0.1))
			out.append(_post(there * BARS, there.basis.z, 0.06, Motorbike.WIDTH / 2 - 0.06, 0.06))
	var walk: float = strip._o.sidewalk
	var chunk: Dictionary = strip._chunks[i]
	# Theo từng khúc thẳng của bó vỉa: x dọc đường, z âm là vào phía nhà.
	var from: float = chunk.from
	var to: float = chunk.to
	var frame: Transform3D = strip.frame((from + to) / 2)
	var points: PackedVector3Array = frame.affine_inverse() * (prints[5][0] as PackedVector3Array)
	# Thùng rác đã có hình va chạm của nó; nắp và quai rộng hơn vài phân thì bỏ qua.
	var bins: Array[Rect2] = []
	for solid: Array in prints[2]:
		if solid[0] is Vector3 and solid[0].is_equal_approx(Props.BIN):
			var middle: Vector3 = frame.affine_inverse() * (solid[1] as Transform3D).origin
			bins.append(Rect2(middle.x, middle.z, 0, 0).grow(0.56))
	var boxes: Array[Rect2] = []
	for t: int in range(0, points.size() - 2, 3):
		var a := points[t]
		# Phần lớn mặt lưới là của mặt tiền nhà: bỏ sớm.
		if a.z < -walk - HOUSE:
			continue
		var b := points[t + 1]
		var c := points[t + 2]
		var low := minf(a.y, minf(b.y, c.y)) - CURB
		var high := maxf(a.y, maxf(b.y, c.y)) - CURB
		if high < LOW or low > HIGH:
			continue
		var box := Rect2(a.x, a.z, 0, 0).expand(Vector2(b.x, b.z)).expand(Vector2(c.x, c.z))
		if box.end.y < -walk + 0.05 or box.position.y > 0.0 or maxf(box.size.x, box.size.y) > HOUSE or bins.any(func(r: Rect2) -> bool: return r.encloses(box)):
			continue
		_merge(boxes, box)
	for box: Rect2 in boxes:
		var middle := box.get_center()
		out.append(_post(place * frame * Vector3(middle.x, 0, middle.y), place.basis * frame.basis.x, box.size.x / 2, box.size.y / 2, 0.0))


## Gộp ô chữ nhật vào danh sách, gộp dây chuyền các ô chạm nhau.
static func _merge(boxes: Array[Rect2], box: Rect2) -> void:
	for there: Rect2 in boxes:
		if there.encloses(box):
			return
	var i := 0
	while i < boxes.size():
		if boxes[i].grow(JOINED).intersects(box, true):
			box = box.merge(boxes[i])
			boxes.remove_at(i)
			i = 0
		else:
			i += 1
	boxes.append(box)


static func _post(at: Vector3, ahead: Vector3, half_length: float, half_width: float, round: float) -> Array:
	return [snappedf(at.x, 0.01), snappedf(at.z, 0.01), snappedf(rad_to_deg(atan2(ahead.x, -ahead.z)), 0.1), snappedf(half_length, 0.01), snappedf(half_width, 0.01), snappedf(round, 0.01)]
