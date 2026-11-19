class_name EvidencePanel
extends Control
## EvidencePanel —— 证据分类任务
##
## 将材料标注为四类之一：历史文献直接记载 / 后世权威党史编纂 / 地图示意 / 教学假设。
## 每次作答后立即给出判定依据与来源编号；结果写入 LearningRecord。
## 全部条目来自 HistoryData.evidence_items（可独立替换审查）。

signal answered(item_id: String, correct: bool)
signal all_done(correct_count: int, total: int)
signal closed()

var _index := 0
var _correct := 0
var _answered_set: Dictionary = {}
var _progress: Label
var _statement: Label
var _feedback: Label
var _fb_cite: Label
var _buttons_box: VBoxContainer
var _next_btn: Button
var _cur_item: Dictionary = {}

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	var parts := UITheme.overlay(0.55)
	add_child(parts[0])
	var panel: PanelContainer = parts[1]
	panel.custom_minimum_size = Vector2(920, 640)
	_build_content(panel)

func _build_content(panel: PanelContainer) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	var t := UITheme.title_label("证据分类任务", 28)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	_progress = UITheme.body_label("", 18, UITheme.ACCENT)
	head.add_child(_progress)

	var hint := UITheme.body_label("阅读下面的材料，标注它属于哪一类。注意：同一个事件，部署与执行是不同的记录。", 15, UITheme.INK_SOFT, true)
	vb.add_child(hint)

	var stmt_panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UITheme.PAPER_DARK
	sb.border_color = UITheme.PANEL_BORDER
	sb.set_border_width_all(1)
	sb.set_content_margin_all(14)
	stmt_panel.add_theme_stylebox_override("panel", sb)
	vb.add_child(stmt_panel)
	_statement = UITheme.body_label("", 21, UITheme.INK, true)
	stmt_panel.add_child(_statement)

	_buttons_box = VBoxContainer.new()
	_buttons_box.add_theme_constant_override("separation", 8)
	vb.add_child(_buttons_box)

	_feedback = UITheme.body_label("", 17, UITheme.INK, true)
	_feedback.visible = false
	vb.add_child(_feedback)
	_fb_cite = UITheme.body_label("", 14, UITheme.INK_SOFT, true)
	_fb_cite.visible = false
	vb.add_child(_fb_cite)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	var quit := UITheme.button("稍后再答（Esc）", func(): close(), UITheme.DANGER)
	foot.add_child(quit)
	_next_btn = UITheme.button("下一题 →", func(): _advance())
	_next_btn.visible = false
	foot.add_child(_next_btn)

func open() -> void:
	UITheme.fill_canvaslayer_rect(self)
	_index = 0
	_correct = 0
	_answered_set.clear()
	visible = true
	_show_current()

func is_open() -> bool:
	return visible

func _show_current() -> void:
	var items := HistoryData.evidence_items
	if _index >= items.size():
		return
	_cur_item = items[_index]
	_progress.text = "第 %d / %d 条 ｜ 已答对 %d" % [_index + 1, items.size(), _correct]
	_statement.text = "【材料】" + str(_cur_item.get("text", ""))
	_feedback.visible = false
	_fb_cite.visible = false
	_next_btn.visible = false
	for c in _buttons_box.get_children():
		c.queue_free()
	for cat in HistoryData.evidence_categories:
		var cid := str(cat.get("id", ""))
		var label := str(cat.get("label", cid))
		var hb := HBoxContainer.new()
		_buttons_box.add_child(hb)
		var color := Color(str(cat.get("color", "#888888")))
		var b := UITheme.button("◈ " + label, func(): _answer(cid), color)
		b.custom_minimum_size = Vector2(260, 44)
		hb.add_child(b)
		var h := UITheme.body_label(str(cat.get("hint", "")), 14, UITheme.INK_SOFT)
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hb.add_child(h)

func _answer(chosen: String) -> void:
	var expected := str(_cur_item.get("expected", ""))
	var correct := chosen == expected
	if correct:
		_correct += 1
	_feedback.visible = true
	_fb_cite.visible = true
	if correct:
		_feedback.text = "✓ 判断正确。判定依据：" + str(_cur_item.get("rationale", ""))
		_feedback.add_theme_color_override("font_color", UITheme.OK)
	else:
		var exp_label := expected
		for cat in HistoryData.evidence_categories:
			if str(cat.get("id", "")) == expected:
				exp_label = str(cat.get("label", expected))
		_feedback.text = "✗ 需复核。更合适的分类是【%s】。判定依据：%s" % [exp_label, str(_cur_item.get("rationale", ""))]
		_feedback.add_theme_color_override("font_color", UITheme.DANGER)
	_fb_cite.text = HistoryData.sources_citation(_cur_item.get("source_ids", []))
	for c in _buttons_box.get_children():
		c.visible = false
	_next_btn.text = "下一题 →" if _index < HistoryData.evidence_items.size() - 1 else "完成任务 ✓"
	_next_btn.visible = true
	_answered_set[str(_cur_item.get("id", ""))] = correct
	answered.emit(str(_cur_item.get("id", "")), correct)

func _advance() -> void:
	_index += 1
	if _index >= HistoryData.evidence_items.size():
		var total := HistoryData.evidence_items.size()
		LearningRecord.set_task_progress("evidence", total, _correct, true)
		all_done.emit(_correct, total)
		close()
	else:
		_show_current()

func close() -> void:
	# 未答完时也保存当前进度（部分完成）
	if _answered_set.size() > 0 and _index < HistoryData.evidence_items.size():
		LearningRecord.set_task_progress("evidence", HistoryData.evidence_items.size(),
			_correct, false)
	visible = false
	closed.emit()
