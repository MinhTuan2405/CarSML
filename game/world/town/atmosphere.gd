extends RefCounted
## Không khí trong phố: nắng dịu, trời đục hơi nước, xa thì mờ. Chỉnh trên world/environment.gd của cảnh đang chạy, không đổi file đó.
## Cao tốc dùng số gốc; đoạn vào phố thì gọi `apply` với `amount` tăng dần từ 0 tới 1.

## [thuộc tính của Environment, ngoài phố, trong phố]
const VALUES := [
	["fog_density", 0.00055, 0.0009],
	["fog_sky_affect", 0.15, 0.3],
	["fog_aerial_perspective", 0.5, 0.35],
	["adjustment_saturation", 1.22, 1.16],
	["adjustment_contrast", 1.12, 1.27],
	["tonemap_exposure", 1.0, 1.08],
]
const FOG := [Color(0.68, 0.77, 0.86), Color(0.87, 0.85, 0.80)]
const SUN := [Color(1, 0.95, 0.87), Color(1, 0.90, 0.75)]


static func apply(surroundings: Node3D, mirror: Environment, amount := 1.0) -> void:
	for e: Environment in [surroundings.environment, mirror]:
		if e == null:
			continue
		for v: Array in VALUES:
			e.set(v[0], lerpf(v[1], v[2], amount))
		e.fog_density *= surroundings.fog_scale
		e.fog_light_color = FOG[0].lerp(FOG[1], amount)
	if not surroundings.is_night():
		surroundings.sun.light_color = SUN[0].lerp(SUN[1], amount)
