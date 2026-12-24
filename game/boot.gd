extends Node
## Cảnh khởi động. Không có tham số thử thì mở cảnh chơi. Tham số cho người chơi:
##   --safe-mode    OpenGL, cửa sổ, hình nhẹ nhất       --keep-gpu    không tự chuyển sang card rời
## Tham số để thử:
##   --smoke-test   kiểm tra lõi Rust rồi thoát        --drive-test  tài xế máy lái hết tuyến (chạy headless được)
##   --shot <thư mục> [close|drive]  chụp ảnh           --benchmark [file.json]  đo FPS trong cabin
##   --gpu-test <bài>  chọn card, giới hạn FPS, lớp F3   (các bài thử chạy không vsync, không giới hạn FPS)

const MAIN_SCENE := "res://main.tscn"
const SmokeTest := preload("res://smoke_test.gd")
const Startup := preload("res://system/startup.gd")
const MODES := {
	"--drive-test": "res://dev/drive_test.gd",
	"--shot": "res://dev/shots.gd",
	"--benchmark": "res://dev/benchmark.gd",
	"--gpu-test": "res://dev/gpu_test.gd",
}


func _ready() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if args.has("--smoke-test"):
		get_tree().quit(SmokeTest.new().run())
		return
	for flag: String in MODES:
		if args.has(flag):
			var script: GDScript = load(MODES[flag])
			# Script hỏng thì thoát ngay, đừng để test chờ tới hết giờ.
			if script == null or not script.can_instantiate():
				get_tree().quit(1)
				return
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			add_child(script.new())
			return
	if not await Startup.begin(self):
		return
	get_tree().change_scene_to_file.call_deferred(MAIN_SCENE)
