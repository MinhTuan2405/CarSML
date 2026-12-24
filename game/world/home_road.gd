extends RefCounted
## Mạng đường và tuyến mà một chuyến mới chạy, cùng chỗ lưu chuyến đi. Chuyến đang lưu thì tự nhớ mạng và tuyến của nó.
## Khi phát triển, `-- --road <mã file> [--route <mã tuyến>]` mở đường khác (thí dụ cao_toc_mau) và lưu chuyến ở thư mục riêng.

const ROAD := "ha_noi_hai_phong_01"


static func road() -> String:
	return _argument("--road", ROAD)


## Rỗng là tuyến đầu tiên của file.
static func route() -> String:
	return _argument("--route", "")


static func saves() -> String:
	return "user://saves" if road() == ROAD else "user://saves-" + road()


static func _argument(flag: String, otherwise: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else otherwise
