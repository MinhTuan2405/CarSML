extends Node3D
## Xe đỗ trên vỉa hè, khai trong data/scenarios (`parked`): đứng yên cả chuyến, xe người chơi va vào được, người đi bộ đi vòng. Chỉ vài chiếc cho cả mạng nên
## dựng luôn lúc mở cảnh; tầm vẽ do `CarModel` giữ.

const CarModel := preload("res://traffic/car_model.gd")
const Layers := preload("res://world/layers.gd")


## `core` là `CarSmlTraffic` đã mở, `kinds` là `core.kinds()`.
func _init(core: RefCounted, kinds: Array[Dictionary]) -> void:
	name = "Parked"
	for p: Dictionary in core.call("parked"):
		var kind := kinds[p.kind]
		var body := StaticBody3D.new()
		body.name = p.id
		body.collision_layer = Layers.SOLID
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = kind.size
		shape.shape = box
		shape.position.y = kind.size.y / 2
		body.add_child(shape)
		var model := CarModel.new(kind)
		model.lamps.show_lamps(0, false)
		body.add_child(model)
		add_child(body)
		body.transform = p.at
