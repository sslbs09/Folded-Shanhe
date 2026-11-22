extends Node3D
## V16：虚拟历史研究室（主空间）= 原有 V0.2 研究室 + 教师教学会话桥。
##
## 空间职责：
##   桌 A（Workbench）：二维历史地图（对折纸图）
##   桌 B（DisplayTable）：纸图转移后展开的三维地形；可折回平面
##   苟坝会议堂屋：仅在 scene_mode=meeting 时切入，退出回研究室
##
## 教师端只同步教学语义状态（章节/时间/地点/二维或三维/场景），不改相机。

const MAIN_SCENE := "res://scenes/main/main.tscn"
const MEETING_SCENE := "res://scenes/experience/gouba_vr.tscn"

var study: Node3D
var meeting: Node3D
var ui: CanvasLayer
var banner: Label
var conn_label: Label
var meeting_active := false
var current_state: Dictionary = {}
var pending_focus := ""
var _saved_cam: Camera3D
var _viewer: Node
var _lock_cam := false

func _ready() -> void:
	process_priority = 1000
	_build_ui()
	var ps: PackedScene = load(MAIN_SCENE)
	study = ps.instantiate()
	study.name = "Study"
	add_child(study)
	# main.gd 的构建是异步的（地图纹理/档案卡），等待 viewer/desktop 就绪
	var guard := 0
	while (study.get("viewer") == null or study.get("desktop") == null) and guard < 600:
		await get_tree().process_frame
		guard += 1
	_viewer = study.get("viewer")
	print("[V16] viewport=", get_viewport().get_visible_rect().size, " window=", DisplayServer.window_get_size())
	# 研究室默认不弹出阶段1导入面板（教师端控制教学阶段；F 仍可手动打开）
	# 默认机位：同时看到桌 A 二维地图与桌 B 展示台
	if study.get("desktop") != null:
		var cam: Camera3D = study.get("desktop").camera
		cam.global_position = Vector3(0.2, 1.70, 4.4)
		cam.look_at(Vector3(0.0, 0.95, -0.8), Vector3.UP)
	var intro = study.get("intro")
	if intro != null and intro.has_method("close") and bool(intro.call("is_open")):
		intro.call("close")
		study.set("ui_blocked", false)
	TeachingSession.state_changed.connect(_on_state)
	TeachingSession.connection_changed.connect(_on_conn)
	if not TeachingSession.state.is_empty():
		_on_state(TeachingSession.state)
	_on_conn(TeachingSession.is_connected_to_teacher())
	LearningRecord.log_event("v16_research_room_enter", {})
	for a in OS.get_cmdline_user_args():
		if a == "--teachtest":
			_run_teachtest()
			return
		if a == "--studycheck":
			print("STUDYCHECK_PASS study=true viewer=%s desktop=%s" % [str(_viewer != null), str(study.get("desktop") != null)])
			get_tree().quit(0)
			return
		if a == "--teachdemo":
			_setup_teachdemo()
			return
		if a == "--teachcam":
			_lock_cam = true
			if study.get("desktop") != null:
				study.get("desktop").enabled = false
		if a == "--teachhold":
			_run_teachhold()
			return
		if a == "--teachlive":
			_run_teachlive()
			return
		if a.begins_with("--rshots="):
			_run_rshots(a.get_slice("=", 1))
			return
		if a == "--rstour":
			_setup_rstour()
			return
		if a == "--runfolddemo":
			_setup_unfolddemo()
			return
		if a.begins_with("--room2shots="):
			_run_room2shots(a.get_slice("=", 1))
			return

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "TeachingUI"
	ui.layer = 20
	add_child(ui)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(16, 96)
	panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.065, 0.06, 0.92), Color(0.42, 0.36, 0.25), 1, 6, 10))
	ui.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	panel.add_child(v)
	var t := Label.new()
	t.text = "虚拟历史研究室 ｜ 教师联动"
	_style_label(t, 16, Color(0.90, 0.80, 0.55))
	v.add_child(t)
	banner = Label.new()
	banner.text = "章节：— ｜ 时间：— ｜ 关注：— ｜ 桌 A：二维地图"
	_style_label(banner, 13, Color(0.86, 0.82, 0.72))
	v.add_child(banner)
	conn_label = Label.new()
	conn_label.text = "教学服务：未连接（本地可用）"
	_style_label(conn_label, 12, Color(0.66, 0.62, 0.54))
	v.add_child(conn_label)

func _style(bg: Color, border: Color, bw: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb

func _style_label(c: Control, size: int, color: Color) -> void:
	if Fonts.get_font() != null:
		c.add_theme_font_override("font", Fonts.get_font())
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)

func _on_conn(ok: bool) -> void:
	if conn_label == null:
		return
	conn_label.text = "教学服务：%s ｜ ws://127.0.0.1:%d" % [
		"已连接" if ok else "未连接（本地可用）", TeachingSession.port]
	conn_label.add_theme_color_override("font_color",
		Color(0.55, 0.78, 0.52) if ok else Color(0.66, 0.62, 0.54))

func _on_state(s: Dictionary) -> void:
	_apply_state(s)

func _apply_state(s: Dictionary) -> void:
	current_state = s.duplicate(true)
	var chapter := str(s.get("chapter_id", "—"))
	var tkey := str(s.get("time_key", "—"))
	var focus := str(s.get("focus_location", ""))
	var map_mode := str(s.get("map_mode", "paper_2d"))
	var scene_mode := str(s.get("scene_mode", "research_room"))
	pending_focus = focus
	if banner != null:
		banner.text = "章节：%s ｜ 时间：%s ｜ 关注：%s ｜ 桌 %s" % [
			chapter, tkey, _focus_name(focus), "B：三维地形" if map_mode == "terrain_3d" else "A：二维地图"]
	print("[TEACH] state chapter=", chapter, " time=", tkey, " focus=", focus,
		" map=", map_mode, " scene=", scene_mode)
	LearningRecord.log_event("v16_teacher_state", {
		"chapter": chapter, "time": tkey, "focus": focus,
		"map_mode": map_mode, "scene_mode": scene_mode,
		"layers": s.get("layers", []), "revision": int(s.get("revision", -1))})
	if scene_mode == "meeting":
		_enter_meeting(s)
	elif meeting_active:
		_exit_meeting()
	if _viewer == null:
		return
	if map_mode == "terrain_3d":
		if _viewer.has_method("can_unfold") and _viewer.call("can_unfold"):
			_viewer.call("start_unfold", bool(s.get("fast", false)))
	elif map_mode == "paper_2d":
		if _viewer.has_method("fold_back"):
			_viewer.call("fold_back", true)
	# 关注地点：研究室地图只有一层（四渡赤水）地点；其它地点在会议沙盘/观察模式处理
	if focus != "" and _viewer.has_method("is_interactive") and bool(_viewer.call("is_interactive")):
		var p: Dictionary = _viewer.call("focus_place", focus)
		if p.is_empty():
			LearningRecord.log_event("v16_focus_not_on_research_map", {"focus": focus})

func _focus_name(fid: String) -> String:
	var names := {"gouba": "苟坝", "dagu_xinchang": "打鼓新场", "lubanchang": "鲁班场",
		"maotai": "茅台", "erlangtan": "二郎滩", "taipingdu": "太平渡", "zhaxi": "扎西"}
	return str(names.get(fid, fid if fid != "" else "—"))

func _enter_meeting(s: Dictionary) -> void:
	if meeting_active:
		return
	if meeting == null:
		var ps: PackedScene = load(MEETING_SCENE)
		meeting = ps.instantiate()
		meeting.name = "GoubaMeeting"
		add_child(meeting)
		meeting.connect("exit_requested", Callable(self, "_exit_meeting"))
	meeting_active = true
	# 保存研究室相机，切到会议相机
	_saved_cam = get_viewport().get_camera_3d()
	_set_study_visible(false)
	meeting.visible = true
	var cam := meeting.get_node_or_null("PreviewCamera") as Camera3D
	if cam != null:
		cam.make_current()
	# 继承教学时间/地点：默认 B4（3/10 争论）并聚焦打鼓新场
	var focus := str(s.get("focus_location", "dagu_xinchang"))
	meeting.call("set_beat", 3, true)
	if meeting.get("sandbox") != null and focus != "":
		meeting.call("_on_sandbox_location", focus, false)
	LearningRecord.log_event("v16_enter_meeting_from_study", {"focus": focus, "chapter": str(s.get("chapter_id", ""))})

## 隐藏/恢复研究室（含所有 CanvasLayer UI）
func _set_study_visible(v: bool) -> void:
	study.visible = v
	for c in study.get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).visible = v

func _exit_meeting() -> void:
	if not meeting_active:
		return
	meeting_active = false
	if meeting != null:
		meeting.visible = false
	_set_study_visible(true)
	if _saved_cam != null:
		_saved_cam.make_current()
	elif study.get("desktop") != null:
		(study.get("desktop").camera as Camera3D).make_current()
	LearningRecord.log_event("v16_return_to_study", {"focus": pending_focus})

## 联机冒烟：等待教师端第一条 state，打印并保留 8 秒后退出（验收 WS 联动）
func _run_teachlive() -> void:
	var waited := 0.0
	while current_state.is_empty() and waited < 15.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
	if current_state.is_empty():
		print("TEACHLIVE_FAIL no_state connected=%s" % str(TeachingSession.is_connected_to_teacher()))
		get_tree().quit(2)
		return
	print("TEACHLIVE_OK chapter=%s time=%s focus=%s map=%s scene=%s" % [
		str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
		str(current_state.get("focus_location", "")), str(current_state.get("map_mode", "")),
		str(current_state.get("scene_mode", ""))])
	get_tree().quit(0)

## 联机联动冒烟：保留 12 秒，逐条打印教师端状态变化（用于双端联动验收）
func _run_teachhold() -> void:
	var t := 0.0
	var last_rev := -1
	while t < 12.0:
		await get_tree().create_timer(0.2).timeout
		t += 0.2
		var rev := int(current_state.get("revision", -1))
		if rev != last_rev and not current_state.is_empty():
			last_rev = rev
			print("TEACHHOLD rev=%d chapter=%s time=%s focus=%s map=%s scene=%s" % [
				rev, str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
				str(current_state.get("focus_location", "")), str(current_state.get("map_mode", "")),
				str(current_state.get("scene_mode", ""))])
	print("TEACHHOLD_DONE")
	get_tree().quit(0)

# ---------------------------------------------------------------- 双桌截图

func _run_rshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	# 截图从研究室/二维纸图开始（忽略教师端上一次遗留的会议状态）
	_apply_state({"chapter_id": "gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
		"map_mode": "paper_2d", "scene_mode": "research_room"})
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	await _shot(dir + "/r01_default_folded.png")
	cam.global_position = Vector3(-1.7, 1.35, 2.0)
	cam.look_at(Vector3(-2.8, 0.82, 0.6), Vector3.UP)
	await _shot(dir + "/r02_deskA_map.png")
	# 直接展开（视觉验证），等待完成
	_viewer.call("start_unfold", true)
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	cam.global_position = Vector3(1.1, 1.38, 2.35)
	cam.look_at(Vector3(2.35, 0.98, -0.55), Vector3.UP)
	await _shot(dir + "/r03_deskB_3d.png")
	cam.global_transform = keep
	await _shot(dir + "/r04_wide_after_unfold.png")
	# 折回
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	await _shot(dir + "/r05_folded_again.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- 教师联动演示（按帧）

var _td := false
var _td_frame := 0

func _setup_teachdemo() -> void:
	await get_tree().process_frame
	_td = true

func _process_teachdemo() -> void:
	_td_frame += 1
	var f := _td_frame
	if f == 60:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
			"map_mode": "terrain_3d", "scene_mode": "research_room"})
	elif f == 360:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
			"map_mode": "terrain_3d", "scene_mode": "meeting"})
	elif f == 570:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
			"map_mode": "paper_2d", "scene_mode": "research_room"})
	elif f == 700:
		get_tree().quit(0)

# ---------------------------------------------------------------- 走查/展开录像

var _rt2 := false
var _rt2_frame := 0
var _rt2_cam: Camera3D
var _rt2_pos := Vector3.ZERO
var _rt2_look := Vector3.ZERO

func _setup_rstour() -> void:
	await get_tree().process_frame
	_rt2 = true
	_rt2_cam = study.get("desktop").camera
	_rt2_pos = Vector3(-1.9, 1.45, 2.4)
	_rt2_look = Vector3(-2.6, 0.9, 0.7)
	_rt2_cam.global_position = _rt2_pos
	_rt2_cam.look_at(_rt2_look, Vector3.UP)

func _process(delta: float) -> void:
	if _lock_cam and study != null and study.get("desktop") != null:
		var lc: Camera3D = study.get("desktop").camera
		if lc != null:
			lc.global_position = Vector3(0.2, 1.70, 4.4)
			lc.look_at(Vector3(0.0, 0.95, -0.8), Vector3.UP)
			if Engine.get_process_frames() % 120 == 0:
				print("[V16] cam=", lc.global_position, " parent=", lc.get_parent().name if lc.get_parent() else "none")
	if _td:
		_process_teachdemo()
		return
	if _rt2:
		_process_rstour()
	elif _unfold_demo:
		_process_unfolddemo()
	elif _rt2_frame == -1:
		pass

func _process_rstour() -> void:
	_rt2_frame += 1
	var f := _rt2_frame
	if f == 60:
		_rt2_pos = Vector3(-2.0, 1.30, 2.0); _rt2_look = Vector3(-2.8, 0.82, 0.6)
	elif f == 200:
		_rt2_pos = Vector3(1.0, 1.35, 2.2); _rt2_look = Vector3(0.5, 0.9, -0.7)
	elif f == 340:
		_rt2_pos = Vector3(2.2, 1.55, 2.6); _rt2_look = Vector3(-1.2, 1.0, -0.6)
	elif f == 480:
		_rt2_pos = Vector3(1.2, 1.50, -2.8); _rt2_look = Vector3(-1.0, 1.0, 1.2)
	elif f == 620:
		_rt2_pos = Vector3(-1.9, 1.45, 2.4); _rt2_look = Vector3(-2.6, 0.9, 0.7)
	var t := 0.06
	_rt2_cam.global_position = _rt2_cam.global_position.lerp(_rt2_pos, t)
	var look := _rt2_cam.global_position + (-_rt2_cam.global_transform.basis.z)
	look = look.lerp(_rt2_look, t)
	_rt2_cam.look_at(look, Vector3.UP)
	if f == 760:
		get_tree().quit(0)

var _unfold_demo := false
var _ud_frame := 0

func _setup_unfolddemo() -> void:
	await get_tree().process_frame
	_unfold_demo = true
	_ud_frame = 0

func _process_unfolddemo() -> void:
	_ud_frame += 1
	if _ud_frame == 60:
		_viewer.call("start_unfold", false)
	elif _ud_frame == 520:
		_viewer.call("fold_back", true)
	elif _ud_frame == 700:
		get_tree().quit(0)

# ---------------------------------------------------------------- 多角度截图

func _run_room2shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	# 默认：研究室 + 桌 A 纸图
	await _shot(dir + "/study_01_default.png")
	# 桌面近景
	cam.global_position = Vector3(-1.9, 1.25, 1.9)
	cam.look_at(Vector3(-2.8, 0.8, 0.6), Vector3.UP)
	await _shot(dir + "/study_02_deskA.png")
	# 展示桌
	cam.global_position = Vector3(0.9, 1.3, 2.2)
	cam.look_at(Vector3(0.6, 0.9, -0.6), Vector3.UP)
	await _shot(dir + "/study_03_deskB.png")
	cam.global_transform = keep
	get_tree().quit(0)

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[R2SHOT] ", path)

# ---------------------------------------------------------------- 自检

func _run_teachtest() -> void:
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["study_ready"] = study != null and _viewer != null and study.get("desktop") != null
	# 0) 归零：折回桌 A（避免教师端遗留状态影响自检）
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	# 1) 初始：桌 A 二维纸图
	checks["folded_init"] = bool(_viewer.call("can_unfold"))
	# 2) 教师指令：转移展开（fast）
	_apply_state({"chapter_id": "gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
		"map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 600:
		await get_tree().process_frame
		guard += 1
	checks["unfolded"] = bool(_viewer.call("is_interactive"))
	# 3) 折回
	_apply_state({"chapter_id": "gouba", "time_key": "1935-03-10", "focus_location": "",
		"map_mode": "paper_2d", "scene_mode": "research_room"})
	checks["fold_back"] = bool(_viewer.call("can_unfold"))
	# 4) 进入会议
	_apply_state({"chapter_id": "gouba", "time_key": "1935-03-10", "focus_location": "dagu_xinchang",
		"map_mode": "terrain_3d", "scene_mode": "meeting"})
	await get_tree().process_frame
	checks["meeting_enter"] = meeting_active and meeting != null and meeting.visible and not study.visible
	# 5) 返回研究室
	_exit_meeting()
	await get_tree().process_frame
	checks["return_study"] = (not meeting_active) and study.visible
	# 6) 学习记录存在
	checks["record"] = LearningRecord.get_event_count() > 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[TEACHTEST] ", checks)
	print("TEACHTEST_%s" % res)
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)