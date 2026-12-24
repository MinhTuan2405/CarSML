extends Node
## Tự cập nhật từ GitHub Release: hỏi bản mới, tải ZIP, kiểm và giải nén (lớp Rust CarSmlUpdater), thay file rồi mở lại game.
## Chạy nền, không chặn giao diện. Lỗi nào cũng chỉ đưa `state` về FAILED; game đang chơi không bị ảnh hưởng.
##
## Nguồn đọc từ data/update.json. Quy ước bản phát hành: DECISIONS.md, mục "Tự cập nhật".
## Khi thử: `--update-test http://127.0.0.1:<cổng>` lấy thông tin từ máy chủ giả trên máy này; `--update-test live` (hoặc không
## ghi địa chỉ) giữ nguồn thật và danh sách máy chủ được phép như lúc chơi bình thường.

signal changed
## Một lượt tải xong, bị hủy hoặc đứng quá lâu.
signal _answered(result: int, code: int, headers: PackedStringArray, body: PackedByteArray)

enum State { IDLE, CHECKING, CURRENT, AVAILABLE, DOWNLOADING, PREPARING, RESTARTING, FAILED }

const CORE := "CarSmlUpdater"
const TEST_FLAG := "--update-test"
const TEST_LIVE := "live"
const CHECK_SECONDS := 6.0
## Đang tải mà chừng này giây không thêm byte nào thì coi như mất mạng.
const STALL_SECONDS := 20.0
const MAX_REDIRECTS := 5
const MAX_JSON_BYTES := 4 * 1024 * 1024
const MAX_SUMS_BYTES := 64 * 1024
const HEADERS: PackedStringArray = ["User-Agent: CarSML", "Accept: application/vnd.github+json"]
const FILE_HEADERS: PackedStringArray = ["User-Agent: CarSML", "Accept: application/octet-stream"]
const CANCELLED := -1
const STALLED := -2

var state := State.IDLE
## Mã lỗi gần nhất, câu chữ ở ui/texts.gd.
var error := ""
var version := ""
var notes := ""
var bytes := 0
## 0..1 của việc đang làm.
var progress := 0.0
## "verify" hoặc "extract" khi đang PREPARING.
var phase := "verify"
## Kết quả lần thay file trước: "updated", "kept_old", "broken" hoặc rỗng.
var last_run := ""
## Đang thử với nguồn thật (`--update-test live`).
var live_test := false
var http := HTTPRequest.new()

var _core: Object
## Lỗi cấu hình lúc `setup`, giữ lại để báo mỗi khi người chơi bấm kiểm tra.
var _setup_error := ""
var _zip_url := ""
var _sums_url := ""
var _relaunch_args := PackedStringArray()
var _last_bytes := 0
var _quiet_seconds := 0.0
var _cancelled := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Không bật use_threads: hủy giữa chừng thỉnh thoảng treo cả game (Godot 4.8). Tải theo khung hình thì mỗi khung lấy một
	# khối, nên khối phải lớn và ui/shell.gd nâng FPS trong lúc tải.
	http.accept_gzip = false
	http.download_chunk_size = 4 * 1024 * 1024
	# Tự đi theo chuyển hướng để kiểm từng địa chỉ trước khi mở.
	http.max_redirects = 0
	http.request_completed.connect(_answered.emit)
	add_child(http)


## Đọc cấu hình, xem kết quả lần thay file trước. Trả false khi thiếu thư viện hoặc cấu hình hỏng.
func setup(args: PackedStringArray, test_install_dir := "") -> bool:
	if not ClassDB.class_exists(CORE):
		_setup_error = "config"
		return false
	_core = ClassDB.instantiate(CORE)
	var origin := ""
	var at := args.find(TEST_FLAG)
	if at >= 0:
		_relaunch_args = PackedStringArray(["--headless", "--", TEST_FLAG])
		var target := args[at + 1] if at + 1 < args.size() else TEST_LIVE
		live_test = target == TEST_LIVE
		# Nguồn thật thì không ghi gì sau cờ khi mở lại: bản phát hành v0.1.0 chưa hiểu chữ "live".
		if not live_test:
			origin = target
			_relaunch_args.append(origin)
	_setup_error = _core.call("open", origin, test_install_dir)
	last_run = _core.call("take_last_run")
	changed.emit()
	return _setup_error == ""


func can_install() -> bool:
	return _core != null and _core.call("can_install")


## Hỏi bản mới. Tự kiểm tra lúc mở game (`manual` = false) mà lỗi thì im lặng.
func check(manual: bool) -> void:
	if state not in [State.IDLE, State.CURRENT, State.AVAILABLE, State.FAILED]:
		return
	version = ""
	_go(State.CHECKING)
	var problem := _setup_error
	var answer := {}
	if problem == "":
		answer = await _fetch(_core.call("release_url"), HEADERS, "", MAX_JSON_BYTES, CHECK_SECONDS)
		problem = answer.error
	if problem == "":
		answer = _core.call("read_release", answer.text, ProjectSettings.get_setting("application/config/version"))
		problem = answer.error
	if problem != "":
		print("[UPDATE] kiểm tra không được: ", problem)
		error = problem
		_go(State.FAILED if manual else State.IDLE)
	elif answer.newer:
		version = answer.version
		notes = answer.notes
		bytes = answer.zip_bytes
		_zip_url = answer.zip_url
		_sums_url = answer.sums_url
		_go(State.AVAILABLE)
	else:
		_go(State.CURRENT)


## Tải và thay bản mới rồi mở lại game. Chỉ gọi sau khi `check` thấy bản mới.
func install() -> void:
	if version == "" or state not in [State.AVAILABLE, State.FAILED]:
		return
	_cancelled = false
	last_run = ""
	progress = 0.0
	_go(State.DOWNLOADING)
	var problem := await _download_and_prepare()
	if _cancelled:
		_core.call("discard")
		_go(State.AVAILABLE)
		return
	if problem == "":
		_go(State.RESTARTING)
		problem = _core.call("install_and_restart", _relaunch_args)
		if problem == "":
			print("[UPDATE] đóng game để thay bằng v", version)
			get_tree().quit()
			return
	_core.call("discard")
	print("[UPDATE] cập nhật không được: ", problem)
	error = problem
	_go(State.FAILED)


func cancel() -> void:
	if state in [State.DOWNLOADING, State.PREPARING]:
		_cancelled = true
		http.cancel_request()
		_answered.emit(CANCELLED, 0, PackedStringArray(), PackedByteArray())


## Trả mã lỗi, rỗng là đã sẵn sàng thay file.
func _download_and_prepare() -> String:
	var place: Dictionary = _core.call("begin_download")
	if place.error != "":
		return place.error
	var sums := await _fetch(_sums_url, FILE_HEADERS, "", MAX_SUMS_BYTES, CHECK_SECONDS)
	if _cancelled or sums.error != "":
		return sums.error
	var zip := await _fetch(_zip_url, FILE_HEADERS, place.path, bytes, 0.0)
	if _cancelled or zip.error != "":
		return zip.error
	var file := FileAccess.open(place.path, FileAccess.READ)
	if file == null or file.get_length() != bytes:
		return "network"
	file.close()
	progress = 0.0
	_go(State.PREPARING)
	_core.call("start_prepare", sums.text)
	while not _cancelled:
		await get_tree().process_frame
		var work: Dictionary = _core.call("poll")
		progress = work.fraction
		phase = work.phase
		changed.emit()
		if work.done:
			return work.error
	return ""


## Tải một địa chỉ, tự đi theo chuyển hướng. Trả {error, text}; có `file` thì ghi ra file đó thay vì trả `text`.
func _fetch(url: String, headers: PackedStringArray, file: String, limit: int, seconds: float) -> Dictionary:
	for i in MAX_REDIRECTS + 1:
		if not _core.call("url_allowed", url):
			print("[UPDATE] chặn địa chỉ ", url)
			return {"error": "blocked_url"}
		http.download_file = file
		http.body_size_limit = limit
		http.timeout = seconds
		_last_bytes = 0
		_quiet_seconds = 0.0
		if http.request(url, headers) != OK:
			return {"error": "network"}
		var answer: Array = await _answered
		http.download_file = ""
		var result: int = answer[0]
		var code: int = answer[1]
		if result == CANCELLED:
			return {"error": "cancelled"}
		if code in [301, 302, 303, 307, 308]:
			url = _location(answer[2])
			continue
		var problem := _problem(result, code)
		return {"error": problem, "text": answer[3].get_string_from_utf8() if problem == "" and file == "" else ""}
	return {"error": "server"}


static func _location(headers: PackedStringArray) -> String:
	for h in headers:
		if h.to_lower().begins_with("location:"):
			return h.substr(9).strip_edges()
	return ""


static func _problem(result: int, code: int) -> String:
	match result:
		HTTPRequest.RESULT_SUCCESS:
			pass
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "tls"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "too_large"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN:
			return "io"
		HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "disk_full"
		_:
			return "network"
	match code:
		200:
			return ""
		404:
			return "no_release"
		403, 429:
			return "busy"
	return "server"


func _process(delta: float) -> void:
	if state != State.DOWNLOADING:
		return
	var got := http.get_downloaded_bytes()
	if got != _last_bytes:
		_last_bytes = got
		_quiet_seconds = 0.0
		if http.download_file != "" and bytes > 0:
			progress = float(got) / bytes
			changed.emit()
		return
	_quiet_seconds += delta
	if _quiet_seconds > STALL_SECONDS:
		_quiet_seconds = 0.0
		http.cancel_request()
		_answered.emit(STALLED, 0, PackedStringArray(), PackedByteArray())


func _go(to: State) -> void:
	state = to
	changed.emit()


func _exit_tree() -> void:
	# Tắt game giữa lúc tải: dừng luồng giải nén. Đang chờ thay file thì để nguyên cho script làm.
	if _core != null and state != State.RESTARTING:
		_core.call("discard")
