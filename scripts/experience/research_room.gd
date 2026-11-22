extends Node3D
## V16/V17：虚拟历史研究室（主空间）= 原有研究室 + 教师教学会话桥。
##
## 空间职责：
##   桌 A：V09 数据驱动的二维战役地图（可对折）
##   桌 B：同一视野的真实 DEM 地形；可折回平面
##   苟坝会议堂屋：仅在 scene_mode=meeting 时切入，退出回研究室
##
## 教师端同步教学语义状态（章节/时间/地点/二维三维/场景/视野范围），不改相机；
## 学生端回传当前场景与学习进度摘要（不含作答全文）。

const MAIN_SCENE := "res://scenes/main/main.tscn"
const MEETING_SCENE := "res://scenes/experience/gouba_vr.tscn"
const DEFAULT_LAYERS := ["terrain", "red_ops", "kmt_ops", "battle_sites"]

var study: Node3D
var meeting: Node3D
var ui: CanvasLayer
var banner: Label
var conn_label: Label
var note_label: Label
var meeting_active := false
var current_state: Dictionary = {}
var pending_focus := ""
var _saved_cam: Camera3D
var _viewer: Node
var _lock_cam := false
var _record_cam := false
var _record_look := Vector3.ZERO
var _status_timer := 0.0
var _last_status := ""

func _ready() -> void:
	process_priority = 1000
	_build_ui()
	var ps: PackedScene = load(MAIN_SCENE)
	study = ps.instantiate()
	study.name = "Study"
	add_child(study)
	# main.gd 的构建是异步的（地图/档案卡），等待 viewer/desktop 就绪
	var guard := 0
	while (study.get("viewer") == null or study.get("desktop") == null) and guard < 900:
		await get_tree().process_frame
		guard += 1
	_viewer = study.get("viewer")
	print("[V17] viewport=", get_viewport().get_visible_rect().size, " window=", DisplayServer.window_get_size())
	if study.get("desktop") != null:
		var cam: Camera3D = study.get("desktop").camera
		cam.fov = 82.0
		cam.global_position = Vector3(-0.30, 1.95, 3.80)
		cam.look_at(Vector3(-0.20, 0.95, -0.30), Vector3.UP)
	var intro = study.get("intro")
	if intro != null and intro.has_method("close") and bool(intro.call("is_open")):
		intro.call("close")
		study.set("ui_blocked", false)
	var hud0 = study.get("hud")
	if hud0 != null:
		hud0.call("set_presentation", true)
		hud0.call("set_objective", "研究室：桌 A 二维地图 → 桌 B 三维地形 ｜ 任务 A/B/C / 证据分类 / O 导出")
	TeachingSession.state_changed.connect(_on_state)
	TeachingSession.connection_changed.connect(_on_conn)
	if not TeachingSession.state.is_empty():
		_on_state(TeachingSession.state)
	else:
		_apply_state(_default_state())
	_on_conn(TeachingSession.is_connected_to_teacher())
	LearningRecord.log_event("v17_research_room_enter", {})
	for a in OS.get_cmdline_user_args():
		if a == "--teachtest":
			_run_teachtest()
			return
		if a == "--studycheck":
			print("STUDYCHECK_PASS study=true viewer=%s desktop=%s geo=%s" % [
				str(_viewer != null), str(study.get("desktop") != null), str(GeoData.locations.size())])
			get_tree().quit(0)
			return
		if a == "--v17check":
			_run_v17check()
			return
		if a == "--v17flow":
			_run_v17flow()
			return
		if a == "--v17delivery":
			_run_v17delivery()
			return
		if a == "--v17hover":
			_run_v17hover()
			return
		if a.begins_with("--v17shots="):
			_run_v17shots(a.get_slice("=", 1))
			return
		if a == "--teachdemo":
			_setup_teachdemo()
			return
		if a == "--teachcam":
			_lock_cam = true
			if study.get("desktop") != null:
				study.get("desktop").enabled = false
		if a == "--recordcam":
			_record_cam = true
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

func _default_state() -> Dictionary:
	return {
		"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
		"focus_location": "dagu_xinchang", "map_scope": "event",
		"map_mode": "paper_2d", "scene_mode": "research_room",
		"layers": DEFAULT_LAYERS.duplicate(), "revision": 0,
	}

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "TeachingUI"
	ui.layer = 20
	add_child(ui)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(16, 16)
	panel.add_theme_stylebox_override("panel", _style(Color(0.07, 0.065, 0.06, 0.92), Color(0.42, 0.36, 0.25), 1, 6, 10))
	ui.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	panel.add_child(v)
	var t := Label.new()
	t.text = "虚拟历史研究室 ｜ 同一份历史地理数据"
	_style_label(t, 16, Color(0.90, 0.80, 0.55))
	v.add_child(t)
	banner = Label.new()
	banner.text = "章节：— ｜ 时间：— ｜ 关注：— ｜ 桌 A：二维地图"
	_style_label(banner, 13, Color(0.86, 0.82, 0.72))
	v.add_child(banner)
	note_label = Label.new()
	note_label.text = "底图：DEM 山体阴影"
	_style_label(note_label, 11, Color(0.66, 0.62, 0.54))
	v.add_child(note_label)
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
	conn_label.text = "教学服务：%s ｜ %s" % [
		"已连接" if ok else "未连接（本地可用）", TeachingSession.endpoint_label()]
	conn_label.add_theme_color_override("font_color",
		Color(0.55, 0.78, 0.52) if ok else Color(0.66, 0.62, 0.54))

func _on_state(s: Dictionary) -> void:
	_apply_state(s)

func _apply_state(s: Dictionary) -> void:
	current_state = s.duplicate(true)
	var chapter := str(s.get("chapter_id", "N4_gouba"))
	var tkey := str(s.get("time_key", GeoData.time_key(float(s.get("time_sort", 10.2)))))
	var focus := str(s.get("focus_location", ""))
	var map_mode := str(s.get("map_mode", "paper_2d"))
	var scene_mode := str(s.get("scene_mode", "research_room"))
	var scope := str(s.get("map_scope", "global" if focus == "" else "event"))
	pending_focus = focus
	if banner != null:
		banner.text = "章节：%s ｜ 时间：%s ｜ 关注：%s ｜ 桌 %s ｜ %s" % [
			GeoData.node_title(chapter), tkey, GeoData.focus_name(focus),
			"B：三维地形" if map_mode == "terrain_3d" else "A：二维地图",
			"全局" if scope == "global" else "事件"]
	print("[TEACH] state chapter=", chapter, " time=", tkey, " focus=", focus,
		" scope=", scope, " map=", map_mode, " scene=", scene_mode)
	LearningRecord.log_event("v17_teacher_state", {
		"chapter": chapter, "time": tkey, "focus": focus, "scope": scope,
		"map_mode": map_mode, "scene_mode": scene_mode,
		"layers": s.get("layers", []), "revision": int(s.get("revision", -1))})
	# 先更新桌 A/B，再决定是否进入会议：返回研究室时地形已就位
	if _viewer != null and _viewer.has_method("apply_teaching_state"):
		_viewer.call("apply_teaching_state", s)
		if note_label != null:
			note_label.text = "地形：" + str(_viewer.call("view_note"))
	if scene_mode == "meeting":
		_enter_meeting(s)
	elif meeting_active:
		_exit_meeting()
	_report_status(true)

func _enter_meeting(s: Dictionary) -> void:
	if meeting_active:
		return
	# 先保存研究室相机，再实例化会议（会议 _ready 会把自己的相机设为 current）
	_saved_cam = get_viewport().get_camera_3d()
	if meeting == null:
		var ps: PackedScene = load(MEETING_SCENE)
		meeting = ps.instantiate()
		meeting.name = "GoubaMeeting"
		add_child(meeting)
		meeting.connect("exit_requested", Callable(self, "_exit_meeting"))
	meeting_active = true
	_set_study_visible(false)
	if study.get("hud") != null:
		study.get("hud").call("clear_flash")
		study.get("hud").visible = false
	call_deferred("_set_study_visible", false)
	meeting.visible = true
	var cam := meeting.get_node_or_null("PreviewCamera") as Camera3D
	if cam != null:
		cam.make_current()
	var focus := str(s.get("focus_location", "dagu_xinchang"))
	meeting.call("set_beat", 3, true)
	if meeting.get("sandbox") != null and focus != "":
		meeting.call("_on_sandbox_location", focus, false)
	if banner != null:
		banner.text = "会议：苟坝会议堂屋 ｜ 时间：%s ｜ 关注：%s" % [
			str(s.get("time_key", "")), GeoData.focus_name(focus)]
	LearningRecord.log_event("v17_enter_meeting_from_study", {"focus": focus, "chapter": str(s.get("chapter_id", ""))})
	_report_status(true)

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
	if study.get("hud") != null:
		study.get("hud").visible = true
	if _saved_cam != null:
		_saved_cam.make_current()
	elif study.get("desktop") != null:
		(study.get("desktop").camera as Camera3D).make_current()
	if banner != null:
		banner.text = "章节：%s ｜ 时间：%s ｜ 关注：%s ｜ 桌 A：二维地图" % [
			GeoData.node_title(str(current_state.get("chapter_id", "N4_gouba"))),
			str(current_state.get("time_key", "")), GeoData.focus_name(pending_focus)]
	LearningRecord.log_event("v17_return_to_study", {"focus": pending_focus})
	_report_status(true)

# ---------------------------------------------------------------- 学生状态回传

func _process(delta: float) -> void:
	if _record_cam and not meeting_active and study.get("desktop") != null:
		var rc: Camera3D = study.get("desktop").camera
		var target_pos := Vector3(-2.80, 1.62, 1.95)
		var target_look := Vector3(-2.80, 0.79, 0.76)
		if str(current_state.get("map_mode", "paper_2d")) == "terrain_3d":
			target_pos = Vector3(1.65, 1.78, 1.90)
			target_look = Vector3(2.55, 1.02, -0.55)
		rc.global_position = rc.global_position.lerp(target_pos, 0.07)
		var look := rc.global_position + (-rc.global_transform.basis.z)
		look = look.lerp(target_look, 0.09)
		rc.look_at(look, Vector3.UP)
	if _lock_cam and study != null and study.get("desktop") != null:
		var lc: Camera3D = study.get("desktop").camera
		if lc != null:
			lc.global_position = Vector3(0.2, 1.70, 4.4)
			lc.look_at(Vector3(0.0, 0.95, -0.8), Vector3.UP)
	_status_timer += delta
	if _status_timer >= 2.0:
		_status_timer = 0.0
		_report_status(false)
	if _td:
		_process_teachdemo()
		return
	if _rt2:
		_process_rstour()
	elif _unfold_demo:
		_process_unfolddemo()

func _report_status(force: bool) -> void:
	if not TeachingSession.is_connected_to_teacher():
		return
	var status := _build_status()
	var sig := JSON.stringify(status)
	if not force and sig == _last_status:
		return
	_last_status = sig
	TeachingSession.report_status(status)

func _build_status() -> Dictionary:
	var tasks := {}
	for k in ["review", "locate", "essay", "evidence"]:
		tasks[k] = LearningRecord.is_task_completed(k)
	var ev := LearningRecord.get_task_progress("evidence")
	var summary := LearningRecord.get_summary()
	var types: Dictionary = summary.get("events_by_type", {})
	var plan := 0
	if meeting != null and meeting.get("sandbox") != null:
		plan = int(meeting.get("sandbox").call("plan_point_count"))
	return {
		"student_id": "local",
		"scene": "meeting" if meeting_active else "research_room",
		"chapter_id": str(current_state.get("chapter_id", "")),
		"time_key": str(current_state.get("time_key", "")),
		"focus_location": str(current_state.get("focus_location", "")),
		"map_mode": str(current_state.get("map_mode", "paper_2d")),
		"tasks": tasks,
		"evidence_correct": int(ev.get("correct", 0)),
		"evidence_total": int(ev.get("total", 0)),
		"judgement_done": (bool(tasks.get("review", false)) and bool(tasks.get("essay", false))) \
			or int(types.get("gouba_judgment", 0)) > 0,
		"plan_points": plan,
		"exported": int(types.get("teaching_result_exported", 0)) > 0,
		"ts": int(Time.get_unix_time_from_system()),
	}

# ---------------------------------------------------------------- 联机冒烟

func _run_teachlive() -> void:
	var waited := 0.0
	while current_state.is_empty() and waited < 15.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
	if current_state.is_empty():
		print("TEACHLIVE_FAIL no_state connected=%s" % str(TeachingSession.is_connected_to_teacher()))
		get_tree().quit(2)
		return
	print("TEACHLIVE_OK chapter=%s time=%s focus=%s scope=%s map=%s scene=%s" % [
		str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
		str(current_state.get("focus_location", "")), str(current_state.get("map_scope", "")),
		str(current_state.get("map_mode", "")), str(current_state.get("scene_mode", ""))])
	get_tree().quit(0)

func _run_teachhold() -> void:
	var t := 0.0
	var last_rev := -1
	while t < 14.0:
		await get_tree().create_timer(0.2).timeout
		t += 0.2
		var rev := int(current_state.get("revision", -1))
		if rev != last_rev and not current_state.is_empty():
			last_rev = rev
			print("TEACHHOLD rev=%d chapter=%s time=%s focus=%s scope=%s map=%s scene=%s" % [
				rev, str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
				str(current_state.get("focus_location", "")), str(current_state.get("map_scope", "")),
				str(current_state.get("map_mode", "")), str(current_state.get("scene_mode", ""))])
	print("TEACHHOLD_DONE")
	get_tree().quit(0)

# ---------------------------------------------------------------- V17 数据闭环自检

func _run_v17flow() -> void:
	await get_tree().process_frame
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	var ok := meeting_active and meeting != null
	if ok:
		meeting.call("set_beat", 4, true)
		meeting.set("pending_stance", "against")
		var reason: LineEdit = meeting.get("ct_reason")
		if reason != null:
			reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
		meeting.call("_submit_judgment")
	await get_tree().process_frame
	var summary := LearningRecord.get_summary()
	var types: Dictionary = summary.get("events_by_type", {})
	var before := int(types.get("gouba_judgment", 0))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	var after := int(LearningRecord.get_summary().get("events_by_type", {}).get("gouba_judgment", 0))
	if before < 1 or after < before:
		ok = false
	if meeting_active or not study.visible:
		ok = false
	print("V17FLOW_%s judgments=%d->%d meeting_active=%s study_visible=%s events=%d" % [
		"PASS" if ok else "FAIL", before, after, str(meeting_active), str(study.visible), LearningRecord.get_event_count()])
	get_tree().quit(0 if ok else 1)

## 交付验收：教师服务实际下发状态 → 双桌 → 地形 → 会议判断 → 返回 → 导出学习记录
func _run_v17delivery() -> void:
	print("DELIVERYFLOW_WAIT 等待教师端下发状态…")
	var waited := 0.0
	var submitted := false
	var saw_terrain := false
	var saw_meeting := false
	while waited < 120.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
		if current_state.is_empty():
			continue
		var scene := str(current_state.get("scene_mode", "research_room"))
		var mode := str(current_state.get("map_mode", "paper_2d"))
		if mode == "terrain_3d" and scene == "research_room":
			saw_terrain = true
		if scene == "meeting":
			saw_meeting = true
			if not submitted:
				await get_tree().create_timer(1.2).timeout
				if meeting != null and meeting_active:
					meeting.call("set_beat", 4, true)
					meeting.set("pending_stance", "against")
					var reason: LineEdit = meeting.get("ct_reason")
					if reason != null:
						reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
					meeting.call("_submit_judgment")
					submitted = true
					print("DELIVERYFLOW_JUDGMENT 已提交")
		if submitted and scene == "research_room" and mode == "paper_2d" \
				and float(current_state.get("time_sort", 0.0)) >= 15.0:
			var path := LearningRecord.export_learning_result()
			var exists := path != "" and FileAccess.file_exists(path)
			print("DELIVERYFLOW_%s terrain=%s meeting=%s export=%s file=%s" % [
				"PASS" if (saw_terrain and saw_meeting and exists) else "FAIL",
				str(saw_terrain), str(saw_meeting), str(exists), path])
			await get_tree().process_frame
			get_tree().quit(0 if (saw_terrain and saw_meeting and exists) else 1)
			return
	print("DELIVERYFLOW_FAIL timeout terrain=%s meeting=%s submitted=%s state=%s" % [
		str(saw_terrain), str(saw_meeting), str(submitted), str(current_state)])
	get_tree().quit(2)

func _run_v17hover() -> void:
	await get_tree().process_frame
	_viewer.call("fold_back", true)
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "global", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	var cam: Camera3D = study.get("desktop").camera
	var isys = study.get("interact_sys")
	var marks: Dictionary = _viewer.get("markers")
	for pid in marks:
		var mk: Node3D = marks[pid]
		var mp: Vector3 = mk.global_position + Vector3(0, 0.03, 0)
		print("[HOVERDBG] ", pid, " pos=", mk.global_position, " scale=", mk.scale)
		var dir := (mp - cam.global_position).normalized()
		cam.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), mp - dir * 2.0)
		var got: String = str(isys.call("update_hover", cam, 3.4))
		print("[HOVERDBG]   hover=", got, " hovered=", str(isys.get("hovered")))
		if pid == "tucheng":
			for ch in mk.get_children():
				if ch is Area3D:
					print("[HOVERDBG] area layer=", ch.collision_layer, " mask=", ch.collision_mask, " monitoring=", ch.monitoring, " monitorable=", ch.monitorable)
					for cc in ch.get_children():
						if cc is CollisionShape3D:
							print("[HOVERDBG] shape disabled=", cc.disabled, " shape=", cc.shape)
			var space := get_viewport().get_world_3d().direct_space_state
			var from := mp + Vector3(0, 1.2, 0)
			var to := mp - Vector3(0, 1.2, 0)
			var q := PhysicsRayQueryParameters3D.create(from, to, 2)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			print("[HOVERDBG] down ray=", str(space.intersect_ray(q)))
	get_tree().quit(0)

func _run_v17check() -> void:
	await get_tree().process_frame
	var ok := true
	if not GeoData.verify_control_points():
		ok = false
	# 2) 时间门禁
	if not GeoData.verify_time_gates():
		ok = false
	# 3) 桌 A/B 同一视图
	var st := {"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room",
		"layers": DEFAULT_LAYERS}
	_apply_state(st)
	await get_tree().process_frame
	var event_bbox: Array = GeoData.bbox_for_state(st)
	var field_bbox: Array = _viewer.get("bbox")
	if str(field_bbox) != str(event_bbox):
		ok = false
		print("[V17CHECK] bbox mismatch viewer=%s geo=%s" % [str(field_bbox), str(event_bbox)])
	print("[V17CHECK] N4 event bbox=%s span=%.1fkm aspect=%.2f note=%s" % [
		str(event_bbox), GeoData.bbox_span_km(event_bbox), GeoData.bbox_aspect(event_bbox), str(_viewer.call("view_note"))])
	# 4) 展开 + 聚焦
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	var focused: Dictionary = _viewer.call("focus_place", "dagu_xinchang")
	if focused.is_empty():
		ok = false
		print("[V17CHECK] dagu_xinchang 未能在桌 B 聚焦")
	print("[V17CHECK] focused=%s highlight=%s" % [str(focused.get("name", "")), str(_viewer.get("highlight_id"))])
	# 5) 返回桌 A
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	var folded := bool(_viewer.call("can_unfold"))
	if not folded:
		ok = false
	print("V17CHECK_%s bbox=%s folded=%s" % ["PASS" if ok else "FAIL", str(event_bbox), str(folded)])
	get_tree().quit(0 if ok else 1)

# ---------------------------------------------------------------- 双桌截图

func _run_rshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	_apply_state(_default_state())
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	await _shot(dir + "/r01_default_folded.png")
	cam.global_position = Vector3(-1.7, 1.35, 2.0)
	cam.look_at(Vector3(-2.8, 0.82, 0.6), Vector3.UP)
	await _shot(dir + "/r02_deskA_map.png")
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	cam.global_position = Vector3(1.1, 1.38, 2.35)
	cam.look_at(Vector3(2.35, 0.98, -0.55), Vector3.UP)
	await _shot(dir + "/r03_deskB_3d.png")
	cam.global_transform = keep
	await _shot(dir + "/r04_wide_after_unfold.png")
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	await _shot(dir + "/r05_folded_again.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- V17 交付截图

func _run_v17shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	_apply_state(_default_state())
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	cam.global_position = Vector3(-0.30, 1.95, 3.80)
	cam.look_at(Vector3(-0.20, 0.95, -0.30), Vector3.UP)
	keep = cam.global_transform
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await _shot(dir + "/student_01_room_dual_desk.png")
	cam.global_position = Vector3(-2.80, 2.05, 2.28)
	cam.look_at(Vector3(-2.80, 0.79, 0.78), Vector3.UP)
	await _shot(dir + "/student_02_deskA_real_map.png")
	# 放大桌 A 局部（事件视野）
	cam.global_position = Vector3(-2.80, 2.15, 1.12)
	cam.look_at(Vector3(-2.80, 0.79, 0.74), Vector3.UP)
	await _shot(dir + "/student_03_deskA_close.png")
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	cam.global_position = Vector3(1.55, 1.95, 1.75)
	cam.look_at(Vector3(2.55, 1.00, -0.55), Vector3.UP)
	await _shot(dir + "/student_04_deskB_real_dem.png")
	cam.global_position = Vector3(2.40, 1.55, 0.45)
	cam.look_at(Vector3(2.72, 1.05, -0.62), Vector3.UP)
	await _shot(dir + "/student_05_deskB_close.png")
	# 会议
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/student_06_meeting.png")
	# 返回研究室（恢复双桌）
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	cam.global_transform = keep
	await _shot(dir + "/student_07_back_to_room.png")
	# 时间推进后的桌 A：同一条路线的门控变化
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 15.5, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	cam.global_position = Vector3(-2.80, 2.05, 2.28)
	cam.look_at(Vector3(-2.80, 0.79, 0.78), Vector3.UP)
	await _shot(dir + "/student_08_deskA_time_155.png")
	# 时间推进后的桌 B：军事图层随 time_sort 变化
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 15.5, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room",
		"fast": true, "layers": DEFAULT_LAYERS})
	var g2 := 0
	while not bool(_viewer.call("is_interactive")) and g2 < 900:
		await get_tree().process_frame
		g2 += 1
	cam.global_position = Vector3(1.55, 1.95, 1.75)
	cam.look_at(Vector3(2.55, 1.00, -0.55), Vector3.UP)
	await _shot(dir + "/student_09_deskB_time_155.png")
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
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "terrain_3d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	elif f == 360:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	elif f == 570:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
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
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	await _shot(dir + "/study_01_default.png")
	cam.global_position = Vector3(-1.9, 1.25, 1.9)
	cam.look_at(Vector3(-2.8, 0.8, 0.6), Vector3.UP)
	await _shot(dir + "/study_02_deskA.png")
	cam.global_position = Vector3(0.9, 1.3, 2.2)
	cam.look_at(Vector3(0.6, 0.9, -0.6), Vector3.UP)
	await _shot(dir + "/study_03_deskB.png")
	cam.global_transform = keep
	get_tree().quit(0)

func _shot(path: String) -> void:
	await get_tree().process_frame
	_clear_hud()
	await get_tree().process_frame
	_clear_hud()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[V17SHOT] ", path)

func _clear_hud() -> void:
	if study != null and study.get("hud") != null:
		study.get("hud").call("clear_flash")
	if meeting != null and meeting.has_method("set_status"):
		meeting.call("set_status", " ")

# ---------------------------------------------------------------- 自检

func _run_teachtest() -> void:
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["study_ready"] = study != null and _viewer != null and study.get("desktop") != null
	checks["geo_ready"] = GeoData.locations.size() >= 10
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	checks["folded_init"] = bool(_viewer.call("can_unfold"))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 600:
		await get_tree().process_frame
		guard += 1
	checks["unfolded"] = bool(_viewer.call("is_interactive"))
	# 关键：事件视野内聚焦打鼓新场
	var p: Dictionary = _viewer.call("focus_place", "dagu_xinchang")
	checks["focus_dagu"] = not p.is_empty()
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	checks["fold_back"] = bool(_viewer.call("can_unfold"))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	checks["meeting_enter"] = meeting_active and meeting != null and meeting.visible and not study.visible
	_exit_meeting()
	await get_tree().process_frame
	checks["return_study"] = (not meeting_active) and study.visible
	checks["record"] = LearningRecord.get_event_count() > 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[TEACHTEST] ", checks)
	print("TEACHTEST_%s" % res)
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)