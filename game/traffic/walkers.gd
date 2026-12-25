extends Node3D
## Người đi bộ: vẽ mọi người mà lõi (`CarSmlTraffic`, phần `people`) đang giữ quanh người nhìn. Đi đâu, chờ đèn, tránh xe là việc của
## `crates/core/src/traffic/walkers`; ở đây chỉ có hình, lấy từ kho dùng chung, và thân va chạm cho vài người gần nhất.
##
## `traffic.gd` tạo node này, đặt cạnh nó trong cảnh và gọi `follow` ở mỗi khung hình. Thân va chạm thì là con của `traffic`, để camera sau xe bỏ
## qua chúng như bỏ qua các xe.

const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const WalkerModel := preload("res://traffic/walker_model.gd")

## Tầm hỏi lõi, rộng hơn tầm vẽ một chút để hình có sẵn trước khi thấy, m.
const RANGE := WalkerModel.SEEN + 20.0
## Mỗi khung hình dựng thêm nhiều nhất chừng này hình; người mới vào tầm nhìn còn ở xa.
const BUILDS_PER_FRAME := 1
## Số người gần nhất có thân va chạm, và trong bao xa, m [ước].
const MOST_BODIES := 24
const SOLID_RANGE := 40.0
## Hình trụ va chạm: nửa bề rộng thân người, như `RADIUS` của lõi.
const HALF_WIDTH := 0.22

## Số thứ tự của `doings` trong lõi.
enum { WALK, WAIT, CROSS, REFUGE, STRUCK }

var core: RefCounted

var _kinds: Array[Dictionary] = []
## id -> hình; hình đang rảnh theo mẫu người.
var _shown := {}
var _idle := {}
var _bodies: Array[StaticBody3D] = []
var _frame := 0
var _seed := 0
var _level := {}


func _init(from: RefCounted) -> void:
	core = from
	_kinds.assign(core.call("walker_kinds"))


## Nạp sẵn mọi model và dựng một hình mỗi mẫu, để lúc chạy không phải đọc đĩa. `holder` giữ các thân va chạm.
func prepare(holder: Node) -> void:
	for kind in _kinds.size():
		_give_back(kind, WalkerModel.new(_kinds[kind]))
	if _kinds.is_empty():
		return
	for i in MOST_BODIES:
		var body := StaticBody3D.new()
		body.collision_layer = Layers.SOLID
		body.collision_mask = 0
		body.name = "Walker%d" % i
		var shape := CollisionShape3D.new()
		shape.shape = CylinderShape3D.new()
		shape.shape.radius = HALF_WIDTH
		shape.disabled = true
		body.add_child(shape)
		holder.add_child(body)
		_bodies.append(body)


## Bỏ hết hình đang có; người của lần chạy mới khác người cũ dù trùng id.
func restart(seed_number: int) -> void:
	_seed = seed_number
	for id: int in _shown.keys():
		_release(id)


## Đặt mọi người vào chỗ ở giữa hai nhịp. `builds` là số hình được dựng thêm trong lần này.
func follow(eye: Vector3, blend: float, delta: float, builds := BUILDS_PER_FRAME) -> void:
	if _kinds.is_empty():
		return
	_frame += 1
	# Đổi mức đồ họa lúc đang chơi: main.gd chỉ áp cho các xe.
	if not is_same(_level, Lod.level):
		_level = Lod.level
		Lod.refresh(self)
	var now: Dictionary = core.call("people", eye, RANGE, blend)
	var ids: PackedInt32Array = now.ids
	var kinds: PackedInt32Array = now.kinds
	var places: Array[Transform3D] = now.at
	var speeds: PackedFloat32Array = now.speeds
	var close: Array[Array] = []
	for i in ids.size():
		var at := places[i]
		var distance := eye.distance_to(at.origin)
		if distance < SOLID_RANGE:
			close.append([distance, i])
		var model: WalkerModel = _shown.get(ids[i])
		if model == null:
			var fresh: bool = _idle.get(kinds[i], []).is_empty()
			if fresh and builds <= 0:
				continue
			builds -= int(fresh)
			model = _take(ids[i], kinds[i])
		model.set_meta(&"frame", _frame)
		model.transform = at
		model.show_at(distance, speeds[i], delta)
	if _shown.size() > ids.size() or Engine.get_process_frames() % 30 == 0:
		for id: int in _shown.keys():
			if _shown[id].get_meta(&"frame") != _frame:
				_release(id)
	close.sort()
	for i in _bodies.size():
		var shape: CollisionShape3D = _bodies[i].get_child(0)
		var used := i < close.size()
		if shape.disabled == used:
			shape.disabled = not used
		if used:
			var who: int = close[i][1]
			var tall: float = _kinds[kinds[who]].height
			shape.shape.height = tall
			shape.position.y = tall / 2
			_bodies[i].position = places[who].origin


## Các hình đang vẽ: id -> `WalkerModel`.
func shown() -> Dictionary:
	return _shown


func _take(id: int, kind: int) -> WalkerModel:
	var idle: Array = _idle.get(kind, [])
	var model: WalkerModel = WalkerModel.new(_kinds[kind]) if idle.is_empty() else idle.pop_back()
	model.dress(hash([_seed, id]))
	model.set_meta(&"kind", kind)
	add_child(model)
	# Mức đồ họa có thể đã đổi trong lúc hình này nằm chờ.
	Lod.refresh(model)
	_shown[id] = model
	return model


func _release(id: int) -> void:
	var model: WalkerModel = _shown[id]
	_shown.erase(id)
	remove_child(model)
	_give_back(model.get_meta(&"kind"), model)


func _give_back(kind: int, model: WalkerModel) -> void:
	_idle.get_or_add(kind, []).append(model)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for models: Array in _idle.values():
			for model: Node in models:
				model.free()
