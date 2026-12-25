extends Control
## Màn hình "Luật và biển báo" (V05-02), mở từ menu chính: tra luật theo ngày (ui/law_lookup.gd) và thư viện biển (ui/sign_library.gd).

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")
const LawLookup := preload("res://ui/law_lookup.gd")
const SignLibrary := preload("res://ui/sign_library.gd")

var lookup := LawLookup.new()
var signs := SignLibrary.new()
var _tabs := {}


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var back := PanelContainer.new()
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.add_theme_stylebox_override("panel", Look._box(Look.NAVY, Look.NAVY, 0, 0, 40, 30))
	add_child(back)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	back.add_child(column)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	column.add_child(head)
	head.add_child(Look.label(Texts.t("laws"), 40))
	var gap := Control.new()
	gap.custom_minimum_size.x = 30
	head.add_child(gap)
	var group := ButtonGroup.new()
	for tab: Array in [["law_tab", lookup], ["sign_tab", signs]]:
		var button := Button.new()
		button.name = tab[0]
		button.text = Texts.t(tab[0])
		button.theme_type_variation = "ChoiceButton"
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(show_tab.bind(tab[0]))
		head.add_child(button)
		_tabs[tab[0]] = [button, tab[1]]
		tab[1].size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(tab[1])
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(fill)
	var leave := MenuButton_.new("back", Texts.t("back"))
	leave.name = "back"
	leave.custom_minimum_size = Vector2(240, 0)
	leave.pressed.connect(chosen.emit.bind("back"))
	head.add_child(leave)
	show_tab("law_tab")


func show_tab(tab: String) -> void:
	for key: String in _tabs:
		_tabs[key][0].set_pressed_no_signal(key == tab)
		_tabs[key][1].visible = key == tab


func focus_first() -> void:
	for tab: Array in _tabs.values():
		if tab[1].visible:
			tab[0].grab_focus()
