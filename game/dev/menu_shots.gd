extends Node
## Chụp từng màn hình menu và góc cabin ở ba mức đồ họa; cần GPU và màn hình (Xvfb được). Dùng scripts/shoot-menus.sh, hoặc:
##   godot --path game -- --menu-shot <thư mục>
## Đồng thời kiểm phần mà headless không đọc lại được: chế độ màn hình, cỡ cửa sổ, vsync.

const Shell := preload("res://ui/shell.gd")
const Updater := preload("res://update/updater.gd")
const GpuSwitch := preload("res://system/gpu_switch.gd")
const FrameLimit := preload("res://system/frame_limit.gd")
const Profiles := preload("res://input/wheel_profiles.gd")
const PlayerFile := preload("res://system/player_file.gd")
const MB := 1048576

var _shell: Node
var _dir := ""
var _failures := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	_dir = args[args.find("--menu-shot") + 1]
	Settings.start(PackedStringArray(["--reset-settings"]))
	add_child(FrameLimit.new())
	_shell = Shell.new()
	add_child(_shell)
	await _wait(0.3)
	await _save("menu_dang_tai")
	while _shell.world == null or not get_tree().paused:
		await get_tree().process_frame
	await _check_window()
	await _screens()
	await _levels()
	await _notice_and_safe_mode()
	print("[SHOT] RESULT %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures else 0)


func _check_window() -> void:
	var screen := DisplayServer.screen_get_size()
	Settings.set_value("fullscreen", true)
	await _wait(0.8)
	if OS.get_environment("HAS_WM") == "":
		print("[SHOT] BỎ QUA toàn màn hình: màn hình ảo không có trình quản lý cửa sổ, đặt WM=<đường dẫn openbox>")
	else:
		_check("fullscreen_mode", DisplayServer.window_get_mode(), DisplayServer.WINDOW_MODE_FULLSCREEN)
		_check("fullscreen_covers_screen", DisplayServer.window_get_size(), screen)
		await _save("toan_man_hinh")
	for on: bool in [true, false]:
		Settings.set_value("vsync", on)
		_check("vsync_%s" % on, DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED, on)
	Settings.set_value("fullscreen", false)
	await _wait(0.8)
	_check("windowed_mode", DisplayServer.window_get_mode(), DisplayServer.WINDOW_MODE_WINDOWED)
	_check("windowed_fits", DisplayServer.screen_get_usable_rect().encloses(Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())), true)


func _screens() -> void:
	var u: Updater = _shell.updater
	for size: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(2560, 1440)]:
		get_window().size = size
		var tag := "" if size.x == 1920 else "_%d" % size.x
		await _wait(0.6)
		await _save("menu_chinh" + tag)
		_shell.world.perf_overlay.toggle()
		await _save("menu_chinh_f3" + tag)
		_shell.world.perf_overlay.toggle()
		_shell.act("settings")
		await _save("cai_dat" + tag)
		_shell.act("controls")
		await _save("dieu_khien" + tag)
		await _wheel_states(tag)
		_shell.act("back")
		_shell.act("back")
		await _law_states(tag)
		_shell.act("new_trip")
		await _wait(0.5)
		await _save("dang_lai" + tag)
		_shell.world.perf_overlay.toggle()
		await _save("dang_lai_f3" + tag)
		_shell.world.perf_overlay.toggle()
		_shell.pause()
		await _save("tam_dung" + tag)
		_shell.act("main_menu")
		await _trip_states(tag)
		await _lesson_screens(tag)
		if tag != "":
			continue
		await _controls_states()
		_shell.act("keys")
		await _save("huong_dan_phim")
		_shell.act("back")
		# Thẻ cập nhật ở các trạng thái, với số liệu ví dụ.
		u.version = "0.2.0"
		u.bytes = 250 * MB
		u.notes = "• Thêm số sàn và côn\n• Gương chỉnh được\n• Sửa lỗi bóng đổ trên dải phân cách"
		_shell.main_menu.update_card._go.disabled = false
		u._core = _PackagedCore.new()
		for step: Array in [["co_ban_moi", Updater.State.AVAILABLE, 0.0, ""], ["dang_tai_ban_moi", Updater.State.DOWNLOADING, 0.42, ""], ["cap_nhat_loi", Updater.State.FAILED, 0.0, "network"]]:
			u.progress = step[2]
			u.error = step[3]
			u._go(step[1])
			await _save(step[0])
		u._core = null
		u.version = ""
		u._go(Updater.State.IDLE)
	get_window().size = Vector2i(1920, 1080)


## Luật và biển báo (V05-02): một hành vi ở hai ngày, cuộn xuống câu sửa đổi, ngày không có dữ liệu, dòng chưa đối chiếu; rồi thư viện biển.
func _law_states(tag: String) -> void:
	_shell.act("laws")
	var menu: Control = _shell.screens[-1]
	menu.lookup.pick("di_vao_duong_cam")
	for day: String in ["2026-08-14", "2026-08-15", "2024-12-31"]:
		Settings.set_value("law_date", day)
		menu.lookup.show_day()
		await _save("luat_" + day.replace("-", "_") + tag)
	Settings.set_value("law_date", "2026-08-15")
	menu.lookup.show_day()
	await _wait(0.1)
	menu.lookup.pane.scroll_vertical = 100000
	menu.lookup.pane.grab_focus()
	await _save("luat_sua_doi" + tag)
	menu.lookup.pick("ap_dung")
	await _save("luat_ap_dung" + tag)
	Settings.set_value("law_date", "")
	menu.show_tab("sign_tab")
	menu.focus_first()
	for shot: Array in [["bien_danh_sach", "", "P.102"], ["bien_da_doi_chieu", "cam re trai", "P.123a"], ["bien_con_mo", "", "IE.452"], ["bien_khong_thay", "xe buýt", ""]]:
		menu.signs.search.text = shot[1]
		menu.signs.code = shot[2]
		menu.signs.refresh()
		await _save(shot[0] + tag)
	_shell.act("back")


## Màn hình cân chỉnh vô lăng (V06-04): chưa có gì, rồi với bộ thiết bị giả đã cân chỉnh, rồi đang chờ đạp phanh.
func _wheel_states(tag: String) -> void:
	_shell.act("wheel")
	if tag == "":
		await _save("can_chinh_chua_co")
	Profiles.fake = {4: ["Vô lăng giả", "aa"], 5: ["Bàn đạp giả có tên dài để thử cắt chữ", "bb"], 6: ["Cần số giả", "cc"]}
	Profiles.refresh()
	Profiles.give(4, "steer", {"axis": 0, "left": -1.0, "right": 1.0})
	for i in 3:
		Profiles.give(5, Profiles.PEDALS[i], {"axis": i, "rest": -1.0, "full": 1.0})
	for i in Profiles.GEARS.size():
		Profiles.give_gear(6, Profiles.GEARS[i], 8 + i)
	for at: Array in [[4, 0, 0.3], [5, 0, 0.4], [5, 1, -1.0], [5, 2, 1.0]]:
		var e := InputEventJoypadMotion.new()
		e.device = at[0]
		e.axis = at[1]
		e.axis_value = at[2]
		Input.parse_input_event(e)
	_shell.screens[-1].refresh()
	await _save("can_chinh" + tag)
	_shell.screens[-1].find_child("calibrate_brake", true, false).pressed.emit()
	await _save("can_chinh_dang_do" + tag)
	_shell.screens[-1].cancel()
	Profiles.clear_all()
	Profiles.fake.clear()
	Profiles.refresh()
	_shell.act("back")


## Menu chính khi có chuyến đang lưu, và hộp hỏi lại, với số liệu ví dụ.
func _trip_states(tag: String) -> void:
	_shell.trips.saved = {"route": "Cao tốc mẫu", "distance_m": 1260.0, "saved_at": 1800000000}
	_shell.main_menu.set_trip(_shell.trips.saved, false)
	_shell.main_menu.focus_first()
	await _save("menu_co_chuyen" + tag)
	_shell.act("start")
	await _save("chon_tuyen_mot_duong" + tag)
	for route: Array in [["chon_tuyen", "Phố Nam tới Phố Đích"], ["chon_tuyen_khac", "Phố Nam tới Phố Đích"]]:
		_pick(route[1], 1 if route[0] == "chon_tuyen_khac" else 0)
		await _save(route[0] + tag)
	_shell.act("begin")
	await _save("hoi_bo_chuyen" + tag)
	_shell.act("back")
	_shell.act("back")
	# Các ảnh sau vẫn chụp ở mạng mặc định, để so được giữa các bản.
	_shell._picked = {}
	_shell.trips.saved = {}
	_shell.main_menu.set_trip({}, true)
	if tag == "":
		await _save("menu_chuyen_hong")
	# Menu cao nhất: file nào cũng hỏng, một nửa có bản dự phòng, và chuyến lấy lại được nên có thêm nút Tiếp tục.
	for file: String in ["settings", "controls", "wheels", "seat", "trip"]:
		PlayerFile.damaged[file + ".json"] = file in ["settings", "seat", "trip"]
	_shell.main_menu.set_trip({"route": "Cao tốc mẫu", "distance_m": 1260.0, "saved_at": 1800000000}, false)
	await _save("menu_file_hong" + tag)
	PlayerFile.damaged.clear()
	_shell.main_menu.set_trip({}, false)


## Danh sách bài tập, màn trượt và màn đạt. Xe đặt sẵn trên cọc rồi trong ô, để không phải lái cả bài.
func _lesson_screens(tag: String) -> void:
	_shell.act("learn")
	await _save("hoc_lai" + tag)
	for shot: Array in [["bai_truot", Vector3(0.6, 0, 0.7)], ["bai_dat", Vector3.ZERO]]:
		_shell.act("main_menu")
		_shell.act("learn")
		_shell.screens[-1].find_child("lesson_do_vao_chuong", true, false).pressed.emit()
		while _shell._cover or _shell.state == Shell.State.MENU:
			await get_tree().process_frame
		_shell.world.car.reset(_shell.world.yard.stalls.chuong_dich.transform.translated(shot[1]))
		while _shell.state == Shell.State.DRIVING:
			await get_tree().process_frame
		await _save(shot[0] + tag)
	_shell.act("main_menu")
	# Các ảnh sau vẫn chụp ở mạng mặc định.
	await _shell.open_route("ha_noi_hai_phong_01")


## Chọn tuyến theo tên và đường thứ mấy của nó, như người chơi bấm.
func _pick(route: String, way: int) -> void:
	var menu: Control = _shell.screens[-1]
	for i in menu.cards.size():
		if menu.cards[i].get("name") == route:
			var button: Button = menu.find_child("route_%d" % i, true, false)
			button.button_pressed = true
			button.pressed.emit()
			button.grab_focus()
	if way > 0:
		var other: Button = menu.find_child("way_%d" % way, true, false)
		other.button_pressed = true
		other.pressed.emit()


## Màn hình Điều khiển khi đang chờ phím và khi hỏi đổi chỗ.
func _controls_states() -> void:
	_shell.act("controls")
	await _wait(0.2)
	var screen: Control = _shell.screens[-1]
	screen.find_child("horn_keys", true, false).pressed.emit()
	await _save("dieu_khien_cho_phim")
	var k := InputEventKey.new()
	k.physical_keycode = KEY_K
	k.pressed = true
	get_viewport().push_input(k)
	await _save("dieu_khien_trung_phim")
	screen._close_dialog()
	_shell.act("back")


## Đứng thay lớp Rust để thẻ cập nhật hiện như ở bản đã đóng gói.
class _PackagedCore:
	func can_install() -> bool:
		return true

	func discard() -> void:
		pass


func _levels() -> void:
	_shell.act("new_trip")
	_shell.world.traffic.running = false
	for level: String in ["low", "medium", "high"]:
		Settings.set_value("graphics", level)
		await _wait(1.0)
		await _save("cabin_" + level)


## Câu báo dài nhất lúc mở game, ở menu và trong xe; rồi Cài đặt khi đang ở chế độ an toàn.
func _notice_and_safe_mode() -> void:
	var overlay: Node = _shell.world.perf_overlay
	overlay.message.text = GpuSwitch.TEXT.failed % ["NVIDIA GeForce RTX 3050 Laptop GPU", "AMD Radeon(TM) Graphics"]
	overlay.message.visible = true
	overlay._notice_left = 60.0
	await _save("cau_bao_trong_xe")
	_shell.act("main_menu")
	await _save("cau_bao_o_menu")
	overlay.message.visible = false
	Settings.start(PackedStringArray(["--safe-mode"]))
	_shell.act("settings")
	await _save("cai_dat_an_toan")


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _save(file: String) -> void:
	await _wait(0.35)
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
	if error != OK:
		_failures += 1
	print("[SHOT] %s%s" % [file, "" if error == OK else " FAIL không lưu được ảnh"])


func _check(check: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		_failures += 1
	print("[SHOT] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", check, actual, expected])
