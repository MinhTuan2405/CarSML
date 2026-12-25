extends RefCounted
## Bảo vệ: V09-03 "save hỏng không làm game sập", mục 50 "Save hỏng", "Setting hỏng", "Configuration backup".
## Do menu_test.gd gọi (`--menu-test damaged`). Mỗi vòng làm hỏng cả năm file của người chơi theo một kiểu rồi mở vỏ game thật: phải tới
## được menu, vào được cảnh lái, menu nói đúng file nào hỏng và đã làm gì, file hỏng còn nguyên dưới tên khác. Vòng đầu là file lành: không
## được có câu báo nào. Từng kiểu hỏng của riêng file chuyến đi đã có test Rust ở `save/store.rs`; ở đây là đường đi tới người chơi.

const Shell := preload("res://ui/shell.gd")
const PlayerFile := preload("res://system/player_file.gd")
const Bindings := preload("res://input/bindings.gd")
const Profiles := preload("res://input/wheel_profiles.gd")
const Seat := preload("res://player/seat.gd")
const Texts := preload("res://ui/texts.gd")
const TRIP := "user://saves/trip.json"

## Kiểu hỏng -> có bản dự phòng tốt không. Hai kiểu cuối chỉ có nghĩa với file chuyến đi, các file khác nhận kiểu gần nhất.
const KINDS := {"cut": true, "garbage": false, "empty": true, "wrong_checksum": false, "newer_version": false}

var _test: Node
## Đường dẫn -> nội dung tốt.
var _good := {}


func _init(test: Node) -> void:
	_test = test


func run() -> void:
	var trip := ProjectSettings.globalize_path("res://").path_join("../crates/core/tests/data/trip_v1.json")
	_good = {
		Settings.FILE: _json({"volume_car": 0.25, "graphics": "low"}),
		Bindings.FILE: _json({"horn": {"keys": [KEY_J], "pad": []}}),
		Profiles.FILE: _json({"aa|Vô lăng": {"name": "Vô lăng", "guid": "aa", "steer": {"axis": 0, "left": -1.0, "right": 1.0}}}),
		Seat.FILE: _json({"sedan_d": {"head_tilt": 4.0}}),
		TRIP: FileAccess.get_file_as_bytes(trip),
	}
	DirAccess.make_dir_recursive_absolute(TRIP.get_base_dir())
	await _round("healthy", true)
	for kind: String in KINDS:
		await _round(kind, KINDS[kind])

	await _tallest_menu()

	# Người chơi tự xóa file để về mặc định: bản dự phòng không được chen vào.
	_clean()
	_put(PlayerFile.backup_of(Settings.FILE), _good[Settings.FILE])
	PlayerFile.damaged.clear()
	_check("deleted_file_means_defaults", [PlayerFile.read(Settings.FILE), PlayerFile.told().size()], [{}, 0])


func _round(kind: String, backup: bool) -> void:
	_clean()
	var bad := {}
	for path: String in _good:
		bad[path] = _good[path] if kind == "healthy" else _damage(kind, path)
		_put(path, bad[path])
		if backup and kind != "healthy":
			_put(PlayerFile.backup_of(path), _good[path])

	# Đúng thứ tự của boot.gd.
	Settings.start(PackedStringArray())
	await _test._open_shell()
	var shell: Node = _test._shell
	var menu: Control = shell.main_menu
	_check(kind + "_reaches_the_menu", [shell.world.error, shell.state, menu._start.disabled], ["", Shell.State.MENU, false])
	_check(kind + "_values", [Settings.value("volume_car"), Bindings.codes("horn", false), Profiles._saved.size(), shell.seat.values.head_tilt, menu._continue.visible],
		[0.25, [KEY_J], 1, 4.0, true] if backup else [1.0, Bindings.default_codes("horn", false), 0, 0.0, false])
	if kind == "healthy":
		_check("healthy_says_nothing", [menu._notice.visible, _broken_files()], [false, []])
	else:
		print("[MENU] câu báo: ", menu._notice.text.replace("\n", " | "))
		var names := ["settings", "controls", "wheels", "seat"] + (["trip"] if backup else [])
		var said := names.filter(func(n: String) -> bool: return Texts.t("file_" + n) in menu._notice.text)
		_check(kind + "_is_told", [menu._notice.is_visible_in_tree(), said, "dự phòng" in menu._notice.text, "về mặc định" in menu._notice.text, Texts.t("trip_broken") in menu._notice.text],
			[true, names, backup, not backup, not backup])
		for path: String in bad:
			_check("%s_keeps_%s" % [kind, path.get_file()], FileAccess.get_file_as_bytes(path.get_basename() + ".broken-1.json"), bad[path])
	shell.act("new_trip")
	await _test._frames(30)
	_check(kind + "_drives", [shell.state, shell.world.car.state.is_empty(), PlayerFile.told().size()], [Shell.State.DRIVING, false, 0])
	_test.remove_child(shell)
	shell.free()
	_test.get_tree().paused = false


## Câu báo dài nhất cộng nút Tiếp tục: menu vẫn phải nằm trong màn hình.
func _tallest_menu() -> void:
	_clean()
	Settings.start(PackedStringArray())
	await _test._open_shell()
	var menu: Control = _test._shell.main_menu
	for file: String in ["settings", "controls", "wheels", "seat", "trip"]:
		PlayerFile.damaged[file + ".json"] = file in ["settings", "seat", "trip"]
	menu.set_trip({"route": "Cao tốc mẫu", "distance_m": 1260.0, "saved_at": 1800000000}, false)
	await _test._frames(5)
	var column: Control = menu._notice.get_parent()
	_check("longest_notice_fits", column.get_global_rect().end.y <= _test.get_viewport().get_visible_rect().size.y, true)
	_test.remove_child(_test._shell)
	_test._shell.free()


func _damage(kind: String, path: String) -> PackedByteArray:
	var good: PackedByteArray = _good[path]
	match kind:
		"garbage":
			var bytes := PackedByteArray()
			for i in 500:
				bytes.append((i * 7919 + 13) % 256)
			return bytes
		"empty":
			return PackedByteArray()
		"wrong_checksum":
			if path == TRIP:
				return good.get_string_from_utf8().replace("\"distance_m\": ", "\"distance_m\": 1").to_utf8_buffer()
			return "[]".to_utf8_buffer()
		"newer_version":
			if path == TRIP:
				return "{\"kind\": \"carsml-trip\", \"version\": 99, \"trip\": {}}".to_utf8_buffer()
			return "{\"version\": 99}".to_utf8_buffer()
	return good.slice(0, good.size() * 2 / 3)


func _json(values: Dictionary) -> PackedByteArray:
	return JSON.stringify({"version": 1, "values": values}).to_utf8_buffer()


func _put(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


## Xóa file của vòng trước; user:// của bài này là thư mục tạm.
func _clean() -> void:
	PlayerFile.damaged.clear()
	for folder: String in ["user://", "user://saves"]:
		for file in DirAccess.get_files_at(folder):
			if ".json" in file or ".tmp" in file:
				DirAccess.remove_absolute(folder.path_join(file))


func _broken_files() -> Array:
	return (Array(DirAccess.get_files_at("user://")) + Array(DirAccess.get_files_at("user://saves"))).filter(func(f: String) -> bool: return "broken" in f)


func _check(what: String, actual: Variant, expected: Variant) -> void:
	_test._check(what, actual, expected)
