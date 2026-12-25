extends Node3D
## Một bài đang tập trên cảnh chơi: đặt xe, hỏi lõi (`CarSmlLesson`) mỗi khung hình, hiện bước hướng dẫn và khung của ô đích, làm đổ cọc bị
## chạm. ui/shell.gd tạo node này làm con của cảnh chơi, gọi `begin`, nghe `finished`, và gọi `leave` trước khi bỏ.
##
## Tập lại là `world.restart()` như phím về điểm đầu: xe về chỗ của bài ngay, cảnh không dựng lại.

signal finished

const Hint := preload("res://ui/hint.gd")
const KeyGuide := preload("res://ui/key_guide.gd")
const Texts := preload("res://ui/texts.gd")
const GearboxSetup := preload("res://player/gearbox_setup.gd")
const Mat := preload("res://world/materials.gd")
const Progress := preload("res://lessons/progress.gd")

## Có kết quả rồi thì chờ chừng này giây mới báo, để thấy cọc đổ và xe đứng ở đâu.
const SHOW_AFTER := 0.9
## Khung hướng dẫn: rộng và chỗ giữa theo chiều ngang màn hình. Lệch trái để không che gương trong, thứ phải nhìn khi lùi.
const GUIDE_WIDTH := 880.0
const GUIDE_CENTER := 0.42
const TARGET := Color(0.1, 0.95, 0.35)
const FAULT := Color(1.0, 0.12, 0.08)
## Khung ô đích: rộng, cao hơn mặt đường, và khúc ngắn để theo mặt dốc, m.
const FRAME_WIDTH := 0.14
const FRAME_LIFT := 0.03
const FRAME_STEP := 1.0

var id := ""
## "" là đang tập, rồi "passed" hoặc "failed".
var result := ""
## Vì sao trượt, xem `CarSmlLesson.fault`.
var fault := {}

var _world: Node3D
var _core: Object
var _setup := {}
var _guide := Hint.new()
var _frame := MeshInstance3D.new()
var _framed := ""
var _pin := MeshInstance3D.new()
var _wait := 0.0


## Mọi bài trong `data/lessons/`, xem `CarSmlLesson.list`.
static func all() -> Array:
	return ClassDB.instantiate("CarSmlLesson").call("list") if ClassDB.class_exists("CarSmlLesson") else []


## Bài sau bài `lesson_id`, rỗng là hết. Bài có lỗi dữ liệu thì bỏ qua.
static func after(lesson_id: String) -> Dictionary:
	var list := all().filter(func(l: Dictionary) -> bool: return not l.has("error"))
	for i in list.size() - 1:
		if list[i].id == lesson_id:
			return list[i + 1]
	return {}


func _init(world: Node3D, lesson_id: String) -> void:
	_world = world
	id = lesson_id
	name = "Lesson"
	# Sau xe, để xét đúng chỗ xe của khung hình này.
	process_priority = 1


## Mở bài và đặt xe vào chỗ. Trả nội dung lỗi, rỗng là được.
func begin() -> String:
	_core = ClassDB.instantiate("CarSmlLesson")
	var list := all().filter(func(l: Dictionary) -> bool: return l.id == id and not l.has("error"))
	var vehicle: String = GearboxSetup.VEHICLES["manual" if not list.is_empty() and list[0].manual else "auto"]
	var error: String = _core.call("open", _world.path.net, id, vehicle)
	if error != "":
		return error
	_setup = _core.call("setup")
	# Sân tập không có đích, không có đường để chỉ: phần theo dõi tuyến và GPS đứng yên.
	_world.set_process(false)
	_world.gps.power = false
	_world.gps.refresh(1.0)
	_world.hud.show_banner("")
	add_child(_guide)
	var label := _guide.label
	label.anchor_left = GUIDE_CENTER
	label.anchor_right = GUIDE_CENTER
	label.anchor_top = 0.04
	label.anchor_bottom = 0.04
	label.custom_minimum_size.x = GUIDE_WIDTH
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_frame.material_override = _glow(TARGET)
	_frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_frame)
	_pin.mesh = Mat.cylinder(0.0, 0.16, 0.8, _glow(FAULT), 12)
	_pin.visible = false
	add_child(_pin)
	_world.restarted.connect(_start_over)
	Settings.changed.connect(_on_setting_changed)
	_start(_setup.spawn)
	return ""


## Trả xe và cảnh về như lúc lái thường, theo Cài đặt của người chơi.
func leave() -> void:
	if _setup.is_empty():
		return
	_world.restarted.disconnect(_start_over)
	Settings.changed.disconnect(_on_setting_changed)
	if _world.yard:
		_world.yard.stand_up()
	_world.gps.power = true
	_world.set_process(true)
	_world.keyboard.gear_assist = Settings.value("gear_assist")
	_world.car.use_vehicle(GearboxSetup.vehicle())
	for child in _world.car.get_children():
		if child is GearboxSetup:
			child.apply_aids()


func seconds() -> float:
	return _core.call("seconds")


## Câu của bước đang làm, đã thay tên phím.
func guide_text() -> String:
	var step: Dictionary = _core.call("step")
	return (Texts.t("lesson_step") % [step.index + 1, step.count]) + "   " + with_keys(step.text)


## Thay `{hành động}` bằng tên phím hay nút đang gán.
static func with_keys(text: String) -> String:
	var keys := {}
	for action in KeyGuide.actions():
		if "{%s}" % action in text:
			keys[action] = KeyGuide.keys_of(action)[0]
	return text.format(keys)


## Một câu nói vì sao trượt và ở đâu.
static func fault_text(f: Dictionary) -> String:
	var part: String = Texts.t("part_" + f.part) if f.part != "" else ""
	var says: String = Texts.t("fault_" + f.kind)
	match f.kind:
		"touch_cone", "touch_line", "hit":
			return says % [part, f.object]
		"rollback", "stalls", "direction_changes":
			return says % [ceili(f.value), roundi(f.limit)]
		"time":
			return says % roundi(f.limit)
		"not_inside":
			return says % [part, f.object, ceili(f.value)]
		"crooked":
			return says % [ceili(f.value), f.object, roundi(f.limit)]
		"wrong_order":
			return Texts.t("fault_wrong_order_gate") if f.is_gate else says % f.object
	return says


func _start_over() -> void:
	_core.call("restart")
	_start(_setup.restart)


func _start(at: Transform3D) -> void:
	result = ""
	fault = {}
	_pin.visible = false
	var car: Node3D = _world.car
	_world.keyboard.release()
	car.use_vehicle(GearboxSetup.VEHICLES["manual" if _setup.manual else "auto"])
	# Lõi đặt xe xuống với máy nổ sẵn chỉ khi có `auto_start`; đặt xong thì trả về đúng hỗ trợ của bài.
	car.set_aids(_setup.aids.merged({"auto_start": _setup.engine_running}, true))
	car.reset(at)
	car.set_aids(_setup.aids)
	# Bài dạy tự vào số. Để hỗ trợ này bật thì giữ phanh lúc đứng yên là xe tự vào R, và lúc lùi phím phanh thành phím ga.
	_world.keyboard.gear_assist = false
	_world.camera.snap()
	_world.yard.stand_up()
	_show()


func _process(delta: float) -> void:
	if result != "":
		_wait -= delta
		if _wait <= 0.0 and _wait > -INF:
			_wait = -INF
			finished.emit()
		return
	var car: Node3D = _world.car
	result = _core.call("advance", car._sim, 1.0 if car.lights.state.handbrake and not car.state.parking_brake else 0.0, delta)
	for i: int in _core.call("cones_hit"):
		if not _world.yard.is_down(i):
			_world.yard.topple(i, _world.yard.cones[i].position - car.position)
	_show()
	if result == "running":
		result = ""
		return
	_wait = SHOW_AFTER
	if result == "passed":
		Progress.mark_passed(id)
	else:
		fault = _core.call("fault")
		_pin.visible = true
		_pin.position = fault.at + Vector3.UP * 1.3


func _show() -> void:
	_guide.show_hint(guide_text())
	var target: String = _core.call("target")
	if target != _framed:
		_framed = target
		_frame.mesh = _outline(_world.yard.stalls[target]) if target != "" else null


## Khung chữ nhật quanh ô, áp theo mặt đường.
func _outline(stall: Dictionary) -> ArrayMesh:
	var half: Vector2 = stall.size / 2.0
	var corners := [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var ground := func(p: Vector2) -> Vector3:
		var at: Vector3 = stall.transform * Vector3(p.x, 0, p.y)
		at.y = _world.path.net.call("ground_height", at) + FRAME_LIFT
		return at
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var ahead := (b - a).normalized()
		var side := Vector2(-ahead.y, ahead.x) * FRAME_WIDTH / 2
		a -= ahead * FRAME_WIDTH / 2
		b += ahead * FRAME_WIDTH / 2
		var n := ceili(a.distance_to(b) / FRAME_STEP)
		for j in n:
			var p := a.lerp(b, float(j) / n)
			var q := a.lerp(b, float(j + 1) / n)
			for corner: Vector2 in [p - side, q - side, q + side, p - side, q + side, p + side]:
				st.add_vertex(ground.call(corner))
	return st.commit()


static func _glow(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Bài quyết định hộp số và hỗ trợ: người chơi đổi trong Cài đặt thì chỉ có tác dụng khi rời bài. Đổi hộp số là xe bị nạp lại, nên tập lại.
func _on_setting_changed(key: String) -> void:
	if key == "gearbox":
		_world.restart()
	elif key == "gear_assist":
		_world.keyboard.gear_assist = false
	elif GearboxSetup.AIDS.has(key):
		_world.car.set_aids(_setup.aids)
