extends RefCounted
## Nhận ra trục hay nút của một việc từ động tác của người chơi: xoay hết trái rồi hết phải, đạp hết rồi nhả, gạt cần vào một số.
## Chỉ tính, không lưu: bỏ dở thì không để lại gì. ui/wheel_menu.gd đưa sự kiện vào bằng `feed`, gọi `tick`, và lấy `found` khi xong.

const Profiles := preload("res://input/wheel_profiles.gd")

## Bàn đạp đã về đầu nghỉ khi quay lại được chừng này phần hành trình, rồi đứng yên từng này giây.
const BACK := 0.6
const STILL := 0.4
const WOBBLE := 0.02

## "steer", tên bàn đạp, hoặc "gear_" và tên số.
var role := ""
## Vô lăng: 0 là đang xoay trái, 1 là đang xoay phải.
var stage := 0
## Kết quả; rỗng là chưa xong. Trục: xem `give` của wheel_profiles.gd; số: {button}.
var found := {}
var device := -1

## [thiết bị, trục] -> {start, low, high, last, still}
var _tracks := {}
## Trục đã chọn ở bước xoay trái.
var _turning := []
var _left := 0.0


func _init(what: String) -> void:
	role = what
	for d: int in Profiles.connected():
		for axis in JOY_AXIS_MAX:
			var v := Profiles.raw(d, axis)
			if not is_nan(v):
				_follow([d, axis], v)


func feed(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed and role.begins_with("gear_"):
		device = event.device
		found = {"button": event.button_index}
	elif event is InputEventJoypadMotion:
		# Trục chưa báo lần nào thì lần báo đầu là điểm bắt đầu, không phải số 0 mà Godot trả trước đó.
		_follow([event.device, event.axis], event.axis_value)


## Bấm "Tiếp" được chưa: vô lăng đã xoay đủ xa ở bước này.
func ready() -> bool:
	return not is_nan(_far())


## Vô lăng: xong bước đang làm.
func next() -> void:
	var at := _far()
	if role != "steer" or is_nan(at):
		return
	if stage == 0:
		_turning = _widest()
		_left = at
		stage = 1
		# Người chơi có thể còn đang giữ ở hết trái: bước sau chỉ xét số xa phía trái nhất tính từ đây.
		var t: Dictionary = _tracks[_turning]
		t.low = t.last
		t.high = t.last
	else:
		device = _turning[0]
		found = {"axis": _turning[1], "left": _left, "right": at}


func tick(delta: float) -> void:
	for t: Dictionary in _tracks.values():
		t.still += delta
	if role not in Profiles.PEDALS or not found.is_empty():
		return
	var best := Profiles.LEAST_TRAVEL
	for id: Array in _tracks:
		var t: Dictionary = _tracks[id]
		var travel: float = t.high - t.low
		# Đầu xa chỗ đang đứng là chỗ đạp hết. Lúc bắt đầu cũng phải ở xa nó, không thì chân còn đang giữ bàn đạp.
		var full: float = t.high if t.high - t.last > t.last - t.low else t.low
		var steering: Dictionary = Profiles.entry_of(id[0]).get("steer", {})
		if travel < best or t.still < STILL or absf(full - t.last) < BACK * travel or absf(full - t.start) < BACK * travel or steering.get("axis", -1) == id[1]:
			continue
		best = travel
		device = id[0]
		found = {"axis": id[1], "rest": t.last, "full": full}


## Bàn đạp khác đang dùng đúng trục và chiều này, rỗng là không. Ga và phanh chung trục thì khác chiều nên không vướng.
func clash() -> String:
	for other: String in Profiles.PEDALS:
		var p: Dictionary = Profiles.entry_of(device).get(other, {})
		if other != role and not p.is_empty() and p.axis == found.get("axis", -1) and (p.full - p.rest) * (found.full - found.rest) > 0.0:
			return other
	return ""


func _follow(id: Array, v: float) -> void:
	if not _tracks.has(id):
		_tracks[id] = {"start": v, "low": v, "high": v, "last": v, "still": 0.0}
	var t: Dictionary = _tracks[id]
	t.low = minf(t.low, v)
	t.high = maxf(t.high, v)
	if absf(v - t.last) > WOBBLE:
		t.still = 0.0
	t.last = v


func _widest() -> Array:
	var best := Profiles.LEAST_TRAVEL
	var at := []
	for id: Array in _tracks:
		var t: Dictionary = _tracks[id]
		var gone := maxf(t.high - t.start, t.start - t.low)
		if gone >= best:
			best = gone
			at = id
	return at


## Số đọc ở đầu xa của bước đang làm, NAN là chưa đủ xa.
func _far() -> float:
	if role != "steer":
		return NAN
	if stage == 0:
		var id := _widest()
		if id.is_empty():
			return NAN
		var t: Dictionary = _tracks[id]
		return t.high if t.high - t.start > t.start - t.low else t.low
	var turning: Dictionary = _tracks[_turning]
	var right: float = turning.high if turning.high - _left > _left - turning.low else turning.low
	# Phải qua hẳn bên kia chỗ bắt đầu, không thì mới chỉ trả lái về giữa.
	var across: bool = (right - turning.start) * (_left - turning.start) < 0.0 and absf(right - turning.start) > Profiles.LEAST_TRAVEL
	return right if across else NAN
