extends Node
## Khung chung cho test viết theo từng bước: `await frames(n)`, gửi phím giả, kiểm, rồi `finish()`.
## Dùng nhịp cố định --fixed-fps 60. Chạy được cả khi game đang tạm dừng.

const SOLID := 1

var failures := 0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Chờ tới sau khi mọi node đã chạy xong `n` khung hình.
func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func seconds(t: float) -> void:
	await frames(roundi(t * 60))


## Chờ tới khi `done` đúng; quá giờ thì trả false.
func wait_for(done: Callable, limit: float) -> bool:
	for i in roundi(limit * 60):
		if done.call():
			return true
		await frames(1)
	return done.call()


## Như `wait_for`, tính là một điều kiện của bài; ghi cả thời gian đã mất lẫn hạn, để thấy bài còn cách hạn bao xa.
func check_within(what: String, done: Callable, limit: float) -> void:
	var from := Engine.get_process_frames()
	check(what, await wait_for(done, limit), true)
	print("[DRIVE] %s: %.0f s, hạn %.0f s" % [what, (Engine.get_process_frames() - from) / 60.0, limit])


## Gửi phím qua hệ thống input của Godot, như bàn phím thật.
func key(code: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)


func tap(code: Key) -> void:
	key(code, true)
	await frames(2)
	key(code, false)
	await frames(2)


## Bãi phẳng rộng đặt trên cao, không có gì để đụng.
func add_flat_ground(at: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(6000, 2, 6000)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = -1
	var body := StaticBody3D.new()
	body.collision_layer = SOLID
	body.position = at
	body.add_child(shape)
	add_child(body)


func check(what: String, actual: Variant, expected: Variant) -> void:
	var ok: bool = typeof(actual) == typeof(expected) and actual == expected
	if not ok:
		failures += 1
	print("[DRIVE] %s %s actual=%s expected=%s" % ["PASS" if ok else "FAIL", what, actual, expected])


func finish() -> void:
	print("[DRIVE] RESULT %s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(1 if failures else 0)
