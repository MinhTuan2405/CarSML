extends Node3D
## Xe người chơi: chạy `CarSim`, đặt xe theo mô phỏng, quay bánh và vô lăng. Gốc node ở mặt đường dưới giữa thân xe
## khi xe đứng yên, nhún và nghiêng theo thân xe; đầu xe hướng -Z. Đây là nơi duy nhất gọi `CarSim.advance`.
##
## `driver` là đối tượng có `drive(car, delta) -> Dictionary` trả {throttle, brake, steer, handbrake, gear}; gear rỗng là
## không đổi số, các giá trị khác xem `CarSim.request_gear`. Có thể thêm `clutch` (0..1), `start` (nhấn nút khởi động), `presses` (tên công tắc
## vừa bấm, xem lights.gd), `flash`, `horn`. Bàn phím, tài xế máy và kịch bản đo đều cắm vào đây.

const Layers := preload("res://world/layers.gd")
const Dashboard := preload("res://player/dashboard.gd")
const GearboxSetup := preload("res://player/gearbox_setup.gd")
const CarAudioScript := preload("res://audio/car_audio.gd")

const Lights := preload("res://player/lights.gd")
const Wipers := preload("res://player/wipers.gd")
const ControlAudio := preload("res://audio/control_audio.gd")
const GearboxAudioScript := preload("res://audio/gearbox_audio.gd")
const Shifter := preload("res://player/shifter.gd")

const VEHICLE := "sedan_d"
const MODEL := "res://models/player_sedan.glb"
const MODEL_LOD := "res://models/player_sedan_lod.glb"
const WHEELS := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
## Bánh vẽ đi lên trong hốc nhiều nhất chừng này, m; nén quá mức đó (cú rơi mạnh) thì lốp xẹp chứ không xuyên hốc.
const WHEEL_ROOM := 0.1

## File thông số đang dùng trong data/vehicles/.
var vehicle := VEHICLE
var driver: Object
## Trạng thái mới nhất của CarSim, xem `get_state` trong crates/godot/src/car_sim.rs. Đồng hồ, âm thanh đọc ở đây.
var state: Dictionary
## Rỗng khi clone chưa dựng model; khi đó xe vẫn chạy, chỉ không có hình.
var model: Node3D
var shadow_model: Node3D
var mirror_model: Node3D
## Đồng hồ và tiếng xe: chỉ xe người chơi có, xe tạo với `with_model = false` thì cả hai là null.
var dashboard: Dashboard
var audio: CarAudioScript
## Đèn, xi nhan, còi, gạt mưa; cũng chỉ xe người chơi có. `wipers` là null khi chưa có model.
var lights: Lights
var wipers: Wipers
var control_audio: ControlAudio
## Tiếng cần số và cần số trong cabin; cũng chỉ xe người chơi có.
var gearbox_audio: GearboxAudioScript
var shifter: Shifter

var _sim: Object
var _moving_parts: Array[Dictionary] = []


## Trả chuỗi rỗng khi được, không thì trả nội dung lỗi.
func setup(start: Transform3D, with_model := true) -> String:
	if not ClassDB.class_exists("CarSim"):
		return "thiếu thư viện lõi CarSim, chạy scripts/test.sh trước"
	_sim = ClassDB.instantiate("CarSim")
	if with_model:
		vehicle = GearboxSetup.vehicle()
		add_child(GearboxSetup.new(self))
	var error: String = _sim.call("load_vehicle", vehicle)
	if error != "":
		return error
	_sim.call("set_world", get_world_3d().direct_space_state, Layers.SOLID, [] as Array[RID])
	# Độ bám mặt đường nằm trong dữ liệu tuyến (khóa "grip" của data/roads/*.json), không ghi là nhựa khô.
	var road: Variant = get_parent().get("path")
	if road:
		_sim.call("set_road_grip", float(road.data.get("grip", 1.0)))
	if with_model:
		_load_models()
		dashboard = Dashboard.new()
		add_child(dashboard)
		dashboard.setup(model)
		audio = CarAudioScript.new()
		add_child(audio)
		lights = Lights.new()
		add_child(lights)
		lights.setup(model)
		if model:
			wipers = Wipers.new(model)
		control_audio = ControlAudio.new()
		add_child(control_audio)
		gearbox_audio = GearboxAudioScript.new()
		add_child(gearbox_audio)
		shifter = Shifter.new(model)
	reset(start)
	return ""


## Camera ở trong xe thì tắt phần vỏ và bánh không thấy được từ ghế lái. Bóng và hình trong gương không đổi.
func set_seen_from_inside(inside: bool) -> void:
	if model:
		for part: String in ["Outside"] + WHEELS:
			var node: Node3D = model.find_child(part, true, false)
			if node:
				node.visible = not inside


func reset(start: Transform3D) -> void:
	_sim.call("reset", start)
	_sync()
	if shifter:
		shifter.snap(state)
		gearbox_audio.snap(state)


## Ghi trạng thái xe và đèn vào `trip` (lớp Rust CarSmlTrip); system/trip_save.gd gọi. Trả nội dung lỗi, rỗng là được.
func save_trip(trip: Object, about: Dictionary, wait: bool) -> String:
	return trip.call("save", _sim, lights._core, about, wait)


## Đưa xe về đúng lúc lưu: vị trí, vận tốc, máy, số, đèn. Lỗi thì xe giữ nguyên.
func restore_trip(trip: Object) -> String:
	var error: String = trip.call("restore", _sim, lights._core)
	if error == "":
		_sync()
		shifter.snap(state)
		gearbox_audio.snap(state)
		lights.advance(0.0, state, {"handbrake": 1.0 if state.parking_brake else 0.0})
		dashboard.show_lights(lights.state)
	return error


## Đổi sang file thông số khác của cùng chiếc xe: xe đứng lại tại chỗ, đầy bình. Trả nội dung lỗi, rỗng là được.
func use_vehicle(id: String) -> String:
	if id == vehicle:
		return ""
	var error: String = _sim.call("load_vehicle", id)
	if error == "":
		vehicle = id
		reset(transform)
	return error


## Xem `CarSim.set_aids`.
func set_aids(aids: Dictionary) -> void:
	_sim.call("set_aids", aids)


func _process(delta: float) -> void:
	if _sim == null:
		return
	var throttle := 0.0
	var brake := 0.0
	var c := {}
	if driver:
		c = driver.call("drive", self, delta)
		throttle = c.throttle
		brake = c.brake
		_sim.call("set_clutch", c.get("clutch", 0.0))
		_sim.call("set_input", c.throttle, c.brake, c.steer, c.handbrake)
		if c.gear != "":
			_sim.call("request_gear", c.gear)
		if c.get("start", false):
			_sim.call("press_start")
	_sim.call("advance", delta)
	_sync()
	if audio:
		# Máy nổ sẵn lúc đặt xe xuống thì không có tiếng đề.
		audio.set_engine_running(state.engine in ["cranking", "running"], state.engine == "cranking")
		audio.update(state, throttle, brake, delta)
		gearbox_audio.update(state, delta)
		shifter.follow(state, delta)
	if lights:
		# Phanh đỗ điện tử của xe số sàn cũng sáng đèn báo phanh tay.
		lights.advance(delta, state, c.merged({"handbrake": 1.0}, true) if state.parking_brake else c)
		dashboard.show_lights(lights.state)
		control_audio.update(lights.state, delta)
		if wipers:
			wipers.show_at(lights.state.wiper)


func _sync() -> void:
	transform = _sim.call("get_transform")
	state = _sim.call("get_state")
	if dashboard:
		dashboard.show_state(state)
	for part in _moving_parts:
		var node: Node3D = part.node
		var turn: Basis
		if part.wheel < 0:
			# Trục Z của node vô lăng trùng trục lái và hướng về người lái.
			turn = part.rest * Basis(Vector3.BACK, state.steering_wheel)
		else:
			# Model quay mặt về +Z nên bánh lăn tới là quay dương quanh X.
			turn = Basis(Vector3.UP, state.wheel_steer[part.wheel]) * Basis(Vector3.RIGHT, state.wheel_angle[part.wheel]) * part.rest
			# Bánh lên xuống trong hốc theo độ nén treo; thân xe nhún, chúi, nghiêng đã nằm trong get_transform.
			node.position.y = part.height + minf(state.wheel_travel[part.wheel], WHEEL_ROOM)
		node.basis = turn


func _load_models() -> void:
	if not ResourceLoader.exists(MODEL):
		push_warning("Chưa có model xe, chạy tools/build_models.sh để có hình")
		return
	model = _add_model(MODEL, Layers.PLAYER_FULL, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_paint()
	if not ResourceLoader.exists(MODEL_LOD):
		push_warning("Thiếu player_sedan_lod.glb, chạy lại tools/build_models.sh player; tạm dùng bản đầy đủ cho gương và bóng")
	var light := MODEL_LOD if ResourceLoader.exists(MODEL_LOD) else MODEL
	# Bản rút gọn chỉ để đổ bóng cho camera chính: xe đầy đủ gần hai triệu tam giác, vẽ lại cho từng tầng bóng là quá đắt.
	shadow_model = _add_model(light, Layers.PLAYER_FULL, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	mirror_model = _add_model(light, Layers.PLAYER_LOD, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	var interior := StandardMaterial3D.new()
	interior.albedo_color = Color(0.5, 0.46, 0.4)
	interior.roughness = 0.8
	var materials := {"LodInterior": interior}
	_each_surface(model, func(m: MeshInstance3D, i: int, _name: String) -> void:
		materials[_surface_name(m, i)] = m.get_active_material(i))
	for light_model: Node3D in [shadow_model, mirror_model]:
		_each_surface(light_model, func(m: MeshInstance3D, i: int, surface: String) -> void:
			if materials.has(surface):
				m.set_surface_override_material(i, materials[surface]))


func _add_model(file: String, layer: int, shadows: GeometryInstance3D.ShadowCastingSetting) -> Node3D:
	var root: Node3D = load(file).instantiate()
	root.rotation.y = PI
	add_child(root)
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		m.layers = layer
		m.cast_shadow = shadows
	for i in WHEELS.size():
		_track(root, WHEELS[i], i)
	_track(root, "Steering", -1)
	return root


func _track(root: Node3D, part: String, wheel: int) -> void:
	var node: Node3D = root.find_child(part, true, false)
	if node:
		_moving_parts.append({"node": node, "wheel": wheel, "rest": node.basis, "height": node.position.y})


func _paint() -> void:
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.75, 0.85, 0.85, 0.07)
	glass.roughness = 0.03
	glass.metallic_specular = 0.6
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.82, 0.83, 0.84)
	paint.metallic = 0.15
	paint.roughness = 0.35
	paint.clearcoat_enabled = true
	paint.clearcoat = 1.0
	paint.clearcoat_roughness = 0.03
	_each_surface(model, func(m: MeshInstance3D, i: int, surface: String) -> void:
		if surface == "Glass":
			m.set_surface_override_material(i, glass)
		elif surface == "Car_Paint":
			m.set_surface_override_material(i, paint))


static func _surface_name(m: MeshInstance3D, i: int) -> String:
	var material := m.mesh.surface_get_material(i)
	return material.resource_name if material else ""


static func _each_surface(root: Node3D, f: Callable) -> void:
	for m: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			f.call(m, i, _surface_name(m, i))
