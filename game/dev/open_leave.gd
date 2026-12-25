extends "res://dev/test_steps.gd"
## Bảo vệ: V04-10 "mở và rời cảnh lái 200 lượt liền không sập, không có ERROR về luồng trong log". Chạy tay bằng scripts/test-open-leave.sh, không
## nằm trong scripts/test.sh vì mỗi lượt dựng cả cảnh lái.
##
## Mỗi lượt mở vỏ game như người chơi mở rồi rời cảnh lúc luồng phụ còn đang dựng, bằng một trong ba đường: đóng cả vỏ game lúc đang lái, đổi
## sang mạng khác, về menu chính. Bảng chỉ số chung của lưới được đưa về rỗng trước mỗi lượt, nên lượt nào cũng như lần đầu mở game: lỗi cũ chỉ
## xảy ra lúc bảng đó còn đang dài ra. ROUNDS, FIRST: số lượt và số thứ tự lượt đầu, để chia cho nhiều tiến trình.

const Shell := preload("res://ui/shell.gd")
const Kit := preload("res://world/town/kit.gd")
const OTHER_ROAD := "cao_toc_mau"
## Rời cảnh sau chừng này khung hình kể từ lúc được lái.
const WAITS: Array[int] = [0, 1, 3, 7, 15, 40]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var first := int(OS.get_environment("FIRST"))
	var rounds := maxi(1, int(OS.get_environment("ROUNDS")))
	var busy := 0
	var opened := 0
	for n in range(first, first + rounds):
		var from := Time.get_ticks_msec()
		Kit._pattern = PackedInt32Array()
		var shell := Shell.new()
		add_child(shell)
		while shell.world == null or not get_tree().paused:
			await get_tree().process_frame
		if shell.world.error != "":
			check("scene_opens_%d" % n, shell.world.error, "")
		opened += 1
		shell._drive()
		for i in WAITS[n / 3 % WAITS.size()]:
			await get_tree().process_frame
		var making: int = shell.world.stream._making.size()
		busy += int(making > 0)
		match n % 3:
			1:
				# Chọn tuyến khác là việc của menu, nên phải tạm dừng trước như người chơi.
				shell.pause()
				await shell.open_route(OTHER_ROAD)
			2:
				shell.pause()
				shell.act("main_menu")
		remove_child(shell)
		shell.free()
		get_tree().paused = false
		await frames(2)
		print("[DRIVE] lượt %d: kiểu %d, %d việc đang dựng lúc rời, %d ms" % [n, n % 3, making, Time.get_ticks_msec() - from])
	print("[DRIVE] đã mở và rời %d lượt, %d lượt rời lúc luồng phụ đang dựng" % [opened, busy])
	check("rounds", opened, rounds)
	check("left_while_building", busy > 0, true)
	finish()
