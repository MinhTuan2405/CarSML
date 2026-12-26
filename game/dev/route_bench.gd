extends Node
## Đo trên cả tuyến đang chơi, chạy qua benchmark.gd:
##   --whole-route  tài xế máy lái từ ô đỗ tới đích: FPS, khung hình dài kèm lý trình, bộ nhớ ở đầu, giữa, cuối tuyến.
##                  Tài xế dừng 1 giây ở mọi vạch dừng và không chờ đèn đỏ, để số đo không có quãng đứng yên.
##   --opening      chỉ mở cảnh ở đầu tuyến rồi thoát: thời gian tới khung hình đầu tiên lái được, bộ nhớ lúc đứng ở ô đỗ.
##                  Thêm --models-ready: model xe đã đọc xong trước khi bấm giờ, như lúc chọn tuyến trong menu (ui/shell.gd đọc sẵn).
## Cảnh chơi luôn dựng như trong game; nhịp `--fixed-fps 60` như benchmark.gd.

const Main := preload("res://main.tscn")
const RoutePilot := preload("res://dev/route_pilot.gd")
const FrameParts := preload("res://dev/frame_parts.gd")

## Khung hình chạy thử trước khi đo, xe đứng ở ô đỗ.
const WARMUP := 240
const STANDING := 120
const LONG_MS := 33.3
const VERY_LONG_MS := 50.0
## Ở mức Ùn tắc đi hết tuyến mất khoảng 1390 giây.
const MAX_FRAMES := 60 * 2400

var _file: String
var _opening: bool
var _level: String
var _main: Node3D
var _parts: FrameParts
var _frame := 0
var _last := 0
var _times := PackedFloat64Array()
var _stations := PackedFloat32Array()
var _draws := PackedInt32Array()
var _triangles := 0.0
var _most_triangles := 0
var _long := []
## Số xe nhiều nhất trên mạng, và số xe có hình trong tầm vẽ ở từng khung hình.
var _most_cars := 0
var _drawn := PackedInt32Array()
var _memory := {}
var _open_ms := {}
var _models := []


func _init(file: String, opening: bool, level: String) -> void:
	_file = file
	_opening = opening
	_level = level


func _ready() -> void:
	if "--models-ready" in OS.get_cmdline_user_args():
		for file in ResourceLoader.list_directory("res://models"):
			if file.ends_with(".glb"):
				_models.append(load("res://models/" + file))
	var from := Time.get_ticks_usec()
	_main = Main.instantiate()
	add_child(_main)
	_open_ms.scene_built = _since(from)
	if _main.error != "" or _main.car.model == null:
		printerr("[BENCH] cần đủ model xe, chạy tools/build_models.sh trước")
		get_tree().quit(1)
		return
	set_process(false)
	await RenderingServer.frame_post_draw
	_open_ms.first_frame = _since(from)
	await RenderingServer.frame_post_draw
	_open_ms.second_frame = _since(from)
	if _opening:
		for i in STANDING:
			await RenderingServer.frame_post_draw
		_write({"level": _level, "open_ms": _open_ms, "memory_at_start": memory(), "nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "build": _build_times()})
		return
	var views: Array[Viewport] = [get_viewport()]
	views.append_array(_main.mirrors.viewports)
	_parts = FrameParts.new(views)
	var car: Node3D = _main.car
	var nodes := [["main", _main], ["traffic", _main.traffic], ["car", car], ["audio", car.audio], ["camera", _main.camera],
		["mirrors", _main.mirrors], ["keyboard", _main.keyboard]]
	if "stream" in _main:
		nodes.push_front(["stream", _main.stream])
	_parts.take(nodes.filter(func(n: Array) -> bool: return n[1].has_method("_process") and n[1].is_processing()))
	set_process(true)


## Bộ nhớ của tiến trình (RAM thật đang giữ) và bộ nhớ hình, MB.
static func memory() -> Dictionary:
	var out := {"video_mb": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0),
		"godot_mb": int(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0)}
	var status := FileAccess.open("/proc/self/status", FileAccess.READ)
	while status and not status.eof_reached():
		var line := status.get_line()
		if line.begins_with("VmRSS:"):
			out.ram_mb = int(line.trim_prefix("VmRSS:").strip_edges().get_slice(" ", 0).to_int() / 1024.0)
	return out


func _process(delta: float) -> void:
	_measure()
	_parts.run(delta)


func _measure() -> void:
	var now := Time.get_ticks_usec()
	_frame += 1
	if _frame == WARMUP:
		_memory.start = memory()
		_main.car.driver = RoutePilot.new(_main.path, -1.0, _main.signals, _main.traffic)
		_parts.recording = true
		_parts.begin()
	elif _frame > WARMUP:
		_parts.begin()
		var ms := (now - _last) / 1000.0
		var s: float = _main.place.x
		_times.append(ms)
		_stations.append(s)
		_draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		var triangles := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		_triangles += triangles
		_most_cars = maxi(_most_cars, _main.traffic.core.call("count"))
		_drawn.append(_main.traffic.cars().size())
		_parts.add("giao thông: lõi", _main.traffic.core_usec / 1000.0)
		_parts.add("giao thông: đặt hình", _main.traffic.draw_usec / 1000.0)
		_most_triangles = maxi(_most_triangles, triangles)
		if ms > LONG_MS:
			_long.append({"ms": snappedf(ms, 0.1), "s": int(s), "parts": _last_parts()})
		if not _memory.has("middle") and s > (_main.path.start + _main.path.finish) / 2:
			_memory.middle = memory()
		if _main.has_arrived or _times.size() > MAX_FRAMES:
			_report()
	_last = Time.get_ticks_usec()


## Các phần đáng kể của khung hình vừa rồi, ms.
func _last_parts() -> Dictionary:
	var out := {}
	for part: String in _parts.samples:
		var ms: float = _parts.samples[part][-1]
		if ms > 2.0:
			out[part.strip_edges()] = snappedf(ms, 0.1)
	return out


func _report() -> void:
	_memory.end = memory()
	var sorted := _times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in _times:
		total += t
	var slow := 0.0
	var count := maxi(1, _times.size() / 100)
	for i in count:
		slow += sorted[-1 - i]
	var worst_draw := 0
	for i in _draws.size():
		if _draws[i] > _draws[worst_draw]:
			worst_draw = i
	var size := get_viewport().get_visible_rect().size
	_write({
		"level": _level, "density": Settings.value("density"), "cars_on_network_most": _most_cars, "cars_drawn_most": Array(_drawn).max(),
		"cars_drawn_average": roundi(Array(_drawn).reduce(func(a: int, b: int) -> int: return a + b, 0) / float(_drawn.size())), "gpu": RenderingServer.get_video_adapter_name(), "resolution": "%dx%d" % [size.x, size.y],
		"window": "%dx%d" % [get_window().size.x, get_window().size.y], "arrived": _main.has_arrived, "station_at_end": int(_main.place.x),
		"open_ms": _open_ms, "frames": _times.size(), "seconds": snappedf(total / 1000.0, 0.1),
		"fps_average": snappedf(_times.size() * 1000.0 / total, 0.1), "fps_1_percent_low": snappedf(count * 1000.0 / slow, 0.1),
		"longest_ms": snappedf(sorted[-1], 0.1), "over_33_ms": _long.size(),
		"over_50_ms": _long.filter(func(f: Dictionary) -> bool: return f.ms > VERY_LONG_MS).size(), "long_frames": _long.slice(0, 60),
		"fps_by_500_m": _by_station(), "memory": _memory,
		"draw_calls_most": [_draws[worst_draw], int(_stations[worst_draw])], "triangles_average": int(_triangles / _times.size()), "triangles_most": _most_triangles,
		"cpu_parts_ms_average_median": _parts.summary(), "build": _build_times(),
	})


## FPS trung bình của từng quãng 500 m, để biết chỗ nào nặng.
func _by_station() -> Dictionary:
	var spent := {}
	for i in _times.size():
		var sum: Array = spent.get_or_add(int(_stations[i] / 500.0) * 500, [0.0, 0])
		sum[0] += _times[i]
		sum[1] += 1
	var out := {}
	for s: int in spent:
		out[str(s)] = snappedf(spent[s][1] * 1000.0 / spent[s][0], 0.1)
	return out


func _build_times() -> Dictionary:
	if "stream" in _main:
		return _main.stream.report()
	return {"scenery_s": snappedf(_main.scenery.build_seconds, 0.01) if _main.scenery else 0.0}


func _write(result: Dictionary) -> void:
	print("[BENCH] ", JSON.stringify(result))
	if _file != "":
		var out := FileAccess.open(_file, FileAccess.WRITE)
		out.store_string(JSON.stringify(result, "  ") + "\n")
	set_process(false)
	get_tree().quit()


static func _since(from: int) -> float:
	return snappedf((Time.get_ticks_usec() - from) / 1000.0, 0.1)
