extends Node3D
## 开发用人物预览：并排渲染 figures_v10 六人，检查比例、发型、帽徽、坐姿与手部。

func _ready() -> void:
	var f := FileAccess.open("res://data/prototype/gouba_meeting.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var figs: Dictionary = data.get("figures_v10", {})
	var ids := ["VP-M", "VP-E", "VP-Z", "VP-N1", "VP-N2", "VP-N3"]
	var xs := [-1.55, -0.93, -0.31, 0.31, 0.93, 1.55]
	for i in ids.size():
		var cfg: Dictionary = figs.get(ids[i], {})
		if cfg.is_empty():
			continue
		var fig := FigureV10.build(cfg)
		fig.position = Vector3(xs[i], 0.0, 0.0)
		var proc_h: float = maxf(0.4, FigureV10.measured_aabb(fig).size.y)
		var target_h: float = float(cfg.get("height_m", 1.7))
		if bool(cfg.get("seated", false)):
			target_h *= 0.78
		fig.scale = fig.scale * (target_h / proc_h)
		add_child(fig)
		for c in fig.get_children():
			if c is Label3D:
				c.visible = false
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.45, 4.35)
	cam.look_at(Vector3(0, 0.92, 0), Vector3.UP)
	cam.fov = 52.0
	cam.current = true
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.17, 0.18)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.95, 0.88, 0.75)
	e.ambient_light_energy = 0.85
	env.environment = e
	add_child(env)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 2.6, 2.4)
	light.light_energy = 2.2
	light.omni_range = 8.0
	add_child(light)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 4)
	floor_mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.30, 0.27, 0.23)
	m.roughness = 0.95
	floor_mi.material_override = m
	add_child(floor_mi)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("E:/ZCODE/work/_dual/figpreview_v6.png")
	cam.position = Vector3(-0.82, 1.60, 1.55)
	cam.look_at(Vector3(-0.93, 1.55, 0), Vector3.UP)
	cam.fov = 48.0
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var faces := get_viewport().get_texture().get_image()
	faces.save_png("E:/ZCODE/work/_dual/figpreview_faces_v6.png")
	print("FIGPREVIEW saved")
	get_tree().quit(0)
