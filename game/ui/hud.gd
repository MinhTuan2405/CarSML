extends CanvasLayer
## Chữ tối thiểu trên màn hình khi lái: phím, báo đã đến và báo lỗi khi mở cảnh. Tốc độ, số xem ở bảng đồng hồ trong xe
## (player/dashboard.gd), quãng đường còn lại ở màn hình giữa. Menu là V01-11.

var _font: Font = load("res://tex/font.ttf")
var _keys := _label(20, Control.PRESET_BOTTOM_RIGHT)
var _banner := _label(46, Control.PRESET_CENTER_TOP)


const KeyGuide := preload("res://ui/key_guide.gd")
const Bindings := preload("res://input/bindings.gd")
const Gamepad := preload("res://input/gamepad.gd")

## Dòng phím: [các hành động, việc]. Phần giữa theo hộp số và thiết bị đang dùng, phím lấy từ Input Map.
const FIRST := [[["throttle", "brake"], "ga, phanh"], [["steer_left", "steer_right"], "lái"], [["handbrake"], "phanh tay"]]
const AUTO := [[["gear_p", "gear_r", "gear_n", "gear_d"], "P R N D"]]
const AUTO_PAD := [[["lever_up", "lever_down"], "gạt cần số"]]
const MANUAL := [[["clutch"], "côn"], [["shift_up", "shift_down"], "lên, xuống số"], [["engine_start"], "nổ máy"]]
const LAST := [[["restart"], "về điểm đầu"], [["key_guide"], "xem mọi phím"]]

## Xe đang lái, để dòng phím theo hộp số của nó.
var car: Node3D

var _shown := []


func _ready() -> void:
	show_keys(false)


func _process(_delta: float) -> void:
	if car and not car.state.is_empty():
		show_keys(car.state.manual)


## Viết lại dòng phím khi đổi hộp số, đổi phím hay chuyển giữa bàn phím và tay cầm. Gọi mỗi khung hình được.
func show_keys(manual: bool) -> void:
	var now := [manual, Gamepad.in_use, Bindings.revision]
	if now == _shown:
		return
	_shown = now
	var parts := PackedStringArray()
	for item: Array in FIRST + (MANUAL if manual else (AUTO_PAD if Gamepad.in_use else AUTO)) + LAST:
		parts.append("%s: %s" % [_together(item[0]), item[1]])
	_keys.text = "   ".join(parts)


## Phím chính của các hành động, gộp phần đầu giống nhau: "Cần trái ←" và "Cần trái →" thành "Cần trái ← →".
static func _together(actions: Array) -> String:
	var out := ""
	var head := ""
	for action: String in actions:
		var name_ := KeyGuide.keys_of(action)[0]
		var cut := name_.rfind(" ")
		if cut > 0 and name_.left(cut) == head:
			name_ = name_.substr(cut + 1)
		elif cut > 0:
			head = name_.left(cut)
		out += (" " if out != "" else "") + name_
	return out


func show_banner(text: String) -> void:
	_banner.text = text


func _label(size: int, corner: Control.LayoutPreset) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.08, 0.14, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	l.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, 24)
	l.grow_horizontal = {Control.PRESET_BOTTOM_RIGHT: Control.GROW_DIRECTION_BEGIN}.get(corner, Control.GROW_DIRECTION_BOTH)
	return l
