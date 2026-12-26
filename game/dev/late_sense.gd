extends "res://dev/traffic_sense.gd"
## Mắt của tài xế máy có thời gian phản ứng: thấy phải chậm lại thì `DELAY` giây sau mới bắt đầu làm. Đã để ý rồi thì theo liên tục, tới khi đường trống
## được một lúc. `blind` là không nhìn gì nữa, cho ca âm.

## Ticket V04-05: "độ trễ phản ứng 1,0 s".
const DELAY := 1.0
## Phải chậm hơn tốc độ đang chạy chừng này, m/s, mới là có chuyện `[ước]`.
const NOTICE := 0.7
## Đường trống liền chừng này giây thì thôi để ý.
const CALM := 3.0

var blind := false
## Đồng hồ, tài xế cộng dồn.
var time := 0.0
var _since := -1.0
var _last := 0.0


func speed_behind(s: float, x: float, v: float) -> float:
	if blind:
		needed = 0.0
		return INF
	var want := super(s, x, v)
	if want < v - NOTICE:
		_last = time
		if _since < 0.0:
			_since = time
	elif want == INF and time - _last > CALM:
		_since = -1.0
	if _since >= 0.0 and time - _since >= DELAY:
		return want
	needed = 0.0
	return INF
