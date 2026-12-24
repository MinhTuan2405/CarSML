extends "res://dev/test_steps.gd"
## Test đèn trong cảnh chơi: bật từng công tắc thì đúng nguồn sáng, đúng vật liệu, đúng đèn báo trên bảng đồng hồ, và chỉ những thứ đó;
## xi nhan nháy đúng nhịp, tự trả sau khi cua; tiếng tích tắc khớp số lần nháy. Clone chưa có model thì bỏ phần vật liệu và cần gạt.

const Main := preload("res://main.tscn")
const Lights := preload("res://player/lights.gd")

## [tên, công tắc bấm, điều khiển giữ, số, đèn phải sáng]. Mỗi dòng bắt đầu từ lúc mọi thứ tắt.
const CASES := [
	["all_off", [], {}, "P", ["daylight"]],
	["position", ["headlamps"], {}, "P", ["position"]],
	["low", ["headlamps", "headlamps"], {}, "P", ["position", "low"]],
	["high", ["high"], {}, "P", ["position", "low", "high"]],
	["flash", [], {"flash": true}, "P", ["daylight", "high"]],
	["brake", [], {"brake": 0.5}, "P", ["daylight", "brake"]],
	["reverse", [], {}, "R", ["daylight", "reverse"]],
	["handbrake", [], {"handbrake": 1.0}, "P", ["daylight", "handbrake"]],
	["turn_left", ["turn_left"], {}, "P", ["daylight", "turn_left"]],
	["turn_right", ["turn_right"], {}, "P", ["daylight", "turn_right"]],
	["hazard", ["hazard"], {}, "P", ["daylight", "turn_left", "turn_right", "hazard"]],
	["horn", [], {"horn": true}, "P", ["daylight", "horn"]],
]


## Bộ lái giữ nguyên điều được giao; `presses` chỉ gửi một lần.
class Hands:
	var held := {}
	var presses := []

	func drive(_car: Node3D, _delta: float) -> Dictionary:
		var c := {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 0.0, "gear": "", "presses": presses}
		presses = []
		c.merge(held, true)
		return c


var _main: Node3D
var _car: Node3D
var _hands := Hands.new()


func _ready() -> void:
	_main = Main.instantiate()
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
	_car = _main.car
	_car.driver = _hands
	print("[DRIVE] model xe: %s" % ("có" if _car.model else "không có, bỏ phần vật liệu"))
	await frames(5)
	for c: Array in CASES:
		await _check_case(c)
	await _check_blink()
	await _check_self_cancel()
	await _check_wipers()
	_check_night()
	finish()


func _check_case(c: Array) -> void:
	await _all_off()
	if c[3] != _car.state.selector:
		_hands.held = {"brake": 1.0}
		await seconds(0.5)
		_car.get("_sim").call("request_gear", c[3])
	_hands.held = c[2]
	_hands.presses = c[1].duplicate()
	await frames(3)
	var on: Array = c[4]
	var state: Dictionary = _car.lights.state
	check(c[0] + "_state", state.keys().filter(func(k: String) -> bool: return state[k] is bool and state[k]), _in_order(state.keys(), on))
	var lamps: Dictionary = _car.dashboard.reading().lamps
	check(c[0] + "_telltales", lamps.keys().filter(func(k: String) -> bool: return lamps[k]), _in_order(lamps.keys(), on))
	var beams: Array = _car.lights.beams
	var shines := "low" in on or "high" in on
	check(c[0] + "_beams", beams.map(func(b: SpotLight3D) -> bool: return b.is_visible_in_tree() and b.light_energy > 0.0), [shines, shines])
	if shines:
		var kind := "high" if "high" in on else "low"
		check(c[0] + "_beam_reach", beams[0].spot_range, Lights.BEAMS[kind].reach)
	check(c[0] + "_rear_glow", _car.lights.rear_glow.visible, "position" in on or "brake" in on)
	check(c[0] + "_reverse_beam", _car.lights.reverse_beam.visible, "reverse" in on)
	check(c[0] + "_horn_sound", _car.control_audio.horn_level > 0.5, "horn" in on)
	if _car.model == null:
		return
	# Vật liệu nào có nguồn đang bật thì phát sáng, không thì tối hẳn. Đọc từ chính lưới của xe.
	var wrong := []
	var seen := {}
	for m: MeshInstance3D in _car.model.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var material := m.get_active_material(i) as StandardMaterial3D
			if material and Lights.LAMPS.has(material.resource_name):
				var lamp := material.resource_name
				seen[lamp] = true
				var wanted: bool = Lights.LAMPS[lamp][1].keys().any(func(k: String) -> bool: return k in on)
				if wanted != (material.emission_energy_multiplier > 0.0 and material.emission_enabled):
					wrong.append(lamp)
	check(c[0] + "_materials", [wrong, seen.size()], [[], Lights.LAMPS.size()])


func _in_order(all: Array, some: Array) -> Array:
	return all.filter(func(k: String) -> bool: return k in some)


func _all_off() -> void:
	_hands.held = {}
	for i in 4:
		var s: Dictionary = _car.lights.state
		if s.headlamps != "off":
			_hands.presses.append("headlamps")
		if s.hazard:
			_hands.presses.append("hazard")
		if s.turn != "":
			_hands.presses.append("turn_" + s.turn)
		await frames(2)
	_main.restart()
	await frames(20)


## Đếm trên bảng đồng hồ trong 10 giây: 1,5 Hz là 15 lần, và mỗi lần đổi phải có đúng một tiếng.
func _check_blink() -> void:
	await _all_off()
	var played: int = _car.control_audio.clicks_played
	_hands.presses = ["turn_left"]
	var flashes := 0
	var before := false
	var apart := 0
	for i in 600:
		await frames(1)
		var shown: bool = _car.dashboard.reading().lamps.turn_left
		flashes += int(shown and not before)
		before = shown
		if _car.model and shown != (_car.lights.materials.Lamp_Turn_L.emission_energy_multiplier > 0.0):
			apart += 1
	check("blinks_15_times_in_10_s", absi(flashes - 15) <= 1, true)
	check("telltale_in_step_with_lamp", apart, 0)
	var clicks: int = _car.control_audio.clicks_played - played
	check("one_click_per_change", absi(clicks - flashes * 2) <= 1, true)


func _check_self_cancel() -> void:
	for side: Array in [["left", -1.0], ["right", 1.0]]:
		await _all_off()
		_hands.presses = ["turn_" + side[0]]
		await seconds(0.5)
		_hands.held = {"steer": 0.03 * side[1]}
		await seconds(1.0)
		_hands.held = {}
		await seconds(1.0)
		check("lane_change_keeps_%s" % side[0], _car.lights.state.turn, side[0])
		_hands.held = {"steer": 0.5 * side[1]}
		await seconds(1.5)
		check("still_on_in_%s_corner" % side[0], _car.lights.state.turn, side[0])
		_hands.held = {}
		await seconds(2.0)
		check("cancels_after_%s_corner" % side[0], [_car.lights.state.turn, _car.dashboard.reading().lamps["turn_" + side[0]]], ["", false])


func _check_wipers() -> void:
	await _all_off()
	var strokes: int = _car.control_audio.strokes_played
	_hands.presses = ["wiper", "wiper"]
	await frames(2)
	check("wiper_slow", _car.lights.state.wiper_mode, "slow")
	var top := 0.0
	var farthest := {}
	var rest := {}
	for part: String in ["WiperL", "WiperR"]:
		if _car.model:
			rest[part] = _car.model.find_child(part, true, false).quaternion
			farthest[part] = 0.0
	for i in 480:
		await frames(1)
		top = maxf(top, _car.lights.state.wiper)
		for part: String in rest:
			farthest[part] = maxf(farthest[part], rad_to_deg(rest[part].angle_to(_car.model.find_child(part, true, false).quaternion)))
	check("wiper_full_sweep", top > 0.99, true)
	# 45 lượt đi về mỗi phút là 12 lượt đi hoặc về trong 8 giây.
	check("wiper_sound_per_stroke", absi(_car.control_audio.strokes_played - strokes - 12) <= 1, true)
	if _car.model:
		print("[DRIVE] cần gạt quét nhiều nhất %s độ" % farthest)
		check("both_wipers_sweep", farthest.values().all(func(a: float) -> bool: return a > 60.0 and a < 100.0), true)
	_hands.presses = ["wiper", "wiper"]
	await seconds(2.0)
	check("wiper_parks", [_car.lights.state.wiper_mode, _car.lights.state.wiper], ["off", 0.0])


func _check_night() -> void:
	var world: Node3D = _main.surroundings
	check("day_by_default", world.sun.light_energy > 1.0, "--night" not in OS.get_cmdline_user_args())
	world.set_night(true)
	check("night_is_dark", world.sun.light_energy < 0.1 and world.environment.background_energy_multiplier < 0.1, true)
	world.set_night(false)
	check("day_comes_back", is_equal_approx(world.sun.light_energy, world.SUN_ENERGY) and world.environment.background_energy_multiplier == 1.0, true)
