extends RefCounted
## Tư thế ghế và hướng ba gương mà người chơi đã chỉnh, lưu riêng cho từng xe (tên file xe, ví dụ `sedan_d`) trong
## `user://seat.json`. driver_camera.gd và mirrors.gd đọc thẳng từ đây nên đổi là thấy ngay.
##
## Chỉ game mở bình thường (ui/shell.gd) mới gọi `load_for`; test lái, chụp ảnh, đo FPS dùng giá trị mặc định và không ghi file.

signal changed

const FILE := "user://seat.json"

## Mắt tài xế ở tư thế mặc định, so với gốc xe. Đủ thấp để vành vô lăng không che hàng đèn báo trên bảng đồng hồ.
const EYE := Vector3(-0.383, 1.095, 0.03)
## Hộp mà mắt được phép ở trong, (z, y). Đo trên model của sedan_d: trong hộp này mắt cách trần, kính và tựa đầu ít nhất 6 cm.
const EYE_ROOM := Rect2(-0.22, 1.0, 0.30, 0.22)
## Từ khớp hông lên mắt và độ ngả lưng ghế mặc định, [ước] theo người cao khoảng 1,70 m: ngả lưng là quay quanh hông.
const TORSO := 0.65
const BACK_ANGLE := 22.0
## Kính gương quay một độ thì hướng nhìn trong gương quay hai độ.
const REFLECTION := 2.0

## Khóa -> giới hạn và bước. seat_height, seat_forward: mét so với mặc định; các khóa khác: độ. Gương là góc của mặt kính,
## `_x` dương là quay sang phải xe, `_y` dương là ngửa lên. Tầm của gương [ước]: gương thật chỉnh được khoảng 8 độ mỗi phía.
const RANGES := {
	"seat_height": {"min": -0.10, "max": 0.12, "step": 0.01},
	"seat_forward": {"min": -0.05, "max": 0.24, "step": 0.01},
	"seat_recline": {"min": -10.0, "max": 14.0, "step": 1.0},
	"head_tilt": {"min": -10.0, "max": 10.0, "step": 1.0},
	"GlassL_x": {"min": -8.0, "max": 8.0, "step": 0.5}, "GlassL_y": {"min": -8.0, "max": 8.0, "step": 0.5},
	"GlassC_x": {"min": -8.0, "max": 8.0, "step": 0.5}, "GlassC_y": {"min": -8.0, "max": 8.0, "step": 0.5},
	"GlassR_x": {"min": -8.0, "max": 8.0, "step": 0.5}, "GlassR_y": {"min": -8.0, "max": 8.0, "step": 0.5},
}

var values := defaults()

var _vehicle := ""
var _unsaved := false


static func defaults() -> Dictionary:
	var out := {}
	for key: String in RANGES:
		out[key] = 0.0
	return out


## Đặt một giá trị. Quá giới hạn thì dừng ở giới hạn; ghế thì dừng trước khi mắt chạm trần, kính hay tựa đầu.
func set_value(key: String, to: float) -> void:
	var rule: Dictionary = RANGES[key]
	var from: float = values[key]
	var goal := clampf(snappedf(to, rule.step), rule.min, rule.max)
	while not is_equal_approx(goal, from) and not _fits(key, goal):
		goal = snappedf(move_toward(goal, from, rule.step), rule.step)
	if is_equal_approx(goal, from):
		return
	values[key] = goal
	_unsaved = true
	changed.emit()


func reset() -> void:
	if values == defaults():
		return
	values = defaults()
	_unsaved = true
	changed.emit()


## Mắt so với gốc xe.
func eye() -> Vector3:
	return _eye_of(values)


## Ngẩng (dương) hay cúi đầu thêm, radian.
func tilt() -> float:
	return deg_to_rad(values.head_tilt)


## Hướng nhìn trong gương lệch khỏi mặc định, độ: x dương sang phải xe, y dương lên trên.
func mirror_turn(part: String) -> Vector2:
	return Vector2(values[part + "_x"], values[part + "_y"]) * REFLECTION


## Đọc phần đã lưu của xe này. File hỏng, thiếu khóa, sai kiểu hay ngoài giới hạn thì phần đó về mặc định.
func load_for(vehicle: String) -> void:
	_vehicle = vehicle
	_unsaved = false
	values = defaults()
	var saved: Variant = _read_all().get(vehicle)
	if saved is Dictionary:
		for key: String in RANGES:
			var v: Variant = saved.get(key)
			if v is float and is_finite(v) and v >= RANGES[key].min and v <= RANGES[key].max:
				values[key] = v
		if not EYE_ROOM.grow(0.001).has_point(_side(eye())):
			for key: String in ["seat_height", "seat_forward", "seat_recline"]:
				values[key] = 0.0
	changed.emit()


## Ghi file nếu có thay đổi. Chưa gọi `load_for` thì không ghi gì.
func save() -> void:
	if not _unsaved or _vehicle == "":
		return
	var all := _read_all()
	all[_vehicle] = values
	_unsaved = not Settings.write_values(FILE, all)


static func _read_all() -> Dictionary:
	var saved := Settings._read(FILE)
	# Máy tắt đúng lúc đổi tên thì chỉ còn file tạm.
	return saved if not saved.is_empty() else Settings._read(FILE + ".tmp")


func _fits(key: String, value: float) -> bool:
	var next := values.duplicate()
	next[key] = value
	return EYE_ROOM.grow(0.0001).has_point(_side(_eye_of(next)))


static func _side(at: Vector3) -> Vector2:
	return Vector2(at.z, at.y)


static func _eye_of(v: Dictionary) -> Vector3:
	var rest := deg_to_rad(BACK_ANGLE)
	var back := deg_to_rad(BACK_ANGLE + v.seat_recline)
	return EYE + Vector3(0, v.seat_height + TORSO * (cos(back) - cos(rest)), TORSO * (sin(back) - sin(rest)) - v.seat_forward)
