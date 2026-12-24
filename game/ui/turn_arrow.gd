extends RefCounted
## Vẽ mũi tên chỉ dẫn vào một CanvasItem đang `draw`. Dùng chung cho màn hình GPS và HUD.

## Đường gãy khúc của thân mũi tên, trong ô vuông -1..1, y xuống dưới. Đầu mũi tên nằm ở điểm cuối.
const SHAPES := {
	"straight": [Vector2(0, 0.85), Vector2(0, -0.8)],
	"left": [Vector2(0.4, 0.85), Vector2(0.4, -0.1), Vector2(0.3, -0.32), Vector2(0.08, -0.42), Vector2(-0.8, -0.42)],
	"u_turn": [Vector2(0.5, 0.85), Vector2(0.5, -0.35), Vector2(0.35, -0.65), Vector2(0, -0.78), Vector2(-0.35, -0.65), Vector2(-0.5, -0.35), Vector2(-0.5, 0.6)],
	# Ra khỏi đường chính: đường chính mờ, nhánh rẽ phải đậm.
	"diverge": [Vector2(-0.35, 0.85), Vector2(-0.35, 0.25), Vector2(0.6, -0.75)],
	"merge": [Vector2(0.6, 0.85), Vector2(0.45, 0.3), Vector2(-0.2, -0.1), Vector2(-0.3, -0.3), Vector2(-0.3, -0.85)],
}


## `move` là chỉ dẫn của lõi (`kind`, `turn`); `size` là nửa cạnh ô vẽ.
static func draw(on: CanvasItem, center: Vector2, size: float, move: Dictionary, color: Color) -> void:
	if move.kind == "arrive":
		_flag(on, center, size, color)
		return
	turn(on, center, size, move.turn, color)


static func turn(on: CanvasItem, center: Vector2, size: float, name_: String, color: Color) -> void:
	var shape: Array = SHAPES.get("left" if name_ == "right" else name_, SHAPES.straight)
	var width := size * 0.3
	if name_ in ["diverge", "merge"]:
		on.draw_line(center + Vector2(-0.33, 0.85) * size, center + Vector2(-0.33, -0.85) * size, Color(color, 0.35), width, true)
	var line := PackedVector2Array()
	for p: Vector2 in shape:
		line.append(center + p * Vector2(-1.0 if name_ == "right" else 1.0, 1.0) * size)
	var way := (line[-1] - line[-2]).normalized()
	var tip := line[-1]
	line[-1] = tip - way * size * 0.45
	on.draw_polyline(line, color, width, true)
	# Bo tròn chỗ gãy.
	for i in range(1, line.size() - 1):
		on.draw_circle(line[i], width / 2, color, true, -1.0, true)
	var side := way.orthogonal() * size * 0.42
	var neck := tip - way * size * 0.58
	on.draw_colored_polygon(PackedVector2Array([tip + way * size * 0.06, neck + side, neck - side]), color)


static func _flag(on: CanvasItem, center: Vector2, size: float, color: Color) -> void:
	on.draw_line(center + Vector2(-0.5, 0.85) * size, center + Vector2(-0.5, -0.8) * size, color, size * 0.16, true)
	on.draw_colored_polygon(PackedVector2Array([center + Vector2(-0.5, -0.8) * size, center + Vector2(0.75, -0.4) * size, center + Vector2(-0.5, 0.05) * size]), color)
