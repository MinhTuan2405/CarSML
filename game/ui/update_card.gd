extends MarginContainer
## Thẻ cập nhật ở góc dưới bên phải menu chính. Ẩn khi không có gì để báo.

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const Updater := preload("res://update/updater.gd")

const WIDTH := 620

var _updater: Updater
var _title := Look.label("", 30)
var _notes := Look.label("", 21, Look.MUTED)
var _bar := ProgressBar.new()
var _go := Button.new()
var _cancel := Button.new()


func _init(updater: Updater) -> void:
	_updater = updater
	for side: String in ["right", "bottom"]:
		add_theme_constant_override("margin_" + side, 44)
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var panel := Look.panel(Color(Look.NAVY, 0.96), 30)
	add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = WIDTH
	column.add_theme_constant_override("separation", 16)
	panel.add_child(column)
	for l: Label in [_title, _notes]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = WIDTH
		column.add_child(l)
	_bar.custom_minimum_size.y = 18
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	column.add_child(_bar)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(foot)
	_go.name = "update"
	_go.theme_type_variation = "PrimaryButton"
	_go.pressed.connect(updater.install)
	_cancel.name = "cancel_update"
	_cancel.text = Texts.t("cancel")
	_cancel.pressed.connect(updater.cancel)
	for b: Button in [_go, _cancel]:
		b.custom_minimum_size.x = 200
		foot.add_child(b)
	updater.changed.connect(_refresh)
	_refresh()


func busy() -> bool:
	return _updater.state in [Updater.State.DOWNLOADING, Updater.State.PREPARING, Updater.State.RESTARTING]


func _refresh() -> void:
	var state := _updater.state
	# Có bản mới trong tay mà lỗi thì vẫn hiện thẻ để thử lại.
	var failed := state == Updater.State.FAILED and _updater.version != ""
	var offered := state == Updater.State.AVAILABLE
	visible = offered or failed or busy() or _updater.last_run != ""
	_go.visible = (offered or failed) and _updater.can_install()
	_go.text = Texts.t("retry" if failed else "update")
	_cancel.visible = state in [Updater.State.DOWNLOADING, Updater.State.PREPARING]
	_bar.visible = busy()
	_bar.value = _updater.progress
	_title.text = Texts.t("new_version") % _updater.version
	_notes.add_theme_color_override("font_color", Look.RED if failed else Look.MUTED)
	if failed:
		_notes.text = Texts.update_error(_updater.error)
	elif offered:
		_notes.text = _updater.notes if _updater.can_install() else Texts.t("source_build")
	elif state == Updater.State.DOWNLOADING:
		const MB := 1048576.0
		_notes.text = Texts.t("downloading") % [_updater.version, roundi(_updater.progress * _updater.bytes / MB), ceili(_updater.bytes / MB)]
	elif state == Updater.State.PREPARING:
		_notes.text = Texts.t(_updater.phase)
	elif state == Updater.State.RESTARTING:
		_notes.text = Texts.t("restarting")
	elif _updater.last_run != "":
		_title.text = Texts.t("section_update")
		var text := Texts.t("last_" + _updater.last_run)
		_notes.text = text % ProjectSettings.get_setting("application/config/version") if text.contains("%s") else text
	_notes.visible = _notes.text != ""
