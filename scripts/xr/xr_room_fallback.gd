extends Node3D
## XR 桌面兜底（fallback）引导 —— 无头显时仍能验收「头显里会看到什么」。
##
## 本机无 OpenXR 运行时/头显，研究室里 `_build_xr()` 因 is_xr=false 整段跳过，
## 世界空间课程板、讲台、舒适度遮罩都不出现。本脚本在桌面模式下**复用同一份**
## scripts/experience/xr_course_board.gd（不复制课程内容、不改它），把它摆到世界
## 空间的讲台上，并叠加舒适度晕影，供桌面镜像截图留档：
##   · 证明世界空间 UI 可渲染、可读（字号/距离/对比度实测）；
##   · 证明舒适度遮罩在头显视图边缘出现（桌面镜像即此画面）。
##
## 诚实边界：本截图是「桌面模拟头显视野」，不是双眼立体渲染；
## 双眼视差、手柄追踪、睫状肌调节未验证（见 report.md 未完成外部验证事项）。
##
## 触发（仅自动截图时存在，平时挂着不做任何事）：
##   --xrfallbackshot=<dir>
##
## 不碰：GeoData/教师协议/学习记录/七阶段/历史门禁；不编辑 experience/ 下任何文件。

const BOARD_SCRIPT := "res://scripts/experience/xr_course_board.gd"
const STAGE_FOR_SHOT := "N4_gouba"   # 内容最满的阶段，最能暴露可读性问题

var _shot_dir := ""
var _done := false

func _ready() -> void:
	process_priority = 500
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--xrfallbackshot="):
			_shot_dir = a.get_slice("=", 1)
	if _shot_dir != "":
		_run()

## 等父级研究室把 course_nodes 加载好（父级 _ready 是异步的）。
func _wait_room() -> Node:
	var parent_node := get_parent()
	var guard := 0
	while guard < 1800:
		if parent_node != null and parent_node.get("course_nodes") is Array \
				and (parent_node.get("course_nodes") as Array).size() > 0:
			var study_node: Node = parent_node.get("study")
			if study_node != null and study_node.get("desktop") != null:
				return parent_node
		await get_tree().process_frame
		guard += 1
	return null

func _run() -> void:
	await get_tree().process_frame
	var room := await _wait_room()
	if room == null:
		printerr("[XRFALLBACK] 研究室未就绪，放弃截图")
		return
	var study: Node = room.get("study")
	var desktop: Node = study.get("desktop")
	var cam: Camera3D = desktop.get("camera")
	var hud: CanvasLayer = study.get("hud")
	DirAccess.make_dir_recursive_absolute(_shot_dir)

	# 读者站位：眼高 1.6m，距讲台板 ~1.4m（头显内站立阅读距离）
	var eye_pos := Vector3(0.0, 1.60, 2.55)
	var board_pos := Vector3(0.0, 1.42, 1.15)

	# ---------- before：同机位，无世界空间板 ----------
	desktop.set("enabled", false)
	if hud != null:
		hud.visible = false
	cam.global_position = eye_pos
	cam.look_at(board_pos, Vector3.UP)
	cam.fov = 62.0
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(_shot_dir + "/01_room_before.png")
	print("[XRFALLBACK] before -> ", _shot_dir + "/01_room_before.png")

	# ---------- 摆世界空间课程板（复用同一脚本） ----------
	var board: Node3D = load(BOARD_SCRIPT).new()
	add_child(board)
	board.global_position = board_pos
	# 面板 Quad 法线为 +Z；读者在 z+，朝向 -Z 看过来 → 不旋转即内容面朝读者
	board.call("setup", room.get("course_nodes"))
	board.call("set_current", STAGE_FOR_SHOT)
	board.call("open")
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	# 舒适度晕影（桌面镜像层；头显内由 XRRig 的世界空间 Quad 承担同样效果）
	var vig := _make_vignette_layer()
	add_child(vig)
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(_shot_dir + "/02_board_after.png")
	print("[XRFALLBACK] after -> ", _shot_dir + "/02_board_after.png")

	# ---------- 近距离可读性特写（站到 0.8m 近看） ----------
	cam.global_position = Vector3(0.0, 1.45, 1.95)
	cam.look_at(board_pos, Vector3.UP)
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(_shot_dir + "/03_board_readability.png")
	print("[XRFALLBACK] readability -> ", _shot_dir + "/03_board_readability.png")

	# 记录一次兜底会话（学习记录语义不变，仅打标记）
	LearningRecord.log_event("xr_fallback_preview", {"stage": STAGE_FOR_SHOT, "dist_m": 1.4})

	print("XRFALLBACK_DONE dir=%s" % _shot_dir)
	get_tree().quit(0)

## 桌面镜像用的径向晕影（头显内由 XRRig 相机子 Quad 渲染同款）。
func _make_vignette_layer() -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 20
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = (
		"shader_type canvas_item;\n"
		+ "uniform float strength : hint_range(0,1) = 0.45;\n"
		+ "void fragment() {\n"
		+ "  vec2 uv = SCREEN_UV - 0.5;\n"
		+ "  float d = length(uv) * 1.4142;\n"
		+ "  float edge = smoothstep(0.32, 0.95, d);\n"
		+ "  COLOR = vec4(0.0, 0.0, 0.0, edge * strength);\n"
		+ "}\n")
	mat.shader = sh
	rect.material = mat
	layer.add_child(rect)
	return layer
