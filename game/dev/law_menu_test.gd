extends RefCounted
## Bảo vệ: V05-02 "Đổi ngày trong game thì áp đúng bản luật của ngày đó"; mục 29: quy định chưa đối chiếu không hiện mức phạt; mục 28: tìm biển.
## Màn hình "Luật và biển báo", do menu_test.gd gọi (`--menu-test law`). Hành vi bị sửa đổi lấy từ chính bảng luật, không ghi ở đây.

const Shell := preload("res://ui/shell.gd")
const Click := preload("res://dev/click.gd")
const SignLibrary := preload("res://ui/sign_library.gd")
const Library := preload("res://world/signs/library.gd")
const BEFORE := "2026-08-14"
const AFTER := "2026-08-15"
const CAR := "o_to_con"

var _test: Node
var _shell: Node
var _law: Object = ClassDB.instantiate("CarSmlLaw")


func _init(test: Node, shell: Node) -> void:
	_test = test
	_shell = shell


func run() -> void:
	_law.call("load")
	Click.on(_find("laws"))
	await _test._frames(2)
	_check("opens_from_the_main_menu", _shell.screens[-1] is Shell.LawMenu, true)
	_check("starts_at_the_machine_date", [Settings.value("law_date"), _menu().lookup._day.text], ["", _menu().lookup.date_text(Time.get_date_string_from_system())])
	await _law_follows_the_day()
	await _unverified_has_no_fine()
	await _keyboard()
	await _finds_signs()
	for tab: String in ["law_tab", "sign_tab"]:
		await _test._press_all(tab, func() -> void:
			if _shell.screens[-1] is not Shell.LawMenu:
				_shell.act("laws")
			# Giữa hai lần đổi luật thì mọi nút ngày đều bấm được.
			if Settings.law_day() != "2026-03-01":
				_pick_day("2026-03-01")
			_menu().show_tab(tab)
			# Bấm một nhóm thì danh sách ngắn lại; về Tất cả để còn đủ nút cho lần bấm sau.
			var all: Button = _menu().signs.find_child("group_all", true, false)
			if not all.button_pressed:
				all.button_pressed = true
				all.pressed.emit())
	Settings.set_value("law_date", "")


func _law_follows_the_day() -> void:
	var amended := ""
	for code: String in _law.call("behaviours", CAR):
		if amended == "" and _law.call("find", code, CAR, AFTER).rules.any(func(r: Dictionary) -> bool: return r.has("amendment")):
			amended = code
	await _press("law_" + amended)
	_check("one_row_is_selected", _menu().lookup._rows.values().filter(func(b: Button) -> bool: return b.button_pressed), [_find("law_" + amended)])
	# Tới ngày cần xem bằng chính các nút, từ ngày đổi luật.
	_pick_day("2026-08-16")
	await _press("day_back")
	_check("day_button", Settings.law_day(), AFTER)
	var after: String = _menu().lookup.pane.words()
	await _press("day_back")
	_check("day_button_again", Settings.law_day(), BEFORE)
	var before: String = _menu().lookup.pane.words()
	_check("amended_rule_changes", before != after, true)
	for pair: Array in [[BEFORE, before], [AFTER, after]]:
		var missing := []
		for r: Dictionary in _law.call("find", amended, CAR, pair[0]).rules:
			var wanted := [r.quote, r.source]
			if r.has("amendment"):
				wanted.append_array([r.amendment.quote, r.amendment.source])
			missing.append_array(wanted.filter(func(w: String) -> bool: return w not in pair[1]))
		_check("shows_the_law_of_%s" % pair[0], missing, [])
	await _press("change_on")
	_check("next_change_button", Settings.law_day(), AFTER)

	Settings.save()
	await _press("back")
	_shell.act("laws")
	await _test._frames(2)
	_check("day_is_kept", [_menu().lookup._day.text, Settings._read(Settings.FILE).law_date], ["15/08/2026", AFTER])
	_pick_day("2024-12-31")
	_check("no_data_is_told", [_find("no_data").text, _find("fine")], ["Không có dữ liệu cho ngày này (31/12/2024).", null])
	await _press("law_today")
	_check("back_to_the_machine_date", [Settings.value("law_date"), _find("law_today").disabled], ["", true])


func _unverified_has_no_fine() -> void:
	_pick_day(AFTER)
	var told := 0
	for code: String in _law.call("behaviours", CAR):
		var rules: Array = _law.call("find", code, CAR, AFTER).rules.filter(func(r: Dictionary) -> bool: return not r.verified)
		if rules.is_empty():
			continue
		told += 1
		_menu().lookup.pick(code)
		var words: String = _menu().lookup.pane.words()
		_check("unverified_is_marked_%s" % code, [rules.all(func(r: Dictionary) -> bool: return not r.has("penalty") and r.unverified in words), words.count("Chưa đối chiếu với văn bản gốc")], [true, rules.size()])
	_check("some_rows_are_unverified", told > 0, true)


## Đi vào khung chữ bằng mũi tên phải, cuộn bằng mũi tên xuống, Esc về menu.
func _keyboard() -> void:
	await _press("law_qua_toc_do")
	_find("law_qua_toc_do").grab_focus()
	await _test._press(KEY_RIGHT)
	var pane: ScrollContainer = _menu().lookup.pane
	await _test._press(KEY_DOWN)
	_check("keys_scroll_the_text", [pane.has_focus(), pane.scroll_vertical > 0], [true, true])
	await _test._press(KEY_ESCAPE)
	_check("escape_closes", _shell.screens, [_shell.main_menu] as Array[Node])
	_shell.act("laws")
	await _test._frames(2)


func _finds_signs() -> void:
	await _press("sign_tab")
	var signs: Control = _menu().signs
	for query: Array in [["P.123a", "P.123a"], ["p123a", "P.123a"], ["cấm rẽ trái", "P.123a"], ["cam re trai", "P.123a"], ["CẤM ĐI NGƯỢC", "P.102"], ["cam di nguoc", "P.102"]]:
		await _type(query[0])
		_check("finds_%s" % query[0], [_listed().has(query[1]), _listed().size() < 6, signs.code in _listed()], [true, true, true])
	await _type("cẩm rẽ trái")
	_check("wrong_marks_find_nothing", [_listed(), _find("nothing") != null], [[], true])
	await _type("")
	_check("empty_search_lists_all", _listed().size(), Library.codes().size())
	await _press("group_cam")
	_check("group_filter", _listed(), Library.codes().filter(func(c: String) -> bool: return Library.sign_of(c).category == "cam"))
	await _press("group_all")
	# Từng biển: đủ nội dung, có hình, nói đúng tình trạng đối chiếu.
	var bad := []
	for code: String in Library.codes():
		var s := Library.sign_of(code)
		signs.code = code
		signs.show_sign()
		var words: String = signs.pane.words()
		var picture: Control = signs.pane.column.get_child(1)
		if s.name not in words or s.legal_reference.article not in words or not picture._box.has_area():
			bad.append(code)
		elif (s.validation_status == "da_doi_chieu") == (_find("open_points") != null) or not s.unverified.all(func(u: String) -> bool: return SignLibrary.open_point(u) in words):
			bad.append(code)
	_check("every_sign_is_complete", bad, [])
	_check("open_points_are_in_vietnamese", SignLibrary.open_point("dimensions: x"), "Kích thước: x")


## Gõ vào ô tìm bằng phím, như người chơi.
func _type(text: String) -> void:
	var search: LineEdit = _menu().signs.search
	search.clear()
	search.text_changed.emit("")
	Click.on(search)
	for c in text:
		var e := InputEventKey.new()
		e.unicode = c.unicode_at(0)
		e.pressed = true
		_test.get_viewport().push_input(e)
	await _test._frames(1)


func _listed() -> Array:
	var texts: Array = _menu().signs._list.get_children().map(func(b: Button) -> String: return b.text)
	return Library.codes().filter(func(c: String) -> bool: return SignLibrary.title(Library.sign_of(c)) in texts)


func _pick_day(day: String) -> void:
	Settings.set_value("law_date", day)
	_menu().lookup.show_day()


func _press(button: String) -> void:
	var b := _find(button)
	for scroll: ScrollContainer in _menu().find_children("*", "ScrollContainer", true, false):
		if scroll.is_ancestor_of(b):
			scroll.ensure_control_visible(b)
			await _test._frames(2)
	Click.on(b)
	await _test._frames(2)


func _menu() -> Shell.LawMenu:
	return _shell.screens[-1]


func _find(node: String) -> Control:
	for c: Control in _shell.screens[-1].find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c.name == node or c.get("action") == node):
			return c
	return null


func _check(what: String, actual: Variant, expected: Variant) -> void:
	_test._check(what, actual, expected)
