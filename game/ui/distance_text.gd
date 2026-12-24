extends RefCounted
## Khoảng cách và thời gian viết cho người lái: "300 m", "1,2 km", "4 phút".

const Texts := preload("res://ui/texts.gd")


static func meters(m: float) -> String:
	if m < 995.0:
		return "%d\u00a0m" % (roundi(maxf(m, 0.0) / 10.0) * 10)
	return ("%.1f\u00a0km" % (m / 1000.0)).replace(".", ",")


## Làm tròn lên phút, để không bao giờ hiện 0 phút khi còn đường.
static func duration(seconds: float) -> String:
	var n := ceili(seconds / 60.0)
	return Texts.t("minutes") % n if n < 60 else Texts.t("hours") % [n / 60, n % 60]


## Giờ đến theo đồng hồ của máy.
static func arrival(seconds: float) -> String:
	var now := Time.get_time_dict_from_system()
	var minute := int(now.hour * 60 + now.minute + (now.second + seconds) / 60.0) % 1440
	return "%02d:%02d" % [minute / 60, minute % 60]
