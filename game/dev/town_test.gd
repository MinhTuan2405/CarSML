extends "res://dev/test_steps.gd"
## Bảo vệ: V03-01 (góc phố mẫu); mục 15.
## Test góc phố mẫu, không cần card đồ họa và model: --drive-test town (dựng phố) và --drive-test town_drive (lái qua, đâm vào nhà).

const TownSample := preload("res://dev/town_sample.gd")
const TownDriver := preload("res://dev/town_driver.gd")
const Strip := preload("res://world/town/strip.gd")
const HousePlan := preload("res://world/town/house_plan.gd")
const Materials := preload("res://world/town/materials.gd")
const Layers := preload("res://world/layers.gd")

## Trần số mặt lưới của cả cảnh mẫu, tính cả thứ khuất hoặc ngoài tầm nhìn. Headless không đếm được lệnh vẽ thật, mà số lệnh vẽ
## tỉ lệ với số này: lúc đặt ngưỡng cảnh có khoảng 700 mặt lưới và góc ghế lái tốn khoảng 600 lệnh vẽ cả bóng đổ lẫn gương.
## Ai tách khối lưới, thêm vật liệu riêng cho từng nhà thì vượt ngay.
const MAX_SURFACES := 900
const LENGTH := 90.0


func _ready() -> void:
	if OS.get_cmdline_user_args().has("town"):
		_rows()
		await _scene()
	else:
		await _cross()
		await _hit_house()
	finish()


func _strip(seed_value: int) -> Node3D:
	var s := Strip.create(Vector3.ZERO, Vector3(0, 0, -LENGTH), Strip.RIGHT, seed_value, "trung_tam")
	s.plan()
	return s


## Tóm tắt toàn bộ lưới của một dãy thành một số.
func _print_of(s: Node3D) -> int:
	var parts := []
	for i in s._chunks.size():
		parts.append(hash(s.make_chunk(i).prints))
	return hash(parts)


func _styles(s: Node3D) -> Array:
	return s.houses.map(func(h: Dictionary) -> String: return HousePlan.style_of(h))


func _rows() -> void:
	Strip.warm_up()
	var a := _strip(7)
	var b := _strip(7)
	var c := _strip(8)
	check("same_seed_same_mesh", _print_of(a), _print_of(b))
	# Khúc dựng lại sau khi đã giải phóng, theo thứ tự nào cũng phải y như lần đầu.
	var last: int = a._chunks.size() - 1
	var first_time := hash(a.make_chunk(last).prints)
	a.make_chunk(0)
	check("rebuilt_chunk_is_the_same", hash(a.make_chunk(last).prints), first_time)
	check("other_seed_other_mesh", _print_of(a) != _print_of(c), true)
	check("other_seed_other_houses", _styles(a) != _styles(c), true)
	for s: Node3D in [a, b, c]:
		s.free()
	# Nhiều seed, cả ba khu: nhà sát nhau phải khác kiểu lẫn màu tường, trong tầm mắt không có hai nhà cùng kiểu.
	var twins := 0
	var same_wall := 0
	var repeats := 0
	var silent := 0
	var repeated_signs := 0
	var count := 0
	for zone: String in HousePlan.ZONES:
		for seed_value in 25:
			var s := Strip.create(Vector3.ZERO, Vector3(0, 0, -LENGTH), Strip.LEFT, seed_value, zone, {"corner_from": true, "corner_to": true})
			var styles := _styles(s)
			var boards := []
			for i in styles.size():
				count += 1
				var h: Dictionary = s.houses[i]
				if i > 0:
					twins += int(styles[i] == styles[i - 1])
					same_wall += int(h.wall == s.houses[i - 1].wall)
				repeats += int(styles.slice(maxi(0, i - 12), i).has(styles[i]))
				if h.shop != "":
					silent += int(str(h.sign.get("text", "")).strip_edges() == "")
					repeated_signs += int(boards.has(h.sign.text))
					boards.append(h.sign.text)
			s.free()
	print("[DRIVE] đã xem %d nhà" % count)
	_curve()
	check("adjacent_houses_same_style", twins, 0)
	check("adjacent_houses_same_wall", same_wall, 0)
	check("same_house_in_sight", repeats, 0)
	check("shops_without_sign_text", silent, 0)
	check("same_sign_twice_in_row", repeated_signs, 0)
	var blank := 0
	for kind: String in ["board", "blade", "street", "poster", "number"]:
		for sign: Dictionary in Materials.signs(kind):
			var r: Rect2 = sign.rect
			blank += int(str(sign.text).strip_edges() == "" or not r.has_area() or not Rect2(0, 0, 1, 1).encloses(r))
	check("blank_pictures", blank, 0)


## Dải cong: khung dọc dãy phải nằm trên đường gốc, nhà và cây ở phía ngoài đường, với cả hai bên.
func _curve() -> void:
	const RADIUS := 60.0
	var wrong := 0
	for side: int in [Strip.RIGHT, Strip.LEFT]:
		var points := PackedVector3Array()
		var edge := RADIUS - side * 5.0
		for i in 11:
			points.append(Vector3(RADIUS - cos(i * 0.1) * edge, 0, -sin(i * 0.1) * edge))
		var s := Strip.along(points, side, 3, "ven_do")
		s.plan()
		var center := Vector3(RADIUS, 0, 0)
		for h: Dictionary in s.houses:
			var at: Transform3D = s.frame(h.at + h.width / 2)
			var body := center.distance_to(at * Vector3(0, 0, -s._o.sidewalk - 5.0))
			# Bên phải của đường cua phải là phía tâm, bên trái là phía ngoài.
			wrong += int(absf(center.distance_to(at.origin) - edge) > 0.2 or (body - edge) * side > 0.0)
		wrong += int(s.houses.size() < 6 or s.poles.size() < 2)
		s.free()
	check("curve_misplaced_houses", wrong, 0)


func _scene() -> void:
	var town := TownSample.new()
	add_child(town)
	await frames(2)
	check("sample_opens", town.error, "")
	check("strips", town.strips.size(), 12)
	var surfaces := 0
	for n: GeometryInstance3D in town.find_children("*", "GeometryInstance3D", true, false):
		if town.car.is_ancestor_of(n):
			continue
		var mesh: Mesh = n.multimesh.mesh if n is MultiMeshInstance3D else (n.mesh if n is MeshInstance3D else null)
		surfaces += mesh.get_surface_count() if mesh else 0
	print("[DRIVE] %d mặt lưới, dựng %.1f giây" % [surfaces, town.build_seconds])
	check("surfaces_under_%d" % MAX_SURFACES, surfaces > 100 and surfaces < MAX_SURFACES, true)
	# Mỗi nhà phải chắn được xe: bắn tia ngang tầm cản trước từ giữa đường vào từng nhà.
	var open := 0
	var space := get_viewport().world_3d.direct_space_state
	for s: Node3D in town.strips:
		for h: Dictionary in s.houses:
			var at: Transform3D = s.global_transform * s.frame(h.at + h.width / 2)
			var from := at * Vector3(0, 6.9, -s._o.sidewalk + 0.5)
			var ray := PhysicsRayQueryParameters3D.create(from, from - at.basis.z * 3.0, Layers.SOLID)
			ray.from.y = 2.4
			ray.to.y = 2.4
			open += int(space.intersect_ray(ray).is_empty())
	check("houses_without_collision", open, 0)
	town.queue_free()
	await frames(2)


func _start(driver: Object, street := {}) -> Node3D:
	var town := TownSample.new()
	town.street = street
	add_child(town)
	check("sample_opens", town.error, "")
	town.car.driver = driver
	return town


## Lái từ nhánh nam qua ngã tư sang nhánh bắc.
func _cross() -> void:
	var town := _start(TownDriver.new(TownSample.LANE, 40.0))
	var lowest := INF
	var highest := -INF
	var widest := 0.0
	for i in 60 * 25:
		await frames(1)
		var p: Vector3 = town.car.position
		lowest = minf(lowest, p.y)
		highest = maxf(highest, p.y)
		widest = maxf(widest, absf(p.x - TownSample.LANE))
		if p.z < -50.0:
			break
	print("[DRIVE] tới z=%.1f, cao %.3f..%.3f, lệch làn %.2f m, %.0f km/h" % [town.car.position.z, lowest, highest, widest, town.car.state.speed_kmh])
	check("crossed_intersection", town.car.position.z < -50.0, true)
	check("stayed_on_road", lowest > -0.15 and highest < 0.15 and widest < 0.6, true)
	town.queue_free()
	await frames(2)


## Đánh lái sang phải, leo vỉa hè, tông vào dãy nhà: phải dừng ở mặt nhà, không xuyên qua, không rơi.
func _hit_house() -> void:
	var driver := TownDriver.new(TownSample.LANE, 35.0)
	driver.swerve_z = -28.0
	driver.swerve = 0.5
	# Bỏ cây, cột, xe máy để không gì đỡ giúp: chỉ còn nhà chặn xe.
	var town := _start(driver, {"trees": false, "poles": false, "bikes": false})
	var face := TownSample.MAIN + TownSample.MAIN_WALK
	var deepest := -INF
	var lowest := INF
	for i in 60 * 22:
		await frames(1)
		var car: Node3D = town.car
		lowest = minf(lowest, car.position.y)
		for corner: Vector3 in [Vector3(0.9, 0.6, -2.4), Vector3(-0.9, 0.6, -2.4), Vector3(0.9, 0.6, 2.4), Vector3(-0.9, 0.6, 2.4)]:
			deepest = maxf(deepest, (car.global_transform * corner).x)
	print("[DRIVE] góc xe vào sâu nhất x=%.2f, mặt nhà x=%.2f, dừng ở %s" % [deepest, face, town.car.position])
	check("reached_houses", deepest > face - 0.15, true)
	check("stopped_by_houses", deepest < face + 0.35 and lowest > -0.15, true)
	town.queue_free()
	await frames(2)
