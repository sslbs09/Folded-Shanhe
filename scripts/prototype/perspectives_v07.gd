extends Control
## perspectives_v07.gd —— V07 闭环场景：有限视野·多视角历史推演（审定候选数据）
##
## 基于 V06 原型扩展：5 事件×4 视角、审定状态显示、复盘作答接入 LearningRecord、
## 导出扩展（perspective_walkthrough 独立字段，不修改 V05 成果定义）。
## 数据：res://data/prototype/perspectives_v07.json（schema 0.2-candidate，待教师/史实审定）。
## 运行：Godot --path <工程> res://scenes/prototype/perspectives_v07.tscn

const DATA_PATH := "res://data/prototype/perspectives_v07.json"

const GRADE_COLOR := {
	"primary_published": Color(0.30, 0.55, 0.30),
	"primary_unverified": Color(0.62, 0.20, 0.14),
	"party_history": Color(0.20, 0.45, 0.50),
	"memorial": Color(0.55, 0.38, 0.20),
	"memoir": Color(0.45, 0.30, 0.55),
	"scholarship": Color(0.40, 0.42, 0.45),
	"teaching_fabrication": Color(0.72, 0.42, 0.10),
}
const GRADE_NAME := {
	"primary_published": "原始档案·公开出版文本",
	"primary_unverified": "原始档案·全文未取得",
	"party_history": "后世权威党史编纂",
	"memorial": "纪念馆研究",
	"memoir": "亲历回忆（回忆性质）",
	"scholarship": "学术研究（方法论）",
	"teaching_fabrication": "教学拟制（非史料）",
}

var data: Dictionary = {}
var audit_problems: Array = []
var cur_event := "E2"
var cur_view := "commander"
var _visited_events := {}
var _visited_views := {}
var _viewed_refs := {}
var _reflections := {}          # qid -> {text, chars, refs}
var _logged_session := false

var _ev_btns: Dictionary = {}
var _view_btns: Dictionary = {}
var _info_box: VBoxContainer
var _compare_box: VBoxContainer
var _q_box: VBoxContainer
var _audit_label: Label
var _title: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		add_child(UITheme.body_label("缺少数据文件 " + DATA_PATH, 20, UITheme.DANGER))
		return
	data = JSON.parse_string(f.get_as_text())
	audit_problems = HistoryData.audit_perspectives_data(data)
	_build()
	_set_event(cur_event)
	_set_view(cur_view)

# ---------------------------------------------------------------- 构建

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.07, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 18
	root.offset_right = -18
	root.offset_top = 12
	root.offset_bottom = -12
	root.add_theme_constant_override("separation", 10)
	add_child(root)

	_title = UITheme.body_label("", 24, Color(0.95, 0.90, 0.72))
	root.add_child(_title)
	_audit_label = UITheme.body_label("", 13, Color(0.72, 0.55, 0.40), true)
	root.add_child(_audit_label)
	root.add_child(UITheme.body_label(
		"V07 闭环场景 · 数据为审定候选（0.2-candidate）｜ 学生角色：当代历史资料研究者 ｜ 只呈现“能看到/知道什么”，不虚构内心活动与对话",
		13, Color(0.75, 0.65, 0.45), true))

	var tl := HBoxContainer.new()
	tl.add_theme_constant_override("separation", 8)
	root.add_child(tl)
	for ev in data.get("events", []):
		var eid := str(ev.get("id", ""))
		var b := UITheme.button("", func(): _set_event(eid), UITheme.ACCENT)
		b.text = eid + " " + _short(str(ev.get("title", "")), 14)
		b.custom_minimum_size = Vector2(215, 42)
		tl.add_child(b)
		_ev_btns[eid] = b

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	root.add_child(cols)

	var lp := _panel(Color(0.10, 0.10, 0.11))
	cols.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lp.add_child(lv)
	lv.add_child(UITheme.body_label("视角（信息条件）", 18, Color(0.90, 0.86, 0.74)))
	for p in data.get("perspectives", []):
		var pid := str(p.get("id", ""))
		var b := UITheme.button("", func(): _set_view(pid), UITheme.ACCENT)
		b.text = _short(str(p.get("name", "")), 12)
		b.custom_minimum_size = Vector2(240, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_child(b)
		_view_btns[pid] = b
	lv.add_child(UITheme.body_label(str(_find_view(cur_view).get("note", "")), 13, Color(0.62, 0.62, 0.58), true))

	var mid := _panel(Color(0.12, 0.12, 0.13))
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(sc)
	_info_box = VBoxContainer.new()
	_info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_box.add_theme_constant_override("separation", 8)
	sc.add_child(_info_box)
	UITheme.fix_scroll_width(sc, _info_box)

	var rp := _panel(Color(0.10, 0.11, 0.12))
	rp.custom_minimum_size = Vector2(340, 0)
	cols.add_child(rp)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rp.add_child(rv)
	rv.add_child(UITheme.body_label("此刻另外三方能看到什么", 16, Color(0.90, 0.86, 0.74)))
	_compare_box = VBoxContainer.new()
	_compare_box.add_theme_constant_override("separation", 6)
	rv.add_child(_compare_box)
	rv.add_child(UITheme.body_label("复盘（作答接入学习记录；不得猜测历史人物心理）", 16, Color(0.90, 0.86, 0.74)))
	_q_box = VBoxContainer.new()
	_q_box.add_theme_constant_override("separation", 8)
	rv.add_child(_q_box)
	var qsc := ScrollContainer.new()
	qsc.custom_minimum_size = Vector2(0, 260)
	qsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(qsc)
	var qwrap := VBoxContainer.new()
	qwrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qwrap.add_theme_constant_override("separation", 6)
	qsc.add_child(qwrap)
	for q in data.get("reflection_questions", []):
		var qid := str(q.get("id", ""))
		qwrap.add_child(UITheme.body_label(str(q.get("text", "")), 13, Color(0.85, 0.82, 0.72), true))
		var edit := TextEdit.new()
		edit.name = "edit_" + qid
		edit.custom_minimum_size = Vector2(0, 56)
		edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		edit.placeholder_text = "作答时引用编号（S/T/U/H/D-…）……"
		edit.add_theme_font_size_override("font_size", 14)
		qwrap.add_child(edit)
		var hb := HBoxContainer.new()
		hb.alignment = BoxContainer.ALIGNMENT_END
		qwrap.add_child(hb)
		var st := UITheme.body_label("", 12, UITheme.OK)
		st.name = "st_" + qid
		hb.add_child(st)
		var btn := UITheme.button("提交此题", func(): _submit_reflection(qid, edit, st), UITheme.ACCENT)
		hb.add_child(btn)

	root.add_child(UITheme.body_label(
		"资料分级：" + _grade_legend() + " ｜ 按 O 导出学习结果（含多视角走查独立字段）",
		12, Color(0.60, 0.58, 0.52), true))

func _panel(bg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.32, 0.30, 0.24)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	return p

func _grade_legend() -> String:
	var parts := []
	for g in GRADE_NAME:
		parts.append(GRADE_NAME[g])
	return " ｜ ".join(parts)

# ---------------------------------------------------------------- 数据查询

func _find_view(pid: String) -> Dictionary:
	for p in data.get("perspectives", []):
		if str(p.get("id", "")) == pid:
			return p
	return {}

func _find_event(eid: String) -> Dictionary:
	for e in data.get("events", []):
		if str(e.get("id", "")) == eid:
			return e
	return {}

# ---------------------------------------------------------------- 交互

func _set_event(eid: String) -> void:
	cur_event = eid
	_visited_events[eid] = true
	_log_walk()
	_refresh()

func _set_view(pid: String) -> void:
	cur_view = pid
	_visited_views[pid] = true
	_log_walk()
	_refresh()

## 记录当前条目的引用编号为“查看过的史料”
func _log_walk() -> void:
	var ev := _find_event(cur_event)
	for it in ev.get("info", {}).get(cur_view, []):
		for sid in str(it.get("ref", "")).split("/", false):
			var token := sid.strip_edges()
			if token != "":
				_viewed_refs[token] = true
	if not _logged_session:
		_logged_session = true
		LearningRecord.log_event("perspective_session_started", {"data": DATA_PATH})

func _log_walk_event() -> void:
	LearningRecord.log_event("perspective_event_viewed", {"event": cur_event, "view": cur_view})
	LearningRecord.log_event("perspective_view_switched", {"view": cur_view, "event": cur_event})
	var refs := _viewed_refs.keys()
	LearningRecord.log_event("perspective_source_viewed", {"refs": refs})

# ---------------------------------------------------------------- 复盘

## 公共提交 API（UI 按钮与自动化测试共用）
func submit_reflection(qid: String, text: String) -> Dictionary:
	if _reflections.has(qid):
		return {"ok": false, "reason": "already_submitted"}
	var t := text.strip_edges()
	if t.length() < 10:
		return {"ok": false, "reason": "too_short"}
	var refs_cited := []
	var re := RegEx.new()
	re.compile("(?:S0[1-7]|H-0[1-6]|U-0[1-9]|T-0[2-9]|D-0[1-9]|E[1-5])")
	for m in re.search_all(t):
		if not refs_cited.has(m.get_string()):
			refs_cited.append(m.get_string())
	_reflections[qid] = {"text": t, "chars": t.length(), "refs": refs_cited}
	LearningRecord.log_event("perspective_reflection", {
		"question": qid, "text": t, "chars": t.length(),
		"refs_cited": refs_cited, "judged": false,
		"note": "仅记录原文与引用标记；不作对错判定，不猜测历史人物心理"})
	return {"ok": true, "chars": t.length(), "refs": refs_cited}

func _submit_reflection(qid: String, edit: TextEdit, st: Label) -> void:
	var r := submit_reflection(qid, edit.text)
	if not r.get("ok", false):
		st.text = "✗ %s" % str(r.get("reason", ""))
		st.add_theme_color_override("font_color", UITheme.DANGER)
		return
	edit.editable = false
	st.text = "✓ 已记录（%d 字；引用 %s）" % [int(r.get("chars", 0)), "、".join(r.get("refs", []))]
	_mark_board_dirty()

func _mark_board_dirty() -> void:
	pass   # 结果展板由 main 场景维护；独立运行时无需刷新

# ---------------------------------------------------------------- 刷新

func _refresh() -> void:
	var ev := _find_event(cur_event)
	var vp := _find_view(cur_view)
	_title.text = "有限视野：多视角历史推演（V07 闭环） ｜ %s ｜ %s" % [
		str(ev.get("date_label", "")), str(vp.get("name", ""))]
	if audit_problems.is_empty():
		_audit_label.text = "数据审计：0 问题（引用链/分级/泄漏/缺失检查全部通过）"
		_audit_label.add_theme_color_override("font_color", Color(0.55, 0.70, 0.45))
	else:
		_audit_label.text = "数据审计：%d 个问题——%s" % [audit_problems.size(), "；".join(audit_problems.slice(0, 3))]
		_audit_label.add_theme_color_override("font_color", UITheme.DANGER)

	for id in _ev_btns:
		_ev_btns[id].modulate = Color(1, 1, 1) if id == cur_event else Color(0.55, 0.55, 0.55)
	for id in _view_btns:
		_view_btns[id].modulate = Color(1, 1, 1) if id == cur_view else Color(0.55, 0.55, 0.55)

	for c in _info_box.get_children():
		c.queue_free()
	_info_box.add_child(UITheme.body_label(
		"%s ｜ %s" % [str(ev.get("date_label", "")), str(ev.get("title", ""))],
		20, Color(0.95, 0.90, 0.72), true))
	var info: Array = ev.get("info", {}).get(cur_view, [])
	if info.is_empty():
		_info_box.add_child(UITheme.body_label(
			"（此视角在此事件下的条目待补充——资料缺失状态也是答案的一部分，系统不作填充）",
			15, Color(0.70, 0.55, 0.40), true))
	for it in info:
		_info_box.add_child(_info_row(it))
		for sid in str(it.get("ref", "")).split("/", false):
			var token := sid.strip_edges()
			if token != "":
				_viewed_refs[token] = true
	_info_box.add_child(UITheme.body_label("基线引用：" + _refs_of(ev.get("baseline_refs", [])),
		12, Color(0.55, 0.60, 0.55), true))
	_log_walk_event()

	for c in _compare_box.get_children():
		c.queue_free()
	for other in data.get("perspectives", []):
		var oid := str(other.get("id", ""))
		if oid == cur_view:
			continue
		var items: Array = ev.get("info", {}).get(oid, [])
		var names := []
		for it in items:
			names.append(_short(str(it.get("text", "")), 24))
		var line := "%s：%s" % [_short(str(other.get("name", "")), 14),
			"；".join(names) if names.size() > 0 else "（条目待补充）"]
		_compare_box.add_child(UITheme.body_label("· " + line, 13, Color(0.72, 0.72, 0.68), true))
	_compare_box.add_child(UITheme.body_label("比较的是“信息条件”，不是对错；请切换视角查看完整条目。",
		12, Color(0.55, 0.55, 0.50), true))

	for c in _q_box.get_children():
		c.queue_free()
	for q in data.get("reflection_questions", []):
		_q_box.add_child(UITheme.body_label("· " + str(q.get("text", "")), 13, Color(0.80, 0.76, 0.66), true))

func _short(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"

func _refs_of(refs: Array) -> String:
	var out := []
	for r in refs:
		out.append(str(r))
	return "、".join(out) if out.size() > 0 else "—"

func _info_row(it: Dictionary) -> Control:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	var grade := str(it.get("grade", "teaching_fabrication"))
	var head := HBoxContainer.new()
	vb.add_child(head)
	head.add_child(UITheme.body_label("[" + GRADE_NAME.get(grade, grade) + "]", 13,
		GRADE_COLOR.get(grade, Color.WHITE)))
	head.add_child(UITheme.body_label(str(it.get("ref", "")), 13, Color(0.60, 0.65, 0.60)))
	vb.add_child(UITheme.body_label(str(it.get("text", "")), 16, Color(0.92, 0.90, 0.86), true))
	vb.add_child(UITheme.body_label("确定性：" + str(it.get("certainty", "")), 12,
		Color(0.58, 0.58, 0.54), true))
	vb.add_child(UITheme.body_label("审定状态：" + str(it.get("review_status", "")), 12,
		Color(0.50, 0.55, 0.60), true))
	return vb

func get_state() -> Dictionary:
	return {
		"cur_event": cur_event, "cur_view": cur_view,
		"visited_events": _visited_events.keys(),
		"visited_views": _visited_views.keys(),
		"viewed_refs": _viewed_refs.keys(),
		"reflections": _reflections,
		"audit_problems": audit_problems,
	}
