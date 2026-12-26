extends RefCounted
## Bộ dựng lưới của khu phố: gom mọi thứ thành tứ giác trong mảng, cuối cùng ra một lưới cho mỗi vật liệu.
## Chỉ xử lý dữ liệu, không đụng node nên chạy được trong luồng phụ.
##
## Tọa độ nhà: nhìn từ đường vào mặt tiền thì x sang phải, y lên trên, z ra phía đường. Mỗi đỉnh mang màu nhuộm (sRGB), độ
## thoáng `ao` (1 là ngoài trời, nhỏ dần khi vào trong nhà), loại bề mặt và kiểu hoàn thiện; surface.gdshader đọc các số này.

## Ô trong ảnh surfaces-*.webp, đúng thứ tự `LAYERS` của tools/town/make_surfaces.py.
enum Surface { PLASTER, OLD_PLASTER, CONCRETE, TILE, SHUTTER, TIN, ROOF_TILE, PAVING, LOUVER, PLAIN, GOODS, KERB, BARK, CANVAS, FLOOR, BRICK }
## MATTE theo ảnh; METAL inox, tôn; GLOSS sơn bóng; GLASS kính; LIGHT tự sáng; PAINT lấy màu riêng của từng vật trong MultiMesh.
enum Finish { MATTE, METAL, GLOSS, GLASS, LIGHT, PAINT }

const LEFT := 1
const RIGHT := 2
const BOTTOM := 4
const TOP := 8
const BACK := 16
const FRONT := 32
const ENDS := BOTTOM | TOP

## Bảng chỉ số dùng chung của mọi lưới, mọi luồng. Chỉ đụng tới khi giữ `_pattern_lock`.
static var _pattern := PackedInt32Array()
static var _pattern_lock := Mutex.new()

var points := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var kinds := PackedVector2Array()
var colors := PackedColorArray()

## Độ thoáng của những mặt thêm tiếp theo.
var ao := 1.0
## Dời ảnh theo chiều ngang để hai nhà cạnh nhau không cùng vết ố.
var shift := 0.0
## Khung đặt các mặt thêm tiếp theo; dùng khi dựng mặt bên của nhà góc.
var frame := Transform3D.IDENTITY:
	set(value):
		frame = value
		_framed = value != Transform3D.IDENTITY

var _framed := false


func is_empty() -> bool:
	return points.is_empty()


func triangles() -> int:
	return points.size() / 2


## Bốn góc nhìn từ mặt trước: trái dưới, phải dưới, phải trên, trái trên. Ảnh trải theo mét.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, surface: int, color: Color, finish := Finish.MATTE) -> void:
	var side := b - a
	if side.length_squared() < 1e-9:
		side = c - d
	side = side.normalized()
	var up := d - a
	if up.length_squared() < 1e-9:
		up = c - b
	var normal := side.cross(up).normalized()
	up = normal.cross(side)
	var uv := PackedVector2Array([Vector2(shift + a.dot(side), -a.dot(up)), Vector2(shift + b.dot(side), -b.dot(up)),
		Vector2(shift + c.dot(side), -c.dot(up)), Vector2(shift + d.dot(side), -d.dot(up))])
	_add(PackedVector3Array([a, b, c, d]), PackedVector3Array([normal, normal, normal, normal]), uv, surface, color, finish)


## Như `quad` nhưng thấy được cả hai mặt: bạt, quần áo, tôn mỏng.
func sheet(a: Vector3, b: Vector3, c: Vector3, d: Vector3, surface: int, color: Color, finish := Finish.MATTE, under := 0.6) -> void:
	quad(a, b, c, d, surface, color, finish)
	var was := ao
	ao *= under
	quad(b, a, d, c, surface, color, finish)
	ao = was


## Một biển trong ảnh signs.webp; `rect` là phần ảnh, tính theo 0..1.
func picture(a: Vector3, b: Vector3, c: Vector3, d: Vector3, rect: Rect2, color := Color.WHITE) -> void:
	var normal := (b - a).cross(d - a).normalized()
	var e := rect.end
	_add(PackedVector3Array([a, b, c, d]), PackedVector3Array([normal, normal, normal, normal]),
		PackedVector2Array([Vector2(rect.position.x, e.y), e, Vector2(e.x, rect.position.y), rect.position]), 0, color, 0)


## Hộp từ góc nhỏ tới góc lớn. `skip`: các mặt khuất không cần vẽ.
func box(low: Vector3, high: Vector3, surface: int, color: Color, finish := Finish.MATTE, skip := 0) -> void:
	var l := low
	var h := high
	if not skip & FRONT:
		quad(Vector3(l.x, l.y, h.z), Vector3(h.x, l.y, h.z), Vector3(h.x, h.y, h.z), Vector3(l.x, h.y, h.z), surface, color, finish)
	if not skip & BACK:
		quad(Vector3(h.x, l.y, l.z), Vector3(l.x, l.y, l.z), Vector3(l.x, h.y, l.z), Vector3(h.x, h.y, l.z), surface, color, finish)
	if not skip & RIGHT:
		quad(Vector3(h.x, l.y, h.z), Vector3(h.x, l.y, l.z), Vector3(h.x, h.y, l.z), Vector3(h.x, h.y, h.z), surface, color, finish)
	if not skip & LEFT:
		quad(Vector3(l.x, l.y, l.z), Vector3(l.x, l.y, h.z), Vector3(l.x, h.y, h.z), Vector3(l.x, h.y, l.z), surface, color, finish)
	if not skip & TOP:
		quad(Vector3(l.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, l.z), Vector3(l.x, h.y, l.z), surface, color, finish)
	if not skip & BOTTOM:
		quad(Vector3(l.x, l.y, l.z), Vector3(h.x, l.y, l.z), Vector3(h.x, l.y, h.z), Vector3(l.x, l.y, h.z), surface, color, finish)


## Hộp cho theo tâm và cỡ.
func block(center: Vector3, size: Vector3, surface: int, color: Color, finish := Finish.MATTE, skip := 0) -> void:
	box(center - size / 2, center + size / 2, surface, color, finish, skip)


## Thanh thẳng tiết diện vuông nối hai điểm, bỏ hai đầu.
func bar(a: Vector3, b: Vector3, width: float, color: Color, finish := Finish.MATTE, surface := Surface.PLAIN) -> void:
	tube(PackedVector3Array([a, b]), PackedFloat32Array([width * 0.7, width * 0.7]), 4, surface, color, finish)


## Ống qua các điểm, bán kính từng điểm, mặt tròn mịn.
func tube(path: PackedVector3Array, radii: PackedFloat32Array, sides: int, surface: int, color: Color, finish := Finish.MATTE) -> void:
	var rings: Array[PackedVector3Array] = []
	var right := Vector3.ZERO
	for i in path.size():
		var ahead := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).normalized()
		if right == Vector3.ZERO:
			right = ahead.cross(Vector3.UP if absf(ahead.y) < 0.9 else Vector3.RIGHT).normalized()
		else:
			right = (right - ahead * right.dot(ahead)).normalized()
		var other := ahead.cross(right)
		var ring := PackedVector3Array()
		for k in sides:
			var angle := TAU * k / sides + PI / 4
			ring.append(path[i] + (right * cos(angle) + other * sin(angle)) * radii[i])
		rings.append(ring)
	loft(rings, surface, color, finish)


## Vật tròn xoay quanh trục y của `at`. `profile`: các điểm (bán kính, độ cao) từ dưới lên.
func lathe(profile: Array, sides: int, at: Transform3D, surface: int, color: Color, finish := Finish.MATTE) -> void:
	var rings: Array[PackedVector3Array] = []
	for p: Array in profile:
		var radius: float = p[0]
		var ring := PackedVector3Array()
		for k in sides:
			var angle := -TAU * k / sides
			ring.append(at * Vector3(cos(angle) * radius, p[1], sin(angle) * radius))
		rings.append(ring)
	loft(rings, surface, color, finish)


## Bọc kín qua các vòng điểm cùng số điểm. Vòng đi ngược chiều kim đồng hồ khi nhìn từ vòng cuối về vòng đầu.
## Pháp tuyến trơn; vòng thu về một điểm thì khép kín.
func loft(rings: Array[PackedVector3Array], surface: int, color: Color, finish := Finish.MATTE) -> void:
	var count := rings.size()
	var sides := rings[0].size()
	var smooth: Array[PackedVector3Array] = []
	for i in count:
		var before := rings[maxi(i - 1, 0)]
		var after := rings[mini(i + 1, count - 1)]
		var here := rings[i]
		var row := PackedVector3Array()
		for k in sides:
			var next := posmod(k + 1, sides)
			var last := posmod(k - 1, sides)
			var across := here[next] - here[last]
			if across.length_squared() < 1e-8:
				var near := after if i == 0 else before
				across = near[next] - near[last]
			row.append(across.cross(after[k] - before[k]).normalized())
		smooth.append(row)
	var along := 0.0
	for i in count - 1:
		var a := rings[i]
		var b := rings[i + 1]
		var step := (b[0] - a[0]).length()
		var around := 0.0
		for k in sides:
			var j := posmod(k + 1, sides)
			var wide := maxf((a[j] - a[k]).length(), (b[j] - b[k]).length())
			_add(PackedVector3Array([a[k], a[j], b[j], b[k]]), PackedVector3Array([smooth[i][k], smooth[i][j], smooth[i + 1][j], smooth[i + 1][k]]),
				PackedVector2Array([Vector2(around, -along), Vector2(around + wide, -along), Vector2(around + wide, -along - step), Vector2(around, -along - step)]), surface, color, finish)
			around += wide
		along += step


## Bịt một đầu ống: quạt tam giác quanh tâm vòng.
func cap(ring: PackedVector3Array, surface: int, color: Color, finish := Finish.MATTE, flip := false) -> void:
	var center := Vector3.ZERO
	for p in ring:
		center += p / ring.size()
	for k in ring.size():
		var a := ring[k]
		var b := ring[posmod(k + 1, ring.size())]
		if flip:
			quad(b, a, center, center, surface, color, finish)
		else:
			quad(a, b, center, center, surface, color, finish)


## Chép cả một lưới khác vào, đã xoay và dời. Chạy bằng phép nhân mảng của engine nên nhanh. `shade` nhân vào độ thoáng.
func stamp(other: RefCounted, at: Transform3D, shade := 1.0) -> void:
	if _framed:
		at = frame * at
	points.append_array(at * (other.points as PackedVector3Array))
	normals.append_array(Transform3D(at.basis.orthonormalized(), Vector3.ZERO) * (other.normals as PackedVector3Array))
	uvs.append_array(other.uvs)
	kinds.append_array(other.kinds)
	if shade == 1.0:
		colors.append_array(other.colors)
	else:
		for c: Color in other.colors:
			c.a *= shade
			colors.append(c)


## Bản sao đổi màu nhuộm, dùng cho vật nhỏ có vài màu.
func tinted(color: Color) -> RefCounted:
	var copy: RefCounted = get_script().new()
	copy.points = points
	copy.normals = normals
	copy.uvs = uvs
	copy.kinds = kinds
	copy.colors = colors.duplicate()
	for i in colors.size():
		copy.colors[i] = Color(colors[i].r * color.r, colors[i].g * color.g, colors[i].b * color.b, colors[i].a)
	return copy


## Thêm bề mặt vào `mesh`; trả về lưới, hoặc null khi không có gì.
func commit(material: Material, mesh: ArrayMesh = null) -> ArrayMesh:
	if points.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = kinds
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _indices(points.size() >> 2)
	var out := mesh if mesh else ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(out.get_surface_count() - 1, material)
	return out


## Mọi lưới đều là tứ giác nên dãy chỉ số luôn giống nhau, chỉ khác độ dài.
##
## Gọi từ nhiều luồng phụ cùng lúc nên phải khóa, cả khi chỉ đọc: gán `_pattern` là xóa bảng cũ, luồng khác đang lấy đúng bảng đó thì đụng vùng
## nhớ đã xóa và game sập ở chỗ bất kỳ (V04-10). Lấy được `whole` rồi thì bảng còn sống tới khi trả xong, nên chép ngoài khóa.
static func _indices(quads: int) -> PackedInt32Array:
	_pattern_lock.lock()
	var have := floori(_pattern.size() / 6.0)
	if have < quads:
		# Nhân đôi để gọi nhiều lần vẫn rẻ.
		var more := _pattern.duplicate()
		for q in range(have, maxi(quads, have * 2)):
			var o := q * 4
			more.append_array(PackedInt32Array([o, o + 2, o + 1, o, o + 3, o + 2]))
		_pattern = more
	var whole := _pattern
	_pattern_lock.unlock()
	return whole.slice(0, quads * 6)


func _add(corners: PackedVector3Array, around: PackedVector3Array, uv: PackedVector2Array, surface: int, color: Color, finish: int) -> void:
	if _framed:
		corners = frame * corners
		around = Transform3D(frame.basis, Vector3.ZERO) * around
	points.append_array(corners)
	normals.append_array(around)
	uvs.append_array(uv)
	var kind := Vector2(surface, finish)
	kinds.append_array(PackedVector2Array([kind, kind, kind, kind]))
	var c := Color(color, ao)
	colors.append_array(PackedColorArray([c, c, c, c]))
