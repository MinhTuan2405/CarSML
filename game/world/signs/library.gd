extends RefCounted
## Thư viện biển (`data/signs/signs.json`) và bảng tra tấm ảnh biển (`atlas.json`, do tools/signs/draw_atlas.py ghi). Đọc một lần.
## Nội dung thư viện đã được lõi kiểm lúc mở mạng đường, nên ở đây không kiểm lại.

const RoadPath := preload("res://world/road_path.gd")
const ATLAS := "res://world/signs/atlas.json"

static var _data := {}
static var _signs := {}
static var _atlas := {}
static var _material: ShaderMaterial


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string(RoadPath.data_dir().path_join("signs/signs.json")))
		for s: Dictionary in _data.signs:
			_signs[s.code] = s
	return _data


static func sign_of(code: String) -> Dictionary:
	data()
	return _signs[code]


static func codes() -> Array:
	data()
	return _signs.keys()


static func color(name: String) -> Color:
	return Color.html(data().colors_srgb[name])


## Một đơn vị kích thước của biển dài bao nhiêu mét, với cỡ `size` ("cao_toc", "duong_doi", "thong_thuong", "do_thi").
static func unit(sign: Dictionary, size: String) -> float:
	var d: Dictionary = sign.dimensions
	var measure: String = d.unit
	if measure == "cm":
		return 0.01
	var millimetres: float = data().z_mm[d.table][size]
	return millimetres / 1000.0


## `kind`: faces, marks, glyphs. Ô có `rect` (Rect2) và `half`, hoặc `width`, `advance` với chữ.
static func tile(kind: String, name: String) -> Dictionary:
	if _atlas.is_empty():
		_atlas = JSON.parse_string(FileAccess.get_file_as_string(ATLAS))
		for k: String in ["faces", "marks", "glyphs"]:
			for t: Dictionary in _atlas[k].values():
				t.rect = Rect2(t.rect[0], t.rect[1], t.rect[2], t.rect[3])
	var cells: Dictionary = _atlas[kind]
	if kind == "glyphs" and not cells.has(name):
		push_warning("Biển báo: tấm ảnh thiếu chữ '%s'" % name)
		name = "?"
	return cells[name]


static func glyph_box() -> Dictionary:
	tile("marks", "white")
	return _atlas.glyph_box


static func material() -> ShaderMaterial:
	if _material:
		return _material
	_material = ShaderMaterial.new()
	_material.shader = load("res://world/signs/sign.gdshader")
	_material.set_shader_parameter("atlas", load("res://world/signs/tex/atlas.png"))
	return _material
