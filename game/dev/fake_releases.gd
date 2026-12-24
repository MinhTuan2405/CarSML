extends Node
## Máy chủ HTTP giả thay cho GitHub Release, chỉ nghe ở 127.0.0.1. Dùng trong dev/menu_test.gd, hoặc chạy riêng:
##   godot --headless --path game -- --fake-releases <thư mục có release.json và các file> <cổng>
## Trả giống GitHub: /releases/latest là JSON, /dl/<file> chuyển hướng 302 sang /files/<file>.
## Trong release.json, chữ BASE được thay bằng địa chỉ của máy chủ này.

const CHUNK := 1 << 20

## "ok", "cut" (ngắt giữa file ZIP), "away" (chuyển hướng sang máy chủ lạ), hoặc một mã HTTP để trả cho mọi câu hỏi.
var scenario: Variant = "ok"
var folder := ""
var base := ""

var _server := TCPServer.new()
## Mỗi khách: {peer, request, out, file, left}
var _clients: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_user_args()
	var at := args.find("--fake-releases")
	if at >= 0:
		if not serve(args[at + 1], int(args[at + 2])):
			get_tree().quit(1)
		print("[SERVER] ", base)


## `port` = 0: tự chọn cổng trống.
func serve(from: String, port := 0) -> bool:
	folder = from
	if _server.listen(port, "127.0.0.1") != OK:
		return false
	base = "http://127.0.0.1:%d" % _server.get_local_port()
	return true


func stop() -> void:
	_server.stop()
	_clients.clear()


func _process(_delta: float) -> void:
	while _server.is_connection_available():
		_clients.append({"peer": _server.take_connection(), "request": PackedByteArray(), "out": PackedByteArray(), "file": null, "left": 0})
	for c in _clients.duplicate():
		if not _step(c):
			c.peer.disconnect_from_host()
			_clients.erase(c)


## Trả false khi xong với khách này.
func _step(c: Dictionary) -> bool:
	var peer: StreamPeerTCP = c.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	if c.request != null:
		if peer.get_available_bytes() > 0:
			c.request.append_array(peer.get_data(peer.get_available_bytes())[1])
		var text: String = c.request.get_string_from_utf8()
		if not text.contains("\r\n\r\n"):
			return true
		c.request = null
		_answer(c, text.get_slice(" ", 1))
	# Gửi tới khi đầy bộ đệm của hệ điều hành rồi chờ khung hình sau.
	while true:
		if c.out.is_empty():
			if c.left <= 0:
				return false
			c.out = c.file.get_buffer(mini(CHUNK, c.left))
			c.left -= c.out.size()
		var sent: Array = peer.put_partial_data(c.out)
		if sent[0] != OK:
			return false
		c.out = c.out.slice(sent[1])
		if not c.out.is_empty():
			return true
	return true


func _answer(c: Dictionary, path: String) -> void:
	var file := folder.path_join(path.get_file())
	if scenario is int:
		_head(c, "%d Loi" % scenario, 0)
	elif path == "/releases/latest":
		var body := FileAccess.get_file_as_string(folder.path_join("release.json")).replace("BASE", base).to_utf8_buffer()
		_head(c, "200 OK", body.size())
		c.out.append_array(body)
	elif path.begins_with("/dl/") and FileAccess.file_exists(file):
		var to := "https://example.com/" if scenario is String and scenario == "away" else base + "/files/"
		_head(c, "302 Found", 0, "Location: %s%s\r\n" % [to, path.get_file()])
	elif path.begins_with("/files/") and FileAccess.file_exists(file):
		c.file = FileAccess.open(file, FileAccess.READ)
		c.left = c.file.get_length()
		_head(c, "200 OK", c.left)
		if scenario is String and scenario == "cut" and file.ends_with(".zip"):
			c.left /= 2
	else:
		_head(c, "404 Not Found", 0)


func _head(c: Dictionary, status: String, length: int, extra := "") -> void:
	c.out = ("HTTP/1.1 %s\r\nContent-Length: %d\r\nConnection: close\r\n%s\r\n" % [status, length, extra]).to_utf8_buffer()
