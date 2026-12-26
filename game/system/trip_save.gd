extends Node
## Chuyến đang chạy: tự lưu định kỳ, lưu khi rời cảnh lái, và nạp lại lúc bấm "Tiếp tục chuyến đi". ui/shell.gd tạo node này và báo
## khi nào bắt đầu, rời, tiếp tục. Đóng cửa sổ thì node tự lưu. Định dạng, bản dự phòng, xử lý file hỏng nằm ở lớp Rust `CarSmlTrip`.
##
## Chỉ lưu khi xe đã đi được một đoạn, để chuyến vừa mở đã thoát không hiện thành chuyến dở.

enum State { IDLE, DRIVING, ARRIVED }

const GearboxSetup := preload("res://player/gearbox_setup.gd")
const Texts := preload("res://ui/texts.gd")
const PlayerFile := preload("res://system/player_file.gd")
const FOLDER := "user://saves"
const PERIOD := 30.0
const MIN_DISTANCE := 5.0
const STANDING_KMH := 0.1

var state := State.IDLE
## Quãng đường của chuyến, m. Đồng hồ của xe về 0 khi đổi hộp số giữa chuyến, số này thì không.
var distance := 0.0
## Chuyến đang lưu, xem `CarSmlTrip.look`; rỗng là không có.
var saved := {}
## Có file lưu nhưng không file nào dùng được.
var broken := false
## Thời gian luồng chính bận cho lần lưu gần nhất, micro giây, và số lần đã lưu.
var last_usec := 0
var saves := 0

var _core: Object
var _world: Node3D
var _odometer := 0.0
var _wait := PERIOD
var _warned := false


func _init(folder := FOLDER) -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if ClassDB.class_exists("CarSmlTrip"):
		_core = ClassDB.instantiate("CarSmlTrip")
		_core.call("open", ProjectSettings.globalize_path(folder))


## `world` là cảnh chơi (main.gd) đã dựng xong. Đọc luôn chuyến đang lưu; `read` tắt khi đã đọc bằng `peek`: chuyến đó có
## thể ở mạng khác cảnh này, đọc theo cảnh thì nó bị coi là hỏng.
func setup(world: Node3D, read := true) -> void:
	_world = world
	world.arrived.connect(_on_arrived)
	world.restarted.connect(_on_restarted)
	if read:
		look()


## Trước khi mở cảnh: đọc chuyến đang lưu ở bất kỳ mạng nào vào `saved`, để mở đúng mạng và tuyến của nó.
func peek() -> void:
	_take(_core.call("look", "", ""))


## Đọc lại chuyến đang lưu vào `saved` và `broken`.
func look() -> void:
	_take(_core.call("look", _world.road, _world.path.data.id))


func _take(seen: Dictionary) -> void:
	saved = seen
	for problem: String in saved.problems:
		print("[TRIP] Bỏ qua ", problem)
	broken = not saved.has("route") and not saved.problems.is_empty()
	if saved.has("route") and not saved.problems.is_empty():
		PlayerFile.note("trip.json", true)
	elif broken:
		# Menu có câu riêng cho trường hợp mất cả hai bản.
		PlayerFile.damaged.erase("trip.json")
	if not saved.has("route"):
		saved = {}


## Bắt đầu một chuyến mới ở điểm đầu; chuyến đang lưu bị bỏ.
func begin() -> void:
	_forget()
	distance = 0.0
	_drive()


## Đặt xe về đúng chuyến đang lưu. False: không đặt được, file đã cất đi và `broken` bật.
func resume() -> bool:
	var car: Node3D = _world.car
	var error := _use_vehicle(saved.vehicle)
	if error == "":
		# Lõi chỉ đặt lại xe khi dưới bánh có mặt đường, nên dựng cảnh quanh chỗ lưu trước.
		_world.stream.settle(saved.position)
		error = car.restore_trip(_core)
	if error != "":
		print("[TRIP] Không tiếp tục được: ", error)
		_core.call("reject")
		saved = {}
		broken = true
		return false
	_use_density(saved.density)
	# Đồng hồ đèn trước: `resume_at` xếp lại xe trên đường theo đèn lúc đó.
	_world.signals.time = saved.signal_seconds
	_world.resume_at(saved.seconds, saved.station, saved.segments)
	# Dòng xe đúng như lúc lưu, kể cả tình huống đang dở. Không được thì các xe vừa rải quanh xe người chơi là đủ.
	var other: String = _world.traffic.resume(_core)
	if other != "":
		print("[TRIP] Rải lại dòng xe: ", other)
	distance = saved.distance_m
	_drive()
	return true


## Rời cảnh lái: lưu rồi thôi theo dõi, để việc đưa xe về điểm đầu làm nền menu không bị coi là chuyến mới.
func leave() -> void:
	save()
	state = State.IDLE
	look()


## Lưu ngay. `wait`: ghi xong mới về; tắt thì ghi ở luồng khác.
func save(wait := true) -> void:
	if state != State.DRIVING:
		return
	_count()
	if distance < MIN_DISTANCE:
		return
	var start := Time.get_ticks_usec()
	var about := {
		"road": _world.road, "route": _world.path.data.name, "route_id": _world.path.data.id, "station": _world.navigator.station_to_save(_world.place.x),
		"segments": _world.navigator.segments,
		"vehicle": _world.car.vehicle, "seconds": _world.seconds, "distance_m": distance,
		"signal_seconds": _world.signals.time, "density": _world.traffic.level,
		"traffic": _world.traffic.core,
	}
	var error: String = _world.car.save_trip(_core, about, wait)
	last_usec = Time.get_ticks_usec() - start
	saves += 1
	_wait = PERIOD
	if error == "":
		_warned = false
	elif not _warned:
		# Đĩa đầy hay mất quyền ghi: nói một lần rồi cứ thử lại.
		_warned = true
		push_warning("Không lưu được chuyến đi: " + error)
		_world.hint.show_hint(Texts.t("trip_not_saved"))


func _process(delta: float) -> void:
	if state != State.DRIVING:
		return
	_count()
	_wait -= delta
	if _wait <= 0.0 and absf(_world.car.state.speed_kmh) > STANDING_KMH:
		save(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save()


func _drive() -> void:
	saved = {}
	broken = false
	_odometer = _world.car.state.distance_m
	_wait = PERIOD
	state = State.DRIVING


func _count() -> void:
	var now: float = _world.car.state.distance_m
	distance += maxf(now - _odometer, 0.0)
	_odometer = now


func _forget() -> void:
	var error: String = _core.call("forget")
	if error != "":
		push_warning("Không xóa được chuyến đã lưu: " + error)


## Tới đích là chuyến đã xong.
func _on_arrived() -> void:
	if state == State.DRIVING:
		state = State.ARRIVED
		_forget()


## Người chơi về điểm đầu giữa chuyến, hoặc chạy lại sau khi tới đích.
func _on_restarted() -> void:
	if state != State.IDLE:
		begin()


## Về mức mật độ của chuyến, và cho Cài đặt theo như với hộp số. File cũ không ghi, hoặc mức không còn: giữ mức đang chọn.
func _use_density(level: String) -> void:
	if level in Settings.SCHEMA.density.options:
		Settings.set_value("density", level)
		_world.traffic.set_level(level)


## Đổi sang xe của chuyến, và cho Cài đặt theo để hai bên không nói khác nhau.
func _use_vehicle(vehicle: String) -> String:
	var gearbox: Variant = GearboxSetup.VEHICLES.find_key(vehicle)
	if gearbox == null:
		return "không có hộp số nào dùng '%s'" % vehicle
	Settings.set_value("gearbox", gearbox)
	return _world.car.use_vehicle(vehicle)
