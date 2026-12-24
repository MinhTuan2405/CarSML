extends Node
## Chạy cùng `--update-test`: game mở như bình thường, file này đóng vai người chơi bấm nút Cập nhật rồi ghi lại điều nhìn
## thấy. Bản mới được mở lại cũng với tham số này nên ghi tiếp vào cùng file. Dùng trong scripts/test-update.sh, test-package.sh
## và test-update-live.sh (nguồn thật).
## Kết quả ghi vào user://update-test.log vì bản mở lại không còn nối với cửa sổ dòng lệnh của bản cũ.

const Click := preload("res://dev/click.gd")
const LOG := "user://update-test.log"
const SECONDS := 150.0
## Tải cả bản phát hành thật qua mạng lâu hơn nhiều so với máy chủ giả.
const LIVE_SECONDS := 900.0

var _shell: Node
var _seconds := 0.0
var _last := -1
var _clicked := false
var _told := false


func _init(shell: Node) -> void:
	_shell = shell


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var core := "?"
	if ClassDB.class_exists("CarSmlCore"):
		core = ClassDB.instantiate("CarSmlCore").call("version")
	_log("mở game version=%s core=%s last_run=%s graphics=%s" % [ProjectSettings.get_setting("application/config/version"), core, _shell.updater.last_run, Settings.value("graphics")])


func _process(delta: float) -> void:
	_seconds += delta
	var u: Node = _shell.updater
	if _seconds > (LIVE_SECONDS if u.live_test else SECONDS):
		_end("RESULT hết giờ ở trạng thái %s" % u.State.find_key(u.state), 1)
		return
	if u.state != _last:
		_last = u.state
		_log("trạng thái %s %s %s" % [u.State.find_key(u.state), u.version, u.error])
	# Chờ cảnh tải xong để thử đúng lúc người chơi thật sẽ bấm.
	if _shell.world == null or not get_tree().paused:
		return
	if not _told:
		_told = true
		if not _shell.trips.saved.is_empty():
			_log("bản %s thấy chuyến đang lưu %.0f m" % [ProjectSettings.get_setting("application/config/version"), _shell.trips.saved.distance_m])
	match u.state:
		u.State.AVAILABLE:
			if not _clicked:
				_clicked = true
				var button: Button = _shell.main_menu.update_card.find_child("update", true, false)
				_log("thấy '%s', bấm '%s'" % [_shell.main_menu.update_card._title.text, button.text])
				Click.on(button)
		u.State.FAILED:
			_end("RESULT lỗi %s: %s" % [u.error, _shell.main_menu.update_card._notes.text], 0)
		u.State.CURRENT:
			_end("RESULT đang dùng bản mới nhất", 0)
		u.State.IDLE:
			_end("RESULT không kiểm tra được, vào menu bình thường, nút lái %s" % ("bấm được" if not _shell.main_menu._start.disabled else "bị khóa"), 0)


func _end(text: String, code: int) -> void:
	_log(text)
	set_process(false)
	get_tree().quit(code)


func _log(text: String) -> void:
	print("[UPDATE-TEST] ", text)
	var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(text)
	file.close()
