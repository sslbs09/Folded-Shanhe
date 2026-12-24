extends CanvasLayer
## CoursePanel —— 《折叠的山河》课程主线面板（学生端）
##
## 7 个历史阶段：每阶段含背景、当时可知/尚未知、沙盘观察点、可查阅史料、
## 阶段问题（书面回答，至少 8 字）与“历史后来”（回答后揭示）。
##
## 进度不另存文件：全部写入 LearningRecord 事件（course_stage_*），
## 因此“继续上次”与“重新开始”都只作用于学习记录本身，不会出现两套进度。

signal closed()
signal stage_selected(stage_id: String)
signal map_requested(stage_id: String, map_mode: String)
signal meeting_requested(stage_id: String)
signal reveal_changed(stage_id: String)

const MIN_ANSWER := 8
const SHORT := {
	"N1_zunyi": "遵义会议", "N2_tucheng": "土城/一渡", "N3_zhaxi": "扎西/二渡",
	"N4_gouba": "苟坝会议", "N5_lubanchang": "鲁班场", "N6_sandu": "三渡赤水",
	"N7_sidu": "四渡/复盘",
}

var nodes: Array = []
var current_id := ""
var answered: Dictionary = {}      # stage_id -> text
var revealed: Dictionary = {}      # stage_id -> true
var visited: Dictionary = {}       # stage_id -> true

var _root: Control
var _stage_box: VBoxContainer
var _progress_label: Label
var _title_label: Label
var _meta_label: Label
var _body: RichTextLabel
var _scroll: ScrollContainer
var _answer: TextEdit
var _answer_box: VBoxContainer
var _submit_btn: Button
var _reveal_btn: Button
var _prev_btn: Button
var _next_btn: Button
var _map_btn: Button
var _terrain_btn: Button
var _meeting_btn: Button
var _export_btn: Button
var _open_dir_btn: Button
var _status: Label
var _question_label: Label
var _suppress_select := false
var _hint: Label


func _ready() -> void:
	layer = 30
	_build()
	visible = false


# ---------------------------------------------------------------- 数据

func setup(list: Array) -> void:
	nodes = list
	_refresh_progress()
	if current_id == "" and not nodes.is_empty():
		current_id = str((nodes[0] as Dictionary).get("id", ""))


func _refresh_progress() -> void:
	answered.clear()
	revealed.clear()
	visited.clear()
	for e in LearningRecord.get_events():
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		var sid := str(p.get("stage", ""))
		if t == "gouba_judgment":
			answered["N4_gouba"] = str(p.get("text", ""))
			visited["N4_gouba"] = true
			continue
		if t == "gouba_reveal":
			revealed["N4_gouba"] = true
			continue
		if sid == "":
			continue
		match t:
			"course_stage_answered":
				answered[sid] = str(p.get("text", ""))
			"course_stage_revealed":
				revealed[sid] = true
			"course_stage_visited":
				visited[sid] = true


func stage(id: String) -> Dictionary:
	for n in nodes:
		if str((n as Dictionary).get("id", "")) == id:
			return n as Dictionary
	return {}


func completed_count() -> int:
	var n := 0
	for node in nodes:
		var sid := str((node as Dictionary).get("id", ""))
		if answered.has(sid):
			n += 1
	return n


func is_revealed(id: String) -> bool:
	return revealed.has(id)


func is_answered(id: String) -> bool:
	return answered.has(id)


func mark_meeting_judgment(text: String) -> void:
	# 会议内提交的判断，直接计入 N4 的阶段回答并同步落入 LearningRecord（防止仅改界面未入导出）
	answered["N4_gouba"] = text
	visited["N4_gouba"] = true
	if LearningRecord.stage_answer("N4_gouba").is_empty():
		LearningRecord.log_event("gouba_judgment", {
			"text": text, "chars": text.length(), "refs_cited": _cites(text),
			"stance": "recorded", "beat": "B5", "source": "course_panel_sync"})
	LearningRecord.log_stage_step("N4_gouba", "answer")
	if visible:
		_rebuild_stage_list()
		_select(current_id)


func mark_meeting_reveal() -> void:
	revealed["N4_gouba"] = true
	if not LearningRecord.stage_revealed("N4_gouba"):
		LearningRecord.log_event("gouba_reveal", {"beat": "B9", "source": "course_panel_sync"})
	LearningRecord.log_stage_step("N4_gouba", "reveal")
	if visible:
		_rebuild_stage_list()
		_select(current_id)


func set_current(sid: String) -> void:
	if stage(sid).is_empty() or sid == current_id:
		return
	_suppress_select = true
	_select(sid)
	_suppress_select = false

func unlocked(node: Dictionary) -> bool:
	if str(node.get("status", "")) != "gated":
		return true
	return revealed.has("N4_gouba")


# ---------------------------------------------------------------- UI

func _build() -> void:
	_root = Control.new()
	_root.name = "CourseRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	UITheme.fill_canvaslayer_rect(_root)

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.025, 0.62)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var paper := PanelContainer.new()
	paper.custom_minimum_size = Vector2(1320, 710)
	paper.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	center.add_child(paper)
	UITheme.apply_frame(paper)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	paper.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	margin.add_child(row)

	# 左栏：课程阶段
	var left := PanelContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = Color(0.88, 0.85, 0.77)
	lsb.border_color = Color(0.45, 0.38, 0.28)
	lsb.set_border_width_all(1)
	lsb.set_corner_radius_all(4)
	lsb.set_content_margin_all(12)
	left.add_theme_stylebox_override("panel", lsb)
	row.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var lt := UITheme.title_label("七讲目录" if Edition.is_maoxuan() else "课程主线", 24, UITheme.INK)
	lv.add_child(lt)
	_progress_label = UITheme.body_label("", 14, UITheme.INK_SOFT)
	lv.add_child(_progress_label)
	var sep := HSeparator.new()
	lv.add_child(sep)
	_stage_box = VBoxContainer.new()
	_stage_box.add_theme_constant_override("separation", 4)
	lv.add_child(_stage_box)
	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(grow)
	_hint = UITheme.body_label("Tab 打开 / 关闭七讲目录\nEsc 关闭" if Edition.is_maoxuan() else "Tab 打开 / 关闭课程\nEsc 关闭", 13, UITheme.INK_SOFT, true)
	lv.add_child(_hint)

	# 右栏
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	row.add_child(right)

	_title_label = UITheme.title_label("", 26, UITheme.INK)
	right.add_child(_title_label)
	_meta_label = UITheme.body_label("", 14, UITheme.INK_SOFT, true)
	right.add_child(_meta_label)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(_scroll)
	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.scroll_active = false
	_body.custom_minimum_size = Vector2(800, 0)
	_body.add_theme_font_size_override("normal_font_size", 15)
	_body.add_theme_font_size_override("bold_font_size", 16)
	_body.add_theme_color_override("default_color", UITheme.INK)
	_body.add_theme_color_override("normal_font_color", UITheme.INK)
	if Fonts.get_font() != null:
		_body.add_theme_font_override("normal_font", Fonts.get_font())
		_body.add_theme_font_override("bold_font", Fonts.get_serif(700) if Fonts.get_serif(700) != null else Fonts.get_font())
	_body.add_theme_constant_override("line_separation", 5)
	_scroll.add_child(_body)
	UITheme.fix_scroll_width(_scroll, _body, 30.0)

	# 回答区
	_question_label = UITheme.body_label("", 16, UITheme.INK, true)
	right.add_child(_question_label)
	_answer_box = VBoxContainer.new()
	_answer_box.add_theme_constant_override("separation", 5)
	right.add_child(_answer_box)
	_answer = TextEdit.new()
	_answer.custom_minimum_size = Vector2(0, 66)
	_answer.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_answer.add_theme_font_size_override("font_size", 16)
	_answer.placeholder_text = "写下你的解释（至少 8 字），并尽量引用史料编号（S / GX）……"
	if Fonts.get_font() != null:
		_answer.add_theme_font_override("font", Fonts.get_font())
	_answer_box.add_child(_answer)

	var ansrow := HBoxContainer.new()
	ansrow.add_theme_constant_override("separation", 8)
	_answer_box.add_child(ansrow)
	_submit_btn = UITheme.button("提交本阶段回答", _on_submit, UITheme.ACCENT)
	_submit_btn.custom_minimum_size = Vector2(176, 38)
	ansrow.add_child(_submit_btn)
	_reveal_btn = UITheme.button("揭示历史后来", _on_reveal, UITheme.OK)
	_reveal_btn.custom_minimum_size = Vector2(168, 38)
	ansrow.add_child(_reveal_btn)
	_status = UITheme.body_label("", 14, UITheme.INK_SOFT, true)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ansrow.add_child(_status)

	# 底部动作
	var act := HBoxContainer.new()
	act.add_theme_constant_override("separation", 8)
	right.add_child(act)
	_prev_btn = UITheme.button("← 上一阶段", _on_prev, UITheme.INK_SOFT)
	_prev_btn.custom_minimum_size = Vector2(120, 36)
	act.add_child(_prev_btn)
	_next_btn = UITheme.button("下一阶段 →", _on_next, UITheme.INK_SOFT)
	_next_btn.custom_minimum_size = Vector2(120, 36)
	act.add_child(_next_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act.add_child(spacer)
	_map_btn = UITheme.button("在桌 A 看地图", func() -> void: _request_map("paper_2d"), UITheme.ACCENT)
	_map_btn.custom_minimum_size = Vector2(136, 36)
	act.add_child(_map_btn)
	_terrain_btn = UITheme.button("展开桌 B 山河", func() -> void: _request_map("terrain_3d"), UITheme.ACCENT)
	_terrain_btn.custom_minimum_size = Vector2(148, 36)
	act.add_child(_terrain_btn)
	_meeting_btn = UITheme.button("进入苟坝会议", func() -> void: _request_meeting(), Color(0.55, 0.30, 0.20))
	_meeting_btn.custom_minimum_size = Vector2(136, 36)
	act.add_child(_meeting_btn)
	_export_btn = UITheme.button("导出学习记录", _on_export, UITheme.ACCENT)
	_export_btn.custom_minimum_size = Vector2(146, 36)
	act.add_child(_export_btn)
	_open_dir_btn = UITheme.button("打开目录", _on_open_record_dir, UITheme.INK_SOFT)
	_open_dir_btn.custom_minimum_size = Vector2(88, 36)
	_open_dir_btn.visible = false
	act.add_child(_open_dir_btn)
	var close_btn := UITheme.button("关闭", close, UITheme.INK_SOFT)
	close_btn.custom_minimum_size = Vector2(76, 36)
	act.add_child(close_btn)


func open() -> void:
	_refresh_progress()
	if current_id == "" and not nodes.is_empty():
		current_id = str((nodes[0] as Dictionary).get("id", ""))
	_rebuild_stage_list()
	_select(current_id)
	visible = true
	_root.visible = true
	_status.text = ""
	_answer.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	_root.visible = false
	closed.emit()


func _rebuild_stage_list() -> void:
	for c in _stage_box.get_children():
		c.queue_free()
	var total := nodes.size()
	_progress_label.text = ("已完成 %d / %d 讲" if Edition.is_maoxuan() else "已完成 %d / %d 个阶段") % [completed_count(), total]
	for node in nodes:
		var n := node as Dictionary
		var sid := str(n.get("id", ""))
		var mark := "○"
		var col := UITheme.INK_SOFT
		if answered.has(sid):
			mark = "✓"
			col = UITheme.OK
		if sid == current_id:
			mark = "●" if not answered.has(sid) else "✓"
			col = UITheme.ACCENT
		if not unlocked(n):
			mark = "锁"
			col = Color(0.55, 0.50, 0.42)
		var is_locked := not unlocked(n)
		var b := Button.new()
		var lec := GeoData.lecture(sid) if Edition.is_maoxuan() else {}
		if not lec.is_empty():
			b.text = "  %s  第%d讲 · %s" % [mark, int(lec.get("order", n.get("order", 0))), str(lec.get("short", SHORT.get(sid, n.get("title", ""))))]
		else:
			b.text = "  %s  %d  %s" % [mark, int(n.get("order", 0)),
				str(SHORT.get(sid, n.get("title", "")))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 42)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.add_theme_font_size_override("font_size", 15)
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_hover_color", UITheme.ACCENT)
		b.add_theme_color_override("font_disabled_color", Color(0.52, 0.48, 0.40))
		var bgb := Color(0.91, 0.88, 0.79)
		var bdr := Color(0.52, 0.46, 0.35)
		if sid == current_id:
			bgb = Color(0.96, 0.89, 0.72)
			bdr = UITheme.ACCENT
		if is_locked:
			bgb = Color(0.85, 0.82, 0.75)
			bdr = Color(0.64, 0.60, 0.52)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bgb
		sb.border_color = bdr
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(3)
		sb.set_content_margin_all(6)
		sb.content_margin_left = 10
		b.add_theme_stylebox_override("normal", sb)
		var sbh := sb.duplicate() as StyleBoxFlat
		sbh.bg_color = bgb.lightened(0.4)
		sbh.border_color = UITheme.ACCENT
		b.add_theme_stylebox_override("hover", sbh)
		var sbd := sb.duplicate() as StyleBoxFlat
		sbd.bg_color = Color(0.84, 0.81, 0.74)
		b.add_theme_stylebox_override("disabled", sbd)
		if Fonts.get_font() != null:
			b.add_theme_font_override("font", Fonts.get_font())
		b.disabled = is_locked
		b.pressed.connect(func() -> void: _select(sid))
		_stage_box.add_child(b)
	_update_export_highlight()


func _update_export_highlight() -> void:
	if _export_btn == null or nodes.is_empty():
		return
	var done_all := 0
	for n in nodes:
		var sid := str((n as Dictionary).get("id", ""))
		if answered.has(sid) and revealed.has(sid):
			done_all += 1
	if done_all >= nodes.size():
		_export_btn.text = "✓ 导出学习记录（%d/%d）" % [done_all, nodes.size()]
		_export_btn.add_theme_color_override("font_color", UITheme.OK)
	else:
		_export_btn.text = "导出学习记录"
		_export_btn.add_theme_color_override("font_color", UITheme.ACCENT)


func _select(sid: String) -> void:
	if sid == "":
		return
	var node := stage(sid)
	if node.is_empty():
		return
	if not unlocked(node):
		_status.text = "该阶段在完成苟坝判断并揭示历史后来后解锁。"
		return
	current_id = sid
	visited[sid] = true
	LearningRecord.log_event("course_stage_visited", {"stage": sid})
	var lec := GeoData.lecture(sid) if Edition.is_maoxuan() else {}
	if not lec.is_empty():
		_title_label.text = str(lec.get("title", "%d. %s" % [int(node.get("order", 0)), str(node.get("title", ""))]))
		var work := str(lec.get("work", ""))
		_meta_label.text = "今日读本：%s ｜ %s ｜ 地点：%s" % [
			work if work != "" else str(node.get("title", "")),
			str(node.get("date_label", "")), _place_name(str(node.get("location_id", "")))]
		var tq := str(lec.get("think_question", ""))
		var ann: Dictionary = lec.get("annotation", {}) as Dictionary
		var ap := str(ann.get("prompt", ""))
		_question_label.text = "读思题：" + (tq if tq != "" else ap)
	else:
		_title_label.text = "%d. %s" % [int(node.get("order", 0)), str(node.get("title", ""))]
		_meta_label.text = "%s ｜ 地点：%s ｜ %s" % [
			str(node.get("date_label", "")), _place_name(str(node.get("location_id", ""))),
			_sandbox_note(node)]
		_question_label.text = "本阶段问题：" + str(node.get("answer_prompt", node.get("question", "")))
	_body.text = _body_text(node)
	_answer.text = str(answered.get(sid, ""))
	var is_answered := answered.has(sid)
	var is_revealed := revealed.has(sid)
	_reveal_btn.disabled = not is_answered or is_revealed
	_reveal_btn.text = "已揭示" if is_revealed else "揭示历史后来"
	_meeting_btn.visible = str(node.get("mode", "")) == "meeting"
	_map_btn.disabled = false
	_terrain_btn.disabled = false
	_set_nav()
	_rebuild_stage_list()
	if not _suppress_select:
		stage_selected.emit(sid)


func _set_nav() -> void:
	var idx := _index_of(current_id)
	_prev_btn.disabled = idx <= 0
	_next_btn.disabled = idx < 0 or idx >= nodes.size() - 1 \
		or not unlocked(nodes[idx + 1] as Dictionary)


func _index_of(sid: String) -> int:
	for i in nodes.size():
		if str((nodes[i] as Dictionary).get("id", "")) == sid:
			return i
	return -1


func _body_text(n: Dictionary) -> String:
	var sid := str(n.get("id", ""))
	var lec := GeoData.lecture(sid) if Edition.is_maoxuan() else {}
	if not lec.is_empty():
		var m := ""
		var work := str(lec.get("work", ""))
		var wnote := str(lec.get("work_note", ""))
		var wdate := str(lec.get("work_date", ""))
		m += "[b]今日读本[/b]\n%s%s\n" % [work, ("（%s）" % wdate) if wdate != "" else ""]
		if wnote != "":
			m += "[color=#6b6152]%s[/color]\n" % wnote
		var exs: Array = lec.get("excerpts", [])
		if not exs.is_empty():
			m += "\n[b]原文节选[/b]\n"
			for raw in exs:
				var ex := raw as Dictionary
				m += "“%s”\n[color=#6b6152]—— %s[/color]\n" % [str(ex.get("text", "")), str(ex.get("source", ""))]
		var ann: Dictionary = lec.get("annotation", {}) as Dictionary
		if str(ann.get("prompt", "")) != "":
			m += "\n[b]学生批注任务[/b]\n%s\n" % str(ann.get("prompt", ""))
		m += "\n[b]讲读要点[/b]\n"
		if revealed.has(sid):
			for pt in lec.get("points", []):
				m += "· " + str(pt) + "\n"
		else:
			m += "[color=#6b6152]请先提交本讲批注/回答，再揭示讲读要点与历史后来。[/color]\n"
		m += "\n[b]对应战例史实[/b]\n"
		for p in n.get("background", []):
			m += str(p) + "\n"
		m += "\n[b]可查阅史料[/b]\n"
		for q in n.get("source_quotes", []):
			var d := q as Dictionary
			m += "[%s] “%s”\n" % [str(d.get("ref", "")), str(d.get("text", ""))]
		m += "\n[b]历史后来[/b]\n"
		if revealed.has(sid):
			for x in n.get("later", []):
				m += "· " + str(x) + "\n"
			for q in n.get("later_quotes", []):
				var dq := q as Dictionary
				m += "[%s] “%s”\n" % [str(dq.get("ref", "")), str(dq.get("text", ""))]
		else:
			m += "[color=#6b6152]完成本讲作答后可揭示历史后来。[/color]\n"
		return m
	var out := ""
	out += "[b]背景[/b]\n"
	for p in n.get("background", []):
		out += str(p) + "\n"
	out += "\n[b]当时可知[/b]\n"
	for x in n.get("known", []):
		out += "· " + str(x) + "\n"
	out += "\n[b]尚未知[/b]\n"
	for x in n.get("unknown", []):
		out += "· " + str(x) + "\n"
	out += "\n[b]在沙盘上观察[/b]\n"
	for x in n.get("observe", []):
		out += "· " + str(x) + "\n"
	out += "\n[b]可查阅史料[/b]\n"
	for q in n.get("source_quotes", []):
		var d := q as Dictionary
		out += "[%s] “%s”\n" % [str(d.get("ref", "")), str(d.get("text", ""))]
	var refs: Array = n.get("refs", [])
	if not refs.is_empty():
		out += "[color=#6b6152]来源编号：%s[/color]\n" % "、".join(refs)
	out += "\n[b]本阶段问题[/b]\n%s\n" % str(n.get("answer_prompt", n.get("question", "")))
	out += "\n[b]历史后来[/b]\n"
	if revealed.has(str(n.get("id", ""))):
		for x in n.get("later", []):
			out += "· " + str(x) + "\n"
		# 与任务卡一致：历史后来同时给出后来的史料原句，不只是概括
		for q in n.get("later_quotes", []):
			var dq := q as Dictionary
			out += "[%s] “%s”\n" % [str(dq.get("ref", "")), str(dq.get("text", ""))]
	else:
		out += "[color=#6b6152]先写下你的回答，再看这一阶段的历史后来。[/color]\n"
	out += "\n[color=#6b6152]%s[/color]" % str(n.get("note", ""))
	return out


func _place_name(lid: String) -> String:
	var loc := GeoData.location(lid)
	if not loc.is_empty():
		return str(loc.get("historical_name", loc.get("name", lid)))
	return lid


func _sandbox_note(node: Dictionary) -> String:
	# 给学生看的是地图态势的日期，不是沙盘内部的时间参数
	if int(node.get("order", 0)) <= 3:
		return "地图只显示地形、河流和地点"
	return "沙盘态势日期：%s" % GeoData.time_key(float(node.get("sandbox_time", 8.0)))


# ---------------------------------------------------------------- 动作

func _on_submit() -> void:
	var text := _answer.text.strip_edges()
	if text.length() < MIN_ANSWER:
		_status.text = "请至少写 %d 字，说明你的依据。" % MIN_ANSWER
		_status.add_theme_color_override("font_color", UITheme.DANGER)
		return
	var refs := _cites(text)
	answered[current_id] = text
	LearningRecord.log_event("course_stage_answered", {
		"stage": current_id, "text": text, "chars": text.length(), "refs_cited": refs})
	_status.text = "已记录本阶段回答（%d 字%s）。现在可以揭示历史后来。" % [
		text.length(), ("，引用 " + "、".join(refs)) if not refs.is_empty() else ""]
	_status.add_theme_color_override("font_color", UITheme.OK)
	_select(current_id)


func _on_reveal() -> void:
	if not answered.has(current_id):
		_status.text = "请先提交本阶段回答，再揭示历史后来。"
		return
	revealed[current_id] = true
	LearningRecord.log_event("course_stage_revealed", {"stage": current_id})
	reveal_changed.emit(current_id)
	_status.text = "已揭示本阶段后续史实；下一阶段入口已打开。"
	_status.add_theme_color_override("font_color", UITheme.OK)
	_select(current_id)
	_check_course_complete()
	_scroll_to_reveal()


func _scroll_to_reveal() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll != null and _body != null:
		_scroll.scroll_vertical = int(_body.get_content_height())

func _check_course_complete() -> void:
	var done := 0
	for n in nodes:
		var sid := str((n as Dictionary).get("id", ""))
		if answered.has(sid) and revealed.has(sid):
			done += 1
	if done == nodes.size():
		LearningRecord.log_event("course_completed", {"stages": nodes.size()})
		_status.text = "全部 %d 个阶段已完成！请点下方「✓ 导出学习记录」保存本次记录。" % nodes.size()
		_status.add_theme_color_override("font_color", UITheme.OK)
	_update_export_highlight()


func _cites(text: String) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("(S\\d{2}|GX-\\d{2}|H-\\d{2})")
	for m in re.search_all(text):
		var s := m.get_string()
		if not out.has(s):
			out.append(s)
	return out


func _on_prev() -> void:
	var i := _index_of(current_id)
	if i > 0:
		_select(str((nodes[i - 1] as Dictionary).get("id", "")))


func _on_next() -> void:
	var i := _index_of(current_id)
	if i >= 0 and i < nodes.size() - 1:
		var nxt := nodes[i + 1] as Dictionary
		if unlocked(nxt):
			_select(str(nxt.get("id", "")))
		else:
			_status.text = "下一阶段尚未解锁：请先完成苟坝判断并揭示历史后来。"


func _on_export() -> void:
	var path := LearningRecord.export_learning_result()
	if path == "":
		_status.text = "导出失败：请检查磁盘写入权限。"
		_status.add_theme_color_override("font_color", UITheme.DANGER)
		return
	_status.text = "学习记录已导出：%s" % path
	_status.add_theme_color_override("font_color", UITheme.OK)
	if _open_dir_btn != null:
		_open_dir_btn.visible = true


func _on_open_record_dir() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var dir_path := ProjectSettings.globalize_path(LearningRecord.get_record_dir())
	OS.shell_open(dir_path)

func _request_map(mode: String) -> void:
	map_requested.emit(current_id, mode)


func _request_meeting() -> void:
	meeting_requested.emit(current_id)


# ---------------------------------------------------------------- 输入

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif k == KEY_TAB and not _answer.has_focus():
			close()
			get_viewport().set_input_as_handled()