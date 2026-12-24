extends CanvasLayer
## Màn hình hướng dẫn phím. Phím lấy thẳng từ Input Map nên đổi phím là bảng đổi theo; ở đây chỉ đặt tên và xếp nhóm.
## Mở thì game dừng, đóng (F1 hoặc Esc) thì trở lại như trước khi mở. Menu gọi `open()` và nghe `closed`.

signal closed

## Mọi chữ của màn hình này và các câu nhắc của bàn phím, để sau thêm tiếng Anh.
const TEXT := {
	"title": "Hướng dẫn phím",
	"how_to_go": "Đi: giữ %s, xe tự vào số D. Dừng: giữ %s.",
	"how_to_reverse": "Lùi: dừng hẳn, giữ %s thêm nửa giây để vào số R; khi lùi thì %s là ga, %s là phanh. Đi tới lại: dừng hẳn rồi giữ %s.",
	"by_hand": "Tự gạt số, hoặc khi tắt hỗ trợ sang số: xe dừng hẳn, giữ %s rồi chọn số.",
	"brake_first": "Đang ở số %s: giữ phanh (%s) rồi chọn %s",
	"stop_first": "Dừng hẳn xe rồi mới vào được số %s",
	"choose_drive": "Đang ở số %s: giữ phanh (%s) rồi chọn D (phím %s)",
	"close": "%s hoặc %s để đóng",
	"unbound": "chưa gán",
	"numpad": "Số %s (bàn phím phụ)",
}
## [tên nhóm, {hành động trong Input Map: tên hiển thị}]
const GROUPS := [
	["Lái xe", {
		"throttle": "Ga (khi lùi: phanh)", "brake": "Phanh, giữ tiếp để lùi", "steer_left": "Đánh lái trái", "steer_right": "Đánh lái phải",
		"handbrake": "Phanh tay (giữ)",
	}],
	["Hộp số", {
		"gear_p": "P: đỗ xe", "gear_r": "R: lùi", "gear_n": "N: số không", "gear_d": "D: chạy tới",
		"lever_up": "Gạt cần số lên một nấc, về phía P", "lever_down": "Gạt cần số xuống một nấc, về phía D",
	}],
	["Đèn, còi, gạt mưa", {
		"headlamps": "Đèn: tắt, vị trí, cốt", "high_beam": "Bật, tắt pha", "flash": "Nháy pha (giữ)", "turn_left": "Xi nhan trái",
		"turn_right": "Xi nhan phải", "hazard": "Đèn khẩn cấp", "horn": "Còi (giữ)", "wiper": "Gạt mưa: gián đoạn, chậm, nhanh, tắt",
		"wipe_once": "Gạt mưa một lần",
	}],
	["Góc nhìn", {
		"look_left": "Nhìn trái (giữ)", "look_right": "Nhìn phải (giữ)", "look_back": "Nhìn sau (giữ)",
		"change_camera": "Đổi camera trong xe, sau xe", "adjust_seat": "Chỉnh ghế và gương",
	}],
	["Trò chơi", {
		"pause": "Tạm dừng", "restart": "Về điểm đầu", "key_guide": "Mở, đóng hướng dẫn phím",
		"perf_overlay": "Card đồ họa và FPS",
	}],
]
const KEY_NAMES := {
	KEY_UP: "↑", KEY_DOWN: "↓", KEY_LEFT: "←", KEY_RIGHT: "→", KEY_ESCAPE: "Esc", KEY_SPACE: "Phím cách",
	KEY_ENTER: "Enter", KEY_KP_ENTER: "Enter (bàn phím phụ)", KEY_COMMA: ",", KEY_PERIOD: ".", KEY_SLASH: "/",
}
const NAVY := Color("0f1c30")
const LINE := Color("33455f")
const AMBER := Color("f2a71b")

var _font: Font = load("res://tex/font.ttf")
var _was_paused := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func open() -> void:
	if visible:
		return
	for child in get_children():
		child.free()
	_build()
	visible = true
	_was_paused = get_tree().paused
	get_tree().paused = true


func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = _was_paused
	closed.emit()


func _exit_tree() -> void:
	if visible:
		get_tree().paused = _was_paused


## Đang mở thì giữ hết phím nhấn cho mình, kẻo Esc vừa đóng bảng vừa mở menu.
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.is_pressed():
		return
	get_viewport().set_input_as_handled()
	if not event.is_echo() and (event.is_action("key_guide") or event.is_action("pause")):
		close()


## Các hành động của game trong Input Map, bỏ các hành động ui_* có sẵn của Godot.
static func actions() -> Array[String]:
	var found: Array[String] = []
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			found.append(String(action))
	return found


static func title_of(action: String) -> String:
	for group: Array in GROUPS:
		if group[1].has(action):
			return group[1][action]
	# Hành động chưa đặt tên vẫn phải hiện ra, đừng giấu phím.
	return action


static func keys_of(action: String) -> PackedStringArray:
	var names := PackedStringArray()
	for event in InputMap.action_get_events(action):
		names.append(key_name(event))
	if names.is_empty():
		names.append(TEXT.unbound)
	return names


static func key_name(event: InputEvent) -> String:
	var key := event as InputEventKey
	if key == null:
		return event.as_text()
	var code := key.keycode
	if code == KEY_NONE:
		code = key.physical_keycode
		if not KEY_NAMES.has(code) and (code < KEY_KP_0 or code > KEY_KP_9) and DisplayServer.get_name() != "headless":
			# Bàn phím không phải QWERTY thì chữ in trên phím khác vị trí chuẩn. Chạy headless không hỏi được bàn phím.
			var label := DisplayServer.keyboard_get_keycode_from_physical(code)
			code = label if label != KEY_NONE else code
	if code >= KEY_KP_0 and code <= KEY_KP_9:
		return TEXT.numpad % (code - KEY_KP_0)
	return KEY_NAMES.get(code, OS.get_keycode_string(code))


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.05, 0.1, 0.75)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(NAVY, 12, 44, 28))
	center.add_child(panel)
	var page := _column(16)
	panel.add_child(page)
	page.add_child(_label(TEXT.title, 44, Color.WHITE))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 72)
	page.add_child(columns)
	var halves := [_column(18), _column(18)]
	for half: Control in halves:
		columns.add_child(half)
	var groups := GROUPS.duplicate()
	var unnamed := {}
	for action in actions():
		if title_of(action) == action:
			unnamed[action] = action
	if not unnamed.is_empty():
		groups.append(["", unnamed])
	for i in groups.size():
		_add_group(halves[i / 2 % 2], groups[i])
	var notes := _column(4)
	page.add_child(notes)
	var gas := keys_of("throttle")[0]
	var brake := keys_of("brake")[0]
	for note: String in [TEXT.how_to_go % [gas, brake], TEXT.how_to_reverse % [brake, brake, gas, gas], TEXT.by_hand % brake]:
		notes.add_child(_label(note, 22, Color("b9c6d8")))
	page.add_child(_label(TEXT.close % [keys_of("key_guide")[0], keys_of("pause")[0]], 22, AMBER))


func _add_group(column: Control, group: Array) -> void:
	var box := _column(6)
	column.add_child(box)
	box.add_child(_label(group[0], 26, AMBER))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for action: String in group[1]:
		if not InputMap.has_action(action):
			continue
		var keys := HBoxContainer.new()
		keys.custom_minimum_size.x = 210
		keys.add_theme_constant_override("separation", 8)
		for key in keys_of(action):
			var cap := PanelContainer.new()
			cap.add_theme_stylebox_override("panel", _box(LINE, 6, 10, 3))
			var text := _label(key, 22, Color.WHITE)
			text.custom_minimum_size.x = 20
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cap.add_child(text)
			keys.add_child(cap)
		grid.add_child(keys)
		grid.add_child(_label(title_of(action), 24, Color.WHITE))


func _column(gap: int) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation", gap)
	return c


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _box(color: Color, radius: int, side: int, vertical := -1) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.set_corner_radius_all(radius)
	b.content_margin_left = side
	b.content_margin_right = side
	b.content_margin_top = side if vertical < 0 else vertical
	b.content_margin_bottom = side if vertical < 0 else vertical
	return b
