extends CanvasLayer
## Lớp thông tin F3: card đang vẽ, driver, độ phân giải, vsync, FPS, thời gian khung hình. Kèm câu báo lúc mở game (ví dụ không
## chuyển được sang card rời), hiện vài giây dù lớp F3 đang tắt.

const GpuInfo := preload("res://system/gpu_info.gd")
const Startup := preload("res://system/startup.gd")

const ACTION := "perf_overlay"
const REFRESH_SECONDS := 0.5
const NOTICE_SECONDS := 15.0
const MARGIN := 24.0
## Chỗ của câu báo khi lái: bên phải lớp F3, bên trái gương trong xe.
const MESSAGE_AT := Vector2(620, 24)

## Bề ngang cột nút của menu chính khi nó đang mở, vỏ game đặt; bằng 0 khi không có cột đó. Lớp F3 đứng bên phải cột để không che
## logo và nút, câu báo xuống dưới lớp F3.
var menu_width := 0.0

var info := _panel(Color("f2a71b"))
var message := _panel(Color("e0562f"))

var _last := 0
var _elapsed := 0.0
var _frames := 0
var _slowest := 0.0
var _notice_left := NOTICE_SECONDS


func _ready() -> void:
	# Dưới bảng hướng dẫn phím (20).
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	info.visible = false
	add_child(info)
	message.custom_minimum_size.x = 670
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(message)
	message.text = Startup.notice
	message.visible = message.text != ""
	_arrange()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION):
		toggle()


func toggle() -> void:
	info.visible = not info.visible
	info.text = "\n".join(GpuInfo.lines())
	_restart()


## Đo bằng đồng hồ thật, `delta` bị Godot làm mượt.
func _process(delta: float) -> void:
	_arrange()
	if message.visible:
		_notice_left -= delta
		message.visible = _notice_left > 0.0
	if not info.visible:
		return
	var now := Time.get_ticks_usec()
	var frame := (now - _last) / 1000.0
	_last = now
	_elapsed += frame
	_frames += 1
	_slowest = maxf(_slowest, frame)
	if _elapsed >= REFRESH_SECONDS * 1000.0:
		var average := _elapsed / _frames
		var lines := GpuInfo.lines()
		lines.append("FPS: %.0f, khung hình %.1f ms, chậm nhất %.1f ms" % [1000.0 / average, average, _slowest])
		info.text = "\n".join(lines)
		info.reset_size()
		_restart()


func _arrange() -> void:
	info.position = Vector2(menu_width + MARGIN, MARGIN)
	message.position = MESSAGE_AT
	if menu_width > 0.0 and info.visible:
		message.position = info.position + Vector2(0, info.size.y + MARGIN / 2)


func _restart() -> void:
	_last = Time.get_ticks_usec()
	_elapsed = 0.0
	_frames = 0
	_slowest = 0.0


func _panel(edge: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", load("res://tex/font.ttf"))
	l.add_theme_font_size_override("font_size", 22)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.11, 0.19, 0.88)
	box.border_color = edge
	box.border_width_left = 5
	box.set_corner_radius_all(6)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	l.add_theme_stylebox_override("normal", box)
	return l
