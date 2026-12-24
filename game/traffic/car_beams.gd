extends Node3D
## Đèn chiếu gần của xe do máy lái rọi xuống mặt đường, lúc trời tối. Nguồn sáng thật đắt nên chỉ `MOST` xe gần người chơi nhất có, mỗi xe
## một nguồn cho cả hai đèn, không đổ bóng; các xe khác chỉ có mặt đèn và quầng sáng.

const Layers := preload("res://world/layers.gd")
const PlayerLights := preload("res://player/lights.gd")

## Số xe được rọi đường. Số đo: DECISIONS.md, V04-06.
const MOST := 4
## Xe xa hơn mức này thì không nhận nguồn sáng, m: nhìn từ đó vệt sáng trên đường đã lẫn vào quầng đèn.
const NEAR := 90.0
## Xe đang có nguồn sáng được coi là gần hơn chừng này, m, để hai xe ngang nhau không giành qua lại.
const KEEP := 12.0
const ENERGY := 150.0
const REACH := 45.0
## Sáng lên và tắt đi trong khoảng này, giây, để không thấy nguồn sáng nhảy từ xe này sang xe kia.
const FADE := 0.4
const HEIGHT := 0.75

var _spots: Array[SpotLight3D] = []
## Xe đang giữ từng nguồn sáng, -1 là trống.
var _owners: Array[int] = []


## `cars` là [khoảng cách, id, thân xe, nửa chiều dài] của các xe trong tầm `NEAR`.
func follow(cars: Array, delta: float) -> void:
	if _spots.is_empty():
		if cars.is_empty():
			return
		_build()
	var bodies := {}
	for c: Array in cars:
		bodies[c[1]] = c
		if c[1] in _owners:
			c[0] -= KEEP
	cars.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var chosen := cars.slice(0, MOST).map(func(c: Array) -> int: return c[1])
	for i in MOST:
		var spot := _spots[i]
		var goal := ENERGY if _owners[i] in chosen else 0.0
		spot.light_energy = move_toward(spot.light_energy, goal, ENERGY * delta / FADE)
		if not bodies.has(_owners[i]) or (goal == 0.0 and spot.light_energy == 0.0):
			_owners[i] = -1
			spot.light_energy = 0.0
	for id: int in chosen:
		if id not in _owners and -1 in _owners:
			_owners[_owners.find(-1)] = id
	for i in MOST:
		_spots[i].visible = _owners[i] >= 0
		if _owners[i] >= 0:
			var c: Array = bodies[_owners[i]]
			_spots[i].global_transform = (c[2] as Node3D).global_transform * Transform3D(Basis(), Vector3(0, HEIGHT, -c[3]))


## Số nguồn sáng đang bật, cho bài thử.
func count() -> int:
	return _spots.filter(func(s: SpotLight3D) -> bool: return s.visible).size()


func _build() -> void:
	# Cùng hình chùm sáng với đèn cốt xe người chơi: cắt ngang dưới tầm mắt nên không rọi vào cabin.
	var pattern := PlayerLights._pattern(false)
	for i in MOST:
		var spot := SpotLight3D.new()
		spot.spot_angle = PlayerLights.BEAM_ANGLE
		spot.spot_angle_attenuation = 0.1
		spot.spot_range = REACH
		spot.light_projector = pattern
		spot.light_color = PlayerLights.WARM
		spot.light_energy = 0.0
		spot.light_specular = 0.2
		spot.light_cull_mask = Layers.WORLD | Layers.DETAIL | Layers.MIRROR_ONLY
		spot.visible = false
		add_child(spot)
		_spots.append(spot)
		_owners.append(-1)
