extends Node
## Người đi bộ và xe máy có người lái trên phố mẫu. Cách gọi (chế độ --people trong boot.gd):
##   --people test       kiểm bảng mô tả với file model, headless được (people_test.gd)
##   --people <thư mục>  chụp ảnh, cần GPU và game/models; tools/shoot.sh people gọi. PEOPLE_VIEWS=ten1,ten2 để chỉ chụp vài ảnh

const TownSample := preload("res://dev/town_sample.gd")
const People := preload("res://dev/people_kit.gd")
const PeopleTest := preload("res://dev/people_test.gd")
const Layers := preload("res://world/layers.gd")

const EYE := Vector3(-0.383, 1.095, 0.03)
const WARMUP := 30
const CAST := ["nguoi_nam_tre", "nguoi_nu_tre", "nguoi_ong", "nguoi_ba", "nguoi_hoc_sinh", "nguoi_co"]
## Chỗ đứng trên vỉa hè phố chính, và chỗ xe máy trên mặt đường.
const WALK_X := 7.3
const WALK_Z := 27.0
const ROAD := Vector3(3.6, 0, 27.0)

var _dir: String
var _town: TownSample
var _camera: Camera3D
var _table := People.table()
var _stage: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_dir = args[args.find("--people") + 1]
	if _dir == "test":
		add_child(PeopleTest.new())
		return
	_shoot_all()


func _shoot_all() -> void:
	_town = TownSample.new()
	_camera = Camera3D.new()
	add_child(_town)
	if _town.error != "":
		get_tree().quit(1)
		return
	_town.hud.visible = false
	_town.car.driver = null
	_town.car.reset(_town.stop_transform())
	_town.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	add_child(_camera)
	_camera.near = 0.03
	_camera.far = 2500
	_camera.cull_mask = _town.camera.cull_mask
	_camera.current = true
	await get_tree().physics_frame
	await get_tree().physics_frame
	var y := _ground(Vector3(WALK_X, 0, WALK_Z))
	var spot := Vector3(WALK_X, y, WALK_Z)
	var only := OS.get_environment("PEOPLE_VIEWS").split(",", false)
	# Mỗi mục: [tên ảnh, việc dựng cảnh, chỗ máy ảnh, điểm nhìn, góc mở].
	var shots: Array[Array] = [
		["day_nguoi", _row.bind(spot, false), spot + Vector3(-5.2, 1.35, 0), spot + Vector3(0, 0.85, 0), 46.0],
		["gan_xa_nguoi", _near_far.bind(spot), spot + Vector3(-3.9, 1.3, 0), spot + Vector3(0, 0.85, 0), 44.0],
		["xe_ngang", _bikes_side.bind(ROAD), ROAD + Vector3(-4.6, 1.2, 0.0), ROAD + Vector3(0, 0.72, 0), 42.0],
		["xe_cho_hai", _pillion.bind(ROAD), ROAD + Vector3(-3.0, 1.45, -3.2), ROAD + Vector3(0, 0.8, 0.1), 42.0],
		["xe_can_canh", _close_bike.bind(ROAD), ROAD + Vector3(-1.5, 1.35, -1.75), ROAD + Vector3(0, 0.85, -0.1), 46.0],
		["xe_mau", _colors.bind(ROAD), ROAD + Vector3(-6.4, 1.9, 0.0), ROAD + Vector3(0, 0.7, 0), 50.0],
		["xe_den_sang", _lamps.bind(ROAD), ROAD + Vector3(-2.4, 1.3, 3.4), ROAD + Vector3(0, 0.75, 0), 40.0],
		["gan_xa_xe", _near_far_bike.bind(ROAD), ROAD + Vector3(-4.6, 1.3, 0.0), ROAD + Vector3(0, 0.75, 0), 42.0],
	]
	for id: String in ["nguoi_nu_tre", "nguoi_ong"]:
		var tall: float = _table.pedestrians[id].height
		shots.append([id + "_toan_than", _one.bind(id, spot), spot + Vector3(-2.7, 1.2, 0.9), spot + Vector3(0, tall * 0.5, 0), 40.0])
	for id: String in CAST + ["lai_nam", "lai_nu"]:
		var clip := "dung" if id in CAST else "lai_xe_so"
		var head := _head_of(id, clip)
		# Người lái: máy ảnh thấp hơn mắt để vành mũ không che.
		shots.append([id + "_mat", _face.bind(id, clip, spot), spot + head + Vector3(-0.72, 0.06 if id in CAST else -0.1, 0.24), spot + head + Vector3(0, 0.05, 0), 30.0])
	for i in 4:
		shots.append(["buoc_%d" % (i + 1), _step.bind(spot, i / 4.0), spot + Vector3(-3.0, 0.9, 0), spot + Vector3(0, 0.82, 0), 38.0])
	for far: float in [5.0, 30.0]:
		shots.append(["ghe_lai_%d_m" % far, _ahead.bind(far), null, Vector3(-0.6, -0.9, -12), 58.0])
	for s in shots:
		if only.is_empty() or s[0] in only:
			await _shoot(s)
	get_tree().quit()


func _ground(at: Vector3) -> float:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.DOWN, Layers.SOLID)
	var hit := get_viewport().world_3d.direct_space_state.intersect_ray(ray)
	return hit.position.y if hit else 0.0


func _shoot(s: Array) -> void:
	_stage = Node3D.new()
	add_child(_stage)
	(s[1] as Callable).call()
	var inside: bool = s[2] == null
	_town.car.set_seen_from_inside(inside)
	_town.car.visible = inside
	_camera.fov = s[4]
	if inside:
		var at: Transform3D = _town.car.global_transform
		_camera.position = at * EYE
		_camera.look_at(at * (EYE + s[3]))
	else:
		_camera.position = s[2]
		_camera.look_at(s[3])
	for i in WARMUP:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, s[0]])
	print("@@ảnh %s: %d lệnh vẽ" % [s[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	_stage.free()


## Đặt vào cảnh; `turn` độ: 0 là mặt hướng +Z, -90 là quay mặt về máy ảnh ở phía lòng đường.
func _put(node: Node3D, at: Vector3, turn: float) -> Node3D:
	_stage.add_child(node)
	node.position = at
	node.rotation_degrees.y = turn
	return node


func _row(at: Vector3, far: bool) -> void:
	for i in CAST.size():
		_put(People.person(CAST[i], "dung", i * 0.9, far), at + Vector3(0, 0, (i - 2.5) * 0.85), -90 + [8, -12, 15, -6, 10, -14][i])


func _one(id: String, at: Vector3) -> void:
	_put(People.person(id, "dung", 0.0), at, -90)


## Khớp đầu của người đang quay mặt ra lòng đường, so với chỗ đứng.
func _head_of(id: String, clip: String) -> Vector3:
	var node := People.person(id, clip, 0.0 if clip == "dung" else 0.5)
	add_child(node)
	var bones := People.skeleton_of(node)
	var at := bones.global_transform * bones.get_bone_global_pose(bones.find_bone("head")).origin
	node.free()
	return at.rotated(Vector3.UP, -PI / 2)


func _face(id: String, clip: String, at: Vector3) -> void:
	var node := _put(People.person(id, clip, 0.0 if clip == "dung" else 0.5), at, -90)
	People.show_mask(node, false)


func _step(at: Vector3, phase: float) -> void:
	for k in 2:
		var id: String = ["nguoi_nam_tre", "nguoi_co"][k]
		var clip: Dictionary = _table.pedestrians[id].clips.di_nhanh
		# Đi theo -Z: chỗ đứng dời đúng bằng tốc độ nhân thời gian, để thấy chân trụ nằm yên trên cùng một viên gạch.
		_put(People.person(id, "di_nhanh", clip.seconds * phase), at + Vector3(k * 0.2, 0, 0.9 - k * 1.5 - clip.speed * clip.seconds * (phase - 0.375)), 180)


func _near_far(at: Vector3) -> void:
	for k in 2:
		for far: bool in [false, true]:
			_put(People.person(["nguoi_ba", "nguoi_hoc_sinh"][k], "dung", 0.0, far), at + Vector3(0, 0, (k * 2 + int(far) - 1.5) * 0.95), -90)


func _bikes_side(at: Vector3) -> void:
	_put(People.ridden("xe_so", "lai_nam"), at + Vector3(0, 0, -1.15), 180)
	_put(People.ridden("xe_ga", "lai_nu"), at + Vector3(0, 0, 1.15), 180)


func _pillion(at: Vector3) -> void:
	_put(People.ridden("xe_so", "lai_nam", "lai_nu", 0.0, false, true), at + Vector3(0.7, 0, 0.3), 180)
	_put(People.ridden("xe_ga", "lai_nu", "lai_nam", 20.0), at + Vector3(-0.7, 0, 0.3), 180)


func _close_bike(at: Vector3) -> void:
	_put(People.ridden("xe_ga", "lai_nu", "", -15.0), at, 180)


func _colors(at: Vector3) -> void:
	for i in 4:
		var bike := People.ridden(["xe_so", "xe_ga"][i % 2], ["lai_nam", "lai_nu"][i / 2])
		People.tint(bike, "Paint", Color(_table.paints.values()[i]))
		People.tint(bike, "Shirt", Color(_table.shirts.values()[i]))
		_put(bike, at + Vector3(i % 2 * 0.3, 0, (i - 1.5) * 1.5), 230)


func _lamps(at: Vector3) -> void:
	for k in 2:
		var bike := People.ridden(["xe_so", "xe_ga"][k], "lai_nam")
		for lamp: Array in [["Lamp_Low", Color(1, 0.96, 0.88), 9.0], ["Lamp_Tail", Color(1, 0.03, 0.015), 5.0], ["Lamp_Turn_L", Color(1, 0.46, 0.03), 7.0]]:
			var m: MeshInstance3D = bike.find_child(lamp[0], true, false)
			var lit: StandardMaterial3D = m.mesh.surface_get_material(0).duplicate()
			lit.emission_enabled = true
			lit.emission = lamp[1]
			lit.emission_energy_multiplier = lamp[2]
			m.set_surface_override_material(0, lit)
		_put(bike, at + Vector3(k * 1.3 - 0.6, 0, 0), 180 if k == 0 else 20)


func _near_far_bike(at: Vector3) -> void:
	for far: bool in [false, true]:
		_put(People.ridden("xe_so", "lai_nam", "", 0.0, far), at + Vector3(0, 0, -1.15 + 2.3 * int(far)), 180)


## Trước xe người chơi, cách mắt người lái `far` mét, đi cùng chiều; thêm hai người đi bộ trên vỉa hè cùng tầm đó.
func _ahead(far: float) -> void:
	var eye: Vector3 = _town.car.global_transform * EYE
	var z := eye.z - far - 0.9
	_put(People.ridden("xe_so", "lai_nam", "lai_nu", 0.0, far > 20), Vector3(eye.x - 1.4, 0, z), 180)
	_put(People.ridden("xe_ga", "lai_nu", "", 0.0, far > 20), Vector3(eye.x + 1.0, 0, z), 180)
	if far > 20:
		for k in 2:
			_put(People.person(["nguoi_ba", "nguoi_hoc_sinh"][k], "di_cham", 0.3 * k, true), Vector3(eye.x + 5.4, _ground(Vector3(eye.x + 5.4, 0, z - k)), z - k * 1.6), 0)
