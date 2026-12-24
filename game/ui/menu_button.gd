extends Button
## Nút trong menu: chữ bên trái, dấu mũi tên bên phải. `action` là việc nút này làm, xem ui/shell.gd.

const Look := preload("res://ui/menu_theme.gd")

var action := ""


func _init(what: String, label: String, primary := false) -> void:
	action = what
	text = label
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	custom_minimum_size = Vector2(400, 66)
	add_theme_font_size_override("font_size", 28)
	if primary:
		theme_type_variation = "PrimaryButton"


func _draw() -> void:
	var color := get_theme_color("font_disabled_color" if disabled else "font_color")
	var at := Vector2(size.x - 34, size.y / 2)
	draw_polyline(PackedVector2Array([at + Vector2(-5, -10), at + Vector2(5, 0), at + Vector2(-5, 10)]), color, 3.0, true)
