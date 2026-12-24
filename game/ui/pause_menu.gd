extends Control
## Menu tạm dừng, nằm giữa màn hình trên cảnh lái đang đứng yên.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")

var _first: Button


## `note` là lý do game tự dừng, nếu có.
func _init(note := "") -> void:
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
	column.add_theme_constant_override("separation", 16)
	panel.add_child(column)
	column.add_child(Look.label(Texts.t("paused"), 44))
	if note != "":
		var why := Look.label(note, 22, Look.AMBER)
		why.name = "note"
		why.custom_minimum_size.x = 400
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(why)
	for item: String in ["resume", "restart", "seat", "settings", "keys", "main_menu", "quit"]:
		var button := MenuButton_.new(item, Texts.t(item), item == "resume")
		button.pressed.connect(chosen.emit.bind(item))
		column.add_child(button)
		if _first == null:
			_first = button


func focus_first() -> void:
	_first.grab_focus()
