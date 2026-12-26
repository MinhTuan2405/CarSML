extends SceneTree
## Bảo vệ: V04-13 "một bài test đỏ với mã cũ": mã dựng cảnh chạy lần đầu trên nhiều luồng cùng lúc thì không sập.
## Chạy: godot --headless --path game --script res://dev/first_run_test.gd
##
## Godot 4.8 (issue #124010) tự ghi lại mã máy của một phép tính trên giá trị không kiểu (`spot.x - y`, phần tử của mảng không kiểu) ở lần chạy
## đầu tiên, và ghi dở dang trước mắt luồng khác: luồng kia nhảy tới địa chỉ 0, game sập (signal 11, vết gọi chỉ một dòng). Mỗi phép tính chỉ có
## một "lần đầu" trong đời tiến trình nên game hiếm khi sập. Bài này lấy nguyên văn hàm `wall` của house.gd từ file đang có (nơi game từng sập, và
## là hàm nhiều phép tính nhất), chép ra nhiều bản dưới tên khác, biên dịch lại mỗi lượt, rồi cho các luồng cùng chạy từng bản: mỗi bản là một lần đầu.
## Hỏng thì tiến trình sập. Bài chỉ canh hàm này; mã khác ở luồng phụ phải theo Quy tắc trong CLAUDE.md.

const Kit := preload("res://world/town/kit.gd")
const HOUSE := "res://world/town/house.gd"
## [ước] Ít luồng thì chúng gặp nhau đều hơn ở đúng phép tính đang ghi dở.
const JOBS := 6
## [ước] Nhiều "lần đầu" cho mỗi lần biên dịch; ít hơn thì thời gian dồn vào biên dịch.
const COPIES := 150
## [ước] Đủ để mã cũ sập ở mọi lần chạy, xem .scratch/V04-13/report.md.
const ROUNDS := 25

var _arrived := 0
var _short := 0
## Số tam giác của một bức tường, dựng ở một luồng.
var _one_wall := 0
var _lock := Mutex.new()
var _holes: Array[Rect2] = [Rect2(1.0, 1.0, 1.2, 1.4), Rect2(3.0, 1.0, 1.2, 1.4)]


func _initialize() -> void:
	var text := _source()
	for r in ROUNDS:
		var script := GDScript.new()
		script.source_code = text
		if text == "" or script.reload() != OK:
			print("[DRIVE] FAIL first_run_source: không chép được hàm wall của house.gd")
			quit(1)
			return
		var alone: RefCounted = script.new()
		alone.call("wall", 0.0, 5.0, 0.0, 3.3, 0.0, _holes, Kit.Surface.PLASTER, Color.WHITE)
		_one_wall = alone.get("base").triangles()
		_arrived = 0
		WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_build.bind(script), JOBS, JOBS, true))
	print("[DRIVE] %s first_run_on_many_threads: %d lượt, %d bản mỗi lượt, %d lần thiếu tường" % ["PASS" if _short == 0 else "FAIL", ROUNDS, COPIES, _short])
	print("[DRIVE] RESULT %s" % ("PASS" if _short == 0 else "FAIL"))
	quit(0 if _short == 0 else 1)


## house.gd kèm COPIES bản của `wall`. `_init` dựng cả ngôi nhà, ở đây chỉ cần đối tượng có `base`, nên đổi tên nó đi.
func _source() -> String:
	var text := FileAccess.get_file_as_string(HOUSE)
	var from := text.find("\nfunc wall(") + 1
	var to := text.find("\nfunc ", from)
	if from == 0 or to < 0 or not text.contains("\nfunc _init("):
		return ""
	var body := text.substr(from, to - from)
	text = text.replace("\nfunc _init(", "\nfunc _whole_house(")
	for n in COPIES:
		text += "\n" + body.replace("func wall(", "func wall_%d(" % n)
	return text


func _build(_job: int, script: GDScript) -> void:
	var house: RefCounted = script.new()
	for n in COPIES:
		_wait_for_all(n)
		house.call("wall_%d" % n, 0.0, 5.0, 0.0, 3.3, 0.0, _holes, Kit.Surface.PLASTER, Color.WHITE)
	var base: Kit = house.get("base")
	if base.triangles() != COPIES * _one_wall:
		_lock.lock()
		_short += 1
		_lock.unlock()


## Các luồng gặp nhau trước bản thứ `n`. Chờ tối đa 1 ms: máy bận thì không đợi mãi.
func _wait_for_all(n: int) -> void:
	_lock.lock()
	_arrived += 1
	_lock.unlock()
	var all := (n + 1) * JOBS
	var until := Time.get_ticks_usec() + 1000
	while _arrived < all and Time.get_ticks_usec() < until:
		pass
