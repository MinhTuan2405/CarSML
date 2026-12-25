extends "res://dev/test_steps.gd"
## Bảo vệ: V04-07 "đâm xe vào từng loại cột và cây đều dừng lại".
## Đâm xe vào từng loại cột và cây ven đường ở khoảng 30 km/h, chính diện và lệch 0,6 m: phải chạm, không xuyên, không văng lên.
## --drive-test poles     Tuyến đang chơi: cột đèn tín hiệu, cột nhắc lại, biển tròn, biển chỉ hướng, giá long môn, cột đèn cao tốc, cây ven cao tốc,
##                        cây phố, cột điện, thùng rác, cột biển tên phố.
## --drive-test poles_ct  Cao tốc mẫu: giá long môn kiểu cũ của roadside.gd và cột đèn. Ngoài hộ lan ở đó không có mặt đất nên xe không tới được
##                        biển kiểu cũ và cây; hình của chúng do `chase_blocks` kiểm.
## Cột lấy từ chính các thân va chạm trong cảnh, mỗi loại tự tìm một cột có đường chạy tới trống và phẳng. Hộ lan được bỏ đi, vì trong game nó chặn
## xe trước nhiều cột. Mỗi cú đâm một xe, chạy cùng lúc; các xe không đụng nhau vì CarSim chỉ va với vật trong thế giới vật lý.

const Main := preload("res://main.tscn")
const PlayerCar := preload("res://player/player_car.gd")
const Library := preload("res://world/signs/library.gd")
const Trees := preload("res://world/town/trees.gd")
const Poles := preload("res://world/town/poles.gd")
const Props := preload("res://world/town/props.gd")
const Junction := preload("res://world/town/junction.gd")
const Roadside := preload("res://world/roadside.gd")

const KINDS := {
	"poles": ["den_tin_hieu", "den_nhac_lai", "bien_tron", "bien_chi_huong", "gia_long_mon", "den_cao_toc", "cay_cao_toc", "cay_pho", "cot_dien", "thung_rac", "bien_ten_pho"],
	"poles_ct": ["gia_long_mon_cu", "den_cao_toc"],
}
const KMH := 30.0
## Thử quãng chạy dài trước; lề phố chật thì lấy quãng ngắn, vừa đủ tăng tốc.
const RUN_UPS: Array[float] = [20.0, 15.0, 12.0]
const HALF := Vector3(1.879 / 2, 0, 4.963 / 2)
const OFFSETS: Array[float] = [0.0, 0.6]
## Đủ để tăng tốc hết quãng chạy rồi còn giữ ga đẩy vào cột vài giây.
const SECONDS := 10.0
## Cột lấn vào hộp thân xe nhiều nhất chừng này, m.
const MAX_OVERLAP := 0.05
## Mũi xe cách cột dưới mức này mà mất tốc độ đột ngột thì là đã chạm cột, m. Một khung hình ở 30 km/h đi 0,14 m.
const TOUCH := 0.2
## Gốc xe cao hơn chỗ xuất phát nhiều nhất chừng này: đủ cho bó vỉa và mặt đường nghiêng.
const MAX_RISE := 0.45


## Giữ thẳng hướng, đủ tốc độ thì giữ ga nhỏ; sau khi chạm vẫn đạp ga.
class Rammer:
	extends RefCounted
	var heading := Vector3.FORWARD

	func drive(car: Node3D, _delta: float) -> Dictionary:
		var v: float = car.state.speed_kmh
		var off := (-car.global_basis.z).signed_angle_to(heading, Vector3.UP)
		if car.state.selector != "D":
			return {"throttle": 0.0, "brake": 1.0, "steer": 0.0, "handbrake": 0.0, "gear": "D"}
		return {"throttle": clampf((KMH + 1.0 - v) * 0.25, 0.0, 1.0), "brake": 0.0, "steer": clampf(-off * 2.0, -0.3, 0.3), "handbrake": 0.0, "gear": ""}


var _main: Node3D
var _space: PhysicsDirectSpaceState3D
var _hits: Array[Dictionary] = []


func _ready() -> void:
	var mode: String = OS.get_cmdline_user_args()[-1]
	_main = Main.instantiate()
	_main.road = "cao_toc_mau" if mode == "poles_ct" else "ha_noi_hai_phong_01"
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.traffic.free()
	_main.set_process(false)
	_main.stream.load_everything()
	for n: Node in _main.find_children("Barriers*", "StaticBody3D", true, false):
		n.collision_layer = 0
	await get_tree().physics_frame
	await get_tree().physics_frame
	_space = get_viewport().find_world_3d().direct_space_state
	var found := _find()
	for kind: String in KINDS[mode]:
		_aim(kind, found.get(kind, []))
	for i in roundi(SECONDS * 60):
		await frames(1)
		for h in _hits:
			_watch(h)
	_report()
	_main.queue_free()
	await frames(30)
	finish()


## Mọi cột trong cảnh theo loại: [chân cột (đáy hình), nửa bề dày, thân].
func _find() -> Dictionary:
	var out := {}
	var slots := {}
	for p: Dictionary in _main.signs.plates:
		slots[String(p.slot).validate_node_name()] = p
	for body: StaticBody3D in _main.find_children("*", "StaticBody3D", true, false):
		if not body.collision_layer & SOLID:
			continue
		for id: int in body.get_shape_owners():
			var shape := body.shape_owner_get_shape(id, 0)
			var kind := _kind_of(body, shape, slots)
			if kind == "":
				continue
			var tall: float = shape.height if shape is CylinderShape3D else shape.size.y
			var half: float = shape.radius if shape is CylinderShape3D else maxf(shape.size.x, shape.size.z) / 2
			out.get_or_add(kind, []).append([body.global_transform * body.shape_owner_get_transform(id) * (Vector3.DOWN * tall / 2), half, body])
	return out


func _kind_of(body: Node, shape: Shape3D, slots: Dictionary) -> String:
	var where := String(body.get_path())
	var piece := String(body.get_parent().name)
	if shape is BoxShape3D:
		if shape.size.is_equal_approx(Props.BIN):
			return "thung_rac"
		if shape.size.y < 3.0:
			return ""
		if "/Signs/" in where:
			return "gia_long_mon"
		return "gia_long_mon_cu" if piece.begins_with("Gantry") else ""
	if not shape is CylinderShape3D:
		return ""
	if "/Signals/" in where:
		return "den_tin_hieu" if shape.height > 5.0 else "den_nhac_lai"
	if "/Signs/" in where:
		var code: String = slots[piece].code if slots.has(piece) else ""
		return "bien_chi_huong" if code.begins_with("I.414") else ("bien_tron" if code == "P.127" else "")
	if piece.begins_with("Lamps"):
		return "den_cao_toc"
	if piece.begins_with("Trees"):
		return "cay_cao_toc"
	if is_equal_approx(shape.radius, Junction.NAME_POST):
		return "bien_ten_pho"
	if is_equal_approx(shape.radius, Poles.FOOT):
		return "cot_dien"
	return "cay_pho" if shape.radius >= Trees.TRUNK_RADIUS and shape.radius < 0.4 else ""


## Tìm cột đầu tiên có đường chạy tới, rồi cho hai xe đâm vào.
func _aim(kind: String, places: Array) -> void:
	for n in places.size() * RUN_UPS.size():
		var p: Array = places[n % places.size()]
		for turn in 24:
			var heading := Vector3.FORWARD.rotated(Vector3.UP, TAU * turn / 24)
			var starts := []
			for offset: float in OFFSETS:
				starts.append(_run_up(p, heading, offset, RUN_UPS[n / places.size()]))
				if starts[-1] == null:
					break
			if starts.has(null):
				continue
			for i in starts.size():
				var car := PlayerCar.new()
				_main.add_child(car)
				check("%s_car" % kind, car.setup(starts[i], false), "")
				car.driver = Rammer.new()
				car.driver.heading = heading
				_hits.append({"name": "%s_%s" % [kind, "lech" if OFFSETS[i] else "giua"], "car": car, "at": p[0], "half": p[1], "heading": heading, "from": starts[i].origin.y,
					"speed": 0.0, "hit": 0.0, "deep": 0.0, "rise": 0.0, "top_after": 0.0, "beyond": -INF})
			return
	print("[DRIVE] %s: có %d cột trong cảnh, không cột nào có đường chạy tới" % [kind, places.size()])
	check(kind + "_has_a_target", false, true)


## Chỗ xuất phát của xe, hoặc null khi đường tới cột bị chắn hay mấp mô.
func _run_up(p: Array, heading: Vector3, offset: float, run_up: float) -> Variant:
	var side := heading.cross(Vector3.UP)
	var pole: Vector3 = p[0]
	var start: float = -run_up - HALF.z
	var ground := []
	var z := start - HALF.z
	while z < -p[1] - 0.1:
		for x: float in [-0.8, 0.8]:
			var q := pole + heading * z + side * (x + offset)
			var ray := PhysicsRayQueryParameters3D.create(q + Vector3.UP * 1.3, q + Vector3.DOWN * 1.5, SOLID)
			var hit := _space.intersect_ray(ray)
			if hit.is_empty():
				return null
			ground.append(hit.position.y)
			if absf(ground[-1] - ground[maxi(0, ground.size() - 3)]) > 0.17:
				return null
		z += 0.5
	if ground.max() - ground.min() > 0.4:
		return null
	# Hộp cỡ thân xe quét cả quãng chạy tới, dừng ngay trước cột.
	var reach: float = run_up + HALF.z * 2 - p[1] - 0.1
	var box := BoxShape3D.new()
	box.size = Vector3(HALF.x * 2 + 0.3, 1.0, reach)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = SOLID
	var middle: Vector3 = pole + heading * (-p[1] - 0.1 - reach / 2) + side * offset
	query.transform = Transform3D(Basis.looking_at(heading), Vector3(middle.x, ground.max() + 0.75, middle.z))
	if not _space.intersect_shape(query, 1).is_empty():
		return null
	var at := pole + heading * start + side * offset
	return Transform3D(Basis.looking_at(heading), Vector3(at.x, ground[4], at.z))


func _watch(h: Dictionary) -> void:
	var car: Node3D = h.car
	var v: float = car.state.speed_kmh
	var pole: Vector3 = car.global_transform.affine_inverse() * (h.at + Vector3.UP * (car.position.y - h.at.y))
	# Mép gần nhất của cột nằm trong hộp thân xe sâu bao nhiêu.
	var deep: float = minf(HALF.x - absf(pole.x), HALF.z - absf(pole.z)) + h.half
	# Chạm rồi bật ra nằm gọn trong một nhịp, nên tốc độ lúc chạm là tốc độ của khung hình trước đó.
	if h.hit == 0.0 and deep > -TOUCH and v < h.speed - 5.0:
		h.hit = h.speed
	h.deep = maxf(h.deep, deep)
	h.rise = maxf(h.rise, absf(car.position.y - h.from))
	if h.hit > 0.0:
		h.top_after = maxf(h.top_after, absf(v))
		h.beyond = maxf(h.beyond, (car.position - h.at).dot(h.heading))
	h.speed = v


func _report() -> void:
	for h in _hits:
		print("[DRIVE] %-22s chạm ở %4.1f km/h, lấn %4.1f cm, sau đó nhanh nhất %4.1f km/h, cao lệch %.2f m, tâm xe tới %+5.1f m so với cột, còn %.1f km/h" % [
			h.name, h.hit, maxf(0.0, h.deep) * 100, h.top_after, h.rise, h.beyond, h.car.state.speed_kmh])
		check(h.name + "_is_hit_at_speed", h.hit > KMH - 6.0 and h.hit < KMH + 5.0, true)
		check(h.name + "_stays_outside", h.deep < MAX_OVERLAP, true)
		check(h.name + "_is_not_thrown", h.rise < MAX_RISE and h.top_after < KMH + 8.0, true)
		if h.name.ends_with("_giua"):
			# Đâm chính diện thì phải bị chặn hẳn, không lách qua được.
			check(h.name + "_is_stopped", h.beyond < 0.0, true)
