extends CanvasLayer
## Một câu nhắc ngắn phía dưới giữa màn hình, tự tắt sau vài giây. Nối tín hiệu `hint` của bàn phím vào `show_hint`.

const SECONDS := 3.0

var label := Label.new()

var _left := 0.0


func _ready() -> void:
	label.add_theme_font_override("font", load("res://tex/font.ttf"))
	label.add_theme_font_size_override("font_size", 32)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.11, 0.19, 0.88)
	box.border_color = Color("f2a71b")
	box.border_width_left = 6
	box.set_corner_radius_all(6)
	box.content_margin_left = 26
	box.content_margin_right = 26
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	label.add_theme_stylebox_override("normal", box)
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 0.72
	label.anchor_bottom = 0.72
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.visible = false
	add_child(label)


func show_hint(text: String) -> void:
	label.text = text
	label.reset_size()
	label.visible = true
	_left = SECONDS


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		label.visible = false
