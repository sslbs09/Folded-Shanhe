extends Node3D
## 临时原型：苟坝人物形体评估 rig 第二轮（V19，验收后删除）。
## 复用 ImmersiveSite.build(真实堂屋+桌+六人座次)。两机位：
##   cam_pan  = 会议全景（六人）
##   cam_mao  = 毛单人近景（发言姿态：上身/右手，能看头雕与手）
## 毛=VP-M 设为发言者，其余人注视其头部（发言/注视关系）。
## 用法：godot --path <repo> "res://scenes/event/fig_prototype.tscn" -- --outdir=<绝对路径>

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var outdir := "E:/ZCODE/work/V19/shots/gouba/proto"
	for a in args:
		if a.begins_with("--outdir="):
			outdir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(outdir)

	# 中性打光（形体评估用；夜间氛围属 art 工作树）
	var env_node := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.18, 0.19, 0.22)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.78, 0.75, 0.68)
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_node.environment = e
	add_child(env_node)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30, -25, 0)
	key.light_energy = 1.7
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_energy = 0.6
	add_child(fill)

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

	# 发言关系：毛(VP-M)发言，其余人注视其头部
	var mao := site.get_node_or_null("Fig_VP-M") as Node3D
	var mao_head := Vector3(2.52, 1.45, -1.3)
	if mao != null:
		FigureV10.set_speaking(mao, true)
	for vp in ["VP-E", "VP-Z", "VP-N1", "VP-N2", "VP-N3"]:
		var fig := site.get_node_or_null("Fig_" + vp) as Node3D
		if fig != null:
			FigureV10.gaze_at(fig, mao_head)
	await get_tree().create_timer(0.8).timeout   # 等发言手势 tween 到位

	# 全景：门口内平视
	var cam_pan := Camera3D.new()
	cam_pan.name = "CamPan"
	cam_pan.position = Vector3(0.0, 1.68, 0.55)
	cam_pan.fov = 62.0
	cam_pan.near = 0.05
	add_child(cam_pan)
	cam_pan.look_at(Vector3(0.0, 1.0, -1.9), Vector3.UP)

	# 单人近景：毛正面（他朝 -X），看头雕+发言右手+军装轮廓
	var cam_mao := Camera3D.new()
	cam_mao.name = "CamMao"
	cam_mao.position = Vector3(1.15, 1.55, 0.05)
	cam_mao.fov = 38.0
	cam_mao.near = 0.05
	add_child(cam_mao)
	cam_mao.look_at(Vector3(2.52, 1.25, -1.3), Vector3.UP)

	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	cam_pan.current = true
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(outdir + "/meeting_panorama.png")

	cam_mao.current = true
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(outdir + "/figure_closeup.png")

	print("[PROTO] saved to ", outdir)
	get_tree().quit(0)
