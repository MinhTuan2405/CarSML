extends Node
## Cảnh khởi động. Không có tham số thử thì mở menu (ui/shell.gd). Tham số cho người chơi:
##   --windowed         chạy cửa sổ lần này     --reset-settings  đưa cài đặt về mặc định
##   --no-audio         tắt tiếng lần này
##   --safe-mode        OpenGL, cửa sổ, nhẹ nhất --keep-gpu        không tự chuyển sang card rời
## Tham số để thử, ghi sau dấu `--`:
##   --smoke-test       kiểm tra lõi Rust rồi thoát
##   --drive-test       tài xế máy lái hết tuyến (chạy headless được)
##   --menu-test        cài đặt, menu và cập nhật (headless)
##   --update-test <http://127.0.0.1:cổng | live>    mở game bình thường rồi tự bấm Cập nhật, xem dev/update_driver.gd
##   --shot <thư mục> [close|drive]  chụp ảnh   --menu-shot <thư mục>  chụp các menu
##   --gpu-test <bài>   chọn card, giới hạn FPS, lớp F3
##   --road-view [mã file]  xem mạng đường trong data/roads từ trên xuống
##   --benchmark [file.json]  đo FPS trong cabin; thêm --town để đo ở góc phố mẫu
##   --town-sample      lái thử ở ngã tư đô thị mẫu, xem dev/town_sample.gd
##   --people <test | thư mục ảnh>  kiểm hoặc chụp model người và xe máy, xem dev/people_shots.gd
##   --scenario <mã> [--seed n]  mở cảnh ngay trước chỗ xảy ra một tình huống bất ngờ (data/scenarios), lái bằng bàn phím; seed khác thì chỗ khác
##   --road <mã file> [--route <mã tuyến>]  mở mạng đường khác, thí dụ cao_toc_mau; có chuyến đang lưu thì chuyến đó mở sau
## Các bài thử chạy không vsync, không giới hạn FPS.

const SmokeTest := preload("res://smoke_test.gd")
const Shell := preload("res://ui/shell.gd")
const Startup := preload("res://system/startup.gd")
const Relaunch := preload("res://system/relaunch.gd")
const MODES := {
	"--drive-test": "res://dev/drive_test.gd",
	"--menu-test": "res://dev/menu_test.gd",
	"--menu-shot": "res://dev/menu_shots.gd",
	"--fake-releases": "res://dev/fake_releases.gd",
	"--shot": "res://dev/shots.gd",
	"--benchmark": "res://dev/benchmark.gd",
	"--gpu-test": "res://dev/gpu_test.gd",
	"--road-view": "res://dev/road_view.gd",
	"--town-sample": "res://dev/town_sample.gd",
	"--people": "res://dev/people_shots.gd",
	"--scenario": "res://dev/scenario_play.gd",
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
	# Thứ tự này là bắt buộc: Startup đè chế độ an toàn lên cài đặt, và có thể chuyển game sang tiến trình khác.
	Settings.start(Relaunch.launch_args())
	if not await Startup.begin(self):
		return
	var shell := Shell.new()
	add_child(shell)
	if args.has("--update-test"):
		add_child(load("res://dev/update_driver.gd").new(shell))
