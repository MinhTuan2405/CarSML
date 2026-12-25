extends Control
## Màn hình "Vô lăng, bàn đạp, cần số" (V06-04), mở từ màn hình Điều khiển. Mỗi việc một hàng: đang lấy từ đâu, thanh hiện số đang đọc, nút Cân chỉnh,
## các thanh trượt. Cân chỉnh là làm động tác thật (input/wheel_capture.gd tự nhận trục và chiều); xong việc nào lưu việc đó, bỏ dở thì
## không lưu gì (input/wheel_profiles.gd).

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const Profiles := preload("res://input/wheel_profiles.gd")
const Capture := preload("res://input/wheel_capture.gd")
const Wheel := preload("res://input/wheel.gd")

const FONT := 20
const NAME_WIDTH := 110
const FROM_WIDTH := 330
const BAR := Vector2(250, 24)
const SLIDER_WIDTH := 150
const NUMBER_WIDTH := 66
const STEPS := {"range": 10.0, "dead": 0.5, "sensitivity": 0.05, "dead_start": 0.01, "dead_end": 0.01, "curve": 0.1}

## Việc đang cân chỉnh, null là không.
var capture: Capture

var _page := VBoxContainer.new()
var _message := Look.label("", 22, Look.MUTED)
var _devices := Look.label("", FONT, Look.WHITE)
var _rows := {}
var _gears := {}
var _clear_gears: Button
var _asking: Control
var _reset: Button


## Số đang đọc: vô lăng tô từ giữa ra, bàn đạp tô từ trái sang.
class Bar:
	extends Control

	var value := 0.0:
		set(to):
			if to != value:
				value = to
				queue_redraw()
	var from_middle := false

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Look.NAVY_LIGHT)
		var zero := size.x / 2.0 if from_middle else 0.0
		var length := value * (size.x - zero)
		draw_rect(Rect2(zero + minf(length, 0.0), 0, absf(length), size.y), Look.AMBER)
		if from_middle:
			draw_line(Vector2(zero, 0), Vector2(zero, size.y), Look.WHITE, 2.0)
		draw_rect(Rect2(Vector2.ZERO, size), Look.LINE, false, 1.0)


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := Look.panel(Color(Look.NAVY, 0.97), 36)
	center.add_child(panel)
	_page.add_theme_constant_override("separation", 16)
	panel.add_child(_page)
	_page.add_child(Look.label(Texts.t("wheel_title"), 38))
	_message.name = "message"
	_page.add_child(_message)
	_devices.name = "devices"
	_devices.custom_minimum_size.x = 1500
	_devices.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_page.add_child(_devices)
	for role: String in ["steer"] + Profiles.PEDALS:
		_page.add_child(_row(role))
	_page.add_child(_gear_row())
	var help := Look.label(Texts.t("wheel_gears_help"), FONT, Look.MUTED)
	_page.add_child(help)
	var limits := Look.label(Texts.t("wheel_limits"), FONT, Look.AMBER)
	limits.name = "limits"
	_page.add_child(limits)
	_build_foot()
	_say("wheel_help")


func _ready() -> void:
	Input.joy_connection_changed.connect(_on_connection_changed)
	Profiles.refresh()
	refresh()


func focus_first() -> void:
	_rows.steer.button.grab_focus()


# --- Dựng

func _row(role: String) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	var title := Look.label(Texts.t("wheel_" + role), 24, Look.AMBER)
	title.custom_minimum_size.x = NAME_WIDTH
	line.add_child(title)
	var button := _button("calibrate_" + role, 160)
	button.pressed.connect(_on_calibrate.bind(role))
	line.add_child(button)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = FROM_WIDTH
	column.add_theme_constant_override("separation", 4)
	line.add_child(column)
	var from := Look.label("", 18, Look.MUTED)
	from.name = "from_" + role
	from.custom_minimum_size.x = FROM_WIDTH
	from.clip_text = true
	from.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(from)
	var reading := HBoxContainer.new()
	reading.add_theme_constant_override("separation", 10)
	column.add_child(reading)
	var bar := Bar.new()
	bar.name = "bar_" + role
	bar.custom_minimum_size = BAR
	bar.from_middle = role == "steer"
	reading.add_child(bar)
	var number := Look.label("", 18)
	number.custom_minimum_size.x = NUMBER_WIDTH
	reading.add_child(number)
	var sliders := {}
	var rules: Dictionary = Profiles.TUNING["steer" if role == "steer" else "pedal"]
	for key: String in rules:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		line.add_child(box)
		var head := Look.label("", 18, Look.MUTED)
		head.custom_minimum_size.x = SLIDER_WIDTH + NUMBER_WIDTH
		box.add_child(head)
		var s := HSlider.new()
		s.name = "%s_%s" % [role, key]
		s.min_value = rules[key][0]
		s.max_value = rules[key][1]
		s.step = STEPS[key]
		s.custom_minimum_size.x = SLIDER_WIDTH
		box.add_child(s)
		s.value_changed.connect(_on_tuned.bind(role, key))
		sliders[key] = [s, head]
	var clear := _button("clear_" + role, 150)
	clear.text = Texts.t("wheel_clear")
	clear.pressed.connect(_on_clear.bind(role))
	line.add_child(clear)
	_rows[role] = {"button": button, "from": from, "bar": bar, "number": number, "sliders": sliders, "clear": clear}
	return line


func _gear_row() -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	line.add_child(Look.label(Texts.t("wheel_gears"), 24, Look.AMBER))
	for gear: String in Profiles.GEARS:
		var b := _button("gear_" + gear, 156)
		b.toggle_mode = true
		b.pressed.connect(_on_calibrate.bind("gear_" + gear))
		line.add_child(b)
		_gears[gear] = b
	_clear_gears = _button("clear_gears", 150)
	_clear_gears.text = Texts.t("wheel_clear")
	_clear_gears.pressed.connect(_on_clear.bind("gears"))
	line.add_child(_clear_gears)
	return line


func _button(what: String, width: int) -> Button:
	var b := Button.new()
	b.name = what
	b.theme_type_variation = "KeyButton"
	b.custom_minimum_size = Vector2(width, 44)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", FONT)
	return b


func _build_foot() -> void:
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	foot.alignment = BoxContainer.ALIGNMENT_END
	_page.add_child(foot)
	_reset = Button.new()
	_reset.name = "reset"
	_reset.text = Texts.t("wheel_reset_all")
	_reset.pressed.connect(_ask_reset)
	foot.add_child(_reset)
	var back := Button.new()
	back.name = "back"
	back.text = Texts.t("back")
	back.theme_type_variation = "PrimaryButton"
	back.pressed.connect(chosen.emit.bind("back"))
	foot.add_child(back)
	for b: Button in [_reset, back]:
		b.add_theme_font_size_override("font_size", 23)


# --- Hiện

func refresh() -> void:
	var names := PackedStringArray()
	for device: int in Profiles.connected():
		names.append(Profiles.title_of(device))
	_devices.text = Texts.t("wheel_devices") % (", ".join(names) if not names.is_empty() else Texts.t("wheel_no_device"))
	var any := false
	for role: String in _rows:
		var row: Dictionary = _rows[role]
		var device := Profiles.holder(role)
		var part: Dictionary = Profiles.entry_of(device)[role] if device >= 0 else {}
		any = any or device >= 0
		row.from.text = Texts.t("wheel_at") % [part.axis + 1, Profiles.title_of(device)] if device >= 0 else Texts.t("wheel_none")
		row.from.tooltip_text = row.from.text
		row.clear.disabled = device < 0
		var mine := capture != null and capture.role == role
		row.button.text = Texts.t("wheel_next" if mine and role == "steer" else ("cancel" if mine else "wheel_calibrate"))
		for key: String in row.sliders:
			var s: HSlider = row.sliders[key][0]
			s.editable = device >= 0
			s.set_value_no_signal(part.get(key, Profiles.TUNING["steer" if role == "steer" else "pedal"][key][2]))
			row.sliders[key][1].text = "%s: %s" % [Texts.t("wheel_" + key), _written(key, s.value)]
	var shifter := Profiles.holder("gears")
	var gears: Dictionary = Profiles.entry_of(shifter).gears if shifter >= 0 else {}
	for gear: String in _gears:
		_gears[gear].text = "%s: %s" % [gear, Texts.t("wheel_button") % (gears[gear] + 1) if gears.has(gear) else "–"]
	_clear_gears.disabled = shifter < 0
	_reset.disabled = not any and shifter < 0


static func _written(key: String, v: float) -> String:
	match key:
		"range":
			return "%d°" % roundi(v)
		"dead":
			return ("%.1f°" % v).replace(".", ",")
		"dead_start", "dead_end":
			return "%d%%" % roundi(v * 100.0)
	return ("%.2f" % v).replace(".", ",")


func _say(key: String, values: Array = []) -> void:
	_message.text = Texts.t(key) % values
	_message.add_theme_color_override("font_color", Look.MUTED if key == "wheel_help" else Look.AMBER)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var angle := Profiles.angle()
	_rows.steer.number.text = "" if is_nan(angle) else "%d°" % roundi(angle)
	var device := Profiles.holder("steer")
	_rows.steer.bar.value = 0.0 if device < 0 else clampf(angle / (Profiles.entry_of(device).steer.range / 2.0), -1.0, 1.0)
	for role: String in Profiles.PEDALS:
		var down := Profiles.pedal(role)
		_rows[role].bar.value = down
		_rows[role].number.text = "%d%%" % roundi(down * 100.0) if Profiles.holder(role) >= 0 else ""
	var lever := Profiles.lever()
	for gear: String in _gears:
		_gears[gear].set_pressed_no_signal(gear == lever or (capture != null and capture.role == "gear_" + gear))
	if capture:
		capture.tick(delta)
		if capture.role == "steer":
			_rows.steer.button.disabled = not capture.ready()
		if not capture.found.is_empty():
			_take()


# --- Cân chỉnh

func _on_calibrate(role: String) -> void:
	if capture and capture.role == role:
		if role == "steer":
			capture.next()
			if capture.found.is_empty():
				_say("wheel_turn_right")
			else:
				_take()
		else:
			cancel()
		return
	_begin(role)


func _begin(role: String) -> void:
	_rows.steer.button.disabled = false
	capture = Capture.new(role)
	if role == "steer":
		_say("wheel_turn_left")
	elif role.begins_with("gear_"):
		_say("wheel_shift", [role.trim_prefix("gear_")])
	else:
		_say("wheel_press", [Texts.t("wheel_" + role).to_lower()])
	refresh()


func cancel() -> void:
	_stop()
	_say("wheel_cancelled")


func _stop() -> void:
	capture = null
	_rows.steer.button.disabled = false
	refresh()


func _take() -> void:
	var done := capture
	if done.role.begins_with("gear_"):
		Profiles.give_gear(done.device, done.role.trim_prefix("gear_"), done.found.button)
	else:
		var other := done.clash()
		if other != "":
			_begin(done.role)
			_say("wheel_clash", [Texts.t("wheel_" + other).to_lower()])
			return
		Profiles.give(done.device, done.role, done.found)
	_stop()
	_say("wheel_saved")


func _on_clear(role: String) -> void:
	_stop()
	Profiles.clear(role)
	refresh()
	focus_first()


func _on_tuned(to: float, role: String, key: String) -> void:
	Profiles.tune(role, key, to)
	refresh()


func _on_connection_changed(_device: int, _connected: bool) -> void:
	Profiles.refresh()
	# Thiết bị vừa đổi thì số đã ghi của lần cân chỉnh dở không còn tin được.
	if capture:
		cancel()
	refresh()


## Nhận trước mọi nút trong menu: đang cân chỉnh thì trục, nút của thiết bị không được bấm hộ nút nào.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	Profiles.note(event)
	if _asking:
		if event.is_pressed() and not event.is_echo() and event.is_action("pause"):
			_accept()
			_answer(false)
		return
	if capture and (event is InputEventJoypadMotion or event is InputEventJoypadButton):
		capture.feed(event)
		_accept()
	elif capture and event is InputEventKey and event.is_action_pressed("pause"):
		_accept()
		cancel()
	elif Wheel.belongs(event) or (event is InputEventJoypadMotion and not Input.is_joy_known(event.device)):
		_accept()


func _accept() -> void:
	get_viewport().set_input_as_handled()


# --- Về mặc định

func _ask_reset() -> void:
	_stop()
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_asking = ColorRect.new()
	_asking.name = "dialog"
	_asking.color = Color(0.02, 0.05, 0.1, 0.7)
	_asking.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_asking)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_asking.add_child(center)
	var panel := Look.panel(Look.NAVY, 40)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 28)
	panel.add_child(column)
	var text := Look.label(Texts.t("wheel_ask_reset"), 26)
	text.custom_minimum_size.x = 720
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(text)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 20)
	line.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(line)
	for yes: bool in [false, true]:
		var b := Button.new()
		b.name = "confirm" if yes else "cancel"
		b.text = Texts.t("wheel_reset_all" if yes else "cancel")
		b.theme_type_variation = "PrimaryButton" if yes else ""
		b.pressed.connect(_answer.bind(yes))
		line.add_child(b)
		if not yes:
			b.grab_focus()


func _answer(yes: bool) -> void:
	_asking.queue_free()
	_asking = null
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if yes:
		Profiles.clear_all()
	refresh()
	focus_first()
