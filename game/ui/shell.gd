extends Node
## Vỏ của game: menu chính, tạm dừng, cài đặt, và cảnh chơi ở dưới. Cảnh chơi (main.tscn) chỉ tải một lần rồi giữ suốt; ở
## menu nó đứng yên làm nền, bấm lái thì đưa xe về điểm đầu và cho chạy tiếp. Cả menu chính lẫn tạm dừng đều dừng thật bằng
## `SceneTree.paused`, nên phím bấm trong menu không tới được xe.

enum State { MENU, DRIVING, PAUSED }

const MAIN_SCENE := "res://main.tscn"
const MODELS := "res://models"
const Look := preload("res://ui/menu_theme.gd")
const MainMenu := preload("res://ui/main_menu.gd")
const PauseMenu := preload("res://ui/pause_menu.gd")
const SettingsMenu := preload("res://ui/settings_menu.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const ControlsMenu := preload("res://ui/controls_menu.gd")
const Bindings := preload("res://input/bindings.gd")
const WheelMenu := preload("res://ui/wheel_menu.gd")
const WheelProfiles := preload("res://input/wheel_profiles.gd")
const Texts := preload("res://ui/texts.gd")
const SeatMenu := preload("res://ui/seat_menu.gd")
const Seat := preload("res://player/seat.gd")
const FrameLimit := preload("res://system/frame_limit.gd")
const Relaunch := preload("res://system/relaunch.gd")
const Updater := preload("res://update/updater.gd")
const PlayerFile := preload("res://system/player_file.gd")
const TripSave := preload("res://system/trip_save.gd")
const ConfirmBox := preload("res://ui/confirm_box.gd")
const RouteMenu := preload("res://ui/route_menu.gd")
const LawMenu := preload("res://ui/law_menu.gd")
const LoadingCover := preload("res://ui/loading_cover.gd")
const LessonsMenu := preload("res://ui/lessons_menu.gd")
const LessonResult := preload("res://ui/lesson_result.gd")
const LessonRun := preload("res://lessons/lesson_run.gd")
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
var key_guide: KeyGuide

## Ghế và gương người chơi đã chỉnh, camera và gương cùng dùng.
var seat := Seat.new()

## Chuyến đang chạy: tự lưu, và nạp lại khi bấm "Tiếp tục chuyến đi".
var trips := TripSave.new()

## Bài tập đang mở, null khi không ở sân tập. Bài tập không phải một chuyến nên không đụng tới chuyến đang lưu.
var lesson: LessonRun

var _ui := CanvasLayer.new()
var _backdrop := Camera3D.new()
var _drive_camera: Camera3D
var _was_inside := true
var _seconds := 0.0
## Tuyến chọn ở màn hình chọn tuyến, `RouteMenu.picked()`.
var _picked := {}
## Giữ model trong bộ nhớ, để dựng cảnh của tuyến khác không phải nạp lại.
var _models: Array[Resource] = []
## Tấm che khi đang dựng cảnh khác; có nó thì mọi nút đều chờ.
var _cover: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not InputMap.has_action("pause"):
		InputMap.add_action("pause")
		var esc := InputEventKey.new()
		esc.physical_keycode = KEY_ESCAPE
		InputMap.action_add_event("pause", esc)
	Bindings.start(Relaunch.launch_args())
	WheelProfiles.start(Relaunch.launch_args())
	# Godot có sẵn D-pad và cần trái để đi giữa các nút, chỉ thiếu A để chọn và B để quay lại.
	for pair: Array in [["ui_accept", "b0"], ["ui_cancel", "b1"]]:
		if not InputMap.action_has_event(pair[0], Bindings.event_of(pair[1])):
			InputMap.action_add_event(pair[0], Bindings.event_of(pair[1]))
	updater.changed.connect(_pace)
	_rest(true)
	RenderingServer.set_default_clear_color(Look.NAVY)
	add_child(updater)
	add_child(trips)
	_ui.layer = 10
	add_child(_ui)
	main_menu = MainMenu.new(updater)
	main_menu.chosen.connect(act)
	_open(main_menu)
	Settings.changed.connect(_apply_setting)

	updater.setup(Relaunch.launch_args())
	if Settings.value("check_updates") and updater.can_install():
		updater.check(false)
	_load_world()


## Nạp model ở luồng nền để menu vẫn mượt, rồi mới dựng cảnh.
func _load_world() -> void:
	var files: Array[String] = []
	if DirAccess.dir_exists_absolute(MODELS):
		for file in ResourceLoader.list_directory(MODELS):
			if file.ends_with(".glb"):
				files.append(MODELS.path_join(file))
				ResourceLoader.load_threaded_request(files[-1])
	for file in files:
		while ResourceLoader.load_threaded_get_status(file) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		_models.append(ResourceLoader.load_threaded_get(file))
	await get_tree().process_frame
	# Có chuyến đang lưu thì mở đúng mạng và tuyến của nó, không phải tuyến mặc định.
	trips.peek()
	# Khi phát triển, `--road` mở mạng khác trước; chuyến đang lưu vẫn nằm ở nút Tiếp tục.
	var trip: Dictionary = {} if OS.get_cmdline_user_args().has("--road") else trips.saved
	await open_route(trip.get("road", ""), trip.get("route_id", ""))
	main_menu.set_trip(trips.saved, trips.broken)
	main_menu.set_world_ready(world.error)
	if screens[-1] is SettingsMenu:
		# Mở cài đặt lúc cảnh đang tải thì chưa biết bộ lái hỗ trợ gì, giờ dựng lại cho đủ hàng.
		_back()
		_open_settings()


## Nơi duy nhất dựng cảnh lái: mạng `road` (rỗng là mạng mặc định của main.gd), tuyến `route` (rỗng là tuyến đầu của mạng), đi qua các
## đoạn `way` (rỗng là đúng tuyến trong file). Đang mở đúng tuyến đó thì giữ cảnh, về ngay. Xong thì cảnh đứng yên làm nền menu.
func open_route(road := "", route := "", way := PackedStringArray()) -> void:
	if world and world.error == "" and world.road == road and route in ["", world.path.data.id]:
		world.set_way(way)
		return
	if world:
		_cover = LoadingCover.new()
		_ui.add_child(_cover)
		# Vẽ tấm che trước khi luồng chính bận dựng cảnh.
		for i in 2:
			await get_tree().process_frame
		if _backdrop.is_inside_tree():
			remove_child(_backdrop)
			# Godot giữ cờ này khi gỡ camera ra; còn nó thì lúc gắn lại camera nền giành chỗ trước camera lái của cảnh mới.
			_backdrop.current = false
		world.free()
		get_tree().paused = false
	world = load(MAIN_SCENE).instantiate()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	if road != "":
		world.road = road
	world.route = route
	world.way = way
	add_child(world)
	move_child(world, 0)
	if world.error == "":
		for key: String in Settings.SCHEMA:
			_apply_setting(key)
		seat.load_for(world.car.VEHICLE)
		world.camera.use_seat(seat)
		world.mirrors.seat = seat
		world.keyboard.seat_pressed.connect(_open_seat)
		world.keyboard.pad.lost.connect(func() -> void: pause(Texts.t("pad_lost")))
		world.keyboard.wheel.lost.connect(func(title: String) -> void: pause(Texts.t("wheel_lost") % title))
		_backdrop.fov = BACKDROP_FOV
		_backdrop.near = 0.1
		_backdrop.cull_mask = Layers.MAIN_CAMERA
		add_child(_backdrop)
		_show_backdrop()
		for i in SETTLE_FRAMES:
			await get_tree().process_frame
		trips.setup(world, false)
	world.hud.visible = false
	_make_room(screens[-1] == main_menu)
	get_tree().paused = true
	if _cover:
		_cover.queue_free()
		_cover = null


## Việc của một nút trong menu.
func act(action: String) -> void:
	if _cover:
		return
	match action:
		"start":
			var menu := RouteMenu.new(world.road, world.path.data.id, world.navigator.segments)
			menu.chosen.connect(act)
			_open(menu)
		"begin":
			_picked = screens[-1].picked()
			if trips.saved.is_empty():
				act("new_trip")
			else:
				var box := ConfirmBox.new(Texts.t("trip_ask"), Texts.t("trip_ask_text") % MainMenu.trip_text(trips.saved), "new_trip")
				box.chosen.connect(act)
				_open(box)
		"new_trip":
			if not _picked.is_empty():
				await open_route(_picked.road, _picked.route, _picked.segments)
				_picked = {}
			if world.error != "":
				_show_world_error()
				return
			world.restart()
			trips.begin()
			_drive()
		"continue":
			_continue_trip()
		"resume":
			_resume()
		"restart":
			world.restart()
			_resume()
		"laws":
			var menu := LawMenu.new()
			menu.chosen.connect(act)
			_open(menu)
		"settings":
			_open_settings()
		"controls":
			var menu := ControlsMenu.new()
			menu.chosen.connect(act)
			_open(menu)
		"wheel":
			var menu := WheelMenu.new()
			menu.chosen.connect(act)
			_open(menu)
		"seat":
			_open_seat()
		"keys":
			_open_keys()
		"learn":
			var menu := LessonsMenu.new()
			menu.chosen.connect(act)
			_open(menu)
		"lesson":
			_start_lesson(screens[-1].picked)
		"lesson_again":
			world.restart()
			_resume()
		"lesson_next":
			_start_lesson(LessonRun.after(lesson.id))
		"lesson_list":
			_to_main_menu()
			act("learn")
		"main_menu":
			_to_main_menu()
		"back":
			_back()
		"quit":
			trips.save()
			get_tree().quit()


## Xe đang chạy lúc lưu thì mở lại ở trạng thái tạm dừng, để người chơi kịp đặt tay vào phím.
func _continue_trip() -> void:
	var moving: bool = trips.saved.moving
	await open_route(trips.saved.road, trips.saved.route_id)
	if world.error != "":
		_show_world_error()
		return
	if not trips.resume():
		world.restart()
		main_menu.set_trip(trips.saved, trips.broken)
		_focus_top()
		return
	_drive()
	if not moving:
		return
	pause()
	# Cho cảnh chạy vài khung hình mà xe đứng yên, để camera, gương và bản đồ vẽ đúng chỗ mới sau menu tạm dừng.
	var seconds: float = world.seconds
	world.car.set_process(false)
	get_tree().paused = false
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	world.car.set_process(true)
	world.seconds = seconds
	get_tree().paused = state != State.DRIVING


## Mở bài tập `info` (một mục của `LessonRun.all()`) ở sân của nó. Đang ở đúng sân thì vào ngay, không dựng lại cảnh.
func _start_lesson(info: Dictionary) -> void:
	_leave_lesson()
	await open_route(info.road, info.route)
	if world.error != "":
		_show_world_error()
		return
	lesson = LessonRun.new(world, info.id)
	world.add_child(lesson)
	var problem := lesson.begin()
	if problem != "":
		push_error(problem)
		_to_main_menu()
		main_menu.show_problem(Texts.t("lesson_failed_open") % problem)
		return
	lesson.finished.connect(_on_lesson_finished)
	# Sang bài kế thì camera lái đang dùng vẫn còn nguyên, không phải lấy lại từ nền menu.
	if state == State.MENU:
		_drive()
	else:
		_resume()


func _on_lesson_finished() -> void:
	if state == State.PAUSED:
		return
	state = State.PAUSED
	get_tree().paused = true
	_rest(true)
	var result := LessonResult.new(lesson)
	result.chosen.connect(act)
	_open(result)


func _leave_lesson() -> void:
	if lesson:
		lesson.leave()
		lesson.free()
		lesson = null


func _show_world_error() -> void:
	while screens.size() > 1:
		_close(screens.pop_back())
	_focus_top()
	main_menu.set_world_ready(world.error)


func pause(note := "") -> void:
	# Đã dừng vì việc khác, như đang xem bảng hướng dẫn phím, thì thôi.
	if state != State.DRIVING or get_tree().paused:
		return
	state = State.PAUSED
	get_tree().paused = true
	_rest(true)
	var menu := PauseMenu.new(note)
	menu.chosen.connect(act)
	_open(menu)


func _drive() -> void:
	PlayerFile.damaged.clear()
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
	_leave_lesson()
	if trips.state == TripSave.State.IDLE:
		# Vừa học lái, không có chuyến nào đang chạy. Chuyến đang lưu ở mạng khác sân tập: đọc theo cảnh thì nó bị coi là hỏng.
		trips.peek()
	else:
		trips.leave()
	world.restart()
	main_menu.set_trip(trips.saved, trips.broken)
	_show_backdrop()
	_open(main_menu)


func _rest(on: bool) -> void:
	_pace()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_HIDDEN


func _pace() -> void:
	if state == State.DRIVING:
		FrameLimit.ask(Settings.fps_limit())
	elif updater.state == Updater.State.DOWNLOADING:
		FrameLimit.ask(DOWNLOAD_FPS, true)
	else:
		FrameLimit.ask(MENU_FPS)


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
	if state == State.MENU and _backdrop.is_inside_tree() and not _cover:
		_seconds += delta
		_move_backdrop()


func _unhandled_input(event: InputEvent) -> void:
	var back := event is InputEventJoypadButton and event.is_action_pressed("ui_cancel") and state != State.DRIVING
	if not back and not event.is_action_pressed("pause"):
		return
	get_viewport().set_input_as_handled()
	if _cover:
		return
	if state == State.DRIVING:
		pause()
	else:
		_back()


func _notification(what: int) -> void:
	# Thoát khi cảnh chưa tải xong thì máy ảnh nền chưa nằm trong cây, không ai xóa hộ.
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_backdrop) and not _backdrop.is_inside_tree():
		_backdrop.free()
	# Chuyển sang cửa sổ khác thì dừng, kẻo xe chạy tiếp với phím đang giữ.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		pause()


## Đóng màn hình trên cùng. Ở tạm dừng mà chỉ còn menu tạm dừng thì lái tiếp; menu chính thì không đóng.
func _back() -> void:
	if key_guide:
		key_guide.close()
	elif screens.size() > 1:
		_close(screens.pop_back())
		_focus_top()
	elif state == State.PAUSED:
		# Bài đã có kết quả thì không lái tiếp được nữa, chỉ tập lại.
		act("lesson_again" if lesson and lesson.result != "" else "resume")


func _open_settings() -> void:
	var menu := SettingsMenu.new(updater, world.car.driver if world else null)
	menu.chosen.connect(act)
	_open(menu)


## Từ menu tạm dừng thì đóng xong về menu đó; bấm phím khi đang lái thì đóng xong lái tiếp.
func _open_seat() -> void:
	if state == State.DRIVING:
		if get_tree().paused:
			return
		state = State.PAUSED
		get_tree().paused = true
		_rest(true)
	get_viewport().set_input_as_handled()
	var menu := SeatMenu.new(seat, world)
	menu.chosen.connect(act)
	_open(menu)


func _open_keys() -> void:
	key_guide = KeyGuide.new()
	add_child(key_guide)
	screens[-1].visible = false
	key_guide.closed.connect(func() -> void:
		key_guide.queue_free()
		key_guide = null
		_focus_top())
	key_guide.open()


func _open(screen: Control) -> void:
	if not screens.is_empty():
		screens[-1].visible = false
	screens.append(screen)
	if screen.get_parent() == null:
		_ui.add_child(screen)
	_focus_top()


func _focus_top() -> void:
	var screen: Control = screens[-1]
	_make_room(screen == main_menu)
	screen.visible = true
	screen.modulate.a = 0.0
	create_tween().tween_property(screen, "modulate:a", 1.0, FADE_SECONDS)
	screen.call("focus_first")


## Menu chính giữ lại để dùng tiếp, các màn hình khác dựng mới mỗi lần mở.
func _close(screen: Node) -> void:
	screen.visible = false
	if screen != main_menu:
		screen.queue_free()


func _make_room(menu: bool) -> void:
	if world:
		world.perf_overlay.menu_width = float(MainMenu.WIDTH) if menu else 0.0


func _close_all() -> void:
	_make_room(false)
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
		world.apply_quality(g)
		_backdrop.far = g.view_distance
	elif key == "density":
		world.traffic.set_level(Settings.value(key))
	elif key in ["steer_sensitivity", "gear_assist"] and world.car.driver != null and key in world.car.driver:
		world.car.driver.set(key, Settings.value(key))
