extends Control
## Bản đồ của màn hình chọn tuyến: cả mạng đường, các đường đi của tuyến, điểm đầu và điểm cuối. Kéo chuột để dời, lăn để phóng quanh
## con trỏ. Bằng phím hoặc tay cầm: chọn bản đồ, Enter hoặc A để vào chế độ dời bằng mũi tên; ba nút ở góc để phóng.

const Look := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const RoadMap := preload("res://ui/road_map.gd")

const LAND := Color("16283d")
const ROAD := Color("6f86a3")
const ROAD_BORDER := Color("0c1828")
const OTHER_WAY := Color("a8b6c9")
const GRID := Color("1d334c")
## Phóng mỗi nấc, và giới hạn so với lúc vừa cả tuyến; phóng gần nhất tính bằng điểm ảnh mỗi mét.
const ZOOM_STEP := 1.35
const FARTHEST := 0.4
const NEAREST := 3.0
const PAN_STEP := 90.0
## Chừa quanh tuyến khi hiện vừa cả tuyến: trái, trên, phải, dưới.
const PADDING := [150.0, 150.0, 190.0, 170.0]

## Mét trên bản đồ -> điểm ảnh của ô này.
var view := Transform2D()
## Mũi tên đang dời bản đồ thay vì chuyển nút.
var moving := false

var _map: RoadMap
var _card := {}
var _way := 0
var _fitted := true
var _font: Font = load("res://tex/font.ttf")
var _help := Look.label("", 20, Look.MUTED)


func _init() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	var buttons := HBoxContainer.new()
	buttons.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.offset_right = -28
	buttons.offset_top = 28
	buttons.add_theme_constant_override("separation", 12)
	add_child(buttons)
	for item: Array in [["map_out", "−", zoom_by.bind(1.0 / ZOOM_STEP)], ["map_in", "+", zoom_by.bind(ZOOM_STEP)], ["map_fit", Texts.t("map_fit"), fit]]:
		var button := Button.new()
		button.name = item[0]
		button.text = item[1]
		button.mouse_default_cursor_shape = Control.CURSOR_ARROW
		button.custom_minimum_size = Vector2(60, 56)
		button.pressed.connect(item[2])
		buttons.add_child(button)
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help.offset_left = 28
	_help.offset_right = -28
	_help.offset_bottom = -22
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.text = Texts.t("map_help")
	_help.add_theme_color_override("font_outline_color", LAND)
	_help.add_theme_constant_override("outline_size", 10)
	add_child(_help)
	resized.connect(func() -> void:
		if _fitted:
			fit())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(func() -> void: _set_moving(false))


## `card` là một mục của `CarSmlRoads.route_cards`.
func show_route(map: RoadMap, card: Dictionary) -> void:
	_map = map
	_card = card
	_way = 0
	fit()


func show_way(index: int) -> void:
	_way = index
	queue_redraw()


## Vừa khít mọi đường đi của tuyến.
func fit() -> void:
	_fitted = true
	if _card.is_empty() or size.x < 1.0:
		return
	view = _fit_view()
	queue_redraw()


func _fit_view() -> Transform2D:
	var line: PackedVector2Array = _card.choices[0].line
	var box := Rect2(line[0], Vector2.ZERO)
	for choice: Dictionary in _card.choices:
		for p: Vector2 in choice.line:
			box = box.expand(p)
	return RoadMap.fit(box, Rect2(PADDING[0], PADDING[1], size.x - PADDING[0] - PADDING[2], size.y - PADDING[1] - PADDING[3]))


func zoom_by(factor: float, at := size / 2) -> void:
	var now := view.get_scale().x
	var goal := clampf(now * factor, _fit_view().get_scale().x * FARTHEST, NEAREST)
	view = Transform2D(0.0, Vector2.ONE * goal, 0.0, at + (view.origin - at) * goal / now)
	_fitted = false
	queue_redraw()


## Giữ cho tuyến không trôi hẳn khỏi ô.
func pan(by: Vector2) -> void:
	view.origin += by
	var middle := view.affine_inverse() * (size / 2)
	var kept := middle.clamp(_map.bounds.position, _map.bounds.end)
	view.origin += view.basis_xform(middle - kept)
	_fitted = false
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		pan(event.relative)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom_by(ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP, event.position)
	elif event.is_action_pressed("ui_accept"):
		_set_moving(not moving)
	elif moving and event.is_action_pressed("ui_cancel"):
		_set_moving(false)
	elif moving:
		var by := Vector2.ZERO
		for side: Array in [["ui_left", Vector2.RIGHT], ["ui_right", Vector2.LEFT], ["ui_up", Vector2.DOWN], ["ui_down", Vector2.UP]]:
			if event.is_action_pressed(side[0], true):
				by += side[1] * PAN_STEP
		if by == Vector2.ZERO:
			return
		pan(by)
	else:
		return
	accept_event()


func _set_moving(on: bool) -> void:
	moving = on
	_help.text = Texts.t("map_moving" if on else "map_help")
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), LAND)
	if _map == null:
		return
	_draw_grid()
	var scale_ := view.get_scale().x
	draw_set_transform(view.origin)
	_map.draw(self, scale_, ROAD_BORDER, ROAD, 0.8)
	for i: int in _card.choices.size():
		if i != _way:
			RoadMap.stroke(self, RoadMap.sized(_card.choices[i].line, scale_), OTHER_WAY, 7.0)
	var line := RoadMap.sized(_card.choices[_way].line, scale_)
	RoadMap.stroke(self, line, Color(Look.AMBER, 0.16), 34.0)
	RoadMap.stroke(self, line, Color(Look.AMBER, 0.3), 22.0)
	RoadMap.stroke(self, line, Look.AMBER, 11.0)
	draw_set_transform(Vector2.ZERO)

	var taken: Array[Rect2] = []
	for n: Control in [get_child(0), _help]:
		taken.append(n.get_rect())
	var ends := [[line[0] + view.origin, _card.start_name, Color.WHITE], [line[-1] + view.origin, _card.destination, Look.AMBER]]
	# Hai đầu gần nhau theo chiều đứng thì một tên lên trên, một tên xuống dưới.
	var below: bool = ends[1][0].y > ends[0][0].y
	for i in 2:
		var at: Vector2 = ends[i][0]
		draw_circle(at, 17, ROAD_BORDER, true, -1.0, true)
		draw_circle(at, 14, ends[i][2], true, -1.0, true)
		draw_circle(at, 7, ROAD_BORDER, true, -1.0, true)
		var wide := _font.get_string_size(ends[i][1], HORIZONTAL_ALIGNMENT_LEFT, -1, 28) + Vector2(28, 12)
		var box := Rect2(at + Vector2(-wide.x / 2, 26 if (i == 1) == below else -26 - wide.y), wide)
		taken.append_array([box, Rect2(at - Vector2(17, 17), Vector2(34, 34))])
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color(Look.NAVY, 0.92)
		plate.border_color = ends[i][2]
		plate.set_border_width_all(2)
		plate.set_corner_radius_all(8)
		draw_style_box(plate, box)
		RoadMap.label(self, _font, 28, box.get_center(), ends[i][1], Look.WHITE, Color.TRANSPARENT)
	_map.draw_names(self, _font, 21, view, Rect2(Vector2.ZERO, size).grow(-10), Look.MUTED, ROAD_BORDER, taken)
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size).grow(-3), Look.AMBER if moving else Look.WHITE, false, 5.0 if moving else 3.0)


## Ô vuông mờ để thấy bản đồ đang dời; cỡ ô theo mức phóng.
func _draw_grid() -> void:
	var step := 100.0
	while step * view.get_scale().x < 60.0:
		step *= 2.0
	step *= view.get_scale().x
	var from := Vector2(fposmod(view.origin.x, step), fposmod(view.origin.y, step))
	while from.x < size.x:
		draw_line(Vector2(from.x, 0), Vector2(from.x, size.y), GRID, 1.0)
		from.x += step
	while from.y < size.y:
		draw_line(Vector2(0, from.y), Vector2(size.x, from.y), GRID, 1.0)
		from.y += step
