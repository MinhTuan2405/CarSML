extends Control
## Màn hình "Chọn tuyến": bên trái là mọi tuyến khai trong data/roads/*.json (trừ mạng thử) và thông tin của tuyến đang chọn, bên phải là bản đồ.
## Chỉ hiện điều có trong dữ liệu hoặc tính được từ nó. Shell đọc `picked()` khi người chơi bấm "Bắt đầu hành trình" (việc `begin`).

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Texts := preload("res://ui/texts.gd")
const Distance := preload("res://ui/distance_text.gd")
const RoadPath := preload("res://world/road_path.gd")
const RoadMap := preload("res://ui/road_map.gd")
const RouteMap := preload("res://ui/route_map.gd")
const DensityChoice := preload("res://ui/density_choice.gd")

const WIDTH := 700
const LABEL_WIDTH := 210
## Mạng để thử và để đo, không bày cho người chơi. Chuyến đã lưu ở đó vẫn tiếp tục được; `--road`, `--test-roads` và bài thử menu thì vẫn hiện.
const TEST_ROADS := ["cao_toc_mau", "thu_chi_duong", "thu_nut_giao"]
const DEV_ARGS := ["--road", "--test-roads", "--menu-test", "--menu-shot"]

## Mỗi tuyến là một mục của `CarSmlRoads.route_cards` kèm `road` (tên file) và `net`; file có lỗi thì chỉ có `road` và `error`.
var cards: Array[Dictionary] = []
var selected := 0
## Đường đang chọn trong `choices` của tuyến.
var way := 0
var map := RouteMap.new()

var _begin: Button
var _info := GridContainer.new()
var _ways := VBoxContainer.new()
## Mật độ xe (V04-04); chỉ hiện ở mạng đường có xe theo mức.
var _density := VBoxContainer.new()
var _maps := {}


## Mở ra thì tuyến `road`, `route` được chọn sẵn, đi theo `segments` nếu đó là một trong các đường của nó.
func _init(road: String, route: String, segments := PackedStringArray()) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Look.theme()
	var args := OS.get_cmdline_user_args()
	for file in roads(DEV_ARGS.any(func(a: String) -> bool: return args.has(a))):
		cards.append_array(cards_of(file))
	for i in cards.size():
		if cards[i].road == road and cards[i].get("id") == route:
			selected = i
			for j in cards[i].choices.size():
				if cards[i].choices[j].segments == segments:
					way = j
	_build()
	_show_selected()


## Tên các file mạng đường, không có đuôi; `with_tests` là kể cả mạng thử.
static func roads(with_tests: bool) -> Array[String]:
	var out: Array[String] = []
	for file in DirAccess.get_files_at(RoadPath.data_dir().path_join("roads")):
		if file.get_extension() == "json" and (with_tests or not file.get_basename() in TEST_ROADS):
			out.append(file.get_basename())
	out.sort()
	return out


static func cards_of(road: String) -> Array[Dictionary]:
	var net: RefCounted = ClassDB.instantiate("CarSmlRoads")
	var problems: Array = net.call("load_file", road)
	if not problems.is_empty():
		print("[ROUTES] %s.json có lỗi: %s" % [road, problems[0]])
		return [{"road": road, "error": true}]
	var out: Array[Dictionary] = []
	for card: Dictionary in net.call("route_cards"):
		card.road = road
		card.net = net
		out.append(card)
	return out


## Tuyến đang chọn: `road`, `route`, `segments` (rỗng là đi đúng tuyến trong file).
func picked() -> Dictionary:
	var card := cards[selected]
	return {"road": card.road, "route": card.id, "segments": card.choices[way].segments if way > 0 else PackedStringArray()}


func focus_first() -> void:
	(_begin if not _begin.disabled else find_child("back", true, false)).grab_focus()


func _build() -> void:
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	var side := PanelContainer.new()
	side.custom_minimum_size.x = WIDTH
	var back := StyleBoxFlat.new()
	back.bg_color = Look.NAVY
	back.border_color = Look.LINE
	back.border_width_right = 1
	back.set_content_margin_all(40)
	side.add_theme_stylebox_override("panel", back)
	row.add_child(side)
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(map)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	side.add_child(column)
	column.add_child(Look.label(Texts.t("choose_route"), 44))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	# Chừa lề để khung chọn bằng bàn phím không bị cắt.
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edge: String in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(edge, 8)
	scroll.add_child(margin)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 12)
	margin.add_child(list)
	var group := ButtonGroup.new()
	for i in cards.size():
		list.add_child(_card_button(i, group))
	_info.columns = 2
	_info.add_theme_constant_override("h_separation", 12)
	_info.add_theme_constant_override("v_separation", 6)
	column.add_child(_info)
	_ways.add_theme_constant_override("separation", 10)
	column.add_child(_ways)
	_density.add_theme_constant_override("separation", 10)
	_density.add_child(Look.label(Texts.t("density"), 23, Look.AMBER))
	_density.add_child(DensityChoice.new(22))
	column.add_child(_density)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	column.add_child(foot)
	for item: String in ["back", "begin"]:
		var button := MenuButton_.new(item, Texts.t(item), item == "begin")
		button.name = item
		button.custom_minimum_size.x = 0
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_stretch_ratio = 1.0 if item == "back" else 2.0
		button.pressed.connect(chosen.emit.bind(item))
		foot.add_child(button)
		if item == "begin":
			_begin = button


func _card_button(i: int, group: ButtonGroup) -> Button:
	var card := cards[i]
	var button := Button.new()
	button.name = "route_%d" % i
	button.theme_type_variation = "RouteButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 25)
	button.toggle_mode = true
	button.button_group = group
	if card.has("error"):
		button.text = "%s.json\n%s" % [card.road, Texts.t("route_bad")]
		button.disabled = true
		button.focus_mode = Control.FOCUS_NONE
		return button
	var main: Dictionary = card.choices[0]
	button.text = "%s\n%s" % [card.name, Texts.t("route_line") % [Distance.meters(main.meters), Distance.duration(main.seconds)]]
	button.button_pressed = i == selected
	button.pressed.connect(func() -> void:
		selected = i
		way = 0
		_show_selected())
	return button


func _show_selected() -> void:
	for n: Node in _ways.get_children():
		_ways.remove_child(n)
		n.queue_free()
	var card: Dictionary = cards[selected] if selected < cards.size() else {"error": true}
	_begin.disabled = card.has("error")
	_density.visible = not card.has("error") and ClassDB.instantiate("CarSmlTraffic").call("has_density", card.net)
	if card.has("error"):
		return
	if card.choices.size() > 1:
		_ways.add_child(Look.label(Texts.t("route_ways"), 23, Look.AMBER))
		var group := ButtonGroup.new()
		for j in card.choices.size():
			_ways.add_child(_way_button(card, j, group))
	if not _maps.has(card.road):
		_maps[card.road] = RoadMap.new(card.net)
	map.show_route(_maps[card.road], card)
	_show_way()


func _way_button(card: Dictionary, j: int, group: ButtonGroup) -> Button:
	var choice: Dictionary = card.choices[j]
	var button := Button.new()
	button.name = "way_%d" % j
	button.theme_type_variation = "ChoiceButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 22)
	button.toggle_mode = true
	button.button_group = group
	button.button_pressed = j == way
	var name_ := Texts.t("route_main_way") if j == 0 else Texts.t("route_via") % choice.via
	button.text = "%s   %s" % [name_, Texts.t("route_line") % [Distance.meters(choice.meters), Distance.duration(choice.seconds)]]
	button.pressed.connect(func() -> void:
		way = j
		_show_way())
	return button


func _show_way() -> void:
	var card := cards[selected]
	var choice: Dictionary = card.choices[way]
	map.show_way(way)
	for n: Node in _info.get_children():
		_info.remove_child(n)
		n.queue_free()
	var roads_ := []
	for kind: String in ["street", "ramp", "expressway"]:
		if choice.roads[kind] >= 10.0:
			roads_.append("%s %s" % [Texts.t("road_" + kind), Distance.meters(choice.roads[kind])])
	var kinds := ", ".join(roads_)
	for line: Array in [
		["route_from", card.start_name], ["route_to", card.destination], ["route_length", Distance.meters(choice.meters)],
		["route_time", Distance.duration(choice.seconds)], ["route_roads", kinds.left(1).to_upper() + kinds.substr(1)],
		["route_difficulty", Texts.t("difficulty_" + card.difficulty) if card.difficulty != "" else Texts.t("route_unknown")],
		["route_status", card.status if card.status != "" else Texts.t("route_checked")],
	]:
		var head := Look.label(Texts.t(line[0]), 22, Look.MUTED)
		head.custom_minimum_size.x = LABEL_WIDTH
		head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_info.add_child(head)
		var value := Look.label(line[1], 22)
		value.name = line[0]
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_info.add_child(value)
