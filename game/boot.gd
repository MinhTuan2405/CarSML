extends Node
## Cảnh khởi động. Không có tham số thì mở cảnh chơi. Tham số để thử:
##   --smoke-test   kiểm tra lõi Rust rồi thoát        --drive-test  tài xế máy lái hết tuyến (chạy headless được)
##   --shot <thư mục> [close|drive]  chụp ảnh           --benchmark [file.json]  đo FPS trong cabin

const MAIN_SCENE := "res://main.tscn"
const SmokeTest := preload("res://smoke_test.gd")
const MODES := {
	"--drive-test": "res://dev/drive_test.gd",
	"--shot": "res://dev/shots.gd",
	"--benchmark": "res://dev/benchmark.gd",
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
			add_child(script.new())
			return
	get_tree().change_scene_to_file.call_deferred(MAIN_SCENE)
