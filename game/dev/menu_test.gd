extends Node
## Bảo vệ: V01-11 "tắt mở lại game vẫn giữ cài đặt; không có nút bấm nào không hoạt động"; V01-14, V01-16, V03-05, V03-07 ở từng bài.
## Test menu, cài đặt, cập nhật; chạy headless: godot --headless --path game -- --menu-test <bài>
##   write, read   đổi mọi cài đặt rồi thoát; tiến trình sau mở lại phải thấy đúng giá trị và đã được áp
##   broken        file cài đặt hỏng, thiếu khóa, sai kiểu; --reset-settings, --windowed
##   damaged       mọi file của người chơi hỏng theo từng kiểu: game vẫn mở, lái được, nói cho người chơi, giữ file hỏng
##   buttons       bấm chuột giả vào từng nút của từng màn hình, nút nào không có tác dụng là FAIL
##   safe          cài đặt đã lưu, F11 và menu không đè được chế độ an toàn; thêm --safe-mode trước --menu-test
##   fps           chỉ FrameLimit quyết định FPS: menu, lái, đổi cài đặt, mất focus, đang tải; đo bằng đồng hồ thật
##   controls      màn hình Điều khiển: gán phím, trùng phím, về mặc định, file hỏng, lái bằng phím mới, tay cầm trong menu
##   trip, trip_back  chuyến đang lưu: tiếp tục, hỏi lại, đóng cửa sổ, thoát giữa đường; tiến trình sau mở lại đúng chỗ, file hỏng
##   routes        màn hình chọn tuyến: chọn, đổi đường, bản đồ, bắt đầu; tiếp tục chuyến ở mạng khác và chuyến đã tính lại đường
##   law           màn hình Luật và biển báo: đổi ngày, tra luật, tìm biển, mọi nút (dev/law_menu_test.gd)
##   lessons       màn hình Học lái: danh sách, vào bài, kết quả, tập lại, bài kế; chuyến đang lưu còn nguyên
##   offer         thẻ báo bản mới trong menu chính: Cập nhật, Hủy
##   quit          nút Thoát phải kết thúc tiến trình
##   layout        mọi phần của menu nằm trong màn hình ở nhiều cỡ cửa sổ
##   update        hỏi, tải, kiểm, giải nén với máy chủ giả, và các ca lỗi
## Các bài ghi vào user://, nên scripts/test.sh đặt XDG_DATA_HOME sang thư mục tạm.

const Shell := preload("res://ui/shell.gd")
const Texts := preload("res://ui/texts.gd")
const Click := preload("res://dev/click.gd")
const Seat := preload("res://player/seat.gd")
const RebindTest := preload("res://dev/rebind_test.gd")
const TripMenuTest := preload("res://dev/trip_menu_test.gd")
const DamagedTest := preload("res://dev/damaged_test.gd")
const RouteMenuTest := preload("res://dev/route_menu_test.gd")
const LawMenuTest := preload("res://dev/law_menu_test.gd")
const LessonMenuTest := preload("res://dev/lesson_menu_test.gd")
const Bindings := preload("res://input/bindings.gd")
const Hud := preload("res://ui/hud.gd")
const PerfOverlay := preload("res://ui/perf_overlay.gd")
const Updater := preload("res://update/updater.gd")
const FakeReleases := preload("res://dev/fake_releases.gd")
const GpuInfo := preload("res://system/gpu_info.gd")
const Startup := preload("res://system/startup.gd")
const Relaunch := preload("res://system/relaunch.gd")
const SafeMode := preload("res://system/safe_mode.gd")
const FrameLimit := preload("res://system/frame_limit.gd")

## Khác mặc định ở mọi khóa.
const OTHER := {
	"graphics": "low", "fullscreen": false, "vsync": false, "fps_limit": "30", "volume_master": 0.5, "volume_car": 0.25,
	"steer_sensitivity": 1.5, "gear_assist": false, "check_updates": false, "density": "dong",
	"pad_dead_zone": 0.2, "pad_steer_curve": 2.5, "pad_rumble": false,
	"gearbox": "manual", "aid_clutch": false, "aid_start": false, "aid_stall": false, "aid_hill": false, "aid_shift": true, "hud": false,
	"law_date": "2026-08-14", "scenarios": false,
}
const SEAT := {"seat_height": 0.03, "seat_forward": 0.05, "seat_recline": -3.0, "head_tilt": 4.0, "GlassL_x": -2.5, "GlassR_y": 3.0}
const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3440, 1440)]
const TIME_LIMIT := 100.0
## Zip của bản mới giả: tên -> nội dung.
const LONG_CARD := {"name": "NVIDIA GeForce RTX 3050 Laptop GPU", "kind_text": "card rời", "driver_text": "Direct3D 12", "api_version": "12_2"}
const PACKAGE := {
	"CarSML/CarSML.exe": "exe mới", "CarSML/CarSML.pck": "pck mới", "CarSML/carsml_godot.dll": "dll mới",
	"CarSML/data/roads/đường mới.json": "{}",
}


## Bộ lái giả có đủ hai thuộc tính mà cài đặt gán vào.
class FakeDriver:
	var steer_sensitivity := 1.0
	var gear_assist := true

	func drive(_car: Node3D, _delta: float) -> Dictionary:
		return {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 0.0, "gear": ""}


var _failures := 0
var _quitting := false
## Game đã mở lại ở tiến trình khác; kết quả do tiến trình đó in.
var _moved := false
var _shell: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var mode := args[args.find("--menu-test") + 1]
	print("[MENU] bài %s, user=%s" % [mode, OS.get_user_data_dir()])
	await call("_test_" + mode)
	if _moved:
		print("[MENU] chạy tiếp ở tiến trình mới, xem file log trong user://logs")
	elif not _quitting:
		_finish()


func _process(_delta: float) -> void:
	# Đồng hồ thật: vài bài chạy với --fixed-fps nên giây trong game trôi khác.
	if Time.get_ticks_msec() > TIME_LIMIT * 1000.0:
		_check("within_time_limit", false, true)
		_finish()


func _finish() -> void:
	print("[MENU] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	set_process(false)
	get_tree().quit(1 if _failures else 0)


func _check(check: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		_failures += 1
	print("[MENU] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", check, actual, expected])


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


# --- Cài đặt

func _test_write() -> void:
	DirAccess.remove_absolute(Settings.FILE)
	Settings.start(PackedStringArray())
	_check("defaults_first", _values(), Settings.defaults())
	_check_applied()
	for key: String in OTHER:
		Settings.set_value(key, OTHER[key])
	_check_applied()
	var seat := Seat.new()
	seat.load_for("sedan_d")
	_check("seat_defaults_first", seat.values, Seat.defaults())
	for key: String in SEAT:
		seat.set_value(key, SEAT[key])
	seat.save()
	Bindings.assign("horn", KEY_K)
	Bindings.assign("hazard", "a3-")
	Bindings.save()
	# Thoát ngay, không chờ hẹn giờ lưu: lưu lúc thoát cũng phải đủ.


func _test_read() -> void:
	Settings.start(PackedStringArray())
	_check("kept_after_restart", _values(), OTHER)
	_check_applied()
	await _open_shell()
	_check_world_applied()
	_check_seat("seat_kept_after_restart", SEAT)
	_check("bindings_kept_after_restart", [Bindings.codes("horn", false), Bindings.codes("high_beam", false), Bindings.codes("hazard", true)], [[KEY_K], [KEY_B], ["a3-"]])
	Settings.reset()
	_check("reset_restores_defaults", _values(), Settings.defaults())
	_check_applied()
	_check_world_applied()


func _test_broken() -> void:
	_check_broken_seat()
	var good := JSON.stringify({"version": 1, "values": OTHER})
	for text: String in ["", "{", "không phải json", "[]", "null", "{\"values\": 5}", good.left(good.length() / 2), "\u0001"]:
		_write_settings(text)
		Settings.start(PackedStringArray())
		_check("broken_%s" % text.left(12).c_escape(), _values(), Settings.defaults())
	_write_settings(JSON.stringify({"version": 9, "values": {
		"graphics": "sieu_cao", "fullscreen": "có", "vsync": false, "volume_master": 7.0, "volume_car": 0.25,
		"steer_sensitivity": null, "cai_dat_la": 1, "law_date": "2026-02-30",
	}}))
	Settings.start(PackedStringArray())
	var expected := Settings.defaults()
	expected.vsync = false
	expected.volume_car = 0.25
	_check("bad_keys_fall_back_one_by_one", _values(), expected)

	# Máy tắt giữa lúc đổi tên: chỉ còn file tạm.
	_write_settings(good)
	DirAccess.rename_absolute(Settings.FILE, Settings.FILE + ".tmp")
	Settings.start(PackedStringArray())
	_check("recovers_from_temp_file", _values(), OTHER)

	var windowed := OTHER.duplicate()
	windowed.fullscreen = true
	_write_settings(JSON.stringify({"version": 1, "values": windowed}))
	Settings.start(PackedStringArray(["--windowed"]))
	_check("windowed_flag_wins", Settings.value("fullscreen"), false)
	Settings.set_value("vsync", true)
	Settings.save()
	Settings.start(PackedStringArray())
	_check("windowed_flag_is_not_saved", [Settings.value("fullscreen"), Settings.value("vsync")], [true, true])
	Settings.start(PackedStringArray(["--no-audio"]))
	_check("no_audio_flag", AudioServer.is_bus_mute(0), true)
	Settings.start(PackedStringArray())
	_check("no_audio_flag_is_not_saved", [AudioServer.is_bus_mute(0), Settings.value("volume_master")], [false, OTHER.volume_master])
	Settings.start(PackedStringArray(["--reset-settings"]))
	_check("reset_flag", _values(), Settings.defaults())
	Settings.start(PackedStringArray())
	_check("reset_flag_is_saved", _values(), Settings.defaults())
	_check("no_temp_file_left", FileAccess.file_exists(Settings.FILE + ".tmp"), false)

	# Cửa sổ lọt trong vùng làm việc, chừa thanh taskbar 40 px và viền.
	var frame := Vector2i(16, 39)
	for screen: Rect2i in [Rect2i(0, 0, 1920, 1040), Rect2i(0, 40, 1366, 728), Rect2i(1920, 0, 2560, 1400)]:
		var r := Settings.windowed_rect(screen, frame)
		var outer := Rect2i(r.position - Vector2i(8, 31), r.size + frame)
		_check("window_fits_%s" % screen, screen.encloses(outer), true)
	_check("window_full_size_when_room", Settings.windowed_rect(Rect2i(0, 0, 2560, 1400), frame).size, Vector2i(1920, 1080))
	for toggle: Array in [[KEY_F11, false], [KEY_ENTER, true]]:
		var before: bool = Settings.value("fullscreen")
		var e := InputEventKey.new()
		e.keycode = toggle[0]
		e.alt_pressed = toggle[1]
		e.pressed = true
		get_viewport().push_input(e)
		_check("fullscreen_key_%s" % OS.get_keycode_string(toggle[0]), Settings.value("fullscreen"), not before)


## Ghế và gương trong cảnh đang chạy đúng bằng mặc định cộng `changed_`.
func _check_seat(what: String, changed_: Dictionary) -> void:
	var expected := Seat.defaults()
	expected.merge(changed_, true)
	_check(what, _shell.seat.values, expected)
	_check(what + "_reaches_view", [_shell.world.camera._seat.seat == _shell.seat, _shell.world.mirrors.seat == _shell.seat], [true, true])


func _check_broken_seat() -> void:
	var good := JSON.stringify({"version": 1, "values": {"sedan_d": SEAT}})
	var seat := Seat.new()
	for text: String in ["", "{", "[]", "null", "{\"values\": 5}", "{\"values\": {\"sedan_d\": [1]}}", good.left(good.length() / 2)]:
		_write_settings(text, Seat.FILE)
		seat.load_for("sedan_d")
		_check("broken_seat_%s" % text.left(24).c_escape(), seat.values, Seat.defaults())
	# Sai kiểu, ngoài giới hạn, đẩy mắt qua trần: chỉ phần đó về mặc định.
	_write_settings(JSON.stringify({"version": 1, "values": {"xe_khac": {"head_tilt": 7.0}, "sedan_d": {
		"seat_height": 0.12, "seat_recline": -10.0, "GlassL_x": 50.0, "GlassL_y": "cao", "GlassC_x": 1.5}}}), Seat.FILE)
	seat.load_for("sedan_d")
	var expected := Seat.defaults()
	expected.GlassC_x = 1.5
	_check("bad_seat_values_fall_back", seat.values, expected)
	seat.set_value("head_tilt", 2.0)
	seat.save()
	seat.load_for("xe_khac")
	_check("seat_is_kept_per_car", seat.values.head_tilt, 7.0)
	DirAccess.remove_absolute(Seat.FILE)


func _write_settings(text: String, path := Settings.FILE) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _values() -> Dictionary:
	var out := {}
	for key: String in Settings.SCHEMA:
		out[key] = Settings.value(key)
	return out


## Đọc lại từ Viewport và AudioServer. Godot không cho đọc lại cỡ tầng bóng; headless không có cửa sổ thật nên chế độ màn
## hình và vsync được kiểm trong dev/menu_shots.gd.
func _check_applied() -> void:
	var g := Settings.graphics()
	var view := get_window()
	var name_: String = Settings.value("graphics")
	_check("viewport_%s" % name_, [view.msaa_3d, view.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA, snappedf(view.scaling_3d_scale, 0.01)], [g.msaa, g.fxaa, g.scale])
	for bus: Array in [["Master", "volume_master"], ["SFX", "volume_car"]]:
		var i := AudioServer.get_bus_index(bus[0])
		_check("bus_%s" % bus[0], snappedf(db_to_linear(AudioServer.get_bus_volume_db(i)), 0.01), snappedf(Settings.value(bus[1]), 0.01))
	_check("sfx_feeds_engine", AudioServer.get_bus_send(AudioServer.get_bus_index("Engine")), &"SFX")


func _check_world_applied() -> void:
	_check("fps_limit_%s" % Settings.value("fps_limit"), Settings.fps_limit(), FrameLimit.FOLLOW_SCREEN if Settings.value("fps_limit") == "screen" else 30)
	var g := Settings.graphics()
	var e: Environment = _shell.world.surroundings.environment
	var sun: DirectionalLight3D = _shell.world.surroundings.sun
	_check("world_%s" % Settings.value("graphics"), [e.ssao_enabled, e.ssil_enabled, e.glow_enabled, sun.directional_shadow_max_distance, _shell.world.camera.far],
		[g.ssao, g.ssil, g.glow, g.shadow_distance, g.view_distance])


func _test_damaged() -> void:
	await DamagedTest.new(self).run()


# --- Chế độ an toàn, giới hạn FPS

func _test_safe() -> void:
	var saved := OTHER.duplicate()
	saved.merge({"graphics": "high", "fullscreen": true, "vsync": false, "volume_car": 1.0}, true)
	if not Relaunch.is_relaunched():
		_write_settings(JSON.stringify({"version": 1, "values": saved}))
	# Đúng thứ tự của boot.gd. Có card thì tiến trình này chỉ mở lại bằng OpenGL, phần kiểm chạy ở tiến trình mới.
	Settings.start(Relaunch.launch_args())
	if not await Startup.begin(self):
		_moved = true
		return
	_check("safe_mode_is_on", SafeMode.active(), true)
	await _open_shell()
	_check_safe("at_start")
	for toggle: Array in [[KEY_F11, false], [KEY_ENTER, true]]:
		var e := InputEventKey.new()
		e.keycode = toggle[0]
		e.alt_pressed = toggle[1]
		e.pressed = true
		get_viewport().push_input(e)
	await _frames(5)
	_check_safe("after_f11")
	for key: String in SafeMode.SETTINGS:
		Settings.set_value(key, saved[key])
	_check_safe("after_set_value")
	_shell.act("settings")
	await _frames(2)
	for option: String in ["graphics_high", "graphics_medium", "fullscreen_true", "vsync_false"]:
		var button: Button = _shell.screens[-1].find_child(option, true, false)
		_check("safe_%s_disabled" % option, button.disabled, true)
		Click.on(button)
	await _frames(2)
	_check_safe("after_clicks")

	# Cài đặt khác vẫn đổi được, và cài đặt hình ảnh của người chơi còn nguyên trong file.
	Settings.set_value("volume_car", 0.25)
	Settings.save()
	saved.volume_car = 0.25
	_check("safe_mode_keeps_saved_file", Settings._read(Settings.FILE), saved)
	Settings.reset()
	Settings.save()
	_check("safe_reset_fixes_saved_file", Settings._read(Settings.FILE), Settings.defaults())
	_check_safe("after_reset")
	Settings.start(PackedStringArray())
	_check("next_run_is_normal", _values(), Settings.defaults())


func _check_safe(when: String) -> void:
	for key: String in SafeMode.SETTINGS:
		_check("safe_%s_%s" % [key, when], Settings.value(key), SafeMode.SETTINGS[key])
	var view := get_window()
	_check("safe_viewport_" + when, [view.msaa_3d, view.scaling_3d_mode, snappedf(view.scaling_3d_scale, 0.01), view.mesh_lod_threshold],
		[Viewport.MSAA_DISABLED, Viewport.SCALING_3D_MODE_BILINEAR, 0.67, 4.0])
	var e: Environment = _shell.world.surroundings.environment
	_check("safe_world_" + when, [e.ssao_enabled, e.ssil_enabled, e.glow_enabled], [false, false, false])
	if DisplayServer.get_name() != "headless":
		# Không hỏi vsync ở đây: OpenGL trên màn hình ảo không đổi được vsync. Bản Vulkan kiểm ở dev/menu_shots.gd.
		_check("safe_window_" + when, [DisplayServer.window_get_mode(), RenderingServer.get_current_rendering_method()],
			[DisplayServer.WINDOW_MODE_WINDOWED, "gl_compatibility"])


func _test_fps() -> void:
	_check("vsync_on_in_both_places", [ProjectSettings.get_setting("display/window/vsync/vsync_mode"), Settings.defaults().vsync], [DisplayServer.VSYNC_ENABLED, true])
	Settings.start(PackedStringArray(["--reset-settings", "--windowed"]))
	if not await Startup.begin(self):
		_moved = true
		return
	await _open_shell()
	var screen := FrameLimit.target(FrameLimit.FOLLOW_SCREEN, DisplayServer.screen_get_refresh_rate(), true, false)
	await _check_fps("menu", Shell.MENU_FPS)
	_shell.act("new_trip")
	await _check_fps("driving_follows_screen", screen)
	Settings.set_value("fps_limit", "30")
	await _check_fps("driving_30", 30)
	Settings.set_value("fps_limit", "none")
	_check("driving_unlimited", Engine.max_fps, 0)
	Settings.set_value("fps_limit", "120")
	Engine.max_fps = 500
	await _frames(2)
	_check("only_frame_limit_decides", Engine.max_fps, 120)

	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _check_fps("no_focus", FrameLimit.BACKGROUND_FPS)
	Settings.set_value("fps_limit", "60")
	_check("no_focus_after_setting", Engine.max_fps, FrameLimit.BACKGROUND_FPS)
	_shell.updater._go(Updater.State.DOWNLOADING)
	_check("download_keeps_speed_without_focus", Engine.max_fps, Shell.DOWNLOAD_FPS)
	_shell.updater._go(Updater.State.IDLE)
	_check("slow_again_after_download", Engine.max_fps, FrameLimit.BACKGROUND_FPS)
	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await _frames(2)
	_check("paused_menu_with_focus", Engine.max_fps, Shell.MENU_FPS)
	_shell.act("resume")
	_check("back_to_driving", Engine.max_fps, 60)


## Đếm khung hình trong 2 giây đồng hồ thật. Máy bận thì chậm hơn giới hạn, nhưng không được nhanh hơn.
func _check_fps(what: String, limit: int) -> void:
	await _frames(3)
	var from := Engine.get_process_frames()
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < 2000000:
		await get_tree().process_frame
	var fps := (Engine.get_process_frames() - from) * 1e6 / (Time.get_ticks_usec() - start)
	_check("limit_" + what, Engine.max_fps, limit)
	_check("measured_%s (%.1f FPS, giới hạn %d)" % [what, fps, limit], fps > 1.0 and fps <= limit * 1.05, true)


# --- Menu

func _open_shell() -> void:
	if not is_instance_valid(FrameLimit._active):
		add_child(FrameLimit.new())
	_shell = Shell.new()
	add_child(_shell)
	while _shell.world == null or not get_tree().paused:
		await get_tree().process_frame
	await _frames(2)


func _test_buttons() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	_check("world_opens", _shell.world.error, "")
	_check("menu_pauses_world", get_tree().paused, true)
	_check("hud_hidden_in_menu", _shell.world.hud.visible, false)

	# Bộ lái chưa có thuộc tính thì không hiện hàng đó; có thì hiện và tác động thật.
	var real: Object = _shell.world.car.driver
	_shell.act("settings")
	await _frames(1)
	for key: String in ["steer_sensitivity", "gear_assist"]:
		var row: Node = _shell.screens[-1].find_child(key + ("" if key == "steer_sensitivity" else "_true"), true, false)
		_check("%s_shown_only_if_supported" % key, row != null, key in real)
	_shell.act("back")
	_shell.world.car.driver = FakeDriver.new()

	await _press_all("main_menu", func() -> void:
		if _shell.state != Shell.State.MENU:
			_shell.act("main_menu")
		_back_to_first())
	await _press_all("settings", func() -> void:
		if not _shell.screens.is_empty() and _shell.screens[-1] is Shell.ControlsMenu:
			_shell.act("back")
		if _shell.screens.is_empty() or _shell.screens[-1] is not Shell.SettingsMenu:
			_shell.act("settings"))
	var info := GpuInfo.read()
	var card: String = _shell.screens[-1].find_child("gpu", true, false).text
	_check("settings_show_gpu", [info.name in card, info.kind_text in card, info.driver_text in card], [true, true, true])
	_check("gpu_line", Shell.SettingsMenu.gpu_text(LONG_CARD), "NVIDIA GeForce RTX 3050 Laptop GPU (card rời)\nDirect3D 12 12_2")
	_check("settings_reach_driver", [_shell.world.car.driver.steer_sensitivity, _shell.world.car.driver.gear_assist], [Settings.value("steer_sensitivity"), Settings.value("gear_assist")])
	_shell.act("back")
	# Bảng phím không có nút, đóng bằng Esc.
	_shell.act("keys")
	_check("key_guide_opens", _shell.key_guide != null and _shell.key_guide.visible, true)
	await _press_escape()
	_check("key_guide_closes_back_to_menu", [_shell.key_guide == null, _shell.main_menu.visible, get_tree().paused], [true, true, true])
	_back_to_first()
	_shell.act("new_trip")
	await _press_all("pause", func() -> void:
		if _shell.state == Shell.State.MENU:
			_shell.act("new_trip")
		_back_to_first()
		_shell.pause())
	await _press_all("seat", func() -> void:
		if _shell.state == Shell.State.MENU:
			_shell.act("new_trip")
		if _shell.screens.is_empty() or _shell.screens[-1] is not Shell.SeatMenu:
			_shell.act("seat"))
	await _check_seat_screen()
	await _check_pause_is_real()


## Mở bằng phím khi đang lái ở camera ngoài, chỉnh bằng phím, đóng, mở lại: còn nguyên, và game chạy tiếp ở góc cũ.
func _check_seat_screen() -> void:
	_back_to_first()
	if _shell.state != Shell.State.DRIVING:
		_shell.act("resume")
	_shell.seat.reset()
	var camera: Camera3D = _shell.world.camera
	camera.switch()
	await _frames(120)
	await _press(KEY_F4)
	_check("seat_key_opens", [_shell.screens[-1] is Shell.SeatMenu, get_tree().paused, camera.in_cabin], [true, true, true])
	var before := camera.position
	for i in 3:
		await _press(KEY_RIGHT)
	_check("arrow_key_raises_seat", [snappedf(_shell.seat.values.seat_height, 0.001), snappedf(camera.position.y - before.y, 0.001)], [0.03, 0.03])
	for i in 4:
		await _press(KEY_DOWN)
	await _press(KEY_LEFT)
	_check("arrow_keys_reach_mirror", _shell.seat.values.GlassL_x, -0.5)
	await _press(KEY_F4)
	await _frames(3)
	_check("seat_key_closes_and_drives_on", [_shell.state == Shell.State.DRIVING, get_tree().paused, camera.fitting, camera.outside, camera.position.z > 4.0], [true, false, false, true, true])
	var saved := Seat.new()
	saved.load_for("sedan_d")
	_check("seat_saved_on_close", saved.values, _shell.seat.values)
	_shell.pause()
	_shell.act("seat")
	await _frames(2)
	var slider: HSlider = _shell.screens[-1].find_child("seat_height", true, false)
	_check("seat_reopens_with_values", snappedf(slider.value, 0.001), 0.03)
	Click.on(_shell.screens[-1].find_child("reset", true, false))
	await _frames(2)
	_check("seat_reset_button", [_shell.seat.values, slider.value], [Seat.defaults(), 0.0])
	await _press_escape()
	_check("seat_back_to_pause_menu", _shell.screens[-1] is Shell.PauseMenu, true)
	_shell.act("resume")
	camera.switch()


## Đóng mọi màn hình con, còn lại menu chính, menu tạm dừng hoặc cảnh lái.
func _back_to_first() -> void:
	while _shell.key_guide != null or _shell.screens.size() > 1:
		_shell.act("back")


## Trạng thái nhìn thấy được. Bấm một nút mà không có gì ở đây đổi thì nút đó không hoạt động.
func _fingerprint() -> Array:
	var car: Node3D = _shell.world.car
	return [_shell.state, get_tree().paused, _shell.screens.duplicate(), _values(), _shell.updater.state, _shell.key_guide != null, _shell.seat.values.duplicate(), car.position.snappedf(0.01), get_child_count(), _shell.get_child_count(), _route_picture(), _law_picture()]


func _route_picture() -> Array:
	var top: Node = _shell.screens[-1] if not _shell.screens.is_empty() else null
	return [top.selected, top.way, top.map.view] if top is Shell.RouteMenu else []


func _law_picture() -> Array:
	var top: Node = _shell.screens[-1] if not _shell.screens.is_empty() else null
	return [top.lookup.visible, top.lookup.behaviour, top.signs.code, top.signs.group] if top is Shell.LawMenu else []


## Bấm lần lượt mọi nút và thanh trượt đang hiện ở màn hình do `open` mở. `open` được gọi lại trước mỗi lần bấm.
func _press_all(screen: String, open: Callable) -> void:
	open.call()
	await _frames(2)
	var count := _controls().size()
	_check("%s_has_controls" % screen, count > 0, true)
	for i in count:
		open.call()
		await _frames(2)
		var c: Control = _controls()[i]
		var label: String = c.text if c is Button else String(c.name)
		if c is Button and c.text == "Thoát":
			# Bài `quit` bấm nút này ở tiến trình riêng.
			_check("%s_quit_enabled" % screen, c.disabled, false)
			continue
		if c is Button and c.toggle_mode and c.button_pressed and c.button_group:
			# Lựa chọn đang bật sẵn: chọn cái khác trước.
			for other: Button in c.button_group.get_buttons():
				if other != c:
					other.pressed.emit()
			await _frames(1)
		if screen == "pause":
			# Xe phải rời điểm đầu thì mới thấy nút "Về điểm đầu" có tác dụng.
			_shell.world.car.position += Vector3(0, 0, -5)
		if c.name == "reset":
			Settings.set_value("vsync", false)
			_shell.seat.set_value("head_tilt", 3.0)
		if c.name == "map_fit":
			_shell.screens[-1].map.zoom_by(2.0)
		# Danh sách dài thì cuộn tới nút, như người chơi.
		for scroll: ScrollContainer in _shell.screens[-1].find_children("*", "ScrollContainer", true, false):
			if scroll.is_ancestor_of(c):
				scroll.ensure_control_visible(c)
				await _frames(2)
		var before := _fingerprint()
		Click.on(c, Vector2(0.3, 0.5) if c is HSlider else Vector2(0.5, 0.5))
		await _frames(1)
		while _shell._cover:
			await get_tree().process_frame
		_check("%s_button_works: %s" % [screen, label.replace("\n", ", ")], _fingerprint() != before, true)
		while _shell.updater.state == Updater.State.CHECKING:
			await get_tree().process_frame


## Nút và thanh trượt đang hiện ở màn hình trên cùng, theo thứ tự cố định.
func _controls() -> Array[Node]:
	var top: Node = _shell.screens[-1]
	var all := top.find_children("*", "BaseButton", true, false) + top.find_children("*", "HSlider", true, false)
	return all.filter(func(c: Control) -> bool: return c.is_visible_in_tree())


func _check_pause_is_real() -> void:
	if _shell.state == Shell.State.MENU:
		_shell.act("new_trip")
	_back_to_first()
	if _shell.state == Shell.State.PAUSED:
		_shell.act("resume")
	await _frames(5)
	var clock := func() -> Vector3: return _shell.world.traffic.cars().values()[0].position
	var start: Vector3 = clock.call()
	await _frames(20)
	_check("driving_moves_traffic", clock.call() != start, true)
	for limit: Array in [["30", 30], ["120", 120], ["none", 0], ["60", 60]]:
		Settings.set_value("fps_limit", limit[0])
		_check("fps_limit_while_driving_%s" % limit[0], Engine.max_fps, limit[1])
	_check("driving_shows_hud", _shell.world.hud.visible, true)
	await _press_escape()
	_check("menu_runs_slower", Engine.max_fps, Shell.MENU_FPS)
	_check("escape_pauses", [_shell.state == Shell.State.PAUSED, get_tree().paused], [true, true])
	start = clock.call()
	await _frames(20)
	_check("pause_stops_traffic", clock.call(), start)
	_shell.act("settings")
	await _press_escape()
	_check("escape_goes_back_one_screen", [_shell.screens.size(), _shell.state == Shell.State.PAUSED], [1, true])
	await _press_escape()
	_check("escape_resumes", [_shell.state == Shell.State.DRIVING, get_tree().paused], [true, false])
	_shell.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check("losing_focus_pauses", get_tree().paused, true)
	_shell.act("main_menu")


func _press_escape() -> void:
	await _press(KEY_ESCAPE)


func _press(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		get_viewport().push_input(e)
	await _frames(2)


## Thẻ báo bản mới: nút Cập nhật và Hủy đều ăn.
func _test_offer() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	var server := await _start_server("9.0.0", PACKAGE)
	var install := _install_dir()
	_shell.updater.setup(PackedStringArray(["--update-test", server.base]), install)
	var card: Control = _shell.main_menu.update_card
	_shell.updater.check(true)
	while _shell.updater.state == Updater.State.CHECKING:
		await get_tree().process_frame
	await _frames(2)
	_check("offer_shown", [card.visible, card._title.text, card._notes.text], [true, "Có bản mới v9.0.0", "Mới\n• Gương đẹp hơn"])
	Click.on(card.find_child("update", true, false))
	_check("update_button_starts_download", _shell.updater.state, Updater.State.DOWNLOADING)
	_check("start_locked_while_updating", _shell.main_menu._start.disabled, true)
	await _frames(1)
	Click.on(card.find_child("cancel_update", true, false))
	await _frames(2)
	_check("cancel_returns_to_offer", _shell.updater.state, Updater.State.AVAILABLE)
	_check("cancel_leaves_nothing", _tree(install), ["CarSML.exe=cũ"])


func _test_controls() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	await RebindTest.new(self, _shell).run()


func _test_routes() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	await RouteMenuTest.new(self, _shell).run()


func _test_law() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	await LawMenuTest.new(self, _shell).run()


func _test_lessons() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	await LessonMenuTest.new(self, _shell).run()


func _test_trip() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	await TripMenuTest.new(self, _shell).leave()
	await _frames(30)
	_check("quit_button_ends_process", false, true)
	_finish()


func _test_trip_back() -> void:
	Settings.start(PackedStringArray())
	await _open_shell()
	await TripMenuTest.new(self, _shell).back()


func _test_trip_roads() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	var then: Dictionary = await TripMenuTest.save_on_old_road(self)
	await _open_shell()
	await TripMenuTest.new(self, _shell).roads(then)


func _test_quit() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	for b: Button in _shell.main_menu.find_children("*", "Button", true, false):
		if b.text == "Thoát":
			_quitting = true
			Click.on(b)
	await _frames(30)
	_check("quit_button_ends_process", false, true)
	_finish()


func _exit_tree() -> void:
	if _quitting and _failures == 0:
		print("[MENU] RESULT PASS")


# --- Bố cục

func _test_layout() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	await _open_shell()
	_shell.world.car.driver = FakeDriver.new()
	get_window().gui_embed_subwindows = true
	var updater := Updater.new()
	add_child(updater)
	var server := await _start_server("9.0.0", PACKAGE)
	updater.setup(PackedStringArray(["--update-test", server.base]), _install_dir())
	updater.check(true)
	while updater.state == Updater.State.CHECKING:
		await get_tree().process_frame
	# Ghi chú dài hết mức và câu báo lỗi cũng phải vừa.
	updater.notes = "Dòng ghi chú khá dài để thử xuống dòng trong thẻ cập nhật của menu chính\n".repeat(7) + "…"
	for size: Vector2i in SIZES:
		var window := Window.new()
		window.size = size
		window.content_scale_mode = get_window().content_scale_mode
		window.content_scale_aspect = get_window().content_scale_aspect
		window.content_scale_size = get_window().content_scale_size
		add_child(window)
		var main := Shell.MainMenu.new(updater)
		main.set_world_ready("một lỗi dài để thử xuống dòng trong cột nút bên trái của menu")
		var hud := Hud.new()
		var screens := {"main": main, "pause": Shell.PauseMenu.new(), "settings": Shell.SettingsMenu.new(updater, FakeDriver.new()), "hud": hud}
		screens.keys = Shell.KeyGuide.new()
		var trip := {"route": "Quốc lộ 5 đoạn Hà Nội đi Hải Phòng", "distance_m": 123456.0, "saved_at": 1800000000}
		screens.main_trip = Shell.MainMenu.new(updater)
		screens.main_trip.set_trip(trip, false)
		screens.main_trip.set_world_ready("")
		screens.main_broken = Shell.MainMenu.new(updater)
		screens.main_broken.set_trip({}, true)
		screens.main_broken.set_world_ready("")
		screens.confirm = Shell.ConfirmBox.new(Texts.t("trip_ask"), Texts.t("trip_ask_text") % Shell.MainMenu.trip_text(trip), "new_trip")
		screens.controls = Shell.ControlsMenu.new()
		screens.wheel = Shell.WheelMenu.new()
		screens.routes = Shell.RouteMenu.new("thu_chi_duong", "toi_pho_dich")
		# Câu luật dài nhất, và biển có hình rộng nhất.
		screens.laws = Shell.LawMenu.new()
		screens.signs = Shell.LawMenu.new()
		screens.signs.show_tab("sign_tab")
		screens.seat = Shell.SeatMenu.new(_shell.seat, _shell.world)
		screens.lessons = Shell.LessonsMenu.new()
		screens.settings.find_child("gpu", true, false).text = Shell.SettingsMenu.gpu_text(LONG_CARD)
		for screen: String in screens:
			window.add_child(screens[screen])
			if screen == "hud":
				hud.show_banner("Đã đến điểm cuối   12:34\nNhấn Enter để chạy lại")
				hud.drive.visible = true
				hud.show_drive({"speed_number": 188, "gear_text": "D8", "engine_text": "Chết máy"})
			elif screens[screen].has_method("open"):
				screens[screen].call("open")
			await _frames(3)
			var area := Rect2(Vector2.ZERO, window.get_visible_rect().size).grow(0.5)
			var outside: Array[String] = []
			var smallest := INF
			for c: Control in screens[screen].find_children("*", "Control", true, false):
				var room := c.get_global_rect()
				if screen in ["laws", "signs"] and _in_scroll(c):
					# Danh sách cuộn dọc được, nên chỉ cần không tràn ngang.
					room = Rect2(room.position.x, 0, room.size.x, 1)
				if c.is_visible_in_tree() and not area.encloses(room):
					outside.append("%s %s" % [c.get_path().get_concatenated_names().right(60), c.get_global_rect()])
				if c is Label and c.is_visible_in_tree() and c.text != "":
					smallest = minf(smallest, c.get_theme_font_size("font_size") * window.get_final_transform().get_scale().y)
			_check("inside_%s_%s" % [size, screen], outside, [] as Array[String])
			_check("readable_%s_%s (chữ nhỏ nhất %.1f px)" % [size, screen, smallest], smallest >= 12.0, true)
			if screen.begins_with("main"):
				await _check_overlay_room(window, screens[screen], size)
			window.remove_child(screens[screen])
			screens[screen].queue_free()
		window.queue_free()


static func _in_scroll(c: Control) -> bool:
	var up := c.get_parent()
	while up is Control:
		if up is ScrollContainer:
			return true
		up = up.get_parent()
	return false


## Lớp F3 và câu báo lúc mở game không đè lên thứ gì của menu chính, và nằm trọn trong cửa sổ.
func _check_overlay_room(window: Window, main: Control, size: Vector2i) -> void:
	var overlay := PerfOverlay.new()
	window.add_child(overlay)
	overlay.menu_width = Shell.MainMenu.WIDTH
	overlay.toggle()
	overlay.info.text += "\nCard: " + LONG_CARD.name
	overlay.message.text = "Câu báo dài để thử xuống dòng khi mở game trên card tích hợp. ".repeat(3)
	overlay.message.visible = true
	await _frames(3)
	var covered: Array[String] = []
	var area := Rect2(Vector2.ZERO, window.get_visible_rect().size)
	for label: Label in [overlay.info, overlay.message]:
		if not area.encloses(label.get_global_rect()):
			covered.append("ngoài cửa sổ %s" % label.get_global_rect())
		for c: Control in main.find_children("*", "Control", true, false):
			if c.is_visible_in_tree() and (c is Label or c is BaseButton or c is Shell.MainMenu.Logo) and c.get_global_rect().intersects(label.get_global_rect()):
				covered.append("%s %s" % [c.name, c.get_global_rect()])
	if overlay.info.get_global_rect().intersects(overlay.message.get_global_rect()):
		covered.append("câu báo đè lên lớp F3")
	_check("f3_clear_of_menu_%s" % size, covered, [] as Array[String])
	overlay.free()


# --- Cập nhật

func _test_update() -> void:
	Settings.start(PackedStringArray(["--reset-settings"]))
	var server := await _start_server("9.0.0", PACKAGE)
	var install := _install_dir()
	var u := Updater.new()
	add_child(u)
	_check("setup", u.setup(PackedStringArray(["--update-test", server.base]), install), true)

	# Được: hỏi, tải qua chuyển hướng, kiểm, giải nén, viết script. Bước thay file chỉ có trên Windows (test-update.sh).
	await u.check(false)
	_check("sees_new_version", [u.state, u.version, u.error], [Updater.State.AVAILABLE, "9.0.0", ""])
	_check("prepares", await u._download_and_prepare(), "")
	_check("staged_files", _tree(install), ["CarSML.exe=cũ", "update-tmp/apply.cmd", "update-tmp/carsml-update.txt", "update-tmp/files.txt=CarSML.pck,carsml_godot.dll,data,CarSML.exe,", "update-tmp/new/CarSML.exe=exe mới", "update-tmp/new/CarSML.pck=pck mới", "update-tmp/new/carsml_godot.dll=dll mới", "update-tmp/new/data/roads/đường mới.json={}"])
	u._core.call("discard")
	u.state = Updater.State.AVAILABLE

	# Các ca lỗi khi tải: báo đúng, không để lại gì, bản cũ còn nguyên, bấm thử lại được.
	var evil := PACKAGE.duplicate()
	evil["CarSML/../../thoat.txt"] = "x"
	for case: Array in [
		["wrong_checksum", "checksum", "ok", PACKAGE, true],
		["path_escape", "unsafe_archive", "ok", evil, false],
		["cut_midway", "network", "cut", PACKAGE, false],
		["redirect_to_stranger", "blocked_url", "away", PACKAGE, false],
	]:
		_publish(server.folder, "9.0.0", case[3], case[4])
		server.scenario = "ok"
		await u.check(true)
		server.scenario = case[2]
		await u.install()
		_check(case[0], [u.state, u.error], [Updater.State.FAILED, case[1]])
		_check(case[0] + "_keeps_old_version", _tree(install), ["CarSML.exe=cũ"])
	_check("nothing_escaped", FileAccess.file_exists(install.get_base_dir().path_join("thoat.txt")), false)

	# Các ca lỗi khi hỏi: tự kiểm tra thì im lặng, bấm tay thì báo.
	for case: Array in [["not_found", "no_release", 404], ["rate_limited", "busy", 403], ["server_error", "server", 500], ["bad_json", "bad_release", "ok"]]:
		_publish(server.folder, "9.0.0", PACKAGE)
		if case[0] == "bad_json":
			_store(server.folder.path_join("release.json"), "{\"tag_name\": ")
		server.scenario = case[2]
		await u.check(false)
		_check(case[0] + "_silent", [u.state, u.version], [Updater.State.IDLE, ""])
		await u.check(true)
		_check(case[0] + "_manual", [u.state, u.error], [Updater.State.FAILED, case[1]])
	server.scenario = "ok"
	for older: String in ["0.0.1", ProjectSettings.get_setting("application/config/version")]:
		_publish(server.folder, older, PACKAGE)
		await u.check(true)
		_check("not_newer_%s" % older, u.state, Updater.State.CURRENT)
	server.stop()
	await u.check(false)
	_check("no_network_silent", u.state, Updater.State.IDLE)
	await u.check(true)
	_check("no_network_manual", [u.state, u.error], [Updater.State.FAILED, "network"])

	# Người chơi thật không mở được địa chỉ http, và mọi mã lỗi đều có câu tiếng Việt.
	var plain: Object = ClassDB.instantiate("CarSmlUpdater")
	_check("shipped_config_opens", plain.call("open", "", ""), "")
	_check("local_http_blocked_without_flag", plain.call("url_allowed", "http://127.0.0.1:80/x"), false)
	_check("source_build_cannot_install", plain.call("can_install"), false)
	for code: String in ["network", "tls", "no_release", "busy", "server", "blocked_url", "config", "bad_release", "missing_asset", "too_large", "no_checksum", "checksum", "bad_archive", "unsafe_archive", "disk_full", "io"]:
		if not Shell.MainMenu.Texts.TABLES.vi.has("error_" + code):
			_check("text_for_" + code, false, true)


func _start_server(version: String, files: Dictionary) -> FakeReleases:
	var folder := OS.get_user_data_dir().path_join("may chu")
	DirAccess.make_dir_recursive_absolute(folder)
	var server := FakeReleases.new()
	add_child(server)
	_check("server_starts", server.serve(folder), true)
	_publish(folder, version, files)
	await _frames(1)
	return server


## Đặt một bản phát hành giả vào thư mục của máy chủ.
func _publish(folder: String, version: String, files: Dictionary, wrong_sum := false) -> void:
	var zip_name := "CarSML-v%s-win64.zip" % version
	var zip := ZIPPacker.new()
	zip.open(folder.path_join(zip_name))
	for file: String in files:
		zip.start_file(file)
		zip.write_file(files[file].to_utf8_buffer())
		zip.close_file()
	zip.close()
	var bytes := FileAccess.get_file_as_bytes(folder.path_join(zip_name))
	var sum := FileAccess.get_sha256(folder.path_join(zip_name))
	_store(folder.path_join("SHA256SUMS"), "%s  %s\n" % ["0".repeat(64) if wrong_sum else sum, zip_name])
	var assets := []
	for asset: Array in [[zip_name, bytes.size()], ["SHA256SUMS", 100]]:
		assets.append({"name": asset[0], "size": asset[1], "browser_download_url": "BASE/dl/" + asset[0]})
	_store(folder.path_join("release.json"), JSON.stringify({"tag_name": "v" + version, "draft": false, "prerelease": false, "body": "## Mới\n- **Gương** đẹp hơn", "assets": assets}))


func _store(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Thư mục game giả, chỉ có một file của bản cũ.
func _install_dir() -> String:
	var dir := OS.get_user_data_dir().path_join("Trò chơi/CarSML")
	DirAccess.make_dir_recursive_absolute(dir)
	_store(dir.path_join("CarSML.exe"), "cũ")
	return dir


## Mọi file trong thư mục, file ngắn kèm nội dung.
func _tree(dir: String, prefix := "") -> Array:
	var out := []
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_tree(dir.path_join(sub), prefix + sub + "/"))
	for file in DirAccess.get_files_at(dir):
		var text := FileAccess.get_file_as_string(dir.path_join(file)).replace("\r\n", ",")
		out.append(prefix + file + ("=" + text if text.length() < 60 else ""))
	out.sort()
	return out
