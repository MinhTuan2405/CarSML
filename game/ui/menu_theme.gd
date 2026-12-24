extends RefCounted
## Màu, chữ và kiểu nút chung của các menu, theo concept-01.png: nền xanh than, nút chính vàng cam.

const NAVY := Color("0d1a2d")
const NAVY_LIGHT := Color("172942")
const LINE := Color("3a4c66")
const AMBER := Color("f2a71b")
const AMBER_LIGHT := Color("ffbf47")
const AMBER_DARK := Color("d18a0c")
const WHITE := Color("f4f7fb")
const MUTED := Color("b3c0d2")
const INK := Color("16202e")
const RED := Color("ff9c8a")

static var _theme: Theme


static func theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func label(text: String, size: int, color := WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func panel(color := Color(NAVY, 0.95), padding := 48) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(color, LINE, 1, 14, padding, padding))
	return p


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = load("res://tex/font.ttf")
	t.default_font_size = 26
	_button(t, "Button", {
		"normal": _box(NAVY_LIGHT, LINE, 2), "hover": _box(Color("20375a"), MUTED, 2),
		"pressed": _box(Color("101f35"), AMBER, 2), "disabled": _box(Color(NAVY_LIGHT, 0.5), Color(LINE, 0.4), 2),
	}, WHITE, WHITE)
	# Nút chính, và lựa chọn đang bật trong một dãy lựa chọn.
	t.set_type_variation("PrimaryButton", "Button")
	_button(t, "PrimaryButton", {
		"normal": _box(AMBER, AMBER, 2), "hover": _box(AMBER_LIGHT, AMBER_LIGHT, 2),
		"pressed": _box(AMBER_DARK, AMBER_DARK, 2), "disabled": _box(Color("6b5a34"), Color("6b5a34"), 2),
	}, INK, INK)
	t.set_color("font_disabled_color", "PrimaryButton", Color("e8dcc0"))
	t.set_type_variation("ChoiceButton", "Button")
	_button(t, "ChoiceButton", {
		"normal": _box(NAVY_LIGHT, LINE, 2, 6, 18, 8), "hover": _box(Color("20375a"), MUTED, 2, 6, 18, 8),
		"pressed": _box(AMBER, AMBER, 2, 6, 18, 8), "disabled": _box(NAVY_LIGHT, LINE, 2, 6, 18, 8),
	}, WHITE, INK)
	# Một tuyến trong màn hình chọn tuyến: tuyến đang chọn viền vàng chứ không tô vàng, vì trong ô có hai dòng chữ.
	t.set_type_variation("RouteButton", "Button")
	_button(t, "RouteButton", {
		"normal": _box(NAVY_LIGHT, LINE, 2, 9, 20, 10), "hover": _box(Color("20375a"), MUTED, 2, 9, 20, 10),
		"pressed": _box(Color("2a2f33"), AMBER, 3, 9, 20, 10), "disabled": _box(Color(NAVY_LIGHT, 0.5), Color(LINE, 0.4), 2, 9, 20, 10),
	}, WHITE, WHITE)
	# Ô phím trong màn hình Điều khiển: hẹp, sáng vàng khi đang chờ phím mới.
	t.set_type_variation("KeyButton", "Button")
	_button(t, "KeyButton", {
		"normal": _box(NAVY_LIGHT, LINE, 1, 6, 8, 5), "hover": _box(Color("20375a"), MUTED, 1, 6, 8, 5),
		"pressed": _box(AMBER, AMBER, 1, 6, 8, 5), "disabled": _box(Color(NAVY_LIGHT, 0.4), Color(LINE, 0.4), 1, 6, 8, 5),
	}, WHITE, INK)
	for state: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		var bar := _box(LINE if state == "slider" else AMBER, Color.TRANSPARENT, 0, 4, 0, 4)
		t.set_stylebox(state, "HSlider", bar)
	t.set_icon("grabber", "HSlider", _dot(WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(AMBER_LIGHT))
	t.set_icon("grabber_disabled", "HSlider", _dot(MUTED))
	t.set_stylebox("focus", "HSlider", _focus(6))
	t.set_stylebox("background", "ProgressBar", _box(NAVY_LIGHT, LINE, 1, 6, 0, 0))
	t.set_stylebox("fill", "ProgressBar", _box(AMBER, AMBER, 0, 6, 0, 0))
	t.set_color("font_color", "Label", WHITE)
	return t


static func _button(t: Theme, type: String, boxes: Dictionary, text: Color, pressed_text: Color) -> void:
	for state: String in boxes:
		t.set_stylebox(state, type, boxes[state])
	t.set_stylebox("hover_pressed", type, boxes.pressed)
	t.set_stylebox("focus", type, _focus(12 if type != "ChoiceButton" else 8))
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		t.set_color(state, type, text)
	t.set_color("font_pressed_color", type, pressed_text)
	t.set_color("font_hover_pressed_color", type, pressed_text)
	t.set_color("font_disabled_color", type, Color(text, 0.6))


## Khung chọn bằng bàn phím: nằm ngoài nút một chút để thấy rõ cả trên nút vàng.
static func _focus(radius: int) -> StyleBoxFlat:
	var b := _box(Color.TRANSPARENT, WHITE, 3, radius, 0, 0)
	b.draw_center = false
	b.set_expand_margin_all(5)
	return b


static func _box(color: Color, border: Color, width: int, radius := 9, side := 26, vertical := 14) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(radius)
	b.content_margin_left = side
	b.content_margin_right = side
	b.content_margin_top = vertical
	b.content_margin_bottom = vertical
	return b


static func _dot(color: Color) -> Texture2D:
	const SIZE := 26
	var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var out := Vector2(x + 0.5 - SIZE / 2.0, y + 0.5 - SIZE / 2.0).length() - (SIZE / 2.0 - 1.0)
			image.set_pixel(x, y, Color(color, clampf(0.5 - out, 0.0, 1.0)))
	return ImageTexture.create_from_image(image)
