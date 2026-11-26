extends Node3D
## 临时原型：苟坝人物形体评估 rig（V19，验收后删除）。
## 复用 ImmersiveSite.build(真实堂屋+桌+六人座次)，固定两机位出图：
##   cam_pan = 门口内平视，框全桌六人
##   cam_hi  = 右半桌近景（毛立/王稼祥坐姿/朱德壮硕），看肩颈手与个体差异
## 中性打光（形体评估用；夜间氛围打光属 art 工作树，不在此）。
## 用法：godot --path <repo> "res://scenes/event/fig_prototype.tscn" -- --outdir=<绝对路径>

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var outdir := "E:/ZCODE/work/V19/shots/gouba/proto"
	for a in args:
		if a.begins_with("--outdir="):
			outdir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(outdir)

	# 中性环境（评估用，不要夜间暗调）
	var env_node := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.18, 0.19, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.72, 0.66)
	e.ambient_light_energy = 0.85
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_node.environment = e
	add_child(env_node)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-32, -28, 0)
	key.light_energy = 1.6
	key.shadow_enabled = false
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 150, 0)
	fill.light_energy = 0.6
	add_child(fill)

	# 真实会议数据（figures_v10 = 游戏内实际六人配置）
	var data := {}
	var f := FileAccess.open("res://data/prototype/gouba_meeting.json", FileAccess.READ)
	if f != null:
		data = JSON.parse_string(f.get_as_text())
		f.close()

	var site := ImmersiveSite.build(data)
	add_child(site)
	var own_cam := site.get_node_or_null("PreviewCamera") as Camera3D
	if own_cam != null:
		own_cam.current = false

	# 全景：门口内平视，框全桌六人
	var cam_pan := Camera3D.new()
	cam_pan.name = "CamPan"
	cam_pan.position = Vector3(0.0, 1.68, 0.55)
	cam_pan.fov = 62.0
	cam_pan.near = 0.05
	add_child(cam_pan)
	cam_pan.look_at(Vector3(0.0, 1.0, -1.9), Vector3.UP)

	# 近景：右半桌（毛立 2.52/-1.3、王稼祥坐 1.85/-2.15、朱德 0.55/-2.2）
	var cam_hi := Camera3D.new()
	cam_hi.name = "CamHi"
	cam_hi.position = Vector3(2.15, 1.55, -0.55)
	cam_hi.fov = 40.0
	cam_hi.near = 0.05
	add_child(cam_hi)
	cam_hi.look_at(Vector3(1.05, 1.05, -1.95), Vector3.UP)

	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	cam_pan.current = true
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(outdir + "/meeting_panorama.png")

	cam_hi.current = true
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(outdir + "/figure_closeup.png")

	print("[PROTO] saved to ", outdir)
	get_tree().quit(0)
