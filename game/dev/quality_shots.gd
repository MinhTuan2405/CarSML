extends "res://dev/route_shots.gd"
## Chụp cùng một góc ở ba mức đồ họa (cần GPU), đổi mức trong lúc cảnh đang chạy như người chơi đổi trong Cài đặt: ở ngã tư phố và trên cao tốc,
## từ ghế lái và từ sau xe. Mỗi góc có thêm ảnh `ghep_*` đặt ba mức cạnh nhau (Thấp, Vừa, Cao). Chạy: tools/shoot.sh quality

const Benchmark := preload("res://dev/benchmark.gd")

const LEVELS := {"low": "thap", "medium": "vua", "high": "cao"}
## [tên, đoạn, lý trình trên đoạn (âm là tính từ cuối đoạn)].
const SPOTS := [["nga_tu", "dai_lo_1", -35.0], ["cao_toc", "ct_2", 300.0]]


func _ready() -> void:
	var main: Node3D = Main.instantiate()
	add_child(main)
	if main.error != "":
		get_tree().quit(1)
		return
	main.hud.visible = false
	for spot: Array in SPOTS:
		_stand(main, spot[1], spot[2])
		await seconds(3)
		for eye: String in ["ghe", "sau"]:
			if eye == "sau":
				main.camera.switch()
				await seconds(2)
			var together: Array[Image] = []
			for level: String in LEVELS:
				Benchmark.use_level(level)
				main.apply_quality(Settings.GRAPHICS[level])
				await seconds(1.5)
				var shot := "%s_%s_%s" % [spot[0], eye, LEVELS[level]]
				await _save(shot)
				together.append(get_viewport().get_texture().get_image())
				print("@@%s lệnh vẽ %d, tam giác %d, bộ nhớ hình %d MB" % [shot, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])
				if eye == "ghe":
					for v: SubViewport in main.mirrors.viewports:
						v.get_texture().get_image().save_png("%s/%s_%s.png" % [_dir, shot, v.name])
			_join(together).save_png("%s/ghep_%s_%s.png" % [_dir, spot[0], eye])
		main.camera.switch()
	get_tree().quit()


func _stand(main: Node3D, segment: String, along: float) -> void:
	var path: RefCounted = main.path
	var i: int = path.segments.find(segment)
	var s: float = path.starts[i] + along if along >= 0.0 else path.starts[i + 1] + along
	var here: Vector3 = path.at(s, path.drive_x(s))
	var ahead: Vector3 = path.at(s + 2.0, path.drive_x(s + 2.0))
	main.car.driver = null
	main.car._sim.call("set_input", 0.0, 1.0, 0.0, 1.0)
	main.car.reset(Transform3D(Basis.looking_at((ahead - here) * Vector3(1, 0, 1)), here))
	main.place.x = s
	main._track()
	main.traffic.restart()
	main.camera.snap()


static func _join(images: Array[Image]) -> Image:
	var w := images[0].get_width()
	var h := images[0].get_height()
	var out := Image.create(w * images.size(), h, false, Image.FORMAT_RGB8)
	for i in images.size():
		images[i].convert(Image.FORMAT_RGB8)
		out.blit_rect(images[i], Rect2i(0, 0, w, h), Vector2i(w * i, 0))
	return out
