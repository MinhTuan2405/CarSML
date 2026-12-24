extends Control
## Các dải chữ của màn hình GPS: trên là chỉ dẫn kế và gợi ý làn, dưới là quãng đường, thời gian còn lại, giờ đến. Nội dung do gps.gd đưa.
## Chữ to vì màn hình chỉ cao khoảng 220 điểm ảnh khi nhìn từ ghế lái ở 1080p.

const TurnArrow := preload("res://ui/turn_arrow.gd")
const Texts := preload("res://ui/texts.gd")

const TOP := 146.0
const LANES := 74.0
const BOTTOM := 82.0
## Viền màn hình của model che mép phải tới chừng này.
const RIGHT := 44.0
const NAVY := Color("0f1a26")
const AMBER := Color("f2a71b")
const MUTED := Color("8fa0b5")
## Chữ của các trạng thái không có chỉ dẫn.
const NOTES := {"busy": "gps_recalculating", "no_way": "gps_no_way", "off_road": "gps_off_road", "arrived": "gps_arrived"}

var _font: Font = load("res://tex/font.ttf")
var _now := {"mode": "off"}


func show_content(now: Dictionary) -> void:
	if now != _now:
		_now = now
		queue_redraw()


func _draw() -> void:
	if _now.mode in ["off", "map"]:
		return
	draw_rect(Rect2(0, 0, size.x, TOP), NAVY)
	if _now.mode == "guide":
		TurnArrow.draw(self, Vector2(76, TOP / 2), 54, _now.move, AMBER)
		_text(Rect2(150, 8, size.x - 150 - RIGHT, 76), _now.distance, 70, Color.WHITE)
		_text(Rect2(150, 84, size.x - 150 - RIGHT, 54), _now.street, 42, AMBER)
		if _now.lanes > 0:
			_draw_lanes()
	else:
		var color := Color("ff9c8a") if _now.mode in ["no_way", "off_road"] else AMBER
		var note := Texts.t(NOTES[_now.mode])
		if _now.mode == "arrived":
			TurnArrow.draw(self, Vector2(76, TOP / 2), 54, {"kind": "arrive"}, AMBER)
			_text(Rect2(150, 8, size.x - 150 - RIGHT, 76), note, 64, Color.WHITE)
			_text(Rect2(150, 84, size.x - 150 - RIGHT, 54), _now.street, 42, AMBER)
		else:
			_note(note, color)
	if _now.left != "":
		draw_rect(Rect2(0, size.y - BOTTOM, size.x, BOTTOM), NAVY)
		var row := Rect2(24, size.y - BOTTOM, size.x - 24 - RIGHT, BOTTOM)
		_text(row, _now.left, 42, Color.WHITE)
		_text(row, _now.clock, 42, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
		# Thời gian còn lại nằm giữa khoảng trống của hai số kia.
		var from := _font.get_string_size(_now.left, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x + 12
		var to := row.size.x - _font.get_string_size(_now.clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x - 12
		_text(Rect2(row.position + Vector2(from, 0), Vector2(to - from, BOTTOM)), _now.minutes, 38, MUTED.lightened(0.3), HORIZONTAL_ALIGNMENT_CENTER)


## Câu dài thì xuống hai dòng, chữ vẫn to.
func _note(text: String, color: Color) -> void:
	var font_size := 46
	var box := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 24 - RIGHT, font_size)
	var top := (TOP - box.y) / 2 + _font.get_ascent(font_size)
	draw_multiline_string(_font, Vector2(24, top), text, HORIZONTAL_ALIGNMENT_CENTER, size.x - 24 - RIGHT, font_size, 2, color)


## Các làn trước nút, từ trái sang phải; làn đi được thì sáng.
func _draw_lanes() -> void:
	draw_rect(Rect2(0, TOP, size.x, LANES), Color("1b2c40"))
	var count: int = _now.lanes
	var step := 92.0
	var left := size.x / 2 - count * step / 2
	for i in count:
		var good: bool = (i + 1) in _now.good
		var box := Rect2(left + i * step + 5, TOP + 6, step - 10, LANES - 12)
		draw_rect(box, AMBER if good else Color("2c4058"))
		TurnArrow.turn(self, box.get_center(), 25, _now.move.turn if good else "straight", Color("16202e") if good else MUTED)


## Một dòng chữ trong ô, canh giữa theo chiều cao; dài quá thì thu nhỏ, rồi cắt bằng dấu ba chấm.
func _text(box: Rect2, text: String, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	while font_size > 30 and _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > box.size.x:
		font_size -= 2
	var foot := box.position + Vector2(0, (box.size.y + _font.get_ascent(font_size) - _font.get_descent(font_size)) / 2)
	var line := TextLine.new()
	line.add_string(text, _font, font_size)
	line.width = box.size.x
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.alignment = align
	line.draw(get_canvas_item(), foot - Vector2(0, line.get_line_ascent()), color)
