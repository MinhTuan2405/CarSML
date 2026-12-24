extends Node
## Chụp đèn, xi nhan, gạt mưa: --shot <thư mục> lights. Mỗi ảnh ghi trời tối hay ban ngày; phần trời tối là `set_night` của
## world/environment.gd, chỉ có trong dev.

const Main := preload("res://main.tscn")

const CABIN := [Vector3.ZERO, Vector3.ZERO, 0.0]
const FRONT := [Vector3(-3.4, 1.3, -5.6), Vector3(0, 0.6, -1.5), 46.0]
const AHEAD := [Vector3(-3.2, 3.4, 6.5), Vector3(0.6, 0, -14.0), 60.0]
const REAR := [Vector3(-2.6, 1.7, 6.2), Vector3(0, 0.6, 1.8), 46.0]
const LAMP_FRONT := [Vector3(-1.35, 0.95, -3.4), Vector3(-0.72, 0.72, -2.1), 34.0]
const LAMP_REAR := [Vector3(-1.2, 1.0, 3.5), Vector3(-0.55, 0.8, 2.2), 34.0]
const MIRROR := [Vector3(-1.55, 1.2, -1.25), Vector3(-0.93, 1.03, -0.58), 34.0]
const WIPERS := [Vector3(-1.2, 1.9, -2.6), Vector3(0, 1.1, -0.8), 45.0]
const DASH := [Vector3(-0.383, 1.08, 0.0), Vector3(-0.383, 0.86, -0.8), 34.0]

## [tên, trời tối, góc máy, công tắc bấm, điều khiển giữ, số]. `wiper_at`: chờ cần nằm nghỉ, bấm, rồi chụp khi cần đi lên
## tới phần hành trình này.
const SHOTS := [
	["dem_tat_den", true, CABIN, [], {}, "P"],
	["dem_cot_cabin", true, CABIN, ["headlamps", "headlamps"], {}, "P"],
	["dem_cot_ngoai", true, AHEAD, [], {}, "P"],
	["dem_cot_dau_xe", true, FRONT, [], {}, "P"],
	["dem_pha_cabin", true, CABIN, ["high"], {}, "P"],
	["dem_pha_ngoai", true, AHEAD, [], {}, "P"],
	["dem_den_hau", true, REAR, ["high"], {}, "P"],
	["dem_phanh", true, REAR, [], {"brake": 1.0}, "P"],
	["dem_lui", true, REAR, [], {}, "R"],
	["dem_xi_nhan_trai_truoc", true, FRONT, ["turn_left"], {}, "P"],
	["dem_xi_nhan_trai_sau", true, REAR, [], {}, "P"],
	["dem_khan_cap_dong_ho", true, DASH, ["hazard"], {"handbrake": 1.0}, "P"],
	["ngay_dau_xe_tat", false, LAMP_FRONT, ["hazard", "turn_left", "headlamps"], {}, "P"],
	["ngay_dau_xe_pha_xi_nhan", false, LAMP_FRONT, ["high", "turn_left"], {}, "P"],
	["ngay_guong_xi_nhan", false, MIRROR, [], {}, "P"],
	["ngay_den_sau", false, LAMP_REAR, [], {"brake": 1.0}, "R"],
	["ngay_dong_ho", false, DASH, [], {"handbrake": 1.0}, "P"],
	["ngay_cabin", false, CABIN, [], {}, "P"],
	["ngay_gat_mua_nghi", false, WIPERS, [], {}, "P"],
	["ngay_gat_mua_1", false, WIPERS, ["wipe_once"], {"wiper_at": 0.35}, "P"],
	["ngay_gat_mua_2", false, WIPERS, ["wipe_once"], {"wiper_at": 0.75}, "P"],
	["ngay_gat_mua_cabin", false, CABIN, ["wipe_once"], {"wiper_at": 0.5}, "P"],
	["ngay_gat_mua_cabin_het_tam", false, CABIN, ["wipe_once"], {"wiper_at": 0.97}, "P"],
	["dem_gat_mua_cabin", true, CABIN, ["wipe_once"], {"wiper_at": 0.5}, "P"],
]


class Holder:
	var held := {}
	var presses := []

	func drive(_car: Node3D, _delta: float) -> Dictionary:
		var c := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 0.0, "gear": "", "presses": presses}
		presses = []
		c.merge(held, true)
		return c


var _dir: String
var _main: Node3D
var _camera := Camera3D.new()
## Đèn bù sáng của cabin, ban đêm phải hạ xuống.
var _cabin_light: OmniLight3D


func _init(dir: String) -> void:
	_dir = dir


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "cao_toc_mau"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_main.traffic.running = false
	_main.hud.visible = false
	_main.car.add_child(_camera)
	_camera.near = 0.03
	_camera.far = 2500
	_camera.cull_mask = _main.camera.cull_mask
	var hands := Holder.new()
	for light: OmniLight3D in _main.car.find_children("*", "OmniLight3D", false, false):
		if light.light_cull_mask == _main.camera.Layers.PLAYER_FULL:
			_cabin_light = light
	_main.car.driver = hands
	await _wait(0.5)
	for shot: Array in SHOTS:
		_main.surroundings.set_night(shot[1])
		_cabin_light.light_energy = 0.02 if shot[1] else 0.35
		_look(shot[2])
		if shot[5] != _main.car.state.selector:
			hands.held = {"brake": 1.0}
			await _wait(0.4)
			_main.car.get("_sim").call("request_gear", shot[5])
		hands.held = shot[4]
		if shot[4].has("wiper_at"):
			await _wait(0.8)
			while _main.car.lights.state.wiper > 0.0:
				await get_tree().process_frame
			# Ở khung hình cuối của lượt gạt, vị trí đã là 0 mà lượt chưa xong thì lần bấm sẽ bị bỏ qua.
			await _wait(0.1)
			hands.presses = shot[3].duplicate()
			while _main.car.lights.state.wiper < shot[4].wiper_at:
				await get_tree().process_frame
		else:
			hands.presses = shot[3].duplicate()
			await _wait(0.8)
		# Xi nhan đang tắt nhịp thì chờ tới lúc sáng.
		while not shot[4].has("wiper_at") and _main.car.lights.state.turn != "" and not (_main.car.lights.state.turn_left or _main.car.lights.state.turn_right):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, shot[0]])
		print("@@%s %s gạt mưa %.2f" % [shot[0], _on(_main.car.lights.state), _main.car.lights.state.wiper])
		if shot[0] in ["dem_phanh", "dem_lui"]:
			for v: SubViewport in _main.mirrors.viewports:
				var image := v.get_texture().get_image()
				image.flip_x()
				image.save_png("%s/%s_%s.png" % [_dir, shot[0], v.name])
	get_tree().quit()


func _on(state: Dictionary) -> Array:
	return state.keys().filter(func(k: String) -> bool: return state[k] is bool and state[k])


func _look(view: Array) -> void:
	if view == CABIN:
		_main.camera.make_current()
		_main.car.set_seen_from_inside(true)
		return
	_camera.position = view[0]
	_camera.fov = view[2]
	_camera.look_at(_main.car.global_transform * view[1])
	_camera.make_current()
	_main.car.set_seen_from_inside(view == DASH)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
