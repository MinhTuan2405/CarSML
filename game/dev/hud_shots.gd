extends "res://dev/test_steps.gd"
## Chụp HUD lúc lái (cần GPU) trên tuyến đang chơi, ở ba cỡ cửa sổ, cỡ cuối là nhỏ nhất game cho phép. Chạy: tools/shoot.sh hud
## Mỗi cỡ, từ ghế lái và từ sau xe: thẻ phím đang hiện (đứng trong phố, ban ngày), đã mờ (đang chạy), và ban đêm chạy quá tốc độ khi chưa bật đèn.

const Main := preload("res://main.tscn")
const NetPilot := preload("res://dev/net_pilot.gd")
const Fast := preload("res://dev/hud_test.gd").Fast
const Gamepad := preload("res://input/gamepad.gd")
const SIZES := [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(960, 540)]

var _dir: String
var _main: Node3D


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	# Cách co giao diện như Settings.start, vốn không chạy khi chụp ảnh.
	var window := get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Settings.UI_SIZE
	_main = Main.instantiate()
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_main.process_mode = Node.PROCESS_MODE_PAUSABLE
	await _all_sizes("ngay_the_phim", "pho_1", 30.0, null)
	await _cards()
	var calm := NetPilot.new(_main.path, 0.0)
	calm.top_kmh = 45.0
	await _all_sizes("ngay_da_mo", "duong_ngoai", 60.0, calm)
	_main.surroundings.set_night(true)
	var fast := Fast.new(_main.path, 0.0)
	fast.top_kmh = 72.0
	await _all_sizes("dem_hai_canh_bao", "duong_ngoai", 60.0, fast)
	get_tree().quit()


func _all_sizes(state: String, segment: String, along: float, pilot: Object) -> void:
	var path: RefCounted = _main.path
	var s: float = path.starts[path.segments.find(segment)] + along
	var here: Vector3 = path.at(s, path.drive_x(s))
	_main.car.driver = _main.keyboard
	_main.stream.settle(here)
	_main.car.reset(Transform3D(Basis.looking_at((path.at(s + 2.0, path.drive_x(s + 2.0)) - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()
	_main.camera.snap()
	_main.traffic.restart()
	_main.hud.keys.bring_back()
	if pilot:
		pilot._s = s
		_main.car.driver = pilot
		if pilot is Fast:
			await wait_for(func() -> bool: return _main.hud.warnings.active().size() == 2, 20.0)
			_main.hud.keys.advance(20.0, 30.0)
			await seconds(1.0)
		else:
			await wait_for(func() -> bool: return not _main.hud.keys.visible, 25.0)
	else:
		await seconds(1.0)
	for view: String in ["ghe", "sau"]:
		for size: Vector2i in SIZES:
			get_window().size = size
			await frames(6)
			await _save("%s_%d_%s" % [view, size.x, state])
		_main.camera.switch()
		await seconds(0.6)
	get_window().size = SIZES[0]


## Thẻ của số sàn và tay cầm, HUD tắt mà câu báo còn, bảng phím có dòng mới.
func _cards() -> void:
	var hud: CanvasLayer = _main.hud
	_main.car.use_vehicle("sedan_d_mt")
	await frames(6)
	await _save("ghe_the_so_san")
	_main.car.use_vehicle("sedan_d")
	Gamepad.in_use = true
	await frames(6)
	await _save("ghe_the_tay_cam")
	Gamepad.in_use = false
	hud.show_banner("Đã đến điểm cuối   12:34\nNhấn Enter để chạy lại")
	await tap(KEY_TAB)
	await frames(6)
	await _save("ghe_tat_hud_con_cau_bao")
	await tap(KEY_TAB)
	hud.show_banner("")
	_main.key_guide.open()
	await frames(6)
	await _save("huong_dan_phim")
	_main.key_guide.close()


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("%s/%s.png" % [_dir, file])
	print("@@%s %s %.0f km/h, giới hạn %d, cảnh báo %s" % [file, image.get_size(), _main.car.state.speed_kmh, _main.hud.limit.kmh, _main.hud.warnings.active()])
