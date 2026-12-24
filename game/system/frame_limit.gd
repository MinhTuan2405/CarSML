extends Node
## Giới hạn số khung hình mỗi giây. Vsync là chính, giới hạn này chặn vẽ thừa khi vsync không có tác dụng (driver ép tắt,
## cửa sổ bị che) và giảm hẳn khi người chơi chuyển sang cửa sổ khác hoặc thu nhỏ game.
##
## Mặc định theo tần số màn hình. Nơi khác (menu cài đặt, `--max-fps`) cứ gán `Engine.max_fps` như thường: giá trị đó được
## giữ làm mức mới khi cửa sổ đang ở trước, 0 là không giới hạn.

const FOLLOW_SCREEN := -1
const UNKNOWN_SCREEN_FPS := 60
const BACKGROUND_FPS := 20
## Vật lý chạy tối đa 8 nhịp 1/60 giây mỗi khung hình, thấp hơn 8 FPS thì game bị chậm lại.
const MINIMIZED_FPS := 10

var _wanted := FOLLOW_SCREEN
var _written := 0
var _focused := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Engine.max_fps > 0:
		_wanted = Engine.max_fps
	_written = Engine.max_fps
	_update()


func _process(_delta: float) -> void:
	_update()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true


func _update() -> void:
	if Engine.max_fps != _written:
		_wanted = Engine.max_fps
	# Chạy headless thì Godot luôn báo cửa sổ đang thu nhỏ.
	var minimized := DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED
	_written = target(_wanted, DisplayServer.screen_get_refresh_rate(), _focused, minimized)
	if Engine.max_fps != _written:
		Engine.max_fps = _written


## Giới hạn nên dùng lúc này. `refresh` âm hoặc quá thấp là không đọc được màn hình.
static func target(wanted: int, refresh: float, focused: bool, minimized: bool) -> int:
	var limit := wanted
	if wanted == FOLLOW_SCREEN:
		limit = roundi(refresh) if refresh >= 30.0 else UNKNOWN_SCREEN_FPS
	if focused and not minimized:
		return limit
	var low := MINIMIZED_FPS if minimized else BACKGROUND_FPS
	return low if limit == 0 else mini(limit, low)
