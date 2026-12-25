extends VBoxContainer
## Tra luật: ngày áp dụng ở trên, danh sách hành vi bên trái, quy định đang hiệu lực của hành vi đang chọn bên phải. Mọi số tiền, điều khoản, câu trích
## lấy từ `CarSmlLaw`; ở đây chỉ trình bày.

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const ReadingPane := preload("res://ui/reading_pane.gd")

const VEHICLE := "o_to_con"
const LIST_WIDTH := 600
## [tên nút, số tháng, số ngày]
const EARLIER := [["year_back", -12, 0], ["month_back", -1, 0], ["day_back", 0, -1]]
const LATER := [["day_on", 0, 1], ["month_on", 1, 0], ["year_on", 12, 0]]

var behaviour := ""
var pane := ReadingPane.new()

var _law: RefCounted = ClassDB.instantiate("CarSmlLaw")
var _day := Look.label("", 28, Look.AMBER)
var _which := Look.label("", 20, Look.MUTED)
var _today: Button
## Mã hành vi -> nút của nó.
var _rows := {}
var _change_back: Button
var _change_on: Button


func _init() -> void:
	add_theme_constant_override("separation", 14)
	var problems: PackedStringArray = _law.call("load")
	_build_dates()
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	add_child(row)
	row.add_child(_build_list())
	row.add_child(pane)
	var foot := Look.label(Texts.t("law_disclaimer") % date_text(_law.call("checked_on")), 20, Look.MUTED)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(foot)
	if problems.is_empty():
		show_day()
	else:
		print("[LAW] bảng luật có lỗi: %s" % "; ".join(problems))
		foot.visible = false
		pane.add_text(Texts.t("law_broken"), 24, Look.RED)


## "2026-08-15" thành "15/08/2026".
static func date_text(day: String) -> String:
	var p := day.split("-")
	p.reverse()
	return "/".join(p)


## 4000000 thành "4.000.000".
static func money(vnd: int) -> String:
	var digits := str(vnd)
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += "."
		out += digits[i]
	return out


func _build_dates() -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 10)
	add_child(row)
	row.add_child(Look.label(Texts.t("law_day"), 24))
	for step: Array in EARLIER:
		row.add_child(_step_button(step))
	_day.name = "day"
	_day.custom_minimum_size.x = 170
	_day.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_day)
	for step: Array in LATER:
		row.add_child(_step_button(step))
	_change_back = _small_button("change_back", _to_change.bind(-1))
	_change_on = _small_button("change_on", _to_change.bind(1))
	_today = _small_button("law_today", _set_day.bind(""))
	for button: Button in [_change_back, _change_on, _today]:
		row.add_child(button)
	row.add_child(_which)


func _step_button(step: Array) -> Button:
	return _small_button(step[0], func() -> void: _set_day(_law.call("shift", Settings.law_day(), step[1], step[2])))


func _small_button(key: String, act: Callable) -> Button:
	var button := Button.new()
	button.name = key
	button.text = Texts.t(key)
	button.theme_type_variation = "KeyButton"
	button.add_theme_font_size_override("font_size", 21)
	button.pressed.connect(act)
	return button


func _set_day(day: String) -> void:
	Settings.set_value("law_date", day)
	show_day()


## Ngày luật đổi gần nhất, trước (-1) hay sau (1) ngày đang chọn; rỗng là không còn.
func _change(way: int) -> String:
	var found := ""
	for day: String in _law.call("days_of_change"):
		if way < 0 and day < Settings.law_day():
			found = day
		elif way > 0 and day > Settings.law_day() and found == "":
			found = day
	return found


func _to_change(way: int) -> void:
	_set_day(_change(way))


func _build_list() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = LIST_WIDTH
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	# Chừa lề để khung chọn bằng bàn phím không bị cắt.
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(edge, 8)
	scroll.add_child(margin)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	margin.add_child(list)
	var group := ButtonGroup.new()
	for code: String in _law.call("behaviours", VEHICLE):
		if behaviour == "":
			behaviour = code
		var button := Button.new()
		button.name = "law_" + code
		button.text = _title(code)
		button.theme_type_variation = "RouteButton"
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.add_theme_font_size_override("font_size", 22)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = code == behaviour
		button.pressed.connect(pick.bind(code))
		_rows[code] = button
		list.add_child(button)
	return scroll


## Tên ngắn của hành vi. Hành vi mới thêm vào dữ liệu mà chưa có tên ngắn thì lấy mô tả của quy định đầu tiên.
func _title(code: String) -> String:
	var key := "law_" + code
	if Texts.TABLES[Texts.language].has(key):
		return Texts.t(key)
	var found: Dictionary = _law.call("find", code, VEHICLE, _law.call("checked_on"))
	return found.rules[0].description if not found.rules.is_empty() else code


func pick(code: String) -> void:
	behaviour = code
	_rows[code].button_pressed = true
	show_day()


## Vẽ lại theo ngày và hành vi đang chọn.
func show_day() -> void:
	var day: String = Settings.law_day()
	var by_machine: bool = Settings.value("law_date") == ""
	_day.text = date_text(day)
	_which.text = Texts.t("law_by_machine" if by_machine else "law_by_player")
	for pair: Array in [[_today, by_machine], [_change_back, _change(-1) == ""], [_change_on, _change(1) == ""]]:
		pair[0].disabled = pair[1]
		pair[0].focus_mode = Control.FOCUS_NONE if pair[1] else Control.FOCUS_ALL
	pane.clear()
	pane.add_text(_title(behaviour), 32, Look.AMBER)
	var found: Dictionary = _law.call("find", behaviour, VEHICLE, day)
	if found.error != "":
		pane.add_text(Texts.t("law_no_data") % date_text(day), 24, Look.RED).name = "no_data"
		return
	if day > _law.call("checked_on"):
		pane.add_text(Texts.t("law_after_check") % date_text(_law.call("checked_on")), 21, Look.RED).name = "after_check"
	for i: int in found.rules.size():
		if i > 0:
			pane.add_line()
		_show_rule(found.rules[i])


func _show_rule(r: Dictionary) -> void:
	pane.add_text(r.description, 25)
	if not r.verified:
		pane.add_text(Texts.t("law_unverified"), 22, Look.RED)
		pane.add_field("why_unverified", Texts.t("law_why"), r.unverified, Look.RED)
	elif r.has("penalty"):
		var p: Dictionary = r.penalty
		pane.add_field("fine", Texts.t("law_fine"), Texts.t("law_fine_range") % [money(p.fine_min), money(p.fine_max)], Look.AMBER)
		var points := Texts.t("law_points_lost") % p.points if p.points > 0 else Texts.t("law_no_points")
		pane.add_field("points", Texts.t("law_points"), "%s (%s)" % [points, p.points_ref] if p.points_ref != "" else points, Look.AMBER)
		pane.add_field("extra", Texts.t("law_extra"), p.extra, Look.AMBER)
	else:
		pane.add_field("fine", Texts.t("law_fine"), Texts.t("law_rule_only"))
	pane.add_field("source", Texts.t("law_source"), r.source)
	if r.effective_from != "":
		var days := Texts.t("law_from") % date_text(r.effective_from) if r.effective_to == "" else Texts.t("law_from_to") % [date_text(r.effective_from), date_text(r.effective_to)]
		pane.add_field("effective", Texts.t("law_effective"), days)
	var amended: bool = r.has("amendment")
	if r.quote != "":
		pane.add_field("quote", Texts.t("law_first_quote" if amended else "law_quote"), "“%s”" % r.quote)
	pane.add_field("note", Texts.t("law_note"), r.note)
	if amended:
		var a: Dictionary = r.amendment
		pane.add_field("amendment", Texts.t("law_amendment"), "“%s”" % a.quote)
		pane.add_field("amendment_source", Texts.t("law_amended_by"), a.source)
		pane.add_field("two_quotes", "", Texts.t("law_two_quotes"), Look.MUTED)
	var reading := PackedStringArray()
	for line: String in [r.context, r.trigger, r.exceptions, r.amendment.effect if amended else ""]:
		if line != "":
			reading.append(line.trim_suffix(".") + ".")
	pane.add_field("reading", Texts.t("law_reading"), " ".join(reading), Look.MUTED)
	if r.verified:
		pane.add_field("status", Texts.t("law_status"), Texts.t("law_verified") % date_text(r.checked_on))
	pane.add_field("url", Texts.t("law_url"), r.url + ("\n" + r.amendment.url if amended and r.amendment.url != r.url else ""), Look.MUTED)
