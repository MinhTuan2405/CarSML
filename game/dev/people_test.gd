extends "res://dev/test_steps.gd"
## Bảo vệ: V04-02, V04-03: model người và xe máy đủ node, clip, ngân sách tam giác.
## Bảng data/people/models.json khớp file trong game/models: đủ node, vật liệu, clip, số tam giác trong ngân sách, chân không trượt,
## tay người lái ở đúng tay cầm. Chưa dựng model (clone mới) thì bỏ qua và nói rõ.
## Chạy: godot --headless --path game -- --people test

const People := preload("res://dev/people_kit.gd")

const PERSON_CLIPS := ["dung", "di_cham", "di_nhanh"]
const BIKE_NODES := ["Near", "Body", "Steer", "SteerBody", "WheelF", "WheelR", "Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R",
	"Far", "FarLamp_Low", "FarLamp_Tail", "FarLamp_Turn_L", "FarLamp_Turn_R"]
## Khi bàn chân đặt phẳng, cổ chân trôi trên mặt đất nhiều nhất chừng này, m. Đế giày cao thấp so với mặt đất nhiều nhất chừng này, m.
const SLIP := 0.012
const GROUND := 0.025
const STEPS := 60
## Từ cổ tay tới tâm tay cầm, m.
const HAND := 0.13


func _ready() -> void:
	var table := People.table()
	check("bang_doc_duoc", table.has_all(["pedestrians", "riders", "bikes", "limits", "shirts", "paints"]), true)
	if failures:
		finish()
		return
	check("du_6_nguoi_di_bo", table.pedestrians.size() >= 6, true)
	check("du_4_mau", [table.shirts.size(), table.paints.size()], [4, 4])
	var ids: Array = table.pedestrians.keys() + table.riders.keys() + table.bikes.keys()
	var built := ids.filter(func(id: String) -> bool: return ResourceLoader.exists(People.path_of(id)))
	if built.is_empty():
		print("[DRIVE] BỎ QUA phần kiểm file: chưa có model người và xe máy, dựng bằng tools/build_models.sh people")
		finish()
		return
	check("du_file", built.size(), ids.size())
	for id: String in built:
		var about: Dictionary = table.pedestrians.get(id, table.riders.get(id, table.bikes.get(id, {})))
		var node: Node3D = load(People.path_of(id)).instantiate()
		add_child(node)
		_budget(id, node, about, table.limits)
		if table.bikes.has(id):
			_bike(id, node, about)
		else:
			_person(id, node, about)
			if table.pedestrians.has(id):
				check(id + "_du_clip_di_bo", about.clips.has_all(PERSON_CLIPS), true)
				for clip: String in PERSON_CLIPS:
					_feet(id, node, clip, about.clips[clip])
		node.free()
	for bike: String in table.bikes:
		for rider: String in table.riders:
			if built.has(bike) and built.has(rider):
				_hands(bike, rider, table.bikes[bike])
	finish()


static func _triangles(node: Node3D) -> int:
	var sum := 0
	var all := node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		all.append(node)
	for m: MeshInstance3D in all:
		for i in m.mesh.get_surface_count():
			var a := m.mesh.surface_get_arrays(i)
			sum += (a[Mesh.ARRAY_INDEX].size() if a[Mesh.ARRAY_INDEX] else a[Mesh.ARRAY_VERTEX].size()) / 3
	return sum


func _budget(id: String, node: Node3D, about: Dictionary, limits: Dictionary) -> void:
	var names := {}
	for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			names[m.mesh.surface_get_material(i).resource_name] = true
	check(id + "_vat_lieu", names.has_all(about.materials) and names.size() == about.materials.size(), true)
	for level: String in limits:
		var count := _triangles(node.find_child(level, true, false))
		check("%s_%s_tam_giac_%d" % [id, level, count], count <= int(limits[level]) and absi(count - int(about.triangles[level])) <= 40, true)


func _person(id: String, node: Node3D, about: Dictionary) -> void:
	var player := People.player_of(node)
	var bones := People.skeleton_of(node)
	check(id + "_xuong", bones.get_bone_count(), int(about.bones))
	for clip: String in about.clips:
		var ok := player.has_animation(clip)
		if ok:
			var a := player.get_animation(clip)
			ok = absf(a.length - about.clips[clip].seconds) < 0.02 and (a.loop_mode == Animation.LOOP_LINEAR) == about.clips[clip].loop
		check("%s_clip_%s" % [id, clip], ok, true)


## Đặt dáng ở `time` rồi trả vị trí các đỉnh lưới xa trong trục của người.
static func _skinned(node: Node3D, bones: Skeleton3D) -> PackedVector3Array:
	var mesh: MeshInstance3D = node.find_child("Far", true, false)
	var pose: Array[Transform3D] = []
	for b in mesh.skin.get_bind_count():
		var bone := mesh.skin.get_bind_bone(b)
		if bone < 0:
			bone = bones.find_bone(mesh.skin.get_bind_name(b))
		pose.append(bones.global_transform * bones.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(b))
	var out := PackedVector3Array()
	for i in mesh.mesh.get_surface_count():
		var a := mesh.mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ids: Variant = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var per := weights.size() / verts.size()
		for v in verts.size():
			var at := Vector3.ZERO
			for k in per:
				var w := weights[v * per + k]
				if w > 0.0:
					at += pose[ids[v * per + k]] * verts[v] * w
			out.append(at)
	return out


## Người đi tới theo +Z với tốc độ của clip: lúc bàn chân đặt phẳng thì cổ chân đứng yên trên mặt đất, đế giày luôn ở sát mặt đất.
func _feet(id: String, node: Node3D, clip: String, about: Dictionary) -> void:
	var player := People.player_of(node)
	var bones := People.skeleton_of(node)
	var slip := 0.0
	var planted := 0
	for side: String in ["l", "r"]:
		var foot := bones.find_bone("foot_" + side)
		var spots := PackedVector3Array()
		for i in STEPS * 2:
			var t := float(about.seconds) * i / STEPS
			player.play(clip)
			player.seek(fposmod(t, about.seconds), true)
			spots.append(bones.global_transform * bones.get_bone_global_pose(foot).origin + Vector3(0, 0, about.speed * t))
		var low := INF
		for p in spots:
			low = minf(low, p.y)
		# Bàn chân đặt phẳng là khi cổ chân ở thấp nhất, liền ít nhất vài mẫu.
		var from := -1
		for i in spots.size():
			if spots[i].y > low + 0.004:
				from = -1
				continue
			if from < 0:
				from = i
			planted += 1
			slip = maxf(slip, Vector2(spots[i].x - spots[from].x, spots[i].z - spots[from].z).length())
	check("%s_%s_chan_khong_truot_%.1f_mm" % [id, clip, slip * 1000], slip < SLIP and planted > STEPS * 0.4, true)
	var worst := 0.0
	for i in 8:
		player.play(clip)
		player.seek(about.seconds * i / 8.0, true)
		var floor_y := INF
		for p in _skinned(node, bones):
			floor_y = minf(floor_y, p.y)
		worst = maxf(worst, absf(floor_y))
	check("%s_%s_de_giay_sat_dat_%.0f_mm" % [id, clip, worst * 1000], worst < GROUND, true)


func _bike(id: String, node: Node3D, about: Dictionary) -> void:
	var missing := BIKE_NODES.filter(func(n: String) -> bool: return node.find_child(n, true, false) == null)
	check(id + "_du_node", missing, [])
	if missing:
		return
	for wheel: String in ["WheelF", "WheelR"]:
		var m: MeshInstance3D = node.find_child(wheel, true, false)
		# Gốc của bánh ở đúng tâm trục nên quay không đảo.
		var box := m.mesh.get_aabb()
		check("%s_%s_tam_truc" % [id, wheel], absf(box.get_center().y) < 0.005 and absf(m.global_position.y - about.wheel_radius) < 0.005, true)
	var whole := AABB()
	for m: MeshInstance3D in node.find_child("Near", true, false).find_children("*", "MeshInstance3D", true, false):
		var box := m.global_transform * m.mesh.get_aabb()
		whole = box if whole.size == Vector3.ZERO else whole.merge(box)
	var size := Vector3(about.size[0], about.size[1], about.size[2])
	check("%s_kich_thuoc_%s" % [id, whole.size.snapped(Vector3.ONE * 0.01)], (whole.size - size).abs().x < 0.06 and (whole.size - size).abs().z < 0.06 and absf(whole.position.y) < 0.02, true)
	# Lái trái (góc dương) thì bánh trước hướng sang +X, bên trái của người lái.
	People.steer(node, 25.0)
	var ahead: Vector3 = (node.find_child("WheelF", true, false) as Node3D).global_basis.z
	check(id + "_lai_trai", ahead.x > 0.3, true)


## Cổ tay cách tâm tay cầm không quá một bàn tay, ở mọi góc lái.
func _hands(bike: String, rider: String, about: Dictionary) -> void:
	for angle: float in [-30.0, 0.0, 30.0]:
		var node := People.ridden(bike, rider, "", angle)
		add_child(node)
		var steer: Node3D = node.find_child("Steer", true, false)
		var bones := People.skeleton_of(node)
		var far := 0.0
		for side: float in [1.0, -1.0]:
			var grip := Vector3(about.grip[0] * side, about.grip[1], about.grip[2])
			var local: Vector3 = (Transform3D(steer.get_meta(&"rest"), steer.position)).affine_inverse() * grip
			var hand := bones.global_transform * bones.get_bone_global_pose(bones.find_bone("hand_l" if side > 0 else "hand_r")).origin
			far = maxf(far, hand.distance_to(steer.global_transform * local))
		check("%s_%s_tay_cam_%d_do_%.0f_mm" % [bike, rider, angle, far * 1000], far < HAND, true)
		node.free()
