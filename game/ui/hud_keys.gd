extends HFlowContainer
## Các thẻ phím ở góc phải dưới: ô phím và việc, chỉ những gì cần để lái đi được. Phím lấy từ Input Map, theo hộp số và thiết bị đang dùng.
## Hiện lúc vào cảnh, mờ đi khi đã lái một lúc; hiện lại khi đứng yên lâu, khi game chạy tiếp sau tạm dừng, khi đổi thiết bị, phím hay hộp số.

const KeyGuide := preload("res://ui/key_guide.gd")
const Bindings := preload("res://input/bindings.gd")
const Gamepad := preload("res://input/gamepad.gd")
const MenuTheme := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")

## [các hành động, khóa chữ của việc].
const FIRST := [[["throttle", "brake"], "hud_pedals"], [["steer_left", "steer_right"], "hud_steer"]]
const AUTO := [[["gear_p", "gear_r", "gear_n", "gear_d"], "hud_gears"]]
const AUTO_PAD := [[["lever_up", "lever_down"], "hud_lever"]]
const MANUAL := [[["clutch"], "hud_clutch"], [["shift_up", "shift_down"], "hud_shift"], [["engine_start"], "hud_engine"]]
const LAST := [[["handbrake"], "hud_handbrake_key"], [["key_guide"], "hud_all_keys"]]

## Xe đã lăn bánh tổng cộng chừng này giây thì mờ đi. [ước]: đọc hết các thẻ mất khoảng 10 giây, thêm chút để thử từng phím.
const FADE_AFTER := 12.0
## Đứng yên liền chừng này giây thì hiện lại. [ước]: lâu hơn lượt đỏ dài nhất trên tuyến đang chơi (38 giây), để chờ đèn thì thẻ không bật lên.
const SHOW_AFTER := 45.0
const FADE_SECONDS := 0.8
## Dưới mức này, km/h, là đứng yên.
const STILL := 1.0
## Rộng hơn thì xuống dòng, để không chạm cụm tốc độ ở góc trái.
const WIDTH := 1200.0
const FONT_SIZE := 24

## Thẻ đang được cho hiện; đang mờ dần thì đã là false.
var wanted := true

var _shown := []
var _text := ""
var _driven := 0.0
var _stood := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = FlowContainer.ALIGNMENT_END
	add_theme_constant_override("h_separation", 10)
	add_theme_constant_override("v_separation", 10)


func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:
		bring_back()


func bring_back() -> void:
	wanted = true
	_driven = 0.0
	_stood = 0.0
	modulate.a = 1.0
	visible = true


## Gọi mỗi khung hình khi đang lái.
func advance(delta: float, speed_kmh: float) -> void:
	if absf(speed_kmh) > STILL:
		_stood = 0.0
		_driven += delta
		wanted = wanted and _driven < FADE_AFTER
	else:
		_stood += delta
		if not wanted and _stood >= SHOW_AFTER:
			bring_back()
	if not wanted and visible:
		modulate.a = move_toward(modulate.a, 0.0, delta / FADE_SECONDS)
		visible = modulate.a > 0.0


## Dựng lại thẻ khi đổi hộp số, đổi phím hay chuyển giữa bàn phím và tay cầm. Gọi mỗi khung hình được.
func show_for(manual: bool) -> void:
	var now := [manual, Gamepad.in_use, Bindings.revision]
	if now == _shown:
		return
	_shown = now
	for card in get_children():
		remove_child(card)
		card.queue_free()
	var parts := PackedStringArray()
	for item: Array in FIRST + (MANUAL if manual else (AUTO_PAD if Gamepad.in_use else AUTO)) + LAST:
		var caps := _caps(item[0])
		var what: String = Texts.t(item[1])
		add_child(_card(caps, what))
		parts.append("%s: %s" % [" ".join(caps), what])
	_text = "   ".join(parts)
	bring_back()


## Nội dung các thẻ thành một dòng, để test đọc.
func text() -> String:
	return _text


## Tên phím của các hành động. Phần đầu giống nhau thì chung một ô: "Cần trái ←" và "Cần trái →" thành "Cần trái ← →".
static func _caps(actions: Array) -> PackedStringArray:
	var out := PackedStringArray()
	var head := ""
	for action: String in actions:
		var name_ := KeyGuide.keys_of(action)[0]
		var cut := name_.rfind(" ")
		if cut > 0 and name_.left(cut) == head:
			out[-1] += name_.substr(cut)
			continue
		head = name_.left(cut) if cut > 0 else ""
		out.append(name_)
	return out


static func _card(caps: PackedStringArray, what: String) -> Control:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", MenuTheme._box(Color(MenuTheme.NAVY, 0.82), Color.TRANSPARENT, 0, 9, 10, 8))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	card.add_child(row)
	for cap in caps:
		var key := MenuTheme.label(cap, FONT_SIZE)
		key.add_theme_stylebox_override("normal", MenuTheme._box(MenuTheme.LINE, Color.TRANSPARENT, 0, 6, 9, 1))
		key.custom_minimum_size.x = 36
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(key)
	var text_ := MenuTheme.label(what, FONT_SIZE)
	var gap := StyleBoxEmpty.new()
	gap.content_margin_left = 5
	gap.content_margin_right = 4
	text_.add_theme_stylebox_override("normal", gap)
	row.add_child(text_)
	return card
