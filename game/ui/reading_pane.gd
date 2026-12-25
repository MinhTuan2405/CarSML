extends ScrollContainer
## Khung chữ dài cuộn được: chuột lăn, hoặc chọn khung rồi dùng ↑ ↓ (phím, tay cầm). Hết chữ thì phím lại đi sang nút bên cạnh.

const Look := preload("res://ui/menu_theme.gd")

const STEP := 90
const LABEL_WIDTH := 220

var column := VBoxContainer.new()


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_ALL
	draw_focus_border = true
	add_theme_stylebox_override("focus", Look._box(Color.TRANSPARENT, Look.WHITE, 2, 10, 0, 0))
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(edge, 20)
	add_child(margin)
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)


func clear() -> void:
	for n: Node in column.get_children():
		column.remove_child(n)
		n.queue_free()
	scroll_vertical = 0


func add_text(text: String, size := 22, color := Look.WHITE) -> Label:
	var label := _wrapped(text, size, color)
	column.add_child(label)
	return label


## Một dòng "tên: nội dung"; nội dung rỗng thì bỏ qua. `key` là tên node, để bài thử tìm.
func add_field(key: String, title: String, text: String, color := Look.WHITE) -> void:
	if text == "":
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var head := _wrapped(title, 20, Look.MUTED)
	head.custom_minimum_size.x = LABEL_WIDTH
	head.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(head)
	var value := _wrapped(text, 21, color)
	value.name = key
	row.add_child(value)
	column.add_child(row)


func add_line() -> void:
	var line := ColorRect.new()
	line.color = Look.LINE
	line.custom_minimum_size.y = 2
	column.add_child(line)


## Mọi chữ đang hiện, để bài thử so.
func words() -> String:
	var out := PackedStringArray()
	for l: Label in column.find_children("*", "Label", true, false):
		out.append(l.text)
	return "\n".join(out)


static func _wrapped(text: String, size: int, color: Color) -> Label:
	var label := Look.label(text, size, color)
	# Địa chỉ web không có khoảng trắng nên phải ngắt được giữa chữ.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return label


func _gui_input(event: InputEvent) -> void:
	for way: Array in [["ui_down", STEP], ["ui_up", -STEP]]:
		if event.is_action_pressed(way[0], true):
			var before := scroll_vertical
			scroll_vertical += way[1]
			if scroll_vertical != before:
				accept_event()
