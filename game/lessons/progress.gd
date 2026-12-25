extends RefCounted
## Bài nào đã đạt, lưu ở `user://lessons.json`. Chỉ có đạt hay chưa; điểm và hồ sơ lái là việc khác (V06-03).

const FILE := "user://lessons.json"
const VERSION := 1


## Mã các bài đã đạt. File thiếu hay hỏng thì coi như chưa đạt bài nào.
static func passed() -> Array[String]:
	var out: Array[String] = []
	if not FileAccess.file_exists(FILE):
		return out
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(FILE)) != OK or parser.data is not Dictionary:
		print("[LESSON] Bỏ qua %s: không đọc được" % FILE)
		return out
	var list: Variant = parser.data.get("passed")
	if list is Array:
		for id: Variant in list:
			if id is String:
				out.append(id)
	return out


static func mark_passed(id: String) -> void:
	var list := passed()
	if id in list:
		return
	list.append(id)
	# Ghi ra file tạm rồi đổi tên, để mất điện giữa chừng không làm hỏng kết quả cũ.
	var file := FileAccess.open(FILE + ".tmp", FileAccess.WRITE)
	if file == null:
		push_warning("Không lưu được kết quả bài tập: " + error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({"version": VERSION, "passed": list}, "\t"))
	file.close()
	var error := DirAccess.rename_absolute(FILE + ".tmp", FILE)
	if error != OK:
		push_warning("Không lưu được kết quả bài tập: " + error_string(error))
