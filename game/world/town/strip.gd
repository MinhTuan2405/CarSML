extends Node3D
## Một bên phố: vỉa hè, dãy nhà, cây, cột điện và dây, xe máy đỗ. Mọi thứ sinh từ tham số và seed, cùng tham số thì ra y hệt.
##
## Cách dùng (đường chạy từ `from` tới `to`, hai điểm nằm trên mép bó vỉa, y là mặt đường):
##   const TownStrip := preload("res://world/town/strip.gd")
##   var right := TownStrip.create(from, to, TownStrip.RIGHT, 42, "trung_tam")
##   add_child(right)
##
## Đường cong: `TownStrip.along(points, side, seed, zone, options)` với các điểm của mép bó vỉa, cách nhau 5-15 m.
## Khu (`zone`): "trung_tam" nhiều cửa hàng, "dan_cu" nhà ở, "ven_do" thưa và thấp; bảng `ZONES` trong house_plan.gd.
## `options`, mục nào không ghi thì lấy trong DEFAULTS:
##   sidewalk       bề rộng vỉa hè, m
##   seen           Dictionary dùng chung giữa các dãy cùng một chỗ, để nhà và biển không lặp trong tầm mắt
##   corner_from, corner_to   đầu đó có nhà góc hai mặt tiền
##   lead_from, lead_to       dãy nhà dài hơn đoạn bó vỉa chừng này mét ở mỗi đầu (chỗ bó vỉa đã cong vào ngã tư)
##   trees, poles, lamps, bikes   có trồng cây, dựng cột điện, đèn đường, đỗ xe máy không
##   first_number   số nhà đầu tiên, mỗi nhà tăng 2
##   keep_clear     [[điểm, bán kính]...]: chỗ dành cho cột đèn, biển báo; cây lùi ra ngoài bán kính, cột điện và đồ vỉa hè tránh gốc;
##                  thêm `true` ở cuối là cột đèn nhắc lại bên kia nút: cột điện đứng xa nút hơn nó
##   view_end       quá tầm này (m) thì nhà thôi vẽ, dây và biển tắt sớm hơn; 0 là luôn vẽ
## Lập kế hoạch xong (`plan()`) thì đọc: `poles` (điểm mắc dây của từng cột, theo chiều từ `from` tới `to`; nối tiếp sang đoạn khác bằng
## poles.gd `link`), `houses` (kế hoạch từng nhà).
##
## Kế hoạch (nhà nào, cột, cây đứng đâu) nhẹ và giữ suốt; lưới, node, va chạm thì theo khúc 27 m. Vào cảnh bình thường thì `_ready` dựng mọi khúc.
## Nạp dần quanh xe thì gọi `pieces()` và đưa cho bộ tải (world/stream.gd): khúc nào cũng dựng lại được y hệt, vì chỉ phụ thuộc kế hoạch và
## seed riêng của từng nhà, từng cột. Gọi `TownStrip.warm_up()` ở luồng chính trước khi có luồng phụ nào dựng khúc.

const Kit := preload("res://world/town/kit.gd")
const Props := preload("res://world/town/props.gd")
const House := preload("res://world/town/house.gd")
const HousePlan := preload("res://world/town/house_plan.gd")
const Poles := preload("res://world/town/poles.gd")
const Trees := preload("res://world/town/trees.gd")
const Motorbike := preload("res://world/town/motorbike.gd")
const Materials := preload("res://world/town/materials.gd")
const Layers := preload("res://world/layers.gd")
const Lod := preload("res://world/lod.gd")
const Solids := preload("res://world/solids.gd")
const Stream := preload("res://world/stream.gd")
const S := Kit.Surface
const F := Kit.Finish

const LEFT := -1
const RIGHT := 1
const DEFAULTS := {
	"sidewalk": 4.0, "seen": {}, "corner_from": false, "corner_to": false, "lead_from": 0.0, "lead_to": 0.0,
	"trees": true, "poles": true, "lamps": true, "bikes": true, "first_number": 1, "keep_clear": [], "view_end": 0.0,
}

const CURB := 0.15
const CURB_WIDTH := 0.22
## Nhà góc: rộng, sâu. Dãy bên kia góc phải chừa đúng bề sâu này.
const CORNER_WIDTH := 5.4
const CORNER_DEPTH := 11.0
## Một khối lưới dài chừng này; ngắn thì bỏ được nhiều thứ khuất, dài thì ít lệnh vẽ.
const CHUNK := 27.0
const TREE_SPACING := 8.6
const POLE_SPACING := 29.0
## Khoảng cách từ mép bó vỉa vào tới hàng cây, cột.
const POLE_LINE := 0.62
const TREE_LINE := 1.0
## Tầm nhìn: chi tiết nhỏ, xe máy bản đẹp, cây bản đẹp, dây.
const DETAIL_END := 75.0
const BIKE_NEAR := 24.0
const BIKE_END := 130.0
const TREE_NEAR := 42.0
const TREE_END := 700.0
## Xa hơn tầm đổ bóng của mức đồ họa cao nhất (settings.gd) cộng nửa khúc dãy phố thì khỏi vẽ bóng.
const TREE_SHADOW_END := 260.0
## Chỉ khi có `view_end`.
const WIRE_END := 160.0
const SIGN_END := 260.0

var houses: Array[Dictionary] = []
var poles: Array[Dictionary] = []
## Có bộ tải lo việc dựng từng khúc, `_ready` không dựng gì.
var streamed := false

var _points := PackedVector3Array()
var _marks := PackedFloat32Array()
var _length := 0.0
var _side := RIGHT
var _seed := 0
var _zone := "trung_tam"
var _o := {}
## Vài mục của `_o` đã khai kiểu, cho mã chạy ở luồng phụ.
var _walk := 4.0
var _view_end := 0.0
var _rng := RandomNumberGenerator.new()
## Khúc: {from, to, houses: [số thứ tự], poles: [số thứ tự], trees: {dáng: [Transform3D]}, pits: [Transform3D], drains: [[vị trí, có nắp cống]]}.
var _chunks: Array[Dictionary] = []
## Cột điện: {s, at, seed}, theo chiều của dãy.
var _pole_plan: Array[Dictionary] = []
## Điểm mắc dây theo thứ tự của `_pole_plan`.
var _sockets: Array[Dictionary] = []
var _planned := false
## Chỗ đã có cây, cột dọc theo vỉa hè: xe máy tránh ra.
var _taken: Array[float] = []
## `keep_clear` quy ra [vị trí dọc dãy, bán kính].
var _reserved: Array[Vector2] = []
## Vị trí dọc dãy của các cột đèn nhắc lại: cột điện phải đứng xa nút hơn chúng, không thì che đèn.
var _lights: Array[float] = []


static func create(from: Vector3, to: Vector3, side: int, seed_value: int, zone := "trung_tam", options := {}) -> Node3D:
	return along(PackedVector3Array([from, to]), side, seed_value, zone, options)


static func along(points: PackedVector3Array, side: int, seed_value: int, zone := "trung_tam", options := {}) -> Node3D:
	assert(HousePlan.ZONES.has(zone), "Không có khu " + zone)
	var strip: Node3D = new()
	strip._set_up(points.duplicate(), side, seed_value, zone, options)
	return strip


## Nạp sẵn ảnh, đồ vật dùng chung. Chỉ cần khi gọi `prepare` từ luồng phụ.
static func warm_up() -> void:
	Props.warm_up()
	Materials.signs("board")
	for material in [Materials.surface(), Materials.sign_board(), Materials.foliage(), Materials.wire()]:
		assert(material != null)
	for kind in Trees.KINDS:
		Trees.get_meshes(kind)
	for kind in 2:
		for fine: bool in [true, false]:
			Motorbike.get_mesh(kind, fine)


func _set_up(points: PackedVector3Array, side: int, seed_value: int, zone: String, options: Dictionary) -> void:
	_o = DEFAULTS.merged(options, true)
	if not options.has("seen"):
		_o.seen = {}
	_side = side
	_seed = seed_value
	_zone = zone
	# Trong dãy, `s` luôn tăng từ trái sang phải khi đứng giữa đường nhìn vào nhà. Bên phải đường thì chiều đó ngược chiều chạy.
	if side == RIGHT:
		points.reverse()
		for pair: Array in [["corner_from", "corner_to"], ["lead_from", "lead_to"]]:
			var was: Variant = _o[pair[0]]
			_o[pair[0]] = _o[pair[1]]
			_o[pair[1]] = was
	_walk = _o.sidewalk
	_view_end = _o.view_end
	_points = points
	_marks = PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		_marks.append(_marks[i - 1] + points[i - 1].distance_to(points[i]))
	_length = _marks[-1]
	# Chọn nhà ngay ở luồng gọi: `seen` dùng chung nên thứ tự tạo các dãy quyết định kết quả, không phải luồng nào chạy trước.
	_rng.seed = seed_value
	_plan_houses()


## Khung tại `s` mét dọc dãy: gốc ở mép bó vỉa trên mặt đường, x dọc phố, z ra giữa đường.
func frame(s: float) -> Transform3D:
	var i := 0
	while i < _points.size() - 2 and s > _marks[i + 1]:
		i += 1
	var ahead := (_points[i + 1] - _points[i]).normalized()
	var out := ahead.cross(Vector3.UP).normalized()
	return Transform3D(Basis(ahead, out.cross(ahead), out), _points[i] + ahead * (s - _marks[i]))


## Chọn chỗ cho cột, cây, nắp cống; chia khúc. Không đụng cây cảnh nên chạy được ở luồng phụ.
func plan() -> void:
	if _planned:
		return
	_planned = true
	_split()
	_reserve()
	_plan_drains()
	if _o.poles:
		_plan_poles()
	if _o.trees:
		_plan_trees()


func _ready() -> void:
	plan()
	if not streamed:
		Stream.build_all(pieces())


## Mỗi khúc một phần cho bộ tải.
func pieces() -> Array:
	var out := []
	for i in _chunks.size():
		var p := Stream.Piece.new()
		p.label = "%s_%d" % [name, i]
		p.parent = self
		p.area = _area(_chunks[i])
		p.end = _o.view_end
		p.make = func(_none: Variant) -> Array: return make_chunk(i).steps
		out.append(p)
	return out


func _area(c: Dictionary) -> Rect2:
	var out := Rect2(_flat(frame(c.from).origin), Vector2.ZERO)
	for at: Transform3D in [frame(c.from), frame((c.from + c.to) / 2), frame(c.to)]:
		for z: float in [0.0, -_walk - CORNER_DEPTH]:
			out = out.expand(_flat(transform * at * Vector3(0, 0, z)))
	return out


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _plan_houses() -> void:
	var from: float = -_o.lead_from
	var to: float = _length + _o.lead_to
	var number: int = _o.first_number
	if _o.corner_from:
		var h := HousePlan.corner(CORNER_WIDTH, CORNER_DEPTH, _rng, _zone, _o.seen)
		h.corner = "left"
		h.at = from
		houses.append(h)
		from += CORNER_WIDTH
	if _o.corner_to:
		to -= CORNER_WIDTH
	for h in HousePlan.row(to - from, _rng, _zone, _o.seen):
		h.at += from
		h.corner = ""
		houses.append(h)
	if _o.corner_to:
		var h := HousePlan.corner(CORNER_WIDTH, CORNER_DEPTH, _rng, _zone, _o.seen)
		h.corner = "right"
		h.at = to
		houses.append(h)
	for h in houses:
		h.number = number
		number += 2


func _split() -> void:
	var count := maxi(1, roundi(_length / CHUNK))
	for i in count:
		_chunks.append({"from": _length * i / count, "to": _length * (i + 1) / count, "houses": [], "poles": [], "trees": {}, "pits": [], "drains": []})
	for i in houses.size():
		var at: float = houses[i].at
		var width: float = houses[i].width
		_chunk_at(at + width / 2).houses.append(i)


## Tìm chỗ trên dãy ứng với các điểm phải chừa; điểm ở phố khác thì bỏ.
func _reserve() -> void:
	for spot: Array in _o.keep_clear:
		var best := Vector2(0.0, INF)
		var at: Vector3 = spot[0]
		for i in _points.size() - 1:
			var ahead := _points[i + 1] - _points[i]
			var along := clampf((at - _points[i]).dot(ahead) / ahead.length_squared(), 0.0, 1.0)
			var away := ((_points[i] + ahead * along - at) * Vector3(1, 0, 1)).length()
			if away < best.y:
				best = Vector2(_marks[i] + ahead.length() * along, away)
		if best.y < _walk:
			_reserved.append(Vector2(best.x, spot[1]))
			_taken.append(best.x)
			if spot.size() > 2:
				_lights.append(best.x)


func _chunk_at(s: float) -> Dictionary:
	return _chunks[_index_at(s)]


func _index_at(s: float) -> int:
	return clampi(int(s / _length * _chunks.size()), 0, _chunks.size() - 1)


## Tính lưới của một khúc: {steps: các bước gắn vào cảnh, prints: các mảng để so hai lần dựng}. Chạy được ở luồng phụ; chỉ đọc kế hoạch.
func make_chunk(i: int) -> Dictionary:
	var c := _chunks[i]
	var m := {"base": Kit.new(), "detail": Kit.new(), "pictures": Kit.new(), "leaves": Kit.new(), "wires": Kit.new(), "bikes": [[], []], "paints": [[], []], "solids": []}
	_sidewalk(c, m)
	for n: int in c.poles:
		_build_pole(n, m)
	for kind: int in c.trees:
		for at: Transform3D in c.trees[kind]:
			var size: Vector3 = at.basis.get_scale()
			m.solids.append(Solids.pole(Trees.TRUNK_RADIUS * size.x, 3.0, at))
	for at: Transform3D in c.pits:
		_tree_pit(m.base, at)
	for n: int in c.houses:
		_build_house(houses[n], m)
	var prints := [m.bikes, m.paints, m.solids, c.trees]
	for k: String in ["base", "detail", "pictures", "leaves", "wires"]:
		prints.append([m[k].points, m[k].colors])
	return {"steps": _steps(c, m), "prints": prints}


func _build_house(plan_of_house: Dictionary, m: Dictionary) -> void:
	var h := HousePlan.Typed.new(plan_of_house)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, "nha", h.at])
	var middle := h.at + h.width / 2
	var at := frame(middle).translated_local(Vector3(-h.width / 2, CURB, -_walk - h.setback))
	var numbers := Materials.signs("number")
	var made := House.new(h, h.corner, numbers[posmod(h.number - 1, numbers.size())])
	m.base.stamp(made.base, at)
	m.detail.stamp(made.detail, at)
	m.pictures.stamp(made.pictures, at)
	m.leaves.stamp(made.leaves, at)
	var tall := h.tall()
	m.solids.append(Solids.box(at, Vector3(h.width / 2, tall / 2, -h.depth / 2), Vector3(h.width, tall, h.depth)))
	_house_wires(h, m.wires, rng)
	_furnish(h, m, rng)


## Đồ trên vỉa hè trước một nhà: bàn ghế của quán, xe máy, thùng rác, chậu cây.
func _furnish(h: HousePlan.Typed, c: Dictionary, rng: RandomNumberGenerator) -> void:
	var from := maxf(h.at, 1.5)
	var to := minf(h.at + h.width, _length - 1.5)
	if to - from < 2.0:
		return
	var ground := func(s: float, z: float, turn := 0.0) -> Transform3D: return frame(s) * Transform3D(Basis(Vector3.UP, turn), Vector3(0, CURB, z))
	var outdoor := h.outdoor
	var bikes_from := from + 0.4
	if outdoor.has("color") and rng.randf() < 0.85:
		# Bàn ghế thấp chiếm một nửa mặt tiền.
		var half := from + (to - from) * 0.55
		var s := from + 0.75
		while s < half:
			var at: Transform3D = ground.call(s, -_walk + 1.35)
			c.detail.stamp(Props.get_kit("table"), at)
			for i in 4:
				var a := TAU * i / 4 + rng.randf_range(-0.35, 0.35)
				c.detail.stamp(Props.get_kit(outdoor.kind, outdoor.color), at * Transform3D(Basis(Vector3.UP, -a - PI / 2), Vector3(cos(a) * 0.62, 0, sin(a) * 0.52)))
			s += 1.7
		bikes_from = half + 0.4
	if _o.bikes:
		var rule: float = HousePlan.ZONES[_zone].bikes
		var chance := rule * (2.6 if h.shop != "" and h.ground != "cuon" else 1.0)
		if rng.randf() < chance:
			_park(bikes_from, to - 0.3, c, rng)
	if rng.randf() < 0.16:
		var s := _free_spot(from, to, rng)
		if s >= 0.0:
			var at: Transform3D = ground.call(s, -0.6, rng.randf_range(-0.2, 0.2))
			c.detail.stamp(Props.get_kit("bin"), at)
			c.solids.append(Solids.box(at, Vector3(0, 0.52, 0), Props.BIN))
	if h.shop == "" or h.shop == "ca_phe":
		for i in rng.randi_range(0, 3):
			var at: Transform3D = ground.call(from + 0.3 + (0.45 * i if rng.randf() < 0.7 else (to - from - 0.6)), -_walk + 0.35)
			var size := rng.randf_range(0.7, 1.2)
			c.detail.stamp(Props.get_kit("pot", posmod(rng.randi(), 5)), at.scaled_local(Vector3.ONE * 1.5))
			Props.plant(c.leaves, at.origin + Vector3.UP * 0.35, size, posmod(rng.randi(), 2), rng.randf() * TAU, Color.WHITE.darkened(rng.randf() * 0.3))


func _free_spot(from: float, to: float, rng: RandomNumberGenerator) -> float:
	for attempt in 6:
		var s := rng.randf_range(from, to)
		if _taken.all(func(t: float) -> bool: return absf(t - s) > 0.9):
			return s
	return -1.0


## Một hàng xe máy đỗ chéo, đuôi quay ra đường.
func _park(from: float, to: float, c: Dictionary, rng: RandomNumberGenerator) -> void:
	var slant := rng.randf_range(-0.35, 0.35)
	var z := -_walk + 1.75
	var s := from + 0.2
	var first := s
	var last := -1.0
	while s < to:
		# Đuôi xe gần hàng cây; chỗ nào có gốc cây, cột thì bỏ.
		if _taken.all(func(t: float) -> bool: return absf(t - s) > 0.62) and rng.randf() < 0.88:
			var kind := 1 if rng.randf() < 0.55 else 0
			var tilt := Basis(Vector3.UP, slant + rng.randf_range(-0.12, 0.12)) * Basis(Vector3.BACK, 0.13)
			c.bikes[kind].append(frame(s) * Transform3D(tilt, Vector3(0, CURB, z + rng.randf_range(-0.12, 0.12))))
			c.paints[kind].append(Motorbike.PAINTS[posmod(rng.randi(), Motorbike.PAINTS.size())])
			last = s
		s += rng.randf_range(0.62, 0.8)
	if last > 0.0:
		c.solids.append(Solids.box(frame((first + last) / 2), Vector3(0, CURB + 0.5, z), Vector3(last - first + 0.5, 1.0, Motorbike.LENGTH - 0.2)))


func _sidewalk(c: Dictionary, m: Dictionary) -> void:
	var to: float = c.to
	add_curb(m.base, _slice(c.from, to), _walk + 0.3)
	var s: float = c.from
	while s < to - 0.1:
		var stop := minf(to, _next_mark(s))
		var long := stop - s
		# Mặt bó vỉa vát nghiêng: bánh trèo lên được khi chạy chậm, không vấp như gặp tường.
		var profile := [Vector2(0.0, 0.0), Vector2(-0.1, CURB), Vector2(-_walk - 0.3, CURB), Vector2(-_walk - 0.3, -0.4), Vector2(0.0, -0.4)]
		var corners := PackedVector3Array()
		for p: Vector2 in profile:
			corners.append(Vector3(0, p.y, p.x))
			corners.append(Vector3(long, p.y, p.x))
		m.solids.append([corners, frame(s + 0.001)])
		s = stop
	for d: Array in c.drains:
		var at: float = d[0]
		m.detail.stamp(Props.get_kit("drain"), frame(at).translated_local(Vector3(0, 0.004, 0.2)))
		if d[1]:
			m.detail.stamp(Props.get_kit("manhole"), frame(at + 2.0).translated_local(Vector3(0, CURB, -_walk + 0.75)))


func _plan_drains() -> void:
	var s := _rng.randf_range(4.0, 9.0)
	while s < _length - 2.0:
		_chunk_at(s).drains.append([s, _rng.randf() < 0.5])
		s += _rng.randf_range(16.0, 22.0)


func _next_mark(s: float) -> float:
	for m in _marks:
		if m > s + 0.01:
			return m
	return _length


## Các khung dọc mép bó vỉa giữa hai điểm, đủ dày để theo đường cong.
func _slice(from: float, to: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = [frame(from)]
	for m in _marks:
		if m > from + 0.01 and m < to - 0.01:
			# Ở chỗ gãy khúc lấy hướng trung bình của hai đoạn.
			var a := frame(m - 0.01)
			var b := frame(m + 0.01)
			var ahead := (a.basis.x + b.basis.x).normalized()
			var side := ahead.cross(Vector3.UP).normalized()
			out.append(Transform3D(Basis(ahead, side.cross(ahead), side), a.origin))
	out.append(frame(to))
	return out


## Bó vỉa, rãnh nước và mặt vỉa hè sâu `depth`, dọc theo các khung `frames`. junction.gd cũng dùng cho góc phố.
static func add_curb(k: Kit, frames: Array[Transform3D], depth: float) -> void:
	const STONE := Color(0.8, 0.78, 0.73)
	k.ao = 0.85
	for i in frames.size() - 1:
		var a := frames[i]
		var b := frames[i + 1]
		var long := a.origin.distance_to(b.origin)
		var stones := maxi(1, roundi(long / 0.8))
		for n in stones:
			var l := a.interpolate_with(b, float(n) / stones)
			var r := a.interpolate_with(b, float(n + 1) / stones)
			# Mỗi viên đá một sắc, hở mạch vữa ở đầu viên.
			var tone := STONE.darkened(0.1 * fposmod(sin((l.origin.x + l.origin.z * 1.7) * 12.9) * 43.7, 1.0))
			var gap := 0.012 / maxf(0.1, long / stones)
			var r2 := l.interpolate_with(r, 1.0 - gap)
			k.quad(l * Vector3(0, 0, 0), r2 * Vector3(0, 0, 0), r2 * Vector3(0, CURB - 0.03, -0.03), l * Vector3(0, CURB - 0.03, -0.03), S.KERB, tone)
			k.quad(l * Vector3(0, CURB - 0.03, -0.03), r2 * Vector3(0, CURB - 0.03, -0.03), r2 * Vector3(0, CURB, -0.07), l * Vector3(0, CURB, -0.07), S.KERB, tone)
			k.quad(l * Vector3(0, CURB, -0.07), r2 * Vector3(0, CURB, -0.07), r2 * Vector3(0, CURB, -CURB_WIDTH), l * Vector3(0, CURB, -CURB_WIDTH), S.KERB, tone)
			k.quad(r2 * Vector3(0, 0, -0.02), r * Vector3(0, 0, -0.02), r * Vector3(0, CURB - 0.012, -0.06), r2 * Vector3(0, CURB - 0.012, -0.06), S.KERB, tone.darkened(0.55))
			k.quad(r2 * Vector3(0, CURB - 0.012, -0.06), r * Vector3(0, CURB - 0.012, -0.06), r * Vector3(0, CURB - 0.012, -CURB_WIDTH), r2 * Vector3(0, CURB - 0.012, -CURB_WIDTH), S.KERB, tone.darkened(0.55))
		# Rãnh nước bê tông sát bó vỉa.
		k.quad(a * Vector3(0, 0.006, 0.3), b * Vector3(0, 0.006, 0.3), b * Vector3(0, 0.004, 0), a * Vector3(0, 0.004, 0), S.KERB, STONE.darkened(0.32))
		if depth <= CURB_WIDTH:
			continue
		var inner := [a * Vector3(0, CURB - 0.004, -CURB_WIDTH), b * Vector3(0, CURB - 0.004, -CURB_WIDTH), b * Vector3(0, CURB - 0.004, -depth), a * Vector3(0, CURB - 0.004, -depth)]
		k.quad(inner[0], inner[1], inner[2], inner[3], S.PAVING, Color.WHITE)
	k.ao = 1.0


func _plan_poles() -> void:
	var first := 3.2
	var last := _length - 3.8
	for s in _lights:
		if s < _length / 2:
			first = maxf(first, s + 1.3)
		else:
			last = minf(last, s - 1.3)
	var count := maxi(1, roundi((last - first + 1.0) / POLE_SPACING))
	for i in count + 1:
		var s := clampf(first + (last - first) * i / count, 2.0, _length - 2.0)
		# Chỗ đã chừa cho biển báo thì cột lùi sang chỗ trống kế tiếp.
		var step := 1.0 if i <= count >> 1 else -1.0
		while s > 3.0 and s < _length - 3.0 and (_taken.any(func(t: float) -> bool: return absf(t - s) < 0.8) or _reserved.any(func(r: Vector2) -> bool: return absf(r.x - s) < 1.3)):
			s += step
		var at := frame(s).translated_local(Vector3(0, CURB, -POLE_LINE))
		var pole := {"s": s, "at": at, "seed": hash([_seed, "cột", i])}
		_chunk_at(s).poles.append(_pole_plan.size())
		_pole_plan.append(pole)
		_sockets.append(Poles.sockets(at, _seeded(pole.seed)))
		_taken.append(s)
	poles.assign(_sockets)
	if _side == RIGHT:
		poles.reverse()


static func _seeded(value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	return rng


## Cột thứ `n` và dây từ nó tới cột kế tiếp.
func _build_pole(n: int, m: Dictionary) -> void:
	var pole := _pole_plan[n]
	var seed_value: int = pole.seed
	Poles.add_pole(m.base, m.detail, m.pictures, m.wires, pole.at, _seeded(seed_value), _o.lamps)
	m.solids.append(Solids.pole(Poles.FOOT, Poles.HEIGHT, pole.at))
	if n + 1 < _sockets.size():
		Poles.link(m.wires, _sockets[n], _sockets[n + 1], _seeded(seed_value + 1), m.detail)


## Dây vào nhà: mỗi nhà hai sợi từ cột gần nhất.
func _house_wires(h: HousePlan.Typed, wires: Kit, rng: RandomNumberGenerator) -> void:
	if _sockets.is_empty():
		return
	var nearest := 0
	var least := INF
	var place := frame(clampf(h.at + h.width / 2, 0.0, _length)).origin
	for i in _sockets.size():
		var first: Vector3 = _sockets[i].telecom[0]
		var away := first.distance_to(place)
		if away < least:
			least = away
			nearest = i
	var wall := frame(h.at + h.width / 2).translated_local(Vector3(0, CURB, -_walk - h.setback + 0.03))
	for n in 2:
		var end := wall * Vector3(rng.randf_range(-0.4, 0.4) * h.width, minf(h.ground_height + rng.randf_range(0.2, 1.6), 5.6), 0.0)
		var from: Vector3 = _sockets[nearest].telecom[posmod(rng.randi(), Poles.TELECOM)]
		Poles.add_span(wires, from, end, rng.randf_range(0.2, 0.7), 0.007, 0.05, n)


func _plan_trees() -> void:
	var s := _rng.randf_range(5.0, 7.5)
	while s < _length - 4.0:
		var blocked := _taken.any(func(t: float) -> bool: return absf(t - s) < 2.0)
		blocked = blocked or _reserved.any(func(r: Vector2) -> bool: return absf(r.x - s) < r.y)
		if blocked:
			s += 1.2
			continue
		var c := _chunk_at(s)
		var at := frame(s).translated_local(Vector3(0, CURB, -TREE_LINE))
		c.pits.append(at)
		var scale := _rng.randf_range(1.12, 1.4)
		# Tán ngả ra đường, không đâm vào nhà.
		var turn := Basis(Vector3.UP, _rng.randf_range(-0.6, 0.6))
		# Mỗi khúc một dáng cây: thêm dáng thứ hai là thêm cả loạt lệnh vẽ, mà ba cây liền nhau khác cỡ và xoay khác nhau rồi.
		var kind := posmod(_index_at(s) + _seed, Trees.KINDS)
		c.trees.get_or_add(kind, []).append(at * Transform3D(turn.scaled(Vector3(scale, scale * _rng.randf_range(0.95, 1.1), scale)), Vector3.ZERO))
		_taken.append(s)
		s += TREE_SPACING + _rng.randf_range(-1.2, 1.6)


## Bồn cây: khung đá quanh gốc, đất và lá khô.
func _tree_pit(k: Kit, at: Transform3D) -> void:
	var pit := Kit.new()
	var r := 0.62
	for side in 4:
		pit.frame = Transform3D(Basis(Vector3.UP, side * PI / 2), Vector3.ZERO)
		pit.box(Vector3(-r, 0, r - 0.11), Vector3(r, 0.1, r), S.KERB, Color(0.74, 0.72, 0.67), F.MATTE, Kit.BOTTOM)
	pit.frame = Transform3D.IDENTITY
	pit.quad(Vector3(-r + 0.1, 0.05, r - 0.1), Vector3(r - 0.1, 0.05, r - 0.1), Vector3(r - 0.1, 0.05, -r + 0.1), Vector3(-r + 0.1, 0.05, -r + 0.1), S.BARK, Color(0.5, 0.4, 0.3))
	k.stamp(pit, at)


static func _mesh(root: Node3D, mesh: Mesh, node_name: String) -> MeshInstance3D:
	var i := MeshInstance3D.new()
	i.name = node_name
	i.mesh = mesh
	root.add_child(i)
	return i


## Các bước gắn một khúc vào cảnh, mỗi bước nhẹ. Lưới đã chuyển sang dạng của Godot ngay ở luồng đang chạy.
func _steps(c: Dictionary, m: Dictionary) -> Array:
	const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var far_end := _view_end
	var base: ArrayMesh = m.base.commit(Materials.surface())
	var solids: Array = m.solids
	var pictures: Kit = m.pictures
	var lines: Kit = m.wires
	var out := [
		func(root: Node3D) -> void: Lod.give(_mesh(root, base, "Base"), far_end),
		func(root: Node3D) -> void: Solids.body(root, solids, Layers.SOLID),
	]
	if not pictures.is_empty():
		var signs := pictures.commit(Materials.sign_board())
		out.append(func(root: Node3D) -> void: Lod.give(_mesh(root, signs, "Signs"), SIGN_END if far_end > 0.0 else 0.0).cast_shadow = OFF)
	if not lines.is_empty():
		var wires := lines.commit(Materials.wire())
		out.append(func(root: Node3D) -> void: Lod.give(_mesh(root, wires, "Wires"), WIRE_END).cast_shadow = OFF)
	for part: String in ["detail", "leaves"]:
		var kit: Kit = m[part]
		if not kit.is_empty():
			var mesh := kit.commit(Materials.surface() if part == "detail" else Materials.foliage())
			out.append(func(root: Node3D) -> void: Lod.give(_mesh(root, mesh, part.capitalize()), DETAIL_END, Lod.NEAR).layers = Layers.DETAIL)
	for kind in 2:
		var bikes: Array = m.bikes[kind]
		if not bikes.is_empty():
			out.append(_show_bikes.bind(kind, bikes, m.paints[kind]))
	for kind: int in c.trees:
		out.append(_show_trees.bind(kind, c.trees[kind]))
	return out


func _show_bikes(root: Node3D, kind: int, places: Array, paints: Array) -> void:
	for fine: bool in [true, false]:
		var node := scatter(root, Motorbike.get_mesh(kind, fine), places, paints)
		node.name = "Bikes"
		if fine:
			Lod.give(node, BIKE_NEAR, Lod.NEAR)
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.layers = Layers.DETAIL
		else:
			Lod.give(node, BIKE_END, Lod.NEAR, BIKE_NEAR)
	var shade := scatter(root, Motorbike.get_mesh(kind, false), places, paints)
	Lod.give(shade, BIKE_NEAR, Lod.NEAR)
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY


func _show_trees(root: Node3D, kind: int, places: Array) -> void:
	const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	const ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var meshes := Trees.get_meshes(kind)
	var near := scatter(root, meshes[0], places)
	near.name = "Trees"
	near.layers = Layers.DETAIL
	near.cast_shadow = OFF
	Lod.give(near, TREE_NEAR, Lod.NEAR)
	var shade := scatter(root, meshes[1], places)
	shade.layers = Layers.DETAIL
	shade.cast_shadow = ONLY
	Lod.give(shade, TREE_NEAR, Lod.NEAR)
	var mirror := scatter(root, meshes[1], places)
	mirror.layers = Layers.MIRROR_ONLY
	mirror.cast_shadow = OFF
	Lod.give(mirror, TREE_NEAR, Lod.NEAR)
	var far := scatter(root, meshes[1], places)
	far.cast_shadow = OFF
	Lod.give(far, minf(TREE_END, _view_end) if _view_end > 0.0 else TREE_END, Lod.FAR, TREE_NEAR)
	# Bóng của cây xa, và của mọi cây trong gương.
	for layer: int in [Layers.DETAIL, Layers.MIRROR_ONLY]:
		var solid := scatter(root, meshes[2], places)
		solid.layers = layer
		solid.cast_shadow = ONLY
		Lod.give(solid, TREE_SHADOW_END, Lod.FIXED, TREE_NEAR if layer == Layers.DETAIL else 0.0)


## Nhiều bản của một lưới; `colors` là màu riêng từng bản, vào `INSTANCE_CUSTOM`.
static func scatter(parent: Node, mesh: Mesh, places: Array, colors := []) -> MultiMeshInstance3D:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = not colors.is_empty()
	many.mesh = mesh
	many.instance_count = places.size()
	for i in places.size():
		many.set_instance_transform(i, places[i])
		if many.use_custom_data:
			many.set_instance_custom_data(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	parent.add_child(node)
	return node
