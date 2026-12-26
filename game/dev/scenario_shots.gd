extends "res://dev/test_steps.gd"
## Chụp các tình huống bất ngờ (cần GPU). Chạy: tools/shoot.sh scenario. SCENARIO_VIEWS=ten1,ten2 để chỉ chụp vài cách diễn.
## Mỗi cách diễn: từ ghế lái lúc dấu hiệu đầu tiên, lúc nguy hiểm nhất và sau khi xong (có câu báo); lúc nguy hiểm nhất nhìn thêm từ trên cao và cận cảnh vai.
## Tài xế là `LatePilot`: chậm 1 giây, như bài thử hnhp_scenarios.

const Main := preload("res://main.tscn")
const Stage := preload("res://dev/scenario_stage.gd")
const LatePilot := preload("res://dev/late_pilot.gd")
## Tên ảnh -> mã, giây sau lúc bắt đầu của dấu hiệu đầu tiên và của lúc nguy hiểm nhất.
const VIEWS := {
	"phanh_gap": ["phanh_gap/nguoi_buoc_xuong", 0.8, 2.4],
	"cat_dau_xi_nhan": ["cat_dau/co_xi_nhan", 0.5, 2.6],
	"cat_dau_khong_xi_nhan": ["cat_dau/khong_xi_nhan", 0.9, 2.0],
	"cat_dau_xe_may": ["cat_dau/xe_may_tat_le", 1.1, 2.2],
	"nguoi_bang_ngang": ["nguoi_bang_ngang/sau_xe_do", 0.9, 3.4],
	"xe_hong": ["xe_hong/chet_may", 0.4, 8.0],
}
const PATIENCE := 120.0

var _main: Node3D
var _above := Camera3D.new()
var _dir: String


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	_main = Main.instantiate()
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_main.traffic.level = "binh_thuong"
	add_child(_above)
	_above.fov = 50.0
	_above.far = _main.camera.far
	_above.cull_mask = _main.camera.cull_mask
	var only := OS.get_environment("SCENARIO_VIEWS").split(",", false)
	for view: String in VIEWS:
		if only.is_empty() or view in only:
			await _show(view, VIEWS[view][0], VIEWS[view][1], VIEWS[view][2])
	get_tree().quit()


func _show(view: String, id: String, first: float, worst: float) -> void:
	RenderingServer.render_loop_enabled = false
	Stage.open(_main, id, 1)
	_main.car.driver = LatePilot.new(_main.path, _main.place.x, _main.signals, _main.traffic)
	var core: RefCounted = _main.traffic.core
	if not await wait_for(func() -> bool: return core.call("scenario").get("playing", false), PATIENCE):
		print("@@ERROR: %s không bắt đầu" % id)
		return
	var now: Dictionary = core.call("scenario")
	await seconds(first)
	await _lit(now, id == "cat_dau/co_xi_nhan")
	await _save(view + "_1_dau_hieu")
	RenderingServer.render_loop_enabled = false
	await seconds(worst - first)
	await _lit(now)
	await _save(view + "_2_nguy_hiem")
	await _from_outside(view, now)
	RenderingServer.render_loop_enabled = false
	await wait_for(func() -> bool: return _main.hud.banner_text() != "", PATIENCE)
	await seconds(0.5)
	await _save(view + "_3_sau_do")


## Xe hỏng nháy đèn, hay xe bên đang xi nhan (`signals`): chờ tới nhịp đang sáng.
func _lit(now: Dictionary, signals := false) -> void:
	if not signals and not now.id.begins_with("xe_hong"):
		return
	var lamp := func(on: bool) -> bool: return _main.traffic.core.call("car", now.cars[0]).get("left_lamp", on) == on
	await wait_for(lamp.bind(false), 2.0)
	await wait_for(lamp.bind(true), 2.0)


## Từ trên cao thấy cả xe người chơi lẫn vai; cận cảnh thì ngang tầm người, từ phía người chơi nhìn tới.
func _from_outside(view: String, now: Dictionary) -> void:
	var core: RefCounted = _main.traffic.core
	var actor: Transform3D
	if not now.people.is_empty():
		actor = core.call("walker", now.people[0]).at
	else:
		actor = core.call("car", now.cars[0]).at
	var me: Transform3D = _main.car.global_transform
	_main.car.set_seen_from_inside(false)
	_main.hud.visible = false
	# Ngay trên lòng đường, dưới tán cây: cao hơn thì lá che hết.
	_above.look_at_from_position(me.origin + me.basis * Vector3(-1.5, 6.5, 9.0), (me.origin + actor.origin) / 2.0)
	_above.make_current()
	await _lit(now)
	await _save(view + "_tren_cao")
	var near := actor.origin + me.basis * Vector3(-2.2, 1.6, 7.0)
	_above.look_at_from_position(near, actor.origin + Vector3(0, 0.8, 0))
	await _lit(now)
	await _save(view + "_can_canh")
	_main.hud.visible = true
	_main.car.set_seen_from_inside(true)
	_main.camera.make_current()


func _save(file: String) -> void:
	RenderingServer.render_loop_enabled = true
	await frames(4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
