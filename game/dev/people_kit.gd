extends RefCounted
## Lấy người và xe máy từ game/models theo bảng data/people/models.json: cách ghép mẫu cho cảnh thử và bài kiểm.
## Tên node, clip, vật liệu và quy ước: data/people/README.md.

## Bảng mô tả; rỗng nếu đọc không được.
static func table() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../data/people/models.json")))
	return data if data is Dictionary else {}


static func path_of(id: String) -> String:
	return "res://models/%s.glb" % id


## Người đang ở `time` giây của `clip`, đứng yên ở đó; muốn chạy thì gọi `player_of(person).play(clip)`.
static func person(id: String, clip: String, time := 0.0, far := false) -> Node3D:
	var node: Node3D = load(path_of(id)).instantiate()
	pick(node, far)
	var player := player_of(node)
	player.play(clip)
	player.seek(time, true)
	player.pause()
	return node


static func player_of(node: Node3D) -> AnimationPlayer:
	return node.find_children("*", "AnimationPlayer", true, false)[0]


static func skeleton_of(node: Node3D) -> Skeleton3D:
	return node.find_children("*", "Skeleton3D", true, false)[0]


## Chọn bản gần hay bản xa.
static func pick(node: Node3D, far: bool) -> void:
	(node.find_child("Near", true, false) as Node3D).visible = not far
	(node.find_child("Far", true, false) as Node3D).visible = far


## Xe `id` có người lái, có thể thêm người ngồi sau. `angle` là góc lái, độ, dương là sang trái.
static func ridden(id: String, driver: String, passenger := "", angle := 0.0, far := false, stopped := false) -> Node3D:
	var bike: Node3D = load(path_of(id)).instantiate()
	pick(bike, far)
	steer(bike, angle)
	if driver:
		var clip := "chong_chan_" if stopped else "lai_"
		bike.add_child(person(driver, clip + id, 0.0 if stopped else clip_time(angle), far))
	if passenger:
		bike.add_child(person(passenger, "ngoi_sau_" + id, 0.0, far))
	return bike


## Giây của clip `lai_*` ứng với góc lái: 0 là hết trái, 0,5 là thẳng, 1 là hết phải.
static func clip_time(angle: float, limit := 30.0) -> float:
	return clampf(0.5 - angle / (2.0 * limit), 0.0, 1.0)


## Quay ghi đông và bánh trước quanh trục Y riêng của `Steer`, trục này trùng trục lái.
static func steer(bike: Node3D, angle: float) -> void:
	var node: Node3D = bike.find_child("Steer", true, false)
	if not node.has_meta(&"rest"):
		node.set_meta(&"rest", node.basis)
	node.basis = (node.get_meta(&"rest") as Basis) * Basis(Vector3.UP, deg_to_rad(angle))


## Hiện hay ẩn khẩu trang của bản gần (mặt lưới vật liệu `Mask`); người không đeo thì không có gì đổi.
static func show_mask(node: Node3D, on: bool) -> void:
	var mesh: MeshInstance3D = node.find_child("Near", true, false)
	for i in mesh.mesh.get_surface_count():
		if mesh.mesh.surface_get_material(i).resource_name == "Mask":
			var hidden := StandardMaterial3D.new()
			hidden.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			hidden.albedo_color.a = 0.0
			mesh.set_surface_override_material(i, null if on else hidden)


## Đổi màu vật liệu tên `material` (`Paint` của xe, `Shirt` của người); mỗi màu nên dùng chung một vật liệu cho mọi bản.
static func tint(node: Node3D, material: String, color: Color) -> void:
	for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var source := m.mesh.surface_get_material(i) as StandardMaterial3D
			if source and source.resource_name == material:
				var own: StandardMaterial3D = source.duplicate()
				own.albedo_color = color
				m.set_surface_override_material(i, own)
