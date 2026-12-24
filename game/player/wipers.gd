extends RefCounted
## Hai cần gạt mưa trên kính trước. Hành trình ghi sẵn trong hoạt cảnh của model (tools/prep_player_sedan.py), vì kính cong nên
## cần phải nghiêng dần theo góc quét mới bám kính; ở đây chỉ đặt cần vào đúng chỗ của hành trình.

const NAMES := ["WiperL", "WiperR"]

var _wipers: Array[Dictionary] = []
var _at := 0.0


func _init(model: Node3D) -> void:
	var players := model.find_children("*", "AnimationPlayer", true, false)
	for player: AnimationPlayer in players:
		for file in player.get_animation_list():
			var animation := player.get_animation(file)
			for track in animation.get_track_count():
				var part := String(animation.track_get_path(track)).get_file()
				# Godot thêm vào mỗi hoạt cảnh một track đứng yên cho cần kia.
				if part in NAMES and animation.track_get_type(track) == Animation.TYPE_ROTATION_3D and animation.track_get_key_count(track) > 1:
					_wipers.append({"node": model.find_child(part, true, false), "animation": animation, "track": track})
		player.queue_free()
	if _wipers.size() != NAMES.size():
		push_warning("Model xe thiếu cần gạt mưa hoặc hành trình của nó, chạy lại tools/build_models.sh player")


## `at`: 0 nằm nghỉ, 1 hết hành trình.
func show_at(at: float) -> void:
	if at == _at:
		return
	_at = at
	for w in _wipers:
		w.node.quaternion = w.animation.rotation_track_interpolate(w.track, at * w.animation.length)
