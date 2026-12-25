extends RefCounted
## Phím và nút tay cầm đang gán cho từng hành động. Input Map là nơi duy nhất giữ kết quả; file này đổi, lưu và đọc lại nó.
## Mặc định là mục [input] của project.godot. `user://controls.json` chỉ ghi những hành động khác mặc định.
##
## Một phím viết bằng `code`: số nguyên là mã vị trí phím trên bàn phím; chuỗi là tay cầm: "b0" là nút 0, "a5+" là trục 5 chiều dương.
## Mọi hành động của game dùng được cùng lúc khi lái nên chung một ngữ cảnh: một phím chỉ thuộc một hành động. Phím của menu
## (các hành động ui_* của Godot) là ngữ cảnh khác, trùng với phím lái cũng không sao.

const FILE := "user://controls.json"
## Không cho đổi: luôn phải mở được menu.
const LOCKED := ["pause"]
## Phím hệ thống, không gán cho việc khác: Esc, F11 (toàn màn hình), nút Start và nút Guide (Windows giữ).
const RESERVED := [KEY_ESCAPE, KEY_F11, "b6", "b5"]
const MAX_PER_ACTION := 4
## Vô lăng và cần số có nhiều nút hơn tay cầm (V06-04).
const BUTTONS := JOY_BUTTON_MAX

## Tăng mỗi lần đổi phím, để chỗ đang hiện tên phím biết mà viết lại.
static var revision := 0


## Mở game: đọc file đã lưu. `--reset-settings` thì về mặc định.
static func start(args: PackedStringArray) -> void:
	if args.has("--reset-settings"):
		reset_all()
		save()
	else:
		load_file()


static func actions() -> Array[String]:
	var found: Array[String] = []
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			found.append(String(action))
	return found


## Các phím đang gán, cái đầu là phím chính. `pad` chọn tay cầm hay bàn phím.
static func codes(action: String, pad: bool) -> Array:
	return _codes_in(InputMap.action_get_events(action), pad)


static func default_codes(action: String, pad: bool) -> Array:
	var setting: Variant = ProjectSettings.get_setting("input/" + action)
	return _codes_in(setting.events if setting is Dictionary else [], pad)


static func is_default(action: String) -> bool:
	return codes(action, false) == default_codes(action, false) and codes(action, true) == default_codes(action, true)


## Hành động khác đang giữ phím này, rỗng là chưa ai dùng.
static func owner_of(code: Variant, but := "") -> String:
	for action in actions():
		if action != but and _has(codes(action, code is String), code):
			return action
	return ""


## Đặt `code` làm phím chính của `action`, các phím phụ giữ nguyên. Hành động đang giữ phím đó nhận lại phím chính cũ.
static func assign(action: String, code: Variant) -> void:
	if action in LOCKED or _has(RESERVED, code):
		return
	var pad := code is String
	var mine := codes(action, pad)
	var old: Variant = mine[0] if not mine.is_empty() else null
	var other := owner_of(code, action)
	if other != "":
		_replace(other, code, old)
	var at := mine.find(code)
	if at > 0:
		mine[at] = old
	if mine.is_empty():
		mine.append(code)
	else:
		mine[0] = code
	_put(action, mine, pad)


## Những hành động đang giữ phím mặc định của `action`.
static func takes_from(action: String) -> Array[String]:
	var found: Array[String] = []
	for pad: bool in [false, true]:
		for code: Variant in default_codes(action, pad):
			var other := owner_of(code, action)
			if other != "" and other not in found:
				found.append(other)
	return found


## Về mặc định một hành động. Ai đang giữ phím mặc định của nó thì nhận lại phím nó đang dùng.
static func reset(action: String) -> void:
	for pad: bool in [false, true]:
		var wanted := default_codes(action, pad)
		var spare := codes(action, pad).filter(func(c: Variant) -> bool: return not _has(wanted, c))
		_put(action, [], pad)
		for code: Variant in wanted:
			var other := owner_of(code, action)
			if other != "":
				_replace(other, code, spare.pop_front())
		_put(action, wanted, pad)


static func reset_all() -> void:
	for action in actions():
		for pad: bool in [false, true]:
			_put(action, default_codes(action, pad), pad)


static func save() -> void:
	var changed := {}
	for action in actions():
		if not is_default(action):
			changed[action] = {"keys": codes(action, false), "pad": codes(action, true)}
	Settings.write_values(FILE, changed)


## Dòng nào hỏng, hành động lạ hay phím không dùng được thì bỏ dòng đó; các dòng khác vẫn giữ.
static func load_file() -> void:
	reset_all()
	var saved := Settings._read(FILE)
	if saved.is_empty():
		# Máy tắt đúng lúc đổi tên thì chỉ còn file tạm.
		saved = Settings._read(FILE + ".tmp")
	var known := actions()
	for action: Variant in saved:
		var line: Variant = saved[action]
		if action not in known or action in LOCKED or not line is Dictionary:
			continue
		for pad: bool in [false, true]:
			var list: Variant = _checked(line.get("pad" if pad else "keys"), pad)
			if list is Array:
				_put(action, list, pad)
	_drop_clashes()


## File sửa tay hoặc bản mới đổi mặc định có thể làm hai hành động chung một phím: hành động đã đổi về mặc định cho tới khi hết trùng.
static func _drop_clashes() -> void:
	var again := true
	while again:
		again = false
		for action in actions():
			for pad: bool in [false, true]:
				var clash := codes(action, pad).any(func(c: Variant) -> bool: return owner_of(c, action) != "")
				if clash and codes(action, pad) != default_codes(action, pad):
					_put(action, default_codes(action, pad), pad)
					again = true


## Trả mảng code hợp lệ, hoặc null khi dòng này không dùng được.
static func _checked(list: Variant, pad: bool) -> Variant:
	if not list is Array or list.size() > MAX_PER_ACTION:
		return null
	var out := []
	for item: Variant in list:
		var code: Variant = item
		if not pad:
			# JSON chỉ có số thực.
			if not (item is float or item is int) or not is_finite(item) or item < 1 or item > KEY_CODE_MASK or item != floorf(item):
				return null
			code = int(item)
			if (code > 0xffff and code < KEY_SPECIAL) or OS.get_keycode_string(code) == "":
				return null
		elif not item is String or event_of(item) == null or code_of(event_of(item)) != item:
			return null
		if _has(RESERVED, code) or _has(out, code):
			return null
		out.append(code)
	return out


## Phím của một sự kiện, null nếu không phải phím hay nút tay cầm.
static func code_of(event: InputEvent) -> Variant:
	if event is InputEventKey:
		return int(event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode)
	if event is InputEventJoypadButton:
		return "b%d" % event.button_index
	if event is InputEventJoypadMotion:
		return "a%d%s" % [event.axis, "-" if event.axis_value < 0.0 else "+"]
	return null


## Ngược lại của `code_of`; mã viết sai thì trả null.
static func event_of(code: Variant) -> InputEvent:
	var event: InputEvent
	if code is int:
		event = InputEventKey.new()
		event.physical_keycode = code
	elif code is String and code.begins_with("b") and code.substr(1).is_valid_int() and int(code.substr(1)) in range(BUTTONS):
		event = InputEventJoypadButton.new()
		event.button_index = int(code.substr(1))
	elif code is String and code.begins_with("a") and code.right(1) in ["+", "-"] and code.substr(1, code.length() - 2).is_valid_int() \
			and int(code.substr(1, code.length() - 2)) in range(JOY_AXIS_SDL_MAX):
		event = InputEventJoypadMotion.new()
		event.axis = int(code.substr(1, code.length() - 2))
		event.axis_value = -1.0 if code.right(1) == "-" else 1.0
	else:
		return null
	event.device = -1
	return event


static func _codes_in(events: Array, pad: bool) -> Array:
	var out := []
	for event: InputEvent in events:
		var code: Variant = code_of(event)
		if code != null and (code is String) == pad:
			out.append(code)
	return out


## So sánh kèm kiểu: GDScript báo lỗi khi so số với chuỗi.
static func _has(list: Array, code: Variant) -> bool:
	return list.any(func(c: Variant) -> bool: return typeof(c) == typeof(code) and c == code)


static func _replace(action: String, code: Variant, with: Variant) -> void:
	var list := codes(action, code is String)
	var at := list.find(code)
	if with == null:
		list.remove_at(at)
	else:
		list[at] = with
	_put(action, list, code is String)


static func _put(action: String, list: Array, pad: bool) -> void:
	var others := codes(action, not pad)
	InputMap.action_erase_events(action)
	for code: Variant in (others + list if pad else list + others):
		InputMap.action_add_event(action, event_of(code))
	revision += 1
