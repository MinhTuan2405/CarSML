extends GridContainer
## Sáu nút chọn mức mật độ giao thông, đọc và ghi thẳng `Settings.density` (V04-04). Màn hình chọn tuyến và cài đặt dùng chung.

const Texts := preload("res://ui/texts.gd")
const KEY := "density"

var _buttons := {}


func _init(font_size := 20) -> void:
	columns = 3
	add_theme_constant_override("h_separation", 10)
	add_theme_constant_override("v_separation", 8)
	var group := ButtonGroup.new()
	for option: String in Settings.SCHEMA[KEY].options:
		var b := Button.new()
		b.name = "%s_%s" % [KEY, option]
		b.theme_type_variation = "ChoiceButton"
		b.toggle_mode = true
		b.button_group = group
		b.text = Texts.t("%s_%s" % [KEY, option])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", font_size)
		b.pressed.connect(Settings.set_value.bind(KEY, option))
		add_child(b)
		_buttons[option] = b
	refresh()


func refresh() -> void:
	_buttons[Settings.value(KEY)].set_pressed_no_signal(true)
