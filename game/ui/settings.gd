extends Node
## Autoload `Settings`: mọi cài đặt của người chơi. Đọc bằng `Settings.value("graphics")`, đổi bằng `set_value`: đổi xong là
## áp ngay và tự lưu vào `user://settings.json`.
##
## Chỉ hoạt động sau khi `start()` được gọi (boot.gd gọi khi mở game bình thường). Test lái, chụp ảnh và đo FPS không gọi, nên
## chúng luôn chạy với giá trị mặc định và không đụng tới file của người chơi.
##
## Thêm cài đặt: thêm một dòng ở SCHEMA, áp nó trong `_apply`, thêm hàng ở ui/settings_menu.gd (tay cầm: ui/controls_menu.gd) và chữ ở ui/texts.gd.

signal changed(key: String)

const SafeMode := preload("res://system/safe_mode.gd")
const FrameLimit := preload("res://system/frame_limit.gd")

const VERSION := 1
const FILE := "user://settings.json"
const SAVE_DELAY := 0.5
const MAX_FILE_BYTES := 65536

const SCHEMA := {
	"graphics": {"default": "high", "options": ["low", "medium", "high"]},
	"fullscreen": {"default": true},
	"vsync": {"default": true},
	"fps_limit": {"default": "screen", "options": ["screen", "30", "60", "120", "none"]},
	"volume_master": {"default": 1.0, "min": 0.0, "max": 1.0},
	"volume_car": {"default": 1.0, "min": 0.0, "max": 1.0},
	"steer_sensitivity": {"default": 1.0, "min": 0.5, "max": 2.0},
	"gear_assist": {"default": true},
	"gearbox": {"default": "auto", "options": ["auto", "manual"]},
	"aid_clutch": {"default": true},
	"aid_start": {"default": true},
	"aid_stall": {"default": true},
	"aid_hill": {"default": true},
	"aid_shift": {"default": false},
	"check_updates": {"default": true},
	"pad_dead_zone": {"default": 0.12, "min": 0.0, "max": 0.4},
	"pad_steer_curve": {"default": 1.7, "min": 1.0, "max": 3.0},
	"pad_rumble": {"default": true},
	# V05-02: ngày áp dụng luật, "YYYY-MM-DD"; rỗng là theo ngày của máy. Đổi ở ui/law_lookup.gd, đọc bằng `law_day()`.
	"law_date": {"default": "", "date": true},
	# HUD lúc lái (V04-11); đổi bằng phím `toggle_hud`.
	"hud": {"default": true},
}

## Mức đồ họa. "high" là đúng cấu hình trong project.godot và world/environment.gd, cũng là mức mà benchmark đo.
## shadow_distance, view_distance: mét. scale: phần độ phân giải mà cảnh 3D được vẽ, giao diện luôn vẽ đủ nét.
## detail, far: nhân tầm vẽ của chi tiết nhỏ và của vật ở xa; plants: phần cây xa và chuối được vẽ (world/lod.gd). Biển báo, đèn tín hiệu,
## vạch kẻ đường không nằm trong các số này: mức nào cũng như nhau. mirror_scale, mirror_period, mirror_msaa: cỡ, số khung hình giữa hai
## lần vẽ một gương, khử răng cưa của gương (player/mirrors.gd).
const GRAPHICS := {
	"low": {
		"msaa": Viewport.MSAA_DISABLED, "fxaa": true, "scale": 0.67,
		"shadow_size": 2048, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW, "shadow_distance": 90.0,
		"ssao": false, "ssil": false, "glow": false, "view_distance": 1100.0,
		"detail": 0.5, "far": 0.6, "plants": 0.45, "mirror_scale": 0.6, "mirror_period": 4, "mirror_msaa": Viewport.MSAA_DISABLED,
	},
	"medium": {
		"msaa": Viewport.MSAA_2X, "fxaa": false, "scale": 0.85,
		"shadow_size": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW, "shadow_distance": 150.0,
		"ssao": true, "ssil": false, "glow": true, "view_distance": 1700.0,
		"detail": 0.75, "far": 0.8, "plants": 0.75, "mirror_scale": 0.8, "mirror_period": 3, "mirror_msaa": Viewport.MSAA_2X,
	},
	"high": {
		"msaa": Viewport.MSAA_4X, "fxaa": false, "scale": 1.0,
		"shadow_size": 4096, "shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, "shadow_distance": 220.0,
		"ssao": true, "ssil": true, "glow": true, "view_distance": 2500.0,
		"detail": 1.0, "far": 1.0, "plants": 1.0, "mirror_scale": 1.0, "mirror_period": 3, "mirror_msaa": Viewport.MSAA_2X,
	},
}

## Giao diện thiết kế cho cỡ này rồi co theo cửa sổ.
const UI_SIZE := Vector2i(1920, 1080)
const WINDOW_SIZE := Vector2i(1920, 1080)
const MIN_WINDOW_SIZE := Vector2i(960, 540)

var _values := {}
## Giá trị chỉ cho lần chạy này, từ tham số dòng lệnh; không ghi vào file.
var _session := {}
## Khóa bị giữ cứng trong lần chạy này (chế độ an toàn): `set_value` và F11 không đổi được.
var _locked: Array = []
var _started := false
var _unsaved := false
var _timer := Timer.new()


func _init() -> void:
	_values = defaults()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer.one_shot = true
	_timer.wait_time = SAVE_DELAY
	_timer.timeout.connect(save)
	add_child(_timer)


## Đọc file, xét tham số dòng lệnh, áp mọi cài đặt. `--reset-settings` đưa về mặc định, `--windowed` ép chạy cửa sổ lần này,
## `--safe-mode` giữ cứng các cài đặt trong SafeMode.SETTINGS.
func start(args: PackedStringArray) -> void:
	_started = true
	_session = {}
	if args.has("--windowed"):
		_session.fullscreen = false
	_locked = []
	if args.has(SafeMode.FLAG):
		_session.merge(SafeMode.SETTINGS, true)
		_locked = SafeMode.SETTINGS.keys()
	if args.has("--reset-settings"):
		_values = defaults()
		_unsaved = true
		save()
	else:
		_values = _load()
	var window := get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = UI_SIZE
	window.min_size = MIN_WINDOW_SIZE
	# Tạo sẵn các bus của xe để âm lượng có chỗ áp trước khi xe xuất hiện.
	CarAudio._make_buses()
	for key: String in SCHEMA:
		_apply(key)


static func defaults() -> Dictionary:
	var out := {}
	for key: String in SCHEMA:
		out[key] = SCHEMA[key].default
	return out


func value(key: String) -> Variant:
	return _session.get(key, _values[key])


func is_locked(key: String) -> bool:
	return key in _locked


func set_value(key: String, to: Variant) -> void:
	if is_locked(key):
		return
	if not _valid(key, to):
		push_error("Settings: giá trị không hợp lệ cho %s: %s" % [key, to])
		return
	var before: Variant = value(key)
	_session.erase(key)
	if _values[key] != to:
		_values[key] = to
		_unsaved = true
		_timer.start()
	if before != to:
		_apply(key)
		changed.emit(key)


## Khóa đang bị giữ cứng vẫn về mặc định trong file, để người phải vào chế độ an toàn sửa được cài đặt đã làm hỏng game.
func reset() -> void:
	for key: String in SCHEMA:
		if is_locked(key) and _values[key] != SCHEMA[key].default:
			_values[key] = SCHEMA[key].default
			_unsaved = true
			_timer.start()
		set_value(key, SCHEMA[key].default)


## Mức đồ họa đang dùng, một dòng trong GRAPHICS.
func graphics() -> Dictionary:
	return GRAPHICS[value("graphics")]


## Mức để đưa cho `FrameLimit.ask` khi đang lái.
func fps_limit() -> int:
	match value("fps_limit"):
		"screen":
			return FrameLimit.FOLLOW_SCREEN
		"none":
			return FrameLimit.UNLIMITED
	return int(value("fps_limit"))


## Ngày mà luật trong game đang áp dụng.
func law_day() -> String:
	var picked: String = value("law_date")
	return picked if picked != "" else Time.get_date_string_from_system()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not _started or key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F11 or (key.alt_pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		get_viewport().set_input_as_handled()
		set_value("fullscreen", not value("fullscreen"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		save()


## Ghi file tạm rồi đổi tên, để tắt máy giữa chừng không làm hỏng file đang có.
func save() -> void:
	if not _unsaved or not _started:
		return
	if write_values(FILE, _values):
		_unsaved = false


## Ghi `values` vào file cùng khuôn mà `_read` đọc; player/seat.gd cũng dùng. Trả false nếu không ghi được.
static func write_values(path: String, values: Dictionary) -> bool:
	var text := JSON.stringify({"version": VERSION, "values": values}, "  ")
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null or not file.store_string(text + "\n"):
		push_warning("Không lưu được cài đặt: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.flush()
	file.close()
	var error := DirAccess.rename_absolute(temp, path)
	if error != OK:
		push_warning("Không lưu được cài đặt: %s" % error_string(error))
	return error == OK


## Khóa nào thiếu hoặc sai kiểu thì lấy mặc định, các khóa khác vẫn giữ. Khóa lạ (của bản mới hơn) bỏ qua.
func _load() -> Dictionary:
	var out := defaults()
	# Máy tắt đúng lúc đổi tên thì chỉ còn file tạm.
	for path: String in [FILE, FILE + ".tmp"]:
		var saved := _read(path)
		if saved.is_empty():
			continue
		for key: String in SCHEMA:
			if saved.has(key) and _valid(key, saved[key]):
				out[key] = saved[key]
		return out
	return out


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES:
		push_warning("Bỏ qua file cài đặt không đọc được: %s" % path)
		return {}
	var json := JSON.new()
	var bytes := file.get_buffer(file.get_length())
	if json.parse(bytes.get_string_from_utf8()) == OK and json.data is Dictionary and json.data.get("values") is Dictionary:
		return json.data.values
	push_warning("File cài đặt hỏng, dùng mặc định: %s" % path)
	return {}


static func _valid(key: String, v: Variant) -> bool:
	if not SCHEMA.has(key):
		return false
	var rule: Dictionary = SCHEMA[key]
	if typeof(v) != typeof(rule.default):
		return false
	if rule.has("date"):
		return v == "" or ClassDB.instantiate("CarSmlLaw").call("is_date", v)
	if rule.has("options"):
		return v in rule.options
	if rule.has("min"):
		return is_finite(v) and v >= rule.min and v <= rule.max
	return true


## Áp phần thuộc về cửa sổ, âm thanh và bộ vẽ chung. Phần nằm trong cảnh chơi (nắng, sương, bộ lái) do ui/shell.gd áp khi
## nghe `changed`; hộp số và hỗ trợ lái do player/gearbox_setup.gd.
func _apply(key: String) -> void:
	if not _started:
		return
	match key:
		"graphics":
			var g := graphics()
			var view := get_window()
			view.msaa_3d = g.msaa
			view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if g.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
			view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if g.scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
			view.scaling_3d_scale = g.scale
			RenderingServer.directional_shadow_atlas_set_size(g.shadow_size, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(g.shadow_filter)
		"fullscreen":
			_apply_window()
		"vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if value(key) else DisplayServer.VSYNC_DISABLED)
		"volume_master":
			_set_volume(&"Master", value(key))
		"volume_car":
			_set_volume(CarAudio.BUS_SFX, value(key))


static func _set_volume(bus: StringName, volume: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(i, volume <= 0.0)


func _apply_window() -> void:
	var window := get_window()
	if value("fullscreen"):
		# Cửa sổ không viền phủ kín màn hình, giữ độ phân giải của màn hình.
		window.mode = Window.MODE_FULLSCREEN
		return
	window.mode = Window.MODE_WINDOWED
	var frame := window.get_size_with_decorations() - window.size
	var place := windowed_rect(DisplayServer.screen_get_usable_rect(window.current_screen), frame)
	window.size = place.size
	window.position = place.position


## Chỗ đặt phần trong của cửa sổ: tỉ lệ 16:9, nằm giữa và lọt trong vùng làm việc (đã trừ thanh taskbar), kể cả viền và
## thanh tiêu đề `frame`.
static func windowed_rect(usable: Rect2i, frame: Vector2i) -> Rect2i:
	var room := usable.size - frame
	var fit := minf(1.0, minf(float(room.x) / WINDOW_SIZE.x, float(room.y) / WINDOW_SIZE.y))
	var size := Vector2i(Vector2(WINDOW_SIZE) * maxf(fit, 0.1))
	# Viền dưới và hai bên mỏng, gần hết phần cao thêm là thanh tiêu đề ở trên.
	var top := maxi(frame.y - frame.x / 2, 0)
	return Rect2i(usable.position + (room - size) / 2 + Vector2i(frame.x / 2, top), size)
