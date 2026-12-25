extends "res://dev/test_steps.gd"
## Chụp sân tập và năm bài (cần GPU). Chạy: tools/shoot.sh lessons
## Sân nhìn từ trên cao và từ ngoài; mỗi bài đang tập (tài xế máy lái tới giữa bài) từ ghế lái và từ sau xe; một lượt quệt cọc để thấy cọc đổ.

const Main := preload("res://main.tscn")
const LessonRun := preload("res://lessons/lesson_run.gd")
const LessonTest := preload("res://dev/lesson_test.gd")

## Bài -> chụp khi xe tới gần điểm này (x, z) lần đầu, sau chừng này giây.
const MOMENTS := {
	"do_vao_chuong": [Vector2(-18.0, 17.5), 20.0], "do_song_song": [Vector2(24.2, 17.0), 15.0], "con_so_san": [Vector2(1.75, 24.0), 1.0],
	"de_pa_doc": [Vector2(1.9, -94.0), 14.0], "quay_dau": [Vector2(-23.5, -23.0), 17.0],
}
const NEAR := 1.6

var _dir: String
var _main: Node3D
var _drivers: LessonTest


func _init(dir: String) -> void:
	super()
	_dir = dir


func _ready() -> void:
	_main = Main.instantiate()
	_main.road = "san_tap"
	add_child(_main)
	if _main.error != "":
		get_tree().quit(1)
		return
	_drivers = LessonTest.new()
	await frames(60)
	await _views()
	for id: String in MOMENTS:
		await _practise(id, false)
	await _practise("do_vao_chuong", true)
	_drivers.free()
	get_tree().quit()


func _views() -> void:
	_main.hud.visible = false
	var camera := Camera3D.new()
	camera.far = _main.camera.far
	camera.cull_mask = _main.camera.cull_mask
	add_child(camera)
	camera.current = true
	_main.car.set_seen_from_inside(false)
	for v: Array in [["san_tren_cao", Vector3(0, 150, 1), Vector3(0, 0, -20), 60.0], ["san_nhin_cheo", Vector3(52, 34, 74), Vector3(-6, 0, 0), 55.0],
			["san_tu_doc", Vector3(9, 9, -112), Vector3(-6, 0, 10), 55.0], ["nha_dieu_hanh", Vector3(-2, 2.2, 38), Vector3(-12, 2, 62), 55.0]]:
		camera.fov = v[3]
		camera.look_at_from_position(v[1], v[2], Vector3.FORWARD if v[0] == "san_tren_cao" else Vector3.UP)
		await frames(20)
		await _save(v[0])
	camera.free()
	_main.camera.current = true
	_main.car.set_seen_from_inside(true)
	_main.hud.visible = true


func _practise(id: String, wrong: bool) -> void:
	var run := LessonRun.new(_main, id)
	_main.add_child(run)
	if run.begin() != "":
		get_tree().quit(1)
		return
	_drivers._run = run
	var car: Node3D = _main.car
	car.driver = _drivers._pilot(id, wrong)
	if wrong:
		await wait_for(func() -> bool: return run.result != "", 60.0)
		await frames(40)
		_main.camera.switch()
		await frames(50)
		await _save("coc_do")
	else:
		var at: Vector2 = MOMENTS[id][0]
		await wait_for(func() -> bool: return run.seconds() > MOMENTS[id][1] and Vector2(car.position.x, car.position.z).distance_to(at) < NEAR, 60.0)
		if run.seconds() > 59.0:
			push_error("%s: xe không tới chỗ chụp" % id)
		car.set_process(false)
		run.set_process(false)
		for view: String in ["ghe", "sau"]:
			await frames(50)
			await _save("%s_%s" % [id, view])
			_main.camera.switch()
		await frames(50)
		car.set_process(true)
	car.driver = null
	run.leave()
	run.free()
	if wrong:
		_main.camera.switch()


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, file])
