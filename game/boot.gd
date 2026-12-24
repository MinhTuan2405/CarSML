extends Node
## Cảnh khởi động: chạy smoke test khi có --smoke-test, còn lại mở cảnh chính.

const MAIN_SCENE := "res://sample.tscn"
const SmokeTest := preload("res://smoke_test.gd")


func _ready() -> void:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if args.has("--smoke-test"):
		get_tree().quit(SmokeTest.new().run())
	else:
		get_tree().change_scene_to_file.call_deferred(MAIN_SCENE)
