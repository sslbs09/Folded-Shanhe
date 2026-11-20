class_name EssayPanel
extends Control
## EssayPanel —— 任务C：理论联系（开放学习题）
##
## 只记录学生书面回答原文与引用标记（S×/H-×编号），
## 不使用大模型自动判定思想认同程度；回答供教师审阅与课堂研讨。
## 题目与说明文字来自 HistoryData.teaching_flow.task_c（可独立替换审查）。

signal submitted(question_id: String, chars: int, cites: bool)
signal closed()

var _edit: TextEdit
var _feedback: Label
var _submit_btn: Button
var _qid := ""
var _tc: Dictionary = {}
var _cite_re := RegEx.new()

func _ready() -> void:
	_cite_re.compile("S0[1-7]|H-0[1-6]")
	_tc = HistoryData.teaching_flow.get("task_c", {})
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	var parts := UITheme.overlay(0.58)
	add_child(parts[0])
	var panel: PanelContainer = parts[1]
	panel.custom_minimum_size = Vector2(1000, 660)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	vb.add_child(UITheme.title_label(str(_tc.get("task_title", "任务C")), 26))
	var policy := UITheme.body_label("记录规则：" + str(_tc.get("policy", "")), 15, UITheme.DANGER, true)
	vb.add_child(policy)

	var qs: Array = _tc.get("questions", [])
	if qs.size() > 0:
		var q0: Dictionary = qs[0]
		_qid = str(q0.get("id", "Q-C1"))
		vb.add_child(UITheme.body_label("【%s】%s" % [_qid, str(q0.get("text", ""))], 18, UITheme.INK, true))
		vb.add_child(UITheme.body_label(str(q0.get("hint", "")), 14, UITheme.INK_SOFT, true))

	_edit = TextEdit.new()
	_edit.custom_minimum_size = Vector2(760, 180)
	_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_edit.placeholder_text = "在这里写下你的解释（建议引用材料编号，例如 S02、H-03）……"
	_edit.add_theme_font_size_override("font_size", 17)
	vb.add_child(_edit)

	_feedback = UITheme.body_label("", 16, UITheme.INK, true)
	_feedback.visible = false
	vb.add_child(_feedback)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	foot.add_child(UITheme.button("稍后作答（Esc）", func(): close(), UITheme.DANGER))
	_submit_btn = UITheme.button("提交回答", _submit)
	foot.add_child(_submit_btn)

func open() -> void:
	UITheme.fill_canvaslayer_rect(self)
	var es := LearningRecord.get_task_progress("essay")
	if es.get("completed", false):
		var last: Dictionary = LearningRecord.find_last("essay_submitted")
		_edit.text = str(last.get("payload", {}).get("text", ""))
		_edit.editable = false
		_submit_btn.disabled = true
		_feedback.visible = true
		_feedback.text = "✓ 本次会话已提交（原文已写入学习记录）。修改回答需重新开始会话。"
		_feedback.add_theme_color_override("font_color", UITheme.OK)
	else:
		_edit.editable = true
		_submit_btn.disabled = false
		_feedback.visible = false
	visible = true
	_edit.grab_focus()

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()

## 提交（UI 按钮与自动化测试共用）
func _submit() -> void:
	var text := _edit.text.strip_edges()
	if text.length() < 8:
		_feedback.visible = true
		_feedback.text = "回答太短，请写出完整的解释（结论 + 依据材料编号）。"
		_feedback.add_theme_color_override("font_color", UITheme.DANGER)
		return
	var cites := _cite_re.search(text) != null
	LearningRecord.log_event("essay_submitted", {
		"question": _qid, "text": text, "chars": text.length(),
		"cites": cites, "judged": false,
		"note": "仅记录原文与引用标记；不采用大模型自动判定思想认同程度"})
	LearningRecord.set_task_progress("essay", 1, 1, true)
	LearningRecord.log_event("task_completed", {"task": "task_c"})
	_feedback.visible = true
	_feedback.text = "✓ 已记录（%d 字；%s）。系统不评价观点本身，回答原文将随学习结果导出供教师审阅。" % [
		text.length(), "含材料编号引用" if cites else "未检测到 S/H 编号引用（仅作参考，由教师判断）"]
	_feedback.add_theme_color_override("font_color", UITheme.OK)
	_edit.editable = false
	_submit_btn.disabled = true
	submitted.emit(_qid, text.length(), cites)
