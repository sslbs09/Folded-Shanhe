extends Control
## perspectives.gd —— V06 预研原型：有限视野·多视角历史推演（桌面 2D）
##
## 独立预研场景：不接入主教学流程、不注册 autoload、不修改已审定历史数据。
## 数据：res://data/prototype/perspectives_v06.json（schema 0.1-pre，未审定）。
## 运行：Godot --path <工程> res://scenes/prototype/perspectives.tscn
##
## 交互：顶部时间节点推进 → 左侧切换视角 → 中列显示该视角在该事件下“能看到/知道什么”
## （每条带资料分级+来源编号+确定性说明），右列为其余两视角的可见状态对照与反思问题。
## 不确定性显式呈现：史料支持 / 合理推断（拟制）/ 资料缺失；禁止虚构内心活动与对话。

const DATA_PATH := "res://data/prototype/perspectives_v06.json"

const GRADE_COLOR := {
	"primary_unverified": Color(0.62, 0.20, 0.14),
	"party_history": Color(0.20, 0.45, 0.50),
	"memorial": Color(0.55, 0.38, 0.20),
	"memoir": Color(0.45, 0.30, 0.55),
	"scholarship": Color(0.40, 0.42, 0.45),
	"teaching_fabrication": Color(0.72, 0.42, 0.10),
}
const GRADE_NAME := {
	"primary_unverified": "原始档案·全文未取得",
	"party_history": "后世权威党史编纂",
	"memorial": "纪念馆研究",
	"memoir": "亲历回忆（回忆性质）",
	"scholarship": "学术研究（方法论）",
	"teaching_fabrication": "教学拟制（非史料）",
}

var data: Dictionary = {}
var cur_event := "E2"
var cur_view := "commander"

var _ev_btns: Dictionary = {}
var _view_btns: Dictionary = {}
var _info_box: VBoxContainer
var _compare_box: VBoxContainer
var _q_box: VBoxContainer
var _title: Label

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		var err := UITheme.body_label("缺少数据文件 " + DATA_PATH, 20, UITheme.DANGER)
		add_child(err)
		return
	data = JSON.parse_string(f.get_as_text())
	_build()
	_refresh()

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

	# 顶栏：标题 + 预研声明
	_title = UITheme.body_label("", 24, Color(0.95, 0.90, 0.72))
	root.add_child(_title)
	root.add_child(UITheme.body_label(
		"V06 预研原型 · 数据未审定（schema 0.1-pre）｜ 学生角色：当代历史资料研究者 ｜ 只呈现“能看到/知道什么”，不虚构内心活动与对话",
		13, Color(0.75, 0.65, 0.45), true))

	# 时间轴（事件推进）
	var tl := HBoxContainer.new()
	tl.add_theme_constant_override("separation", 8)
	root.add_child(tl)
	for ev in data.get("events", []):
		var b := UITheme.button("", func(): _set_event(str(ev.get("id", ""))), UITheme.ACCENT)
		b.text = str(ev.get("id", "")) + " " + str(ev.get("date_label", ""))
		b.custom_minimum_size = Vector2(260, 42)
		tl.add_child(b)
		_ev_btns[str(ev.get("id", ""))] = b

	# 中部三列
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	root.add_child(cols)

	# 左：视角选择
	var lp := _panel(Color(0.10, 0.10, 0.11))
	cols.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lp.add_child(lv)
	lv.add_child(UITheme.body_label("视角（信息条件）", 18, Color(0.90, 0.86, 0.74)))
	for p in data.get("perspectives", []):
		var pid := str(p.get("id", ""))
		var b := UITheme.button("", func(): _set_view(pid), UITheme.ACCENT)
		b.text = str(p.get("name", ""))
		b.custom_minimum_size = Vector2(220, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_child(b)
		_view_btns[pid] = b
	lv.add_child(UITheme.body_label(str(_find_view(cur_view).get("note", "")), 13, Color(0.62, 0.62, 0.58), true))

	# 中：本视角在此事件下的信息条目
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

	# 右：对照 + 反思
	var rp := _panel(Color(0.10, 0.11, 0.12))
	rp.custom_minimum_size = Vector2(330, 0)
	cols.add_child(rp)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rp.add_child(rv)
	rv.add_child(UITheme.body_label("此刻另外两方能看到什么", 16, Color(0.90, 0.86, 0.74)))
	_compare_box = VBoxContainer.new()
	_compare_box.add_theme_constant_override("separation", 6)
	rv.add_child(_compare_box)
	rv.add_child(UITheme.body_label("复盘与研讨（开放作答，仅记录）", 16, Color(0.90, 0.86, 0.74)))
	_q_box = VBoxContainer.new()
	_q_box.add_theme_constant_override("separation", 6)
	rv.add_child(_q_box)

	root.add_child(UITheme.body_label(
		"资料分级：" + _grade_legend(), 12, Color(0.60, 0.58, 0.52), true))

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

func _set_event(eid: String) -> void:
	cur_event = eid
	_refresh()

func _set_view(pid: String) -> void:
	cur_view = pid
	_refresh()

func _refresh() -> void:
	var ev := _find_event(cur_event)
	var vp := _find_view(cur_view)
	_title.text = "有限视野：多视角历史推演（预研） ｜ %s ｜ %s" % [
		str(ev.get("title", "")), str(vp.get("name", ""))]

	for id in _ev_btns:
		var b: Button = _ev_btns[id]
		var on: bool = id == cur_event
		b.modulate = Color(1, 1, 1) if on else Color(0.55, 0.55, 0.55)
	for id in _view_btns:
		var b: Button = _view_btns[id]
		var on: bool = id == cur_view
		b.modulate = Color(1, 1, 1) if on else Color(0.55, 0.55, 0.55)

	for c in _info_box.get_children():
		c.queue_free()
	var ev_head := UITheme.body_label(
		"%s ｜ %s" % [str(ev.get("date_label", "")), str(ev.get("title", ""))],
		20, Color(0.95, 0.90, 0.72), true)
	_info_box.add_child(ev_head)
	var info: Array = ev.get("info", {}).get(cur_view, [])
	if info.is_empty():
		_info_box.add_child(UITheme.body_label("（此视角在此事件的资料条目待补充——资料缺失状态也是答案的一部分）",
			15, Color(0.70, 0.55, 0.40), true))
	for it in info:
		_info_box.add_child(_info_row(it))
	var cite := UITheme.body_label("基线引用：" + _refs_of(ev.get("baseline_refs", [])),
		12, Color(0.55, 0.60, 0.55), true)
	_info_box.add_child(cite)

	for c in _compare_box.get_children():
		c.queue_free()
	for other in data.get("perspectives", []):
		var oid := str(other.get("id", ""))
		if oid == cur_view:
			continue
		var items: Array = ev.get("info", {}).get(oid, [])
		var names := []
		for it in items:
			names.append(_short(it.get("text", ""), 26))
		var line := "%s：%s" % [str(other.get("name", "")),
			"；".join(names) if names.size() > 0 else "（条目待补充）"]
		_compare_box.add_child(UITheme.body_label("· " + line, 13, Color(0.72, 0.72, 0.68), true))
	_compare_box.add_child(UITheme.body_label("完整条目请切换到该视角查看——比较的是“信息条件”，不是对错。",
		12, Color(0.55, 0.55, 0.50), true))

	for c in _q_box.get_children():
		c.queue_free()
	for q in data.get("reflection_questions", []):
		_q_box.add_child(UITheme.body_label("· " + str(q), 13, Color(0.80, 0.76, 0.66), true))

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
	var tag := UITheme.body_label("[" + GRADE_NAME.get(grade, grade) + "]", 13,
		GRADE_COLOR.get(grade, Color.WHITE))
	head.add_child(tag)
	var ref := UITheme.body_label(str(it.get("ref", "")), 13, Color(0.60, 0.65, 0.60))
	head.add_child(ref)
	var body := UITheme.body_label(str(it.get("text", "")), 16, Color(0.92, 0.90, 0.86), true)
	vb.add_child(body)
	var cert := UITheme.body_label("确定性：" + str(it.get("certainty", "")), 12,
		Color(0.58, 0.58, 0.54), true)
	vb.add_child(cert)
	return vb
