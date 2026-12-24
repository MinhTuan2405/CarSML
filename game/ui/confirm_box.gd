extends Control
## Hộp hỏi lại trước một việc không lấy lại được. Khung chọn đứng sẵn ở "Quay lại" để lỡ tay bấm tiếp cũng không mất gì.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")

const WIDTH := 620

var _back: Button


## `action` là việc sẽ làm khi đồng ý, chữ của nút lấy theo khóa đó trong texts.gd.
func _init(title: String, question: String, action: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := Look.panel()
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	panel.add_child(column)
	column.add_child(Look.label(title, 40))
	var text := Look.label(question, 24, Look.MUTED)
	text.custom_minimum_size.x = WIDTH
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(text)
	for item: String in [action, "back"]:
		var button := MenuButton_.new(item, Texts.t(item), item == "back")
		button.pressed.connect(chosen.emit.bind(item))
		column.add_child(button)
		_back = button


func focus_first() -> void:
	_back.grab_focus()
