extends RefCounted
## Bấm chuột giả vào giữa một nút qua hệ thống input của Godot, nên nút bị che hay bị khóa thì không ăn.


static func on(control: Control, part := Vector2(0.5, 0.5)) -> void:
	var at := control.get_global_transform_with_canvas() * (control.size * part)
	var move := InputEventMouseMotion.new()
	move.position = at
	control.get_viewport().push_input(move, true)
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.pressed = down
		control.get_viewport().push_input(e, true)
