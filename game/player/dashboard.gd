extends Node3D
## Bảng đồng hồ sau vô lăng, vẽ trong game và chiếu lên mặt `Speedo` của model. `show_state` nhận trạng thái của CarSim;
## mọi thứ vẽ ra đều lấy từ các biến `_..` do hàm đó đặt, và `reading()` đọc ngược chính các biến ấy để test so với lõi.
## Không có model thì vẫn tính số nhưng không vẽ.

## Chữ hiện trên bảng, gom một chỗ để sau này dịch.
const TEXT := {
	"speed_unit": "km/h",
	"rpm_unit": "x1000 v/ph",
	"trip": "%s km",
	"empty": "E",
	"full": "F",
	"decimal": ",",
	"off": "Máy tắt",
	"on": "Bật điện",
	"cranking": "Đang đề",
	"stalled": "Chết máy",
}

const SIZE := Vector2i(1024, 450)
const SPEED_MAX := 280.0
const RPM_MAX := 8000.0
const RPM_RED := 6500.0
## Góc kim ở số 0 và quãng quay tới hết thang, rad, tính như Godot 2D (0 là hướng phải, dương là theo chiều kim đồng hồ).
const NEEDLE_ZERO := deg_to_rad(140.0)
const NEEDLE_SWEEP := deg_to_rad(260.0)
## Số tốc độ chỉ nhảy khi lệch quá mức này, để không nhấp nháy giữa hai số khi chạy đều.
const DIGIT_HYSTERESIS := 0.6
## Dưới phần bình này thì vạch xăng đổi màu.
const LOW_FUEL := 0.12
const BRIGHTNESS := 1.3
## Kim nhích ít thì chỉ vẽ lại chừng này lần mỗi giây: mỗi lần vẽ mất khoảng 2 ms CPU. Chữ đổi thì vẽ ngay.
const NEEDLE_FPS := 30.0
## Kim đã lệch quá chừng này so với hình đang hiện (vòng tua lúc sang số) thì cũng vẽ ngay để không giật.
const NEEDLE_JUMP := deg_to_rad(3.0)
## Bật đèn ngoài thì bảng dịu lại, để ban đêm không chói mắt.
const BRIGHTNESS_NIGHT := 0.8
const GEARS := ["P", "R", "N", "D"]
const MANUAL_GEARS := ["R", "N", "1", "2", "3", "4", "5", "6"]

## Từ ghế lái, vành vô lăng che phần trên y 125 và hai góc; dưới y 425 bị mép bảng che. Mọi thứ phải nằm trong khoảng còn lại.
const RPM_DIAL := Vector2(320, 274)
const SPEED_DIAL := Vector2(704, 274)
const RADIUS := 142.0
const FUEL_BAR := Rect2(464, 396, 96, 12)
const SELECTOR_ROW := Vector2(512, 156)
const LAMP_ROW := 98.0
const LAMP_LEFT := Vector2(512, 230)
const LAMP_RIGHT := Vector2(512, 310)

const BACKGROUND := Color("070b12")
const FACE := Color("0d1420")
const WHITE := Color("f4f7fa")
const DIM := Color("8b98a8")
const RED := Color("ff4a3a")
const AMBER := Color("f2a71b")
const GREEN := Color("35e06a")
const BLUE := Color("4b8dff")

## Đèn báo trên bảng: tên trong `CarLights.get_state()`.
const LAMPS := ["turn_left", "turn_right", "hazard", "position", "low", "high", "handbrake"]

const SHADER := "shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D screen : source_color, filter_linear, repeat_disable;
uniform vec3 center;
uniform vec3 right;
uniform vec3 up;
uniform vec2 size;
uniform float brightness;
varying vec2 at;
void vertex() {
	vec3 v = VERTEX - center;
	at = vec2(0.5 + dot(v, right) / size.x, 0.5 - dot(v, up) / size.y);
}
void fragment() {
	// Bảng nhỏ hơn ảnh gốc hai ba lần khi nhìn từ ghế lái, lấy bốn mẫu để chữ không gãy.
	vec2 dx = dFdx(at) * 0.25;
	vec2 dy = dFdy(at) * 0.25;
	vec3 c = texture(screen, at + dx + dy).rgb + texture(screen, at + dx - dy).rgb
		+ texture(screen, at - dx + dy).rgb + texture(screen, at - dx - dy).rgb;
	ALBEDO = c * 0.25 * brightness;
	ALPHA = 1.0;
}"

var _font: Font = load("res://tex/font.ttf")
var _viewport: SubViewport
var _needles: Control

var _speed_angle := NEEDLE_ZERO
var _rpm_angle := NEEDLE_ZERO
var _speed_number := 0
var _selector := "P"
var _gear_text := "P"
var _fuel := 0.0
var _fuel_capacity := 1.0
var _trip_text := ""
## Góc kim tốc độ, vòng tua và mức xăng đang hiện trên hình; lúc được vẽ lần tới, micro giây.
var _drawn := Vector3.INF
var _next_draw := 0
var _manual := false
## Trạng thái máy khi chưa nổ, hiện thay quãng đường; rỗng là máy đang nổ.
var _engine_text := ""
## Đèn báo nào đang sáng, đúng các khóa trong LAMPS.
var _lamps := {}
var _brightness := BRIGHTNESS
var _panels: Array[ShaderMaterial] = []


## `model` là model xe đầy đủ, null khi clone chưa dựng model.
func setup(model: Node3D) -> void:
	if model == null:
		return
	var panel := model.find_child("Speedo", true, false) as MeshInstance3D
	if panel == null:
		push_warning("Model xe thiếu mặt đồng hồ Speedo, chạy lại tools/build_models.sh volvo")
		return
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.disable_3d = true
	_viewport.msaa_2d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	var dials := Control.new()
	_needles = Control.new()
	for c: Control in [dials, _needles]:
		c.size = SIZE
		_viewport.add_child(c)
	dials.draw.connect(_draw_dials.bind(dials))
	_needles.draw.connect(_draw_values)
	for i in panel.mesh.get_surface_count():
		_panels.append(_panel_material(panel.mesh, i))
		panel.set_surface_override_material(i, _panels[-1])


func show_state(state: Dictionary) -> void:
	var speed := absf(state.speed_kmh)
	var texts := _texts()
	_speed_angle = _angle(speed / SPEED_MAX)
	_rpm_angle = _angle(state.rpm / RPM_MAX)
	if absf(speed - _speed_number) > DIGIT_HYSTERESIS:
		_speed_number = roundi(speed)
	_selector = state.selector
	_manual = state.manual
	_engine_text = TEXT.get(state.engine, "")
	_gear_text = ("" if _manual else _selector) + str(state.gear) if state.gear > 0 else _selector
	_fuel = state.fuel_l
	_fuel_capacity = maxf(state.fuel_capacity_l, 0.001)
	_trip_text = TEXT.trip % ("%.1f" % (state.distance_m / 1000.0)).replace(".", TEXT.decimal)
	if texts != _texts() or _needles_due():
		request_redraw()


## Mọi thứ trên bảng phải hiện ngay khi đổi, không chờ nhịp của kim. Thêm chữ hay kiểu vẽ mới thì thêm vào đây.
func _texts() -> Array:
	return [_speed_number, _selector, _gear_text, _trip_text, _engine_text, _manual]


func _shown_now() -> Vector3:
	return Vector3(_speed_angle, _rpm_angle, snappedf(_fuel, 0.05))


func _needles_due() -> bool:
	var now := _shown_now()
	if now == _drawn:
		return false
	# Sớm hơn hạn 4 ms cũng vẽ, để ở 60 FPS nhịp vẽ đều đúng hai khung hình một lần.
	return Time.get_ticks_usec() > _next_draw - 4000 or absf(now.x - _drawn.x) > NEEDLE_JUMP or absf(now.y - _drawn.y) > NEEDLE_JUMP


## Vẽ lại bảng ngay ở khung hình này. Thứ gì phải hiện tức thì (chữ, đèn báo) thì gọi hàm này khi nó đổi.
func request_redraw() -> void:
	var now := Time.get_ticks_usec()
	_drawn = _shown_now()
	_next_draw = clampi(_next_draw, now, now + 4000) + int(1e6 / NEEDLE_FPS)
	if _viewport:
		_needles.queue_redraw()
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## `lights` là trạng thái của `CarLights`; xi nhan ở đó đã nháy sẵn nên đèn báo nháy cùng nhịp với đèn ngoài xe.
func show_lights(lights: Dictionary) -> void:
	var now := {}
	for lamp: String in LAMPS:
		now[lamp] = lights[lamp]
	if now != _lamps:
		_lamps = now
		request_redraw()
	_brightness = BRIGHTNESS_NIGHT if lights.position else BRIGHTNESS
	for m in _panels:
		m.set_shader_parameter("brightness", _brightness)


## Điều người lái đang đọc được trên bảng: kim tính ngược từ góc đang vẽ, chữ là chữ đang vẽ.
func reading() -> Dictionary:
	return {
		"speed_needle_kmh": _value(_speed_angle) * SPEED_MAX,
		"speed_number": _speed_number,
		"rpm_needle": _value(_rpm_angle) * RPM_MAX,
		"selector": _selector,
		"gear_text": _gear_text,
		"fuel_l": _fuel_share() * _fuel_capacity,
		"trip_text": _trip_text,
		"engine_text": _engine_text,
		"lamps": _lamps.duplicate(),
		"brightness": _brightness,
	}


static func _angle(share: float) -> float:
	return NEEDLE_ZERO + clampf(share, 0.0, 1.0) * NEEDLE_SWEEP


static func _value(angle: float) -> float:
	return (angle - NEEDLE_ZERO) / NEEDLE_SWEEP


func _fuel_share() -> float:
	return clampf(_fuel / _fuel_capacity, 0.0, 1.0)


## Chiếu ảnh thẳng lên mặt phẳng của bảng: lấy pháp tuyến và khuôn khổ từ chính lưới, không dùng UV của model.
func _panel_material(mesh: Mesh, surface: int) -> ShaderMaterial:
	var arrays := mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var facing := Vector3.ZERO
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		facing += normals[indices[i]] * (points[indices[i + 1]] - a).cross(points[indices[i + 2]] - a).length()
	facing = facing.normalized()
	var right := Vector3.UP.cross(facing).normalized()
	var up := facing.cross(right)
	var low := Vector2(INF, INF)
	var high := -low
	for p in points:
		var q := Vector2(p.dot(right), p.dot(up))
		low = low.min(q)
		high = high.max(q)
	var middle := (low + high) / 2.0
	var m := ShaderMaterial.new()
	# Vẽ sau tấm kính của model (kính cũng trong suốt): kính phủ một lớp xám làm nền hết tối.
	m.render_priority = 1
	m.shader = Shader.new()
	m.shader.code = SHADER
	m.set_shader_parameter("screen", _viewport.get_texture())
	m.set_shader_parameter("center", right * middle.x + up * middle.y)
	m.set_shader_parameter("right", right)
	m.set_shader_parameter("up", up)
	m.set_shader_parameter("size", high - low)
	m.set_shader_parameter("brightness", BRIGHTNESS)
	return m


## Phần không đổi: mặt số, vạch, chữ số trên thang.
func _draw_dials(c: Control) -> void:
	c.draw_rect(Rect2(Vector2.ZERO, SIZE), BACKGROUND)
	for dial: Vector2 in [RPM_DIAL, SPEED_DIAL]:
		c.draw_circle(dial, RADIUS, FACE)
		c.draw_arc(dial, RADIUS, NEEDLE_ZERO, NEEDLE_ZERO + NEEDLE_SWEEP, 96, DIM, 3, true)
	c.draw_arc(RPM_DIAL, RADIUS - 5, _angle(RPM_RED / RPM_MAX), _angle(1.0), 24, RED, 10, true)
	_draw_scale(c, RPM_DIAL, 8, 2, 1, 1, RPM_RED / RPM_MAX)
	_draw_scale(c, SPEED_DIAL, 14, 2, 2, 20, 2.0)
	_text(c, RPM_DIAL + Vector2(0, 118), TEXT.rpm_unit, 24, DIM)
	_text(c, SPEED_DIAL + Vector2(0, 118), TEXT.speed_unit, 28, DIM)


## `steps` vạch lớn, mỗi khoảng chia `minor`, ghi số ở mỗi `every` vạch lớn, từ `red_from` trở đi tô đỏ.
func _draw_scale(c: Control, dial: Vector2, steps: int, minor: int, every: int, unit: int, red_from: float) -> void:
	for i in steps * minor + 1:
		var share := float(i) / (steps * minor)
		var ray := Vector2.from_angle(_angle(share))
		var major := i % minor == 0
		c.draw_line(dial + ray * RADIUS, dial + ray * (RADIUS - (20 if major else 11)), RED if share >= red_from else WHITE, 5 if major else 3, true)
		if major and (i / minor) % every == 0:
			_text(c, dial + ray * (RADIUS - 39), str(i / minor * unit), 30, WHITE)


func _draw_values() -> void:
	var c := _needles
	_draw_needle(RPM_DIAL, _rpm_angle)
	_draw_needle(SPEED_DIAL, _speed_angle)
	_text(c, SPEED_DIAL, str(_speed_number), 64, WHITE)
	_text(c, RPM_DIAL, _gear_text, 64, WHITE)
	var row := MANUAL_GEARS if _manual else GEARS
	# Ở S, M thì ô D đổi thành chữ đó; hàng số sàn dài hơn nên chữ nhỏ và khít hơn.
	var now := _gear_text if _manual else _selector
	for i in row.size():
		var mark: String = now if row[i] == "D" and now in ["S", "M"] else row[i]
		_text(c, SELECTOR_ROW + Vector2((i - (row.size() - 1) / 2.0) * (20 if _manual else 29), 0), mark, 24 if _manual else 28, AMBER if mark == now else DIM)
	var low := _fuel_share() < LOW_FUEL
	c.draw_rect(FUEL_BAR, Color(DIM, 0.35))
	c.draw_rect(Rect2(FUEL_BAR.position, Vector2(FUEL_BAR.size.x * _fuel_share(), FUEL_BAR.size.y)), AMBER if low else WHITE)
	_text(c, FUEL_BAR.position + Vector2(-16, 6), TEXT.empty, 24, AMBER if low else DIM)
	_text(c, FUEL_BAR.position + Vector2(FUEL_BAR.size.x + 16, 6), TEXT.full, 24, DIM)
	_text(c, Vector2(512, 374), _trip_text if _engine_text == "" else _engine_text, 26, WHITE if _engine_text == "" else AMBER)
	_draw_lamps(c)


## Hàng đèn báo ở mép trên; đèn tắt thì không vẽ, như xe thật.
func _draw_lamps(c: Control) -> void:
	for side: float in [-1.0, 1.0]:
		if _lamps.get("turn_left" if side < 0.0 else "turn_right", false):
			var at := Vector2(512 + side * 150, LAMP_ROW)
			c.draw_colored_polygon(PackedVector2Array([at + Vector2(24 * side, 0), at + Vector2(0, -22), at + Vector2(0, -10), at + Vector2(-22 * side, -10),
				at + Vector2(-22 * side, 10), at + Vector2(0, 10), at + Vector2(0, 22)]), GREEN)
	if _lamps.get("hazard", false):
		var at := Vector2(512, LAMP_ROW)
		c.draw_polyline(PackedVector2Array([at + Vector2(0, -20), at + Vector2(24, 18), at + Vector2(-24, 18), at + Vector2(0, -20), at + Vector2(24, 18)]), RED, 5, true)
		c.draw_polyline(PackedVector2Array([at + Vector2(0, -4), at + Vector2(9, 11), at + Vector2(-9, 11), at + Vector2(0, -4), at + Vector2(9, 11)]), RED, 3, true)
	# Pha: tia ngang màu xanh dương; cốt: tia chúc xuống màu xanh lá; đèn vị trí: hai bóng quay lưng nhau.
	if _lamps.get("high", false):
		_draw_beam(c, Vector2(LAMP_LEFT.x, LAMP_LEFT.y), BLUE, 0.0)
	elif _lamps.get("low", false):
		_draw_beam(c, Vector2(LAMP_LEFT.x, LAMP_LEFT.y), GREEN, 7.0)
	elif _lamps.get("position", false):
		for side: float in [-1.0, 1.0]:
			var at := LAMP_LEFT + Vector2(side * 7, 0)
			c.draw_arc(at, 9, -PI / 2 if side > 0 else PI / 2, PI / 2 if side > 0 else PI * 1.5, 12, GREEN, 4, true)
			for i in 3:
				var ray := Vector2(side, (i - 1) * 0.6).normalized()
				c.draw_line(at + ray * 14, at + ray * 23, GREEN, 3, true)
	if _lamps.get("handbrake", false):
		c.draw_arc(LAMP_RIGHT, 15, 0, TAU, 32, RED, 4, true)
		c.draw_arc(LAMP_RIGHT, 23, -0.8, 0.8, 12, RED, 4, true)
		c.draw_arc(LAMP_RIGHT, 23, PI - 0.8, PI + 0.8, 12, RED, 4, true)
		_text(c, LAMP_RIGHT, "P", 24, RED)


func _draw_beam(c: Control, at: Vector2, color: Color, drop: float) -> void:
	c.draw_arc(at + Vector2(4, 0), 17, -PI / 2, PI / 2, 16, color, 5, true)
	c.draw_line(at + Vector2(4, -17), at + Vector2(4, 17), color, 5, true)
	for i in 4:
		var y := (i - 1.5) * 10.0
		c.draw_line(at + Vector2(-5, y), at + Vector2(-26, y + drop), color, 4, true)


## Kim chỉ vẽ ở vành ngoài, giữa mặt số để dành cho chữ số lớn.
func _draw_needle(dial: Vector2, angle: float) -> void:
	var ray := Vector2.from_angle(angle)
	var side := ray.orthogonal()
	var root := dial + ray * (RADIUS * 0.46)
	_needles.draw_colored_polygon(PackedVector2Array([root + side * 8, dial + ray * (RADIUS - 4) + side * 3, dial + ray * (RADIUS - 4) - side * 3, root - side * 8]), RED)


## Chữ canh giữa quanh điểm `at`.
func _text(c: Control, at: Vector2, text: String, size: int, color: Color) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	c.draw_string(_font, at + Vector2(-width / 2, size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
