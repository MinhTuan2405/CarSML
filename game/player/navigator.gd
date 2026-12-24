extends RefCounted
## Chỉ đường cho chuyến đang chạy: giữ đường đang đi (`path`), theo dõi xe, và tìm đường lại khi xe đi khác. Phép tính nằm ở lõi
## (crates/core/src/road/guidance.rs) và chạy ở luồng phụ. main.gd gọi `update` mỗi khung hình; màn hình GPS, HUD đọc `state`, `reading`.

const RoadPath := preload("res://world/road_path.gd")

enum State {
	ON_ROUTE,
	## Đang tìm đường mới.
	SEARCHING,
	## Từ đây đi đúng luật thì không tới được đích. Cứ `RETRY` giây lại thử.
	NO_WAY,
	## Ngoài mọi mặt đường.
	OFF_ROAD,
	ARRIVED,
}

## Hỏi lõi 10 lần mỗi giây là đủ: ở 100 km/h xe đi chưa tới 3 m giữa hai lần.
const PERIOD := 0.1
const RETRY := 2.0
## Báo "đang tìm đường lại" ít nhất chừng này giây, vì tìm chỉ mất vài mili giây.
const MESSAGE_SECONDS := 1.5
## Lý trình của lõi và của main.gd lệch nhau hơn mức này (m) là xe vừa sang chỗ khác của tuyến.
const JUMP := 20.0

var path: RoadPath
## Các đoạn của `path`; rỗng khi đi đúng tuyến trong file.
var segments := PackedStringArray()
var state := State.ON_ROUTE
## Kết quả mới nhất của `CarSmlRoads.guide_track`.
var reading := {}
## Lý trình trên `path`, đọc khi `update` trả true.
var station := 0.0
## Số lần đã đổi sang đường mới, thời gian tìm (ms, luồng phụ) và thời gian luồng chính bận để đổi (µs) ở lần cuối.
var reroutes := 0
var last_ms := 0.0
var last_usec := 0

var _file_path: RoadPath
var _home := PackedStringArray()
var _searching := false
var _wait := 0.0
var _retry := 0.0
var _message := 0.0


## `file_path` là tuyến trong file dữ liệu.
func _init(file_path: RoadPath) -> void:
	_file_path = file_path
	path = file_path


## Bắt đầu chuyến qua các đoạn này, rỗng là đúng tuyến trong file. Trả nội dung lỗi; lỗi thì giữ đường cũ.
func choose(ways: PackedStringArray) -> String:
	if ways == _file_path.segments:
		ways = PackedStringArray()
	var found: Dictionary = path.net.call("guide_start", _file_path.data.id, ways)
	if found.error != "":
		return found.error
	# Đường tính lại giữa chuyến không bắt đầu ở điểm đầu, nên về điểm đầu thì đi tuyến trong file.
	_home = ways if not ways.is_empty() and ways[0] == _file_path.segments[0] else PackedStringArray()
	_use(_file_path if ways.is_empty() else _file_path.detour(found), ways)
	return ""


## Về đường lúc bắt đầu chuyến, khi xe được đưa về điểm đầu.
func go_home() -> void:
	choose(_home)


func on_route() -> bool:
	return state == State.ON_ROUTE or state == State.ARRIVED


## Vừa đổi đường hoặc đang tìm.
func is_recalculating() -> bool:
	return state == State.SEARCHING or (state == State.ON_ROUTE and _message > 0.0)


## Đã tới đích: thôi tìm đường lại, kể cả khi người chơi lái tiếp.
func arrive() -> void:
	state = State.ARRIVED
	_searching = false


## Xe không còn theo tuyến và đang ở đầu cụt của mạng.
func at_map_edge() -> bool:
	return state != State.ON_ROUTE and reading.get("at_edge", false)


## Lệch tuyến thì lý trình không còn nghĩa: -1 để lúc mở lại dò theo vị trí.
func station_to_save(at: float) -> float:
	return at if on_route() else -1.0


## `at` là lý trình main.gd đang theo. Trả true khi `path` hoặc chỗ trên `path` vừa đổi: lấy lại `path` và `station`.
func update(car: Node3D, at: float, delta: float) -> bool:
	_message -= delta
	_retry -= delta
	if state == State.ARRIVED:
		# Còn hỏi để biết khi nào sắp hết mạng đường.
		_wait -= delta
		if _wait <= 0.0:
			_wait = PERIOD
			_ask(car, -1.0)
		return false
	if _searching:
		return _take_new_path()
	_wait -= delta
	if _wait > 0.0:
		return false
	_wait = PERIOD
	_ask(car, at if on_route() else -1.0)
	match reading.status:
		"on_route", "arrived":
			var back := not on_route()
			state = State.ON_ROUTE
			station = reading.station
			return back or absf(station - at) > JUMP
		"off_road":
			state = State.OFF_ROAD
		"off_route":
			if state != State.NO_WAY:
				state = State.SEARCHING
				_message = MESSAGE_SECONDS
			elif _retry > 0.0:
				return false
			_searching = true
			path.net.call("reroute", car.position, -car.rotation.y)
	return false


func _ask(car: Node3D, at: float) -> void:
	reading = path.net.call("guide_track", car.position, -car.rotation.y, at)


func _take_new_path() -> bool:
	var from := Time.get_ticks_usec()
	var found: Dictionary = path.net.call("rerouted")
	if found.is_empty():
		return false
	_searching = false
	_wait = 0.0
	last_ms = found.ms
	if found.error != "":
		state = State.NO_WAY if found.error == "no_way" else State.OFF_ROAD
		_retry = RETRY
		return false
	var message := _message
	_use(_file_path.detour(found), found.segments)
	_message = message
	reroutes += 1
	last_usec = Time.get_ticks_usec() - from
	return true


func _use(to: RoadPath, ways: PackedStringArray) -> void:
	path = to
	segments = ways
	station = to.start
	state = State.ON_ROUTE
	_searching = false
	_wait = 0.0
	_message = 0.0
	reading = to.net.call("guide_track", to.at(to.start, 0.0), to.heading(to.start), to.start)
