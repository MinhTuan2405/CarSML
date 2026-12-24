extends Control
## Màn hình "Chỉnh ghế và gương": bảng ở bên phải, cảnh nhìn từ ghế lái vẫn hiện để thấy ngay kết quả. Chọn hàng nào thì tài xế
## nhìn về thứ đang chỉnh. Phím: lên xuống chọn hàng, trái phải chỉnh; chuột: kéo thanh trượt.
## Đóng thì lưu và trả camera về góc đang lái.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const Seat := preload("res://player/seat.gd")

const LABEL_WIDTH := 210
const SLIDER_WIDTH := 230
const NUMBER_WIDTH := 116
const EDGE := 32

## [tiêu đề, hướng quay đầu khi chỉnh (độ, dương là sang trái; cúi âm), các khóa]. Hướng chọn để gương nằm bên trái bảng.
const GROUPS := [
	["seat", Vector2(-5.7, -9.7), ["seat_height", "seat_forward", "seat_recline", "head_tilt"]],
	["mirror_left", Vector2(32.0, -6.0), ["GlassL_x", "GlassL_y"]],
	["mirror_center", Vector2(-40.0, 4.0), ["GlassC_x", "GlassC_y"]],
	["mirror_right", Vector2(-76.0, -6.0), ["GlassR_x", "GlassR_y"]],
]

var _seat: Seat
var _camera: Camera3D
var _mirrors: Node3D
var _first: Control
var _show: Array[Callable] = []


func _init(seat: Seat, world: Node3D) -> void:
	_seat = seat
	_camera = world.camera
	_mirrors = world.mirrors
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Look.theme()
	var side := HBoxContainer.new()
	side.set_anchors_preset(Control.PRESET_FULL_RECT)
	side.offset_right = -EDGE
	side.alignment = BoxContainer.ALIGNMENT_END
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(side)
	var panel := Look.panel(Color(Look.NAVY, 0.92), 28)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	column.add_child(Look.label(Texts.t("seat"), 34))
	for group: Array in GROUPS:
		column.add_child(Look.label(Texts.t("section_" + group[0]), 23, Look.AMBER))
		for key: String in group[2]:
			column.add_child(_row(key, group[1]))
	column.add_child(Look.label(Texts.t("seat_help"), 19, Look.MUTED))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	foot.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(foot)
	for item: String in ["reset", "back"]:
		var button := Button.new()
		button.name = item
		button.text = Texts.t("seat_reset" if item == "reset" else item)
		button.add_theme_font_size_override("font_size", 23)
		foot.add_child(button)
		if item == "back":
			button.theme_type_variation = "PrimaryButton"
			button.pressed.connect(chosen.emit.bind(item))
		else:
			button.pressed.connect(_seat.reset)
	_seat.changed.connect(_refresh)
	_refresh()
	tree_entered.connect(_begin)
	tree_exiting.connect(_end)


func focus_first() -> void:
	_first.grab_focus()


## Game đang dừng, nên phải cho riêng camera và gương chạy tiếp.
func _begin() -> void:
	_camera.fitting = true
	for n: Node in [_camera, _mirrors]:
		n.process_mode = Node.PROCESS_MODE_ALWAYS


func _end() -> void:
	_camera.fitting = false
	for n: Node in [_camera, _mirrors]:
		n.process_mode = Node.PROCESS_MODE_INHERIT
	_seat.save()


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("adjust_seat"):
		get_viewport().set_input_as_handled()
		chosen.emit("back")


func _refresh() -> void:
	for show_ in _show:
		show_.call()


func _row(key: String, aim: Vector2) -> Control:
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = 38
	line.add_theme_constant_override("separation", 14)
	var name_ := Look.label(Texts.t("mirror_" + key.right(1) if key.begins_with("Glass") else key), 22)
	name_.custom_minimum_size.x = LABEL_WIDTH
	line.add_child(name_)
	var s := HSlider.new()
	s.name = key
	s.min_value = Seat.RANGES[key].min
	s.max_value = Seat.RANGES[key].max
	s.step = Seat.RANGES[key].step
	s.custom_minimum_size.x = SLIDER_WIDTH
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(s)
	var number := Look.label("", 20, Look.MUTED)
	number.custom_minimum_size.x = NUMBER_WIDTH
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(number)
	_show.append(func() -> void:
		s.set_value_no_signal(_seat.values[key])
		number.text = text_of(key, _seat.values[key]))
	s.value_changed.connect(func(v: float) -> void:
		_seat.set_value(key, v)
		# Ghế dừng sớm hơn chỗ kéo thì con trượt cũng phải lùi về đó.
		_refresh())
	s.focus_entered.connect(func() -> void: _camera.fit_aim = aim)
	if _first == null:
		_first = s
	return line


## Số kèm chiều, ví dụ "3 cm lên", "2,5° phải".
static func text_of(key: String, value: float) -> String:
	if is_zero_approx(value):
		return Texts.t("seat_middle")
	var kind := "mirror_" + key.right(1) if key.begins_with("Glass") else key
	var size := "%d cm" % roundi(absf(value) * 100.0) if key in ["seat_height", "seat_forward"] else ("%s°" % String.num(absf(value), 1).trim_suffix(".0").replace(".", ","))
	return "%s %s" % [size, Texts.t(kind + ("_more" if value > 0.0 else "_less"))]
