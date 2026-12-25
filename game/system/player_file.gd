extends RefCounted
## Đọc và ghi các file JSON nhỏ của người chơi trong `user://`: cài đặt, phím, cân chỉnh vô lăng, ghế và gương. Chuyến đi có khuôn riêng
## ở lõi Rust (`crates/core/src/save`), chỉ mượn phần câu báo ở đây.
##
##   settings.json            bản mới nhất
##   settings.backup.json     bản ngay trước đó
##   settings.json.tmp        đang ghi dở; chỉ được dùng khi máy tắt đúng giữa hai lần đổi tên
##   settings.broken-1.json   file hỏng, giữ lại chứ không xóa
##
## File hỏng thì lấy bản dự phòng, không có nữa thì về mặc định, và `told()` nói cho người chơi biết. Người chơi tự xóa file để về mặc định
## thì bản dự phòng không được chen vào.

const Texts := preload("res://ui/texts.gd")

const VERSION := 1
const MAX_BYTES := 65536
## Giữ nhiều nhất chừng này file hỏng, sau đó file cuối bị ghi đè. Như `MAX_BROKEN` của crates/core/src/save/store.rs.
const MAX_BROKEN := 20

## Tên file -> true là đã lấy bản dự phòng, false là đã về mặc định. Vỏ game xóa khi người chơi bắt đầu lái.
static var damaged := {}


## Nội dung đã lưu, rỗng là chưa lưu gì hoặc không cứu được.
static func read(path: String) -> Dictionary:
	var broken := false
	for place: String in [path, path + ".tmp", backup_of(path)]:
		if not FileAccess.file_exists(place) or (place == backup_of(path) and not broken):
			continue
		var values: Variant = _parse(place)
		if values is Dictionary:
			if broken:
				note(path.get_file(), true)
			if place != path:
				# Ghi lại thành bản chính, kẻo lần mở sau không còn thấy file hỏng mà cũng không có bản chính.
				write(path, values)
			return values
		broken = true
		# File tạm dở dang là chuyện bình thường khi mất điện, lần ghi sau đè lên.
		if place != path + ".tmp":
			_set_aside(place, path)
	if broken:
		note(path.get_file(), false)
	return {}


## Ghi file tạm rồi đổi tên, để tắt máy giữa chừng không làm hỏng file đang có. Trả false nếu không ghi được.
static func write(path: String, values: Dictionary) -> bool:
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify({"version": VERSION, "values": values}, "  ") + "\n"):
		push_warning("Không lưu được %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	file.flush()
	file.close()
	if FileAccess.file_exists(path):
		# Chỉ một file còn tốt mới được thay bản dự phòng.
		if _parse(path) is Dictionary:
			DirAccess.rename_absolute(path, backup_of(path))
		else:
			_set_aside(path, path)
	var error := DirAccess.rename_absolute(temp, path)
	if error != OK:
		push_warning("Không lưu được %s: %s" % [path, error_string(error)])
	return error == OK


static func backup_of(path: String) -> String:
	return path.get_basename() + ".backup." + path.get_extension()


static func note(file: String, restored: bool) -> void:
	damaged[file] = restored
	push_warning("File hỏng: %s, %s" % [file, "dùng bản dự phòng" if restored else "về mặc định"])


## Các câu báo cho menu chính: file nào hỏng và game đã làm gì. Rỗng là không có gì để nói.
static func told() -> Array[String]:
	var lines: Array[String] = []
	for restored: bool in [true, false]:
		var names := PackedStringArray()
		for file: String in damaged:
			if damaged[file] == restored:
				names.append(Texts.t("file_" + file.get_basename()))
		if not names.is_empty():
			lines.append(Texts.t("damaged_restored" if restored else "damaged_default") % ", ".join(names))
	return lines


## `values` trong file, null khi file hỏng.
static func _parse(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var json := JSON.new()
	if json.parse(file.get_buffer(file.get_length()).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return null
	return json.data.get("values") if json.data.get("values") is Dictionary else null


static func _set_aside(from: String, path: String) -> void:
	for n in range(1, MAX_BROKEN + 1):
		var to := "%s.broken-%d.%s" % [path.get_basename(), n, path.get_extension()]
		if n == MAX_BROKEN or not FileAccess.file_exists(to):
			DirAccess.rename_absolute(from, to)
			return
