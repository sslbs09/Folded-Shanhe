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

## 整部作品 VR（入口页「进入 VR · 全作品」）的无头显演示视野：站立眼高正对讲台世界空间课程板。
## 有 OpenXR 运行时/头显时走真 XR（main.gd is_xr=true），本段不介入。
const HUB_SCENE := "res://scenes/experience/hub.tscn"
const DEMO_EYE_POS := Vector3(0.0, 1.60, 2.55)
const DEMO_BOARD_POS := Vector3(0.0, 1.42, 1.15)
const DEMO_LOOK_SPEED := 0.0032
const DEMO_MOVE_SPEED := 1.1
const DEMO_TURN_DEG := 30.0
const MEETING_ENTRY_SCENE := "res://scenes/experience/gouba_meeting_entry.tscn"

var _shot_dir := ""
var _vrshot_path := ""
var _demotest_dir := ""
var _done := false
var _demo_on := false
var _demo_cam: Camera3D = null
var _demo_board: Node3D = null
var _demo_room: Node = null
var _demo_yaw := 0.0
var _demo_pitch := 0.0
var _demo_pos := DEMO_EYE_POS
## 演示视野中心准星（屏幕正中的十字 + 圆点；对着课程板/地图面板时变金色，提示「可点」）。
var _reticle: DemoReticle = null
var _reticle_on_board := false
var _demo_hover_cd := 0.0

## 屏幕空间准星：画在 CanvasLayer 上，始终位于视野正中（鼠标转头时它不动，像头显里的注视点）。
class DemoReticle extends Control:
	var hot := false

	func _draw() -> void:
		var c := size * 0.5
		var main := Color(1.0, 0.83, 0.38, 0.98) if hot else Color(0.98, 0.96, 0.90, 0.92)
		var sh := Color(0.0, 0.0, 0.0, 0.62)
		# 外圈（先深色粗底再亮色细圈，亮底纸面板 / 暗背景都看得清）
		draw_arc(c, 14.0, 0.0, TAU, 44, sh, 4.0, true)
		draw_arc(c, 14.0, 0.0, TAU, 44, main, 1.9, true)
		# 四向短线 + 中心点
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + d * 8.0, c + d * 21.0, sh, 4.6, true)
			draw_line(c + d * 8.0, c + d * 21.0, main, 2.1, true)
		draw_circle(c, 4.6, sh)
		draw_circle(c, 2.7, main)

func _ready() -> void:
	process_priority = 500
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--xrfallbackshot="):
			_shot_dir = a.get_slice("=", 1)
		elif a.begins_with("--vrdemoshot="):
			_vrshot_path = a.get_slice("=", 1)
		elif a.begins_with("--vrdemotest="):
			_demotest_dir = a.get_slice("=", 1)
	if _shot_dir != "":
		_run()
		return
	var nav := get_node_or_null("/root/AppNav")
	if nav != null and bool(nav.get("vr_requested")):
		_start_vr_demo()
	if _vrshot_path != "":
		call_deferred("_run_demo_shot")
	if _demotest_dir != "":
		call_deferred("_run_demo_test")


## --vrdemoshot=<png>：VR 全作品演示视野（含中心准星）落盘一张图，供验收留档后退出。
func _run_demo_shot() -> void:
	var guard := 0
	while not _demo_on and guard < 1800:
		await get_tree().process_frame
		guard += 1
	if not _demo_on:
		printerr("[VRWHOLE] demoshot 失败：演示未启动")
		get_tree().quit(1)
		return
	for i in 90:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(_vrshot_path.get_base_dir())
	img.save_png(_vrshot_path)
	print("[VRWHOLE] demoshot=%s reticle=%s" % [_vrshot_path, str(_reticle != null)])
	get_tree().quit(0)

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

# ---------------------------------------------------------------- 整部作品 VR · 无头显演示视野

func _start_vr_demo() -> void:
	await get_tree().process_frame
	var room := await _wait_room()
	if room == null:
		printerr("[VRWHOLE] 研究室未就绪，放弃 VR 演示")
		return
	var study: Node = room.get("study")
	if study == null:
		return
	if bool(study.get("is_xr")):
		print("[VRWHOLE] mode=xr（OpenXR 已接管，整间研究室双眼立体）")
		return
	var desktop = study.get("desktop")
	if desktop == null:
		return
	_demo_cam = desktop.get("camera") as Camera3D
	if _demo_cam == null:
		return
	# 关掉桌面入口面板 / 教学面板 / HUD / 桌面控制器：只留头显视野。
	# 注意不能调 _set_study_visible(false)——那会把整间研究室(study)一起隐藏，变成只剩课程板的空背景。
	if room.get("course_panel") != null:
		room.get("course_panel").call("close")
	if room.get("stage_task") != null and bool(room.get("stage_task").get("visible")):
		room.get("stage_task").call("close")
	for key in ["start", "ui", "stage_layer"]:
		var lyr = room.get(key)
		if lyr != null and lyr is CanvasLayer:
			(lyr as CanvasLayer).visible = false
	if room.get("start_panel") != null:
		room.get("start_panel").visible = false
	for c in study.get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).visible = false
	if study.get("hud") != null:
		study.get("hud").visible = false
	study.set("ui_blocked", true)
	desktop.set("enabled", false)
	# 站立眼高 1.6m，正对讲台前的世界空间课程板
	_demo_pos = DEMO_EYE_POS
	_demo_cam.global_position = _demo_pos
	_demo_cam.fov = 68.0
	_demo_cam.look_at(DEMO_BOARD_POS, Vector3.UP)
	_demo_yaw = _demo_cam.rotation.y
	_demo_pitch = _demo_cam.rotation.x
	_demo_cam.rotation = Vector3(_demo_pitch, _demo_yaw, 0.0)
	_demo_room = room
	# 世界空间课程板：复用 XR 版同一份脚本与数据（不是另画一张）
	var board: Node3D = load(BOARD_SCRIPT).new()
	add_child(board)
	board.global_position = DEMO_BOARD_POS
	board.call("setup", room.get("course_nodes"))
	var sid := ""
	if room.get("current_state") is Dictionary:
		sid = str((room.get("current_state") as Dictionary).get("chapter_id", ""))
	if sid == "" and room.get("course_panel") != null:
		sid = str(room.get("course_panel").get("current_id"))
	if sid != "":
		board.call("set_current", sid)
	# 和真 XR 的 research_room._build_xr() 接同一套回调：课程板上的 桌 A / 桌 B / 苟坝会议 按钮不再是死键。
	# 桌 A 的空间地图面板挂在演示相机上（真 XR 挂在 XRCamera3D 上），桌 B 直接复用研究室里的三维山河。
	if room.get("xr_map_reader") == null:
		room.call("_build_xr_map_reader", _demo_cam)
	# 真 XR 里地图查阅面板挂在头显相机上、由手柄射线点；演示视野只有屏幕中心准星，
	# 面板若跟着相机转就永远只能指到中心点 → 把它改成世界锁定，摆在课程板同一位置，鼠标转头即可瞄按钮。
	var rd_node: Variant = room.get("xr_map_reader")
	if rd_node is Node3D and (rd_node as Node3D).get_parent() == _demo_cam:
		(rd_node as Node3D).reparent(self)
		(rd_node as Node3D).global_transform = Transform3D(
			Basis().scaled(Vector3(0.9, 0.9, 0.9)), DEMO_BOARD_POS)
	board.connect("map_requested", Callable(self, "_on_demo_map"))
	board.connect("meeting_requested", Callable(self, "_on_demo_meeting"))
	board.call("open")
	_demo_board = board
	add_child(_make_vignette_layer())
	_make_demo_hint()
	_make_reticle()
	_demo_on = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	print("[VRWHOLE] mode=demo headless_fallback=true board=true eye=%s cam_current=%s" % [str(DEMO_EYE_POS), str(get_viewport().get_camera_3d() == _demo_cam)])


func _make_reticle() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 96
	layer.name = "DemoReticleLayer"
	_reticle = DemoReticle.new()
	_reticle.name = "DemoReticle"
	_reticle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_reticle)
	add_child(layer)


## 每帧把准星状态对到相机正前方：正对世界空间课程板时变金，并同步做一次悬停高亮（按钮变 hover 态）。
func _demo_update_reticle(delta: float) -> void:
	if _reticle == null or _demo_cam == null:
		return
	_demo_hover_cd = maxf(0.0, _demo_hover_cd - delta)
	var hit_now := false
	if _demo_cam != null:
		var from := _demo_cam.global_position
		var dir := -_demo_cam.global_transform.basis.z
		var mp: Variant = _demo_map_panel()
		if mp != null:
			var hm: Dictionary = mp.call("ray_hit", from, dir)
			hit_now = not hm.is_empty()
			if hit_now and _demo_hover_cd <= 0.0:
				_demo_hover_cd = 0.07
				mp.call("hover_at", hm["point"])
		elif _demo_board != null and bool(_demo_board.get("visible")):
			var p: Variant = _demo_board.get("panel")
			if p != null:
				var h: Dictionary = p.call("ray_hit", from, dir)
				hit_now = not h.is_empty()
				if hit_now and _demo_hover_cd <= 0.0:
					_demo_hover_cd = 0.07
					_demo_board.call("try_hover", from, dir)
	if hit_now != _reticle_on_board:
		_reticle_on_board = hit_now
		_reticle.hot = hit_now
		_reticle.queue_redraw()


func _make_demo_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 95
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.05, 0.06, 0.86)
	sb.border_color = Color(0.82, 0.67, 0.39, 0.75)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	panel.add_child(v)
	var body := load("res://assets/fonts/SourceHanSansCN-Regular.otf") as Font
	var title := Label.new()
	title.text = "VR 演示模式 · 整部作品 · 未接入头显（桌面模拟头显视野，单眼）"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", body)
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.86, 0.72, 0.45))
	v.add_child(title)
	var keys := Label.new()
	keys.text = "鼠标 转头 ｜ 准星对准变金后 左键 / 空格 点击 ｜ Tab / K 收起·打开课程板 ｜ R 回正视角 ｜ Q / E 转 30° ｜ W / S 前后 ｜ Esc 退出 VR"
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keys.add_theme_font_override("font", body)
	keys.add_theme_font_size_override("font_size", 13)
	keys.add_theme_color_override("font_color", Color(0.78, 0.74, 0.64))
	v.add_child(keys)
	var note := Label.new()
	note.text = "课程板按钮：上一阶段 / 下一阶段 ｜ 桌 A 看地图（空间地图面板，可放大缩小）｜ 展开桌 B 山河（在右前方，转头看）｜ 苟坝会议阶段可进会址；接入 OpenXR 头显 / 运行时后同一入口自动切换为双眼立体 VR"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_override("font", body)
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.55, 0.52, 0.45))
	v.add_child(note)
	add_child(layer)
	# 顶边居中、按内容最小尺寸排版（不能用固定 offsets，否则高度会塌成 0 画不出来）
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 14)


func _demo_forward() -> Vector3:
	return Vector3(-sin(_demo_yaw), 0.0, -cos(_demo_yaw))


## 桌 A「地图查阅」空间面板是否开着；开着就返回它的 SpatialPanel，否则 null。
func _demo_map_panel() -> Variant:
	if _demo_room == null:
		return null
	var rd: Variant = _demo_room.get("xr_map_reader")
	if rd == null or not (rd is Node3D) or not bool((rd as Node3D).visible):
		return null
	return _demo_room.get("xr_map_panel")


## 桌 A / 桌 B：先收起演示课程板（真 XR 由 _on_xr_map 自己关 xr_board，演示板不归它管），再走研究室同一套状态/地图逻辑。
func _on_demo_map(sid: String, map_mode: String) -> void:
	if _demo_board != null and bool(_demo_board.get("visible")):
		_demo_board.call("close")
	print("[VRWHOLE] board map_requested sid=%s mode=%s" % [sid, map_mode])
	if _demo_room != null:
		_demo_room.call("_on_xr_map", sid, map_mode)


## 课程板「进入苟坝会议」：未接入头显的演示视野里，若走研究室桌面版 2D 会议会夺走相机、把 VR 视野打断；
## 直接切到统一入口同一款「苟坝会议 · 发言记录」场景（可看 9 拍发言、进堂屋漫游）。
func _on_demo_meeting(sid: String) -> void:
	if sid != "N4_gouba":
		return
	print("[VRWHOLE] board meeting_requested sid=%s → gouba_meeting_entry（桌面版苟坝会议）" % sid)
	_demo_on = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nav := get_node_or_null("/root/AppNav")
	if nav != null:
		nav.set("vr_requested", false)
		nav.set("hub_back_suppress", true)
	if _demotest_dir != "":
		# 探针：等新场景 print 出 [GOUBA] entry … 后自动退出（用提前存下的 SceneTree，避免节点被释放后取不到树）
		var tree := get_tree()
		tree.create_timer(2.0).timeout.connect(func() -> void: tree.quit(0))
	get_tree().change_scene_to_file.call_deferred(MEETING_ENTRY_SCENE)


## Tab / K：收起或打开课程板（若地图面板开着则先收起地图面板）。对应真 XR 的菜单键 / 课程讲台。
func _demo_toggle_board() -> void:
	if _demo_room != null and _demo_map_panel() != null:
		_demo_room.call("_close_xr_map_reader")
		print("[VRWHOLE] map reader close")
		return
	if _demo_board == null:
		return
	if bool(_demo_board.get("visible")):
		_demo_board.call("close")
		print("[VRWHOLE] board close")
	else:
		# 先接着上次在板上翻到的阶段（上一阶段/下一阶段翻过再收起，Tab 打开不会跳回旧阶段）
		var sid := str(_demo_board.get("current_id"))
		var nd: Dictionary = _demo_board.call("_node", sid) if sid != "" else {}
		if nd.is_empty():
			sid = ""
			if _demo_room != null and _demo_room.get("current_state") is Dictionary:
				sid = str((_demo_room.get("current_state") as Dictionary).get("chapter_id", ""))
			if sid == "" and _demo_room != null and _demo_room.get("course_panel") != null:
				sid = str(_demo_room.get("course_panel").get("current_id"))
		if sid != "":
			_demo_board.call("set_current", sid)
		_demo_board.call("open")
		print("[VRWHOLE] board open sid=", sid)


## 探针辅助：把演示视线对准某个世界坐标（同步更新 yaw/pitch，下一帧 _process 会保持该朝向）。
func _demo_aim_at(world: Vector3) -> void:
	if _demo_cam == null:
		return
	_demo_cam.global_position = _demo_pos
	_demo_cam.look_at(world, Vector3.UP)
	_demo_yaw = _demo_cam.rotation.y
	_demo_pitch = _demo_cam.rotation.x


## 探针辅助：SpatialPanel 里的 UI 像素坐标 → 世界坐标（和 SpatialPanel.world_to_px 互逆）。
func _demo_px_to_world(panel: Node, px: Vector2) -> Vector3:
	var vp: SubViewport = panel.get("viewport") as SubViewport
	var res := Vector2(vp.size)
	var szm: Vector2 = panel.get("size_m") as Vector2
	var local := Vector3((px.x / res.x - 0.5) * szm.x, (0.5 - px.y / res.y) * szm.y, 0.0)
	return (panel as Node3D).to_global(local)


func _demo_find_btn(n: Node, txt: String) -> Button:
	if n is Button and (n as Button).text == txt:
		return n as Button
	for c in n.get_children():
		var r := _demo_find_btn(c, txt)
		if r != null:
			return r
	return null


## 探针辅助：把准星对准按钮中心 → _demo_click()（和用户左键点击完全同一条路径）。
func _demo_click_button(panel: Node, btn: Button) -> void:
	if btn == null or panel == null:
		return
	if not btn.is_visible_in_tree() or btn.disabled:
		print("[VRWHOLE] dbg skip btn=%s visible=%s disabled=%s" % [btn.text, str(btn.is_visible_in_tree()), str(btn.disabled)])
		return
	var c: Vector2 = btn.get_global_rect().get_center()
	var w := _demo_px_to_world(panel, c)
	_demo_aim_at(w)
	await get_tree().process_frame
	_demo_click()


## 桌面模拟头显的 --vrdemotest=<dir> 探针：真实瞄准点按 桌 A 地图 / 地图面板放大·关闭 / 桌 B 山河 / 重开课程板 / 苟坝会议，截图并打印结果后退出。
func _run_demo_test() -> void:
	var guard := 0
	while not _demo_on and guard < 1800:
		await get_tree().process_frame
		guard += 1
	if not _demo_on:
		printerr("[VRWHOLE] demotest 失败：演示未启动")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(_demotest_dir)
	for i in 30:
		await get_tree().process_frame
	var shot := func(fname: String) -> void:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_demotest_dir + "/" + fname)
	await shot.call("00_board.png")
	var board_panel: Variant = _demo_board.get("panel")
	# 1) 真实射线点按课程板「桌 A 看地图」
	await _demo_click_button(board_panel, _demo_board.get("_mapa") as Button)
	for i in 45:
		await get_tree().process_frame
	await shot.call("01_map_reader.png")
	print("[VRWHOLE] demotest map_reader_visible=%s board_visible=%s" % [
		str(_demo_map_panel() != null), str(bool(_demo_board.get("visible")) if _demo_board != null else false)])
	# 1b) 点地图面板的「＋ 放大」和「关闭」
	var mp: Variant = _demo_map_panel()
	if mp != null:
		var mp_vp: Node = (mp as Node).get("viewport") as Node
		var zoom_before := float(_demo_room.get("xr_map_zoom"))
		await _demo_click_button(mp, _demo_find_btn(mp_vp, "＋ 放大"))
		for i in 15:
			await get_tree().process_frame
		print("[VRWHOLE] demotest map_zoom %.2f→%.2f" % [zoom_before, float(_demo_room.get("xr_map_zoom"))])
		await _demo_click_button(mp, _demo_find_btn(mp_vp, "关闭"))
		for i in 15:
			await get_tree().process_frame
		print("[VRWHOLE] demotest map_closed=%s" % str(_demo_map_panel() == null))
	# 2) 重开课程板（Tab / K 同款通道）→ 真实点按「展开桌 B 山河」
	_demo_toggle_board()
	for i in 20:
		await get_tree().process_frame
	await _demo_click_button(board_panel, _demo_board.get("_mapb") as Button)
	for i in 90:
		await get_tree().process_frame
	# 把演示视线转向研究室里的桌 B（真 XR 里转身去看的位置）
	var study_n: Node = _demo_room.get("study") if _demo_room != null else null
	var room_n: Node = study_n.get("room") if study_n != null else null
	var anchor: Variant = room_n.get("terrain_anchor") if room_n != null else null
	if anchor != null and anchor is Node3D:
		var target: Vector3 = (anchor as Node3D).global_position + Vector3(0, 0.18, 0)
		_demo_pos = Vector3(DEMO_EYE_POS.x + 1.0, DEMO_EYE_POS.y, DEMO_EYE_POS.z - 0.4)
		_demo_aim_at(target)
		for i in 12:
			await get_tree().process_frame
		await shot.call("02_table_b.png")
	var st: Variant = _demo_room.get("current_state") if _demo_room != null else null
	print("[VRWHOLE] demotest state=%s terrain3d=%s board_hidden=%s" % [
		str((st as Dictionary).get("map_mode", "") if st is Dictionary else ""),
		str(st is Dictionary and (st as Dictionary).get("map_mode", "") == "terrain_3d"),
		str(_demo_board != null and not bool(_demo_board.get("visible")))])
	# 3) 重开课程板：应回到当前阶段（这里演示从 N1 走到 N4 的按钮呈现，直接切到 N4 看「进入苟坝会议」）
	_demo_pos = DEMO_EYE_POS
	_demo_aim_at(DEMO_BOARD_POS)
	_demo_toggle_board()
	await get_tree().process_frame
	_demo_board.call("set_current", "N4_gouba")
	_demo_aim_at(DEMO_BOARD_POS)
	for i in 30:
		await get_tree().process_frame
	await shot.call("03_board_again.png")
	print("[VRWHOLE] demotest board_reopen_visible=%s current_id=%s" % [
		str(bool(_demo_board.get("visible")) if _demo_board != null else false), str(_demo_board.get("current_id"))])
	# 4) 真实点按「进入苟坝会议」（会切到 gouba_meeting_entry，由定时器自动退出）
	await _demo_click_button(board_panel, _demo_board.get("_meet") as Button)
	# 若按钮因门控不可用，补一条日志避免探针静默挂住
	for i in 30:
		await get_tree().process_frame
	print("[VRWHOLE] demotest meeting click done_on=%s" % str(_demo_on))
	if _demo_on:
		get_tree().quit(2)


func _demo_click() -> void:
	if _demo_cam == null:
		return
	var from := _demo_cam.global_position
	var dir := -_demo_cam.global_transform.basis.z
	# 1) 桌 A 地图查阅面板开着时优先点它（和真 XR _on_xr_ray 的顺序一致：地图 → 课程板）
	var mp: Variant = _demo_map_panel()
	if mp != null:
		var hm: Dictionary = mp.call("ray_hit", from, dir)
		if not hm.is_empty():
			mp.call("press_at", hm["point"])
			print("[VRWHOLE] map panel press")
			return
	# 2) 课程板
	if _demo_board == null or not bool(_demo_board.get("visible")):
		return
	if bool(_demo_board.call("try_press", from, dir)):
		print("[VRWHOLE] board press")


## R 键一键回正视角：板/图开着时正对讲台面板，板收起且桌 B 展开时正对桌 B 山河，方便台上 2 分钟演示稳屏。
func _demo_recenter() -> void:
	if _demo_cam == null:
		return
	var board_vis := (_demo_board != null and bool(_demo_board.get("visible"))) or (_demo_map_panel() != null)
	if board_vis:
		_demo_pos = DEMO_EYE_POS
		_demo_aim_at(DEMO_BOARD_POS)
		print("[VRWHOLE] recenter -> board")
		return
	var st: Variant = _demo_room.get("current_state") if _demo_room != null else null
	if st is Dictionary and str((st as Dictionary).get("map_mode", "")) == "terrain_3d":
		var study_n: Node = _demo_room.get("study")
		var room_n: Node = study_n.get("room") if study_n != null else null
		var anchor: Variant = room_n.get("terrain_anchor") if room_n != null else null
		if anchor != null and anchor is Node3D:
			_demo_pos = Vector3(DEMO_EYE_POS.x + 1.0, DEMO_EYE_POS.y, DEMO_EYE_POS.z - 0.4)
			_demo_aim_at((anchor as Node3D).global_position + Vector3(0, 0.18, 0))
			print("[VRWHOLE] recenter -> table_b")
			return
	_demo_pos = DEMO_EYE_POS
	_demo_aim_at(DEMO_BOARD_POS)
	print("[VRWHOLE] recenter -> default")

func _demo_exit() -> void:
	_demo_on = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nav := get_node_or_null("/root/AppNav")
	if nav != null:
		nav.set("vr_requested", false)
		nav.set("hub_back_suppress", true)
	print("[VRWHOLE] demo exit to hub")
	get_tree().change_scene_to_file.call_deferred(HUB_SCENE)


func _process(delta: float) -> void:
	if not _demo_on or _demo_cam == null:
		return
	# 研究室启动尾段（_apply_state/_apply_focus）还会去摆一次桌面相机；演示期间每帧把相机按回站立机位。
	var study_n: Node = get_parent().get("study") if get_parent() != null else null
	if study_n != null:
		study_n.set("ui_blocked", true)
		if study_n.get("desktop") != null and bool((study_n.get("desktop") as Node).get("enabled")):
			(study_n.get("desktop") as Node).set("enabled", false)
	var fwd_in := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		fwd_in += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		fwd_in -= 1.0
	if fwd_in != 0.0:
		_demo_pos += _demo_forward() * fwd_in * DEMO_MOVE_SPEED * delta
		_demo_pos.x = clampf(_demo_pos.x, -2.6, 2.6)
		_demo_pos.z = clampf(_demo_pos.z, 0.95, 3.9)
		_demo_pos.y = DEMO_EYE_POS.y
	_demo_cam.global_position = _demo_pos
	_demo_cam.rotation = Vector3(_demo_pitch, _demo_yaw, 0.0)
	_demo_update_reticle(delta)


func _unhandled_input(event: InputEvent) -> void:
	if not _demo_on:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		_demo_yaw -= mm.relative.x * DEMO_LOOK_SPEED
		_demo_pitch = clampf(_demo_pitch - mm.relative.y * DEMO_LOOK_SPEED, -1.1, 1.1)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_demo_click()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kk := (event as InputEventKey).keycode
		if kk == KEY_ESCAPE or kk == KEY_Y:
			_demo_exit()
			get_viewport().set_input_as_handled()
		elif kk == KEY_Q:
			_demo_yaw += deg_to_rad(DEMO_TURN_DEG)
			get_viewport().set_input_as_handled()
		elif kk == KEY_E:
			_demo_yaw -= deg_to_rad(DEMO_TURN_DEG)
			get_viewport().set_input_as_handled()
		elif kk == KEY_SPACE or kk == KEY_ENTER:
			_demo_click()
			get_viewport().set_input_as_handled()
		elif kk == KEY_TAB or kk == KEY_K:
			_demo_toggle_board()
			get_viewport().set_input_as_handled()
		elif kk == KEY_R:
			_demo_recenter()
			get_viewport().set_input_as_handled()
