extends Control
## Menu chính: cột nút bên trái, cảnh 3D ở phần còn lại, thẻ báo bản mới ở góc dưới bên phải.

signal chosen(action: String)

const Look := preload("res://ui/menu_theme.gd")
const MenuButton_ := preload("res://ui/menu_button.gd")
const Logo := preload("res://ui/logo.gd")
const Texts := preload("res://ui/texts.gd")
const PlayerFile := preload("res://system/player_file.gd")
const UpdateCard := preload("res://ui/update_card.gd")

const WIDTH := 500

var update_card: UpdateCard
var _start: MenuButton_
var _learn: MenuButton_
## Chỉ hiện khi có chuyến đang lưu.
var _continue: MenuButton_
var _trip_line := Look.label("", 20, Look.MUTED)
var _notice := Look.label("", 22, Look.AMBER)
var _status := Look.label("", 22, Look.RED)
var _ready_to_drive := false


func _init(updater: Node) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = Look.theme()

	var side := PanelContainer.new()
	side.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	side.custom_minimum_size.x = WIDTH
	var back := StyleBoxFlat.new()
	back.bg_color = Color(Look.NAVY, 0.96)
	back.border_color = Look.LINE
	back.border_width_right = 1
	back.set_content_margin_all(50)
	side.add_theme_stylebox_override("panel", back)
	add_child(side)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	side.add_child(column)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	head.add_child(Logo.new())
	head.add_child(Look.label(Texts.t("game"), 52))
	column.add_child(head)
	column.add_child(Look.label(Texts.t("tagline"), 22, Look.MUTED))
	_space(column, 30)
	for item: String in ["continue", "start", "learn", "laws", "settings", "keys", "quit"]:
		var button := MenuButton_.new(item, Texts.t(item), item in ["continue", "start"])
		button.pressed.connect(chosen.emit.bind(item))
		column.add_child(button)
		if item == "start":
			_start = button
		elif item == "learn":
			_learn = button
		elif item == "continue":
			_continue = button
			column.add_child(_trip_line)
	for l: Label in [_trip_line, _notice]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.visible = false
	_tell_damage(false)
	_continue.visible = false
	column.add_child(_notice)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	column.add_child(_status)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(fill)
	column.add_child(Look.label(Texts.t("version") % ProjectSettings.get_setting("application/config/version"), 20, Look.MUTED))

	update_card = UpdateCard.new(updater)
	add_child(update_card)
	updater.changed.connect(_refresh)
	_refresh()


func _space(column: Control, height: int) -> void:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	column.add_child(gap)


## Cảnh 3D tải xong; `error` khác rỗng thì không lái được và nói rõ lý do.
func set_world_ready(error: String) -> void:
	_ready_to_drive = error == ""
	_status.text = "" if error == "" else Texts.t("world_failed") % error
	_status.visible = error != ""
	_refresh()
	focus_first()


## Một câu báo lỗi dưới các nút.
func show_problem(text: String) -> void:
	_status.text = text
	_status.visible = text != ""


## `trip` là chuyến đang lưu (`saved` của system/trip_save.gd), rỗng là không có. `broken`: có file lưu mà không đọc được.
func set_trip(trip: Dictionary, broken: bool) -> void:
	_continue.visible = not trip.is_empty()
	_trip_line.visible = _continue.visible
	_trip_line.text = trip_text(trip) if _continue.visible else ""
	_start.theme_type_variation = "" if _continue.visible else "PrimaryButton"
	_tell_damage(broken)
	_refresh()


## File nào của người chơi bị hỏng và game đã làm gì (V09-03).
func _tell_damage(trip_broken: bool) -> void:
	var lines := PlayerFile.told()
	if trip_broken:
		lines.append(Texts.t("trip_broken"))
	if not lines.is_empty():
		lines.append(Texts.t("damaged_kept"))
	_notice.text = "\n".join(lines)
	_notice.visible = not lines.is_empty()


## Một dòng tả chuyến đang lưu: tuyến, quãng đường đã đi, lúc lưu theo giờ của máy.
static func trip_text(trip: Dictionary) -> String:
	var at := Time.get_datetime_dict_from_unix_time(trip.saved_at + Time.get_time_zone_from_system().bias * 60)
	return Texts.t("trip_line") % [trip.route, ("%.1f" % (trip.distance_m / 1000.0)).replace(".", ","), "%02d:%02d ngày %d/%d" % [at.hour, at.minute, at.day, at.month]]


## Đang cập nhật thì chưa cho lái, vì xong là game tự mở lại.
func _refresh() -> void:
	_start.disabled = not _ready_to_drive or update_card.busy()
	_start.text = Texts.t(("new_trip" if _continue.visible else "start") if _ready_to_drive or _status.visible else "loading")
	_continue.disabled = _start.disabled
	_learn.disabled = _start.disabled
	for b: Button in [_start, _continue, _learn]:
		b.focus_mode = Control.FOCUS_NONE if b.disabled else Control.FOCUS_ALL


func focus_first() -> void:
	if is_inside_tree() and is_visible_in_tree() and not _start.disabled:
		(_continue if _continue.visible else _start).grab_focus()
