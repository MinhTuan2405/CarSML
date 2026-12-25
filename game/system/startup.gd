extends Node
## Việc làm một lần lúc mở game bình thường, trước menu và cảnh chơi: ghi thông tin card vào log, giới hạn FPS, chế độ an toàn,
## chuyển sang card rời. boot.gd gọi sau `Settings.start`: `if not await Startup.begin(self): return`.

const GpuInfo := preload("res://system/gpu_info.gd")
const GpuSwitch := preload("res://system/gpu_switch.gd")
const Relaunch := preload("res://system/relaunch.gd")
const SafeMode := preload("res://system/safe_mode.gd")
const FrameLimit := preload("res://system/frame_limit.gd")

## Câu cần báo người chơi, ui/perf_overlay.gd hiện vài giây khi vào cảnh chơi.
static var notice := ""


## False: game đã chạy ở tiến trình khác, hoặc tiến trình này không dùng được; `get_tree().quit()` đã được gọi.
static func begin(host: Node) -> bool:
	var startup := new()
	startup.name = "Startup"
	host.get_tree().root.add_child.call_deferred(startup)
	await startup.ready
	return await startup._run()


func _run() -> bool:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(FrameLimit.new())
	print("[START] CarSML %s, Godot %s, %s %s" % [ProjectSettings.get_setting("application/config/version"), Engine.get_version_info().string, OS.get_name(), OS.get_version()])
	GpuInfo.log_all()
	# Không màn hình thì không có card để chọn.
	if DisplayServer.get_name() == "headless":
		if SafeMode.active():
			SafeMode.apply(get_window())
		return true
	if SafeMode.active():
		return await _safe_mode()
	var gpu := GpuSwitch.new()
	add_child(gpu)
	var moved: bool
	if Relaunch.is_relaunched():
		moved = not await gpu.confirm()
	else:
		moved = await gpu.run(GpuInfo.read(), GpuInfo.adapters(), Relaunch.launch_args(), _tell)
	if moved:
		get_tree().quit()
	return not moved


func _safe_mode() -> bool:
	if Relaunch.is_relaunched():
		for i in 5:
			await get_tree().process_frame
		Relaunch.answer(true)
	elif not SafeMode.on_safe_driver():
		print("[GPU] Chế độ an toàn: mở lại bằng OpenGL, xem tiếp ở logs/an-toan.log")
		var relaunch := Relaunch.new()
		add_child(relaunch)
		var log_file := OS.get_user_data_dir().path_join("logs/an-toan.log")
		if await relaunch.run(Relaunch.arguments(PackedStringArray(SafeMode.ENGINE_ARGS) + PackedStringArray(["--log-file", log_file]))):
			get_tree().quit()
			return false
		push_warning("Không mở được bằng OpenGL, chạy tiếp với driver hiện tại ở mức thấp nhất")
	SafeMode.apply(get_window())
	_tell(SafeMode.NOTICE)
	return true


func _tell(text: String) -> void:
	notice = text
	print("[GPU] ", text.replace("\n", " "))
