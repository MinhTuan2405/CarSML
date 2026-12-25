extends Control
## Kết quả một lượt tập: đạt hay trượt, vì sao, rồi tập lại, sang bài kế, về danh sách.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")
const LessonRun := preload("res://lessons/lesson_run.gd")

const WIDTH := 620
const PASSED := Color("7fe3a1")

var _first: Button


func _init(run: LessonRun) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.35)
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
	var good := run.result == "passed"
	var title := ""
	for info: Dictionary in LessonRun.all():
		if info.id == run.id:
			title = info.get("title", run.id)
	column.add_child(Look.label(title, 24, Look.MUTED))
	column.add_child(Look.label(Texts.t("lesson_result_passed" if good else "lesson_result_failed"), 60, PASSED if good else Look.RED))
	var seconds := int(run.seconds())
	var why := Look.label(Texts.t("lesson_time") % [seconds / 60, seconds % 60] if good else LessonRun.fault_text(run.fault), 26)
	why.name = "why"
	why.custom_minimum_size.x = WIDTH
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(why)
	var items := ["lesson_again", "lesson_next", "lesson_list"]
	# Hết bài thì không bày nút sang bài kế.
	if LessonRun.after(run.id).is_empty():
		items.erase("lesson_next")
	var main: String = "lesson_next" if good and "lesson_next" in items else "lesson_again"
	for item: String in items:
		var button := MenuButton_.new(item, Texts.t(item), item == main)
		button.name = item
		button.pressed.connect(chosen.emit.bind(item))
		column.add_child(button)
		if item == main:
			_first = button


func focus_first() -> void:
	_first.grab_focus()
