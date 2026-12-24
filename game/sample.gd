extends Node3D
# Mẫu hình ảnh: Volvo S90 trên cao tốc, cabin nhìn từ ghế lái. Chạy: godot -- --shot <thư mục> [close]
# "close": chụp cận cảnh từng phần của xe thay cho 4 góc mẫu.
const LEN := 900.0
var cam := Camera3D.new()
var car: Node3D
var steer: Node3D
var views := []
var shot_dir := ""
var close := false
var frame := 0
var vi := 0
var acc := 0.0
var cnt := 0

func tex(n): return load("res://tex/%s.jpg" % n)
func pbr(n: String, scale: Vector3, tint := Color.WHITE) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex(n + "-col"); m.albedo_color = tint
	m.normal_enabled = true; m.normal_texture = tex(n + "-nor")
	m.roughness_texture = tex(n + "-rough"); m.uv1_triplanar = true; m.uv1_world_triplanar = true; m.uv1_scale = scale
	return m
func flat(c: Color, r := 0.6, me := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = r; m.metallic = me; return m
func box(s: Vector3, p: Vector3, m: Material) -> MeshInstance3D:
	var b := BoxMesh.new(); b.size = s; b.material = m
	var i := MeshInstance3D.new(); i.mesh = b; i.position = p; add_child(i); return i
func many(mesh: Mesh, xf: Array) -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh; mm.instance_count = xf.size()
	for i in xf.size(): mm.set_instance_transform(i, xf[i])
	var n := MultiMeshInstance3D.new(); n.multimesh = mm; add_child(n)
func bm(s: Vector3, m: Material) -> BoxMesh:
	var b := BoxMesh.new(); b.size = s; b.material = m; return b

func world() -> void:
	var e := Environment.new()
	var sk := Sky.new(); var pm := PanoramaSkyMaterial.new(); pm.panorama = load("res://tex/sky.hdr"); sk.sky_material = pm
	e.background_mode = Environment.BG_SKY; e.sky = sk; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX; e.tonemap_exposure = 1.0; e.adjustment_enabled = true; e.adjustment_saturation = 1.22; e.adjustment_contrast = 1.12
	e.ssao_enabled = true; e.ssao_radius = 0.6; e.ssil_enabled = true; e.ssr_enabled = true
	e.fog_enabled = true; e.fog_light_color = Color(0.68, 0.77, 0.86); e.fog_density = 0.00055; e.fog_sky_affect = 0.15; e.fog_aerial_perspective = 0.5
	e.glow_enabled = true; e.glow_intensity = 0.25
	var we := WorldEnvironment.new(); we.environment = e; add_child(we)
	var s := DirectionalLight3D.new(); s.rotation_degrees = Vector3(-48, 145, 0); s.light_energy = 2.2; s.light_color = Color(1, 0.95, 0.87)
	s.shadow_enabled = true; s.directional_shadow_max_distance = 160; s.light_angular_distance = 0.5; add_child(s)

func road() -> void:
	var asp := pbr("clean_asphalt", Vector3.ONE * 0.28, Color(0.62, 0.62, 0.65)); var grass := pbr("aerial_grass_rock", Vector3.ONE * 0.06, Color(0.5, 0.68, 0.28))
	var rice := pbr("aerial_grass_rock", Vector3(0.09, 0.09, 0.02), Color(0.55, 0.95, 0.2)); var white := flat(Color(0.86, 0.86, 0.83)); var steel := flat(Color(0.5, 0.52, 0.54), 0.45, 0.6); var con := flat(Color(0.33, 0.33, 0.31), 0.95)
	box(Vector3(27, 0.4, LEN * 2), Vector3(0, -0.2, 0), asp)
	for d in [-1, 1]:
		box(Vector3(9, 0.4, LEN * 2), Vector3(d * 18, -0.32, 0), grass); box(Vector3(500, 0.4, LEN * 2), Vector3(d * 272, -1.3, 0), rice)
		for x in [1.6, 9.4]: box(Vector3(0.2, 0.02, LEN * 2), Vector3(d * x, 0.005, 0), white)
	box(Vector3(1.4, 0.3, LEN * 2), Vector3(0, 0.12, 0), con)
	var dash := []; var post := []; var rail := []; var lamp := []; var bush := []
	for i in 120:
		for d in [-1, 1]: dash.append(Transform3D(Basis(), Vector3(d * 5.5, 0.005, -LEN + i * 15)))
	for i in 450:
		for x in [-13.2, 13.2, -0.85, 0.85]: post.append(Transform3D(Basis(), Vector3(x, 0.4, -LEN + i * 4)))
	many(bm(Vector3(0.15, 0.02, 6), white), dash); many(bm(Vector3(0.1, 0.8, 0.14), steel), post)
	# hộ lan lượn sóng hai gân
	for x in [-13.12, 13.12, -0.77, 0.77]:
		for y in [0.58, 0.72]:
			var c := CylinderMesh.new(); c.top_radius = 0.055; c.bottom_radius = 0.055; c.height = LEN * 2; c.radial_segments = 10; c.material = steel
			var i := MeshInstance3D.new(); i.mesh = c; i.rotation_degrees.x = 90; i.scale.x = 0.5; i.position = Vector3(x, y, 0); add_child(i)
		box(Vector3(0.02, 0.16, LEN * 2), Vector3(x, 0.65, 0), steel)
	var pole := CylinderMesh.new(); pole.top_radius = 0.07; pole.bottom_radius = 0.13; pole.height = 10; pole.material = steel
	for i in 45: lamp.append(Transform3D(Basis(), Vector3(0, 5, -LEN + 20 + i * 40)))
	many(pole, lamp); var arm := []; var head := []
	for i in 45:
		for d in [-1, 1]: arm.append(Transform3D(Basis(Vector3(0, 0, 1), d * -1.25), Vector3(d * 1.2, 10.25, -LEN + 20 + i * 40))); head.append(Transform3D(Basis(), Vector3(d * 2.5, 10.6, -LEN + 20 + i * 40)))
	var ar := CylinderMesh.new(); ar.top_radius = 0.045; ar.bottom_radius = 0.05; ar.height = 2.6; ar.material = steel; many(ar, arm); many(bm(Vector3(0.75, 0.09, 0.26), flat(Color(0.3, 0.32, 0.34))), head)
	# giá long môn
	for x in [1.0, 14.2]: box(Vector3(0.3, 7.6, 0.3), Vector3(x if x > 2 else 0.0, 3.8, -62), steel)
	for y in [6.3, 7.4]: box(Vector3(14.4, 0.16, 0.16), Vector3(7.1, y, -62), steel)
	for i in 14: var g := box(Vector3(0.07, 1.45, 0.07), Vector3(0.6 + i, 6.85, -62), steel); g.rotation.z = 0.75 * (1 if i % 2 else -1)
	box(Vector3(6.6, 2.3, 0.08), Vector3(6.6, 6.9, -61.75), flat(Color(0.01, 0.23, 0.12), 0.45)); 
	for q in [[Vector3(6.4, 0.06, 0.02), Vector3(6.6, 7.96, -61.7)], [Vector3(6.4, 0.06, 0.02), Vector3(6.6, 5.84, -61.7)], [Vector3(0.06, 2.1, 0.02), Vector3(3.42, 6.9, -61.7)], [Vector3(0.06, 2.1, 0.02), Vector3(9.78, 6.9, -61.7)]]: box(q[0], q[1], white)
	var l := Label3D.new(); l.text = "Hải Phòng  ↑"; l.font = load("res://tex/font.ttf"); l.font_size = 190; l.pixel_size = 0.0052; l.outline_size = 0; l.shaded = true; l.modulate = Color(0.95, 0.95, 0.95); l.position = Vector3(6.6, 6.9, -61.69); add_child(l)
	# núi đá vôi
	var n := FastNoiseLite.new(); n.frequency = 0.011; n.fractal_octaves = 5; var rock := pbr("aerial_grass_rock", Vector3.ONE * 0.012, Color(0.3, 0.45, 0.28))
	seed(4)
	for i in 34:
		var a := -PI * 0.5 + randf_range(-1.25, 1.25); var r := randf_range(560, 860); var h := randf_range(45, 120); var w := h * randf_range(0.9, 1.7); var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES); var R := 26; var off := Vector3(i * 91, 0, i * 37)
		for z in R + 1:
			for x in R + 1:
				var u := Vector2(x, z) / R * 2.0 - Vector2.ONE; var f: float = clampf(1.0 - pow(u.length(), 2.4), 0, 1); var p := Vector3(u.x * w, 0, u.y * w); p.y = h * f * (0.72 + 0.6 * n.get_noise_3dv(p * 2.2 + off)) - 3; st.add_vertex(p)
		for z in R:
			for x in R: var o := z * (R + 1) + x; for k in [o, o + 1, o + R + 1, o + 1, o + R + 2, o + R + 1]: st.add_index(k)
		st.generate_normals(); var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = rock; mi.position = Vector3(cos(a) * r, -2, sin(a) * r); add_child(mi)
	trees()

func trees() -> void:
	var im := Image.create(256, 256, true, Image.FORMAT_RGBA8); seed(11)
	for i in 120:
		var c := Vector2(128, 128) + Vector2.from_angle(randf() * TAU) * randf() * 95; var a := randf() * TAU; var col := Color.from_hsv(randf_range(0.22, 0.31), randf_range(0.5, 0.75), randf_range(0.25, 0.55))
		for y in range(-22, 23):
			for x in range(-22, 23):
				var q := Vector2(x, y).rotated(a); if q.x * q.x / 420.0 + q.y * q.y / 60.0 < 1.0: im.set_pixel(clampi(c.x + x, 0, 255), clampi(c.y + y, 0, 255), col.lightened(q.y * 0.02))
	im.generate_mipmaps(); var lm := StandardMaterial3D.new(); lm.albedo_texture = ImageTexture.create_from_image(im); lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; lm.cull_mode = BaseMaterial3D.CULL_DISABLED; lm.roughness = 0.9; lm.backlight_enabled = true; lm.backlight = Color(0.25, 0.32, 0.1)
	for v in 4:
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for b in 7:
			var o := Vector3(randf_range(-1.5, 1.5), randf_range(3.2, 5.6), randf_range(-1.5, 1.5)); var r := randf_range(0.9, 1.5)
			for k in 30:
				var d := Vector3(randfn(0, 1), randfn(0, 1) * 0.8, randfn(0, 1)).normalized(); var c := o + d * r * randf_range(0.5, 1); var u := d.cross(Vector3(randf(), randf(), randf())).normalized() * 0.55; var w := u.cross(Vector3(randf(), randf(), randf()) - Vector3.ONE * 0.5).normalized() * 0.55
				for q in [[-1, -1], [1, -1], [1, 1], [-1, -1], [1, 1], [-1, 1]]: st.set_normal((d + Vector3.UP * 0.6).normalized()); st.set_uv(Vector2(q[0] + 1, q[1] + 1) / 2.0); st.add_vertex(c + u * q[0] + w * q[1])
		var m := st.commit(); m.surface_set_material(0, lm); var xs := []; var ts := []
		for i in 170:
			var d := 1 if randf() < 0.5 else -1; var near := randf() < 0.35; var s := randf_range(0.7, 1.5); var p := Vector3(d * (randf_range(18, 26) if near else randf_range(90, 330)), -0.6, randf_range(-700, 200))
			xs.append(Transform3D(Basis(Vector3.UP, randf() * TAU).scaled(Vector3.ONE * s), p)); ts.append(Transform3D(Basis().scaled(Vector3.ONE * s), p + Vector3.UP * 2.0 * s))
		many(m, xs); var tr := CylinderMesh.new(); tr.top_radius = 0.09; tr.bottom_radius = 0.17; tr.height = 4.2; tr.material = flat(Color(0.25, 0.19, 0.14), 0.95); many(tr, ts)

func gps() -> void:
	var v := SubViewport.new(); v.size = Vector2i(520, 660); v.render_target_update_mode = SubViewport.UPDATE_ONCE; add_child(v)
	var c := Control.new(); c.size = Vector2(520, 660); v.add_child(c); var f: Font = load("res://tex/font.ttf")
	c.draw.connect(func():
		c.draw_rect(Rect2(0, 0, 520, 660), Color("1c3a30")); seed(8)
		for i in 26: c.draw_rect(Rect2(randf() * 480, randf() * 600, randf_range(40, 150), randf_range(40, 130)), Color("23473a").lerp(Color("183228"), randf()))
		for l in [[0, 480, 520, 330], [90, 0, 200, 660], [0, 170, 520, 250], [420, 0, 370, 660]]: c.draw_line(Vector2(l[0], l[1]), Vector2(l[2], l[3]), Color("5c7a70"), 7, true)
		var p := PackedVector2Array(); for i in 30: p.append(Vector2(300 + sin(i * 0.17) * 46 - 40, 660 - i * 23))
		c.draw_polyline(p, Color("0d5a34"), 34, true); c.draw_polyline(p, Color("2fd07b"), 20, true)
		c.draw_colored_polygon(PackedVector2Array([Vector2(300, 420), Vector2(330, 495), Vector2(300, 478), Vector2(270, 495)]), Color.WHITE)
		c.draw_rect(Rect2(0, 0, 520, 104), Color("0f1a26")); c.draw_string(f, Vector2(28, 66), "Hải Phòng", HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Color.WHITE); c.draw_string(f, Vector2(350, 66), "Đi thẳng", HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color("f2a71b")))
	var q := QuadMesh.new(); q.size = Vector2(0.158, 0.2); var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_texture = v.get_texture(); m.albedo_color = Color(0.8, 0.8, 0.8); q.material = m
	var i := MeshInstance3D.new(); i.mesh = q; var sc = car.find_child("Screen", true, false); i.position = sc.global_position + Vector3(0, 0, 0.012); i.rotation.x = -atan2(0.081, 0.198); add_child(i)

func each(n: Node, f: Callable) -> void:
	if n is MeshInstance3D: for i in n.mesh.get_surface_count(): f.call(n, i, n.mesh.surface_get_material(i))
	for c in n.get_children(): each(c, f)
func place(n: String, p: Vector3, back := false, col = null) -> Node3D:
	var o: Node3D = load("res://models/%s.glb" % n).instantiate(); o.position = p; if back: o.rotation.y = PI
	add_child(o); return o

func mirror(p: Vector3, size: Vector2, ry: float, rx: float, cam_yaw: float, fov: float, px: Vector2i) -> void:
	var v := SubViewport.new(); v.size = px; v.render_target_update_mode = SubViewport.UPDATE_ALWAYS; v.msaa_3d = Viewport.MSAA_2X; add_child(v)
	var c := Camera3D.new(); c.fov = fov; c.position = car.position + p + Vector3(signf(p.x) * 0.12, 0, 0.12) if absf(p.x) > 0.5 else car.position + Vector3(0, 1.25, 2.5); c.rotation = Vector3(-0.04, PI + cam_yaw, 0); c.cull_mask = 1; v.add_child(c); c.current = true
	var q := QuadMesh.new(); q.size = size; var sh := Shader.new()
	sh.code = "shader_type spatial; render_mode unshaded; uniform sampler2D t: source_color, filter_linear_mipmap; uniform vec2 s; void fragment(){ vec2 p=abs(UV-0.5)*s; float r=min(s.x,s.y)*0.3; vec2 d=max(p-(s*0.5-r),0.0); if(length(d)>r) discard; ALBEDO=texture(t,vec2(1.0-UV.x,UV.y)).rgb*0.85; }"
	var m := ShaderMaterial.new(); m.shader = sh; m.set_shader_parameter("t", v.get_texture()); m.set_shader_parameter("s", size); q.material = m
	var i := MeshInstance3D.new(); i.mesh = q; i.position = car.position + p; i.rotation = Vector3(rx, ry, 0); add_child(i)

func _ready() -> void:
	var a := OS.get_cmdline_user_args(); if a.size() > 1: shot_dir = a[1]
	world(); road()
	car = place("volvo", Vector3(3.6, 0, 0), true)
	each(car, func(o, i, m):
		if m == null: return
		if m.resource_name in ["Glass", "Black_Glass"] and m.resource_name == "Glass":
			var g := StandardMaterial3D.new(); g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; g.albedo_color = Color(0.75, 0.85, 0.85, 0.07); g.roughness = 0.03; g.metallic_specular = 0.6; o.set_surface_override_material(i, g)
		elif m.resource_name == "Car_Paint":
			var p := StandardMaterial3D.new(); p.albedo_color = Color(0.82, 0.83, 0.84); p.metallic = 0.15; p.roughness = 0.35; p.clearcoat_enabled = true; p.clearcoat = 1.0; p.clearcoat_roughness = 0.03; o.set_surface_override_material(i, p))
	steer = car.find_child("Steering", true, false)
	for n in ["Steering", "Screen", "Speedo", "MirrorGlass", "RearMirror", "WheelFL"]:
		var o = car.find_child(n, true, false); if o: print("@@", n, " ", o.global_position - car.position, " ", o.get_aabb().size)
	place("suv", Vector3(3.6, 0, -58)); place("citybus", Vector3(7.5, 0, -46)); place("sedan", Vector3(7.5, 0, 26)); place("hatchback", Vector3(3.6, 0, 40)); place("minivan", Vector3(-3.6, 0, -70), true); place("postvan", Vector3(-7.5, 0, -110), true)
	var f := OmniLight3D.new(); f.position = car.position + Vector3(0, 1.35, 0.1); f.omni_range = 2.2; f.light_energy = 0.35; f.light_color = Color(0.9, 0.95, 1); add_child(f)
	add_child(cam); cam.near = 0.03; cam.far = 1500
	mirror(Vector3(-0.905, 1.045, -0.535), Vector2(0.18, 0.115), 0.28, 0.0, -0.1, 26, Vector2i(512, 328)); mirror(Vector3(0.905, 1.045, -0.535), Vector2(0.18, 0.115), -0.5, 0.0, 0.1, 26, Vector2i(512, 328)); mirror(Vector3(0.0, 1.249, -0.385), Vector2(0.2, 0.05), -0.32, 0.12, 0.0, 14, Vector2i(768, 192)); gps()
	var eye := car.position + Vector3(-0.383, 1.14, 0.03)
	views = [["cabin", eye, Vector3(-0.17, -0.1, 0), 64.0], ["cabin2", eye, Vector3(-0.14, 0.32, 0), 58.0], ["ngoai", car.position + Vector3(-3.4, 1.3, -5.4), null, 42.0], ["sau", car.position + Vector3(-1.2, 2.2, 7.5), null, 50.0]]
	close = a.size() > 2 and a[2] == "close"
	if close: views = closeups(); fine_quality()
	view(0)
# Góc cận cảnh: tên, vị trí máy ảnh và điểm nhìn tính từ gốc xe (mũi xe về -Z, ghế lái ở -X), góc mở ống kính.
func closeups() -> Array:
	var r := []
	for q in [["cua_ngoai", Vector3(-2.5, 1.25, -0.95), Vector3(-0.9, 0.78, -0.25), 42.0], ["tam_cua", Vector3(-0.2, 1.05, 0.1), Vector3(-0.85, 0.7, -0.38), 62.0],
			["dau_xe", Vector3(-0.45, 0.85, -3.7), Vector3(0, 0.6, -2.4), 34.0], ["luoi_tan_nhiet", Vector3(-0.12, 0.72, -3.0), Vector3(0, 0.64, -2.42), 40.0],
			["duoi_xe", Vector3(-0.7, 1.15, 4.0), Vector3(0, 0.7, 2.3), 42.0], ["nap_cop", Vector3(0.1, 1.0, 3.1), Vector3(0.1, 0.82, 2.35), 45.0],
			["vo_lang", Vector3(-0.383, 1.02, -0.05), Vector3(-0.383, 0.81, -0.6), 50.0], ["tap_lo", Vector3(-0.05, 1.12, 0.0), Vector3(0.05, 0.82, -0.8), 62.0],
			["tru_a", Vector3(-0.383, 1.14, 0.03), Vector3(-0.72, 1.12, -0.75), 50.0], ["mam_banh", Vector3(-1.95, 0.5, -1.85), Vector3(-0.88, 0.36, -1.58), 40.0],
			["guong", Vector3(-1.55, 1.2, -1.25), Vector3(-0.93, 1.03, -0.58), 34.0], ["nut_kinh", Vector3(-0.5, 0.98, -0.2), Vector3(-0.74, 0.7, -0.42), 40.0], ["ghe", Vector3(0.05, 1.2, -0.75), Vector3(-0.3, 0.75, 0.2), 65.0]]:
		r.append([q[0], car.position + q[1], car.position + q[2], q[3]])
	return r
# Bóng đổ và SSAO mặc định tính thô nên mép bị răng cưa, SSR rắc chấm sáng lên cạnh nhỏ. Cận cảnh nâng hoặc tắt chúng để soi đúng lưới xe.
func fine_quality() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_8X
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_ULTRA, false, 0.5, 4, 50, 300)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_ULTRA, false, 0.5, 4, 50, 300)
	for n in get_children():
		if n is DirectionalLight3D: n.directional_shadow_max_distance = 16
		elif n is WorldEnvironment: n.environment.ssr_enabled = false
func view(i: int) -> void:
	var v = views[i]; cam.fov = v[3]; cam.position = v[1]
	if v[2] == null: cam.look_at(car.position + Vector3(0, 0.75, 0)) 
	elif close: cam.look_at(v[2])
	else: cam.rotation = v[2]
func _process(dt: float) -> void:
	frame += 1; if frame > 30: acc += dt; cnt += 1
	if frame < (15 if close else 100): return
	if not close: print("@@FPS ", views[vi][0], " ", snappedf(cnt / acc, 0.1), " draw ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " tri ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " vram MB ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
	if shot_dir != "": get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shot_dir, views[vi][0]])
	vi += 1; frame = 0; acc = 0.0; cnt = 0
	if vi >= views.size(): get_tree().quit()
	else: view(vi)
