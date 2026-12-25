extends "res://dev/test_steps.gd"
## Bảo vệ: V04-11 "thẻ phím tự mờ đi sau khi đã lái và hiện lại khi cần; HUD hiện giới hạn tốc độ của đoạn đang đi và các cảnh báo đang xảy ra, lấy
## từ trạng thái thật; ở ghế lái không lặp lại táp-lô và GPS; một phím bật tắt cả HUD".
## Trên tuyến đang chơi, không có xe khác. Không cần game/models.

const Main := preload("res://main.tscn")
const NetPilot := preload("res://dev/net_pilot.gd")
const Keys := preload("res://ui/hud_keys.gd")
const Gamepad := preload("res://input/gamepad.gd")

## Đo ở hai bên chỗ đổi giới hạn, cách chừng này mét.
const BESIDE := 6.0
## HUD hỏi mạng đường 10 lần mỗi giây, cộng một khung hình.
const LATE := 0.12

var _main: Node3D
var _hud: CanvasLayer
var _path: RefCounted


## Như lái không giữ giới hạn: chạy thẳng theo làn tới tốc độ này.
class Fast extends "res://dev/net_pilot.gd":
	func _wanted_speed() -> float:
		return top_kmh / 3.6


func _ready() -> void:
	# Headless mở cửa sổ rất nhỏ; đặt cỡ và cách co như Settings.start để đo được chỗ của từng phần.
	var window := get_window()
	window.size = Settings.UI_SIZE
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Settings.UI_SIZE
	_main = Main.instantiate()
	add_child(_main)
	check("scene_opens", _main.error, "")
	if failures:
		finish()
		return
	_main.process_mode = Node.PROCESS_MODE_PAUSABLE
	_main.traffic.amount = 0
	_main.traffic.restart()
	_hud = _main.hud
	_path = _main.path
	await _check_limits()
	await _check_limit_while_driving()
	await _check_warnings()
	await _check_keys()
	await _check_switch()
	finish()


## `scene` false: chỉ đặt xe lên mạng đường, không dựng cảnh quanh đó.
func _put(s: float, scene := true) -> void:
	var here: Vector3 = _path.at(s, _path.drive_x(s))
	if scene:
		_main.stream.settle(here)
	_main.car.driver = null
	_main.car._sim.call("set_input", 0.0, 1.0, 0.0, 0.0)
	_main.car.reset(Transform3D(Basis.looking_at((_path.at(s + 2.0, _path.drive_x(s + 2.0)) - here) * Vector3(1, 0, 1)), here))
	_main.place.x = s
	_main._track()


func _changes() -> Array:
	var out := []
	var s: float = _path.start + 1.0
	while s < _path.finish:
		if _path.speed_limit(s) != _path.speed_limit(s - 1.0):
			out.append(s)
		s += 1.0
	return out


func _check_limits() -> void:
	var seen := []
	var expected := []
	# Giới hạn đọc từ mạng đường, không từ cảnh: ngừng tải cảnh thì bài bớt nửa thời gian CPU.
	_main.stream.set_process(false)
	for at: float in _changes():
		for side: float in [-BESIDE, BESIDE]:
			_put(at + side, false)
			await frames(8)
			seen.append(_hud.limit.kmh)
			expected.append(roundi(_path.speed_limit(at + side)))
	print("[DRIVE] %d chỗ đổi giới hạn trên tuyến" % (seen.size() / 2))
	check("route_has_several_limits", expected.max() > 80 and expected.min() < 60, true)
	check("limit_on_both_sides_of_every_change", seen, expected)
	_main.car.reset(Transform3D(Basis.IDENTITY, _path.at(200.0, 0.0) + Vector3(3000, 0, 3000)))
	await frames(8)
	check("no_limit_off_the_road", _hud.limit.visible, false)
	_main.stream.set_process(true)


## Chạy qua chỗ đổi đầu tiên ngoài nút giao: biển trên HUD đổi trong một nhịp hỏi.
func _check_limit_while_driving() -> void:
	var at: float = _changes().filter(func(s: float) -> bool: return _path.net.call("locate", _path.at(s, _path.drive_x(s)), _path.heading(s)).junction == "")[0]
	_put(at - 60.0)
	_main.car.driver = NetPilot.new(_path, at - 60.0)
	await frames(8)
	var before: int = _hud.limit.kmh
	check("change_is_reached", await wait_for(func() -> bool: return _hud.limit.kmh != before, 30.0), true)
	var late: float = _path.locate(_main.car.position, at).x - at
	var speed: float = _main.car.state.speed
	print("[DRIVE] %d thành %d km/h, sau chỗ đổi %.2f m, xe chạy %.1f m/s" % [before, _hud.limit.kmh, late, speed])
	# Lý trình của tuyến lấy mẫu mỗi mét nên chỗ đổi biết sai tới 1 m.
	check("limit_changes_when_the_car_crosses", late > -1.0 and late < speed * LATE + 1.0, true)


func _check_warnings() -> void:
	var s: float = _path.starts[_path.segments.find("duong_ngoai")] + 60.0
	_put(s)
	await frames(8)
	check("nothing_wrong_nothing_shown", _hud.warnings.active(), [])
	key(KEY_SPACE, true)
	_main.car.driver = _main.keyboard
	await seconds(0.3)
	check("handbrake_while_parked_is_fine", _hud.warnings.active(), [])
	key(KEY_SPACE, false)
	var pilot := Fast.new(_path, s)
	pilot.top_kmh = 75.0
	_main.car.driver = pilot
	var early := [false]
	var watch := func() -> bool:
		early[0] = early[0] or (_main.car.dashboard.reading().speed_number < _hud.limit.kmh - 1 and "speeding" in _hud.warnings.active())
		return "speeding" in _hud.warnings.active()
	check("speeding_is_shown", await wait_for(watch, 25.0), true)
	check("speeding_not_before_the_limit", early[0], false)
	check("cabin_does_not_repeat_the_dash", [_hud.drive.visible, _hud.nav.visible, _hud.limit.visible], [false, false, true])
	_main.car.driver = _main.keyboard
	key(KEY_SPACE, true)
	await seconds(0.3)
	check("handbrake_while_moving_is_shown", "handbrake" in _hud.warnings.active(), true)
	check("speeding_ends", await wait_for(func() -> bool: return not "speeding" in _hud.warnings.active(), 10.0), true)
	key(KEY_SPACE, false)
	await seconds(0.3)
	check("handbrake_ends", _hud.warnings.active(), [])
	_put(s)
	_main.car.driver = _main.keyboard
	_main.surroundings.set_night(true)
	await seconds(0.2)
	var steps := [_hud.warnings.active()]
	for i in 2:
		await tap(KEY_L)
		await seconds(0.2)
		steps.append(_hud.warnings.active())
	check("dark_without_low_beam", steps, [["lamps_off"], ["lamps_off"], []])
	await tap(KEY_L)
	_main.surroundings.set_night(false)
	await seconds(0.2)
	check("daylight_needs_no_lamps", _hud.warnings.active(), [])


func _check_keys() -> void:
	var keys: Control = _hud.keys
	keys.bring_back()
	var s: float = _path.starts[_path.segments.find("duong_ngoai")] + 60.0
	_put(s)
	await seconds(2.0)
	check("keys_stay_while_parked", keys.is_visible_in_tree() and keys.modulate.a == 1.0, true)
	var pilot := NetPilot.new(_path, s)
	pilot.top_kmh = 30.0
	_main.car.driver = pilot
	await seconds(Keys.FADE_AFTER / 2)
	check("keys_stay_at_first", keys.modulate.a, 1.0)
	check("keys_fade_after_driving", await wait_for(func() -> bool: return not keys.visible, Keys.FADE_AFTER + Keys.FADE_SECONDS), true)
	_put(s)
	await seconds(1.0)
	# Phần còn lại của thời gian đứng yên thì tua, không chờ thật.
	keys.advance(Keys.SHOW_AFTER - 5.0, 0.0)
	check("keys_stay_away_at_a_red_light", keys.visible, false)
	keys.advance(5.0, 0.0)
	check("keys_return_after_a_long_stop", keys.visible and keys.modulate.a == 1.0, true)
	var hide := func() -> void:
		keys.advance(Keys.FADE_AFTER, 30.0)
		keys.advance(Keys.FADE_SECONDS, 30.0)
	hide.call()
	check("keys_hidden_before_pause", keys.visible, false)
	get_tree().paused = true
	await frames(3)
	get_tree().paused = false
	await frames(2)
	check("keys_return_after_pause", keys.visible, true)
	hide.call()
	Gamepad.in_use = true
	await frames(2)
	check("keys_return_for_a_new_device", [keys.visible, keys.text().begins_with("RT LT")], [true, true])
	Gamepad.in_use = false
	await frames(2)


func _check_switch() -> void:
	_main.car.driver = _main.keyboard
	_main.camera.switch()
	await seconds(1.0)
	_hud.show_banner("Đã đến điểm cuối")
	var parts := {"limit": _hud.limit, "drive": _hud.drive, "nav": _hud.nav, "keys": _hud.keys}
	var showing := func() -> Array: return parts.keys().filter(func(p: String) -> bool: return parts[p].is_visible_in_tree())
	check("all_parts_show_behind_the_car", showing.call(), parts.keys())
	await _check_places(parts)
	await tap(KEY_TAB)
	check("tab_hides_everything", [showing.call(), _hud.warnings.is_visible_in_tree()], [[], false])
	check("banner_and_hint_stay", [_hud._banner.is_visible_in_tree(), _main.hint.label.visible, _main.hint.label.text], [true, true, "Đã tắt HUD. Nhấn Tab để bật lại"])
	check("switch_is_a_setting", Settings.value("hud"), false)
	await tap(KEY_TAB)
	check("tab_brings_it_back", showing.call(), parts.keys())
	_hud.show_banner("")


## Trường hợp chật nhất: mọi cảnh báo, chữ "Chết máy", thẻ của số sàn. Không đè nhau, không ra ngoài, không vào vùng giữa màn hình.
func _check_places(parts: Dictionary) -> void:
	_hud.set_process(false)
	for chip: Control in _hud.warnings.chips.values():
		chip.visible = true
	_hud.engine.visible = true
	_hud.engine.text = "Chết máy"
	for pad: bool in [false, true]:
		Gamepad.in_use = pad
		_hud.keys.show_for(true)
		await frames(3)
		var boxes := {}
		for p: String in parts:
			boxes[p] = parts[p].get_global_rect()
		for chip: String in _hud.warnings.chips:
			boxes[chip] = _hud.warnings.chips[chip].get_global_rect()
		var screen: Rect2 = _hud.get_viewport().get_visible_rect()
		# Một nửa rộng, hai phần ba cao ở giữa: chỗ nhìn đường.
		var road := Rect2(screen.size * Vector2(0.25, 0.0), screen.size * Vector2(0.5, 0.66))
		check("screen_is_full_size", screen.size, Vector2(Settings.UI_SIZE))
		var bad := []
		for a: String in boxes:
			if not screen.encloses(boxes[a]) or road.intersects(boxes[a]):
				bad.append([a, boxes[a]])
			for b: String in boxes:
				if a < b and boxes[a].intersects(boxes[b]):
					bad.append([a, b])
		check("parts_keep_apart_pad_%s" % pad, bad, [])
	Gamepad.in_use = false
	_hud.set_process(true)
	await frames(8)
