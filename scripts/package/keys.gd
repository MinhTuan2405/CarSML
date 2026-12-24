extends SceneTree
## In bảng phím cho README của gói (scripts/package.sh đọc các dòng bắt đầu bằng "@@").
## Tên, nhóm và phím lấy từ game/ui/key_guide.gd và Input Map, nên khớp với màn hình F1.


func _init() -> void:
	var guide: GDScript = load("res://ui/key_guide.gd")
	var named := {}
	for group: Array in guide.GROUPS:
		print("@@", group[0])
		for action: String in group[1]:
			if not InputMap.has_action(action):
				continue
			named[action] = true
			print("@@  %s: %s" % [" hoặc ".join(guide.keys_of(action)), group[1][action]])
		print("@@")
	for action: String in guide.actions():
		if not named.has(action):
			push_error("Phím chưa có tên trong key_guide.gd: " + action)
			quit(1)
			return
	quit()
