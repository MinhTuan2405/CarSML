extends Node
## Mở lại game bằng một tiến trình mới với tham số khác, và chỉ đóng tiến trình này khi tiến trình mới đã vẽ được.
## Tiến trình mới mang cờ `--relaunched=<số>`: có cờ này thì không bao giờ mở lại lần nữa.
## Nó gọi `answer(true)` khi chạy tốt hoặc `answer(false)` khi không đạt; im lặng, chết hoặc treo đều tính là hỏng.

const FLAG := "--relaunched="
const LIMIT_SECONDS := 45.0

var limit_seconds := LIMIT_SECONDS


## Chờ tới khi biết kết quả. True: tiến trình mới đã chạy, bên gọi nên thoát.
func run(args: PackedStringArray) -> bool:
	var file := _file(str(OS.get_process_id()))
	if FileAccess.file_exists(file):
		DirAccess.remove_absolute(file)
	var pid := OS.create_instance(args)
	if pid <= 0:
		return false
	var start := Time.get_ticks_msec()
	var deadline := start + int(limit_seconds * 1000.0)
	var said := ""
	while said == "" and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(0.1, true, false, true).timeout
		var alive := OS.is_process_running(pid)
		said = _read(file)
		if not alive:
			break
	if said != "ok":
		var hangs := said == "" and OS.is_process_running(pid)
		if hangs:
			OS.kill(pid)
		var why := "báo không đạt" if said == "no" else ("không trả lời" if hangs else "đã thoát, mã %d" % OS.get_process_exit_code(pid))
		print("[GPU] Tiến trình mới %s sau %.1f giây" % [why, (Time.get_ticks_msec() - start) / 1000.0])
	if FileAccess.file_exists(file):
		DirAccess.remove_absolute(file)
	return said == "ok"


## Tham số cho tiến trình mới: giữ mọi tham số cũ, thêm tham số Godot (cái sau đè cái trước) và cờ chống lặp.
static func arguments(engine_args: PackedStringArray) -> PackedStringArray:
	return compose(launch_args(), engine_args, OS.get_process_id())


static func compose(original: PackedStringArray, engine_args: PackedStringArray, id: int) -> PackedStringArray:
	var split := original.size()
	for i in original.size():
		if original[i] in ["--", "++"]:
			split = i
			break
	var out := original.slice(0, split)
	out.append_array(engine_args)
	out.append("--")
	for arg in original.slice(split + 1):
		if not arg.begins_with(FLAG):
			out.append(arg)
	out.append(FLAG + str(id))
	return out


## Tham số lúc mở game, kể cả những cái Godot đã tự xử lý nên không còn trong `OS.get_cmdline_args()`.
static func launch_args() -> PackedStringArray:
	if ClassDB.class_exists("CarSmlCore"):
		return ClassDB.instantiate("CarSmlCore").call("launch_args")
	return OS.get_cmdline_args() + PackedStringArray(["--"]) + OS.get_cmdline_user_args()


static func is_relaunched() -> bool:
	return _id() != ""


## Tiến trình mới trả lời tiến trình đã mở nó.
static func answer(ok: bool) -> void:
	var file := FileAccess.open(_file(_id()), FileAccess.WRITE)
	if file != null:
		file.store_string("ok" if ok else "no")


static func _id() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(FLAG) and arg.trim_prefix(FLAG).is_valid_int():
			return arg.trim_prefix(FLAG)
	return ""


static func _file(id: String) -> String:
	return "user://relaunch-%s.txt" % id


## File có thể đang ghi dở, chỉ nhận đúng hai câu trả lời.
static func _read(file: String) -> String:
	var text := FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""
	return text if text in ["ok", "no"] else ""
