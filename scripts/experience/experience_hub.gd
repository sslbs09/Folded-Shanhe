extends Node3D
## V12：完整体验总控（全局长征沙盘 → 历史节点 → 苟坝 VR 会议 → 复盘 → 学习记录）。
##
## 组成：
##   WorldMap（V09/V11 跨区域沙盘，作为全局阶段；外部接管会议入口）
##   GoubaVR（V12 会议室：空间面板 + 桌面立体沙盘）
##   Cluster UI（历史主线列表 / 节点信息 / 结束导出）
##
## 情报门禁：苟坝判断+揭示前，3/14 之后的节点锁定；世界地图时间轴同步门控。
## 不虚构：background 节点只显示时间/地点/未展开状态。

const NODES_JSON := "res://data/experience/timeline_nodes.json"
const WORLD_MAP := "res://scenes/map/world_map.tscn"
const MEETING := "res://scenes/experience/gouba_vr.tscn"

var wm: Node3D
var meeting: Node3D
var ui: CanvasLayer
var nodes: Array = []
var node_buttons: Dictionary = {}
var info_title: Label
var info_body: RichTextLabel
var status_label: Label
var journal_label: Label
var active_node := ""
var judgment_done := false
var revealed := false
var meeting_active := false
var journal: Array = []

func _ready() -> void:
	_load_nodes()
	_build_world()
	_build_ui()
	_refresh_nodes()
	_select_node("N4_gouba", false)
	LearningRecord.log_event("v12_experience_started", {"nodes": nodes.size()})
	for a in OS.get_cmdline_user_args():
		if a == "--e2e":
			_run_e2e()
			return
		if a.begins_with("--hshots="):
			_run_hshots(a.get_slice("=", 1))
			return
		if a == "--hdemo":
			_setup_hdemo()
			return
		if a == "--pkgcheck":
			_run_pkgcheck()
			return

func _load_nodes() -> void:
	var f := FileAccess.open(NODES_JSON, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		nodes = (v as Dictionary).get("nodes", [])

func _build_world() -> void:
	var ps: PackedScene = load(WORLD_MAP)
	wm = ps.instantiate()
	wm.set("external_meeting_handler", true)
	add_child(wm)
	wm.connect("meeting_request", Callable(self, "_enter_meeting"))

# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "ExperienceUI"
	add_child(ui)
	var left := PanelContainer.new()
	left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left.position = Vector2(16, 132)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_stylebox_override("panel", _style(Color(0.07, 0.068, 0.062, 0.94), Color(0.34, 0.29, 0.21), 1, 6, 10))
	ui.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var t := Label.new()
	t.text = "历史主线"
	_style_label(t, 18, Color(0.88, 0.70, 0.34))
	lv.add_child(t)
	for n in nodes:
		var node := n as Dictionary
		var b := Button.new()
		b.text = "%d  %s" % [int(node.get("order", 0)), str(node.get("title", ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(272, 34)
		_style_label(b, 14, Color(0.90, 0.86, 0.76))
		var nid := str(node.get("id", ""))
		b.pressed.connect(func() -> void: _select_node(nid, true))
		lv.add_child(b)
		node_buttons[nid] = b
	var exp := Button.new()
	exp.text = "结束并导出学习记录"
	exp.custom_minimum_size = Vector2(272, 34)
	_style_label(exp, 13, Color(0.95, 0.85, 0.60))
	exp.pressed.connect(_export_record)
	lv.add_child(exp)
	# 右侧节点信息
	var right := PanelContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_LEFT)
	right.position = Vector2(16, 452)
	right.custom_minimum_size = Vector2(320, 392)
	right.add_theme_stylebox_override("panel", _style(Color(0.075, 0.072, 0.066, 0.95), Color(0.34, 0.29, 0.21), 1, 6, 10))
	ui.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right.add_child(rv)
	info_title = Label.new()
	_style_label(info_title, 19, Color(0.90, 0.86, 0.76))
	info_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(info_title)
	var iscroll := ScrollContainer.new()
	iscroll.custom_minimum_size = Vector2(300, 310)
	iscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(iscroll)
	info_body = RichTextLabel.new()
	info_body.bbcode_enabled = true
	info_body.fit_content = true
	info_body.custom_minimum_size = Vector2(296, 310)
	_style_label(info_body, 13, Color(0.85, 0.80, 0.69))
	iscroll.add_child(info_body)
	# 底部状态
	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	status_label.offset_left = -640
	status_label.offset_right = -24
	status_label.offset_top = -114
	_style_label(status_label, 13, Color(0.78, 0.74, 0.64))
	ui.add_child(status_label)
	journal_label = Label.new()
	journal_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	journal_label.offset_left = -640
	journal_label.offset_right = -24
	journal_label.offset_top = -92
	_style_label(journal_label, 12, Color(0.70, 0.66, 0.56))
	journal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui.add_child(journal_label)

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
	if c is RichTextLabel:
		(c as RichTextLabel).add_theme_color_override("default_color", color)
		(c as RichTextLabel).add_theme_color_override("normal_font_color", color)

# ---------------------------------------------------------------- 节点

func _node(nid: String) -> Dictionary:
	for n in nodes:
		if str((n as Dictionary).get("id", "")) == nid:
			return n as Dictionary
	return {}

func _locked(node: Dictionary) -> bool:
	return str(node.get("status", "")) == "gated" and not revealed

func _refresh_nodes() -> void:
	for nid in node_buttons:
		var b := node_buttons[nid] as Button
		var node := _node(str(nid))
		var lock := _locked(node)
		b.disabled = lock
		b.text = "%d  %s%s" % [int(node.get("order", 0)), str(node.get("title", "")),
			"  [锁]" if lock else ("" if str(node.get("status", "")) != "background" else "  ·背景")]
	status_label.text = "门禁：%s ｜ 已查看史料 %d ｜ 判断 %d" % [
		"已揭示（后续节点解锁）" if revealed else ("已提交判断（待揭示）" if judgment_done else "未提交判断（3/14 后节点锁定）"),
		LearningRecord.get_event_count(), 0]
	journal_label.text = "节点：%s ｜ 时间轴：%.1f（3月）" % [
		active_node, float(wm.get("time_sort")) if wm != null else 0.0]

func _select_node(nid: String, user: bool) -> void:
	var node := _node(nid)
	if node.is_empty():
		return
	if _locked(node):
		info_title.text = "%s（未解锁）" % str(node.get("title", ""))
		info_body.text = "[color=#d07a5a]%s[/color]\n\n完成苟坝会议判断并点“揭示 3/11 之后”后解锁。" % str(node.get("note", ""))
		return
	active_node = nid
	var mode := str(node.get("mode", "map"))
	# 背景节点：沙盘固定 3/8，仅定位地点
	var t := float(node.get("sandbox_time", 10.0))
	if mode == "background":
		t = 8.0
	wm.call("set_time", t)
	if mode == "meeting":
		_show_node_info(node)
		if user:
			_enter_meeting()
			return
	elif mode == "map":
		_focus_location(str(node.get("location_id", "")))
	_show_node_info(node)
	if user:
		LearningRecord.log_event("v12_node_viewed", {"node": nid, "mode": mode, "time": t})
	_refresh_nodes()

func _focus_location(lid: String) -> void:
	if wm == null or lid == "":
		return
	var loc: Dictionary = wm.call("_location_by_id", lid)
	if loc.is_empty():
		return
	var geo: GeoMap = wm.get("geo") as GeoMap
	var p: Vector3 = geo.lonlat_to_local(float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)),
		Callable(wm, "_height_km"))
	if wm.has_method("_goto_smooth"):
		wm.call("_goto_smooth", p, 22.0, 0.9, 2.3, 0.7)
	else:
		wm.call("_goto", p, 22.0, 0.9, 2.3)

func _show_node_info(node: Dictionary) -> void:
	info_title.text = "%s ｜ %s" % [str(node.get("title", "")), str(node.get("date_label", ""))]
	var loc: Dictionary = wm.call("_location_by_id", str(node.get("location_id", ""))) if wm != null else {}
	var txt := ""
	if str(node.get("status", "")) == "background":
		txt += "[color=#d07a5a]背景节点：本工程未接入该节点的独立史料与对话。[/color]\n\n"
	txt += "%s\n\n" % str(node.get("summary", ""))
	if not loc.is_empty():
		txt += "[color=#8f8468]地点：%s ｜ %s ｜ ±%d m[/color]\n\n" % [
			str(loc.get("historical_name", "")), str(loc.get("source_class", "")), int(loc.get("uncertainty_m", 1000))]
	if not (node.get("known", []) as Array).is_empty():
		txt += "[b][color=#7fb0d8]当时可知[/color][/b]\n"
		for x in node.get("known", []):
			txt += "· %s\n" % str(x)
		txt += "\n"
	if not (node.get("unknown", []) as Array).is_empty():
		txt += "[b][color=#d8a05f]尚未知[/color][/b]\n"
		for x in node.get("unknown", []):
			txt += "· %s\n" % str(x)
		txt += "\n"
	if not (node.get("later", []) as Array).is_empty():
		txt += "[b][color=#9a8f6f]后世确认（揭示后）[/color][/b]\n"
		for x in node.get("later", []):
			txt += ("· %s\n" % str(x)) if revealed else "· [color=#6f6a5c]（揭示后显示）[/color]\n"
		txt += "\n"
	if not (node.get("refs", []) as Array).is_empty():
		txt += "[color=#8f8468]refs：%s[/color]\n" % "、".join(node.get("refs", []))
	if str(node.get("note", "")) != "":
		txt += "\n[color=#9a8f6f]%s[/color]" % str(node.get("note", ""))
	info_body.text = txt

# ---------------------------------------------------------------- 会议

func _enter_meeting() -> void:
	if meeting_active:
		return
	if meeting == null:
		var ps: PackedScene = load(MEETING)
		if ps == null:
			push_error("V12 会议场景缺失")
			return
		meeting = ps.instantiate()
		add_child(meeting)
		meeting.connect("judgment_submitted", Callable(self, "_on_judgment"))
		meeting.connect("reveal_requested", Callable(self, "_on_reveal"))
		meeting.connect("exit_requested", Callable(self, "_exit_meeting"))
		meeting.connect("location_focused", Callable(self, "_on_meeting_location"))
	meeting_active = true
	meeting.visible = true
	if wm != null:
		wm.visible = false
		wm.set_process(false)
		wm.set_process_unhandled_input(false)
		var wm_ui := wm.get("ui_root") as CanvasLayer
		if wm_ui != null:
			wm_ui.visible = false
	if ui != null:
		ui.visible = false
	var cam: Camera3D = meeting.get_node_or_null("PreviewCamera") as Camera3D
	if cam != null:
		cam.make_current()
	LearningRecord.log_event("v12_enter_meeting", {"from_node": active_node})

func _exit_meeting() -> void:
	if not meeting_active:
		return
	meeting_active = false
	if meeting != null:
		meeting.visible = false
	if wm != null:
		wm.visible = true
		wm.set_process(true)
		wm.set_process_unhandled_input(true)
		var wm_ui2 := wm.get("ui_root") as CanvasLayer
		if wm_ui2 != null:
			wm_ui2.visible = true
		var cam: Camera3D = wm.get("cam") as Camera3D
		if cam != null:
			cam.make_current()
		wm.call("set_time", 16.0 if revealed else 10.0)
	if ui != null:
		ui.visible = true
	_refresh_nodes()
	_select_node(("N6_sandu" if revealed else "N4_gouba"), false)
	LearningRecord.log_event("v12_exit_meeting", {"revealed": revealed})

func _on_judgment(rec: Dictionary) -> void:
	judgment_done = true
	journal.append(rec)
	_refresh_nodes()

func _on_reveal() -> void:
	revealed = true
	_refresh_nodes()
	LearningRecord.log_event("v12_reveal_unlocked", {"nodes": nodes.size()})

func _on_meeting_location(lid: String) -> void:
	LearningRecord.log_event("v12_meeting_location", {"location": lid})

# ---------------------------------------------------------------- 导出

func _export_record() -> void:
	var path := LearningRecord.export_learning_result()
	status_label.text = "学习记录已导出：%s" % path
	LearningRecord.log_event("v12_experience_finished", {"nodes": nodes.size(), "revealed": revealed})
	print("[V12] export ", path)

# ---------------------------------------------------------------- XR 转发

func xr_pointer_select(from: Vector3, dir: Vector3) -> void:
	if meeting_active and meeting != null and meeting.has_method("xr_pointer_select"):
		meeting.call("xr_pointer_select", from, dir)

func xr_pointer_hover(from: Vector3, dir: Vector3) -> void:
	if meeting_active and meeting != null and meeting.has_method("xr_pointer_hover"):
		meeting.call("xr_pointer_hover", from, dir)

func xr_back() -> void:
	if meeting_active:
		_exit_meeting()

## 导出包自检：确认 pck 内地形/高程/节点可用（用于验证 Windows 包，不是替代完整 E2E）
func _run_pkgcheck() -> void:
	await get_tree().process_frame
	var geo: GeoMap = wm.get("geo") as GeoMap
	var h1 := geo.elev_at(106.5649, 27.6524)
	var h2 := geo.elev_at(106.2167, 27.4625)
	var ok := absf(h1 - 1096.0) < 40.0 and absf(h2 - 919.0) < 40.0
	print("[PKGCHECK] gouba=%.0f dagu=%.0f nodes=%d ok=%s" % [h1, h2, nodes.size(), str(ok)])
	print("PKGCHECK_%s" % ("PASS" if ok else "FAIL"))
	LearningRecord.log_event("v12_pkgcheck", {"gouba_m": h1, "dagu_m": h2, "ok": ok})
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)

# ---------------------------------------------------------------- 截图 / 演示

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[HSHOT] ", path)

func _run_hshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/v12_10_hub_global.png")
	_select_node("N4_gouba", true)
	await get_tree().process_frame
	await _shot(dir + "/v12_11_meeting_enter.png")
	meeting.call("set_beat", 3, true)
	await get_tree().process_frame
	await _shot(dir + "/v12_12_beat4.png")
	meeting.call("_on_sandbox_location", "dagu_xinchang")
	await get_tree().process_frame
	await _shot(dir + "/v12_13_focus_dagu.png")
	meeting.call("set_beat", 4, true)
	meeting.set("pending_stance", "oppose")
	(meeting.get("ct_reason") as LineEdit).text = "反对进攻：滇军可能先到新场，主力十二日才能集中（GX-07）。"
	(meeting.get("ct_missing") as LineEdit).text = "滇军到达时间"
	meeting.call("_submit_judgment")
	var sb: TableSandbox = meeting.get("sandbox") as TableSandbox
	if sb != null:
		sb.add_plan_point(sb.global_position + Vector3(-0.25, 0.2, 0.12))
		sb.add_plan_point(sb.global_position + Vector3(0.22, 0.2, -0.10))
	await get_tree().process_frame
	await _shot(dir + "/v12_14_judgment.png")
	meeting.call("_reveal")
	await get_tree().process_frame
	await _shot(dir + "/v12_15_reveal.png")
	_exit_meeting()
	await get_tree().process_frame
	await _shot(dir + "/v12_16_unlocked_global.png")
	_select_node("N6_sandu", true)
	await get_tree().process_frame
	await _shot(dir + "/v12_17_node_sandu.png")
	get_tree().quit(0)

var _demo := false
var _demo_frame := 0
var _demo_actions: Array = []
var _cursor: Control
var _cursor_pos := Vector2(800, 450)
var _cursor_target := Vector2(800, 450)

func _setup_hdemo() -> void:
	await get_tree().process_frame
	_demo = true
	_cursor = Control.new()
	_cursor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.draw.connect(func() -> void:
		_cursor.draw_circle(_cursor_pos, 8.0, Color(0.96, 0.80, 0.34, 0.95))
		_cursor.draw_arc(_cursor_pos, 13.0, 0, TAU, 24, Color(1, 0.92, 0.72, 0.8), 2.0))
	ui.add_child(_cursor)
	_demo_actions = [
		{"frame": 40, "pos": func() -> Vector2: return _center(node_buttons["N4_gouba"] as Control),
			"act": func() -> void: _select_node("N4_gouba", true)},
		{"frame": 150, "pos": func() -> Vector2: return _panel_screen("PanelSpeaker"),
			"act": func() -> void: meeting.call("set_beat", 3, true)},
		{"frame": 230, "pos": func() -> Vector2: return _panel_screen("PanelSpeaker"),
			"act": func() -> void: meeting.call("_on_sandbox_location", "dagu_xinchang")},
		{"frame": 320, "pos": func() -> Vector2: return _panel_screen("PanelEvidence"),
			"act": func() -> void: meeting.call("_show_evidence", "GX-04")},
		{"frame": 410, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void:
				meeting.call("set_beat", 4, true)
				meeting.set("pending_stance", "oppose")
				(meeting.get("ct_reason") as LineEdit).text = "反对进攻：滇军可能先到新场，主力十二日才能集中（GX-07）。"
				(meeting.get("ct_missing") as LineEdit).text = "滇军到达时间"},
		{"frame": 470, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void:
				var sb: TableSandbox = meeting.get("sandbox") as TableSandbox
				if sb != null:
					sb.add_plan_point(sb.global_position + Vector3(-0.25, 0.2, 0.12))
					sb.add_plan_point(sb.global_position + Vector3(0.22, 0.2, -0.10))},
		{"frame": 500, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: meeting.call("_submit_judgment")},
		{"frame": 580, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: meeting.call("_reveal")},
		{"frame": 670, "pos": func() -> Vector2: return Vector2(120, 860),
			"act": func() -> void: _exit_meeting()},
		{"frame": 760, "pos": func() -> Vector2: return _center(node_buttons["N6_sandu"] as Control),
			"act": func() -> void: _select_node("N6_sandu", true)},
		{"frame": 850, "pos": func() -> Vector2: return Vector2(200, 800),
			"act": func() -> void: _export_record()},
	]
	_cursor_target = _center(node_buttons["N4_gouba"] as Control)

func _panel_screen(pname: String) -> Vector2:
	if meeting == null:
		return Vector2(800, 450)
	var p := meeting.get_node_or_null(pname) as Node3D
	if p == null:
		return Vector2(800, 450)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(800, 450)
	return cam.unproject_position(p.global_position)

func _center(c: Control) -> Vector2:
	if c == null:
		return Vector2(800, 450)
	var r := c.get_global_rect()
	return r.position + r.size * 0.5

func _process(_delta: float) -> void:
	if not _demo:
		return
	_demo_frame += 1
	var next_pos := _cursor_target
	for a in _demo_actions:
		var act := a as Dictionary
		if int(act.get("frame", 0)) > _demo_frame:
			var pf: Callable = act.get("pos", Callable())
			if pf.is_valid():
				next_pos = pf.call()
			break
	_cursor_target = next_pos
	_cursor_pos = _cursor_pos.lerp(_cursor_target, 0.12)
	if _cursor != null:
		_cursor.queue_redraw()
	for a2 in _demo_actions:
		if int((a2 as Dictionary).get("frame", -1)) == _demo_frame:
			var af: Callable = a2.get("act", Callable())
			if af.is_valid():
				af.call()
	if _demo_frame == 920:
		get_tree().quit(0)

# ---------------------------------------------------------------- 端到端自检

func _run_e2e() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["world_loaded"] = wm != null and wm.get("locations_data") != null
	checks["nodes_7"] = nodes.size() == 7
	checks["gate_locked"] = _locked(_node("N5_lubanchang")) and not _locked(_node("N4_gouba"))
	# 进入苟坝会议
	_select_node("N4_gouba", true)
	await get_tree().process_frame
	await get_tree().process_frame
	checks["meeting_entered"] = meeting_active and meeting != null and meeting.visible
	# 会议内：Beat 4 + 打鼓新场聚焦 + 判断
	meeting.call("set_beat", 3, true)
	await get_tree().process_frame
	var spn = meeting.get("sp_name")
	checks["beat4"] = spn != null and (spn as Label).text == "毛泽东"
	meeting.call("_on_sandbox_location", "dagu_xinchang")
	await get_tree().process_frame
	var sb: TableSandbox = meeting.get("sandbox") as TableSandbox
	checks["sandbox_focus"] = sb != null and sb.current_lid == "dagu_xinchang"
	meeting.call("set_beat", 4, true)
	meeting.set("pending_stance", "oppose")
	var reason: LineEdit = meeting.get("ct_reason") as LineEdit
	if reason != null:
		reason.text = "反对进攻：滇军可能先到新场，主力十二日才能集中（GX-07）。"
	var missing: LineEdit = meeting.get("ct_missing") as LineEdit
	if missing != null:
		missing.text = "滇军到达时间"
	meeting.call("_submit_judgment")
	await get_tree().process_frame
	checks["judgment_to_hub"] = judgment_done
	meeting.call("_reveal")
	await get_tree().process_frame
	checks["reveal"] = revealed and not _locked(_node("N5_lubanchang"))
	# 返回全局
	_exit_meeting()
	await get_tree().process_frame
	checks["back_global"] = (not meeting_active) and wm.visible and float(wm.get("time_sort")) >= 15.9
	# 选择三渡节点
	_select_node("N6_sandu", true)
	await get_tree().process_frame
	checks["node_sandu"] = active_node == "N6_sandu" and info_title.text.find("三渡") >= 0
	# 导出
	_export_record()
	checks["export"] = status_label.text.find("学习记录已导出") >= 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[HUBTEST] ", checks)
	print("HUBTEST_%s" % res)
	LearningRecord.log_event("v12_e2e", {"result": res, "checks": checks})
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)