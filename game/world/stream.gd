extends Node3D
## Tải cảnh theo đoạn: chỉ giữ những phần của cảnh (`Piece`) ở quanh xe. Phần nào sắp cần thì tính lưới ở luồng phụ, rồi luồng chính gắn
## dần vào cây, mỗi khung hình không quá `BUDGET_USEC`; đi xa thì giải phóng. Dựng lại một phần luôn ra y như lần trước, vì mọi
## lựa chọn ngẫu nhiên nằm trong kế hoạch đã tính lúc mở cảnh hoặc trong seed riêng của phần đó.
##
## Ai có cảnh để tải thì tạo các `Piece` rồi gọi `add`; không có bộ tải (test dựng riêng một phần) thì gọi `build_all`, dựng hết ngay.
## main.gd đặt node này TRƯỚC xe trong cây, để mặt đường có trước khi xe chạy nhịp của khung hình đó.
##
## Mặt va chạm (`solid`) có bảo đảm riêng: ô nào còn cách xe dưới `GUARD` mà chưa gắn thì gắn ngay tại chỗ, không đợi; `late` đếm số lần đó.
## Xe bị đặt sang chỗ khác (về điểm đầu, mở chuyến đã lưu) thì `settle` dựng xong quanh chỗ mới rồi mới chạy tiếp.

const Lod := preload("res://world/lod.gd")

## Thời gian luồng chính được dùng để gắn, gỡ trong một khung hình. Một bước không cắt nhỏ hơn được nên khung hình có thể vượt đúng một bước.
const BUDGET_USEC := 1200
## Tải sớm hơn tầm vẽ chừng này, m; giải phóng khi xa thêm chừng này nữa, để đi tới đi lui quanh ngưỡng không phải dựng lại mãi.
const MARGIN := 40.0
const KEEP := 90.0
## Nhìn trước theo tốc độ và theo đường GPS: xe sẽ ở đâu sau chừng này giây.
const LEADS := [2.5, 5.0]
## Mỗi khung hình xét lại một phần này của danh sách.
const SCAN_FRAMES := 6
## Dời xa hơn mức này trong một khung hình là bị đặt chỗ khác, không phải chạy.
const JUMP := 12.0
## Không xe nào nhanh hơn mức này, m/s; xe vừa bị nhích đi vài mét thì không được hiểu là đang bay.
const TOP_SPEED := 80.0
## Quanh chỗ mới dựng xong chừng này mét rồi mới cho chạy, phần xa hơn tải tiếp.
const SETTLE := 240.0
const GUARD := 45.0
const GUARD_SECONDS := 0.6
const GRID := 120.0
## Số phần đang tính cùng lúc, và số phần tính xong đang đợi gắn.
const MOST_WAITING := 24

## LEAVING: vẫn còn trong cảnh, sắp gỡ.
enum { IDLE, QUEUED, MAKING, READY, SHOWN, LEAVING }


class Piece:
	extends RefCounted
	var label := ""
	## Node sẽ chứa phần này.
	var parent: Node3D
	## Khung bao trên mặt bằng (x, z).
	var area := Rect2()
	## Thấy được từ bao xa ở mức Cao (0 là hết tầm nhìn), và loại ngưỡng của lod.gd.
	var end := 0.0
	var kind := Lod.FAR
	## Ô va chạm của mặt đường, xem `solid` ở đầu file.
	var solid := false
	## Thứ thấy được ở chân trời: có mặt ngay từ khung hình đầu.
	var early := false
	## Ở luồng chính, trước khi tính: lấy dữ liệu của lõi Rust. Không cần thì để trống.
	var fetch := Callable()
	## Ở luồng phụ: nhận điều `fetch` trả (hoặc null), trả danh sách bước [Callable(root: Node3D)] để luồng chính chạy.
	## Không được đụng node trong cây, không gọi `CarSmlRoads`, không sửa dữ liệu dùng chung, không đọc lại lưới hay ảnh từ máy chủ hình
	## ảnh (`surface_get_arrays`, `SurfaceTool.append_from`, `load`): các việc đó đợi luồng chính, mà luồng chính có thể đang đợi việc này.
	var make := Callable()

	var reach := 0.0
	var gap := INF
	var state := IDLE
	var task := -1
	var given: Variant
	var steps: Array = []
	var next := 0
	var root: Node3D

	func work() -> void:
		steps = make.call(given)


var pieces: Array[Piece] = []
## Đường đang được chỉ và lý trình của xe trên đó; main.gd cập nhật. Rỗng thì chỉ nhìn trước theo hướng chạy.
var route: RefCounted
var station := 0.0
## Giữ mọi phần, không giải phóng. Test dò cả mạng bật bằng `load_everything`.
var hold_all := false
## Số lần phải gắn mặt đường ngay trước mũi xe vì luồng phụ chưa kịp.
var late := 0
var shown := 0
var most_shown := 0
## Gọi sau khi biết xe đang ở đâu, mỗi khung hình: hàm(vị trí xe).
var followers: Array[Callable] = []

## Ô vuông GRID mét -> các phần có mặt đường chạm vào ô đó.
var _solids := {}
var _car: Node3D
var _last := Vector3.INF
var _focus: PackedVector2Array = []
var _scan := 0
var _queue: Array[Piece] = []
var _making: Array[Piece] = []
var _leaving: Array[Piece] = []
var _ready_list: Array[Piece] = []
var _most_making := clampi(OS.get_processor_count() / 2, 1, 6)
var _stats := {"attached": 0, "freed": 0, "steps": 0, "worst_step_ms": 0.0, "worst_step": "", "worst_frame_ms": 0.0, "over_2_ms": 0, "settles": 0, "last_settle_ms": 0.0}


func _init() -> void:
	name = "Stream"
	# Đang tạm dừng hay ở menu thì cảnh vẫn tải tiếp.
	process_mode = Node.PROCESS_MODE_ALWAYS


func add(list: Array) -> void:
	for p: Piece in list:
		_set_reach(p)
		pieces.append(p)
		if p.solid:
			for cell in _cells(p.area):
				_solids.get_or_add(cell, []).append(p)


## Xe để theo; gọi trước khung hình đầu.
func follow(car: Node3D) -> void:
	_car = car


## Không có bộ tải thì dựng hết ngay: tính song song rồi gắn lần lượt.
static func build_all(list: Array) -> void:
	for p: Piece in list:
		p.given = p.fetch.call() if p.fetch.is_valid() else null
	if list.is_empty():
		return
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: list[i].work(), list.size(), -1, true)
	while not WorkerThreadPool.is_group_task_completed(task):
		_let_others_work()
	WorkerThreadPool.wait_for_group_task_completion(task)
	for p: Piece in list:
		_open(p)
		for step: Callable in p.steps:
			step.call(p.root)
		_close(p)
		p.make = Callable()
		p.fetch = Callable()


## Đợi một việc ở luồng phụ mà vẫn chạy các lệnh nó, hay luồng đang đọc file, gửi cho máy chủ hình ảnh. Đợi trơ thì hai bên có thể đợi nhau mãi.
static func _wait(task: int) -> void:
	while not WorkerThreadPool.is_task_completed(task):
		_let_others_work()
	WorkerThreadPool.wait_for_task_completion(task)


static func _let_others_work() -> void:
	RenderingServer.force_sync()
	OS.delay_usec(100)


static func _open(p: Piece) -> void:
	p.root = Node3D.new()
	p.root.name = p.label
	p.parent.add_child(p.root)
	p.next = 0


static func _close(p: Piece) -> void:
	p.state = SHOWN
	p.steps = []
	p.given = null


## Đổi mức đồ họa: tầm tải đổi theo, phần đang có đổi ngưỡng tại chỗ.
func refresh() -> void:
	for p in pieces:
		_set_reach(p)
		if p.root:
			Lod.refresh(p.root)


func _set_reach(p: Piece) -> void:
	var view: float = Lod._level().view_distance
	p.reach = minf(p.end * Lod.scale(p.kind) if p.end > 0.0 else view, view) + MARGIN


func _process(delta: float) -> void:
	if _car == null:
		return
	var from := Time.get_ticks_usec()
	var at := _car.position
	if at.distance_to(_last) > JUMP:
		settle(at)
		from = Time.get_ticks_usec()
	var velocity := ((at - _last) / maxf(delta, 1e-4)).limit_length(TOP_SPEED)
	_last = at
	_look_ahead(at, velocity)
	_guard(at, velocity.length())
	for f in followers:
		f.call(at)
	_rescan()
	_collect()
	_start_tasks()
	_attach(from)
	_free_far(from)
	var spent := (Time.get_ticks_usec() - from) / 1000.0
	_stats.worst_frame_ms = maxf(_stats.worst_frame_ms, spent)
	_stats.over_2_ms += int(spent > 2.0)


## Những chỗ xe sắp tới: thẳng theo hướng chạy, và dọc đường GPS đang chỉ (qua cả nút giao, đường mới tính lại).
func _look_ahead(at: Vector3, velocity: Vector3) -> void:
	_focus = PackedVector2Array([Vector2(at.x, at.z)])
	var speed := velocity.length()
	if speed < 1.0:
		return
	for t: float in LEADS:
		var p := at + velocity * t
		_focus.append(Vector2(p.x, p.z))
		if route:
			p = route.at(minf(station + speed * t, route.length), 0.0)
			_focus.append(Vector2(p.x, p.z))


func _gap(area: Rect2) -> float:
	var best := INF
	var middle := area.get_center()
	var half := area.size / 2
	for f in _focus:
		var d := (f - middle).abs() - half
		best = minf(best, Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length_squared())
	return sqrt(best)


func _guard(at: Vector3, speed: float) -> void:
	var here := Vector2(at.x, at.z)
	var near := GUARD + speed * GUARD_SECONDS
	for cell in _cells(Rect2(here, Vector2.ZERO).grow(near)):
		for p: Piece in _solids.get(cell, []):
			if p.state < SHOWN and p.area.grow(near).has_point(here):
				late += 1
				_now(p)


static func _cells(area: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in range(floori(area.position.x / GRID), floori(area.end.x / GRID) + 1):
		for z in range(floori(area.position.y / GRID), floori(area.end.y / GRID) + 1):
			out.append(Vector2i(x, z))
	return out


## Làm trọn một phần ngay ở luồng chính.
func _now(p: Piece) -> void:
	if p.state == MAKING:
		_wait(p.task)
		_making.erase(p)
	elif p.state in [IDLE, QUEUED]:
		_queue.erase(p)
		_fetch(p)
		p.work()
	elif p.state == READY:
		_ready_list.erase(p)
	if p.root == null:
		_open(p)
	while p.next < p.steps.size():
		_step(p)
	_finish(p)


func _fetch(p: Piece) -> void:
	p.given = p.fetch.call() if p.fetch.is_valid() else null


func _step(p: Piece) -> void:
	var from := Time.get_ticks_usec()
	p.steps[p.next].call(p.root)
	p.next += 1
	_stats.steps += 1
	var ms := (Time.get_ticks_usec() - from) / 1000.0
	if ms > _stats.worst_step_ms:
		_stats.worst_step_ms = ms
		_stats.worst_step = "%s bước %d" % [p.label, p.next]


func _finish(p: Piece) -> void:
	_close(p)
	shown += 1
	most_shown = maxi(most_shown, shown)
	_stats.attached += 1


func _drop(p: Piece) -> void:
	if p.state in [SHOWN, LEAVING]:
		shown -= 1
		_stats.freed += 1
	if p.root:
		# Gỡ ngay chứ không để cuối khung hình, để tính vào thời gian của bộ tải.
		p.root.free()
		p.root = null
	p.steps = []
	p.given = null
	p.state = IDLE


func _rescan() -> void:
	var i := _scan
	_scan = (_scan + 1) % SCAN_FRAMES
	while i < pieces.size():
		var p := pieces[i]
		i += SCAN_FRAMES
		p.gap = _gap(p.area)
		if p.gap < p.reach or hold_all:
			if p.state == IDLE:
				p.state = QUEUED
				_queue.append(p)
		elif p.gap > p.reach + KEEP:
			if p.state == QUEUED:
				_queue.erase(p)
				p.state = IDLE
			elif p.state == READY:
				_ready_list.erase(p)
				_drop(p)
			elif p.state == SHOWN:
				p.state = LEAVING
				_leaving.append(p)


## Nhận các phần luồng phụ đã tính xong.
func _collect() -> void:
	for i in range(_making.size() - 1, -1, -1):
		var p := _making[i]
		if WorkerThreadPool.is_task_completed(p.task):
			WorkerThreadPool.wait_for_task_completion(p.task)
			_making.remove_at(i)
			p.state = READY
			_ready_list.append(p)


func _start_tasks() -> void:
	# Mặt đường chỉ chép tam giác, chưa tới 0,2 ms: làm luôn ở đây, khỏi đợi luồng phụ đang bận dựng nhà.
	for i in range(_queue.size() - 1, -1, -1):
		var p := _queue[i]
		if p.solid:
			_queue.remove_at(i)
			_fetch(p)
			p.work()
			p.state = READY
			_ready_list.append(p)
			break
	while _making.size() < _most_making and not _queue.is_empty() and _ready_list.size() < MOST_WAITING:
		var p := _take_nearest(_queue)
		_fetch(p)
		_send(p, false)
		if p.fetch.is_valid():
			# Lấy dữ liệu của lõi cũng ở luồng chính, nên mỗi khung hình một lần.
			return


func _send(p: Piece, urgent: bool) -> void:
	p.state = MAKING
	p.task = WorkerThreadPool.add_task(p.work, urgent)
	_making.append(p)


## Mặt đường trước, biển và đèn kế đó, rồi thứ đang gần nhất so với tầm của nó.
func _take_nearest(list: Array[Piece]) -> Piece:
	var best := 0
	var least := INF
	for i in list.size():
		var p := list[i]
		var rank := p.gap / p.reach - (10.0 if p.solid else (1.0 if p.kind == Lod.FIXED else 0.0))
		if rank < least:
			least = rank
			best = i
	var out := list[best]
	list.remove_at(best)
	return out


func _attach(from: int) -> void:
	while not _ready_list.is_empty() and Time.get_ticks_usec() - from < BUDGET_USEC:
		var p := _take_nearest(_ready_list)
		if p.root == null:
			_open(p)
		while p.next < p.steps.size():
			if Time.get_ticks_usec() - from >= BUDGET_USEC:
				_ready_list.append(p)
				return
			_step(p)
		_finish(p)


## Gỡ những phần đã xa, trong phần thời gian còn lại của khung hình; mỗi khung hình ít nhất một phần để không dồn lại.
func _free_far(from: int) -> void:
	while not _leaving.is_empty():
		var p: Piece = _leaving.pop_back()
		if p.gap > p.reach + KEEP and not hold_all:
			_drop(p)
		else:
			p.state = SHOWN
		if Time.get_ticks_usec() - from > BUDGET_USEC:
			return


## Cho luồng phụ bắt đầu tính các phần quanh `at` mà chưa đợi; luồng chính làm việc khác rồi gọi `settle`.
func start_around(at: Vector3, radius := SETTLE) -> Array[Piece]:
	_last = at
	_focus = PackedVector2Array([Vector2(at.x, at.z)])
	var wanted: Array[Piece] = []
	for p in pieces:
		p.gap = _gap(p.area)
		if hold_all or p.gap < (p.reach if p.early else minf(p.reach, radius)):
			wanted.append(p)
			if p.state in [IDLE, QUEUED]:
				_queue.erase(p)
				_fetch(p)
				_send(p, true)
	return wanted


## Dựng xong mọi thứ quanh `at` trong tầm `radius`, đợi tới khi có đủ.
func settle(at: Vector3, radius := SETTLE) -> void:
	var from := Time.get_ticks_usec()
	var wanted := start_around(at, radius)
	for p in wanted:
		if p.state < SHOWN:
			_now(p)
	for f in followers:
		f.call(at)
	_stats.settles += 1
	_stats.last_settle_ms = (Time.get_ticks_usec() - from) / 1000.0


## Dựng cả mạng và giữ luôn, cho test dò khắp nơi.
func load_everything() -> void:
	hold_all = true
	settle(_last if _last != Vector3.INF else Vector3.ZERO)


## Không còn gì đang đợi: mọi phần trong tầm đã có mặt.
func is_idle() -> bool:
	return _queue.is_empty() and _making.is_empty() and _ready_list.is_empty() and _leaving.is_empty()


func report() -> Dictionary:
	var out := _stats.duplicate()
	out.merge({"pieces": pieces.size(), "shown": shown, "most_shown": most_shown, "late": late})
	return out


## Rời cảnh giữa lúc luồng phụ đang tính: đợi các việc đã bắt đầu (mỗi việc vài chục ms), rồi mới cho xóa dữ liệu chúng đang đọc.
func _exit_tree() -> void:
	for p in _making:
		_wait(p.task)
		p.steps = []
		p.state = IDLE
	_making.clear()
	_queue.clear()
	_ready_list.clear()
	_leaving.clear()
	# Phần nào cũng giữ hàm của chủ nó, và chủ nó giữ phần: cắt vòng để không rò.
	for p in pieces:
		p.make = Callable()
		p.fetch = Callable()
		p.steps = []
	pieces.clear()
	_solids.clear()
	followers.clear()
	_car = null
