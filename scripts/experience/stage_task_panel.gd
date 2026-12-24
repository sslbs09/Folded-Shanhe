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
signal progress_changed()

const MIN_REASON := 12

var nodes: Array = []
var current_id := ""

var _root: Control
var _shade: ColorRect
var _paper: PanelContainer
var _title: Label
var _meta: Label
var _q_section: Label
var _question: Label
var _steps_box: VBoxContainer
var _steps_title: Label
var _evidence_box: VBoxContainer
var _place: OptionButton
var _reason: TextEdit
var _status: Label
var _submit: Button
var _reveal: Button
var _meet: Button
var _export_btn: Button
var _reason_count: Label
var _later_box: VBoxContainer
var _scroll: ScrollContainer
var _extra: ScrollContainer
var _expand_btn: Button
var _checks: Array = []          # [{ref, check}]
var _reason_row: VBoxContainer
var _place_row: HBoxContainer
var _place_hint: Label
var _place_origin := ""           # "" 未真实观察 / "terrain_click" / "dropdown"
var _focus_seconds: Dictionary = {}   # place_id -> 累计聚焦秒数
var _sources_read: Dictionary = {}    # ref -> 累计阅读秒数
var _place_listen := true
var _panel_open_t := 0.0
var _rendered_refs: Array = []
var _expanded := false
var _inner_w := 564.0


const COLLAPSED_SIZE := Vector2(600, 320)
const EXPANDED_SIZE := Vector2(860, 720)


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
	# 已经观察过地点、还没揭示时，重开任务卡直接把步骤与史料展开：
	# 否则 HUD 让用户“在本卡选依据”，史料却还藏在“展开详情”里。
	if LearningRecord.stage_step_done(sid, "place") \
			and not LearningRecord.stage_revealed(sid) \
			and not bool((n.get("space_task", {}) as Dictionary).get("meeting", false)):
		_set_expanded(true)
	_panel_open_t = Time.get_ticks_msec() / 1000.0
	call_deferred("_reset_scroll_top")


func _reset_scroll_top() -> void:
	if _extra != null:
		_extra.scroll_vertical = 0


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
	_accumulate_reading()
	visible = false
	_root.visible = false
	closed.emit()


# ---------------------------------------------------------------- UI

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	# P5：折叠态不压全屏暗罩，桌 B 与阅读区保持可见；展开态轻罩
	_shade = ColorRect.new()
	_shade.color = Color(0.02, 0.02, 0.025, 0.0)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_shade)
	# 右上角侧栏：折叠 480x300（≤屏高 1/3），展开 860x720
	_paper = PanelContainer.new()
	_paper.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	_paper.clip_contents = true
	_paper.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_paper.anchor_left = 1.0
	_paper.offset_left = -COLLAPSED_SIZE.x - 20.0
	_paper.offset_top = 20.0
	_paper.offset_right = -20.0
	_paper.offset_bottom = 20.0 + COLLAPSED_SIZE.y
	_root.add_child(_paper)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	_paper.add_child(margin)
	UITheme.apply_frame(_paper)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	margin.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	_title = UITheme.title_label("阶段任务卡", 23, UITheme.INK)
	head.add_child(_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	_expand_btn = UITheme.button("展开详情 ▾", _toggle_expanded, UITheme.ACCENT)
	_expand_btn.custom_minimum_size = Vector2(96, 30)
	head.add_child(_expand_btn)
	var close_btn := UITheme.button("K", close, UITheme.INK_SOFT)
	close_btn.custom_minimum_size = Vector2(40, 30)
	head.add_child(close_btn)

	_meta = UITheme.body_label("", 12, UITheme.INK_SOFT, true)
	v.add_child(_meta)
	_q_section = UITheme.section_label("今日读本与批注任务" if Edition.is_maoxuan() else "本阶段问题", 12, UITheme.INK_SOFT)
	v.add_child(_q_section)
	_question = UITheme.body_label("", 16, UITheme.ACCENT, true)
	_question.custom_minimum_size = Vector2(560, 0)
	v.add_child(_question)

	_place_row = HBoxContainer.new()
	_place_row.add_theme_constant_override("separation", 8)
	v.add_child(_place_row)
	var pl := UITheme.body_label("你观察的地点：", 13, UITheme.INK)
	_place_row.add_child(pl)
	_place = OptionButton.new()
	_place.custom_minimum_size = Vector2(200, 30)
	_place.add_theme_font_size_override("font_size", 13)
	if Fonts.get_font() != null:
		_place.add_theme_font_override("font", Fonts.get_font())
	_place.item_selected.connect(_on_pick_place)
	_place_row.add_child(_place)
	# 观察提示独立成行并自动换行：留在同一 HBox 里会把整张卡的最小宽度顶到屏幕外
	_place_hint = UITheme.body_label("（还没选地点）", 11, UITheme.INK_SOFT, true)
	_place_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_place_hint)

	_reason_row = VBoxContainer.new()
	_reason_row.add_theme_constant_override("separation", 3)
	v.add_child(_reason_row)
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	_reason_row.add_child(rh)
	var rl := UITheme.body_label("你的判断和理由（至少 12 字；可写“据 S02”）", 13, UITheme.INK)
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rh.add_child(rl)
	_reason_count = UITheme.body_label("已写 0/12 字", 12, UITheme.INK_SOFT)
	rh.add_child(_reason_count)
	_reason = TextEdit.new()
	_reason.custom_minimum_size = Vector2(0, 52)
	_reason.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reason.add_theme_font_size_override("font_size", 14)
	_reason.placeholder_text = ""
	if Fonts.get_font() != null:
		_reason.add_theme_font_override("font", Fonts.get_font())
	_reason.text_changed.connect(_refresh_reason_count)
	_reason_row.add_child(_reason)

	_status = UITheme.body_label("", 13, UITheme.INK_SOFT, true)
	_status.custom_minimum_size = Vector2(560, 0)
	v.add_child(_status)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var mapa := UITheme.button("在桌 A 看地图", func() -> void: map_requested.emit(current_id, "paper_2d"), UITheme.ACCENT)
	mapa.custom_minimum_size = Vector2(116, 30)
	row.add_child(mapa)
	var mapb := UITheme.button("展开桌 B", func() -> void: map_requested.emit(current_id, "terrain_3d"), UITheme.ACCENT)
	mapb.custom_minimum_size = Vector2(104, 30)
	row.add_child(mapb)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	_submit = UITheme.button("提交回答", _on_submit, UITheme.OK)
	_submit.custom_minimum_size = Vector2(140, 30)
	row2.add_child(_submit)
	_reveal = UITheme.button("揭示历史后来", _on_reveal, UITheme.ACCENT)
	_reveal.custom_minimum_size = Vector2(124, 30)
	row2.add_child(_reveal)
	_meet = UITheme.button("进入苟坝会议", func() -> void: meeting_requested.emit(current_id), Color(0.55, 0.30, 0.20))
	_meet.custom_minimum_size = Vector2(130, 30)
	row2.add_child(_meet)
	_export_btn = UITheme.button("✓ 导出学习记录", _on_quick_export, UITheme.OK)
	_export_btn.custom_minimum_size = Vector2(136, 30)
	_export_btn.visible = false
	row2.add_child(_export_btn)

	# P5：展开后才显示——步骤清单 / 史料勾选 / 历史后来（面板只留做什么+写答案+状态）
	_extra = ScrollContainer.new()
	_extra.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_extra.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_extra)
	# 操作行放在滚动区之后：学生先看到步骤与史料，再提交，不会被按钮抢在证据前面。
	v.add_child(row2)
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(820, 0)
	content.add_theme_constant_override("separation", 5)
	_extra.add_child(content)
	_steps_title = UITheme.section_label("本阶段怎么做", 12, UITheme.INK_SOFT)
	content.add_child(_steps_title)
	_steps_box = VBoxContainer.new()
	_steps_box.add_theme_constant_override("separation", 2)
	content.add_child(_steps_box)
	var sep := HSeparator.new()
	content.add_child(sep)
	var et := UITheme.section_label("可以看的史料", 12, UITheme.INK_SOFT)
	content.add_child(et)
	content.add_child(UITheme.body_label("至少选一条；引用原文，别和自己的想法混在一起。", 11, UITheme.INK_SOFT, true))
	_evidence_box = VBoxContainer.new()
	_evidence_box.add_theme_constant_override("separation", 6)
	content.add_child(_evidence_box)
	_later_box = VBoxContainer.new()
	_later_box.add_theme_constant_override("separation", 3)
	content.add_child(_later_box)
	_scroll = _extra  # 兼容旧引用（_scroll_to_later 用）
	_set_expanded(false)


func _set_expanded(on: bool) -> void:
	_expanded = on
	_shade.color.a = 0.25 if on else 0.0
	_extra.visible = on
	_expand_btn.text = "收起详情 ▴" if on else "展开详情 ▾"
	_relayout_deferred()


## 卡片宽高随窗口与内容收敛：不再用固定 600×320 硬压。
## 内容比面板高时会逐行叠字，长提示会把面板最小宽度顶出屏幕——都由这里兜住。
func _fit_label(lb: Label, width: float) -> void:
	if lb == null:
		return
	var f: Font = lb.get_theme_font("font")
	var fs: int = int(lb.get_theme_font_size("font_size"))
	var h := 0.0
	if lb.text != "":
		if f != null:
			h = f.get_multiline_string_size(lb.text, HORIZONTAL_ALIGNMENT_LEFT, maxf(80.0, width), fs).y
		else:
			h = fs * 1.4
	lb.custom_minimum_size = Vector2(0, h + 2.0)


func _relayout() -> void:
	if _paper == null or _root == null:
		return
	var vw: float = maxf(_root.size.x, 480.0)
	var vh: float = maxf(_root.size.y, 320.0)
	var want_w: float = EXPANDED_SIZE.x if _expanded else COLLAPSED_SIZE.x
	var w: float = minf(want_w, vw - 40.0)
	_inner_w = maxf(240.0, w - 36.0)
	_fit_label(_meta, _inner_w)
	_fit_label(_question, _inner_w)
	_fit_label(_status, _inner_w)
	_fit_label(_place_hint, _inner_w)
	_paper.offset_left = -w - 20.0
	_paper.offset_right = -20.0
	_paper.offset_top = 20.0
	var need: float = _paper.get_combined_minimum_size().y
	var h: float = need
	if _expanded:
		h = maxf(need, EXPANDED_SIZE.y)
	h = minf(h, vh - 40.0)
	_paper.offset_bottom = 20.0 + h


func _relayout_deferred() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_relayout()


func _toggle_expanded() -> void:
	_set_expanded(not _expanded)


func _render(n: Dictionary) -> void:
	var lec := GeoData.lecture(current_id) if Edition.is_maoxuan() else {}
	if not lec.is_empty():
		_title.text = "本讲讲读卡 · 第%d讲 %s" % [int(lec.get("order", n.get("order", 0))), str(lec.get("short", n.get("title", "")))]
		_meta.text = "今日读本：%s ｜ %s ｜ 地点：%s" % [
			str(lec.get("work", "")), str(n.get("date_label", "")), _place_name(str(n.get("location_id", "")))]
	else:
		_title.text = "阶段任务卡 · %d. %s" % [int(n.get("order", 0)), str(n.get("title", ""))]
		_meta.text = "%s ｜ 地点：%s ｜ 桌 A 读图 → 桌 B 观察 → 写判断" % [
			str(n.get("date_label", "")), _place_name(str(n.get("location_id", "")))]
	var time_note := str(n.get("time_axis_note", ""))
	if time_note != "":
		_meta.text += "\n" + time_note
	var route_note := str(n.get("route_note", ""))
	if route_note != "":
		_meta.text += "\n" + route_note
	var task: Dictionary = n.get("space_task", {})
	if not lec.is_empty():
		var ann: Dictionary = lec.get("annotation", {}) as Dictionary
		var qtxt := str(lec.get("think_question", ""))
		var ap := str(ann.get("prompt", ""))
		var combined := qtxt if ap == "" else ("%s\n批注任务：%s" % [qtxt, ap])
		_question.text = _with_cjk_breaks(combined)
	else:
		_question.text = _with_cjk_breaks(str(task.get("prompt", n.get("question", ""))))
	_reason.placeholder_text = _with_cjk_breaks(_build_placeholder(n))
	_build_evidence(n)
	_build_places(n)
	var ans := LearningRecord.stage_answer(current_id)
	if not ans.is_empty():
		_reason.text = str(ans.get("text", ans.get("reason", "")))
		# 恢复上次作答时的来源标记，不把它当作“本轮重新观察”
		_place_origin = str(ans.get("place_origin", ""))
	else:
		# 切阶段时不能把上一阶段的理由留在输入框里，否则学生会误提交旧答案。
		_reason.text = ""
	_status.text = ""
	_build_later(n)
	var is_meeting := bool(task.get("meeting", false))
	_reason_row.visible = not is_meeting
	_submit.visible = not is_meeting
	_meet.visible = is_meeting
	_refresh_reason_count()
	_update_steps(n)
	_update_buttons(n)
	_relayout_deferred()

func _refresh_reason_count() -> void:
	if _reason_count == null or _reason == null:
		return
	var n := _reason.text.strip_edges().length()
	_reason_count.text = "已写 %d/%d 字%s" % [n, MIN_REASON, " ✓" if n >= MIN_REASON else ""]
	_reason_count.add_theme_color_override("font_color", UITheme.OK if n >= MIN_REASON else UITheme.INK_SOFT)

func _on_quick_export() -> void:
	var path := LearningRecord.export_learning_result()
	if path == "":
		_set_status("导出失败：请检查磁盘写入权限。", UITheme.DANGER)
		return
	_set_status("学习记录已导出：%s" % path, UITheme.OK)


func _build_evidence(n: Dictionary) -> void:
	for c in _evidence_box.get_children():
		c.queue_free()
	_checks.clear()
	_rendered_refs.clear()
	var ans := LearningRecord.stage_answer(current_id)
	var chosen: Array = ans.get("refs", []) if not ans.is_empty() else []
	for q in n.get("source_quotes", []):
		var d := q as Dictionary
		var ref := str(d.get("ref", ""))
		_rendered_refs.append(ref)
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
		var lb := UITheme.quote_label("“%s”" % str(d.get("text", "")), 14, UITheme.INK_SOFT, true)
		lb.custom_minimum_size = Vector2(770, 58)
		row.add_child(lb)
		_evidence_box.add_child(row)
		_checks.append({"ref": ref, "check": cb})


func _build_places(n: Dictionary) -> void:
	_place.clear()
	_place_origin = ""
	var task: Dictionary = n.get("space_task", {})
	var opts := _expand_places(n)
	var ans := LearningRecord.stage_answer(current_id)
	var restored := str(ans.get("place", "")) if not ans.is_empty() else ""
	# 第 0 项是中性占位，程序选择它不算观察
	_place_listen = false
	_place.add_item("选一个你观察的地点…", -1)
	_place.set_item_metadata(0, "")
	for pid in opts:
		var id := str(pid)
		_place.add_item(_place_name(id))
		_place.set_item_metadata(_place.get_item_count() - 1, id)
	if restored != "" and opts.has(restored):
		for i in _place.get_item_count():
			if str(_place.get_item_metadata(i)) == restored:
				_place.select(i)
				break
	else:
		_place.select(0)
	_place_listen = true
	_update_place_hint()


## 节点 place_options 不足 2 个时，从 GeoData 现有地点中取同视野邻近地点作干扰项；
## 不新增地理数据。目标地点 + 若干邻近干扰项。
func _with_cjk_breaks(text: String) -> String:
	# 导出包在部分 Windows 环境没有 ICU 断词数据，Label 的 WORD_SMART 会退化成只在空格换行，
	# 长中文句会出现大段留白。只在汉字/中文标点之间补零宽断点，英文编号（S02、GX-04）保持完整。
	var out := ""
	var n := text.length()
	for i in n:
		var ch := text[i]
		out += ch
		if i >= n - 1:
			continue
		var nxt := text[i + 1]
		var a_cjk := _is_cjk_breakable(ch)
		var b_cjk := _is_cjk_breakable(nxt)
		if a_cjk and b_cjk:
			out += "\u200b"
	return out


func _is_cjk_breakable(ch: String) -> bool:
	if ch == "":
		return false
	var c := ch.unicode_at(0)
	if c >= 0x4E00 and c <= 0x9FFF:
		return true
	return "，。；：！？、“”‘’（）《》〈〉【】—…·".find(ch) >= 0


func _expand_places(n: Dictionary) -> Array:
	var task: Dictionary = n.get("space_task", {})
	var opts: Array = []
	for p in task.get("place_options", []):
		var id := str(p)
		if id != "" and not opts.has(id):
			opts.append(id)
	var target := str(task.get("target_place", n.get("location_id", "")))
	if target != "" and not opts.has(target):
		opts.append(target)
	if opts.size() >= 2:
		return opts
	var bb := GeoData.bbox_for_state({
		"chapter_id": str(n.get("id", "")), "focus_location": target, "map_scope": "event"})
	for loc in GeoData.locations_in(bb):
		if opts.size() >= 3:
			break
		var lid := str((loc as Dictionary).get("location_id", ""))
		if lid != "" and not opts.has(lid):
			opts.append(lid)
	return opts


## 桌 B 真实点击/聚焦（TerrainViewer.place_focused）：记为 terrain_click 来源
func note_terrain_focus(pid: String) -> void:
	if pid == "" or not visible:
		return
	_place_origin = "terrain_click"
	_place_listen = false
	for i in _place.get_item_count():
		if str(_place.get_item_metadata(i)) == pid:
			_place.select(i)
			break
	_place_listen = true
	_update_place_hint()


## 桌 B 聚焦停留计时：research_room 累计后调用
func note_focus_seconds(pid: String, secs: float) -> void:
	if pid == "":
		return
	_focus_seconds[pid] = float(_focus_seconds.get(pid, 0.0)) + secs


## 史料阅读计时：累加单条 ref 的阅读秒数
func note_source_read(ref: String, secs: float) -> void:
	if ref == "":
		return
	_sources_read[ref] = float(_sources_read.get(ref, 0.0)) + secs


## 史料阅读计时：把面板本次打开的时长计入当前渲染的每条史料
func _accumulate_reading() -> void:
	if _panel_open_t <= 0.0:
		return
	var elapsed := Time.get_ticks_msec() / 1000.0 - _panel_open_t
	_panel_open_t = 0.0
	if elapsed <= 0.0:
		return
	for ref in _rendered_refs:
		if str(ref) != "":
			note_source_read(str(ref), elapsed)


func _on_pick_place(_idx: int) -> void:
	if not _place_listen:
		return
	# 用户主动在下拉中选择：真实行为
	if str(_place.get_item_metadata(_idx)) != "":
		_place_origin = "dropdown"
		_update_place_hint()


func _update_place_hint() -> void:
	var cur := ""
	if _place.selected >= 0:
		cur = str(_place.get_item_metadata(_place.selected))
	if cur == "":
		_place_hint.text = "（还没选地点：可先在上方下拉选择；关掉任务卡后，也能到桌 B 点地名）"
	elif _place_origin == "terrain_click":
		_place_hint.text = "已在桌 B 观察：%s（聚焦 %.1f 秒）" % [_place_name(cur), float(_focus_seconds.get(cur, 0.0))]
	else:
		_place_hint.text = "已选择：%s（也可关掉任务卡，到桌 B 实地点击）" % _place_name(cur)
	_fit_label(_place_hint, _inner_w)
	_relayout_deferred()


func _build_later(n: Dictionary) -> void:
	for c in _later_box.get_children():
		c.queue_free()
	_later_box.visible = false
	if not LearningRecord.stage_revealed(current_id):
		return
	_later_box.visible = true
	var lec := GeoData.lecture(current_id) if Edition.is_maoxuan() else {}
	if not lec.is_empty() and not (lec.get("points", []) as Array).is_empty():
		_later_box.add_child(UITheme.body_label("本讲讲读要点", 17, UITheme.ACCENT))
		for pt in lec.get("points", []):
			var lp := UITheme.body_label("· " + str(pt), 14, UITheme.INK, true)
			lp.custom_minimum_size = Vector2(770, 0)
			_later_box.add_child(lp)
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
		["unfold", "点「展开桌 B」或按 M"],
		["place", "桌 B：关掉本卡，点击 %s 观察地形" % _place_name(str(task.get("target_place", n.get("location_id", ""))))],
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
	# 已提交后步骤清单只是“操作说明”，让位给史料勾选与后续史实；
	# 进度仍由 HUD 的 4/5、5/5 与状态行承担。
	var answered := not LearningRecord.stage_answer(current_id).is_empty()
	_steps_title.visible = not answered
	_steps_box.visible = not answered
	progress_changed.emit()


func _update_buttons(n: Dictionary) -> void:
	var answered := not LearningRecord.stage_answer(current_id).is_empty()
	var revealed := LearningRecord.stage_revealed(current_id)
	_submit.text = "更新回答" if answered else "提交回答"
	_reveal.disabled = not answered or revealed
	_reveal.text = "已揭示" if revealed else "揭示历史后来"
	_later_box.visible = revealed
	if _export_btn != null:
		_export_btn.visible = revealed and int(n.get("order", 0)) >= nodes.size()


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
	_accumulate_reading()
	var want: Array = task.get("answer_refs", [])
	var refs_ok := false
	for r in refs:
		if want.has(r):
			refs_ok = true
	# 任务说明写的是“请至少引用一条史料编号”：正文里写明的编号也算依据，
	# 不只看勾选框（有的史料只能引用、没有单独的勾选项）。
	var cited: Array = _cites(text)
	for c in cited:
		if want.has(c):
			refs_ok = true
	var place := ""
	if _place.selected >= 0:
		place = str(_place.get_item_metadata(_place.selected))
	var target := str(task.get("target_place", n.get("location_id", "")))
	# P0-C：默认选中值不计入完成。place_ok 只在真实行为（桌 B 点击 terrain_click，
	# 或用户主动下拉选择 dropdown）后才可能为真；且地点须与目标一致。
	var place_real := _place_origin != ""
	var place_ok := place_real and (place == target)
	var focus_secs := float(_focus_seconds.get(place, 0.0))
	var sources_opened: Array = []
	for ref in _sources_read:
		sources_opened.append({"ref": ref, "read_seconds": float(_sources_read[ref])})
	var cites := _cites(text)
	# 未真实观察地点时，拦下并提示，不把空默认值记为完成
	if not place_real:
		_set_status("还没有选地点：可在上方下拉选择，或关掉任务卡到桌 B 点地名。", UITheme.DANGER)
		return
	LearningRecord.log_event("stage_workspace_answer", {
		"stage": current_id, "refs": refs, "refs_ok": refs_ok,
		"required_refs": want,
		"place": place, "place_ok": place_ok, "place_origin": _place_origin,
		"place_focus_seconds": focus_secs,
		"sources_opened": sources_opened,
		"text": text, "chars": text.length(),
		"refs_cited": cites,
	})
	LearningRecord.log_event("course_stage_answered", {
		"stage": current_id, "text": text, "chars": text.length(), "refs_cited": cites,
		"source": "stage_task_panel"})
	LearningRecord.log_stage_step(current_id, "answer")
	if place_ok:
		LearningRecord.log_stage_step(current_id, "place")
	if refs_ok and place_ok:
		_set_status("已记录：依据相关、地点 %s 观察到位（%s，聚焦 %.1f 秒）。可以揭示历史后来。" % [
			_place_name(place), _place_origin, focus_secs], UITheme.OK)
	elif refs_ok and not place_ok:
		_set_status("已记录：依据相关；但观察地点不是本阶段目标地点 %s，可再到桌 B 确认。" % _place_name(target), UITheme.ACCENT)
	else:
		_set_status("已记录：你选的史料与本阶段问题不直接相关，建议再看一遍史料；仍可查看并对照。", UITheme.ACCENT)
	_update_steps(n)
	_update_buttons(n)


func _on_reveal() -> void:
	if LearningRecord.stage_answer(current_id).is_empty():
		_set_status("请先提交回答，再揭示历史后来。", UITheme.DANGER)
		return
	if not LearningRecord.stage_revealed(current_id):
		LearningRecord.log_event("course_stage_revealed", {"stage": current_id})
	LearningRecord.log_stage_step(current_id, "reveal")
	var n := _node(current_id)
	_build_later(n)
	_update_steps(n)
	_update_buttons(n)
	_scroll_to_later()
	if int(n.get("order", 0)) >= nodes.size():
		_set_status("已揭示历史后来，全部阶段已完成！可直接点「✓ 导出学习记录」保存本次记录。", UITheme.OK)
	else:
		_set_status("已揭示历史后来。按 Esc 收起，可继续在空间中观察或进入下一阶段。", UITheme.OK)


func _scroll_to_later() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if _scroll != null:
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)

func _set_status(text: String, col: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", col)
	_fit_label(_status, _inner_w)
	_relayout_deferred()


func _cites(text: String) -> Array:
	var out: Array = []
	var re := RegEx.new()
	re.compile("(S\\d{2}|GX-\\d{2}|H-\\d{2})")
	for m in re.search_all(text):
		var s := m.get_string()
		if not out.has(s):
			out.append(s)
	return out


## P0-A：回答输入框提示绝不硬编码其他阶段内容。
## 优先读 space_task.answer_placeholder（历史内容方向按阶段补充）；
## 缺失时只用当前节点自身的 question/prompt/source_quotes 编号生成中性提示。
func _build_placeholder(n: Dictionary) -> String:
	var task: Dictionary = n.get("space_task", {})
	var ph := str(task.get("answer_placeholder", ""))
	if ph != "":
		return ph
	var ref_ids: Array = []
	for q in n.get("source_quotes", []):
		var r := str((q as Dictionary).get("ref", ""))
		if r != "" and not ref_ids.has(r):
			ref_ids.append(r)
	var ref_txt := ("本阶段史料：" + "、".join(ref_ids)) if not ref_ids.is_empty() else "本阶段史料"
	var lead := str(n.get("answer_prompt", n.get("question", task.get("prompt", ""))))
	if lead.length() > 48:
		lead = lead.left(48) + "…"
	return "例如：结合%s，用你自己的话写出判断与理由。（%s）" % [ref_txt, lead]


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