extends Node
## Đưa các cài đặt về hộp số và hỗ trợ người lái vào xe người chơi, ngay khi người chơi đổi. player_car.gd tạo node này.
## Đổi giữa số tự động và số sàn là nạp file thông số khác của cùng chiếc xe, nên xe dừng lại tại chỗ.

const VEHICLES := {"auto": "sedan_d", "manual": "sedan_d_mt"}
## Khóa cài đặt -> tên hỗ trợ trong CarSim.set_aids.
const AIDS := {
	"aid_clutch": "auto_clutch", "aid_start": "auto_start", "aid_stall": "anti_stall", "aid_hill": "hill_start", "aid_shift": "simple_gearbox",
}

var _car: Node3D


func _init(car: Node3D) -> void:
	_car = car
	apply_aids()


func _ready() -> void:
	Settings.changed.connect(_on_setting_changed)


static func vehicle() -> String:
	return VEHICLES[Settings.value("gearbox")]


func apply_aids() -> void:
	var on := {}
	for key: String in AIDS:
		on[AIDS[key]] = Settings.value(key)
	_car.set_aids(on)


func _on_setting_changed(key: String) -> void:
	if key == "gearbox":
		var error: String = _car.use_vehicle(vehicle())
		if error != "":
			push_error(error)
	elif AIDS.has(key):
		apply_aids()
