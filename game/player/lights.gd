extends Node3D
## Đèn của xe người chơi. Luật (xi nhan tự trả, khẩn cấp, nhịp nháy...) nằm ở lớp Rust `CarLights`; file này đưa kết quả ra hình:
## bật vật liệu Lamp_* của model, đèn chiếu ra cảnh, hai cần điều khiển trong cabin. Không có model thì vẫn chạy, chỉ thiếu phần sáng
## trên thân xe.

const Layers := preload("res://world/layers.gd")

const WARM := Color(1.0, 0.96, 0.88)
const RED := Color(1.0, 0.03, 0.015)
const AMBER := Color(1.0, 0.46, 0.03)
## Độ phát sáng của từng vật liệu: [màu, {đèn trong `state`: độ sáng}], nhiều đèn cùng bật thì lấy mức cao nhất.
## Đèn hậu và đèn phanh dùng chung bóng nên có hai mức.
const LAMPS := {
	"Lamp_Daylight": [Color(0.92, 0.96, 1.0), {"daylight": 1.6, "position": 0.9}],
	"Lamp_Low": [WARM, {"low": 9.0}],
	"Lamp_High": [WARM, {"high": 12.0}],
	"Lamp_Tail": [RED, {"position": 2.2, "brake": 9.0}],
	"Lamp_Stop": [RED, {"position": 0.5, "brake": 14.0}],
	"Lamp_Reverse": [Color(1.0, 0.98, 0.94), {"reverse": 9.0}],
	"Lamp_Turn_L": [AMBER, {"turn_left": 7.0}],
	"Lamp_Turn_R": [AMBER, {"turn_right": 7.0}],
}
## Chùm đèn trước. `reach`: tầm chiếu, m.
const BEAM_AT := Vector3(0.7, 0.72, -2.3)
const BEAM_ANGLE := 32.0
const BEAMS := {"low": {"energy": 170.0, "reach": 90.0}, "high": {"energy": 240.0, "reach": 240.0}}
const PATTERN_SIZE := 256
## Đèn chỉ chiếu cảnh, không chiếu thân xe của chính nó.
const LIT := Layers.WORLD | Layers.DETAIL | Layers.MIRROR_ONLY
## Cần xi nhan gạt chừng này, rad, về phía xi nhan; kéo về phía người lái khi bật pha. Cần gạt mưa mỗi nấc một góc.
const TURN_ANGLE := 0.13
const HIGH_ANGLE := 0.09
const WIPER_NOTCH := 0.06
const WIPER_MODES := ["off", "intermittent", "slow", "fast"]
const STALK_SPEED := 1.6

## Kết quả mới nhất của `CarLights.get_state()`, xem crates/godot/src/car_lights.rs.
var state: Dictionary
## Đèn chiếu ra cảnh, tắt thì `visible` là false.
var beams: Array[SpotLight3D] = []
var rear_glow := OmniLight3D.new()
var reverse_beam := SpotLight3D.new()
## Tên vật liệu -> bản riêng của xe này.
var materials := {}

var _core: Object
var _patterns := {}
var _stalks: Array[Dictionary] = []


func _init() -> void:
	_core = ClassDB.instantiate("CarLights")
	state = _core.call("get_state")


## `model` là model xe đầy đủ, null khi clone chưa dựng model.
func setup(model: Node3D) -> void:
	for kind: String in BEAMS:
		_patterns[kind] = _pattern(kind == "high")
	for side: float in [-1.0, 1.0]:
		var beam := SpotLight3D.new()
		beam.position = BEAM_AT * Vector3(side, 1, 1)
		beam.spot_angle = BEAM_ANGLE
		beam.spot_angle_attenuation = 0.1
		beam.spot_attenuation = 1.0
		beam.light_color = WARM
		beam.shadow_enabled = true
		beam.shadow_blur = 1.5
		beams.append(beam)
	rear_glow.position = Vector3(0, 0.75, 2.9)
	rear_glow.omni_range = 6.0
	rear_glow.light_color = RED
	reverse_beam.transform = Transform3D(Basis.from_euler(Vector3(-0.3, PI, 0)), Vector3(0, 0.85, 2.5))
	reverse_beam.spot_angle = 55.0
	reverse_beam.spot_range = 16.0
	reverse_beam.light_energy = 3.0
	for light: Light3D in beams + ([rear_glow, reverse_beam] as Array):
		light.light_cull_mask = LIT
		light.shadow_caster_mask = LIT
		light.light_specular = 0.3
		add_child(light)
	if model:
		_find_lamps(model)
		for stalk: String in ["StalkL", "StalkR"]:
			var node: Node3D = model.find_child(stalk, true, false)
			if node:
				_stalks.append({"node": node, "rest": node.basis, "angle": Vector2.ZERO})
			else:
				push_warning("Model xe thiếu %s, chạy lại tools/build_models.sh player" % stalk)
	_show()


## Một lần bấm công tắc, tên như trong `CarLights.press`.
func press(control: String) -> void:
	if not _core.call("press", control):
		push_error("CarLights: không có công tắc '%s'" % control)


## `car_state` là trạng thái của CarSim, `controls` là điều bộ lái trả về ở khung hình này.
func advance(delta: float, car_state: Dictionary, controls: Dictionary) -> void:
	for control: String in controls.get("presses", []):
		press(control)
	_core.call("advance", delta, car_state.steering_wheel, controls.get("brake", 0.0), controls.get("handbrake", 0.0),
		car_state.selector == "R", controls.get("flash", false), controls.get("horn", false))
	state = _core.call("get_state")
	_show()
	_move_stalks(delta)


func _show() -> void:
	for lamp: String in materials:
		var level := 0.0
		for source: String in LAMPS[lamp][1]:
			if state[source]:
				level = maxf(level, LAMPS[lamp][1][source])
		var m: StandardMaterial3D = materials[lamp]
		if m.emission_energy_multiplier != level:
			m.emission_energy_multiplier = level
	var kind := "high" if state.high else "low"
	for beam in beams:
		beam.visible = state.low or state.high
		if beam.light_projector != _patterns[kind]:
			beam.light_projector = _patterns[kind]
			beam.light_energy = BEAMS[kind].energy
			beam.spot_range = BEAMS[kind].reach
	rear_glow.visible = state.position or state.brake
	rear_glow.light_energy = 1.4 if state.brake else 0.35
	reverse_beam.visible = state.reverse


func _move_stalks(delta: float) -> void:
	if _stalks.size() < 2:
		return
	var turn: float = {"left": TURN_ANGLE, "right": -TURN_ANGLE}.get(state.turn, 0.0)
	var goals := [Vector2(turn, HIGH_ANGLE if state.high else 0.0), Vector2(WIPER_NOTCH * WIPER_MODES.find(state.wiper_mode), 0.0)]
	for i in 2:
		var s := _stalks[i]
		s.angle = s.angle.move_toward(goals[i], STALK_SPEED * delta)
		# Trục Z của cần trùng trục lái, hướng về người lái.
		s.node.basis = s.rest * Basis(Vector3.BACK, s.angle.x) * Basis(Vector3.UP, s.angle.y)


func _find_lamps(model: Node3D) -> void:
	for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var source := m.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or not LAMPS.has(source.resource_name):
				continue
			var lamp := source.resource_name
			if not materials.has(lamp):
				var own: StandardMaterial3D = source.duplicate()
				own.emission_enabled = true
				own.emission_texture = null
				own.emission = LAMPS[lamp][0]
				materials[lamp] = own
			m.set_surface_override_material(i, materials[lamp])
	var missing := LAMPS.keys().filter(func(lamp: String) -> bool: return not materials.has(lamp))
	if not missing.is_empty():
		push_warning("Model xe thiếu đèn %s, chạy lại tools/build_models.sh player" % ", ".join(missing))


## Hình chùm sáng, chiếu qua đèn như một tấm phim. Đèn cốt cắt ngang ngay dưới đường chân trời, bên phải hết lên 15 độ để thấy lề
## đường mà không chói xe ngược chiều; càng gần xe càng tối để mặt đường sáng đều. Đèn pha thêm một vùng sáng tròn ở giữa.
static func _pattern(high: bool) -> ImageTexture:
	var image := Image.create_empty(PATTERN_SIZE, PATTERN_SIZE, false, Image.FORMAT_RGB8)
	var reach := tan(deg_to_rad(BEAM_ANGLE))
	for y in PATTERN_SIZE:
		for x in PATTERN_SIZE:
			# Góc so với trục xe, độ: ngang dương sang phải, dọc dương lên trên.
			var side := rad_to_deg(atan(((x + 0.5) / PATTERN_SIZE * 2.0 - 1.0) * reach))
			var up := rad_to_deg(atan((1.0 - (y + 0.5) / PATTERN_SIZE * 2.0) * reach))
			var cut := -0.6 + clampf(side * tan(deg_to_rad(15.0)), 0.0, 2.2)
			var low := smoothstep(0.35, -0.35, up - cut) * exp(-pow(side / 23.0, 2.0)) * exp(minf(up, 0.0) / 11.0)
			var level := low
			if high:
				level = maxf(low * 0.55, exp(-pow(side / 9.0, 2.0) - pow((up + 0.5) / 4.0, 2.0)))
			image.set_pixel(x, y, Color(level, level, level))
	return ImageTexture.create_from_image(image)
