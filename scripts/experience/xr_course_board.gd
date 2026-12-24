extends Node3D
## XRCourseBoard —— XR 世界空间课程板（SubViewport + 四边形）
##
## 头显内可见、可用手柄射线点击；内容与桌面课程面板同一份 timeline_nodes.json。
## 边界（如实标注）：
##   · 板内提供阅读、阶段切换、桌 A/桌 B 与会议入口；
##   · 书面回答仍建议在桌面端完成；头显内文字输入依赖物理键盘，虚拟键盘未实机验证。

signal map_requested(stage_id: String, map_mode: String)
signal meeting_requested(stage_id: String)
signal closed()

var panel: SpatialPanel
var nodes: Array = []
var current_id := ""
var answered: Dictionary = {}
var revealed: Dictionary = {}

var _vp: SubViewport
var _title: Label
var _meta: Label
var _progress: Label
var _body_box: VBoxContainer
var _scroll: ScrollContainer
var _status: Label
var _prev: Button
var _next: Button
var _mapa: Button
var _mapb: Button
var _meet: Button


func setup(list: Array) -> void:
	nodes = list
	panel = SpatialPanel.new()
	panel.name = "CourseBoardPanel"
	add_child(panel)
	_vp = panel.setup("CourseBoard", Vector2(1.42, 0.90), Vector2i(1100, 700))
	_build()
	visible = false


func _build() -> void:
	var root := Control.new()
	_vp.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	root.add_child(bg)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	bg.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	margin.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_title = UITheme.title_label("课程主线", 25, UITheme.INK)
	head.add_child(_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_progress = UITheme.body_label("", 14, UITheme.INK_SOFT)
	head.add_child(_progress)
	_meta = UITheme.body_label("", 13, UITheme.INK_SOFT)
	v.add_child(_meta)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_FILL
	_scroll.custom_minimum_size = Vector2(0, 430)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_scroll)
	_body_box = VBoxContainer.new()
	_body_box.custom_minimum_size = Vector2(1020, 0)
	_body_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_box.add_theme_constant_override("separation", 4)
	_scroll.add_child(_body_box)

	_status = UITheme.body_label("", 13, UITheme.ACCENT, true)
	v.add_child(_status)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	_prev = UITheme.button("← 上一阶段", _on_prev, UITheme.INK_SOFT)
	_prev.custom_minimum_size = Vector2(118, 40)
	row.add_child(_prev)
	_next = UITheme.button("下一阶段 →", _on_next, UITheme.INK_SOFT)
	_next.custom_minimum_size = Vector2(118, 40)
	row.add_child(_next)
	_mapa = UITheme.button("桌 A 看地图", func() -> void: map_requested.emit(current_id, "paper_2d"), UITheme.ACCENT)
	_mapa.custom_minimum_size = Vector2(126, 40)
	row.add_child(_mapa)
	_mapb = UITheme.button("展开桌 B 山河", func() -> void: map_requested.emit(current_id, "terrain_3d"), UITheme.ACCENT)
	_mapb.custom_minimum_size = Vector2(146, 40)
	row.add_child(_mapb)
	_meet = UITheme.button("进入苟坝会议", func() -> void: meeting_requested.emit(current_id), Color(0.55, 0.30, 0.20))
	_meet.custom_minimum_size = Vector2(136, 40)
	row.add_child(_meet)
	var close_btn := UITheme.button("收起", close, UITheme.INK_SOFT)
	close_btn.custom_minimum_size = Vector2(84, 40)
	row.add_child(close_btn)


func open() -> void:
	_refresh()
	if current_id == "" and not nodes.is_empty():
		current_id = str((nodes[0] as Dictionary).get("id", ""))
	_render()
	visible = true


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func set_current(sid: String) -> void:
	if _node(sid).is_empty():
		return
	current_id = sid
	if visible:
		_render()


func _node(sid: String) -> Dictionary:
	for n in nodes:
		if str((n as Dictionary).get("id", "")) == sid:
			return n as Dictionary
	return {}


func _refresh() -> void:
	answered.clear()
	revealed.clear()
	for e in LearningRecord.get_events():
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		if t == "gouba_judgment":
			answered["N4_gouba"] = str(p.get("text", ""))
		elif t == "gouba_reveal":
			revealed["N4_gouba"] = true
		elif t == "course_stage_answered":
			answered[str(p.get("stage", ""))] = str(p.get("text", ""))
		elif t == "course_stage_revealed":
			revealed[str(p.get("stage", ""))] = true


func _index() -> int:
	for i in nodes.size():
		if str((nodes[i] as Dictionary).get("id", "")) == current_id:
			return i
	return -1


func _unlocked(n: Dictionary) -> bool:
	if str(n.get("status", "")) != "gated":
		return true
	return revealed.has("N4_gouba")


func _render() -> void:
	var n := _node(current_id)
	if n.is_empty():
		return
	var lec := GeoData.lecture(current_id) if Edition.is_maoxuan() else {}
	if not lec.is_empty():
		_title.text = "第%d讲 · %s（%s）" % [int(lec.get("order", n.get("order", 0))), str(lec.get("short", "")), str(n.get("title", ""))]
	else:
		_title.text = "%d. %s" % [int(n.get("order", 0)), str(n.get("title", ""))]
	var done := 0
	for x in nodes:
		if answered.has(str((x as Dictionary).get("id", ""))):
			done += 1
	_progress.text = "已完成 %d / %d" % [done, nodes.size()]
	if not lec.is_empty():
		_meta.text = "今日读本：%s ｜ %s ｜ %s" % [str(lec.get("work", "")), str(n.get("date_label", "")), _place(str(n.get("location_id", "")))]
	else:
		_meta.text = "%s ｜ %s ｜ %s" % [str(n.get("date_label", "")),
			_place(str(n.get("location_id", ""))), str(n.get("next_hint", ""))]
	for c in _body_box.get_children():
		c.queue_free()
	if not lec.is_empty():
		_add_head("今日读本与原文节选")
		if str(lec.get("work_note", "")) != "":
			_add(str(lec.get("work_note", "")), UITheme.INK_SOFT)
		for raw in lec.get("excerpts", []):
			var ex := raw as Dictionary
			_add("“%s” —— %s" % [str(ex.get("text", "")), str(ex.get("source", ""))])
		_add_head("读思题与批注任务")
		_add(str(lec.get("think_question", "")), UITheme.ACCENT)
		var ann: Dictionary = lec.get("annotation", {}) as Dictionary
		if str(ann.get("prompt", "")) != "":
			_add("批注任务：" + str(ann.get("prompt", "")))
		_add_head("讲读要点与历史后来")
		if revealed.has(current_id):
			for pt in lec.get("points", []):
				_add("· " + str(pt))
			for x in n.get("later", []):
				_add("· " + str(x))
		else:
			_add("（先提交本讲批注/回答，再揭示讲读要点与历史后来）", UITheme.INK_SOFT)
		_add_head("对应史料")
		for q in n.get("source_quotes", []):
			_add("[%s] “%s”" % [str((q as Dictionary).get("ref", "")), str((q as Dictionary).get("text", ""))])
	else:
		_add_head("背景")
		for p in n.get("background", []):
			_add(str(p))
		_add_head("本阶段问题")
		_add(str(n.get("answer_prompt", n.get("question", ""))), UITheme.ACCENT)
		_add_head("当时可知")
		for x in n.get("known", []):
			_add("· " + str(x))
		_add_head("可查阅史料")
		for q in n.get("source_quotes", []):
			_add("[%s] “%s”" % [str((q as Dictionary).get("ref", "")), str((q as Dictionary).get("text", ""))])
		_add_head("历史后来")
		if revealed.has(current_id):
			for x in n.get("later", []):
				_add("· " + str(x))
			for q in n.get("later_quotes", []):
				_add("[%s] “%s”" % [str((q as Dictionary).get("ref", "")), str((q as Dictionary).get("text", ""))])
		else:
			_add("（先在「完整课程」里提交回答，回到这里再看）", UITheme.INK_SOFT)
	var idx := _index()
	_prev.disabled = idx <= 0
	_next.disabled = idx < 0 or idx >= nodes.size() - 1 or not _unlocked(nodes[idx + 1] as Dictionary)
	_meet.visible = str(n.get("mode", "")) == "meeting"
	_status.text = "准星对准按钮后左键 / 空格点击；书面回答请到「完整课程」里完成。"


func _add_head(text: String) -> void:
	var l := UITheme.body_label(text, 20, UITheme.ACCENT)
	l.custom_minimum_size = Vector2(1010, 0)
	_body_box.add_child(l)


func _add(text: String, color := UITheme.INK) -> void:
	var l := UITheme.body_label(text, 19, color, true)
	l.custom_minimum_size = Vector2(1010, 0)
	_body_box.add_child(l)


func _place(lid: String) -> String:
	var loc := GeoData.location(lid)
	if not loc.is_empty():
		return str(loc.get("historical_name", loc.get("name", lid)))
	return lid


func _on_prev() -> void:
	var i := _index()
	if i > 0:
		set_current(str((nodes[i - 1] as Dictionary).get("id", "")))


func _on_next() -> void:
	var i := _index()
	if i >= 0 and i < nodes.size() - 1:
		var nxt := nodes[i + 1] as Dictionary
		if _unlocked(nxt):
			set_current(str(nxt.get("id", "")))
		else:
			_status.text = "下一阶段尚未解锁：先在「完整课程」里完成苟坝判断并揭示历史后来。"


## 手柄射线：命中板面则按下
func try_press(from: Vector3, dir: Vector3) -> bool:
	if not visible or panel == null:
		return false
	var h := panel.ray_hit(from, dir)
	if h.is_empty():
		return false
	panel.press_at(h["point"] as Vector3)
	return true


func try_hover(from: Vector3, dir: Vector3) -> bool:
	if not visible or panel == null:
		return false
	var h := panel.ray_hit(from, dir)
	if h.is_empty():
		return false
	panel.hover_at(h["point"] as Vector3)
	return true