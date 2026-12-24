extends Node
## Chụp ghế và gương: --shot <thư mục> seat. Mở bằng vỏ game thật nên ảnh có cả màn hình chỉnh.

const Shell := preload("res://ui/shell.gd")

const SEATS := {
	"ghe_mac_dinh": {}, "ghe_cao_gan": {"seat_height": 0.09, "seat_forward": 0.12, "seat_recline": -4.0},
	"ghe_thap_ngua": {"seat_height": -0.06, "seat_recline": 4.0},
}
## Hàng được chọn khi chụp từng gương, và số chỉnh.
const MIRRORS := {"GlassL": Vector2(-4, 3), "GlassC": Vector2(4, 1.5), "GlassR": Vector2(4, 3)}

var _dir: String
var _shell: Node


func _init(dir: String) -> void:
	_dir = dir
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	# Không gọi Settings.start: cài đặt giữ mặc định. Ghế thì shell đọc user://, nên đặt lại trước khi chụp.
	_shell = Shell.new()
	add_child(_shell)
	while _shell.world == null or not get_tree().paused:
		await get_tree().process_frame
	_shell.act("new_trip")
	_shell.world.traffic.running = false
	_shell.world.hud.visible = false
	_shell.seat._vehicle = ""
	for name_: String in SEATS:
		_shell.seat.reset()
		for key: String in SEATS[name_]:
			_shell.seat.set_value(key, SEATS[name_][key])
		await _save(name_)
		print("@@%s mắt %s" % [name_, _shell.seat.eye()])
	_shell.seat.reset()
	_shell.act("seat")
	await _save("man_hinh_ghe")
	for part: String in MIRRORS:
		_shell.screens[-1].find_child(part + "_x", true, false).grab_focus()
		await _save(part + "_truoc")
		_shell.seat.set_value(part + "_x", MIRRORS[part].x)
		_shell.seat.set_value(part + "_y", MIRRORS[part].y)
		await _save(part + "_sau")
	get_tree().quit()


func _save(name_: String) -> void:
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name_])
