extends RefCounted
## Đưa người chơi tới ngay trước chỗ xảy ra một tình huống bất ngờ và đặt sẵn các vai. Cho `--scenario`, bài thử và chụp ảnh.


## `main` là main.gd đã mở, `id` là mã trong data/scenarios (tình huống, hoặc `tình huống/cách`). `number` là seed của dòng xe, và cũng chọn cách diễn và chỗ
## diễn, lần lượt từng cái. Trả `case`, `place`, `at`, `speed` (m/s, tốc độ nên chạy); rỗng là không có mã đó.
static func open(main: Node3D, id: String, number := 1) -> Dictionary:
	var core: RefCounted = main.traffic.core
	var start: Dictionary = core.call("scenario_start", id, number - 1)
	if start.is_empty():
		return start
	main.stream.settle(start.at.origin)
	main.car.reset(start.at)
	# Đồng hồ đèn cũng là đầu vào của dòng xe: cùng seed thì phải cùng pha đèn.
	main.signals.time = 0.0
	main.traffic.reseed(number)
	main.traffic.rehearsal = start
	main.resume_at(0.0)
	return start


## Các mã dùng được, để báo khi gõ nhầm.
static func names(main: Node3D) -> Array:
	return main.traffic.core.call("scenarios").map(func(c: Dictionary) -> String: return c.id)
