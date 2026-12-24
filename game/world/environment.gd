extends Node3D
## Trời, nắng, sương và bóng đổ.

const SHADOW_DISTANCE := 220.0
## Mép các tầng bóng, m. Tầng đầu chỉ ôm cabin nên một điểm bóng khoảng 2 mm; để tầng này dài 16 m như trước
## thì bóng trên tấm cửa, vô lăng, trụ A gợn sóng trông như móp.
const SHADOW_SPLITS := [2.2, 14.0, 60.0]

var environment := Environment.new()
var sun := DirectionalLight3D.new()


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
	sun.light_energy = 2.2
	sun.light_color = Color(1, 0.95, 0.87)
	# Để góc nắng bằng 0: bóng mềm theo khoảng cách tốn thêm 0.7 ms mỗi khung mà nhìn gần như không khác.
	sun.light_angular_distance = 0.0
	sun.shadow_blur = 1.8
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = SHADOW_DISTANCE
	sun.directional_shadow_split_1 = SHADOW_SPLITS[0] / SHADOW_DISTANCE
	sun.directional_shadow_split_2 = SHADOW_SPLITS[1] / SHADOW_DISTANCE
	sun.directional_shadow_split_3 = SHADOW_SPLITS[2] / SHADOW_DISTANCE
	sun.directional_shadow_fade_start = 0.85
	add_child(sun)


## Bản cho gương: cùng trời, màu và sương nhưng không có hiệu ứng màn hình.
func mirror_environment() -> Environment:
	var e := Environment.new()
	_common(e, environment.sky)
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
	e.fog_density = 0.00055
	e.fog_sky_affect = 0.15
	e.fog_aerial_perspective = 0.5
