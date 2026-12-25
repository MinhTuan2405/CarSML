extends SceneTree
## Bảo vệ: V04-10 "một bài test đỏ với mã cũ": nhiều luồng phụ cùng dựng lưới phố thì không giẫm lên nhau.
## Chạy: godot --headless --path game --script res://dev/kit_threads_test.gd
##
## Mọi lưới của `kit.gd` dùng chung một bảng chỉ số, dài dần khi gặp lưới lớn hơn, tức là trong vài giây đầu sau khi mở game. Mã cũ thay bảng mà
## không giữ khóa: luồng này xóa bảng cũ đúng lúc luồng kia đang lấy nó, bộ nhớ hỏng, rồi game sập ở chỗ bất kỳ. Bài này đưa bảng về rỗng
## (lúc không luồng nào chạy) rồi cho các luồng cùng đòi bảng dài dần, nhiều lượt. Hỏng thì tiến trình sập (signal 11) hoặc bảng trả về sai.

const Kit := preload("res://world/town/kit.gd")
## [ước] Mã cũ sập ở mọi lần chạy với số lượt này, xem .scratch/V04-10/report.md; mã đúng tốn chừng 2 giây CPU.
const ROUNDS := 1200
const JOBS := 16
const ASKS := 24

var _wrong := 0
var _lock := Mutex.new()


func _initialize() -> void:
	for r in ROUNDS:
		Kit._pattern = PackedInt32Array()
		var task := WorkerThreadPool.add_group_task(_ask, JOBS, JOBS, true)
		WorkerThreadPool.wait_for_group_task_completion(task)
	print("[DRIVE] %s indices_from_many_threads: %d bảng sai trong %d lượt" % ["PASS" if _wrong == 0 else "FAIL", _wrong, ROUNDS])
	print("[DRIVE] RESULT %s" % ("PASS" if _wrong == 0 else "FAIL"))
	quit(0 if _wrong == 0 else 1)


## Một luồng dựng nhiều lưới, lưới sau lớn hơn lưới trước; mỗi luồng một cỡ khác nhau để không cùng đòi một lúc.
func _ask(job: int) -> void:
	for n in ASKS:
		var quads := 4 + job % 5 + n * 6
		var got := Kit._indices(quads)
		var last := (quads - 1) * 4
		if got.size() != quads * 6 or got.slice(-6) != PackedInt32Array([last, last + 2, last + 1, last, last + 3, last + 2]):
			_lock.lock()
			_wrong += 1
			_lock.unlock()
