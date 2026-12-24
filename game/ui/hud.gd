extends CanvasLayer
## Chữ tối thiểu trên màn hình khi lái: phím, báo đã đến và báo lỗi khi mở cảnh. Tốc độ, số xem ở bảng đồng hồ trong xe
## (player/dashboard.gd), quãng đường còn lại ở màn hình giữa. Menu là V01-11.

var _font: Font = load("res://tex/font.ttf")
var _keys := _label(20, Control.PRESET_BOTTOM_RIGHT)
var _banner := _label(46, Control.PRESET_CENTER_TOP)


func _ready() -> void:
	_keys.text = "W S A D hoặc phím mũi tên: ga, phanh, lái   Space: phanh tay   1 2 3 4: P R N D   Enter: về điểm đầu"


func show_banner(text: String) -> void:
	_banner.text = text


func _label(size: int, corner: Control.LayoutPreset) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.08, 0.14, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	l.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, 24)
	l.grow_horizontal = {Control.PRESET_BOTTOM_RIGHT: Control.GROW_DIRECTION_BEGIN}.get(corner, Control.GROW_DIRECTION_BOTH)
	return l
