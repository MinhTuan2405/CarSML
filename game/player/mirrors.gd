extends Node3D
## Ba gương chiếu hậu. Mỗi gương là một SubViewport vẽ cảnh thật phía sau, hiện lên đúng mặt kính GlassL, GlassR, GlassC
## của model xe.
##
## Để nhẹ: mỗi khung hình chỉ vẽ lại một gương, luân phiên; độ phân giải vừa đủ cho cỡ gương trên màn hình; camera gương
## thấy bản xe rút gọn, bỏ chi tiết nhỏ và hiệu ứng màn hình.

const Layers := preload("res://world/layers.gd")
const Seat := preload("res://player/seat.gd")

## Hướng chỉnh gương, cho xe sedan_d. eye: vị trí camera so với gốc xe; yaw dương quay sang trái xe, pitch dương ngửa lên,
## tính từ hướng nhìn thẳng ra sau; người chơi chỉnh thêm quanh hướng này, xem player/seat.gd. fov: góc mở dọc, độ. Gương ngoài là gương cầu lồi nên mở rộng hơn gương phẳng.
const SETUP := {
	"GlassL": {"eye": Vector3(-1.0, 1.05, -0.5), "yaw": 7.0, "pitch": -3.0, "fov": 21.0, "width": 416},
	"GlassR": {"eye": Vector3(1.0, 1.05, -0.5), "yaw": -7.0, "pitch": -3.0, "fov": 21.0, "width": 416},
	"GlassC": {"eye": Vector3(0.0, 1.25, 2.5), "yaw": 0.0, "pitch": -2.0, "fov": 13.0, "width": 640},
}
const FAR := 1500.0

const SHADER := "shader_type spatial;
render_mode unshaded;
uniform sampler2D view : source_color, filter_linear_mipmap;
void fragment() {
	// Lật ngang: gương đảo trái phải so với camera nhìn ra sau.
	ALBEDO = texture(view, vec2(1.0 - UV.x, UV.y)).rgb * 0.85;
}"

## Đang vẽ thì mỗi gương được cập nhật một lần sau chừng này khung hình.
var period := 3
var viewports: Array[SubViewport] = []
## Số lần đã vẽ gương, cho phần đo FPS.
var renders := 0

## Hướng gương người chơi đã chỉnh; ui/shell.gd gán bản có lưu file.
var seat := Seat.new()

var _car: Node3D
var _quality := {}
var _cameras: Array[Camera3D] = []
var _turn := 0


func setup(car: Node3D, environment: Environment) -> void:
	_car = car
	if car.model == null:
		return
	var shader := Shader.new()
	shader.code = SHADER
	for part: String in SETUP:
		var glass: MeshInstance3D = car.model.find_child(part, true, false)
		if glass == null:
			push_warning("Model xe thiếu mặt gương %s, chạy lại tools/build_models.sh player" % part)
			continue
		var s: Dictionary = SETUP[part]
		var size := glass.mesh.get_aabb().size
		var v := SubViewport.new()
		v.name = part
		v.size = Vector2i(s.width, int(round(s.width * size.y / size.x)))
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		v.msaa_3d = Viewport.MSAA_2X
		add_child(v)
		var c := Camera3D.new()
		c.fov = s.fov
		c.near = 0.1
		c.far = FAR
		c.cull_mask = Layers.MIRROR_CAMERA
		c.environment = environment
		v.add_child(c)
		c.current = true
		v.set_meta("full_size", v.size)
		viewports.append(v)
		_cameras.append(c)
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("view", v.get_texture())
		glass.set_surface_override_material(0, m)
	apply_quality(_quality)


## Cỡ, nhịp vẽ, khử răng cưa theo mức đồ họa (một dòng của Settings.GRAPHICS). Mức nào gương cũng vẽ cảnh thật.
func apply_quality(g: Dictionary) -> void:
	_quality = g
	if g.is_empty():
		return
	period = g.mirror_period
	_turn = 0
	for v in viewports:
		v.size = Vector2i(Vector2(v.get_meta("full_size")) * g.mirror_scale)
		v.msaa_3d = g.mirror_msaa


## Vị trí và hướng của camera trong gương, so với xe.
func view(part: String) -> Transform3D:
	var s: Dictionary = SETUP[part]
	var turned := seat.mirror_turn(part)
	var turn := Basis(Vector3.UP, PI - deg_to_rad(s.yaw - turned.x)) * Basis(Vector3.RIGHT, deg_to_rad(s.pitch + turned.y))
	return Transform3D(turn, s.eye)


## Node này phải nằm sau xe trong cây cảnh để dùng vị trí xe của chính khung hình này.
func _process(_delta: float) -> void:
	if viewports.is_empty():
		return
	for i in viewports.size():
		if i % period == _turn:
			_cameras[i].global_transform = _car.global_transform * view(viewports[i].name)
			viewports[i].render_target_update_mode = SubViewport.UPDATE_ONCE
			renders += 1
	_turn = (_turn + 1) % period
