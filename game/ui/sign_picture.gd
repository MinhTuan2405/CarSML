extends Control
## Hình một biển trong menu: đúng các mặt lưới mà `world/signs/face.gd` dựng ngoài đường, lấy từ cùng tấm ảnh, vẽ phẳng và vừa khít khung.

const Face := preload("res://world/signs/face.gd")
const SignKit := preload("res://world/signs/sign_kit.gd")
const Samples := preload("res://ui/sign_samples.gd")

static var _material: ShaderMaterial

var _mesh: ArrayMesh
var _box := Rect2()


func _init(side: float) -> void:
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://ui/sign_picture.gdshader")
		_material.set_shader_parameter("atlas", load("res://world/signs/tex/atlas.png"))
	material = _material


func show_sign(code: String) -> void:
	var kit := SignKit.new()
	var item := Samples.of(code)
	Face.draw(kit, item, "thong_thuong", item.get("min_kmh", 0.0))
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var inks := PackedColorArray()
	var grounds := PackedByteArray()
	_box = Rect2()
	for i in kit._points.size():
		# Bỏ lưng và cạnh tấm biển: vẽ phẳng thì mặt sau sẽ đè lên mặt trước. Mặt trước xếp đúng thứ tự từ dưới lên.
		if kit._normals[i].z < 0.5:
			continue
		var p := Vector2(kit._points[i].x, -kit._points[i].y)
		_box = Rect2(p, Vector2.ZERO) if points.is_empty() else _box.expand(p)
		points.append(Vector3(p.x, p.y, 0))
		uvs.append(kit._uvs[i])
		inks.append(Color(kit._colors[i], 1.0))
		# Kênh cuối: lấy ảnh làm độ phủ giữa hai màu, hay lấy thẳng màu trong ảnh.
		grounds.append_array([kit._custom[i * 4], kit._custom[i * 4 + 1], kit._custom[i * 4 + 2], roundi(kit._colors[i].a * 255)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = inks
	arrays[Mesh.ARRAY_CUSTOM0] = grounds
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	queue_redraw()


func _draw() -> void:
	if _mesh == null:
		return
	var zoom := minf(size.x / _box.size.x, size.y / _box.size.y)
	draw_mesh(_mesh, null, Transform2D(0.0, Vector2(zoom, zoom), 0.0, size / 2 - _box.get_center() * zoom))
