extends Control
## Màn hình cài đặt. Mỗi hàng đọc và ghi thẳng vào autoload `Settings`; đổi là thấy ngay.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const Updater := preload("res://update/updater.gd")

const LABEL_WIDTH := 420
const GPU_INFO := "res://system/gpu_info.gd"
const CONTROL_WIDTH := 560

var _updater: Updater
var _column := VBoxContainer.new()
var _first: Control
var _check := Button.new()
var _check_status := Look.label("", 20, Look.MUTED)
## Cập nhật lại nút, thanh trượt khi giá trị đổi từ nơi khác (F11, khôi phục mặc định): khóa -> hàm.
var _show := {}


## `driver` là bộ lái đang cắm vào xe, hoặc null. Hàng nào bộ lái không hỗ trợ thì không hiện, để không có nút vô tác dụng.
func _init(updater: Updater, driver: Object) -> void:
	_updater = updater
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := Look.panel(Color(Look.NAVY, 0.97), 40)
	center.add_child(panel)
	_column.add_theme_constant_override("separation", 8)
	panel.add_child(_column)
	_column.add_child(Look.label(Texts.t("settings"), 42))

	_section("section_graphics")
	_choices("graphics", {"low": "low", "medium": "medium", "high": "high"})
	_choices("fullscreen", {true: "fullscreen_on", false: "fullscreen_off"})
	_switch("vsync")
	_choices("fps_limit", {"screen": "fps_screen", "30": "fps_30", "60": "fps_60", "120": "fps_120", "none": "fps_none"})
	var card := Look.label(gpu_name(), 22, Look.MUTED)
	card.name = "gpu"
	card.custom_minimum_size.x = CONTROL_WIDTH
	card.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row(Look.label(Texts.t("gpu"), 25), card)
	_section("section_audio")
	_slider("volume_master", 0.05)
	_slider("volume_car", 0.05)
	var steer := driver != null and "steer_sensitivity" in driver
	var gears := driver != null and "gear_assist" in driver
	if steer or gears:
		_section("section_driving")
	if steer:
		_slider("steer_sensitivity", 0.1)
	if gears:
		_switch("gear_assist")
	_section("section_update")
	_switch("check_updates")
	_check.text = Texts.t("check_now")
	_check.name = "check_now"
	_check.pressed.connect(updater.check.bind(true))
	_check_status.custom_minimum_size.x = CONTROL_WIDTH
	_check_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_check_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row(_check, _check_status)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	foot.alignment = BoxContainer.ALIGNMENT_END
	for item: String in ["reset", "back"]:
		var button := Button.new()
		button.name = item
		button.text = Texts.t(item)
		button.custom_minimum_size.x = 220
		foot.add_child(button)
		if item == "back":
			button.theme_type_variation = "PrimaryButton"
			button.pressed.connect(chosen.emit.bind(item))
		else:
			button.pressed.connect(Settings.reset)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	_column.add_child(gap)
	_column.add_child(foot)

	Settings.changed.connect(_on_setting_changed)
	updater.changed.connect(_show_check)
	_show_check()


## Tên card đang vẽ game. system/gpu_info.gd (V01-16) biết thêm đó là card rời hay tích hợp; chưa có file đó thì chỉ có tên.
static func gpu_name() -> String:
	var found := RenderingServer.get_video_adapter_name()
	if found == "":
		return Texts.t("gpu_unknown")
	if ResourceLoader.exists(GPU_INFO):
		var info: Dictionary = load(GPU_INFO).read()
		return "%s (%s)" % [info.name, info.kind_text]
	return found


func focus_first() -> void:
	_first.grab_focus()


func _on_setting_changed(key: String) -> void:
	if _show.has(key):
		_show[key].call()


func _show_check() -> void:
	var state := _updater.state
	_check.disabled = state not in [Updater.State.IDLE, Updater.State.CURRENT, Updater.State.AVAILABLE, Updater.State.FAILED]
	var text := ""
	match state:
		Updater.State.CHECKING:
			text = Texts.t("checking")
		Updater.State.CURRENT:
			text = Texts.t("up_to_date")
		Updater.State.AVAILABLE:
			text = Texts.t("new_version_hint") % _updater.version
		Updater.State.FAILED:
			text = Texts.update_error(_updater.error)
	_check_status.text = text


func _section(key: String) -> void:
	var l := Look.label(Texts.t(key), 24, Look.AMBER)
	l.custom_minimum_size.y = 40
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_column.add_child(l)


func _row(left: Control, right: Control) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 46
	row.add_theme_constant_override("separation", 24)
	left.custom_minimum_size.x = LABEL_WIDTH
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(left)
	row.add_child(right)
	_column.add_child(row)


func _switch(key: String) -> void:
	_choices(key, {true: "on", false: "off"})


## Dãy nút chọn một: giá trị -> khóa chữ.
func _choices(key: String, options: Dictionary) -> void:
	var line := HBoxContainer.new()
	line.custom_minimum_size.x = CONTROL_WIDTH
	line.add_theme_constant_override("separation", 10)
	var group := ButtonGroup.new()
	var buttons := {}
	for option: Variant in options:
		var b := Button.new()
		b.name = "%s_%s" % [key, option]
		b.theme_type_variation = "ChoiceButton"
		b.toggle_mode = true
		b.button_group = group
		b.text = Texts.t(options[option])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(Settings.set_value.bind(key, option))
		line.add_child(b)
		buttons[option] = b
		if key == "graphics" and option == Settings.value(key):
			_first = b
	_show[key] = func() -> void: buttons[Settings.value(key)].set_pressed_no_signal(true)
	_show[key].call()
	_row(Look.label(Texts.t(key), 25), line)


func _slider(key: String, step: float) -> void:
	var line := HBoxContainer.new()
	line.custom_minimum_size.x = CONTROL_WIDTH
	line.add_theme_constant_override("separation", 20)
	var s := HSlider.new()
	s.name = key
	s.min_value = Settings.SCHEMA[key].min
	s.max_value = Settings.SCHEMA[key].max
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var number := Look.label("", 23, Look.MUTED)
	number.custom_minimum_size.x = 76
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(s)
	line.add_child(number)
	_show[key] = func() -> void:
		s.set_value_no_signal(Settings.value(key))
		number.text = "%d%%" % roundi(Settings.value(key) * 100.0)
	_show[key].call()
	s.value_changed.connect(func(v: float) -> void: Settings.set_value(key, clampf(v, s.min_value, s.max_value)))
	_row(Look.label(Texts.t(key), 25), line)
