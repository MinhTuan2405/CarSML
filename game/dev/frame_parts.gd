extends RefCounted
## Chia thời gian một khung hình theo phần, cho benchmark.gd. Chỉ dùng khi đo.
##
## Phần script: `take` tắt `_process` của node rồi `run` tự gọi lại theo đúng thứ tự cây cảnh và bấm giờ, nên game chạy y như cũ.
## Phần vẽ: `frame_pre_draw` và `frame_post_draw` của RenderingServer, cùng thời gian CPU mà nó tự đo cho từng khung nhìn.
## Thời gian CPU thật của tiến trình đọc từ /proc: không tính lúc bị tiến trình khác chiếm chỗ, nên ít phụ thuộc tải của máy.

## Lấy ở mỗi khung hình, mili giây: {tên phần: PackedFloat64Array}.
var samples := {}
var recording := false

var _nodes: Array = []
var _viewports: Array[Viewport] = []
var _drawing := 0
var _drawn := 0
var _cpu_main := 0.0
var _cpu_all := 0.0


func _init(viewports: Array[Viewport]) -> void:
	_viewports = viewports
	RenderingServer.frame_pre_draw.connect(_before_draw)
	RenderingServer.frame_post_draw.connect(_after_draw)


## `nodes`: các [tên, node] theo thứ tự cây cảnh.
func take(nodes: Array) -> void:
	_nodes = nodes
	for n: Array in nodes:
		n[1].set_process(false)


func run(delta: float) -> void:
	for n: Array in _nodes:
		var from := Time.get_ticks_usec()
		n[1]._process(delta)
		_add("script " + n[0], (Time.get_ticks_usec() - from) / 1000.0)


## Gọi ở đầu mỗi khung hình đang đo.
func begin() -> void:
	var cpu_main := main_thread_ms()
	var cpu_all := process_ms()
	if _cpu_main > 0.0:
		_add("cpu luồng chính", cpu_main - _cpu_main)
		_add("cpu mọi luồng", cpu_all - _cpu_all)
	_cpu_main = cpu_main
	_cpu_all = cpu_all
	if _drawn > 0:
		_add("sau khi vẽ tới khung sau", (Time.get_ticks_usec() - _drawn) / 1000.0)
	_drawing = Time.get_ticks_usec()


func _before_draw() -> void:
	if recording:
		var now := Time.get_ticks_usec()
		_add("đầu khung tới lúc vẽ", (now - _drawing) / 1000.0)
		_add("TIME_PHYSICS_PROCESS", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		_drawing = now


func _after_draw() -> void:
	if not recording:
		return
	_drawn = Time.get_ticks_usec()
	var total := (_drawn - _drawing) / 1000.0
	_add("vẽ và đưa lên màn hình", total)
	var setup := RenderingServer.get_frame_setup_time_cpu()
	_add("  chuẩn bị khung", setup)
	for v in _viewports:
		# Khung nhìn không vẽ ở khung hình này thì số cũ còn đó, nên chỉ camera chính là cộng được.
		var ms := RenderingServer.viewport_get_measured_render_time_cpu(v.get_viewport_rid())
		_add("  cpu " + ("camera chính" if v is Window else String(v.name)), ms)


func _add(part: String, ms: float) -> void:
	if not recording:
		return
	if not samples.has(part):
		samples[part] = PackedFloat64Array()
	samples[part].append(ms)


## {tên phần: [trung bình, trung vị]}, mili giây.
func summary() -> Dictionary:
	var out := {}
	for part: String in samples:
		var sorted: PackedFloat64Array = samples[part].duplicate()
		sorted.sort()
		var total := 0.0
		for v in sorted:
			total += v
		out[part] = [snappedf(total / sorted.size(), 0.001), snappedf(sorted[sorted.size() / 2], 0.001)]
	return out


## Thời gian luồng chính thật sự ngồi trên CPU, ms. 0 khi hệ điều hành không có /proc.
static func main_thread_ms() -> float:
	var line := _first_line("/proc/self/schedstat")
	return line.get_slice(" ", 0).to_float() / 1e6 if line else 0.0


## Như trên cho mọi luồng của tiến trình; hệ điều hành chỉ ghi tới 10 ms nên chỉ dùng số trung bình.
static func process_ms() -> float:
	var line := _first_line("/proc/self/stat")
	if line.is_empty():
		return 0.0
	var fields := line.substr(line.rfind(")") + 2).split(" ")
	return (fields[11].to_float() + fields[12].to_float()) * 10.0


static func _first_line(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_line() if f else ""
