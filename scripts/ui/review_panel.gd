class_name ReviewPanel
extends Control
## ReviewPanel —— 历史复盘：部署 vs 执行
##
## 用3月21～22日实际渡河记录核查先前阅读的部署，明示部署与执行的不同。
## 学生区分“行动部署（计划）”与“实际渡河记录（执行）”，不扮演历史指挥员。
## 内容来自 HistoryData.review_task（可独立替换审查）。

signal answered(item_id: String, correct: bool)
signal completed(correct_count: int, total: int)
signal closed()

var _answers: Dictionary = {}
var _conclusion_shown := false
var _main_vb: VBoxContainer
var _question_box: VBoxContainer
var _conclusion_box: VBoxContainer
var _finish_btn: Button
var _progress: Label
var _feedbacks: Dictionary = {}   # item_id -> Label（反馈标签）

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	var parts := UITheme.overlay(0.60)
	add_child(parts[0])
	var panel: PanelContainer = parts[1]
	panel.custom_minimum_size = Vector2(1020, 700)
	_main_vb = VBoxContainer.new()
	_main_vb.add_theme_constant_override("separation", 12)
	panel.add_child(_main_vb)
	_build_content()

func _build_content() -> void:
	var rt: Dictionary = HistoryData.review_task
	var title := UITheme.title_label(str(rt.get("task_title", "历史复盘")), 28)
	_main_vb.add_child(title)
	var goal := UITheme.body_label(str(rt.get("task_goal", "")), 15, UITheme.INK_SOFT, true)
	_main_vb.add_child(goal)
	_progress = UITheme.body_label("", 16, UITheme.ACCENT)
	_main_vb.add_child(_progress)

	# 部署 | 执行 双栏对照
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_vb.add_child(cols)
	cols.add_child(_side_panel(rt.get("plan_side", {}), "行动部署（计划）", UITheme.ACCENT))
	cols.add_child(_side_panel(rt.get("execution_side", {}), "实际渡河记录（执行）", Color(0.20, 0.45, 0.42)))

	# 判别题
	_question_box = VBoxContainer.new()
	_question_box.add_theme_constant_override("separation", 10)
	_main_vb.add_child(_question_box)
	var q: Dictionary = rt.get("question", {})
	var qp := UITheme.body_label(str(q.get("prompt", "")), 17, UITheme.INK, true)
	_question_box.add_child(qp)
	for st in q.get("statements", []):
		_question_box.add_child(_question_row(st, q.get("options", [])))

	# 结论屏（答完后显示）
	_conclusion_box = VBoxContainer.new()
	_conclusion_box.add_theme_constant_override("separation", 8)
	_main_vb.add_child(_conclusion_box)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	_main_vb.add_child(foot)
	var quit := UITheme.button("稍后复盘（Esc）", func(): close(), UITheme.DANGER)
	foot.add_child(quit)
	_finish_btn = UITheme.button("查看结论与完成", func(): _show_conclusion())
	_finish_btn.visible = false
	foot.add_child(_finish_btn)

func _side_panel(side: Dictionary, caption: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.PAPER_DARK
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.set_content_margin_all(12)
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	p.add_child(vb)
	var cap := UITheme.title_label(caption, 20, accent)
	vb.add_child(cap)
	var date := UITheme.body_label(str(side.get("date_label", "")), 16, UITheme.INK_SOFT)
	vb.add_child(date)
	for b in side.get("bullets", []):
		var l := UITheme.body_label("· " + str(b), 15, UITheme.INK, true)
		vb.add_child(l)
	var cite := UITheme.body_label(HistoryData.sources_citation(side.get("source_ids", [])), 12, UITheme.INK_SOFT)
	cite.custom_minimum_size = Vector2(0, 30)
	vb.add_child(cite)
	return p

func _question_row(st: Dictionary, options: Array) -> Control:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var text := UITheme.body_label("【%s】%s" % [str(st.get("id", "")), str(st.get("text", ""))], 18, UITheme.INK, true)
	vb.add_child(text)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	vb.add_child(hb)
	var item_id := str(st.get("id", ""))
	for op in options:
		var oid := str(op.get("id", ""))
		var b := UITheme.button(str(op.get("label", oid)),
			func(): _answer(item_id, oid),
			UITheme.ACCENT if oid == "plan" else Color(0.20, 0.45, 0.42))
		hb.add_child(b)
	var fb := UITheme.body_label("", 14)
	fb.visible = false
	vb.add_child(fb)
	_feedbacks[item_id] = fb
	return vb

## 作答（UI 按钮与自动化测试共用）
func _answer(item_id: String, chosen: String) -> void:
	var q: Dictionary = HistoryData.review_task.get("question", {})
	var expected := ""
	for st in q.get("statements", []):
		if str(st.get("id", "")) == item_id:
			expected = str(st.get("expected", ""))
			break
	var correct := chosen == expected
	if _answers.has(item_id):
		return   # 已作答，防重复
	_answers[item_id] = correct
	var fb: Label = _feedbacks.get(item_id)
	if fb != null:
		fb.visible = true
	if correct:
		fb.text = "✓ 正确。"
		fb.add_theme_color_override("font_color", UITheme.OK)
	else:
		fb.text = "✗ 再核对一下屏幕两侧的对照。"
		fb.add_theme_color_override("font_color", UITheme.DANGER)
	LearningRecord.log_event("review_answer", {"item": item_id, "chosen": chosen, "correct": correct})
	answered.emit(item_id, correct)
	# 全部作答后允许查看结论
	var n: int = q.get("statements", []).size()
	if _answers.size() >= n:
		var correct_n := 0
		for k in _answers:
			if _answers[k]:
				correct_n += 1
		_progress.text = "作答完成：正确 %d / %d。请查看结论。" % [correct_n, n]
		_finish_btn.visible = true

func _show_conclusion() -> void:
	_conclusion_shown = true
	var rt: Dictionary = HistoryData.review_task
	var cs: Dictionary = rt.get("conclusion_screen", {})
	for c in _conclusion_box.get_children():
		c.queue_free()
	var t := UITheme.title_label("◆ " + str(cs.get("title", "结论")), 24, UITheme.DANGER)
	_conclusion_box.add_child(t)
	for p in cs.get("points", []):
		var l := UITheme.body_label("· " + str(p), 16, UITheme.INK, true)
		_conclusion_box.add_child(l)
	var cite := UITheme.body_label(HistoryData.sources_citation(cs.get("source_ids", [])), 13, UITheme.INK_SOFT)
	_conclusion_box.add_child(cite)
	var q: Dictionary = rt.get("question", {})
	var n: int = q.get("statements", []).size()
	var correct_n := 0
	for k in _answers:
		if _answers[k]:
			correct_n += 1
	LearningRecord.set_task_progress("review", n, correct_n, true)
	LearningRecord.log_event("review_completed", {"correct": correct_n, "total": n})
	LearningRecord.log_event("task_completed", {"task": "review"})
	completed.emit(correct_n, n)
	_finish_btn.text = "完成 ✓"
	_finish_btn.disabled = true

func open() -> void:
	UITheme.fill_canvaslayer_rect(self)
	_answers.clear()
	for k in _feedbacks:
		_feedbacks[k].visible = false
	visible = true

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()

func was_completed() -> bool:
	return _conclusion_shown
