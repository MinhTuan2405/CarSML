extends RefCounted
## `CarSML.exe --safe-mode`: OpenGL (chạy được cả khi Vulkan và Direct3D 12 hỏng), cửa sổ 1280x720, hình nhẹ nhất.
## Driver phải chọn trước khi Godot khởi động, nên khi chỉ có cờ này thì startup.gd mở lại game với ENGINE_ARGS. Nếu máy không mở
## nổi tới đó thì dùng file CarSML-an-toan.bat cạnh exe, nó truyền sẵn các tham số này.

const FLAG := "--safe-mode"
const ENGINE_ARGS := ["--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3", "--windowed", "--resolution", "1280x720"]
const NOTICE := "Chế độ an toàn: OpenGL, hình ảnh ở mức thấp nhất."


static func active() -> bool:
	return FLAG in OS.get_cmdline_args() or FLAG in OS.get_cmdline_user_args()


static func on_safe_driver() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Gọi sau khi mọi cài đặt đồ họa khác đã áp, để đè lên chúng.
static func apply(window: Window) -> void:
	window.mode = Window.MODE_WINDOWED
	window.msaa_3d = Viewport.MSAA_DISABLED
	window.scaling_3d_scale = 0.75
	window.mesh_lod_threshold = 4.0
	RenderingServer.directional_shadow_atlas_set_size(1024, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
