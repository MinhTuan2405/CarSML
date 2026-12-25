extends RefCounted
## Cân chỉnh của vô lăng, bàn đạp rời, cần số rời (V06-04): thiết bị nào giữ việc gì, trục nào, chiều nào. Lưu ở `user://wheels.json`.
## Mỗi thiết bị một mục, khóa là GUID và tên. Hai thiết bị giống hệt nhau thì cái cắm sau có thêm "#2", theo thứ tự số của Godot.
##
## Một mục: {name, guid,
##   steer: {axis, left, right, range, dead, sensitivity}          left, right là số đọc khi xoay hết; range, dead tính bằng độ
##   throttle, brake, clutch: {axis, rest, full, dead_start, dead_end, curve}    rest là lúc nhả, full là lúc đạp hết
##   gears: {"R": nút, "1": nút, ...}}
## Trục đảo, trục nghỉ ở -1, ga và phanh chung một trục đều nằm sẵn trong left/right và rest/full, chỗ khác không phải xét riêng.
##
## Mọi thứ là static vì menu cần đọc khi cảnh lái chưa có. Mở game thì `start`; cắm, rút thì `refresh` (input/wheel.gd gọi).

const Bindings := preload("res://input/bindings.gd")
const Texts := preload("res://ui/texts.gd")

const FILE := "user://wheels.json"
const PEDALS := ["throttle", "brake", "clutch"]
const GEARS := ["R", "1", "2", "3", "4", "5", "6"]
## Phần người chơi chỉnh bằng thanh trượt: [nhỏ nhất, lớn nhất, mặc định]. Khoảng và mặc định đều là `[ước]`; 900 độ là cỡ hay gặp.
const TUNING := {
	"steer": {"range": [180.0, 1440.0, 900.0], "dead": [0.0, 20.0, 0.0], "sensitivity": [0.5, 4.0, 1.0]},
	"pedal": {"dead_start": [0.0, 0.4, 0.04], "dead_end": [0.0, 0.4, 0.04], "curve": [0.5, 3.0, 1.0]},
}
## Hai đầu của một trục phải cách nhau ít nhất chừng này thì mới dùng được.
const LEAST_TRAVEL := 0.3
const MOST_DEVICES := 32

## Thiết bị đang cắm -> khóa của nó.
static var active := {}
## Thiết bị giả cho test: số -> [tên, GUID]. Godot không cho tạo tay cầm giả nên tên và GUID phải lấy ở đây.
static var fake := {}

static var _saved := {}
## Trục đã báo ít nhất một lần. Trước đó Godot trả đúng 0, mà với bàn đạp nghỉ ở -1 thì 0 là đang đạp nửa chừng.
static var _seen := {}


## Mở game: đọc file. `--reset-settings` thì bỏ hết.
static func start(args: PackedStringArray) -> void:
	if args.has("--reset-settings"):
		_saved = {}
		save()
	else:
		load_file()
	refresh()


static func load_file() -> void:
	_saved = {}
	var read := Settings._read(FILE)
	if read.is_empty():
		read = Settings._read(FILE + ".tmp")
	for key: String in read:
		var entry := _checked(read[key])
		if not entry.is_empty() and _saved.size() < MOST_DEVICES:
			_saved[key] = entry


static func save() -> void:
	# Câu nhắc gọi bàn đạp thay cho phím khi có bàn đạp, nên chỗ đang hiện tên phím phải viết lại.
	Bindings.revision += 1
	Settings.write_values(FILE, _saved)


# --- Thiết bị

static func connected() -> Array:
	var all: Array = Array(Input.get_connected_joypads()) + fake.keys()
	all.sort()
	return all


static func refresh() -> void:
	Bindings.revision += 1
	var now := connected()
	for device: int in active.keys():
		if device not in now:
			active.erase(device)
			for id: Array in _seen.keys():
				if id[0] == device:
					_seen.erase(id)
	for device: int in now:
		if active.has(device):
			continue
		var same := "%s|%s" % [guid_of(device), name_of(device)]
		var key := same
		var count := 1
		while key in active.values():
			count += 1
			key = "%s#%d" % [same, count]
		active[device] = key


static func name_of(device: int) -> String:
	return fake[device][0] if fake.has(device) else Input.get_joy_name(device)


static func guid_of(device: int) -> String:
	return fake[device][1] if fake.has(device) else Input.get_joy_guid(device)


## Tên để hiện; hai thiết bị đang cắm trùng tên thì thêm số thứ tự.
static func title_of(device: int) -> String:
	var name_ := name_of(device)
	if name_ == "":
		return Texts.t("wheel_unnamed") % (device + 1)
	var same := connected().filter(func(d: int) -> bool: return name_of(d) == name_)
	return name_ if same.size() < 2 else "%s (%d)" % [name_, same.find(device) + 1]


## Mục đã lưu của thiết bị đang cắm, rỗng là chưa cân chỉnh.
static func entry_of(device: int) -> Dictionary:
	return _saved.get(active.get(device, ""), {})


## Thiết bị đã cân chỉnh thì không còn là tay cầm: trục của nó không lái, không đi trong menu. Nút của nó vẫn gán được như nút tay cầm.
static func owns(device: int) -> bool:
	return not entry_of(device).is_empty()


## Nút này là một số của cần chữ H.
static func is_gear(device: int, button: int) -> bool:
	return button in entry_of(device).get("gears", {}).values()


## Thiết bị đang cắm giữ việc này, -1 là chưa có. Việc của cần chữ H viết là "gears".
static func holder(role: String) -> int:
	for device: int in connected():
		if entry_of(device).has(role):
			return device
	return -1


static func note(event: InputEvent) -> void:
	if event is InputEventJoypadMotion:
		_seen[[event.device, event.axis]] = true


## Số đọc của trục, NAN khi thiết bị chưa báo lần nào.
static func raw(device: int, axis: int) -> float:
	var v := Input.get_joy_axis(device, axis)
	return NAN if v == 0.0 and not _seen.has([device, axis]) else v


# --- Giá trị để lái

## Góc vô lăng, độ, dương là phải, đã qua vùng chết và độ nhạy. NAN là không có vô lăng.
static func angle() -> float:
	var device := holder("steer")
	if device < 0:
		return NAN
	var s: Dictionary = entry_of(device).steer
	var v := raw(device, s.axis)
	return 0.0 if is_nan(v) else angle_from(s, v)


static func angle_from(s: Dictionary, v: float) -> float:
	var half: float = s.range / 2.0
	var turned := clampf(remap(v, s.left, s.right, -half, half), -half, half)
	return signf(turned) * maxf(absf(turned) - s.dead, 0.0) * half / (half - s.dead) * s.sensitivity


## Bàn đạp, 0 là nhả, 1 là đạp hết.
static func pedal(role: String) -> float:
	var most := 0.0
	for device: int in connected():
		var p: Dictionary = entry_of(device).get(role, {})
		if not p.is_empty():
			var v := raw(device, p.axis)
			most = maxf(most, 0.0 if is_nan(v) else pedal_from(p, v))
	return most


static func pedal_from(p: Dictionary, v: float) -> float:
	var down := inverse_lerp(p.rest, p.full, v)
	return pow(clampf((down - p.dead_start) / (1.0 - p.dead_start - p.dead_end), 0.0, 1.0), p.curve)


## Cần chữ H đang ở số nào; "N" là không ở số nào; rỗng là không có cần.
static func lever() -> String:
	var device := holder("gears")
	if device < 0:
		return ""
	var gears: Dictionary = entry_of(device).gears
	for gear: String in gears:
		if Input.is_joy_button_pressed(device, gears[gear]):
			return gear
	return "N"


# --- Sửa, lưu ngay

## Giao việc cho một thiết bị. Thiết bị khác đang cắm mà giữ việc đó thì thôi giữ. `found` là {axis, left, right} hay {axis, rest, full}.
static func give(device: int, role: String, found: Dictionary) -> void:
	var before := {}
	var at := holder(role)
	if at >= 0:
		before = entry_of(at)[role]
	_drop(role)
	var set_ := {}
	var rules: Dictionary = TUNING["steer" if role == "steer" else "pedal"]
	for key: String in rules:
		set_[key] = before.get(key, rules[key][2])
	set_.merge(found, true)
	_entry(device)[role] = set_
	save()


static func give_gear(device: int, gear: String, button: int) -> void:
	for other: int in connected():
		var gears: Dictionary = entry_of(other).get("gears", {})
		# Một cần số là một thiết bị; giao số cho thiết bị khác thì cần cũ thôi giữ.
		for g: String in gears.keys():
			if other != device or g == gear or gears[g] == button:
				gears.erase(g)
		_tidy(other)
	var entry := _entry(device)
	if not entry.has("gears"):
		entry.gears = {}
	entry.gears[gear] = button
	save()


## Bỏ một việc ("steer", "gears"...) khỏi mọi thiết bị đang cắm.
static func clear(role: String) -> void:
	_drop(role)
	save()


static func clear_all() -> void:
	for device: int in connected():
		_saved.erase(active.get(device, ""))
	save()


static func tune(role: String, key: String, to: float) -> void:
	for device: int in connected():
		var entry := entry_of(device)
		if entry.has(role):
			entry[role][key] = to
	save()


static func _entry(device: int) -> Dictionary:
	refresh()
	var key: String = active[device]
	if not _saved.has(key):
		_saved[key] = {"name": name_of(device), "guid": guid_of(device)}
	return _saved[key]


static func _drop(role: String) -> void:
	for device: int in connected():
		entry_of(device).erase(role)
		_tidy(device)


## Thiết bị không còn việc gì thì bỏ cả mục, để nó lại là tay cầm.
static func _tidy(device: int) -> void:
	var entry := entry_of(device)
	if entry.has("gears") and entry.gears.is_empty():
		entry.erase("gears")
	if not entry.is_empty() and not (["steer", "gears"] + PEDALS).any(func(r: String) -> bool: return entry.has(r)):
		_saved.erase(active[device])


# --- Kiểm file

## Mục dùng được; việc nào sai thì bỏ việc đó, không còn việc nào thì trả rỗng.
static func _checked(line: Variant) -> Dictionary:
	if not line is Dictionary:
		return {}
	var out := {}
	for role: String in ["steer"] + PEDALS:
		var ends := ["left", "right"] if role == "steer" else ["rest", "full"]
		var part: Variant = line.get(role)
		if not part is Dictionary or not _whole(part.get("axis"), JOY_AXIS_MAX) or not ends.all(func(e: String) -> bool: return _within(part.get(e), -1.0, 1.0)):
			continue
		if absf(part[ends[0]] - part[ends[1]]) < LEAST_TRAVEL:
			continue
		var good := {"axis": int(part.axis), ends[0]: float(part[ends[0]]), ends[1]: float(part[ends[1]])}
		var rules: Dictionary = TUNING["steer" if role == "steer" else "pedal"]
		for key: String in rules:
			good[key] = float(part[key]) if _within(part.get(key), rules[key][0], rules[key][1]) else rules[key][2]
		out[role] = good
	var gears := {}
	if line.get("gears") is Dictionary:
		for gear: String in GEARS:
			var button: Variant = line.gears.get(gear)
			if _whole(button, JOY_BUTTON_MAX) and int(button) not in gears.values():
				gears[gear] = int(button)
	if not gears.is_empty():
		out.gears = gears
	if not out.is_empty():
		out.name = str(line.get("name", ""))
		out.guid = str(line.get("guid", ""))
	return out


static func _within(v: Variant, low: float, high: float) -> bool:
	return (v is float or v is int) and is_finite(v) and v >= low and v <= high


static func _whole(v: Variant, below: int) -> bool:
	return _within(v, 0, below - 1) and v == floorf(v)
