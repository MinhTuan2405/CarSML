extends Node
## Đo FPS trong cabin, ba gương đều bật, xe đang chạy. Dùng scripts/benchmark.sh, hoặc:
##   godot --path game --resolution 1920x1080 --disable-vsync --fixed-fps 60 -- --benchmark [ket_qua.json]
## Thêm `--low-beam` ở cuối để bật đèn cốt, `--high-beam` để bật pha.
## `--small-window`: vẫn vẽ đủ 1080p nhưng thu vào cửa sổ 320x180, để gần như bỏ khoản chép hình của Xvfb mà máy có màn hình thật không có.
## Mốc 60 FPS của V01-04 tính bằng cách này (quyết định của điều phối viên, 2026-12-24, xem DECISIONS.md). Báo số FPS nào cũng phải nói rõ đo
## bằng cách nào: `--small-window` hay cửa sổ Xvfb 1080p.
## `--night`: trời tối, xe do máy lái bật đèn; ghi thêm `--low-beam` để xe người chơi cũng bật.
## `--town`: đo ở góc phố mẫu (dev/town_sample.gd), xe đứng tại vạch dừng; `--town-drive`: xe chạy dọc phố.
## `--at pho | duong_dan | cao_toc`: đo trên tuyến đang chơi: chạy qua hai ngã tư ở đại lộ (có dừng ở vạch), lên đường dẫn rồi nhập, giữa cao tốc.
## `--quality low | medium | high`: mức đồ họa, mặc định high.
## `--density vang | thua | binh_thuong | dong | cao_diem | un_tac`: mức mật độ giao thông, mặc định binh_thuong.
## `--whole-route`: lái hết tuyến đang chơi; `--opening`: chỉ đo lúc mở cảnh. Cả hai ở route_bench.gd.
## Không ghi gì thì vẫn là cao tốc mẫu, để so được với các số đo cũ.
## `--fixed-fps 60` làm mỗi khung hình luôn là 1/60 giây trong game, nên lần nào cũng vẽ đúng cùng một loạt khung hình;
## thời gian thì đo bằng đồng hồ thật.

const Main := preload("res://main.tscn")
const Autopilot := preload("res://dev/autopilot.gd")
const RoutePilot := preload("res://dev/route_pilot.gd")
const TownSample := preload("res://dev/town_sample.gd")
const TownDriver := preload("res://dev/town_driver.gd")
const FrameParts := preload("res://dev/frame_parts.gd")
const RouteBench := preload("res://dev/route_bench.gd")

const WARMUP_FRAMES := 600
const FRAMES := 1800
const MIRROR_FRAMES := 80
## Cỡ cảnh khi chạy `--small-window`.
const RENDER_SIZE := Vector2i(1920, 1080)
const SMALL_WINDOW := Vector2i(320, 180)
## Tham số -> các công tắc đèn phải bấm.
## `--at` -> [đoạn, lý trình trên đoạn].
const PLACES := {"pho": ["dai_lo_1", 90.0], "duong_dan": ["duong_len", 240.0], "cao_toc": ["ct_2", 400.0]}
const BEAMS := {"--low-beam": ["headlamps", "headlamps"], "--high-beam": ["headlamps", "headlamps", "high"]}

var _main: Node3D
var _frame := 0
var _last := 0
var _times := PackedFloat64Array()
var _triangles := 0.0
var _draws := 0.0
var _cabin_ms := 0.0
var _mirror_ms := {}
var _mirror_renders := 0
var _mirror_period := 0
var _start_s := 0.0
var _parts: FrameParts


func _ready() -> void:
	# Đo sức của card, không đo tần số màn hình.
	Engine.max_fps = 0
	if OS.get_cmdline_user_args().has("--small-window"):
		var window := get_window()
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_size = RENDER_SIZE
		window.size = SMALL_WINDOW
	var args := OS.get_cmdline_user_args()
	var level := args[args.find("--quality") + 1] if args.has("--quality") else "high"
	if not Settings.GRAPHICS.has(level):
		printerr("[BENCH] --quality phải là một trong: ", ", ".join(Settings.GRAPHICS.keys()))
		get_tree().quit(1)
		return
	use_level(level)
	var density: String = args[args.find("--density") + 1] if args.has("--density") else Settings.value("density")
	if not density in Settings.SCHEMA.density.options:
		printerr("[BENCH] --density phải là một trong: ", ", ".join(Settings.SCHEMA.density.options))
		get_tree().quit(1)
		return
	Settings.set_value("density", density)
	if args.has("--whole-route") or args.has("--opening"):
		var file := args[args.find("--benchmark") + 1] if args.find("--benchmark") + 1 < args.size() else ""
		set_process(false)
		var route := RouteBench.new(file, args.has("--opening"), level)
		add_child(route)
		if route._main.error == "" and route._main.car.model:
			_press_lights(route._main.car)
		return
	var in_town := args.has("--town") or args.has("--town-drive")
	var place := args[args.find("--at") + 1] if args.has("--at") else ""
	if place != "" and not PLACES.has(place):
		printerr("[BENCH] --at phải là một trong: ", ", ".join(PLACES.keys()))
		get_tree().quit(1)
		return
	_main = TownSample.new() if in_town else Main.instantiate()
	if not in_town and place == "":
		_main.road = "cao_toc_mau"
	add_child(_main)
	if _main.error != "" or _main.car.model == null or _main.mirrors.viewports.size() != 3:
		printerr("[BENCH] cần đủ model xe và ba gương, chạy tools/build_models.sh trước")
		get_tree().quit(1)
		return
	if args.has("--town-drive"):
		var start: Transform3D = _main.start_transform()
		start.origin.z = 112.0
		_main.car.reset(start)
		_main.car.driver = TownDriver.new(TownSample.LANE, 20.0)
	elif in_town:
		_main.car.reset(_main.stop_transform())
		_main.car.driver = null
	elif place != "":
		_start_at(PLACES[place])
	else:
		_main.car.driver = Autopilot.new(_main.path, _main.traffic)
	_press_lights(_main.car)
	_mirror_period = _main.mirrors.period
	var views: Array[Viewport] = [get_viewport()]
	views.append_array(_main.mirrors.viewports)
	for v in views:
		RenderingServer.viewport_set_measure_render_time(v.get_viewport_rid(), true)
	_parts = FrameParts.new(views)
	var car: Node3D = _main.car
	_parts.take([["main", _main], ["stream", _main.get("stream")], ["traffic", _main.traffic], ["car", car], ["audio", car.audio], ["camera", _main.camera],
		["mirrors", _main.mirrors], ["keyboard", _main.keyboard]].filter(func(n: Array) -> bool: return n[1] != null and n[1].has_method("_process") and n[1].is_processing()))


## Chạy với mức đồ họa này mà không đọc, không ghi cài đặt của người chơi.
static func use_level(level: String) -> void:
	Settings._values.graphics = level
	Settings._started = true
	Settings._apply("graphics")
	Settings._started = false


func _press_lights(car: Node3D) -> void:
	for beam: String in BEAMS:
		if OS.get_cmdline_user_args().has(beam):
			for control: String in BEAMS[beam]:
				car.lights.press(control)


func _start_at(place: Array) -> void:
	var path: RefCounted = _main.path
	var s: float = path.starts[path.segments.find(place[0])] + place[1]
	var here: Vector3 = path.at(s, path.drive_x(s))
	var ahead: Vector3 = path.at(s + 2.0, path.drive_x(s + 2.0))
	_main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()
	_main.traffic.restart()
	_main.camera.snap()
	_main.car.driver = RoutePilot.new(path, s, _main.signals, _main.traffic)


func _process(delta: float) -> void:
	_measure()
	_parts.run(delta)


func _measure() -> void:
	var now := Time.get_ticks_usec()
	_frame += 1
	if _frame == WARMUP_FRAMES:
		_start_s = _main.place.x
		_mirror_renders = _main.mirrors.renders
		_main.mirrors.period = _mirror_period
		_parts.recording = true
		_parts.begin()
	elif _frame > WARMUP_FRAMES - MIRROR_FRAMES and _frame < WARMUP_FRAMES:
		# Godot chỉ trả thời gian GPU của khung nhìn được vẽ liên tục, nên lúc khởi động cho cả ba gương vẽ mọi khung hình
		# một lúc để biết giá của từng gương.
		_main.mirrors.period = 1
		if _frame > WARMUP_FRAMES - MIRROR_FRAMES + 10:
			for v: Viewport in _main.mirrors.viewports:
				_mirror_ms[v.name] = _mirror_ms.get(v.name, 0.0) + RenderingServer.viewport_get_measured_render_time_gpu(v.get_viewport_rid()) / (MIRROR_FRAMES - 11)
	elif _frame > WARMUP_FRAMES:
		_parts.begin()
		_times.append((now - _last) / 1000.0)
		_triangles += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_cabin_ms += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_last = now
	if _times.size() == FRAMES:
		_report()


func _report() -> void:
	if _mirror_ms.size() != 3 or _mirror_ms.values().min() <= 0.0:
		printerr("[BENCH] có gương không được vẽ, số đo không dùng được: ", _mirror_ms)
		set_process(false)
		get_tree().quit(1)
		return
	var sorted := _times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in _times:
		total += t
	var slow := 0.0
	var count := FRAMES / 100
	for i in count:
		slow += sorted[FRAMES - 1 - i]
	for k: String in _mirror_ms:
		_mirror_ms[k] = snappedf(_mirror_ms[k], 0.01)
	var size := get_viewport().get_visible_rect().size
	var result := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"cpu": OS.get_processor_name(),
		"godot": Engine.get_version_info().string,
		"resolution": "%dx%d" % [size.x, size.y],
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"window": "%dx%d" % [get_window().size.x, get_window().size.y],
		"rendered": "%dx%d" % [get_viewport().get_texture().get_width(), get_viewport().get_texture().get_height()],
		"frames": FRAMES,
		"fps_average": snappedf(FRAMES * 1000.0 / total, 0.1),
		"fps_min": snappedf(1000.0 / sorted[-1], 0.1),
		"fps_1_percent_low": snappedf(count * 1000.0 / slow, 0.1),
		"triangles_per_frame": int(_triangles / FRAMES),
		"draw_calls_per_frame": int(_draws / FRAMES),
		"gpu_ms_cabin": snappedf(_cabin_ms / FRAMES, 0.01),
		"gpu_ms_per_mirror_render": _mirror_ms,
		"mirrors": _main.mirrors.viewports.size(),
		"mirror_updates_per_frame": snappedf(float(_main.mirrors.renders - _mirror_renders) / FRAMES, 0.01),
		"video_memory_mb": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0),
		"objects_in_scene": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"cpu_parts_ms_average_median": _parts.summary(),
		"scene": "town" if _main is TownSample else "highway",
		"lights": _main.car.lights.state.keys().filter(func(k: String) -> bool: return k in ["low", "high"] and _main.car.lights.state[k]),
		"road_from_to": [int(_start_s), int(_main.place.x)],
	}
	print("[BENCH] ", JSON.stringify(result))
	var args := OS.get_cmdline_user_args()
	var file := args.find("--benchmark") + 1
	if file < args.size():
		var out := FileAccess.open(args[file], FileAccess.WRITE)
		out.store_string(JSON.stringify(result, "  ") + "\n")
	set_process(false)
	get_tree().quit()
