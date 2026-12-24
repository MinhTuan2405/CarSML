extends Control
## Chỉ dẫn kế trên HUD khi nhìn từ sau xe: mũi tên và khoảng cách, nằm trên dòng tốc độ. Cùng nội dung với màn hình GPS trong xe.

const TurnArrow := preload("res://ui/turn_arrow.gd")
const Texts := preload("res://ui/texts.gd")
const NAVY := Color(0.06, 0.1, 0.15, 0.82)
const AMBER := Color("f2a71b")
const HEIGHT := 84.0
## Cạnh dưới cách đáy màn hình chừng này, vừa trên dòng tốc độ.
const ABOVE := 178.0
const EDGE := 24.0

## player/gps.gd, main.gd gán.
var gps: Node3D
## Chữ đang hiện, để test đọc.
var text := ""

var _font: Font = load("res://tex/font.ttf")
var _move := {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = EDGE
	offset_top = -ABOVE - HEIGHT
	offset_bottom = -ABOVE
	offset_right = EDGE


func refresh(on: bool) -> void:
	var now: Dictionary = gps.content() if on and gps else {"mode": "off"}
	visible = now.mode not in ["off", "map"]
	if not visible:
		return
	show_content(now)


func show_content(now: Dictionary) -> void:
	var move: Dictionary = now.move if now.mode == "guide" else ({"kind": "arrive"} if now.mode == "arrived" else {})
	var words: String = now.distance if now.mode == "guide" else Texts.t({"busy": "gps_recalculating", "no_way": "gps_no_way", "off_road": "gps_off_road", "arrived": "gps_arrived"}[now.mode])
	if words == text and move == _move:
		return
	text = words
	_move = move
	offset_right = EDGE + _text_left() + _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _text_size()).x + 24.0
	queue_redraw()


func _text_left() -> float:
	return 24.0 if _move.is_empty() else 92.0


func _text_size() -> int:
	return 32 if _move.is_empty() else 44


func _draw() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = NAVY
	box.set_corner_radius_all(12)
	draw_style_box(box, Rect2(Vector2.ZERO, size))
	if not _move.is_empty():
		TurnArrow.draw(self, Vector2(46, size.y / 2), 30, _move, AMBER)
	var n := _text_size()
	draw_string(_font, Vector2(_text_left(), (size.y + _font.get_ascent(n) - _font.get_descent(n)) / 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, Color.WHITE)
