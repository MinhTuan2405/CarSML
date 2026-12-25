extends RefCounted
## Card đồ họa đang vẽ game. `read()` cho lớp F3 và menu Cài đặt, `lines()` là chữ tiếng Việt, `log_all()` ghi vào log.
##   const GpuInfo := preload("res://system/gpu_info.gd")
##   GpuInfo.read().name          "NVIDIA GeForce RTX 3050 Laptop GPU"
##   GpuInfo.read().kind_text     "card rời"

const DRIVERS := {"vulkan": "Vulkan", "d3d12": "Direct3D 12", "opengl3": "OpenGL", "opengl3_angle": "OpenGL qua Direct3D 11", "opengl3_es": "OpenGL ES"}
const METHODS := {"forward_plus": "Forward+", "mobile": "Mobile", "gl_compatibility": "Tương thích"}
const KINDS := {"discrete": "card rời", "integrated": "card tích hợp", "cpu": "vẽ bằng CPU", "other": "không rõ loại"}

static var _adapters: Array = []
static var _adapters_read := false


## name, kind ("discrete", "integrated", "cpu", "other"), kind_text, driver, driver_text, api_version, method, method_text,
## size, refresh (0 là không biết), vsync, max_fps (0 là không giới hạn).
static func read() -> Dictionary:
	var driver := RenderingServer.get_current_rendering_driver_name()
	var method := RenderingServer.get_current_rendering_method()
	var card := RenderingServer.get_video_adapter_name()
	var kind := _kind(card, driver, RenderingServer.get_video_adapter_type(), adapters())
	return {
		"name": card if card != "" else "không có (chạy không màn hình)",
		"kind": kind,
		"kind_text": KINDS[kind],
		"driver": driver,
		"driver_text": DRIVERS.get(driver, driver),
		"api_version": RenderingServer.get_video_adapter_api_version(),
		"method": method,
		"method_text": METHODS.get(method, method),
		"size": DisplayServer.window_get_size(),
		"refresh": maxf(DisplayServer.screen_get_refresh_rate(), 0.0),
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"max_fps": Engine.max_fps,
	}


static func lines() -> PackedStringArray:
	var i := read()
	var out := PackedStringArray([
		"Card: %s (%s)" % [i.name, i.kind_text],
		"Driver: %s %s, %s" % [i.driver_text, i.api_version, i.method_text],
		"Cửa sổ: %d x %d, màn hình %s" % [i.size.x, i.size.y, "%.0f Hz" % i.refresh if i.refresh > 0.0 else "không rõ tần số"],
		"Vsync: %s, %s" % ["bật" if i.vsync else "tắt", "giới hạn %d FPS" % i.max_fps if i.max_fps > 0 else "không giới hạn FPS"],
	])
	if adapters().size() > 1:
		var names := PackedStringArray()
		for a: Dictionary in adapters():
			if not a.software:
				names.append("%s (%s, %d MB riêng)" % [a.name, KINDS["discrete" if a.discrete else "integrated"], a.dedicated_mb])
		out.append("Card trong máy: " + ", ".join(names))
	return out


static func log_all() -> void:
	for line in lines():
		print("[GPU] ", line)
	# Không in đường dẫn thật: nó chứa tên tài khoản, mà người chơi gửi file này khi báo lỗi.
	print("[GPU] Thư mục log: ", "%APPDATA%\\CarSML\\logs" if OS.has_feature("windows") else "user://logs")


## Danh sách card Windows báo, mạnh nhất đứng đầu; rỗng trên hệ khác hoặc khi thiếu DLL.
static func adapters() -> Array:
	if not _adapters_read:
		_adapters_read = true
		if ClassDB.class_exists("CarSmlGpu"):
			_adapters = ClassDB.instantiate("CarSmlGpu").call("adapters")
	return _adapters


## Vulkan nói đúng loại card. Với D3D12, Godot coi card nào có chút bộ nhớ riêng cũng là card rời, kể cả card tích hợp; với
## OpenGL thì không nói gì. Hai trường hợp đó tra danh sách của Windows.
static func _kind(card: String, driver: String, type: int, list: Array) -> String:
	if driver != "vulkan":
		for a: Dictionary in list:
			if a.name == card:
				return "cpu" if a.software else ("discrete" if a.discrete else "integrated")
	match type:
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
			return "discrete"
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
			return "integrated"
		RenderingDevice.DEVICE_TYPE_CPU:
			return "cpu"
	return "other"
