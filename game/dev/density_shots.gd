extends "res://dev/quality_shots.gd"
## Chụp cùng một góc ghế lái ở bốn mức mật độ giao thông (cần GPU): chờ đèn ở ngã tư phố, và giữa cao tốc. `ghep_*` xếp bốn mức thành hai hàng: Thưa, Bình thường,
## rồi Đông, Ùn tắc. Chạy: tools/shoot.sh density
## Xe rải theo mức rồi chạy `RUN` giây cho hàng chờ hình thành, người chơi đứng ở chỗ chụp; ở ngã tư thì chụp lúc đèn vừa đỏ được một lúc.

const DENSITIES := ["thua", "binh_thuong", "dong", "un_tac"]
const RUN := 45.0


func _ready() -> void:
	var main: Node3D = Main.instantiate()
	add_child(main)
	if main.error != "":
		get_tree().quit(1)
		return
	main.hud.visible = false
	for spot: Array in SPOTS:
		var together: Array[Image] = []
		for level: String in DENSITIES:
			main.traffic.level = level
			_stand(main, spot[1], spot[2])
			RenderingServer.render_loop_enabled = false
			await seconds(RUN)
			if spot[0] == "nga_tu":
				await wait_for(func() -> bool:
					var l: Dictionary = main.signals.light_for(spot[1], 1, "straight")
					return l.light == "red" and l.left < 8.0, 120.0)
			RenderingServer.render_loop_enabled = true
			await seconds(1)
			await _save("%s_%s" % [spot[0], level])
			together.append(get_viewport().get_texture().get_image())
			print("@@%s %s: %d xe trên mạng, %d xe trong tầm vẽ" % [spot[0], level, main.traffic.core.call("count"), main.traffic.cars().size()])
		var rows := [_join([together[0], together[1]]), _join([together[2], together[3]])]
		var sheet := Image.create(rows[0].get_width(), rows[0].get_height() * 2, false, Image.FORMAT_RGB8)
		for i in 2:
			sheet.blit_rect(rows[i], Rect2i(Vector2i.ZERO, rows[i].get_size()), Vector2i(0, rows[i].get_height() * i))
		sheet.save_png("%s/ghep_%s.png" % [_dir, spot[0]])
	get_tree().quit()
