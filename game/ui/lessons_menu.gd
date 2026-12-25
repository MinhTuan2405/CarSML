extends Control
## Màn hình "Học lái": mọi bài trong `data/lessons/`, bài nào đã đạt. Bấm một bài là vào tập; shell đọc `picked` (việc `lesson`).

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")
const LessonRun := preload("res://lessons/lesson_run.gd")
const Progress := preload("res://lessons/progress.gd")

const WIDTH := 1180
const PASSED := Color("7fe3a1")

## Bài vừa bấm, một mục của `LessonRun.all()`.
var picked := {}

var _first: Button


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := Look.panel(Color(Look.NAVY, 0.96), 40)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = WIDTH
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	column.add_child(Look.label(Texts.t("lessons"), 44))
	column.add_child(_line(Texts.t("lessons_about"), 22, Look.MUTED))
	var passed := Progress.passed()
	var list := LessonRun.all()
	for i in list.size():
		var button := _card(i + 1, list[i], list[i].id in passed)
		column.add_child(button)
		# Đứng sẵn ở bài đầu tiên chưa đạt.
		if not button.disabled and (_first == null or (_first.get_meta("passed") and not button.get_meta("passed"))):
			_first = button
	column.add_child(_line(Texts.t("lessons_note"), 20, Look.MUTED))
	var back := MenuButton_.new("back", Texts.t("back"))
	back.name = "back"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(chosen.emit.bind("back"))
	column.add_child(back)
	if _first == null:
		_first = back


func focus_first() -> void:
	_first.grab_focus()


## Một bài: số, tên, mục tiêu, hộp số, đã đạt hay chưa.
func _card(number: int, info: Dictionary, done: bool) -> Button:
	var button := Button.new()
	button.name = "lesson_" + info.id
	button.theme_type_variation = "RouteButton"
	button.disabled = info.has("error")
	button.set_meta("passed", done)
	button.custom_minimum_size.y = 108
	button.pressed.connect(func() -> void:
		picked = info
		chosen.emit("lesson"))
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 14)
	row.add_theme_constant_override("separation", 20)
	button.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	var state := VBoxContainer.new()
	state.custom_minimum_size.x = 150
	state.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(state)
	if button.disabled:
		words.add_child(Look.label("%d.  %s" % [number, info.id], 26))
		words.add_child(_line(Texts.t("lesson_bad"), 20, Look.RED))
		print("[LESSON] %s: %s" % [info.id, info.error])
	else:
		words.add_child(Look.label("%d.  %s" % [number, info.title], 26))
		words.add_child(_line(info.objective, 20, Look.MUTED))
		state.add_child(_right(Texts.t("lesson_passed" if done else "lesson_not_passed"), PASSED if done else Look.AMBER))
		state.add_child(_right(Texts.t("lesson_manual" if info.manual else "lesson_auto"), Look.MUTED))
	for c: Control in button.find_children("*", "Control", true, false):
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return button


static func _line(text: String, size: int, color: Color) -> Label:
	var l := Look.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func _right(text: String, color: Color) -> Label:
	var l := Look.label(text, 20, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l
