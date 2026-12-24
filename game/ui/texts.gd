extends RefCounted
## Mọi chữ của menu, cài đặt và cập nhật nằm ở đây. Thêm tiếng Anh: thêm bảng "en" cùng khóa rồi đổi `language`.

const TABLES := {
	"vi": {
		"game": "CarSML",
		"tagline": "Lái ô tô trên đường Việt Nam",
		"version": "Phiên bản %s",
		"start": "Bắt đầu lái",
		"loading": "Đang tải cảnh…",
		"world_failed": "Không mở được đường chạy:\n%s",
		"settings": "Cài đặt",
		"keys": "Hướng dẫn phím",
		"quit": "Thoát",
		"paused": "Tạm dừng",
		"resume": "Tiếp tục",
		"restart": "Về điểm đầu",
		"main_menu": "Về menu chính",
		"back": "Quay lại",
		"reset": "Khôi phục mặc định",
		"section_graphics": "Đồ họa",
		"section_audio": "Âm thanh",
		"section_driving": "Lái xe",
		"section_update": "Cập nhật",
		"graphics": "Chất lượng hình ảnh",
		"low": "Thấp",
		"medium": "Vừa",
		"high": "Cao",
		"fullscreen": "Màn hình (F11)",
		"fullscreen_on": "Toàn màn hình",
		"fullscreen_off": "Cửa sổ",
		"vsync": "Đồng bộ dọc (VSync)",
		"fps_limit": "Giới hạn FPS khi lái",
		"fps_screen": "Màn hình",
		"fps_30": "30",
		"fps_60": "60",
		"fps_120": "120",
		"fps_none": "Không",
		"gpu": "Card đồ họa đang dùng",
		"safe_mode_locks": "Chế độ an toàn đang giữ hình ảnh ở mức nhẹ nhất. Mở game bình thường để đổi.",
		"on": "Bật",
		"off": "Tắt",
		"volume_master": "Âm lượng chung",
		"volume_car": "Tiếng xe",
		"steer_sensitivity": "Độ nhạy lái",
		"gear_assist": "Tự vào D, R (số tự động)",
		"gearbox": "Hộp số",
		"gearbox_auto": "Tự động",
		"gearbox_manual": "Số sàn",
		"aids": "Kiểu lái",
		"aids_beginner": "Người mới",
		"aids_real": "Thực tế",
		"aids_common": "Hỗ trợ chung",
		"aids_manual": "Hỗ trợ số sàn",
		"aid_start": "Tự nổ máy",
		"aid_hill": "Giữ phanh ngang dốc",
		"aid_clutch": "Tự côn",
		"aid_stall": "Chống chết máy",
		"aid_shift": "Tự sang số",
		"check_updates": "Tự kiểm tra khi mở game",
		"check_now": "Kiểm tra cập nhật",
		"checking": "Đang kiểm tra…",
		"up_to_date": "Bạn đang dùng bản mới nhất.",
		"new_version": "Có bản mới v%s",
		"new_version_hint": "Có bản mới v%s. Về menu chính để cập nhật.",
		"update": "Cập nhật",
		"retry": "Thử lại",
		"cancel": "Hủy",
		"downloading": "Đang tải v%s: %s / %s MB",
		"verify": "Đang kiểm tra file tải về…",
		"extract": "Đang giải nén…",
		"restarting": "Đang mở lại game…",
		"source_build": "Đang chạy từ mã nguồn nên không tự cập nhật được.",
		"last_updated": "Đã cập nhật lên phiên bản %s.",
		"last_kept_old": "Lần cập nhật trước không thành công. Game vẫn là bản cũ, bạn chơi bình thường và có thể thử lại.",
		"last_broken": "Lần cập nhật trước bị ngắt giữa chừng nên file game có thể thiếu. Hãy cập nhật lại, hoặc tải lại bản đầy đủ từ trang phát hành.",
		"error_network": "Không kết nối được máy chủ hoặc bị mất mạng. Hãy kiểm tra mạng rồi thử lại.",
		"error_tls": "Không lập được kết nối an toàn tới máy chủ. Hãy kiểm tra ngày giờ của máy rồi thử lại.",
		"error_no_release": "Chưa có bản phát hành nào.",
		"error_busy": "Máy chủ đang giới hạn lượt truy cập. Hãy thử lại sau ít phút.",
		"error_server": "Máy chủ trả lời không đúng. Hãy thử lại sau.",
		"error_blocked_url": "Máy chủ chuyển sang một địa chỉ lạ nên game đã dừng tải.",
		"error_config": "File cấu hình cập nhật data/update.json bị hỏng hoặc không hợp lệ.",
		"error_bad_release": "Không đọc được thông tin bản mới. Hãy thử lại sau.",
		"error_missing_asset": "Bản mới chưa có đủ file để tải. Hãy thử lại sau.",
		"error_too_large": "File cập nhật lớn bất thường nên game không tải.",
		"error_no_checksum": "Bản mới thiếu mã kiểm tra nên game không cài.",
		"error_checksum": "File tải về không khớp mã kiểm tra, có thể bị hỏng khi tải. Hãy thử lại.",
		"error_bad_archive": "File cập nhật bị hỏng. Hãy thử lại.",
		"error_unsafe_archive": "File cập nhật có nội dung không an toàn nên game không cài.",
		"error_disk_full": "Ổ đĩa không đủ chỗ trống để cập nhật. Hãy dọn bớt rồi thử lại.",
		"error_io": "Không ghi được vào thư mục game. Hãy chép game sang thư mục khác, như Desktop, rồi thử lại.",
	},
}

static var language := "vi"


static func t(key: String) -> String:
	var table: Dictionary = TABLES[language]
	if not table.has(key):
		push_error("Thiếu chữ cho '%s'" % key)
		return key
	return table[key]


## Câu báo lỗi cập nhật. Mã lạ thì dùng câu chung.
static func update_error(code: String) -> String:
	var key := "error_" + code
	return t(key if TABLES[language].has(key) else "error_server")
