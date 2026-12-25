extends Control
## Biển giới hạn tốc độ nhỏ trên HUD, hình như P.127. `kmh` là số đang hiện, 0 là không biết nên ẩn.

const SIZE := 84.0
const RING := Color("d0202a")
const FACE := Color("f4f7fb")
const INK := Color("16202e")

var kmh := 0:
	set(to):
		if to != kmh:
			kmh = to
			visible = to > 0
			queue_redraw()

var _font: Font = load("res://tex/font.ttf")


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(SIZE, SIZE)
	size_flags_vertical = Control.SIZE_SHRINK_END
	visible = false


func _draw() -> void:
	var middle := Vector2(SIZE, SIZE) / 2
	draw_circle(middle, SIZE / 2, RING, true, -1.0, true)
	draw_circle(middle, SIZE / 2 - 10.0, FACE, true, -1.0, true)
	var text := str(kmh)
	var n := 40 if kmh < 100 else 31
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	draw_string(_font, middle + Vector2(-width / 2, (_font.get_ascent(n) - _font.get_descent(n)) / 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, INK)
