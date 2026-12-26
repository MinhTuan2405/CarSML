extends RefCounted
## Vật liệu và bảng tra biển hiệu dùng chung cho cả khu phố; tạo một lần rồi giữ lại.

const SIGNS := "res://world/town/signs.json"

static var _made := {}
static var _signs := {}


static func surface() -> ShaderMaterial:
	return _shader("surface", {"colors": "surfaces-col.webp", "details": "surfaces-nor.webp"})


static func sign_board() -> ShaderMaterial:
	return _shader("sign", {"sheet": "signs.webp"})


static func foliage() -> ShaderMaterial:
	return _shader("foliage", {"leaves": "leaves.webp"})


static func wire() -> ShaderMaterial:
	return _shader("wire", {})


## Mặt đường và vạch của cảnh mẫu; đường sinh từ dữ liệu dùng vật liệu của nó.
static func asphalt() -> ShaderMaterial:
	return _shader("asphalt", {"colors": "res://tex/clean_asphalt-col.jpg", "normals": "res://tex/clean_asphalt-nor.jpg", "roughs": "res://tex/clean_asphalt-rough.jpg"})


static func _shader(name: String, textures: Dictionary) -> ShaderMaterial:
	if not _made.has(name):
		var m := ShaderMaterial.new()
		m.shader = load("res://world/town/%s.gdshader" % name)
		for key: String in textures:
			var file: String = textures[key]
			m.set_shader_parameter(key, load(file if file.begins_with("res://") else "res://world/town/tex/" + file))
		_made[name] = m
	return _made[name]


## Mọi biển một loại ("board", "blade", "street", "poster", "flag", "number"): [{text, shop, rect: Rect2}].
static func signs(kind: String) -> Array:
	if _signs.is_empty():
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SIGNS))
		for k: String in table:
			for s: Dictionary in table[k]:
				var r: Array = s.rect
				s.rect = Rect2(r[0], r[1], r[2], r[3])
		_signs = table
	return _signs[kind]


static func picture_of(kind: String, text: String) -> Rect2:
	for s: Dictionary in signs(kind):
		var name: String = s.text
		if name == text:
			return s.rect
	push_error("Không có biển %s: %s" % [kind, text])
	return Rect2()
