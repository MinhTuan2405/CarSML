extends "res://dev/signs_test.gd"
## Bảo vệ: V03-04 "biển và đèn đúng vị trí, nhìn rõ từ ghế lái"; V04-07 (ba chỗ trống trên tuyến có biển).
## `--drive-test hnhp_signs`: biển và đèn của tuyến đang chơi, dựng cùng phố, ngoại thành và cây như trong game. Các phép kiểm ở signs_test.gd.

const RouteScenery := preload("res://world/route_scenery.gd")
## Cây xa hơn mức này tính từ mọi biển và nút có đèn thì không che được gì.
const NEAR := 75.0


func _init() -> void:
	file = "ha_noi_hai_phong_01"
	# Mỗi nhánh vào nút có đèn một cụm: ba ngã tư, hai ngã ba.
	heads = 18


func _ready() -> void:
	check("loads", _path.load_file(file), "")
	_signs = Signs.new(_path.net)
	_signals = Signals.new(_path.net)
	var scenery := RouteScenery.new(_path, _signs)
	var side := Grove.new(_path)
	for n: Node in [Road.new(_path), _signs, _signals, scenery, side]:
		add_child(n)
	var places: Array[Vector3] = []
	for p: Dictionary in _signs.plates:
		places.append(p.transform.origin)
	for head: Dictionary in _signals.heads:
		places.append(head.repeater.origin)
	for t: Array in side.trees:
		_keep_near(side.meshes[t[1]], t[0], places)
	for s: Node3D in scenery.strips:
		for c: Dictionary in s._chunks:
			for kind: int in c.trees:
				for at: Transform3D in c.trees[kind]:
					_keep_near(Trees.get_meshes(kind)[0], at, places)
	await _settle()
	_plates()
	_lamps()
	var codes := {}
	for p: Dictionary in _signs.plates:
		codes[p.slot] = codes.get(p.slot, []) + [p.code]
	check("merge_exit_and_parking_are_told", [codes.get("nhap_lan"), codes.get("loi_ra_gan"), codes.get("bao_bai_dich")], [["IE.467b"], ["IE.464a"], ["S.502", "I.408"]])
	await _see("route")
	_trees_off_the_roads()
	finish()


func _keep_near(mesh: Mesh, at: Transform3D, places: Array[Vector3]) -> void:
	if places.any(func(p: Vector3) -> bool: return p.distance_squared_to(at.origin) < NEAR * NEAR):
		_add_tree(mesh, at)
