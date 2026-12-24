extends SceneTree
## In bảng phím cho README của gói (scripts/package.sh đọc các dòng bắt đầu bằng "@@").
## Tên, nhóm, phím và nút tay cầm lấy từ game/ui/key_guide.gd và Input Map, nên khớp với màn hình F1.


# Không dùng _init: lúc đó autoload Settings chưa có nên các script của game không dịch được.
func _initialize() -> void:
	var guide: GDScript = load("res://ui/key_guide.gd")
	var named := {}
	for group: Array in guide.GROUPS:
		print("@@", group[0])
		for action: String in group[1]:
			if not InputMap.has_action(action):
				continue
			named[action] = true
			var pad: PackedStringArray = guide.names_of(action, true)
			print("@@  %s: %s%s" % [" hoặc ".join(guide.names_of(action, false)), group[1][action], " [tay cầm: %s]" % " hoặc ".join(pad) if not pad.is_empty() else ""])
		print("@@")
	for action: String in guide.actions():
		if not named.has(action):
			push_error("Phím chưa có tên trong key_guide.gd: " + action)
			quit(1)
			return
	quit()
