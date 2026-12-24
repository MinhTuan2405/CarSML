extends RefCounted
## Tầm vẽ của mọi vật ven đường, theo mức đồ họa. Đặt tầm bằng `give` thay cho gán `visibility_range_*`: node nhớ tầm gốc (mức Cao), nên
## `refresh` đổi được mức cho cảnh đang chạy mà không dựng lại gì.
##
## Mỗi ngưỡng thuộc một loại: NEAR nhân với `detail` của mức (chi tiết nhỏ, chỗ đổi bản đẹp sang bản nhẹ), FAR nhân với `far`
## (chỗ thôi vẽ), FIXED không đổi theo mức (biển báo, đèn: mức nào cũng phải thấy từ xa như nhau).
## Hai bên ngưỡng có một khoảng trễ nên xe đứng đúng chỗ đổi mức thì hình không nháy.

enum { FIXED, NEAR, FAR }

const KEYS := ["", "detail", "far"]
const META := &"lod"
const SHARE := &"lod_share"
## Khoảng trễ: phần của ngưỡng, và nhiều nhất chừng này mét.
const SLACK := 0.06
const MOST_SLACK := 12.0

## Mức đang dùng, một dòng của `Settings.GRAPHICS`. main.gd đặt.
static var level: Dictionary = {}


static func scale(kind: int) -> float:
	return 1.0 if kind == FIXED else float(_level()[KEYS[kind]])


static func _level() -> Dictionary:
	return level if level else Settings.graphics()


## Thấy từ `begin` tới `end` mét (0 là không giới hạn đầu đó). `end` thuộc loại `kind`, `begin` luôn là chỗ đổi bản đẹp sang bản nhẹ.
static func give(node: GeometryInstance3D, end: float, kind := FAR, begin := 0.0) -> GeometryInstance3D:
	node.set_meta(META, [begin, end, kind])
	_set_range(node)
	return node


## Cây nhỏ, bụi, cây xa: mức thấp chỉ vẽ một phần. Các bản trong MultiMesh phải xếp lẫn từ trước, vì phần bị bỏ là các bản cuối.
static func thin(node: MultiMeshInstance3D) -> void:
	node.set_meta(SHARE, true)
	_set_share(node)


static func _set_range(node: GeometryInstance3D) -> void:
	var r: Array = node.get_meta(META)
	node.visibility_range_begin = r[0] * scale(NEAR)
	node.visibility_range_end = r[1] * scale(r[2])
	node.visibility_range_begin_margin = minf(node.visibility_range_begin * SLACK, MOST_SLACK)
	node.visibility_range_end_margin = minf(node.visibility_range_end * SLACK, MOST_SLACK)


static func _set_share(node: MultiMeshInstance3D) -> void:
	var share: float = _level().plants
	node.multimesh.visible_instance_count = -1 if share >= 1.0 else ceili(node.multimesh.instance_count * share)


## Áp mức đang dùng cho mọi node dưới `root`.
static func refresh(root: Node) -> void:
	if root.has_meta(META):
		_set_range(root)
	if root.has_meta(SHARE):
		_set_share(root)
	for child in root.get_children():
		refresh(child)
