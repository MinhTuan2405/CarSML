extends Node3D
## Trời, nắng, sương và bóng đổ.

const SHADOW_DISTANCE := 220.0
## Mép các tầng bóng, m. Tầng đầu chỉ ôm cabin nên một điểm bóng khoảng 2 mm; để tầng này dài 16 m như trước
## thì bóng trên tấm cửa, vô lăng, trụ A gợn sóng trông như móp.
const SHADOW_SPLITS := [2.2, 14.0, 60.0]
const FOG_DENSITY := 0.00055
const FAR := 2500.0
const SUN_ENERGY := 2.2
const SUN_COLOR := Color(1, 0.95, 0.87)

var environment := Environment.new()
var sun := DirectionalLight3D.new()
## Sương dày thêm chừng này lần khi tầm nhìn bị rút ngắn; world/town/atmosphere.gd cũng nhân vào.
var fog_scale := 1.0
var _mirror: Environment
var _night := false


func _ready() -> void:
	var sky_material := PanoramaSkyMaterial.new()
	sky_material.panorama = load("res://tex/sky.hdr")
	var sky := Sky.new()
	sky.sky_material = sky_material
	var e := environment
	_common(e, sky)
	e.ssao_enabled = true
	e.ssao_radius = 0.6
	e.ssil_enabled = true
	# Không bật SSR: nhựa đường khô không phản chiếu, còn cạnh nhỏ trong cabin thì bị rắc chấm sáng.
	e.glow_enabled = true
	e.glow_intensity = 0.25
	var node := WorldEnvironment.new()
	node.environment = e
	add_child(node)

	sun.rotation_degrees = Vector3(-48, 145, 0)
	sun.light_energy = SUN_ENERGY
	sun.light_color = SUN_COLOR
	# Để góc nắng bằng 0: bóng mềm theo khoảng cách tốn thêm 0.7 ms mỗi khung mà nhìn gần như không khác.
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 1.8
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_reach(SHADOW_DISTANCE)
	sun.directional_shadow_fade_start = 0.85
	add_child(sun)
	if "--night" in OS.get_cmdline_user_args():
		set_night(true)


## Trời tối để thử đèn xe, chỉ dùng cho test và chụp ảnh (tham số `--night`). Ban đêm thật của game là việc của v0.7.
func set_night(on: bool) -> void:
	_night = on
	sun.light_energy = 0.03 if on else SUN_ENERGY
	sun.light_color = Color(0.6, 0.7, 1.0) if on else SUN_COLOR
	for e: Environment in [environment, _mirror]:
		if e:
			_apply_night(e)


func is_night() -> bool:
	return _night


func _apply_night(e: Environment) -> void:
	e.background_energy_multiplier = 0.02 if _night else 1.0
	e.fog_light_energy = 0.01 if _night else 1.0


## Áp một mức đồ họa, xem GRAPHICS trong ui/settings.gd. Không gọi thì là mức cao nhất.
func apply_quality(g: Dictionary) -> void:
	environment.ssao_enabled = g.ssao
	environment.ssil_enabled = g.ssil
	environment.glow_enabled = g.glow
	_reach(g.shadow_distance)
	# Tầm nhìn ngắn lại thì sương dày lên để núi xa mờ dần thay vì bị cắt ngang.
	var before := fog_scale
	fog_scale = FAR / g.view_distance
	for e: Environment in [environment, _mirror]:
		if e:
			e.fog_density *= fog_scale / before


## Bóng đổ tới tầm này. Mép các tầng giữ nguyên tính bằng mét, nên bóng trong cabin mịn như nhau ở mọi tầm.
func _reach(distance: float) -> void:
	sun.directional_shadow_max_distance = distance
	sun.directional_shadow_split_1 = SHADOW_SPLITS[0] / distance
	sun.directional_shadow_split_2 = SHADOW_SPLITS[1] / distance
	sun.directional_shadow_split_3 = SHADOW_SPLITS[2] / distance


## Bản cho gương: cùng trời, màu và sương nhưng không có hiệu ứng màn hình.
func mirror_environment() -> Environment:
	var e := Environment.new()
	_common(e, environment.sky)
	_mirror = e
	_apply_night(e)
	return e


func _common(e: Environment, sky: Sky) -> void:
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.22
	e.adjustment_contrast = 1.12
	e.fog_enabled = true
	e.fog_light_color = Color(0.68, 0.77, 0.86)
	e.fog_density = FOG_DENSITY
	e.fog_sky_affect = 0.15
	e.fog_aerial_perspective = 0.5
