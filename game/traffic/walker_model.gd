extends Node3D
## Hình của một người đi bộ: model có xương, chân bước khớp với tốc độ của lõi.
##
## - Bản `Near` (dưới `NEAR` mét) chỉ camera chính thấy; bản `Far` cho người ở xa, hình trong gương và bóng đổ. Hai bản chung một bộ xương.
## - Clip chọn theo tốc độ, chạy nhanh chậm đúng bằng tốc độ thật nên chân không trượt. Người càng xa thì xương càng ít được tính lại: chừng
##   40 mét chỉ còn vài chục điểm ảnh, không thấy khác.
##
## Model và quy ước: data/people/README.md. Chưa dựng model thì vẽ khối đơn giản, mọi phần khác chạy như thường.

const Lod := preload("res://world/lod.gd")
const Mat := preload("res://world/materials.gd")
const Layers := preload("res://world/layers.gd")
const Rig := preload("res://traffic/bike_rig.gd")

## Để `scripts/build-windows.sh` biết bản phát hành cần các file này.
const FILES := ["res://models/nguoi_nam_tre.glb", "res://models/nguoi_nu_tre.glb", "res://models/nguoi_ong.glb", "res://models/nguoi_ba.glb",
	"res://models/nguoi_hoc_sinh.glb", "res://models/nguoi_co.glb"]
## Gần hơn mức này (m) thì dùng bản đẹp; xa hơn `SEEN` thì thôi vẽ; bóng đổ thì tới `SHADOW` [ước].
const NEAR := 25.0
const SEEN := 220.0
const SHADOW := 60.0
## Chỗ đổi bản có khoảng trễ để đứng đúng ngưỡng không nháy.
const SLACK := 1.12
## Dưới mức này (m) thì xương tính ở mọi khung hình; sau đó cứ xa thêm chừng ấy thì thưa thêm một khung hình, nhiều nhất `LEAST`.
const SMOOTH := 18.0
const LEAST := 6
## Chậm hơn mức này (m/s) là đứng.
const STANDING := 0.08
const BLEND := 0.25
## Màu áo, trùng bảng `shirts` trong data/people/models.json và thêm vài màu trầm [ước].
const SHIRTS: Array[Color] = [Color("e4e3dc"), Color("4a6f9e"), Color("9c4438"), Color("5d6b4c"), Color("6b6f78"), Color("b99a5b")]

## Clip đang chạy và giây của nó, cho bài thử.
var clip := ""
var near := false

var _kind: Dictionary
var _drawn := false
var _near: MeshInstance3D
var _far: MeshInstance3D
var _player: AnimationPlayer
var _owed := 0.0
var _wait := 0
var _shirt := Color.WHITE


static func path_of(kind: Dictionary) -> String:
	return "res://models/%s.glb" % kind.model


## `kind` là một dòng của `CarSmlTraffic.walker_kinds()`.
func _init(kind: Dictionary) -> void:
	_kind = kind
	_drawn = ResourceLoader.exists(path_of(kind))
	if not _drawn:
		var tall: float = kind.height
		Mat.mesh_node(self, Mat.box(Vector3(0.28, tall * 0.48, 0.2), Mat.flat(Color(0.2, 0.22, 0.28))), Transform3D(Basis(), Vector3(0, tall * 0.24, 0)))
		Mat.mesh_node(self, Mat.box(Vector3(0.42, tall * 0.38, 0.24), Mat.flat(Color(0.5, 0.45, 0.38))), Transform3D(Basis(), Vector3(0, tall * 0.67, 0)))
		Mat.mesh_node(self, Mat.box(Vector3(0.18, tall * 0.13, 0.2), Mat.flat(Color(0.75, 0.58, 0.45))), Transform3D(Basis(), Vector3(0, tall * 0.93, 0)))
		return
	var person := Rig.instance(kind.model)
	# Model quay mặt về +Z, người đi về -Z.
	person.basis = Basis(Vector3.UP, PI)
	add_child(person)
	_near = person.find_child("Near", true, false)
	_far = person.find_child("Far", true, false)
	_near.layers = Layers.DETAIL
	_near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_near.visible = false
	Lod.give(_far, SEEN)
	_player = Rig.pose(person, "dung", 0.0)
	clip = "dung"


## Gắn cho một người khác: áo màu khác, nhịp chân lệch nhau. Gọi trước lần `show_at` đầu tiên.
func dress(seed_number: int) -> void:
	if not _drawn:
		return
	var random := RandomNumberGenerator.new()
	random.seed = seed_number
	_shirt = SHIRTS[random.randi() % SHIRTS.size()]
	for part: MeshInstance3D in [_near, _far]:
		for i in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(i)
			if source.resource_name == "Shirt":
				part.set_surface_override_material(i, Rig.color_of(source, _shirt))
	_owed = 0.0
	_wait = random.randi() % LEAST
	_player.play("dung", 0.0)
	_player.seek(random.randf() * _player.current_animation_length, true)
	clip = "dung"


## `v` là tốc độ thật (m/s), `distance` là khoảng cách tới người nhìn.
func show_at(distance: float, v: float, delta: float) -> void:
	if not _drawn:
		return
	var limit := NEAR * Lod.scale(Lod.NEAR)
	if near != (distance < limit * (SLACK if near else 1.0)):
		near = not near
		_near.visible = near
		_far.layers = Layers.MIRROR_ONLY if near else Layers.WORLD
	var shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if distance < SHADOW else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _far.cast_shadow != shadow:
		_far.cast_shadow = shadow
	_step(v)
	_owed += delta
	_wait -= 1
	if _wait <= 0:
		_wait = clampi(ceili(distance / SMOOTH), 1, LEAST)
		_player.advance(_owed)
		_owed = 0.0


## Chọn clip gần với tốc độ này nhất và cho nó chạy đúng tốc độ.
func _step(v: float) -> void:
	var middle: float = (_kind.slow + _kind.fast) / 2
	var want := "dung"
	if v > STANDING:
		# Đang ở clip nào thì giữ clip đó tới khi vượt hẳn mức giữa.
		want = "di_nhanh" if v > middle * (0.96 if clip == "di_nhanh" else 1.04) else "di_cham"
	if want != clip:
		# Từ đi chậm sang đi nhanh thì giữ nguyên nhịp chân; từ đứng thì bắt đầu từ đầu bước.
		var part := _player.current_animation_position / maxf(_player.current_animation_length, 0.01)
		var walking := clip != "dung" and want != "dung"
		clip = want
		_player.play(clip, BLEND)
		if walking:
			_player.seek(part * _player.current_animation_length)
	_player.speed_scale = 1.0 if clip == "dung" else v / float(_kind.fast if clip == "di_nhanh" else _kind.slow)


## Chỗ các bàn chân trong thế giới, cho bài đo trượt chân; rỗng khi không có model.
func feet() -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not _drawn:
		return out
	var bones: Skeleton3D = find_child("Skeleton3D", true, false)
	for i in bones.get_bone_count():
		if bones.get_bone_name(i).to_lower().begins_with("toe") or bones.get_bone_name(i).to_lower().begins_with("foot"):
			out.append(bones.global_transform * bones.get_bone_global_pose(i).origin)
	return out
