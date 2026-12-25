extends Control
## Màn hình "Điều khiển": mỗi hành động trong Input Map một hàng, có ô bàn phím, ô tay cầm và nút về mặc định; dưới cùng là cài đặt tay cầm.
## Bấm vào ô rồi nhấn phím mới. Phím đang thuộc việc khác thì hỏi đổi chỗ hay hủy. Đổi xong là có tác dụng và lưu ngay (input/bindings.gd).

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const Bindings := preload("res://input/bindings.gd")
const Wheel := preload("res://input/wheel.gd")

const COLUMNS := 3
const TITLE_WIDTH := 200
const KEYS_WIDTH := 176
const PAD_WIDTH := 146
const ROW_HEIGHT := 44
const FONT := 18
## Cần, cò phải đẩy quá mức này mới tính là người chơi chọn nó, và phải thả về dưới `REST` trước đã.
const PUSHED := 0.6
const REST := 0.3

## Ô đang chờ phím mới: {action, pad, cell}; rỗng là không chờ.
var listening := {}

var _page := VBoxContainer.new()
var _cells := {}
var _resets := {}
var _message := Look.label("", 21, Look.MUTED)
var _first: Button
var _show := {}
var _dialog: Control
var _before_dialog: Control
## Trục đang bị đẩy từ trước khi chờ, hoặc vừa được chọn: bỏ qua tới khi thả.
var _busy_axes := {}


## Mũi tên quay ngược, vẽ bằng nét vì phông chữ của game không có ký hiệu này.
class ResetButton:
	extends Button

	func _init(what: String) -> void:
		name = "reset_" + what
		theme_type_variation = "KeyButton"
		custom_minimum_size.x = 34
		tooltip_text = Texts.t("bind_reset")

	func _draw() -> void:
		var color := get_theme_color("font_disabled_color" if disabled else "font_color")
		if disabled:
			color.a = 0.25
		var c := size / 2.0
		draw_arc(c, 8.0, deg_to_rad(-140.0), deg_to_rad(130.0), 20, color, 2.5, true)
		var tip := c + Vector2.from_angle(deg_to_rad(-140.0)) * 8.0
		draw_colored_polygon(PackedVector2Array([tip + Vector2(-5, -4), tip + Vector2(6, -3), tip + Vector2(-2, 6)]), color)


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
	var panel := Look.panel(Color(Look.NAVY, 0.97), 28)
	center.add_child(panel)
	_page.add_theme_constant_override("separation", 10)
	panel.add_child(_page)
	_page.add_child(Look.label(Texts.t("controls"), 38))
	_message.name = "message"
	_page.add_child(_message)
	_build_rows()
	_build_pad_settings()
	_build_foot()
	refresh()
	_say("bind_help")
	Settings.changed.connect(_on_setting_changed)


func focus_first() -> void:
	_first.grab_focus()


## Viết lại chữ trên mọi ô theo Input Map.
func refresh() -> void:
	for key: Array in _cells:
		var cell: Button = _cells[key]
		var names := KeyGuide.names_of(key[0], key[1])
		cell.text = " • ".join(names).replace(" (phím phụ)", " phụ") if not names.is_empty() else KeyGuide.TEXT.unbound
		if key[0] in Bindings.LOCKED:
			cell.text = Texts.t("bind_locked") % cell.text
		cell.tooltip_text = cell.text
		cell.set_pressed_no_signal(false)
	for action: String in _resets:
		_resets[action].disabled = Bindings.is_default(action)
		_resets[action].queue_redraw()


func _build_rows() -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 26)
	_page.add_child(line)
	var sides: Array[VBoxContainer] = []
	var rows := []
	for i in COLUMNS:
		sides.append(VBoxContainer.new())
		sides[i].add_theme_constant_override("separation", 3)
		line.add_child(sides[i])
		rows.append(0)
	for group: Array in KeyGuide.all_groups():
		var shortest := rows.find(rows.min())
		rows[shortest] += group[1].size() + 1
		var head := Look.label(group[0], 22, Look.AMBER)
		sides[shortest].add_child(head)
		for action: String in group[1]:
			if InputMap.has_action(action):
				sides[shortest].add_child(_row(action))
	# F11 không nằm trong Input Map (autoload Settings nghe thẳng) nhưng người chơi cần biết là nó đã có chủ.
	var last := sides[rows.find(rows.min())]
	last.add_child(_line(Texts.t("fullscreen_key"), [_cell(Texts.t("bind_locked") % "F11", KEYS_WIDTH, true)]))


func _row(action: String) -> Control:
	var cells: Array[Control] = []
	for pad: bool in [false, true]:
		var cell := _cell("", PAD_WIDTH if pad else KEYS_WIDTH, action in Bindings.LOCKED)
		cell.name = "%s_%s" % [action, "pad" if pad else "keys"]
		cell.toggle_mode = true
		cell.pressed.connect(_listen.bind(action, pad, cell))
		_cells[[action, pad]] = cell
		cells.append(cell)
		if _first == null and not cell.disabled:
			_first = cell
	var back := ResetButton.new(action)
	back.pressed.connect(_ask_reset.bind(action))
	_resets[action] = back
	cells.append(back)
	return _line(KeyGuide.title_of(action), cells)


func _line(title: String, cells: Array) -> Control:
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = ROW_HEIGHT
	line.add_theme_constant_override("separation", 6)
	var label := Look.label(title, FONT)
	label.custom_minimum_size.x = TITLE_WIDTH
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_constant_override("line_spacing", -4)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(label)
	for cell: Control in cells:
		line.add_child(cell)
	return line


func _cell(text: String, width: int, locked: bool) -> Button:
	var b := Button.new()
	b.theme_type_variation = "KeyButton"
	b.custom_minimum_size.x = width
	b.text = text
	b.disabled = locked
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", FONT)
	return b


func _build_pad_settings() -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 18)
	_page.add_child(line)
	line.add_child(Look.label(Texts.t("section_pad"), 22, Look.AMBER))
	_slider(line, "pad_dead_zone", 0.01, func(v: float) -> String: return "%d%%" % roundi(v * 100.0))
	_slider(line, "pad_steer_curve", 0.1, func(v: float) -> String: return ("%.1f" % v).replace(".", ","))
	var rumble := Button.new()
	rumble.name = "pad_rumble"
	rumble.theme_type_variation = "ChoiceButton"
	rumble.toggle_mode = true
	rumble.add_theme_font_size_override("font_size", 20)
	rumble.custom_minimum_size.x = 170
	rumble.toggled.connect(func(on: bool) -> void: Settings.set_value("pad_rumble", on))
	line.add_child(rumble)
	_show.pad_rumble = func() -> void:
		rumble.set_pressed_no_signal(Settings.value("pad_rumble"))
		rumble.text = "%s: %s" % [Texts.t("pad_rumble"), Texts.t("on" if Settings.value("pad_rumble") else "off")]
	_show.pad_rumble.call()


func _slider(line: Control, key: String, step: float, written: Callable) -> void:
	line.add_child(Look.label(Texts.t(key), 20))
	var s := HSlider.new()
	s.name = key
	s.min_value = Settings.SCHEMA[key].min
	s.max_value = Settings.SCHEMA[key].max
	s.step = step
	s.custom_minimum_size.x = 190
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(s)
	var number := Look.label("", 20, Look.MUTED)
	number.custom_minimum_size.x = 54
	line.add_child(number)
	_show[key] = func() -> void:
		s.set_value_no_signal(Settings.value(key))
		number.text = written.call(Settings.value(key))
	_show[key].call()
	s.value_changed.connect(func(v: float) -> void: Settings.set_value(key, clampf(v, s.min_value, s.max_value)))


func _build_foot() -> void:
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 20)
	foot.alignment = BoxContainer.ALIGNMENT_END
	_page.add_child(foot)
	for item: String in ["wheel", "reset_all", "back"]:
		var button := Button.new()
		button.name = item
		button.text = Texts.t({"wheel": "wheel_open", "reset_all": "bind_reset_all"}.get(item, item))
		button.add_theme_font_size_override("font_size", 23)
		foot.add_child(button)
		if item == "back":
			button.theme_type_variation = "PrimaryButton"
			button.pressed.connect(chosen.emit.bind(item))
		elif item == "wheel":
			button.pressed.connect(chosen.emit.bind(item))
		else:
			button.pressed.connect(_ask.bind(Texts.t("bind_ask_reset_all"), "bind_reset", _reset_all))


func _on_setting_changed(key: String) -> void:
	if _show.has(key):
		_show[key].call()


func _say(key: String, values: Array = []) -> void:
	_message.text = Texts.t(key) % values
	_message.add_theme_color_override("font_color", Look.MUTED if key == "bind_help" else Look.AMBER)


# --- Chờ phím mới

func _listen(action: String, pad: bool, cell: Button) -> void:
	listening = {"action": action, "pad": pad, "cell": cell}
	cell.set_pressed_no_signal(true)
	cell.text = Texts.t("bind_waiting")
	_say("bind_press_pad" if pad else "bind_press_key", [KeyGuide.title_of(action)])
	_busy_axes.clear()
	for device in Input.get_connected_joypads():
		for index in JOY_AXIS_SDL_MAX:
			if absf(Input.get_joy_axis(device, index)) > REST:
				_busy_axes[[device, index]] = true


func _stop_listening() -> void:
	listening = {}
	refresh()


## Nhận phím trước mọi nút trong menu và trước phím tắt của game.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if Wheel.belongs(event):
		# Trục của vô lăng, nút của cần chữ H đã có việc, không gán được cho việc khác.
		_accept()
		return
	if _dialog:
		if event.is_pressed() and not event.is_echo() and _is_back(event):
			_accept()
			_close_dialog()
		return
	if event is InputEventJoypadMotion and _busy_axes.has([event.device, event.axis]):
		if absf(event.axis_value) < REST:
			_busy_axes.erase([event.device, event.axis])
		_accept()
		return
	if listening.is_empty():
		return
	if event is InputEventMouseButton and event.pressed:
		# Bấm chuột chỗ khác là thôi; cú bấm đó vẫn tới nút bên dưới.
		_stop_listening()
		_say("bind_help")
		return
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	_accept()
	if event is InputEventJoypadMotion:
		if absf(event.axis_value) < PUSHED or not listening.pad:
			return
		_busy_axes[[event.device, event.axis]] = true
	elif not event.pressed or event.is_echo():
		return
	elif _is_back(event) and (not event is InputEventJoypadButton or not listening.pad or event.button_index == JOY_BUTTON_START):
		_stop_listening()
		_say("bind_help")
		return
	if (event is InputEventKey) == listening.pad:
		return
	_choose(Bindings.code_of(event), event)


## Esc, Start, và nút B khi không chờ nút tay cầm.
func _is_back(event: InputEvent) -> bool:
	return event.is_action("pause") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B)


func _accept() -> void:
	get_viewport().set_input_as_handled()


func _choose(code: Variant, event: InputEvent) -> void:
	var action: String = listening.action
	var name_ := KeyGuide.key_name(Bindings.event_of(code)) if Bindings.event_of(code) else ""
	var fullscreen: bool = event is InputEventKey and event.alt_pressed and event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER]
	if fullscreen or Bindings._checked([code], code is String) == null:
		# Vẫn chờ để người chơi nhấn phím khác.
		_say("bind_reserved", [name_])
		return
	_stop_listening()
	var other := Bindings.owner_of(code, action)
	if other == "":
		_apply(Bindings.assign.bind(action, code))
	else:
		_ask(Texts.t("bind_ask_swap") % [name_, KeyGuide.title_of(other), KeyGuide.title_of(action)], "bind_swap", Bindings.assign.bind(action, code))


func _apply(change: Callable) -> void:
	change.call()
	Bindings.save()
	refresh()
	_say("bind_saved")


func _ask_reset(action: String) -> void:
	var others := Bindings.takes_from(action)
	if others.is_empty():
		_apply(Bindings.reset.bind(action))
		# Nút vừa bấm đã tắt, đưa khung chọn về ô bên cạnh cho người dùng tay cầm.
		_cells[[action, false]].grab_focus()
		return
	var names := ", ".join(others.map(func(a: String) -> String: return KeyGuide.title_of(a)))
	_ask(Texts.t("bind_ask_reset") % [KeyGuide.title_of(action), names], "bind_swap", Bindings.reset.bind(action))


func _reset_all() -> void:
	Bindings.reset_all()
	for key: String in ["pad_dead_zone", "pad_steer_curve", "pad_rumble"]:
		Settings.set_value(key, Settings.SCHEMA[key].default)


# --- Hộp hỏi

func _ask(question: String, yes: String, change: Callable) -> void:
	_before_dialog = get_viewport().gui_get_focus_owner()
	# Trang phía sau không nhận khung chọn, để phím mũi tên và D-pad chỉ đi giữa hai nút của hộp.
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	_dialog = ColorRect.new()
	_dialog.name = "dialog"
	_dialog.color = Color(0.02, 0.05, 0.1, 0.7)
	_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dialog)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog.add_child(center)
	var panel := Look.panel(Look.NAVY, 40)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 28)
	panel.add_child(column)
	var text := Look.label(question, 26)
	text.custom_minimum_size.x = 720
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(text)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 20)
	line.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(line)
	for item: String in ["cancel", "confirm"]:
		var button := Button.new()
		button.name = item
		button.text = Texts.t(yes if item == "confirm" else item)
		button.custom_minimum_size.x = 200
		line.add_child(button)
		if item == "confirm":
			button.theme_type_variation = "PrimaryButton"
			button.pressed.connect(func() -> void:
				_close_dialog()
				_apply(change))
			button.grab_focus()
		else:
			button.pressed.connect(_close_dialog)


func _close_dialog() -> void:
	_dialog.queue_free()
	_dialog = null
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	refresh()
	_say("bind_help")
	if is_instance_valid(_before_dialog):
		_before_dialog.grab_focus()
