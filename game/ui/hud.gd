extends CanvasLayer
## Chữ và hình trên màn hình khi lái. Góc trái dưới: giới hạn tốc độ của đoạn đang đi, trên nó là các cảnh báo đang xảy ra; ở camera sau xe
## có thêm tốc độ, số và chỉ dẫn rẽ. Ở ghế lái thì những thứ đó đã có trên táp-lô và GPS nên không lặp lại. Góc phải dưới: thẻ phím.
## Phím `toggle_hud` tắt hết, trừ câu báo giữa màn hình (đã đến, lỗi mở cảnh).

const MenuTheme := preload("res://ui/menu_theme.gd")
const Texts := preload("res://ui/texts.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const NavHint := preload("res://ui/nav_hint.gd")
const Keys := preload("res://ui/hud_keys.gd")
const Limit := preload("res://ui/hud_limit.gd")
const Warnings := preload("res://ui/hud_warnings.gd")

const EDGE := 24.0
const GAP := 10
const SPEED_SIZE := 60
## Hỏi mạng đường và xét cảnh báo 10 lần mỗi giây: ở 100 km/h xe đi chưa tới 3 m giữa hai lần.
const PERIOD := 0.1

## Xe đang lái.
var car: Node3D
## Camera của người chơi (player/car_camera.gd), để biết đang nhìn từ ngoài hay từ ghế lái.
var camera: Node3D
## `CarSmlRoads` của mạng đang chơi, nguồn của giới hạn tốc độ; null thì không hiện giới hạn.
var net: RefCounted
## world/environment.gd, để biết trời tối; null thì coi như ban ngày.
var sky: Node3D

## Mọi thứ mà phím bật tắt HUD ẩn đi.
var body := Control.new()
var keys := Keys.new()
var limit := Limit.new()
var warnings := Warnings.new()
## Tốc độ và số, chỉ ở camera sau xe.
var drive := PanelContainer.new()
var speed := _drive_label(SPEED_SIZE, MenuTheme.WHITE)
var gear := _drive_label(SPEED_SIZE, MenuTheme.AMBER)
## "Chết máy", "Máy tắt"...; rỗng khi máy đang nổ.
var engine := _drive_label(30, MenuTheme.AMBER)
## Mũi tên và khoảng cách tới chỗ rẽ kế, trên dòng tốc độ.
var nav := NavHint.new()

var _nav_room := Control.new()
var _banner := Label.new()
var _speed_shown := -1
var _wait := 0.0


func _ready() -> void:
	# Chạy sau xe và camera để hiện số của đúng khung hình này.
	process_priority = 1
	body.theme = MenuTheme.theme()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.visible = Settings.value("hud")
	add_child(body)
	_build_corner()
	body.add_child(keys)
	keys.anchor_left = 1.0
	keys.anchor_right = 1.0
	keys.anchor_top = 1.0
	keys.anchor_bottom = 1.0
	keys.offset_left = -EDGE - Keys.WIDTH
	keys.offset_right = -EDGE
	keys.offset_top = -EDGE
	keys.offset_bottom = -EDGE
	keys.grow_vertical = Control.GROW_DIRECTION_BEGIN
	keys.show_for(false)
	_build_banner()


func _process(delta: float) -> void:
	body.visible = Settings.value("hud")
	var outside: bool = car != null and camera != null and not camera.in_cabin
	drive.visible = outside
	nav.refresh(outside)
	_nav_room.visible = nav.visible
	if car == null or car.state.is_empty():
		return
	keys.show_for(car.state.manual)
	keys.advance(delta, car.state.speed_kmh)
	if outside:
		# Đọc từ bảng đồng hồ nên hai nơi không bao giờ hiện khác nhau.
		show_drive(car.dashboard.reading())
	_wait -= delta
	if _wait <= 0.0:
		_wait = PERIOD
		_look_around()


## `reading` là kết quả của `dashboard.reading()`.
func show_drive(reading: Dictionary) -> void:
	if reading.speed_number != _speed_shown:
		_speed_shown = reading.speed_number
		speed.text = str(_speed_shown)
	gear.text = reading.gear_text
	engine.text = reading.engine_text
	engine.visible = reading.engine_text != ""


func show_banner(text: String) -> void:
	_banner.text = text
	_banner.visible = text != ""
	_banner.reset_size()


## Câu đang hiện, rỗng là không có: ai muốn báo việc nhỏ thì xem trước để không đè câu của phần khác.
func banner_text() -> String:
	return _banner.text


## Bật tắt HUD, nhớ cho lần chơi sau. Trả câu nhắc khi vừa tắt, để người chơi biết phím bật lại.
func toggle() -> String:
	Settings.set_value("hud", not Settings.value("hud"))
	body.visible = Settings.value("hud")
	return "" if body.visible else Texts.t("hud_is_off") % KeyGuide.keys_of("toggle_hud")[0]


func _look_around() -> void:
	# Ngoài mọi mặt đường thì `locate` trả rỗng: không có giới hạn nào để hiện.
	var here: Dictionary = net.call("locate", car.position, -car.rotation.y) if net else {}
	limit.kmh = roundi(here.get("speed_kmh", 0.0))
	warnings.refresh(car.dashboard.reading().speed_number, limit.kmh, car.lights.state, sky != null and sky.is_night())


func _build_corner() -> void:
	var corner := VBoxContainer.new()
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.add_theme_constant_override("separation", GAP)
	body.add_child(corner)
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, int(EDGE))
	corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	corner.add_child(warnings)
	# nav_hint.gd tự tính chỗ từ góc trái dưới của cha nó; dời gốc đó để nó nằm vừa trong ô này.
	_nav_room.custom_minimum_size.y = NavHint.HEIGHT
	_nav_room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var origin := Control.new()
	origin.position = Vector2(-NavHint.EDGE, NavHint.HEIGHT + NavHint.ABOVE)
	origin.add_child(nav)
	_nav_room.add_child(origin)
	_nav_room.visible = false
	nav.visible = false
	corner.add_child(_nav_room)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", GAP)
	corner.add_child(row)
	row.add_child(limit)
	row.add_child(drive)
	drive.add_theme_stylebox_override("panel", MenuTheme._box(Color(MenuTheme.NAVY, 0.82), Color.TRANSPARENT, 0, 12, 20, 0))
	drive.custom_minimum_size.y = Limit.SIZE
	drive.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drive.visible = false
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	drive.add_child(line)
	var unit := _drive_label(26, MenuTheme.MUTED)
	unit.text = "km/h"
	for l: Label in [speed, unit, gear, engine]:
		line.add_child(l)
	# Đủ chỗ cho ba chữ số và "D8", để số nhảy mà chữ bên cạnh đứng yên.
	var font := MenuTheme.theme().default_font
	speed.custom_minimum_size.x = font.get_string_size("000", HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_SIZE).x
	speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gear.custom_minimum_size.x = font.get_string_size("D8", HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_SIZE).x
	engine.visible = false


func _build_banner() -> void:
	_banner.theme = MenuTheme.theme()
	_banner.add_theme_font_size_override("font_size", 40)
	_banner.add_theme_stylebox_override("normal", MenuTheme._box(Color(MenuTheme.NAVY, 0.88), Color.TRANSPARENT, 0, 12, 32, 16))
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.visible = false
	add_child(_banner)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, int(EDGE))
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH


static func _drive_label(size: int, color: Color) -> Label:
	var l := MenuTheme.label("", size, color)
	l.size_flags_vertical = Control.SIZE_SHRINK_END
	# Chữ nhỏ nâng lên cho chân chữ ngang với số tốc độ.
	var font := MenuTheme.theme().default_font
	var lift := StyleBoxEmpty.new()
	lift.content_margin_bottom = font.get_descent(SPEED_SIZE) - font.get_descent(size)
	l.add_theme_stylebox_override("normal", lift)
	return l
