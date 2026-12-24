extends Node
## Vỏ của game: menu chính, tạm dừng, cài đặt, và cảnh chơi ở dưới. Cảnh chơi (main.tscn) chỉ tải một lần rồi giữ suốt; ở
## menu nó đứng yên làm nền, bấm lái thì đưa xe về điểm đầu và cho chạy tiếp. Cả menu chính lẫn tạm dừng đều dừng thật bằng
## `SceneTree.paused`, nên phím bấm trong menu không tới được xe.

enum State { MENU, DRIVING, PAUSED }

const MAIN_SCENE := "res://main.tscn"
const MODELS := "res://models"
const KEY_GUIDE := "res://ui/key_guide.gd"
const Look := preload("res://ui/menu_theme.gd")
const MainMenu := preload("res://ui/main_menu.gd")
const PauseMenu := preload("res://ui/pause_menu.gd")
const SettingsMenu := preload("res://ui/settings_menu.gd")
const KeyTable := preload("res://ui/key_table.gd")
const Updater := preload("res://update/updater.gd")
const Layers := preload("res://world/layers.gd")

## Máy ảnh của nền menu, so với gốc xe. Nhìn lệch sang trái xe để xe nằm ở phần màn hình không bị cột nút che.
const BACKDROP_EYE := Vector3(-3.4, 1.35, -5.4)
const BACKDROP_LOOK := Vector3(0.95, 0.72, -0.3)
const BACKDROP_FOV := 42.0
## Ngoài lúc lái thì vẽ chậm lại cho nhẹ máy.
const MENU_FPS := 30
## Đang tải bản mới thì mỗi khung hình lấy được một khối dữ liệu, nên phải chạy nhanh hơn.
const DOWNLOAD_FPS := 120
const FADE_SECONDS := 0.15
## Cảnh chạy vài khung hình rồi mới dừng, để gương và bản đồ kịp vẽ lần đầu.
const SETTLE_FRAMES := 4

var state := State.MENU
var world: Node3D
var updater := Updater.new()
var main_menu: MainMenu
## Các màn hình đang mở chồng lên nhau, cái cuối ở trên cùng.
var screens: Array[Node] = []

## Bảng phím của ui/key_guide.gd khi mở từ menu. Bảng này tự giữ phím và tự đóng bằng Esc.
var key_guide: Node

var _ui := CanvasLayer.new()
var _backdrop := Camera3D.new()
var _drive_camera: Camera3D
var _was_inside := true
var _seconds := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not InputMap.has_action("pause"):
		InputMap.add_action("pause")
		var esc := InputEventKey.new()
		esc.physical_keycode = KEY_ESCAPE
		InputMap.action_add_event("pause", esc)
	updater.changed.connect(_pace)
	_rest(true)
	RenderingServer.set_default_clear_color(Look.NAVY)
	add_child(updater)
	_ui.layer = 10
	add_child(_ui)
	main_menu = MainMenu.new(updater)
	main_menu.chosen.connect(act)
	_open(main_menu)
	Settings.changed.connect(_apply_setting)

	updater.setup(launch_args())
	if Settings.value("check_updates") and updater.can_install():
		updater.check(false)
	_load_world()


## Tham số lúc mở game, kể cả những cái Godot tự xử lý.
static func launch_args() -> PackedStringArray:
	if ClassDB.class_exists("CarSmlCore"):
		return ClassDB.instantiate("CarSmlCore").call("launch_args")
	return OS.get_cmdline_args() + OS.get_cmdline_user_args()


## Nạp model ở luồng nền để menu vẫn mượt, rồi mới dựng cảnh.
func _load_world() -> void:
	var files: Array[String] = []
	if DirAccess.dir_exists_absolute(MODELS):
		for file in ResourceLoader.list_directory(MODELS):
			if file.ends_with(".glb"):
				files.append(MODELS.path_join(file))
				ResourceLoader.load_threaded_request(files[-1])
	# Giữ tham chiếu tới khi cảnh dựng xong, kẻo vừa nạp đã bị bỏ.
	var kept := []
	for file in files:
		while ResourceLoader.load_threaded_get_status(file) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		kept.append(ResourceLoader.load_threaded_get(file))
	await get_tree().process_frame
	world = load(MAIN_SCENE).instantiate()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	move_child(world, 0)
	if world.error == "":
		for key: String in Settings.SCHEMA:
			_apply_setting(key)
		_backdrop.fov = BACKDROP_FOV
		_backdrop.near = 0.1
		_backdrop.cull_mask = Layers.MAIN_CAMERA
		add_child(_backdrop)
		_show_backdrop()
		for i in SETTLE_FRAMES:
			await get_tree().process_frame
	world.hud.visible = false
	get_tree().paused = true
	main_menu.set_world_ready(world.error)
	if screens[-1] is SettingsMenu:
		# Mở cài đặt lúc cảnh đang tải thì chưa biết bộ lái hỗ trợ gì, giờ dựng lại cho đủ hàng.
		_back()
		_open_settings()


## Việc của một nút trong menu.
func act(action: String) -> void:
	match action:
		"start":
			world.restart()
			_drive()
		"resume":
			_resume()
		"restart":
			world.restart()
			_resume()
		"settings":
			_open_settings()
		"keys":
			_open_keys()
		"main_menu":
			_to_main_menu()
		"back":
			_back()
		"quit":
			get_tree().quit()


func pause() -> void:
	# Đã dừng vì việc khác, như đang xem bảng hướng dẫn phím, thì thôi.
	if state != State.DRIVING or get_tree().paused:
		return
	state = State.PAUSED
	get_tree().paused = true
	_rest(true)
	var menu := PauseMenu.new()
	menu.chosen.connect(act)
	_open(menu)


func _drive() -> void:
	if is_instance_valid(_drive_camera):
		_drive_camera.make_current()
	world.car.set_seen_from_inside(_was_inside)
	_resume()


func _resume() -> void:
	_close_all()
	state = State.DRIVING
	world.hud.visible = true
	_rest(false)
	get_tree().paused = false


func _to_main_menu() -> void:
	_close_all()
	state = State.MENU
	get_tree().paused = true
	_rest(true)
	world.hud.visible = false
	world.restart()
	_show_backdrop()
	_open(main_menu)


func _rest(on: bool) -> void:
	_pace()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_HIDDEN


func _pace() -> void:
	if state == State.DRIVING:
		Engine.max_fps = Settings.fps_limit()
	else:
		Engine.max_fps = DOWNLOAD_FPS if updater.state == Updater.State.DOWNLOADING else MENU_FPS


## Chuyển sang máy ảnh nền, nhớ máy ảnh đang lái để trả lại.
func _show_backdrop() -> void:
	_drive_camera = get_viewport().get_camera_3d()
	if _drive_camera:
		var eye: Vector3 = world.car.global_transform.affine_inverse() * _drive_camera.global_position
		_was_inside = absf(eye.x) < 0.95 and absf(eye.z) < 2.0 and eye.y < 1.5
	world.car.set_seen_from_inside(false)
	_move_backdrop()
	_backdrop.make_current()


func _move_backdrop() -> void:
	# Lắc rất chậm quanh xe.
	var sway := Basis(Vector3.UP, sin(_seconds * 0.12) * 0.1)
	var car: Transform3D = world.car.global_transform
	_backdrop.look_at_from_position(car * (sway * BACKDROP_EYE), car * (sway * BACKDROP_LOOK))


func _process(delta: float) -> void:
	if state == State.MENU and _backdrop.is_inside_tree():
		_seconds += delta
		_move_backdrop()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	get_viewport().set_input_as_handled()
	if state == State.DRIVING:
		pause()
	else:
		_back()


func _notification(what: int) -> void:
	# Chuyển sang cửa sổ khác thì dừng, kẻo xe chạy tiếp với phím đang giữ.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		pause()


## Đóng màn hình trên cùng. Ở tạm dừng mà chỉ còn menu tạm dừng thì lái tiếp; menu chính thì không đóng.
func _back() -> void:
	if key_guide:
		key_guide.call("close")
	elif screens.size() > 1:
		_close(screens.pop_back())
		_focus_top()
	elif state == State.PAUSED:
		_resume()


func _open_settings() -> void:
	var menu := SettingsMenu.new(updater, world.car.driver if world else null)
	menu.chosen.connect(act)
	_open(menu)


func _open_keys() -> void:
	# Bảng phím đầy đủ là của V01-08; clone chưa có thì dùng bảng tạm.
	if ResourceLoader.exists(KEY_GUIDE):
		key_guide = load(KEY_GUIDE).new()
		add_child(key_guide)
		screens[-1].visible = false
		key_guide.connect("closed", func() -> void:
			key_guide.queue_free()
			key_guide = null
			_focus_top())
		key_guide.call("open")
		return
	var table := KeyTable.new()
	table.chosen.connect(act)
	_open(table)


func _open(screen: Control) -> void:
	if not screens.is_empty():
		screens[-1].visible = false
	screens.append(screen)
	if screen.get_parent() == null:
		_ui.add_child(screen)
	_focus_top()


func _focus_top() -> void:
	var screen: Control = screens[-1]
	screen.visible = true
	screen.modulate.a = 0.0
	create_tween().tween_property(screen, "modulate:a", 1.0, FADE_SECONDS)
	screen.call("focus_first")


## Menu chính giữ lại để dùng tiếp, các màn hình khác dựng mới mỗi lần mở.
func _close(screen: Node) -> void:
	screen.visible = false
	if screen != main_menu:
		screen.queue_free()


func _close_all() -> void:
	for screen in screens:
		_close(screen)
	screens.clear()


## Phần cài đặt nằm trong cảnh chơi.
func _apply_setting(key: String) -> void:
	if key == "fps_limit":
		_pace()
	if world == null or world.error != "":
		return
	if key == "graphics":
		var g := Settings.graphics()
		world.surroundings.apply_quality(g)
		_backdrop.far = g.view_distance
		for camera: Camera3D in world.find_children("*", "Camera3D", true, false):
			# Gương đã có tầm nhìn riêng, chỉ rút ngắn chứ không nới ra.
			var own: float = camera.get_meta("own_far", camera.far)
			camera.set_meta("own_far", own)
			camera.far = minf(own, g.view_distance)
	elif key in ["steer_sensitivity", "gear_assist"] and world.car.driver != null and key in world.car.driver:
		world.car.driver.set(key, Settings.value(key))
