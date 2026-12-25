extends VBoxContainer
## Cảnh báo đang xảy ra trên HUD: mỗi cái một thẻ có biểu tượng và chữ ngắn, hết điều kiện là tắt. Điều kiện chỉ đọc trạng thái thật:
## số đang hiện trên đồng hồ, giới hạn của đoạn đường, đèn và phanh tay của xe, trời sáng hay tối.

const MenuTheme := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")

const RED := Color("ff4a3a")
## Theo thứ tự hiện từ trên xuống: [tên, màu biểu tượng].
const KINDS := [["speeding", RED], ["handbrake", RED], ["lamps_off", MenuTheme.AMBER]]
const ICON := 36.0
const FONT_SIZE := 26

## Tên -> thẻ, để biết cái nào đang hiện.
var chips := {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	for kind: Array in KINDS:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", MenuTheme._box(Color(MenuTheme.NAVY, 0.82), Color.TRANSPARENT, 0, 9, 14, 7))
		chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(ICON, ICON)
		icon.draw.connect(_draw_icon.bind(icon, kind[0], kind[1]))
		var text := MenuTheme.label(Texts.t("hud_" + kind[0]), FONT_SIZE)
		row.add_child(icon)
		row.add_child(text)
		chip.add_child(row)
		chip.visible = false
		add_child(chip)
		chips[kind[0]] = chip


## `kmh` là số trên đồng hồ, `limit` là 0 khi không biết, `lights` là trạng thái của `CarLights`, `dark` là trời tối.
func refresh(kmh: int, limit: int, lights: Dictionary, dark: bool) -> void:
	chips.speeding.visible = limit > 0 and kmh > limit
	chips.handbrake.visible = lights.handbrake and kmh > 0
	# Đèn vị trí không soi được đường, nên phải là đèn cốt.
	chips.lamps_off.visible = dark and lights.headlamps != "low"


## Tên các cảnh báo đang hiện.
func active() -> Array:
	return chips.keys().filter(func(kind: String) -> bool: return chips[kind].visible)


static func _draw_icon(c: Control, kind: String, color: Color) -> void:
	var at := Vector2(ICON, ICON) / 2
	match kind:
		"speeding":
			c.draw_arc(at + Vector2(0, 3), 15, deg_to_rad(150), deg_to_rad(390), 32, color, 4, true)
			c.draw_line(at + Vector2(0, 3), at + Vector2(8, -6), color, 4, true)
		"handbrake":
			# Cùng hình với đèn báo trên táp-lô.
			c.draw_arc(at, 11, 0, TAU, 32, color, 3, true)
			c.draw_arc(at, 16.5, -0.8, 0.8, 12, color, 3, true)
			c.draw_arc(at, 16.5, PI - 0.8, PI + 0.8, 12, color, 3, true)
			c.draw_line(at + Vector2(0, -6), at + Vector2(0, 1), color, 3.5, true)
			c.draw_circle(at + Vector2(0, 5.5), 2, color, true, -1.0, true)
		"lamps_off":
			c.draw_arc(at + Vector2(4, 0), 12, -PI / 2, PI / 2, 16, color, 4, true)
			c.draw_line(at + Vector2(4, -13.5), at + Vector2(4, 13.5), color, 4, true)
			for i in 3:
				var y := (i - 1) * 9.0
				c.draw_line(at + Vector2(-3, y), at + Vector2(-16, y + 5), color, 3, true)
