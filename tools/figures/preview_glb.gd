extends Node3D
## 开发用：并排渲染六份 GLB 人物，核对肤色、胡须、布帽、裤装是否仍泛白。

func _ready() -> void:
	var f := FileAccess.open("res://data/prototype/gouba_meeting.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	var figs: Dictionary = data.get("figures_v10", {})
	var ids := ["VP-M", "VP-E", "VP-Z", "VP-N1", "VP-N2", "VP-N3"]
	var xs := [-1.62, -0.97, -0.32, 0.32, 0.97, 1.62]
	for i in ids.size():
		var cfg: Dictionary = figs.get(ids[i], {})
		if cfg.is_empty():
			continue
		var fig := FigureV10.build(cfg)
		fig.position = Vector3(xs[i], 0.0, 0.0)
		add_child(fig)
		for c in fig.find_children("*", "Label3D", true, false):
			(c as Label3D).visible = false
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.42, 4.9)
	cam.look_at(Vector3(0, 0.95, 0), Vector3.UP)
	cam.fov = 50.0
	cam.current = true
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.19, 0.20, 0.21)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1.0, 0.94, 0.84)
	e.ambient_light_energy = 1.05
	env.environment = e
	add_child(env)
	var key := OmniLight3D.new()
	key.position = Vector3(-1.4, 2.7, 2.8)
	key.light_energy = 2.4
	key.omni_range = 10.0
	add_child(key)
	var fill := OmniLight3D.new()
	fill.position = Vector3(2.2, 2.2, 2.0)
	fill.light_energy = 1.2
	fill.omni_range = 9.0
	add_child(fill)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9, 5)
	floor_mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.31, 0.28, 0.24)
	m.roughness = 0.95
	floor_mi.material_override = m
	add_child(floor_mi)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var dir := "E:/PROJECTS/FOLDED-SHANHE/validation/modeling-sol/final/renders/"
	get_viewport().get_texture().get_image().save_png(dir + "godot_vcolfix_row.png")
	cam.position = Vector3(-0.98, 1.62, 1.35)
	cam.look_at(Vector3(-0.97, 1.55, 0), Vector3.UP)
	cam.fov = 40.0
	cam.near = 0.03
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "godot_vcolfix_zhou.png")
	cam.position = Vector3(-0.34, 1.62, 1.35)
	cam.look_at(Vector3(-0.32, 1.55, 0), Vector3.UP)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "godot_vcolfix_zhang.png")
	print("PREVIEW_GLB_SAVED")
	get_tree().quit(0)
