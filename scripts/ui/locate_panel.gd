class_name LocatePanel
extends Control
## LocatePanel —— 任务B：史料与地形（定位渡河区域并说明依据）
##
## 学生先在三维地形上点击渡口标记完成定位，然后在本面板确认渡口、
## 勾选所依据的史料编号并提交。判定依据 = 该渡口在来源表中的登记编号
## （places.json 的 source_ids，运行时读取，不硬编码）。
## 所有点位为示意位置、待核准；错误类型（未定位/未引用/引用错误）记入学习记录。

signal submitted(place_id: String, chosen: Array, correct: bool)
signal closed()

var _tb: Dictionary = {}
var _place: Node = null          # 由 main 注入：TerrainViewer（读取 highlight_id）
var _chosen: Dictionary = {}     # source id -> true
var _src_buttons: Dictionary = {}  # source id -> Button
var _place_label: Label
var _feedback: Label
var _fb_cite: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	_tb = HistoryData.teaching_flow.get("task_b", {})
	var parts := UITheme.overlay(0.58)
	add_child(parts[0])
	var panel: PanelContainer = parts[1]
	panel.custom_minimum_size = Vector2(1000, 720)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 10)
	scroll.add_child(vb)
	UITheme.fix_scroll_width(scroll, vb)

	vb.add_child(UITheme.title_label(str(_tb.get("task_title", "任务B")), 26))
	vb.add_child(UITheme.body_label(str(_tb.get("goal", "")), 15, UITheme.INK_SOFT, true))
	vb.add_child(UITheme.body_label(str(_tb.get("prompt", "")), 16, UITheme.ACCENT, true))

	_place_label = UITheme.body_label("", 20, UITheme.INK, true)
	vb.add_child(_place_label)

	var rules := UITheme.body_label("⚠ " + str(_tb.get("schematic_note", "")), 14, UITheme.DANGER, true)
	vb.add_child(rules)
	rules = UITheme.body_label("判定规则：" + str(_tb.get("citation_rule", "")), 14, UITheme.INK_SOFT, true)
	vb.add_child(rules)

	vb.add_child(UITheme.title_label("请勾选你选择这个渡口的史料依据（来源登记表 S01–S07）", 17))
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	vb.add_child(list)
	for s in HistoryData.sources.get("sources", []):
		var sid := str(s.get("id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		list.add_child(row)
		var usage := str(s.get("usage", ""))
		var b := UITheme.button("[ ] 引用", func(): _toggle(sid), UITheme.ACCENT)
		b.custom_minimum_size = Vector2(120, 38)
		row.add_child(b)
		_src_buttons[sid] = b
		var info := UITheme.body_label("%s %s（用途：%s）" % [sid, str(s.get("name", "")), usage], 14, UITheme.INK_SOFT, true)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)

	_feedback = UITheme.body_label("", 16, UITheme.INK, true)
	_feedback.visible = false
	vb.add_child(_feedback)
	_fb_cite = UITheme.body_label("", 13, UITheme.INK_SOFT, true)
	_fb_cite.visible = false
	vb.add_child(_fb_cite)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	foot.add_child(UITheme.button("清空勾选", _clear_choices, UITheme.DANGER))
	foot.add_child(UITheme.button("提交定位与依据", _submit))
	foot.add_child(UITheme.button("稍后提交（Esc）", func(): close(), UITheme.DANGER))

## 注入地形查看器引用（main 装配时调用）
func bind_viewer(v: Node) -> void:
	_place = v

func _toggle(sid: String) -> void:
	if _chosen.has(sid):
		_chosen.erase(sid)
	else:
		_chosen[sid] = true
	var b: Button = _src_buttons.get(sid)
	if b != null:
		b.text = "[✓] 引用" if _chosen.has(sid) else "[ ] 引用"

func _clear_choices() -> void:
	_chosen.clear()
	for sid in _src_buttons:
		_src_buttons[sid].text = "[ ] 引用"

func _current_place_id() -> String:
	if _place == null:
		return ""
	return str(_place.get("highlight_id"))

func open(_ignored := "") -> void:
	UITheme.fill_canvaslayer_rect(self)
	var pid := _current_place_id()
	var p: Dictionary = HistoryData.get_place(pid)
	if p.is_empty():
		_place_label.text = "当前渡口：未定位。请先在地形上点击渡口标记（或按 M 展开地图）。"
	else:
		_place_label.text = "当前渡口：%s（示意位置，待核准）" % str(p.get("name", pid))
	_feedback.visible = false
	_fb_cite.visible = false
	visible = true

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()

## 提交（UI 按钮与自动化测试共用）
func _submit() -> void:
	var pid := _current_place_id()
	var p: Dictionary = HistoryData.get_place(pid)
	var chosen := _chosen.keys()
	chosen.sort()
	if p.is_empty():
		LearningRecord.log_event("locate_submit", {"error_type": "no_place", "chosen": chosen})
		_set_feedback(false, "✗ 尚未定位渡口。请先在三维地形上点击一个渡口标记，再回来提交。", [])
		return
	if chosen.is_empty():
		LearningRecord.log_event("locate_submit", {"place": pid, "error_type": "no_source", "chosen": []})
		_set_feedback(false, "✗ 没有勾选任何史料依据。空间判断必须能落到来源编号。", [])
		return
	var expected: Array = p.get("source_ids", [])
	var wrong: Array = []
	for sid in chosen:
		if not expected.has(sid):
			wrong.append(sid)
	var correct := wrong.is_empty()
	LearningRecord.log_event("locate_submit", {
		"place": pid, "place_name": str(p.get("name", pid)), "chosen": chosen,
		"wrong_citations": wrong, "correct": correct,
		"error_type": "" if correct else "wrong_citation",
		"schematic": true})
	if correct:
		LearningRecord.set_task_progress("locate", 1, 1, true)
		LearningRecord.log_event("task_completed", {"task": "task_b"})
		_set_feedback(true,
			"✓ 对应成立：%s 是你勾选史料所记载的渡河区域之一。记住：地形上的点位是示意位置，这一表述的边界来自来源登记本身。" % str(p.get("name", pid)),
			expected)
		submitted.emit(pid, chosen, true)
	else:
		LearningRecord.set_task_progress("locate", 1, 0, false)
		_set_feedback(false,
			"✗ 引用错误：编号 %s 并未登记为 %s 的记载来源。可更正后重新提交（错误类型已记录）。" % ["、".join(map_str(wrong)), str(p.get("name", pid))],
			expected)
		submitted.emit(pid, chosen, false)

func map_str(arr: Array) -> Array:
	var out: Array = []
	for a in arr:
		out.append(str(a))
	return out

func _set_feedback(ok: bool, text: String, expected: Array) -> void:
	_feedback.visible = true
	_feedback.text = text
	_feedback.add_theme_color_override("font_color", UITheme.OK if ok else UITheme.DANGER)
	if ok:
		_fb_cite.visible = true
		_fb_cite.text = HistoryData.sources_citation(expected)
	else:
		_fb_cite.visible = false
