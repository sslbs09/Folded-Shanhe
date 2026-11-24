extends CanvasLayer
## StageTaskPanel —— 研究室里的“阶段任务卡”（K）
##
## 它不是课程目录：只显示当前阶段的短引导、空间步骤、史料依据选择、地点选择与判断理由。
## 完整目录/笔记/进度仍在 Tab 课程面板；本面板是空间探索的落点。
##
## 记录：stage_step(read/unfold/place/answer/reveal)、stage_workspace_answer、
## course_stage_revealed。系统只判断“依据是否与本阶段问题相关、地点是否为目标地点”，
## 不判定观点对错。

signal closed()
signal map_requested(stage_id: String, map_mode: String)
signal meeting_requested(stage_id: String)

const MIN_REASON := 12

var nodes: Array = []
var current_id := ""

var _root: Control
var _title: Label
var _meta: Label
var _question: Label
var _steps_box: VBoxContainer
var _evidence_box: VBoxContainer
var _place: OptionButton
var _reason: TextEdit
var _status: Label
var _submit: Button
var _reveal: Button
var _meet: Button
var _later_box: VBoxContainer
var _scroll: ScrollContainer
var _checks: Array = []          # [{ref, check, label}]
var _reason_row: VBoxContainer
var _place_row: HBoxContainer


func _ready() -> void:
	layer = 28
	_build()
	visible = false


func setup(list: Array) -> void:
	nodes = list


func _node(sid: String) -> Dictionary:
	for n in nodes:
		if str((n as Dictionary).get("id", "")) == sid:
			return n as Dictionary
	return {}


func open(sid: String) -> void:
	var n := _node(sid)
	if n.is_empty():
		return
	current_id = sid
	_render(n)
	visible = true
	_root.visible = true
	LearningRecord.log_stage_step(sid, "read")
	_update_steps(n)
	_update_buttons(n)


func refresh_steps() -> void:
	if not visible:
		return
	var n := _node(current_id)
	if not n.is_empty():
		_update_steps(n)
		_update_buttons(n)


func close() -> void:
	if not visible:
		return
	visible = false
	_root.visible = false
	closed.emit()


# ---------------------------------------------------------------- UI

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	UITheme.fill_canvaslayer_rect(_root)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.025, 0.38)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var paper := PanelContainer.new()
	paper.custom_minimum_size = Vector2(860, 700)
	paper.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	center.add_child(paper)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	paper.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	margin.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_title = UITheme.title_label("阶段任务卡", 25, UITheme.INK)
	head.add_child(_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close_btn := UITheme.button("收起", close, UITheme.INK_SOFT)
	close_btn.custom_minimum_size = Vector2(70, 32)
	head.add_child(close_btn)

	_meta = UITheme.body_label("", 13, UITheme.INK_SOFT, true)
	v.add_child(_meta)
	_question = UITheme.body_label("", 17, UITheme.ACCENT, true)
	_question.custom_minimum_size = Vector2(800, 0)
	v.add_child(_question)

	var body := ScrollContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll = body
	v.add_child(body)
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(800, 0)
	content.add_theme_constant_override("separation", 6)
	body.add_child(content)

	var st := UITheme.body_label("本阶段空间步骤", 16, UITheme.INK)
	content.add_child(st)
	_steps_box = VBoxContainer.new()
	_steps_box.add_theme_constant_override("separation", 3)
	content.add_child(_steps_box)
	var sep := HSeparator.new()
	content.add_child(sep)
	var et := UITheme.body_label("可查阅史料（至少选择一条作为依据）", 16, UITheme.INK)
	content.add_child(et)
	_evidence_box = VBoxContainer.new()
	_evidence_box.add_theme_constant_override("separation", 8)
	content.add_child(_evidence_box)

	_place_row = HBoxContainer.new()
	_place_row.add_theme_constant_override("separation", 10)
	v.add_child(_place_row)
	var pl := UITheme.body_label("你观察的地点：", 15, UITheme.INK)
	_place_row.add_child(pl)
	_place = OptionButton.new()
	_place.custom_minimum_size = Vector2(240, 34)
	_place.add_theme_font_size_override("font_size", 15)
	if Fonts.get_font() != null:
		_place.add_theme_font_override("font", Fonts.get_font())
	_place_row.add_child(_place)
	var ph := UITheme.body_label("（桌 B 上点击地名也会记录）", 12, UITheme.INK_SOFT)
	_place_row.add_child(ph)

	_reason_row = VBoxContainer.new()
	_reason_row.add_theme_constant_override("separation", 4)
	v.add_child(_reason_row)
	_reason_row.add_child(UITheme.body_label("你的判断与理由（至少 12 字，鼓励引用 S/GX/H 编号）", 15, UITheme.INK))
	_reason = TextEdit.new()
	_reason.custom_minimum_size = Vector2(0, 78)
	_reason.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reason.add_theme_font_size_override("font_size", 16)
	_reason.placeholder_text = "例如：我选择反对进攻，因为 GX-07 显示滇军十二号可到新场，主力尚未集中……"
	if Fonts.get_font() != null:
		_reason.add_theme_font_override("font", Fonts.get_font())
	_reason_row.add_child(_reason)

	_later_box = VBoxContainer.new()
	_later_box.add_theme_constant_override("separation", 4)
	content.add_child(_later_box)

	_status = UITheme.body_label("", 14, UITheme.INK_SOFT, true)
	_status.custom_minimum_size = Vector2(800, 0)
	v.add_child(_status)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var mapa := UITheme.button("在桌 A 看地图", func() -> void: map_requested.emit(current_id, "paper_2d"), UITheme.ACCENT)
	mapa.custom_minimum_size = Vector2(126, 36)
	row.add_child(mapa)
	var mapb := UITheme.button("展开桌 B", func() -> void: map_requested.emit(current_id, "terrain_3d"), UITheme.ACCENT)
	mapb.custom_minimum_size = Vector2(112, 36)
	row.add_child(mapb)
	_submit = UITheme.button("提交依据与判断", _on_submit, UITheme.OK)
	_submit.custom_minimum_size = Vector2(146, 36)
	row.add_child(_submit)
	_reveal = UITheme.button("揭示历史后来", _on_reveal, UITheme.ACCENT)
	_reveal.custom_minimum_size = Vector2(130, 36)
	row.add_child(_reveal)
	_meet = UITheme.button("进入苟坝会议", func() -> void: meeting_requested.emit(current_id), Color(0.55, 0.30, 0.20))
	_meet.custom_minimum_size = Vector2(136, 36)
	row.add_child(_meet)


func _render(n: Dictionary) -> void:
	_title.text = "阶段任务卡 · %d. %s" % [int(n.get("order", 0)), str(n.get("title", ""))]
	_meta.text = "%s ｜ 地点：%s ｜ 桌 A 读图 → 桌 B 观察 → 写判断" % [
		str(n.get("date_label", "")), _place_name(str(n.get("location_id", "")))]
	var task: Dictionary = n.get("space_task", {})
	_question.text = str(task.get("prompt", n.get("question", "")))
	_build_evidence(n)
	_build_places(n)
	var ans := LearningRecord.stage_answer(current_id)
	if not ans.is_empty():
		_reason.text = str(ans.get("text", ans.get("reason", "")))
	_build_later(n)
	var is_meeting := bool(task.get("meeting", false))
	_reason_row.visible = not is_meeting
	_submit.visible = not is_meeting
	_meet.visible = is_meeting
	_update_steps(n)
	_update_buttons(n)


func _build_evidence(n: Dictionary) -> void:
	for c in _evidence_box.get_children():
		c.queue_free()
	_checks.clear()
	var ans := LearningRecord.stage_answer(current_id)
	var chosen: Array = ans.get("refs", []) if not ans.is_empty() else []
	for q in n.get("source_quotes", []):
		var d := q as Dictionary
		var ref := str(d.get("ref", ""))
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		var cb := CheckBox.new()
		cb.text = "  [%s] 选择这条作为依据" % ref
		cb.add_theme_font_size_override("font_size", 15)
		cb.add_theme_color_override("font_color", UITheme.INK)
		cb.add_theme_color_override("font_pressed_color", UITheme.INK)
		cb.add_theme_color_override("font_hover_color", UITheme.ACCENT)
		if Fonts.get_font() != null:
			cb.add_theme_font_override("font", Fonts.get_font())
		cb.button_pressed = chosen.has(ref)
		row.add_child(cb)
		var lb := UITheme.body_label("“%s”" % str(d.get("text", "")), 13, UITheme.INK_SOFT, true)
		lb.custom_minimum_size = Vector2(770, 58)
		row.add_child(lb)
		_evidence_box.add_child(row)
		_checks.append({"ref": ref, "check": cb})


func _build_places(n: Dictionary) -> void:
	_place.clear()
	var task: Dictionary = n.get("space_task", {})
	var opts: Array = task.get("place_options", [n.get("location_id", "")])
	var ans := LearningRecord.stage_answer(current_id)
	var chosen := str(ans.get("place", "")) if not ans.is_empty() else str(task.get("target_place", ""))
	for pid in opts:
		var id := str(pid)
		_place.add_item(_place_name(id))
		_place.set_item_metadata(_place.get_item_count() - 1, id)
		if id == chosen:
			_place.select(_place.get_item_count() - 1)


func _build_later(n: Dictionary) -> void:
	for c in _later_box.get_children():
		c.queue_free()
	_later_box.visible = false
	if not LearningRecord.stage_revealed(current_id):
		return
	_later_box.visible = true
	_later_box.add_child(UITheme.body_label("历史后来", 17, UITheme.OK))
	for x in n.get("later", []):
		var lb := UITheme.body_label("· " + str(x), 14, UITheme.INK, true)
		lb.custom_minimum_size = Vector2(770, 0)
		_later_box.add_child(lb)
	for q in n.get("later_quotes", []):
		var d := q as Dictionary
		var lb := UITheme.body_label("[%s] “%s”" % [str(d.get("ref", "")), str(d.get("text", ""))], 13, UITheme.INK_SOFT, true)
		lb.custom_minimum_size = Vector2(770, 0)
		_later_box.add_child(lb)


func _update_steps(n: Dictionary) -> void:
	for c in _steps_box.get_children():
		c.queue_free()
	var task: Dictionary = n.get("space_task", {})
	var is_meeting := bool(task.get("meeting", false))
	var defs := [
		["read", "桌 A：打开阶段任务卡，读本阶段史料"],
		["unfold", "按 M：把桌 A 纸图展开到桌 B"],
		["place", "桌 B：点击 %s 观察地形" % _place_name(str(task.get("target_place", n.get("location_id", ""))))],
		["answer", "进入苟坝会议提交判断" if is_meeting else "在任务卡：选依据、选地点、写理由并提交"],
		["reveal", "揭示历史后来"],
	]
	for pair in defs:
		var step := str(pair[0])
		var done := LearningRecord.stage_step_done(current_id, step)
		if step == "answer":
			var ans := LearningRecord.stage_answer(current_id)
			if not ans.is_empty():
				done = true
		if step == "reveal":
			done = LearningRecord.stage_revealed(current_id)
		var lb := UITheme.body_label("%s %s" % ["✓" if done else "○", str(pair[1])], 14,
			UITheme.OK if done else UITheme.INK_SOFT, true)
		lb.custom_minimum_size = Vector2(790, 0)
		_steps_box.add_child(lb)


func _update_buttons(n: Dictionary) -> void:
	var answered := not LearningRecord.stage_answer(current_id).is_empty()
	var revealed := LearningRecord.stage_revealed(current_id)
	_reveal.disabled = not answered or revealed
	_reveal.text = "已揭示" if revealed else "揭示历史后来"
	_later_box.visible = revealed


# ---------------------------------------------------------------- 动作

func _on_submit() -> void:
	var refs: Array = []
	for c in _checks:
		var d := c as Dictionary
		if bool((d.get("check") as CheckBox).button_pressed):
			refs.append(str(d.get("ref", "")))
	var text := _reason.text.strip_edges()
	if refs.is_empty():
		_set_status("请先选择至少一条史料作为依据。", UITheme.DANGER)
		return
	if text.length() < MIN_REASON:
		_set_status("理由至少 %d 字：说明你为什么这样判断。" % MIN_REASON, UITheme.DANGER)
		return
	var n := _node(current_id)
	var task: Dictionary = n.get("space_task", {})
	var want: Array = task.get("answer_refs", [])
	var refs_ok := false
	for r in refs:
		if want.has(r):
			refs_ok = true
	var place := ""
	if _place.selected >= 0:
		place = str(_place.get_item_metadata(_place.selected))
	var target := str(task.get("target_place", n.get("location_id", "")))
	var place_ok := place == target
	var cites := _cites(text)
	LearningRecord.log_event("stage_workspace_answer", {
		"stage": current_id, "refs": refs, "refs_ok": refs_ok,
		"place": place, "place_ok": place_ok, "text": text, "chars": text.length(),
		"refs_cited": cites,
	})
	LearningRecord.log_event("course_stage_answered", {
		"stage": current_id, "text": text, "chars": text.length(), "refs_cited": cites,
		"source": "stage_task_panel"})
	LearningRecord.log_stage_step(current_id, "answer")
	if place != "":
		LearningRecord.log_stage_step(current_id, "place")
	if refs_ok:
		_set_status("已记录：依据与本阶段问题相关；地点 %s。可以揭示历史后来。" % _place_name(place), UITheme.OK)
	else:
		_set_status("已记录：但你选的史料与本阶段问题不直接相关，建议再看一遍史料；仍可揭示并对照。", UITheme.ACCENT)
	_update_steps(n)
	_update_buttons(n)


func _on_reveal() -> void:
	if LearningRecord.stage_answer(current_id).is_empty():
		_set_status("请先提交依据与判断，再揭示。", UITheme.DANGER)
		return
	if not LearningRecord.stage_revealed(current_id):
		LearningRecord.log_event("course_stage_revealed", {"stage": current_id})
	LearningRecord.log_stage_step(current_id, "reveal")
	var n := _node(current_id)
	_build_later(n)
	_update_steps(n)
	_update_buttons(n)
	_scroll_to_later()
	_set_status("已揭示本阶段的历史后来。按 Esc 收起，可继续在空间中观察或进入下一阶段。", UITheme.OK)


func _scroll_to_later() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll != null:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

func _set_status(text: String, col: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", col)


func _cites(text: String) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("(S\\d{2}|GX-\\d{2}|H-\\d{2})")
	for m in re.search_all(text):
		var s := m.get_string()
		if not out.has(s):
			out.append(s)
	return out


func _place_name(lid: String) -> String:
	var loc := GeoData.location(lid)
	if not loc.is_empty():
		return str(loc.get("historical_name", loc.get("name", lid)))
	return lid


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif k == KEY_K and not _reason.has_focus():
			close()
			get_viewport().set_input_as_handled()