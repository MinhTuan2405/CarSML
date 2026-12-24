extends Node
## Autoload giữ cho luồng trộn âm thanh của Godot và luồng chính không giẫm lên nhau. Hai việc, xem DECISIONS.md (V02-09):
##
## Mỗi khung hình: chờ lượt trộn đang dở (nếu có) xong. Godot 4.8 cho luồng trộn đọc bảng âm lượng của từng tiếng mà không giữ
## chỗ, rồi luồng chính xóa bảng cũ sau hai khung hình. Luồng trộn bị hệ điều hành ngắt lâu hơn thế thì đọc vào vùng nhớ đã xóa
## và game sập (signal 11). `AudioServer.lock()` chỉ vào được khi không có lượt trộn nào, nên lấy rồi trả ngay là đủ.
##
## Lúc thoát: Godot dừng tiếng khi node phát bị xóa, nhưng luồng trộn phải chạy thêm vài lượt mới trả chúng lại, không thì báo rò
## tài nguyên. Autoload đứng đầu danh sách bị xóa sau cùng, nên chờ ở đây dùng được cho mọi đường thoát: nút Thoát, đóng cửa sổ,
## hết bài test.

## Lượt 1 có thể đã chạy dở, lượt 2 hạ tiếng về 0, lượt 3 gỡ khỏi danh sách.
const MIXES_TO_RELEASE := 4
## Không có luồng trộn (rút thiết bị, --write-movie) thì không chờ mãi.
const LIMIT_USEC := 3_000_000


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	AudioServer.lock()
	AudioServer.unlock()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_wait_for_release()


func _wait_for_release() -> void:
	var start := Time.get_ticks_usec()
	var mixes := 0
	var last := AudioServer.get_time_since_last_mix()
	while mixes < MIXES_TO_RELEASE and Time.get_ticks_usec() - start < LIMIT_USEC:
		OS.delay_usec(500)
		var now := AudioServer.get_time_since_last_mix()
		mixes += int(now < last)
		last = now
