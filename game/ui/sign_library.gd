extends VBoxContainer
## Thư viện biển: tìm theo mã hoặc tên, lọc theo nhóm, xem hình và nội dung từng biển. Mọi nội dung lấy từ `data/signs/`.

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const ReadingPane := preload("res://ui/reading_pane.gd")
const SignPicture := preload("res://ui/sign_picture.gd")
const Library := preload("res://world/signs/library.gd")

const LIST_WIDTH := 600
const PICTURE := 260
const ALL := "all"
const GROUPS := [ALL, "cam", "nguy_hiem", "hieu_lenh", "chi_dan", "cao_toc", "phu"]
## Biển tên phố là mã riêng của trò chơi.
const NO_CODE := "TEN_PHO"
const NUMBERS := "signs/standard_numbers.json"
## Chữ thường không dấu -> các chữ có dấu của nó.
const MARKED := {
	"a": "àáảãạăằắẳẵặâầấẩẫậ", "e": "èéẻẽẹêềếểễệ", "i": "ìíỉĩị", "o": "òóỏõọôồốổỗộơờớởỡợ", "u": "ùúủũụưừứửữự", "y": "ỳýỷỹỵ", "d": "đ",
}

static var _plain := {}

var code := ""
var group := ALL
var search := LineEdit.new()
var pane := ReadingPane.new()

var _list := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _count := Look.label("", 20, Look.MUTED)


func _init() -> void:
	add_theme_constant_override("separation", 14)
	var about := Look.label(coverage(), 20, Look.AMBER)
	about.name = "coverage"
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(about)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 10)
	add_child(row)
	_build_search()
	row.add_child(search)
	var choices := ButtonGroup.new()
	for g: String in GROUPS:
		var button := Button.new()
		button.name = "group_" + g
		button.text = Texts.t("group_" + g)
		button.theme_type_variation = "ChoiceButton"
		button.add_theme_font_size_override("font_size", 22)
		button.toggle_mode = true
		button.button_group = choices
		button.button_pressed = g == group
		button.pressed.connect(func() -> void:
			group = g
			refresh())
		row.add_child(button)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 20)
	add_child(columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = LIST_WIDTH
	columns.add_child(left)
	left.add_child(_count)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	left.add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(edge, 8)
	_scroll.add_child(margin)
	_list.add_theme_constant_override("separation", 8)
	margin.add_child(_list)
	columns.add_child(pane)
	refresh()


## Chữ thường, bỏ dấu.
static func fold(text: String) -> String:
	if _plain.is_empty():
		for plain: String in MARKED:
			for c: String in MARKED[plain]:
				_plain[c] = plain
	var out := ""
	for c in text.to_lower():
		# Dấu rời, khi máy gõ chữ ở dạng tách dấu.
		if c.unicode_at(0) < 0x300 or c.unicode_at(0) > 0x36f:
			out += _plain.get(c, c)
	return out


## Mỗi từ của `query` là một phần của mã (có chấm hay không), hoặc phần đầu của một từ trong tên. Từ gõ có dấu phải đúng dấu.
static func matches(sign: Dictionary, query: String) -> bool:
	var sign_code := "" if sign.code == NO_CODE else fold(sign.code).replace(".", "")
	for word: String in _words(query):
		if sign_code != "" and word.replace(".", "") in sign_code:
			continue
		var marked := word != fold(word) and not _has_loose_mark(word)
		var wanted := word if marked else fold(word)
		var found := false
		for part: String in _words(sign.name if marked else fold(sign.name)):
			found = found or part.begins_with(wanted)
		if not found:
			return false
	return true


static func _words(text: String) -> PackedStringArray:
	var clean := text.to_lower()
	for c in "(),/\"“”-":
		clean = clean.replace(c, " ")
	var out := PackedStringArray()
	for word: String in clean.split(" ", false):
		if word.replace(".", "") != "":
			out.append(word)
	return out


static func _has_loose_mark(word: String) -> bool:
	for c in word:
		if c.unicode_at(0) >= 0x300 and c.unicode_at(0) <= 0x36f:
			return true
	return false


## Thư viện có bao nhiêu biển so với quy chuẩn, đếm từ dữ liệu.
static func coverage() -> String:
	var standard: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Library.RoadPath.data_dir().path_join(NUMBERS)))
	var numbers := {}
	for n: float in standard.numbers:
		numbers[int(n)] = false
	var checked := 0
	for c: String in Library.codes():
		checked += int(Library.sign_of(c).validation_status == "da_doi_chieu")
		var number := int(c.get_slice(".", 1).left(3)) if "." in c else 0
		if numbers.has(number):
			numbers[number] = true
	var done: int = numbers.values().count(true)
	var total := Library.codes().size()
	return Texts.t("sign_coverage") % [total, done, numbers.size(), standard.document, numbers.size() - done, checked, total - checked]


static func title(sign: Dictionary) -> String:
	return sign.name if sign.code == NO_CODE else "%s  %s" % [sign.code, sign.name]


## "dimensions: bề rộng..." thành "Kích thước: bề rộng...".
static func open_point(point: String) -> String:
	var field := "field_" + point.get_slice(":", 0)
	return Texts.t(field) + point.substr(point.find(":")) if Texts.TABLES[Texts.language].has(field) else point


func _build_search() -> void:
	search.name = "search"
	search.placeholder_text = Texts.t("sign_search")
	search.clear_button_enabled = true
	search.max_length = 60
	search.custom_minimum_size.x = 520
	search.add_theme_font_size_override("font_size", 24)
	search.add_theme_color_override("font_color", Look.WHITE)
	search.add_theme_color_override("font_placeholder_color", Look.MUTED)
	search.add_theme_stylebox_override("normal", Look._box(Look.NAVY_LIGHT, Look.LINE, 2, 6, 18, 8))
	search.add_theme_stylebox_override("focus", Look._focus(8))
	search.text_changed.connect(func(_text: String) -> void: refresh())


## Dựng lại danh sách theo ô tìm và nhóm. Biển đang xem không còn trong danh sách thì xem biển đầu tiên.
func refresh() -> void:
	for n: Node in _list.get_children():
		_list.remove_child(n)
		n.queue_free()
	_scroll.scroll_vertical = 0
	var found: Array[Dictionary] = []
	for c: String in Library.codes():
		var sign := Library.sign_of(c)
		if group in [ALL, sign.category] and matches(sign, search.text):
			found.append(sign)
	_count.text = Texts.t("sign_count") % [found.size(), Library.codes().size()]
	if not found.any(func(s: Dictionary) -> bool: return s.code == code):
		code = found[0].code if not found.is_empty() else ""
	var choices := ButtonGroup.new()
	for sign: Dictionary in found:
		_list.add_child(_row(sign, choices))
	show_sign()


func _row(sign: Dictionary, choices: ButtonGroup) -> Button:
	var button := Button.new()
	button.name = "sign_" + String(sign.code).replace(".", "_")
	button.text = title(sign)
	button.theme_type_variation = "RouteButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.add_theme_font_size_override("font_size", 22)
	button.toggle_mode = true
	button.button_group = choices
	button.button_pressed = sign.code == code
	button.pressed.connect(func() -> void:
		code = sign.code
		show_sign())
	return button


func show_sign() -> void:
	pane.clear()
	if code == "":
		pane.add_text(Texts.t("sign_none"), 26).name = "nothing"
		return
	var s := Library.sign_of(code)
	pane.add_text(title(s), 30, Look.AMBER)
	var picture := SignPicture.new(PICTURE)
	picture.show_sign(code)
	pane.column.add_child(picture)
	if s.has("layout"):
		pane.add_text(Texts.t("sign_sample"), 20, Look.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pane.add_field("meaning", Texts.t("sign_meaning"), Texts.t("meaning_" + s.category) % s.name)
	pane.add_field("symbol", Texts.t("sign_symbol"), s.symbol)
	pane.add_field("area", Texts.t("sign_area"), "%s. %s." % [s.effective_area, s.effective_direction])
	pane.add_field("who", Texts.t("sign_who"), "%s. %s. %s." % [s.vehicle_applicability, s.lane_applicability, s.time_applicability])
	pane.add_field("place", Texts.t("sign_place"), s.placement.rule)
	pane.add_field("extra_signs", Texts.t("sign_extra"), ", ".join(s.supplementary))
	var legal: Dictionary = s.legal_reference
	pane.add_field("legal", Texts.t("law_source"), "%s. %s." % [legal.document, legal.article])
	pane.add_field("figure", Texts.t("sign_figure"), legal.figure)
	if s.validation_status == "da_doi_chieu":
		pane.add_field("status", Texts.t("law_status"), Texts.t("sign_verified"))
	else:
		pane.add_field("status", Texts.t("law_status"), Texts.t("sign_open"), Look.RED)
		pane.add_field("open_points", Texts.t("sign_open_points"), "\n".join(PackedStringArray(s.unverified.map(open_point))), Look.RED)
