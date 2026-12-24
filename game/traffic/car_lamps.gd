extends Node3D
## Đèn của một xe do máy lái: kính đèn sáng lên và quầng sáng lúc trời tối. Lõi (`CarSmlTraffic`, crates/godot/src/traffic_lamps.rs) quyết
## định đèn nào sáng; ở đây chỉ đổi tham số riêng của xe trong vật liệu dùng chung, nên thêm xe không thêm vật liệu.
##
## tools/prep_traffic.py tách kính đèn của model thành lưới `Lamps`, mỗi loại đèn một vật liệu Lamp_*. `prepare` gộp chúng lại thành một mặt
## lưới mang mã đèn ở từng đỉnh: xe nào cũng chỉ một lệnh vẽ cho mọi đèn. Chưa dựng model thì vẫn giữ trạng thái, chỉ không có gì để vẽ.

const Lod := preload("res://world/lod.gd")
const GLASS := preload("res://traffic/car_lamps.gdshader")
const HALO := preload("res://traffic/car_halo.gdshader")

## Bit trong `lamps` của `CarSmlTraffic.near`.
const BRAKE := 1
const LEFT := 2
const RIGHT := 4
## Mã đèn trong UV2.x là chỗ trong danh sách này cộng một; đèn khác (sương mù, lùi) là 0, không bao giờ sáng.
const LAMPS := ["Lamp_Low", "Lamp_Tail", "Lamp_Turn_L", "Lamp_Turn_R", "Lamp_Marker"]
const GLASS_FAR := 900.0
const HALO_FAR := 900.0

static var _halo_material: ShaderMaterial

## Đèn đang sáng: x đèn chiếu gần, y kính đỏ phía sau (1 đèn hậu, 2 đèn phanh), z xi nhan trái, w xi nhan phải.
var lit := Vector4.ZERO

var _glass: MeshInstance3D
var _halo: MeshInstance3D


## Lưới kính, lưới quầng và vật liệu của một loại xe từ node `Lamps` của model. Rỗng khi model dựng từ trước lúc có đèn.
static func prepare(model: Node3D) -> Dictionary:
	var source := model.find_child("Lamps", true, false) as MeshInstance3D
	if source == null:
		push_warning("Model %s không có đèn, chạy lại tools/build_models.sh traffic" % model.name)
		return {}
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var codes := PackedVector2Array()
	var index := PackedInt32Array()
	# [mã đèn, bên phải] -> [tổng diện tích, tổng tâm nhân diện tích], để đặt quầng ở giữa mặt đèn.
	var middles := {}
	var texture: Texture2D
	for i in source.mesh.get_surface_count():
		var material: StandardMaterial3D = source.mesh.surface_get_material(i)
		texture = material.albedo_texture
		var code := LAMPS.find(material.resource_name) + 1
		var arrays := source.mesh.surface_get_arrays(i)
		var first := points.size()
		var own: PackedVector3Array = source.transform * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		points.append_array(own)
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])
		uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
		for n in own.size():
			codes.append(Vector2(code, 0))
		for n: int in arrays[Mesh.ARRAY_INDEX]:
			index.append(first + n)
		if code in [1, 2]:
			_add_middles(middles, code, own, arrays[Mesh.ARRAY_INDEX])
	var glass := ArrayMesh.new()
	glass.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(points, normals, uvs, codes, index))
	var paint := ShaderMaterial.new()
	paint.shader = GLASS
	paint.set_shader_parameter("glass", texture)
	glass.surface_set_material(0, paint)
	return {"glass": glass, "halo": _halo_mesh(middles)}


static func _add_middles(middles: Dictionary, code: int, points: PackedVector3Array, index: PackedInt32Array) -> void:
	for n in range(0, index.size(), 3):
		var a := points[index[n]]
		var b := points[index[n + 1]]
		var c := points[index[n + 2]]
		var area := (b - a).cross(c - a).length()
		var center := (a + b + c) / 3.0
		var sum: Array = middles.get_or_add([code, center.x < 0.0], [0.0, Vector3.ZERO])
		sum[0] += area
		sum[1] += center * area


## Mỗi đèn một ô vuông, cả bốn đỉnh nằm ở tâm đèn; shader kéo ra thành ô quay về người xem.
static func _halo_mesh(middles: Dictionary) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var codes := PackedVector2Array()
	var index := PackedInt32Array()
	for lamp: Array in middles:
		var first := points.size()
		var center: Vector3 = middles[lamp][1] / middles[lamp][0]
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			points.append(center)
			# Model quay mặt về +Z.
			normals.append(Vector3.BACK if lamp[0] == 1 else Vector3.FORWARD)
			uvs.append(corner)
			codes.append(Vector2(lamp[0], 0))
		for n: int in [0, 1, 2, 0, 2, 3]:
			index.append(first + n)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(points, normals, uvs, codes, index))
	if _halo_material == null:
		_halo_material = ShaderMaterial.new()
		_halo_material.shader = HALO
	mesh.surface_set_material(0, _halo_material)
	# Quầng ở xa rộng tới 10 m (FAR_SIZE trong shader), Godot phải biết để không cắt nhầm ở mép màn hình.
	mesh.custom_aabb = mesh.get_aabb().grow(5.0)
	return mesh


static func _arrays(points: PackedVector3Array, normals: PackedVector3Array, uvs: PackedVector2Array, codes: PackedVector2Array, index: PackedInt32Array) -> Array:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = points
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_TEX_UV2] = codes
	out[Mesh.ARRAY_INDEX] = index
	return out


## `made` là kết quả của `prepare`, hoặc rỗng.
func _init(made: Dictionary) -> void:
	if made.is_empty():
		return
	_glass = _add(made.glass, GLASS_FAR)
	_halo = _add(made.halo, HALO_FAR)
	_halo.visible = false


func _add(mesh: Mesh, far: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(Lod.give(node, far, Lod.FIXED))
	return node


## Chỉ bật đèn chiếu gần, cho đèn trước của xe máy: sáng cả ban ngày, quầng thì chỉ lúc trời tối.
func show_low(dark: bool) -> void:
	if _glass and (lit.x != 1.0 or _halo.visible != dark):
		lit = Vector4(1, 0, 0, 0)
		_glass.set_instance_shader_parameter("lit", lit)
		_halo.set_instance_shader_parameter("lit", lit)
		_halo.visible = dark


## `lamps` là các bit ở trên, đã tính nhịp nháy; `dark` là trời tối: bật đèn chiếu gần và đèn hậu.
func show_lamps(lamps: int, dark: bool) -> void:
	var now := Vector4(float(dark), 2.0 if lamps & BRAKE else float(dark), float(lamps & LEFT != 0), float(lamps & RIGHT != 0))
	if now == lit:
		return
	lit = now
	if _glass:
		_glass.set_instance_shader_parameter("lit", now)
		_halo.set_instance_shader_parameter("lit", now)
		_halo.visible = dark
