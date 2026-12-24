extends Control
## Bảng phím tạm, chỉ dùng khi chưa có ui/key_guide.gd (V01-08): các phím viết sẵn trong player/keyboard.gd hiện tại, cộng
## các hành động trong Input Map. Có key_guide.gd rồi thì xóa file này.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const FIXED := [
	["Ga", "W, ↑"], ["Phanh", "S, ↓"], ["Lái trái", "A, ←"], ["Lái phải", "D, →"], ["Phanh tay (giữ)", "Phím cách"],
	["Số P, R, N, D", "1, 2, 3, 4"], ["Về điểm đầu", "Enter"], ["Toàn màn hình hoặc cửa sổ", "F11"],
]
const NAMES := {"pause": "Tạm dừng"}

var _back := Button.new()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := Look.panel()
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	panel.add_child(column)
	column.add_child(Look.label(Texts.t("keys"), 42))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 80)
	grid.add_theme_constant_override("v_separation", 14)
	column.add_child(grid)
	var rows := FIXED.duplicate()
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			var keys := PackedStringArray()
			for e in InputMap.action_get_events(action):
				keys.append(OS.get_keycode_string(e.physical_keycode) if e is InputEventKey else e.as_text())
			rows.append([NAMES.get(String(action), String(action)), ", ".join(keys)])
	for row: Array in rows:
		grid.add_child(Look.label(row[0], 25))
		grid.add_child(Look.label(row[1], 25, Look.AMBER))
	_back.name = "back"
	_back.text = Texts.t("back")
	_back.theme_type_variation = "PrimaryButton"
	_back.size_flags_horizontal = Control.SIZE_SHRINK_END
	_back.pressed.connect(chosen.emit.bind("back"))
	column.add_child(_back)


func focus_first() -> void:
	_back.grab_focus()
