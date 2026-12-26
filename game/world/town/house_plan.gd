extends RefCounted
## Chọn hình dạng từng nhà cho một dãy phố từ seed. Chỉ là dữ liệu: house.gd đọc rồi dựng lưới.
## Cùng `rng`, cùng `zone`, cùng `seen` thì ra cùng kết quả.

const Materials := preload("res://world/town/materials.gd")

## Khu phố: số tầng [ít, nhiều], tỉ lệ nhà mở cửa hàng, tỉ lệ nhà cũ, tỉ lệ có khoảng trống giữa hai nhà, rộng [ít, nhiều], số xe máy đỗ trên một mét vỉa hè.
const ZONES := {
	"trung_tam": {"floors": [2, 5], "shops": 0.88, "old": 0.4, "gaps": 0.0, "width": [3.5, 5.0], "bikes": 0.3},
	"dan_cu": {"floors": [2, 4], "shops": 0.45, "old": 0.3, "gaps": 0.06, "width": [3.8, 5.0], "bikes": 0.14},
	"ven_do": {"floors": [1, 3], "shops": 0.55, "old": 0.5, "gaps": 0.2, "width": [4.0, 5.0], "bikes": 0.1},
}
const WALLS := [Color("d9cba6"), Color("d3bd88"), Color("c9d3d0"), Color("e3ddcf"), Color("c3cbb5"), Color("d9c4b0"), Color("a9bccb"), Color("dcd6c8"),
	Color("c4a188"), Color("bfb8aa"), Color("e6d9a8"), Color("9fb3ab"), Color("cfb3aa"), Color("eceae4"), Color("8f9aa0")]
const TRIMS := [Color("efeae0"), Color("8c3f30"), Color("f3efe6"), Color("6f7a7c"), Color("d8cfb8"), Color("a35c43")]
const WOODS := [Color("3f6b4f"), Color("6b4128"), Color("2f5a57"), Color("8a5a36"), Color("4c3223"), Color("5d7a86")]
const METALS := [Color("8d9599"), Color("4a6f94"), Color("5c7f5f"), Color("9a9a94"), Color("6e3a30"), Color("c4c2ba")]
const TINS := [Color("4f7ba3"), Color("7f3a30"), Color("5a7f66"), Color("a8a9a6"), Color("88523d")]
const AWNINGS := [Color("2f6ea6"), Color("2b7a55"), Color("a8322b"), Color("c58a2f"), Color("40659a"), Color("7a8288")]

const FACES := ["ban_cong", "cua_so", "hien_lom", "kinh"]
const OLD_FACES := ["cua_so", "ban_cong", "ban_cong_go"]
const ROOFS := ["san_thuong", "tum", "mai_ton"]
const OLD_ROOFS := ["mai_ngoi", "mai_ton", "san_thuong"]
const RAILINGS := ["song_sat", "con_tien", "kinh", "tuong", "hoa_sat"]
const COVERS := ["bat", "bat_soc", "ton", ""]

## Không nhà nào trong chừng này nhà liền trước (cùng dãy, và dãy trước nếu dùng chung `seen`) có cùng kiểu.
const MEMORY := 14


## Một kế hoạch, mọi mục đã khai kiểu. Mã dựng lưới chạy ở luồng phụ đọc bản này chứ không đọc Dictionary: phép tính trên giá trị không kiểu
## có thể làm game sập khi hai luồng cùng chạy nó lần đầu (V04-13, xem Quy tắc trong CLAUDE.md). Mỗi lần dựng một nhà thì tạo một bản riêng.
class Typed:
	extends RefCounted
	var width: float
	var depth: float
	var floors: int
	var ground_height: float
	var floor_height: float
	var old: bool
	var worn: float
	var setback: float
	var at: float
	var number: int
	var corner: String
	var face: String
	var roof: String
	var railing: String
	var ground: String
	var wall: Color
	var trim: Color
	var wood: Color
	var metal: Color
	var tin: Color
	var cover: String
	var cover_color: Color
	var cover_depth: float
	var shop: String
	var sign: Dictionary
	var blade: Dictionary
	var seed: int
	## Bàn ghế của quán trên vỉa hè, shopfront.gd ghi: {kind, color}; rỗng là không có.
	var outdoor := {}

	func _init(h: Dictionary) -> void:
		width = h.width
		depth = h.depth
		floors = h.floors
		ground_height = h.ground_height
		floor_height = h.floor_height
		old = h.old
		worn = h.worn
		setback = h.setback
		at = h.at
		number = h.number
		corner = h.get("corner", "")
		face = h.face
		roof = h.roof
		railing = h.railing
		ground = h.ground
		wall = h.wall
		trim = h.trim
		wood = h.wood
		metal = h.metal
		tin = h.tin
		cover = h.cover
		cover_color = h.cover_color
		cover_depth = h.cover_depth
		shop = h.shop
		sign = h.sign
		blade = h.blade
		seed = h.seed

	## Cao từ chân nhà tới sàn mái.
	func tall() -> float:
		return ground_height + (floors - 1) * floor_height


## `seen`: nhớ kiểu nhà và biển đã dùng; các dãy của cùng một chỗ dùng chung để không lặp trong tầm mắt.
## Trả các nhà theo thứ tự từ đầu dãy: {at, width, ...}; `at` là mép trái tính từ đầu dãy.
static func row(length: float, rng: RandomNumberGenerator, zone: String, seen: Dictionary) -> Array[Dictionary]:
	var rules: Dictionary = ZONES[zone]
	var houses: Array[Dictionary] = []
	var at := 0.0
	while at < length - 0.05:
		var width := snappedf(rng.randf_range(rules.width[0], rules.width[1]), 0.1)
		var rest: float = length - at - width
		# Mẩu cuối dãy: chia đều chỗ còn lại cho nhà này và nhà sau, hoặc gộp hẳn vào nhà này.
		if rest < rules.width[0]:
			width = length - at if length - at <= rules.width[1] + 0.6 else (length - at) / 2
		var house := _pick(width, rng, rules, seen)
		house.at = at
		houses.append(house)
		at += width
		if rng.randf() < rules.gaps and length - at > 9.0:
			at += rng.randf_range(1.2, 2.6)
	return houses


## Kiểu nhà, viết thành chữ để so hai nhà. Không tính tầng trệt: hai nhà chỉ khác cửa cuốn thì nhìn vẫn là một.
static func style_of(house: Dictionary) -> String:
	return "%s %s %s %d" % [house.face, house.roof, house.wall.to_html(false), house.floors]


static func _pick(width: float, rng: RandomNumberGenerator, rules: Dictionary, seen: Dictionary, at_corner := false) -> Dictionary:
	var recent: Array = seen.get_or_add("styles", [])
	var h := {}
	for attempt in 40:
		h = _draw(width, rng, rules)
		if at_corner:
			# Nhà góc cao hơn, có ban công vòng, mái bằng.
			h.floors = maxi(h.floors, 3 if rules.floors[1] > 4 else 2)
			h.face = "ban_cong"
			if h.roof == "mai_ngoi":
				h.roof = "san_thuong"
		var last: Dictionary = recent[-1] if not recent.is_empty() else {}
		var clash := recent.any(func(r: Dictionary) -> bool: return style_of(r) == style_of(h))
		# Nhà sát bên thì màu tường phải khác hẳn, và không cùng lúc trùng mặt tiền với mái.
		if last and (last.wall == h.wall or (last.face == h.face and last.roof == h.roof) or (last.floors == h.floors and last.face == h.face)):
			clash = true
		if not clash:
			break
	recent.append(h)
	if recent.size() > MEMORY:
		recent.pop_front()
	_give_sign(h, rng, seen)
	return h


static func _draw(width: float, rng: RandomNumberGenerator, rules: Dictionary) -> Dictionary:
	var old := rng.randf() < float(rules.old)
	var floors := rng.randi_range(rules.floors[0], mini(rules.floors[1], 3 if old else 5))
	var h := {
		"width": width, "old": old, "floors": floors,
		"depth": rng.randf_range(10.5, 14.0),
		"ground_height": rng.randf_range(3.5, 3.8) if old else rng.randf_range(3.7, 4.3),
		"floor_height": rng.randf_range(3.0, 3.25) if old else rng.randf_range(3.15, 3.45),
		"face": _one(OLD_FACES if old else FACES, rng),
		"roof": _one(OLD_ROOFS if old else ROOFS, rng),
		"wall": _one(WALLS, rng), "trim": _one(TRIMS, rng), "wood": _one(WOODS, rng), "metal": _one(METALS, rng), "tin": _one(TINS, rng),
		"railing": _one(RAILINGS, rng),
		"cover": _one(COVERS, rng), "cover_color": _one(AWNINGS, rng), "cover_depth": rng.randf_range(1.3, 2.1),
		"worn": rng.randf_range(0.45, 1.0) if old else rng.randf_range(0.0, 0.5),
		"setback": rng.randf_range(0.0, 0.25),
		"shop": "", "sign": {}, "blade": {},
		"seed": rng.randi(),
	}
	if rng.randf() < float(rules.shops):
		# Loại cửa hàng gắn sau, cùng lúc với biển.
		h.ground = _one(["mo", "mo", "mo", "kinh", "nua_cuon", "cuon"], rng)
		h.shop = "?"
	else:
		h.ground = _one(["cong", "xep", "cuon"], rng)
	return h


static func _give_sign(h: Dictionary, rng: RandomNumberGenerator, seen: Dictionary) -> void:
	if h.shop == "":
		return
	var boards := Materials.signs("board")
	var bag: Array = seen.get_or_add("boards", [])
	if bag.is_empty():
		# Bốc hết túi mới dùng lại, nên một biển chỉ gặp lại sau vài chục cửa hàng.
		bag.append_array(range(boards.size()))
	var pick := rng.randi() % bag.size()
	# Hai quán sát nhau cùng loại thì thử biển khác.
	for attempt in 6:
		if boards[bag[pick]].shop != seen.get("last_shop", ""):
			break
		pick = rng.randi() % bag.size()
	h.sign = boards[bag[pick]]
	bag.remove_at(pick)
	h.shop = h.sign.shop
	seen.last_shop = h.shop
	if h.shop in ["thuoc", "thoi_trang"] and h.ground == "mo" and rng.randf() < 0.6:
		h.ground = "kinh"
	if h.shop in ["sua_xe", "vat_lieu", "an"] and h.ground == "kinh":
		h.ground = "mo"
	if rng.randf() < 0.62:
		var blades := Materials.signs("blade").filter(func(s: Dictionary) -> bool: return s.shop == h.shop)
		h.blade = blades[rng.randi() % blades.size()]


static func _one(list: Array, rng: RandomNumberGenerator) -> Variant:
	return list[rng.randi() % list.size()]


## Nhà góc hai mặt tiền: rộng và sâu cố định để dãy phố bên kia góc biết chỗ bắt đầu.
static func corner(width: float, depth: float, rng: RandomNumberGenerator, zone: String, seen: Dictionary) -> Dictionary:
	var h := _pick(width, rng, ZONES[zone], seen, true)
	h.depth = depth
	h.setback = 0.0
	h.at = 0.0
	return h
