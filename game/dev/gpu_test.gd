extends "res://dev/test_steps.gd"
## Bảo vệ: V01-16 (chạy trên card rời, FPS không vượt tần số màn hình khi để mặc định).
## Chọn card, mở lại game, giới hạn FPS, lớp F3. Chạy: godot [--headless] --path game -- --gpu-test <bài>
##   logic     luật chọn card với danh sách giả, tham số mở lại, giới hạn FPS theo màn hình và focus (headless)
##   relaunch  mở tiến trình con thật: con trả lời được, từ chối, chết, treo (headless)
##   cap       cảnh chơi với giới hạn mặc định chạy 6 giây theo đồng hồ thật, đếm khung hình (headless hoặc có card)
##   switch    toàn bộ việc chuyển card trên máy thật, giả vờ đang ở card tích hợp: cần card rời và màn hình
##   shot <thư mục>   chụp lớp F3 và bảng phím trong cảnh chơi, cần card; thêm --safe-mode thì chụp ở mức an toàn
##   child-*   vai tiến trình con của bài relaunch và switch

const Main := preload("res://main.tscn")
const GpuInfo := preload("res://system/gpu_info.gd")
const GpuSwitch := preload("res://system/gpu_switch.gd")
const Relaunch := preload("res://system/relaunch.gd")
const FrameLimit := preload("res://system/frame_limit.gd")
const Startup := preload("res://system/startup.gd")
const SafeMode := preload("res://system/safe_mode.gd")

const IGPU := {"name": "AMD Radeon(TM) Graphics", "dedicated_mb": 485, "software": false, "discrete": false}
const DGPU := {"name": "NVIDIA GeForce RTX 3050 Laptop GPU", "dedicated_mb": 3962, "software": false, "discrete": true}
const DGPU2 := {"name": "AMD Radeon RX 6600M", "dedicated_mb": 8176, "software": false, "discrete": true}
const BASIC := {"name": "Microsoft Basic Render Driver", "dedicated_mb": 0, "software": true, "discrete": false}

## Tham số người chơi hoặc bài test đưa vào, phải còn nguyên khi game tự mở lại.
const PLAYER_ARGS: PackedStringArray = ["--update-test", "http://127.0.0.1:8123", "Trò chơi (x86) & bạn"]
const ENGINE_ARGS: PackedStringArray = ["--gpu-index", "0"]

var _notices := []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := args[args.find("--gpu-test") + 1]
	# Tiến trình con của bài switch được mở với đúng tham số của bài đó, chỉ thêm cờ mở lại.
	if mode == "switch" and Relaunch.is_relaunched():
		mode = "child-switch"
	match mode:
		"logic":
			_check_plan()
			_check_arguments()
			await _check_limit()
		"relaunch":
			await _check_relaunch()
		"cap":
			await _check_cap()
		"switch":
			await _check_switch()
		"shot":
			await _shot(args[-1])
			return
		"child-ok":
			Relaunch.answer(true)
			await get_tree().create_timer(1.0).timeout
			get_tree().quit()
			return
		"child-args":
			var got := Relaunch.launch_args()
			print("[DRIVE] con nhận ", got)
			Relaunch.answer(_kept_everything(got))
			get_tree().quit()
			return
		"child-no":
			Relaunch.answer(false)
			get_tree().quit()
			return
		"child-dies":
			get_tree().quit(3)
			return
		"child-hangs":
			return
		"child-switch":
			var gpu := GpuSwitch.new()
			add_child(gpu)
			print("[DRIVE] con: ", GpuInfo.lines(), Relaunch.launch_args())
			await gpu.confirm()
			get_tree().quit()
			return
		_:
			check("known_test", mode, "logic")
	finish()


func _info(kind := "integrated", driver := "vulkan") -> Dictionary:
	return {"name": IGPU.name, "kind": kind, "driver": driver}


func _check_plan() -> void:
	var list := [DGPU, IGPU, BASIC]
	var no_args := PackedStringArray()
	var go := GpuSwitch.plan(_info(), list, false, no_args, 0)
	check("hybrid_laptop_moves", [go.index, go.target, go.notice], [0, DGPU.name, ""])
	check("integrated_first_in_list", GpuSwitch.plan(_info(), [IGPU, DGPU], false, no_args, 0).index, 1)
	check("two_discrete_takes_first", GpuSwitch.plan(_info(), [DGPU2, DGPU, IGPU], false, no_args, 0).target, DGPU2.name)
	for case: Array in [["integrated_only", _info(), [IGPU, BASIC]], ["empty_list", _info(), []],
			["already_discrete", _info("discrete"), list], ["d3d12_already_ranked", _info("integrated", "d3d12"), list],
			["opengl_is_a_fallback", _info("other", "opengl3"), list]]:
		var stay := GpuSwitch.plan(case[1], case[2], false, no_args, 0)
		check("stays_" + case[0], [stay.index, stay.notice], [-1, ""])
	for flag: String in ["--keep-gpu", "--gpu-index", "--rendering-driver", "--relaunched=12"]:
		check("stays_with " + flag, GpuSwitch.plan(_info(), list, false, PackedStringArray([flag]), 0).index, -1)
	var windows := GpuSwitch.plan(_info(), list, true, no_args, 0)
	check("windows_choice_respected", windows.index == -1 and "Hiệu năng cao" in windows.notice and DGPU.name in windows.notice, true)
	check("one_crash_tries_again", GpuSwitch.plan(_info(), list, false, no_args, 1).index, 0)
	var crashed := GpuSwitch.plan(_info(), list, false, no_args, GpuSwitch.MAX_CRASHES)
	check("gives_up_after_crashes", crashed.index == -1 and DGPU.name in crashed.notice, true)


func _check_arguments() -> void:
	check("args_plain", Array(Relaunch.compose([], ["--gpu-index", "0"], 7)), ["--gpu-index", "0", "--", "--relaunched=7"])
	check("args_kept", Array(Relaunch.compose(["--path", "game", "--safe-mode", "--", "a", "--relaunched=3"], ["-w"], 7)),
		["--path", "game", "--safe-mode", "-w", "--", "a", "--relaunched=7"])
	check("args_windowed_and_update_test", Array(Relaunch.compose(["--windowed", "--update-test", "http://127.0.0.1:1", "--", "x y"], ["--gpu-index", "0"], 7)),
		["--windowed", "--update-test", "http://127.0.0.1:1", "--gpu-index", "0", "--", "x y", "--relaunched=7"])


func _check_limit() -> void:
	var auto := FrameLimit.FOLLOW_SCREEN
	var cases := [[auto, 59.94, true, false, 60], [auto, 143.86, true, false, 144], [auto, -1.0, true, false, 60], [auto, 144.0, false, false, 20],
		[auto, 144.0, false, true, 10], [auto, 144.0, true, true, 10], [0, 60.0, true, false, 0], [0, 60.0, false, false, 20], [15, 60.0, false, false, 15], [120, 60.0, true, false, 120]]
	for c: Array in cases:
		check("limit_%s" % [c.slice(0, 4)], FrameLimit.target(c[0], c[1], c[2], c[3]), c[4])
	var limit := FrameLimit.new()
	add_child(limit)
	await frames(2)
	var screen := Engine.max_fps
	check("limit_is_on_by_default", screen >= 30, true)
	limit.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(2)
	check("slows_down_without_focus", Engine.max_fps, FrameLimit.BACKGROUND_FPS)
	# Menu cài đặt đổi mức khi cửa sổ không ở trước: chưa có tác dụng ngay, quay lại thì đúng mức mới.
	FrameLimit.ask(45)
	check("still_slow_after_setting", Engine.max_fps, FrameLimit.BACKGROUND_FPS)
	limit.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await frames(2)
	check("setting_wins_with_focus", Engine.max_fps, 45)
	FrameLimit.ask(FrameLimit.UNLIMITED)
	check("setting_can_remove_limit", Engine.max_fps, 0)
	limit.free()


func _check_relaunch() -> void:
	for case: Array in [["child-ok", true], ["child-args", true], ["child-no", false], ["child-dies", false], ["child-hangs", false]]:
		var relaunch := Relaunch.new()
		add_child(relaunch)
		# Server dùng chung có lúc rất chậm; giới hạn cho người chơi vẫn là LIMIT_SECONDS.
		relaunch.limit_seconds = 6.0 if case[0] == "child-hangs" else 120.0
		var original := PackedStringArray(["--headless", "--windowed"])
		if OS.has_feature("editor"):
			original.append_array(["--path", ProjectSettings.globalize_path("res://")])
		original.append_array(["--", "--gpu-test", case[0]])
		original.append_array(PLAYER_ARGS)
		var args := Relaunch.compose(original, ENGINE_ARGS, OS.get_process_id())
		check("relaunch_" + case[0], await relaunch.run(args), case[1])
		check("no_file_left_" + case[0], FileAccess.file_exists(Relaunch._file(str(OS.get_process_id()))), false)
	check("this_process_is_not_a_child", Relaunch.is_relaunched(), false)


## Tiến trình con: tham số Godot, --windowed và mọi thứ sau `--` phải tới nơi, đúng thứ tự.
func _kept_everything(got: PackedStringArray) -> bool:
	var split := got.find("--")
	var before := got.slice(0, split)
	var wanted := PackedStringArray(["--gpu-test", "child-args"]) + PLAYER_ARGS
	return "--windowed" in before and before.slice(-ENGINE_ARGS.size()) == PackedStringArray(ENGINE_ARGS) \
		and got.slice(split + 1, -1) == wanted and got[-1].begins_with(Relaunch.FLAG)


func _check_cap() -> void:
	# Bật lại đúng như lúc chơi: boot.gd đã tắt vsync cho các bài thử.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	add_child(FrameLimit.new())
	var main := Main.instantiate()
	main.road = "cao_toc_mau"
	add_child(main)
	check("scene_opens", main.error, "")
	await get_tree().create_timer(2.0).timeout
	await tap(KEY_F3)
	var limit := Engine.max_fps
	var from := Engine.get_process_frames()
	var start := Time.get_ticks_usec()
	while Time.get_ticks_usec() - start < 6000000:
		await get_tree().process_frame
	var fps := (Engine.get_process_frames() - from) * 1e6 / (Time.get_ticks_usec() - start)
	print("[DRIVE] %.1f FPS, giới hạn %d; lớp F3: %s" % [fps, limit, main.perf_overlay.info.text.replace("\n", " | ")])
	check("limit_is_on", limit > 0, true)
	check("frames_within_limit", fps > 1.0 and fps <= limit * 1.02, true)
	var text: String = main.perf_overlay.info.text
	check("overlay_is_complete", ["Card: ", "Driver: ", "Cửa sổ: ", "Vsync: ", "giới hạn %d FPS" % limit, "FPS: ", " ms"].all(func(part: String) -> bool: return part in text), true)


func _check_switch() -> void:
	var real := GpuInfo.read()
	if DisplayServer.get_name() == "headless" or real.kind != "discrete":
		check("needs_a_discrete_card", real.kind, "discrete")
		return
	var target := {"name": real.name, "dedicated_mb": 12000, "software": false, "discrete": true}
	var fake := _info()
	DirAccess.remove_absolute(GpuSwitch.FILE)
	for case: Array in [["vulkan", true], ["driver-khong-co", false]]:
		_notices.clear()
		var gpu := GpuSwitch.new()
		add_child(gpu)
		# Tiến trình con đóng vai game đã lên card rời; tham số của nó lấy từ dòng lệnh thật của tiến trình này.
		check("switch_with_" + case[0], await gpu.run(fake, [target, IGPU], PackedStringArray(), _notices.append, case[0]), case[1])
		check("notice_with_" + case[0], _notices.size(), 0 if case[1] else 1)
		gpu.free()
	_notices.clear()
	var again := GpuSwitch.new()
	add_child(again)
	check("does_not_try_a_broken_card_again", await again.run(fake, [target, IGPU], PackedStringArray(), _notices.append), false)
	check("explains_why", _notices.size(), 1)
	DirAccess.remove_absolute(GpuSwitch.FILE)


func _shot(dir: String) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	add_child(FrameLimit.new())
	Startup.notice = GpuSwitch.TEXT.failed % [DGPU.name, IGPU.name]
	if SafeMode.active():
		Settings.start(Relaunch.launch_args())
		SafeMode.apply(get_window())
		Startup.notice = SafeMode.NOTICE
	var main := Main.instantiate()
	main.road = "cao_toc_mau"
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	await tap(KEY_F3)
	await get_tree().create_timer(2.0).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("f3%s.png" % ("-an-toan" if SafeMode.active() else "")))
	print("@@ ", main.perf_overlay.info.text.replace("\n", " | "))
	if SafeMode.active():
		get_tree().quit()
		return
	await tap(KEY_F1)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png(dir.path_join("f1.png"))
	get_tree().quit()
