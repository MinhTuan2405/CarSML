extends Node
## Nơi duy nhất quyết định `Engine.max_fps`. Vsync là chính, giới hạn này chặn vẽ thừa khi vsync không có tác dụng (driver ép tắt,
## cửa sổ bị che) và giảm hẳn khi người chơi chuyển sang cửa sổ khác hoặc thu nhỏ game.
##
## Nơi khác muốn đổi thì gọi `FrameLimit.ask(...)`, không gán `Engine.max_fps`: ui/shell.gd gọi theo menu, đang lái hay đang tải bản
## mới. startup.gd tạo node này; các chế độ thử không tạo nên chạy hết sức.

const UNLIMITED := 0
const FOLLOW_SCREEN := -1
const UNKNOWN_SCREEN_FPS := 60
const BACKGROUND_FPS := 20
## Vật lý chạy tối đa 8 nhịp 1/60 giây mỗi khung hình, thấp hơn 8 FPS thì game bị chậm lại.
const MINIMIZED_FPS := 10

static var _wanted := FOLLOW_SCREEN
static var _busy := false
static var _active: Node

var _focused := true


## Mức mới: số FPS, UNLIMITED hoặc FOLLOW_SCREEN. `busy`: có việc chạy theo khung hình (tải file) nên không giảm khi mất focus.
static func ask(fps: int, busy := false) -> void:
	_wanted = fps
	_busy = busy
	if is_instance_valid(_active):
		_active._update()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_active = self
	_update()


func _process(_delta: float) -> void:
	_update()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true


func _update() -> void:
	# Chạy headless thì Godot luôn báo cửa sổ đang thu nhỏ.
	var minimized := DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED
	var limit := target(_wanted, DisplayServer.screen_get_refresh_rate(), _focused or _busy, minimized and not _busy)
	if Engine.max_fps != limit:
		Engine.max_fps = limit


## Giới hạn nên dùng lúc này. `refresh` âm hoặc quá thấp là không đọc được màn hình.
static func target(wanted: int, refresh: float, focused: bool, minimized: bool) -> int:
	var limit := wanted
	if wanted == FOLLOW_SCREEN:
		limit = roundi(refresh) if refresh >= 30.0 else UNKNOWN_SCREEN_FPS
	if focused and not minimized:
		return limit
	var low := MINIMIZED_FPS if minimized else BACKGROUND_FPS
	return low if limit == UNLIMITED else mini(limit, low)
