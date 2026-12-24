extends Control
## Biểu trưng CarSML: con đường chạy về chân trời, vẽ bằng nét nên nét ở mọi cỡ màn hình.

const Look := preload("res://ui/menu_theme.gd")


func _init() -> void:
	custom_minimum_size = Vector2(110, 62)


func _draw() -> void:
	var w := size.x
	var h := custom_minimum_size.y
	for side: float in [-1.0, 1.0]:
		draw_polyline(PackedVector2Array([Vector2(w / 2 + side * w * 0.47, h), Vector2(w / 2 + side * w * 0.2, 3), Vector2(w / 2 + side * w * 0.06, 3)]), Look.AMBER, 5.0, true)
	# Vạch giữa đường, càng xa càng nhỏ.
	for dash: Array in [[0.12, 0.27, 2.0], [0.38, 0.6, 3.0], [0.72, 1.0, 4.5]]:
		var half: float = dash[2]
		draw_colored_polygon(PackedVector2Array([Vector2(w / 2 - half * 0.7, h * dash[0]), Vector2(w / 2 + half * 0.7, h * dash[0]), Vector2(w / 2 + half, h * dash[1]), Vector2(w / 2 - half, h * dash[1])]), Look.WHITE)
