extends Control
## 苟坝会议推演版（V12 路线调整原型，独立于 3D 会址演出）
##
## 布局：左人物卡 ｜ 中会议对话/观点/判断 ｜ 右地点快照与兵线态势 ｜ 底节拍导航。
## 复用：data/prototype/gouba_meeting.json 的 9 Beat / 6 观点 / 史料 / 判断结构，
##       data/prototype/ops_v09.json 的行动与示意线，data/prototype/locations_v09.json 的地点，
##       LearningRecord 的学习记录字段（gouba_beat_viewed / gouba_viewpoint_viewed /
##       gouba_source_viewed / gouba_judgment）。
## 诚实边界：会议发言以“有出处的观点概述/转述引语”呈现，不虚构逐字对话；
## 快照兵线是区域带/示意线，不是逐小时部队位置；底图为现代 DEM/OSM 教学底图。
##
## 运行：Godot --path . res://scenes/prototype/gouba_dialogue.tscn
## 自动化：-- --prototest / --shots=<dir> / --demo（配合 --write-movie）

signal exit_requested
signal beat_changed(index: int)
signal judgment_submitted(rec: Dictionary)
signal reveal_requested
signal export_requested
signal node_requested(node_id: String)
signal walk_requested

var revealed := false
var _reveal_logged := false
var _configured_nodes: Array = []
var ct_reason: TextEdit

const GOUBA_JSON := "res://data/prototype/gouba_meeting.json"
const SNAP_JSON := "res://data/prototype/gouba_snapshots.json"
const PORTRAIT_JSON := "res://data/prototype/portraits_gouba.json"
const LOC_JSON := "res://data/prototype/locations_v09.json"
const OPS_JSON := "res://data/prototype/ops_v09.json"
const RIVER_JSON := "res://data/terrain_real/chishui_river_layer.json"
const ALBEDO_PATH := "res://data/terrain_real/cache9/v09_global_albedo.png"
const SnapshotMapScript := preload("res://scripts/prototype/snapshot_map.gd")

const C_BG := Color(0.045, 0.05, 0.055)
const C_PANEL := Color(0.085, 0.085, 0.092, 0.98)
const C_PANEL_2 := Color(0.11, 0.105, 0.098, 0.98)
const C_BORDER := Color(0.34, 0.29, 0.21)
const C_INK := Color(0.90, 0.85, 0.73)
const C_MUTED := Color(0.64, 0.59, 0.49)
const C_GOLD := Color(0.86, 0.66, 0.30)
const C_RED := Color(0.84, 0.32, 0.24)
const C_BLUE := Color(0.46, 0.62, 0.76)
const C_GREEN := Color(0.55, 0.72, 0.48)

var meeting_data: Dictionary = {}
var snapshots_data: Dictionary = {}
var locations_data: Dictionary = {}
var ops_data: Dictionary = {}
var river_data: Dictionary = {}
var albedo: Image = null

var beats: Array = []
var viewpoints: Array = []
var evidence_items: Array = []
var snapshots: Array = []
var locations: Array = []
var actions: Array = []
var routes: Array = []
var beat_snapshot_map: Dictionary = {}
var location_aliases: Dictionary = {}

var portraits_data: Dictionary = {}
var portrait_persons: Array = []
var portrait_groups: Array = []
var portrait_by_id: Dictionary = {}
var viewpoint_person_map: Dictionary = {}
var speaker_person_id := ""

var current_beat := 0
var current_snapshot_id := ""
var focus_snapshot := false
var pending_stance := ""
var judgments: Array = []
var viewed_viewpoints: Dictionary = {}
var viewed_evidence: Dictionary = {}
var viewed_snapshots: Dictionary = {}

# UI
var ui_theme: Theme
var left_panel: PanelContainer
var center_panel: PanelContainer
var center_scroll: ScrollContainer
var beat_next_hint: Label
var right_panel: PanelContainer
var figure_buttons: Dictionary = {}
var figure_box: VBoxContainer
var speaker_portrait: TextureRect
var speaker_name: Label
var speaker_role: Label
var speaker_stance: Label
var speaker_badge: Label
var speaker_doc_btn: Button
var center_speaker_btn: Button
var person_tiles: Dictionary = {}
var person_name_labels: Dictionary = {}
var center_speaker_portrait: TextureRect
var center_speaker_label: Label
var center_speaker_meta: Label
var evidence_toggle: Button
var evidence_panel: PanelContainer
var evidence_open := false
var beat_meta_label: Label
var beat_title_label: Label
var beat_question_label: Label
var dialogue: RichTextLabel
var evidence_row: HFlowContainer
var location_row: HFlowContainer
var location_buttons: Dictionary = {}
var interaction_row: HFlowContainer
var judgment_panel: PanelContainer
var judgment_title: Label
var judgment_edit: TextEdit
var missing_edit: TextEdit
var judgment_status: Label
var judgment_submit_btn: Button
var stance_buttons: Dictionary = {}
var snapshot_map: Control
var snapshot_tabs: Dictionary = {}
var snapshot_tabs_box: HFlowContainer
var snapshot_title: Label
var snapshot_caption: Label
var snapshot_info: RichTextLabel
var focus_btn: Button
var beat_chip_value: Label
var time_chip_value: Label
var snapshot_chip_value: Label
var record_chip_value: Label
var progress_label: Label
var step_buttons: Dictionary = {}
var prev_btn: Button
var next_btn: Button
var overlay: Control
var overlay_panel: PanelContainer
var overlay_title: Label
var overlay_text: RichTextLabel
var overlay_image: TextureRect
var overlay_image_frame: Control
var overlay_close: Button
var focus_overlay: Control
var focus_map: Control
var focus_info: RichTextLabel
var focus_title: Label
var _overlay_kind := ""
var _situation_btn: Button
var _viewpoints_btn: Button
var _judge_btn: Button
var _judge_open_btn: Button
var reveal_btn: Button
var ct_reveal_btn: Button
var judgment_checklist: Label

var _demo := false
var _demo_frame := 0
var _demo_actions: Array = []
var _demo_cursor: Control
var _demo_cursor_pos := Vector2(800, 450)
var _demo_cursor_target := Vector2(800, 450)
var _demo_cursor_visible := false

func _ready() -> void:
	if not _load_data():
		push_error("[PROTO] 数据加载失败")
		get_tree().quit(1)
		return
	_build_theme()
	_build_ui()
	_build_snapshot_tabs()
	_build_bottom_steps()
	_build_focus_overlay()
	_build_overlay()
	set_beat(0)
	if OS.get_cmdline_user_args().has("--prototest"):
		LearningRecord.activate_session()
	LearningRecord.log_event("gouba_prototype_started", {
		"beats": beats.size(), "snapshots": snapshots.size(), "viewpoints": viewpoints.size()})
	for a in OS.get_cmdline_user_args():
		if a == "--prototest":
			_run_prototest()
			return
		if a.begins_with("--shots="):
			_run_shots(a.get_slice("=", 1))
			return
		if a == "--demo":
			_setup_demo()
			return

# ---------------------------------------------------------------- 数据

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	return v if v is Dictionary else {}

func _load_data() -> bool:
	meeting_data = _load_json(GOUBA_JSON)
	snapshots_data = _load_json(SNAP_JSON)
	locations_data = _load_json(LOC_JSON)
	ops_data = _load_json(OPS_JSON)
	river_data = _load_json(RIVER_JSON)
	beats = meeting_data.get("beats", [])
	viewpoints = meeting_data.get("viewpoints", [])
	evidence_items = meeting_data.get("evidence_items", [])
	snapshots = snapshots_data.get("snapshots", [])
	locations = locations_data.get("locations", [])
	actions = ops_data.get("actions", [])
	routes = ops_data.get("schematic_routes", [])
	beat_snapshot_map = snapshots_data.get("beat_snapshot_map", {})
	location_aliases = snapshots_data.get("location_aliases", {})
	portraits_data = _load_json(PORTRAIT_JSON)
	portrait_persons = portraits_data.get("persons", [])
	portrait_groups = portraits_data.get("groups", [])
	viewpoint_person_map = portraits_data.get("viewpoint_person_map", {})
	portrait_by_id.clear()
	for p in portrait_persons + portrait_groups:
		var rec := p as Dictionary
		var pid := str(rec.get("person_id", ""))
		if pid != "":
			portrait_by_id[pid] = rec
	var albedo_tex := load(ALBEDO_PATH) as Texture2D
	albedo = albedo_tex.get_image() if albedo_tex != null else null
	return beats.size() > 0 and snapshots.size() >= 3 and locations.size() > 0 and actions.size() > 0

func _beat_by_id(bid: String) -> Dictionary:
	for b in beats:
		if str((b as Dictionary).get("id", "")) == bid:
			return b as Dictionary
	return {}

func _viewpoint_by_id(vid: String) -> Dictionary:
	for v in viewpoints:
		if str((v as Dictionary).get("id", "")) == vid:
			return v as Dictionary
	return {}

func _portrait_by_id(pid: String) -> Dictionary:
	if portrait_by_id.has(pid):
		return portrait_by_id[pid] as Dictionary
	return {}

func _portrait_tex(pid: String) -> Texture2D:
	var rec := _portrait_by_id(pid)
	var path := str(rec.get("asset", ""))
	if path == "" or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

func _person_for_viewpoint(vid: String) -> String:
	return str(viewpoint_person_map.get(vid, ""))

func _person_in_who(pid: String, who: Array) -> bool:
	for w in who:
		if _person_for_viewpoint(str(w)) == pid:
			return true
	return false

func _snapshot_by_id(sid: String) -> Dictionary:
	for s in snapshots:
		if str((s as Dictionary).get("id", "")) == sid:
			return s as Dictionary
	return {}

func _evidence_by_id(eid: String) -> Dictionary:
	for e in evidence_items:
		if str((e as Dictionary).get("id", "")) == eid:
			return e as Dictionary
	return {}

func _evidence_by_tag(tag: String) -> Dictionary:
	var t := str(tag).strip_edges()
	for e in evidence_items:
		if str((e as Dictionary).get("id", "")) == t:
			return e as Dictionary
	for e2 in evidence_items:
		var gx := str((e2 as Dictionary).get("gx", ""))
		if gx == t or (gx != "" and (t.find(gx) >= 0 or gx.find(t) >= 0)):
			return e2 as Dictionary
	return {}

func _action_by_id(aid: String) -> Dictionary:
	for a in actions:
		if str((a as Dictionary).get("id", "")) == aid:
			return a as Dictionary
	return {}

func _route_by_id(rid: String) -> Dictionary:
	for r in routes:
		if str((r as Dictionary).get("id", "")) == rid:
			return r as Dictionary
	return {}

func _location_by_id(lid: String) -> Dictionary:
	for l in locations:
		if str((l as Dictionary).get("location_id", "")) == lid:
			return l as Dictionary
	return {}

func _snapshot_for_location(lid: String) -> String:
	for s in snapshots:
		if str((s as Dictionary).get("location_id", "")) == lid:
			return str((s as Dictionary).get("id", ""))
	return ""

func _extract_cites(text: String) -> Array:
	var rg := RegEx.new()
	rg.compile("GX-\\d+")
	var out := []
	for m in rg.search_all(text):
		out.append(m.get_string())
	return out

# ---------------------------------------------------------------- 主题与基础组件

func _build_theme() -> void:
	ui_theme = Theme.new()
	if Fonts.get_font() != null:
		ui_theme.default_font = Fonts.get_font()
	ui_theme.default_font_size = 14
	ui_theme.set_color("font_color", "Label", C_INK)
	ui_theme.set_color("font_color", "Button", C_INK)
	ui_theme.set_color("font_hover_color", "Button", Color(1, 0.96, 0.84))
	ui_theme.set_color("font_pressed_color", "Button", Color(1, 0.96, 0.84))
	ui_theme.set_color("font_disabled_color", "Button", C_MUTED)
	ui_theme.set_stylebox("normal", "Button", _style(Color(0.12, 0.115, 0.105), C_BORDER, 1, 5, 8))
	ui_theme.set_stylebox("hover", "Button", _style(Color(0.17, 0.16, 0.14), C_GOLD.darkened(0.2), 1, 5, 8))
	ui_theme.set_stylebox("pressed", "Button", _style(Color(0.22, 0.18, 0.12), C_GOLD, 1, 5, 8))
	ui_theme.set_stylebox("focus", "Button", _style(Color(0.16, 0.15, 0.13), C_GOLD, 1, 5, 8))
	ui_theme.set_stylebox("panel", "PanelContainer", _style(C_PANEL, C_BORDER, 1, 6, 10))
	ui_theme.set_stylebox("panel", "Panel", _style(C_PANEL, C_BORDER, 1, 6, 10))
	self.theme = ui_theme

func _style(bg: Color, border: Color, bw: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb

func _panel(style: StyleBoxFlat = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style if style != null else _style(C_PANEL, C_BORDER, 1, 6, 10))
	return p

func _label(text: String, size: int = 14, color: Color = C_INK, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _rich(size: int = 14) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = true
	r.fit_content = false
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size + 1)
	r.add_theme_color_override("default_color", C_INK)
	r.meta_clicked.connect(_on_meta_clicked)
	r.meta_hover_started.connect(func(_m: Variant) -> void:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND)
	r.meta_hover_ended.connect(func(_m: Variant) -> void:
		mouse_default_cursor_shape = Control.CURSOR_ARROW)
	return r

func _chip(title: String, value: Label) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var t := _label(title, 11, C_MUTED)
	h.add_child(t)
	value.add_theme_font_size_override("font_size", 13)
	value.add_theme_color_override("font_color", C_GOLD)
	h.add_child(value)
	return h

# ---------------------------------------------------------------- 布局

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var rootv := VBoxContainer.new()
	rootv.add_theme_constant_override("separation", 10)
	margin.add_child(rootv)

	# 顶部标题与状态
	var header := _panel(_style(Color(0.075, 0.073, 0.068, 0.98), C_BORDER, 1, 6, 10))
	header.custom_minimum_size = Vector2(0, 112)
	rootv.add_child(header)
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 14)
	header.add_child(hh)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 1)
	hh.add_child(tv)
	var title := _label("苟坝会议推演 · 1935.3.10—12", 24, C_INK)
	tv.add_child(title)
	tv.add_child(_label("会议对话 × 地点快照 × 兵线态势 ｜ 教学推演（不虚构逐字对话；兵线为示意）", 12, C_MUTED))
	tv.add_child(_label("固定座席记录：会议记录页不走动；点底部「进入堂屋漫游 (3D)」看堂屋。用底部段落条或 ← → 自主推进，不必等老师。", 11, C_GOLD.darkened(0.08), true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(spacer)
	beat_chip_value = _label("1 / 9", 13, C_GOLD)
	time_chip_value = _label("3月上旬", 13, C_GOLD)
	snapshot_chip_value = _label("鲁班场", 13, C_GOLD)
	record_chip_value = _label("史料 0/6 ｜ 观点 0/6 ｜ 判断 0", 13, C_GOLD)
	hh.add_child(_chip("进度", beat_chip_value))
	hh.add_child(_chip("时间", time_chip_value))
	hh.add_child(_chip("快照", snapshot_chip_value))
	hh.add_child(_chip("记录", record_chip_value))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	rootv.add_child(body)

	# 左：人物
	left_panel = _panel()
	left_panel.custom_minimum_size = Vector2(270, 0)
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(left_panel)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 7)
	left_panel.add_child(lv)
	lv.add_child(_label("与会人物", 17, C_GOLD))
	lv.add_child(_label("上方为当前发言者（大卡），下方为六人肖像（缩略图）。点图看人物档案与出处。", 11, C_MUTED, true))
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(lscroll)
	figure_box = VBoxContainer.new()
	figure_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	figure_box.add_theme_constant_override("separation", 8)
	lscroll.add_child(figure_box)
	_build_speaker_block()
	_build_person_grid()


	# 中：对话
	center_panel = _panel()
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(center_panel)
	var cv := VBoxContainer.new()
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.add_theme_constant_override("separation", 6)
	var center_outer := VBoxContainer.new()
	center_outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_outer.add_theme_constant_override("separation", 4)
	center_panel.add_child(center_outer)
	var cv_top := HBoxContainer.new()
	cv_top.add_theme_constant_override("separation", 10)
	center_outer.add_child(cv_top)
	beat_meta_label = _label("", 12, C_MUTED)
	cv_top.add_child(beat_meta_label)
	var cspacer := Control.new()
	cspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv_top.add_child(cspacer)
	beat_title_label = _label("", 21, C_INK)
	center_outer.add_child(beat_title_label)
	beat_question_label = _label("", 14, Color(0.82, 0.70, 0.48), true)
	center_outer.add_child(beat_question_label)
	center_scroll = ScrollContainer.new()
	center_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_outer.add_child(center_scroll)
	center_scroll.add_child(cv)
	# 当前发言者条：肖像 + 姓名 + 立场，突出“这一拍是谁在说”
	var spk := PanelContainer.new()
	spk.add_theme_stylebox_override("panel", _style(Color(0.13, 0.12, 0.10), C_GOLD.darkened(0.35), 1, 5, 5))
	cv.add_child(spk)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 10)
	spk.add_child(sh)
	center_speaker_portrait = TextureRect.new()
	center_speaker_portrait.custom_minimum_size = Vector2(44, 58)
	center_speaker_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	center_speaker_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	sh.add_child(center_speaker_portrait)
	var sv := VBoxContainer.new()
	sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sv.add_theme_constant_override("separation", 1)
	sh.add_child(sv)
	center_speaker_label = _label("当前发言：—", 14, C_INK)
	sv.add_child(center_speaker_label)
	center_speaker_meta = _label("", 11, C_MUTED)
	sv.add_child(center_speaker_meta)
	var spb := _small_button("观点卡", _open_speaker_viewpoint)
	center_speaker_btn = spb
	spb.custom_minimum_size = Vector2(80, 28)
	spb.add_theme_font_size_override("font_size", 11)
	sh.add_child(spb)
	cv.add_child(_label("点击蓝色地名或下方地名按钮联动右侧快照；点击 GX 编号查原文；F 专注态势，←/→ 翻段", 11, C_MUTED, true))
	dialogue = _rich(14)
	dialogue.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dialogue.custom_minimum_size = Vector2(0, 190)
	cv.add_child(dialogue)
	# 史料依据收进可展开面板：正文只留“依据：GX-xx”，需要时再展开
	evidence_toggle = _small_button("史料依据 ▸（0）", _toggle_evidence_panel)
	evidence_toggle.custom_minimum_size = Vector2(132, 26)
	evidence_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	evidence_toggle.add_theme_font_size_override("font_size", 11)
	cv.add_child(evidence_toggle)
	evidence_panel = _panel(_style(Color(0.10, 0.095, 0.088), C_BORDER, 1, 5, 5))
	evidence_panel.visible = false
	cv.add_child(evidence_panel)
	evidence_row = HFlowContainer.new()
	evidence_row.add_theme_constant_override("h_separation", 6)
	evidence_row.add_theme_constant_override("v_separation", 4)
	evidence_panel.add_child(evidence_row)
	location_row = HFlowContainer.new()
	location_row.add_theme_constant_override("h_separation", 6)
	location_row.add_theme_constant_override("v_separation", 4)
	cv.add_child(location_row)
	interaction_row = HFlowContainer.new()
	interaction_row.add_theme_constant_override("h_separation", 8)
	interaction_row.add_theme_constant_override("v_separation", 4)
	cv.add_child(interaction_row)
	_situation_btn = _small_button("查看态势", _open_snapshot_focus)
	_viewpoints_btn = _small_button("查看本节人物观点", _open_speaker_viewpoint)
	_judge_btn = _small_button("写下判断 / 修正", _open_judgment)
	_judge_open_btn = _judge_btn
	interaction_row.add_child(_situation_btn)
	interaction_row.add_child(_viewpoints_btn)
	interaction_row.add_child(_judge_btn)

	judgment_panel = _panel(_style(Color(0.12, 0.105, 0.085, 0.98), C_GOLD.darkened(0.25), 1, 6, 9))
	judgment_panel.visible = false
	cv.add_child(judgment_panel)
	var jv := VBoxContainer.new()
	jv.add_theme_constant_override("separation", 4)
	judgment_panel.add_child(jv)
	judgment_title = _label("你此刻的判断（允许随后续信息修正）", 14, C_GOLD)
	jv.add_child(judgment_title)
	var jh := HBoxContainer.new()
	jh.add_theme_constant_override("separation", 8)
	jv.add_child(jh)
	var group := ButtonGroup.new()
	for pair in [["支持进攻", "support"], ["反对进攻", "oppose"], ["信息不足", "insufficient"]]:
		var b := Button.new()
		b.text = str(pair[0])
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(112, 34)
		b.add_theme_font_size_override("font_size", 13)
		var key := str(pair[1])
		b.pressed.connect(func() -> void:
			pending_stance = key
			_refresh_judgment_checklist())
		jh.add_child(b)
		stance_buttons[key] = b
	judgment_edit = TextEdit.new()
	judgment_edit.custom_minimum_size = Vector2(0, 58)
	judgment_edit.placeholder_text = "理由至少两条，要写到时间和援军（可引用 GX 编号）"
	judgment_edit.add_theme_font_size_override("font_size", 13)
	judgment_edit.text_changed.connect(_refresh_judgment_checklist)
	ct_reason = judgment_edit
	jv.add_child(judgment_edit)
	judgment_checklist = _label("自查：○ 选立场 ｜ ○ 两条理由 ｜ ○ 写到时间 ｜ ○ 写到援军 ｜ 已写 0/8 字", 11, C_MUTED, true)
	jv.add_child(judgment_checklist)
	missing_edit = TextEdit.new()
	missing_edit.custom_minimum_size = Vector2(0, 34)
	missing_edit.placeholder_text = "还缺什么信息？（如：滇军到达时间、川军动向、敌军兵力）"
	missing_edit.add_theme_font_size_override("font_size", 12)
	jv.add_child(missing_edit)
	var jb := HBoxContainer.new()
	jb.add_theme_constant_override("separation", 8)
	jv.add_child(jb)
	var submit := _small_button("记录判断", _submit_judgment)
	judgment_submit_btn = submit
	jb.add_child(submit)
	judgment_status = _label("", 11, C_MUTED, true)
	judgment_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jb.add_child(judgment_status)
	reveal_btn = _small_button("揭示历史后来", _reveal)
	reveal_btn.custom_minimum_size = Vector2(128, 30)
	reveal_btn.visible = false
	ct_reveal_btn = reveal_btn
	jb.add_child(reveal_btn)
	beat_next_hint = _label("", 11, Color(0.86, 0.66, 0.30), true)
	beat_next_hint.custom_minimum_size = Vector2(0, 22)
	beat_next_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_outer.add_child(beat_next_hint)

	# 右：地点快照
	right_panel = _panel()
	right_panel.custom_minimum_size = Vector2(520, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_panel.add_child(rv)
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 8)
	rv.add_child(rh)
	snapshot_title = _label("地点快照 / 兵线态势", 17, C_GOLD)
	rh.add_child(snapshot_title)
	var rspacer := Control.new()
	rspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rh.add_child(rspacer)
	focus_btn = _small_button("专注态势", _toggle_focus)
	rh.add_child(focus_btn)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 5)
	tabs.add_theme_constant_override("v_separation", 4)
	rv.add_child(tabs)
	snapshot_tabs_box = tabs
	snapshot_map = SnapshotMapScript.new()
	snapshot_map.custom_minimum_size = Vector2(0, 300)
	snapshot_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	snapshot_map.connect("location_picked", Callable(self, "_on_map_location_picked"))
	rv.add_child(snapshot_map)
	snapshot_caption = _label("", 11, C_MUTED, true)
	rv.add_child(snapshot_caption)
	var iscroll := ScrollContainer.new()
	iscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(iscroll)
	snapshot_info = _rich(12)
	snapshot_info.fit_content = true
	snapshot_info.custom_minimum_size = Vector2(480, 0)
	snapshot_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	iscroll.add_child(snapshot_info)

	# 底部段落导航
	var bottom := _panel(_style(Color(0.075, 0.073, 0.068, 0.98), C_BORDER, 1, 6, 8))
	bottom.custom_minimum_size = Vector2(0, 60)
	rootv.add_child(bottom)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bottom.add_child(bh)
	prev_btn = _small_button("← 上一段", _prev_beat)
	bh.add_child(prev_btn)
	var step_box := HBoxContainer.new()
	step_box.add_theme_constant_override("separation", 4)
	bh.add_child(step_box)
	for i in range(beats.size()):
		var b2 := Button.new()
		var beat_title := str((beats[i] as Dictionary).get("title", ""))
		var beat_short := beat_title.substr(0, 2)
		b2.text = "%d %s" % [i + 1, beat_short]
		b2.tooltip_text = beat_title
		b2.custom_minimum_size = Vector2(72, 34)
		b2.add_theme_font_size_override("font_size", 11)
		var idx := i
		b2.pressed.connect(func() -> void: set_beat(idx))
		step_box.add_child(b2)
		step_buttons[i] = b2
	next_btn = _small_button("下一段 →", _next_beat)
	bh.add_child(next_btn)
	var bspacer := Control.new()
	bspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(bspacer)
	progress_label = _label("1 / 9", 12, C_MUTED)
	bh.add_child(progress_label)
	var walk_btn := _small_button("进入堂屋漫游 (3D)", func() -> void: walk_requested.emit())
	walk_btn.custom_minimum_size = Vector2(156, 34)
	bh.add_child(walk_btn)
	var exit_btn := _small_button("返回研究室 (Esc)", func() -> void: exit_requested.emit())
	exit_btn.custom_minimum_size = Vector2(132, 34)
	bh.add_child(exit_btn)

func _build_speaker_block() -> void:
	var sp := PanelContainer.new()
	sp.add_theme_stylebox_override("panel", _style(Color(0.16, 0.145, 0.115), C_GOLD, 2, 6, 6))
	figure_box.add_child(sp)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	sp.add_child(h)
	speaker_portrait = TextureRect.new()
	speaker_portrait.custom_minimum_size = Vector2(124, 165)
	speaker_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	speaker_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	h.add_child(speaker_portrait)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	speaker_badge = _label("▶ 当前发言", 10, C_GOLD)
	v.add_child(speaker_badge)
	speaker_name = _label("—", 21, C_INK)
	v.add_child(speaker_name)
	speaker_role = _label("", 10, C_MUTED, true)
	v.add_child(speaker_role)
	speaker_stance = _label("", 11, Color(0.82, 0.70, 0.48), true)
	v.add_child(speaker_stance)
	var vb := _small_button("人物档案", func() -> void: _open_portrait(speaker_person_id))
	speaker_doc_btn = vb
	vb.custom_minimum_size = Vector2(84, 26)
	vb.add_theme_font_size_override("font_size", 11)
	v.add_child(vb)

func _build_person_grid() -> void:
	figure_box.add_child(_label("六人肖像（末两格为集体条目）", 12, C_GOLD))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 6)
	figure_box.add_child(grid)
	var entries: Array = portrait_persons + portrait_groups
	for e in entries:
		var rec := e as Dictionary
		var pid := str(rec.get("person_id", ""))
		if pid == "":
			continue
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 1)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tb := TextureButton.new()
		tb.texture_normal = _portrait_tex(pid)
		tb.ignore_texture_size = true
		tb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_COVERED
		tb.custom_minimum_size = Vector2(0, 100)
		tb.tooltip_text = "%s ｜ 点击查看人物档案与图片出处" % str(rec.get("display", pid))
		var key := pid
		tb.pressed.connect(func() -> void: _open_portrait(key))
		cell.add_child(tb)
		var nl := _label(_short(str(rec.get("short_display", rec.get("display", pid))), 6), 10, C_MUTED)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(nl)
		grid.add_child(cell)
		person_tiles[pid] = tb
		person_name_labels[pid] = nl
		if str(rec.get("viewpoint_id", "")) != "":
			figure_buttons[pid] = tb

func _small_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(104, 32)
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	return b

func _update_figure_labels(who: Array) -> void:
	var primary_vp := str(who[0]) if who.size() > 0 else ""
	var pid := _person_for_viewpoint(primary_vp)
	speaker_person_id = pid
	if who.is_empty():
		# 会后复盘等没有单一发言者的节拍：不冒充谁在说话
		if speaker_portrait != null:
			speaker_portrait.texture = null
			speaker_portrait.visible = false
		if speaker_doc_btn != null:
			speaker_doc_btn.visible = false
		if center_speaker_btn != null:
			center_speaker_btn.visible = false
		if speaker_badge != null:
			speaker_badge.text = "○ 这一段没有单独发言"
		if speaker_name != null:
			speaker_name.text = "会后复盘"
		if speaker_role != null:
			speaker_role.text = "由学生自己判断，界面不代拟发言"
		if speaker_stance != null:
			speaker_stance.text = ""
		if center_speaker_portrait != null:
			center_speaker_portrait.texture = null
			center_speaker_portrait.visible = false
		if center_speaker_label != null:
			center_speaker_label.text = "当前发言：—"
		if center_speaker_meta != null:
			center_speaker_meta.text = "这一段没有单独发言，依据与地名联动照常可用"
		for key in person_tiles:
			(person_tiles[key] as TextureButton).modulate = Color(0.66, 0.64, 0.58)
			var n0 := person_name_labels[key] as Label
			if n0 != null:
				n0.text = _short(str(_portrait_by_id(str(key)).get("short_display",
					_portrait_by_id(str(key)).get("display", key))), 6)
				n0.add_theme_color_override("font_color", C_MUTED)
		return
	var rec := _portrait_by_id(pid)
	var vp := _viewpoint_by_id(primary_vp)
	var display := str(rec.get("display", ""))
	if display == "" and not vp.is_empty():
		display = str(vp.get("person", ""))
	if display == "":
		display = "—"
	# 大卡
	if speaker_portrait != null:
		speaker_portrait.visible = true
		speaker_portrait.texture = _portrait_tex(pid)
	if speaker_doc_btn != null:
		speaker_doc_btn.visible = true
	if center_speaker_btn != null:
		center_speaker_btn.visible = true
	if speaker_name != null:
		speaker_name.text = display
	if speaker_role != null:
		speaker_role.text = _short(str(vp.get("identity", "")), 34) if not vp.is_empty() else "与会成员"
	if speaker_stance != null:
		speaker_stance.text = "立场：%s" % str(vp.get("stance", "")) if not vp.is_empty() else ""
	if speaker_badge != null:
		speaker_badge.text = "▶ 当前发言" if not vp.is_empty() else "▶ 当前发言（集体）"
	# 中央条
	if center_speaker_portrait != null:
		center_speaker_portrait.visible = true
		center_speaker_portrait.texture = _portrait_tex(pid)
	if center_speaker_label != null:
		center_speaker_label.text = "当前发言：%s" % display
	if center_speaker_meta != null:
		center_speaker_meta.text = "%s ｜ %s" % [str(vp.get("stance", "")), str(vp.get("identity", ""))] \
			if not vp.is_empty() else "集体条目：不做单人口吻推定"
	# 缩略图高亮
	for key in person_tiles:
		var tb := person_tiles[key] as TextureButton
		var nl := person_name_labels[key] as Label
		var is_primary := str(key) == pid
		var related := _person_in_who(str(key), who)
		tb.modulate = Color(1, 1, 1) if (is_primary or related) else Color(0.66, 0.64, 0.58)
		var nm := _short(str((_portrait_by_id(str(key)).get("display", key))), 6)
		var mark := "▶ " if is_primary else ("● " if related else "")
		if nl != null:
			nl.text = mark + nm
			nl.add_theme_color_override("font_color", C_GOLD if is_primary else (C_INK if related else C_MUTED))

func _build_snapshot_tabs() -> void:
	var tabs := snapshot_tabs_box
	if tabs == null:
		return
	for s in snapshots:
		var snap := s as Dictionary
		var sid := str(snap.get("id", ""))
		var b := Button.new()
		b.text = str(snap.get("short", snap.get("title", sid)))
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(0, 30)
		b.add_theme_font_size_override("font_size", 12)
		var key := sid
		b.pressed.connect(func() -> void: select_snapshot(key, true))
		tabs.add_child(b)
		snapshot_tabs[sid] = b

func _build_bottom_steps() -> void:
	pass

func _build_focus_overlay() -> void:
	focus_overlay = Control.new()
	focus_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus_overlay.visible = false
	add_child(focus_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.025, 0.027, 0.03, 0.985)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	focus_overlay.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	focus_overlay.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	margin.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	focus_title = _label("专注态势", 22, C_GOLD)
	h.add_child(focus_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	var back := _small_button("返回会议 (Esc)", func() -> void: _set_focus(false))
	h.add_child(back)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	v.add_child(body)
	var mp := _panel(_style(Color(0.05, 0.055, 0.06), C_BORDER, 1, 6, 6))
	mp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(mp)
	focus_map = SnapshotMapScript.new()
	focus_map.custom_minimum_size = Vector2(0, 600)
	focus_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	focus_map.connect("location_picked", Callable(self, "_on_map_location_picked"))
	mp.add_child(focus_map)
	var ip := _panel()
	ip.custom_minimum_size = Vector2(560, 0)
	ip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(ip)
	var iscroll := ScrollContainer.new()
	iscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ip.add_child(iscroll)
	focus_info = _rich(14)
	focus_info.fit_content = true
	focus_info.custom_minimum_size = Vector2(520, 0)
	focus_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	iscroll.add_child(focus_info)

func _build_overlay() -> void:
	overlay = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.visible = false
	add_child(overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.025, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	overlay_panel = _panel(_style(Color(0.09, 0.085, 0.078, 0.99), C_GOLD.darkened(0.2), 2, 8, 16))
	overlay_panel.custom_minimum_size = Vector2(1000, 640)
	center.add_child(overlay_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	overlay_panel.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	overlay_title = _label("", 20, C_GOLD)
	h.add_child(overlay_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	overlay_close = _small_button("关闭 (Esc)", _close_overlay)
	h.add_child(overlay_close)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	v.add_child(body)
	var iframe := Control.new()
	iframe.custom_minimum_size = Vector2(240, 320)
	iframe.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	iframe.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	iframe.visible = false
	body.add_child(iframe)
	overlay_image = TextureRect.new()
	overlay_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	overlay_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	overlay_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	iframe.add_child(overlay_image)
	overlay_image_frame = iframe
	overlay_text = _rich(14)
	overlay_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(overlay_text)

# ---------------------------------------------------------------- Beat 与对话

func configure_nodes(nodes: Array, rev: bool = false) -> void:
	_configured_nodes = nodes.duplicate(true)
	revealed = rev
	if rev:
		_reveal_logged = true

func set_status(text: String) -> void:
	if judgment_status != null:
		judgment_status.text = text

func _log_reveal_once() -> void:
	if _reveal_logged:
		return
	_reveal_logged = true
	var bid := ""
	if current_beat >= 0 and current_beat < beats.size():
		bid = str((beats[current_beat] as Dictionary).get("id", ""))
	LearningRecord.log_event("gouba_reveal", {"beat": bid, "source": "dialogue_prototype"})


func _reveal() -> void:
	revealed = true
	_log_reveal_once()
	reveal_requested.emit()
	_show_later()

func set_beat(i: int, _force: bool = false) -> void:
	if i < 0 or i >= beats.size():
		return
	current_beat = i
	var b := beats[i] as Dictionary
	var bid := str(b.get("id", ""))
	beat_meta_label.text = "第 %d / %d 段 ｜ %s" % [i + 1, beats.size(), str(b.get("time_label", ""))]
	beat_title_label.text = str(b.get("title", ""))
	beat_question_label.text = str(b.get("question", ""))
	dialogue.text = _beat_bbcode(b)
	dialogue.scroll_to_line(0)
	var who: Array = b.get("who", [])
	_update_figure_labels(who)
	_update_evidence_row(b)
	_update_location_row(b)
	_update_interaction_row(b)
	_update_judgment_visibility(b)
	_refresh_beat_hint()
	call_deferred("_scroll_center_to_focus", _is_judgment_beat(b))
	var sid := str(beat_snapshot_map.get(bid, ""))
	if sid != "":
		select_snapshot(sid, false)
	_update_status()
	LearningRecord.log_event("gouba_beat_viewed", {
		"beat": bid, "order": i + 1, "source": "dialogue_prototype",
		"snapshot": current_snapshot_id})
	beat_changed.emit(i)
	if focus_snapshot:
		focus_btn.text = "返回会议"

func _beat_bbcode(b: Dictionary) -> String:
	var txt := "[color=#b9a77f]%s[/color]\n\n" % str(b.get("time_label", ""))
	for ln in b.get("lines", []):
		var line := ln as Dictionary
		var t := str(line.get("type", "B"))
		var badge := ""
		# 三份课堂对读的材料按来源性质标注，和课程板「当时可知」里的叫法一致：
		# GX-04 是我方电报（林聂建议电），GX-07 是我方指令（内含敌情），GX-10 是会上的判断。
		var ref0 := str(line.get("ref", ""))
		if ref0.find("GX-04") >= 0:
			badge = "[color=#7fb0d8]〔我方电报·林聂建议电〕[/color]"
		elif ref0.find("GX-07") >= 0:
			badge = "[color=#7fb0d8]〔我方指令·内含敌情〕[/color]"
		elif ref0.find("GX-10") >= 0:
			badge = "[color=#c8a86a]〔会上判断·权威转述〕[/color]"
		else:
			match t:
				"A": badge = "[color=#7fb0d8]〔直接引语/回忆转述〕[/color]"
				"B": badge = "[color=#c8b88a]〔史料概述〕[/color]"
				"C": badge = "[color=#d87f5f]〔教学改编·非史实原话〕[/color]"
		var who := ""
		if line.get("person") != null:
			who = "[b]%s[/b] " % str(line.get("person"))
		# C 类行的 person 常写作“教学改编（非史实原话）”，与徽标重复，省略其一。
		if t == "C" and who.find("教学改编") >= 0:
			who = ""
		var body := ""
		if line.get("text") != null:
			body = _link_locations(str(line.get("text")))
		txt += "%s %s%s\n" % [badge, who, body]
		if line.get("ref") != null and str(line.get("ref")) != "":
			var ref := str(line.get("ref"))
			if ref.find("GX-") >= 0:
				txt += "[color=#8f8468]依据：[color=#8fc8e8][url=ref:%s]%s[/url][/color]（点击查出处）[/color]\n" % [ref, ref]
			else:
				txt += "[color=#8f8468]依据：%s[/color]\n" % ref
		txt += "\n"
	if str(b.get("note", "")) != "":
		txt += "[color=#d09a6a]%s[/color]\n" % str(b.get("note", ""))
	txt += "[color=#7f7663]人物：%s ｜ 证据：%s[/color]" % [
		_who_names(b), _evidence_tags_bbcode(b)]
	return txt

func _who_names(b: Dictionary) -> String:
	var names := []
	for v in viewpoints:
		if str((v as Dictionary).get("id", "")) in (b.get("who", []) as Array):
			names.append(str((v as Dictionary).get("person", "")))
	return "、".join(names) if names.size() > 0 else "—"

func _evidence_tags_bbcode(b: Dictionary) -> String:
	var parts := []
	for e in b.get("evidence", []):
		var ev := _evidence_by_id(str(e))
		var tag := str(ev.get("gx", e))
		parts.append("[url=ref:%s]%s[/url]" % [tag, tag])
	return "、".join(parts) if parts.size() > 0 else "—"

func _link_locations(text: String) -> String:
	var keys := location_aliases.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		return str(a).length() > str(b).length())
	var out := text
	for k in keys:
		var name := str(k)
		var lid := str(location_aliases[k])
		var link := "[color=#8fc8e8][url=loc:%s]%s[/url][/color]" % [lid, name]
		if out.find(link) >= 0:
			continue
		out = out.replace(name, link)
	return out

func _update_evidence_row(b: Dictionary) -> void:
	for c in evidence_row.get_children():
		c.queue_free()
	var n := 0
	for e in b.get("evidence", []):
		var ev := _evidence_by_id(str(e))
		if ev.is_empty():
			continue
		var gx := str(ev.get("gx", e))
		var btn := _small_button("%s 原文" % gx, func() -> void: _show_evidence(gx))
		btn.custom_minimum_size = Vector2(92, 28)
		btn.add_theme_font_size_override("font_size", 11)
		evidence_row.add_child(btn)
		n += 1
	if evidence_toggle != null:
		evidence_toggle.text = "史料依据 %s（%d）" % ["▾" if evidence_open else "▸", n]
		evidence_toggle.visible = n > 0
	if evidence_panel != null:
		evidence_panel.visible = evidence_open and n > 0

func _toggle_evidence_panel() -> void:
	evidence_open = not evidence_open
	var b := beats[current_beat] as Dictionary
	_update_evidence_row(b)
	if evidence_open:
		evidence_panel.visible = true

func _update_location_row(b: Dictionary) -> void:
	for c in location_row.get_children():
		c.queue_free()
	location_buttons.clear()
	var text := str(b.get("title", "")) + " " + str(b.get("question", ""))
	for ln in b.get("lines", []):
		var line := ln as Dictionary
		if line.get("text") != null:
			text += " " + str(line.get("text"))
	text += " " + str(b.get("note", ""))
	var keys := location_aliases.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		return str(a).length() > str(b).length())
	var seen := {}
	var added := 0
	for k in keys:
		var name := str(k)
		var lid := str(location_aliases[k])
		if text.find(name) >= 0 and not seen.has(lid):
			seen[lid] = true
			if added == 0:
				location_row.add_child(_label("地名联动：", 11, C_MUTED))
			var display := name
			var sid_for := _snapshot_for_location(lid)
			if sid_for != "":
				display = str(_snapshot_by_id(sid_for).get("short", name))
			var b2 := _small_button("◈ " + display, Callable(self, "_on_location_link").bind(lid))
			b2.custom_minimum_size = Vector2(0, 26)
			b2.add_theme_font_size_override("font_size", 11)
			b2.add_theme_color_override("font_color", Color(0.56, 0.78, 0.92))
			b2.add_theme_color_override("font_hover_color", Color(0.78, 0.90, 0.98))
			location_row.add_child(b2)
			location_buttons[lid] = b2
			added += 1
	location_row.visible = added > 0

func _update_interaction_row(b: Dictionary) -> void:
	var inter := str(b.get("interaction", ""))
	_situation_btn.visible = true
	_viewpoints_btn.visible = inter == "view_viewpoints"
	_judge_btn.visible = _is_judgment_beat(b)
	_judge_open_btn.visible = _is_judgment_beat(b)

func _refresh_beat_hint() -> void:
	if beat_next_hint == null:
		return
	var b := beats[current_beat] as Dictionary
	if _is_judgment_beat(b):
		if not _last_judgment_for(str(b.get("id", ""))).is_empty():
			beat_next_hint.text = "判断已记录。点「下一段 →」继续；也可点「揭示历史后来」。"
		else:
			beat_next_hint.text = "这一段要你判断：选立场，写至少两条理由（要提到时间和援军），点「记录判断」；然后点「下一段 →」继续。"
	else:
		beat_next_hint.text = "这一段不是表决：看完材料后点「下一段 →」或按 → 继续；← 返回上一段。"

func _scroll_center_to_focus(to_judgment: bool) -> void:
	if center_scroll == null:
		return
	await get_tree().process_frame
	if to_judgment and judgment_panel != null and judgment_panel.visible:
		center_scroll.scroll_vertical = int(center_scroll.get_v_scroll_bar().max_value)
	else:
		center_scroll.scroll_vertical = 0

func _is_judgment_beat(b: Dictionary) -> bool:
	var bid := str(b.get("id", ""))
	return bid == "B5" or bid == "B9" or str(b.get("interaction", "")) == "submit_judgment_hint"

func _update_judgment_visibility(b: Dictionary) -> void:
	judgment_panel.visible = _is_judgment_beat(b)
	if not judgment_panel.visible:
		if reveal_btn != null:
			reveal_btn.visible = false
		return
	if reveal_btn != null:
		reveal_btn.visible = judgments.size() > 0
	var bid := str(b.get("id", ""))
	if bid == "B9":
		judgment_title.text = "会后复盘：你的最终判断（可与第 5 段的判断对照）"
		var prev := _last_judgment_for("B5")
		if not prev.is_empty():
			var prev_text := str(prev.get("text", ""))
			var prev_label := _stance_label(str(prev.get("stance", "")))
			if prev_text.begins_with(prev_label):
				judgment_status.text = "表决时的判断：%s" % _short(prev_text, 38)
			else:
				judgment_status.text = "表决时的判断：%s（%s）" % [prev_label, _short(prev_text, 28)]
			pending_stance = str(prev.get("stance", ""))
			for k in stance_buttons:
				(stance_buttons[k] as Button).button_pressed = str(k) == pending_stance
			judgment_edit.text = str(prev.get("text", ""))
			missing_edit.text = str(prev.get("missing", ""))
		else:
			judgment_status.text = "表决那一段还没有记录判断；现在写下也可以。"
	else:
		judgment_title.text = "你此刻的判断（允许随后续信息修正）"
		judgment_status.text = ""
	_refresh_judgment_checklist()

func _last_judgment_for(bid: String) -> Dictionary:
	for i in range(judgments.size() - 1, -1, -1):
		if str((judgments[i] as Dictionary).get("beat_id", "")) == bid:
			return judgments[i] as Dictionary
	return {}

func _update_status() -> void:
	var b := beats[current_beat] as Dictionary
	beat_chip_value.text = "%d / %d" % [current_beat + 1, beats.size()]
	time_chip_value.text = str(b.get("time_label", ""))
	var snap := _snapshot_by_id(current_snapshot_id)
	snapshot_chip_value.text = str(snap.get("short", "—"))
	record_chip_value.text = "史料 %d/%d ｜ 观点 %d/%d ｜ 判断 %d" % [
		viewed_evidence.size(), evidence_items.size(), viewed_viewpoints.size(), viewpoints.size(), judgments.size()]
	progress_label.text = "%d / %d ｜ ←/→ 切换" % [current_beat + 1, beats.size()]
	for i in step_buttons:
		var sb := step_buttons[i] as Button
		if int(i) == current_beat:
			sb.add_theme_stylebox_override("normal", _style(Color(0.24, 0.19, 0.12), C_GOLD, 1, 4, 4))
			sb.add_theme_color_override("font_color", Color(1, 0.93, 0.75))
		else:
			sb.add_theme_stylebox_override("normal", _style(Color(0.115, 0.11, 0.10), C_BORDER, 1, 4, 4))
			sb.add_theme_color_override("font_color", C_MUTED)
	prev_btn.disabled = current_beat <= 0
	next_btn.disabled = current_beat >= beats.size() - 1

func _prev_beat() -> void:
	set_beat(current_beat - 1)

func _next_beat() -> void:
	set_beat(current_beat + 1)

# ---------------------------------------------------------------- 观点/史料

func _show_viewpoint(vid: String) -> void:
	var vp := _viewpoint_by_id(vid)
	if vp.is_empty():
		return
	viewed_viewpoints[vid] = true
	LearningRecord.log_event("gouba_viewpoint_viewed", {
		"viewpoint": vid, "beat": str((beats[current_beat] as Dictionary).get("id", "")),
		"source": "dialogue_prototype"})
	var txt := "[b][font_size=20]%s[/font_size][/b]\n" % str(vp.get("person", ""))
	txt += "[color=#c8b88a]%s ｜ %s[/color]\n\n" % [str(vp.get("stance", "")), str(vp.get("identity", ""))]
	txt += "%s\n\n" % _link_locations(str(vp.get("summary", "")))
	txt += "[b]可核查的观点条目[/b]\n"
	for c in vp.get("claims", []):
		var cl := c as Dictionary
		var t := str(cl.get("type", "B"))
		var badge := "〔概述〕"
		if t == "A":
			badge = "〔直接引语/转述〕"
		elif t == "C":
			badge = "〔教学改编〕"
		txt += "[color=#d8c69a]%s[/color] %s\n" % [badge, str(cl.get("text", ""))]
		if cl.get("ref") != null:
			var ref := str(cl.get("ref"))
			txt += "  [color=#8f8468]依据：[color=#8fc8e8][url=ref:%s]%s[/url][/color] ｜ 确定性：%s[/color]\n" % [
				ref, ref, str(cl.get("uncertainty", ""))]
	txt += "\n[color=#9a8f6f]出处：%s ｜ 人物形象为教学示意，不代表完整复原人物形象与座次[/color]" % "、".join(vp.get("refs", []))
	_open_overlay_tex("%s · 观点卡" % str(vp.get("person", "")), txt, "viewpoint",
		_portrait_tex(_person_for_viewpoint(vid)))
	_update_status()

func _open_speaker_viewpoint() -> void:
	var b := beats[current_beat] as Dictionary
	var who: Array = b.get("who", [])
	if who.size() > 0:
		_show_viewpoint(str(who[0]))
	else:
		_show_viewpoint("VP-M")

func _show_evidence(tag: String) -> void:
	var ev := _evidence_by_tag(tag)
	if ev.is_empty():
		var gx0 := str(tag)
		LearningRecord.log_event("gouba_source_unavailable", {
			"tag": gx0, "beat": str((beats[current_beat] as Dictionary).get("id", "")),
			"origin": "dialogue_prototype"})
		# 一条依据可能并引几个编号（如 GX-07/GX-10）：有卡的给卡片，没卡的给注记。
		# GX-10 是会上判断的权威转述，没有电报原文可查，用专用说明，不落到通用提示。
		var parts := gx0.split("/", false)
		var body := ""
		var any := false
		for p in parts:
			var q := str(p).strip_edges()
			var ev2 := _evidence_by_tag(q)
			if not ev2.is_empty():
				body += "[b]%s[/b] ｜ %s\n%s\n\n" % [q, _grade_label(str(ev2.get("grade", ""))), str(ev2.get("text", ""))]
				any = true
			elif q.find("GX-10") >= 0:
				body += ("[b]GX-10[/b] ｜ 会上判断·权威转述\n" +
					"毛泽东在会上判断：红军主力12日才能赶到；滇军将与黔军会合；川军可侧击红军。" +
					"这是党史文章对会上发言的转述，不是电报原文，也不是已核实的情报。\n\n")
				any = true
		if any:
			body += "[color=#9a8f6f]对读方法：GX-04 是我方电报，GX-07 是我方指令（内含敌情），GX-10 是会上判断；三者分量不同，不混在一起用。[/color]"
			_open_overlay("%s 出处" % gx0, body, "refnote")
			return
		_open_overlay("%s 出处注记（未收录原文）" % gx0,
			"[b]%s[/b]\n\n这里收录了可查的原文史料（GX-01 / GX-04 / GX-07 / GX-08 / GX-09 / GX-13 / GX-20）。\n\n" % gx0 +
			"该编号在观点卡或快照中作为出处注记保留；这里不代拟未收录的原文。\n\n" +
			"[color=#9a8f6f]可在对应观点卡里查看它的转述、时间与确定性说明；" +
			"需要全文时请回到来源清单核对，这里不代拟原文。[/color]", "refnote")
		return
	var gx := str(ev.get("gx", tag))
	viewed_evidence[gx] = true
	LearningRecord.log_event("gouba_source_viewed", {
		"source": str(ev.get("id", "")), "gx": gx,
		"beat": str((beats[current_beat] as Dictionary).get("id", "")),
		"origin": "dialogue_prototype"})
	var txt := "[b]%s[/b] ｜ %s ｜ %s\n\n" % [str(ev.get("label", "")), _grade_label(str(ev.get("grade", ""))), gx]
	txt += "%s\n\n" % str(ev.get("text", ""))
	txt += "[color=#8f8468]出处：%s\n链接：%s[/color]\n" % [str(ev.get("ref", "")), str(ev.get("url", ""))]
	txt += "\n[color=#9a8f6f]类型说明：〔我方电报〕〔我方指令〕是当时材料；〔直接引语/回忆转述〕〔史料概述〕〔教学改编〕分列，原话与概述不混同。[/color]"
	_open_overlay("%s 史料" % gx, txt, "evidence")
	_update_status()

## 史料卡上的英文等级码不上屏：译成学生读得懂的说法
func _grade_label(grade: String) -> String:
	match grade:
		"primary_published": return "公开出版的史料"
		"party_history": return "党史资料"
		"": return "史料"
	return grade

func _on_meta_clicked(url: Variant) -> void:
	var u := str(url)
	if u.begins_with("loc:"):
		_on_location_link(u.substr(4))
	elif u.begins_with("ref:"):
		_show_evidence(u.substr(4))
	elif u.begins_with("beat:"):
		set_beat(int(u.substr(5)))
	elif u.begins_with("vp:"):
		_show_viewpoint(u.substr(3))
	elif u.begins_with("person:"):
		_open_portrait(u.substr(7))
	else:
		_show_evidence(u)

func _on_location_link(lid: String) -> void:
	var sid := _snapshot_for_location(lid)
	if sid != "":
		select_snapshot(sid, true)
		LearningRecord.log_event("gouba_location_link_clicked", {"location": lid, "snapshot": sid})
	else:
		var loc := _location_by_id(lid)
		if not loc.is_empty():
			var txt := "[b]%s[/b]（%s）\n\n%s\n\n坐标：%.4f°E %.4f°N ｜ 精度：%s\n核验：%s" % [
				str(loc.get("historical_name", "")), str(loc.get("modern_name", "")),
				str(loc.get("source", "")), float(loc.get("longitude", 0.0)),
				float(loc.get("latitude", 0.0)), str(loc.get("precision", "")),
				str(loc.get("verification_status", ""))]
			_open_overlay(str(loc.get("historical_name", "")), txt, "location")
		LearningRecord.log_event("gouba_location_link_clicked", {"location": lid, "snapshot": ""})

func _open_overlay(title: String, bbcode: String, kind: String) -> void:
	_open_overlay_tex(title, bbcode, kind, null)

func _open_overlay_tex(title: String, bbcode: String, kind: String, tex: Texture2D) -> void:
	_overlay_kind = kind
	overlay_title.text = title
	overlay_text.text = bbcode
	overlay_text.scroll_to_line(0)
	if overlay_image != null:
		overlay_image.texture = tex
		overlay_image.visible = tex != null
	if overlay_image_frame != null:
		overlay_image_frame.visible = tex != null
	overlay.visible = true

func _open_portrait(pid: String) -> void:
	var rec := _portrait_by_id(pid)
	if rec.is_empty():
		return
	var display := str(rec.get("display", pid))
	var vp := _viewpoint_by_id(str(rec.get("viewpoint_id", "")))
	var is_group := str(rec.get("status", "")) == "original_placeholder"
	var who_note := "集体条目" if is_group else (str(vp.get("identity", "")) if (not vp.is_empty() and str(vp.get("identity", "")) != "") else "与会者")
	var txt := "[b][font_size=18]%s[/font_size][/b]  [color=#c8b88a]%s[/color]\n" % [
		display, who_note]
	if is_group:
		txt += "[color=#d87f5f]原创剪影 · 教学示意（不是任何人的肖像）[/color]\n"
	txt += "\n[b]图片出处[/b]\n"
	txt += "文件页：%s\n" % (str(rec.get("source_page", "")) if str(rec.get("source_page", "")) != "" else "原创剪影（无外部照片）")
	txt += "所属机构：%s\n" % str(rec.get("institution", ""))
	txt += "摄影年代：%s ｜ 是否长征时期：%s\n" % [
		str(rec.get("photo_date", "年代不详")), _long_march_label(str(rec.get("is_long_march", "")))]
	txt += "作者/权利主体：%s\n" % str(rec.get("author", ""))
	if not is_group:
		txt += "许可：%s ｜ 需署名：%s\n" % [
			str(rec.get("license", "")), "否" if not bool(rec.get("attribution_required", true)) else "是"]
	txt += "[color=#8f8468]%s[/color]\n" % str(rec.get("card_note", ""))
	txt += "\n[b]照片与观点分开[/b]\n"
	txt += "%s\n" % str(rec.get("speech_note", ""))
	if bool(rec.get("members_note", "").length() > 0):
		txt += "%s\n" % str(rec.get("members_note", ""))
	if not vp.is_empty():
		txt += "\n[b]该条目的观点（不是从照片推断的）[/b]\n"
		txt += "立场：%s ｜ 身份：%s\n" % [str(vp.get("stance", "")), str(vp.get("identity", ""))]
		txt += "%s\n" % _short(str(vp.get("summary", "")), 220)
		txt += "[color=#8fc8e8][url=vp:%s]打开完整观点卡[/url][/color]\n" % str(vp.get("id", ""))
	else:
		txt += "\n[b]该人物的观点[/b]\n"
		txt += "会议记录里只在“与会多数”里呈现该人物，没有单独的观点条目；"
		txt += "界面不把群体条目拆成个人台词，也不为个人补写立场。\n"
	var bps := _beats_for_viewpoint(str(vp.get("id", "")))
	if bps.size() > 0:
		txt += "\n[b]出现在这些段落[/b]\n%s\n" % "、".join(bps)
	txt += "\n[color=#9a8f6f]边界：照片只用于标示“谁在发言”；参会名单与发言依据一律来自 GX 史料与会议数据，照片不作为参会或表态的证据。[/color]"
	_open_overlay_tex("%s · 人物档案" % display, txt, "portrait", _portrait_tex(pid))
	if not vp.is_empty():
		viewed_viewpoints[str(vp.get("id", ""))] = true
	LearningRecord.log_event("gouba_portrait_viewed", {
		"person": pid, "viewpoint": str(vp.get("id", "")),
		"status": str(rec.get("status", "")), "beat": str((beats[current_beat] as Dictionary).get("id", "")),
		"source": "dialogue_prototype"})
	_update_status()

func _long_march_label(v: String) -> String:
	match v:
		"yes": return "是"
		"likely": return "可能在长征前后（年代为区间标注）"
		"no": return "否（其他时期，已标注）"
	return "不详"

func _beats_for_viewpoint(vid: String) -> Array:
	var out: Array = []
	if vid == "":
		return out
	for i in beats.size():
		var beat := beats[i] as Dictionary
		if vid in (beat.get("who", []) as Array):
			out.append("第 %d 段 %s" % [i + 1, str(beat.get("title", ""))])
	return out

func _close_overlay() -> void:
	overlay.visible = false
	_overlay_kind = ""

# ---------------------------------------------------------------- 快照

func select_snapshot(sid: String, log_view: bool) -> void:
	var snap := _snapshot_by_id(sid)
	if snap.is_empty():
		return
	var changed := sid != current_snapshot_id
	current_snapshot_id = sid
	var center: Array = snap.get("center", [106.56, 27.65])
	var span: Array = snap.get("span", [0.56, 0.38])
	var west := float(center[0]) - float(span[0]) * 0.5
	var east := float(center[0]) + float(span[0]) * 0.5
	var south := float(center[1]) - float(span[1]) * 0.5
	var north := float(center[1]) + float(span[1]) * 0.5
	var locs_in: Array = []
	for l in locations:
		var loc := l as Dictionary
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if lon >= west and lon <= east and lat >= south and lat <= north:
			locs_in.append(loc)
	var acts_in: Array = []
	for aid in snap.get("actions", []):
		var act := _action_by_id(str(aid))
		if not act.is_empty():
			acts_in.append(act)
	var rts_in: Array = []
	for rid in snap.get("routes", []):
		var rt := _route_by_id(str(rid))
		if not rt.is_empty():
			rts_in.append(rt)
	var river_segs: Array = river_data.get("segments", [])
	snapshot_map.call("set_snapshot", snap, locs_in, acts_in, rts_in, river_segs, albedo)
	snapshot_info.text = _snapshot_bbcode(snap)
	snapshot_info.scroll_to_line(0)
	if focus_map != null:
		focus_map.call("set_snapshot", snap, locs_in, acts_in, rts_in, river_segs, albedo)
	if focus_info != null:
		focus_info.text = _snapshot_bbcode(snap)
		focus_info.scroll_to_line(0)
	if focus_title != null:
		focus_title.text = "专注态势 · %s ｜ %s" % [str(snap.get("title", "")), str(snap.get("time_label", ""))]
	snapshot_caption.text = "底图：现代 DEM/OSM 教学底图 ｜ 兵线：区域带/示意线，非逐小时位置 ｜ %s" % str(snap.get("time_label", ""))
	for k in snapshot_tabs:
		var tb := snapshot_tabs[k] as Button
		tb.button_pressed = str(k) == sid
	viewed_snapshots[sid] = true
	if changed and log_view:
		LearningRecord.log_event("gouba_snapshot_viewed", {
			"snapshot": sid, "time": str(snap.get("time_label", "")),
			"beat": str((beats[current_beat] as Dictionary).get("id", "")),
			"source": "dialogue_prototype"})
	_update_status()

func _snapshot_bbcode(snap: Dictionary) -> String:
	var txt := "[b][font_size=16]%s[/font_size][/b]\n" % str(snap.get("title", ""))
	txt += "[color=#b9a77f]%s[/color]\n\n" % str(snap.get("time_label", ""))
	txt += "%s\n\n" % _link_locations(str(snap.get("summary", "")))
	txt += "[b]双方兵线 / 行动方向[/b]\n"
	for aid in snap.get("actions", []):
		var act := _action_by_id(str(aid))
		if act.is_empty():
			continue
		var side := "红军" if str(act.get("side", "red")) == "red" else "国民党军"
		var color := "#d45a4a" if side == "红军" else "#7fa0c0"
		txt += "[color=%s]■ %s[/color] [b]%s[/b]（%s）\n" % [
			color, side, str(act.get("title", "")), str(act.get("date_label", ""))]
		txt += "  %s\n" % str(act.get("text", ""))
		if str(act.get("certainty", "")) != "":
			txt += "  [color=#8f8468]确定性：%s ｜ %s[/color]\n" % [
				str(act.get("certainty", "")), str(act.get("ref", ""))]
	if snap.get("routes", []).size() > 0:
		txt += "[color=#8f8468]示意线："
		var notes := []
		for rid in snap.get("routes", []):
			var rt := _route_by_id(str(rid))
			if not rt.is_empty():
				notes.append("%s（%s）" % [str(rt.get("note", "")), str(rt.get("certainty", ""))])
		txt += "；".join(notes) + "[/color]\n"
	txt += "\n[b][color=#7fb0d8]当时可知[/color][/b]\n"
	for x in snap.get("known", []):
		txt += "· %s [color=#8f8468]（%s）[/color]\n" % [
			_ref_links(str((x as Dictionary).get("text", ""))), str((x as Dictionary).get("ref", ""))]
	txt += "\n[b][color=#d8a05f]尚未知[/color][/b]\n"
	for x in snap.get("unknown", []):
		txt += "· %s [color=#8f8468]（%s）[/color]\n" % [
			_ref_links(str((x as Dictionary).get("text", ""))), str((x as Dictionary).get("ref", ""))]
	txt += "\n[b][color=#9a8f6f]后世确认[/color][/b]\n"
	for x in snap.get("later", []):
		txt += "· %s [color=#8f8468]（%s）[/color]\n" % [
			_ref_links(str((x as Dictionary).get("text", ""))), str((x as Dictionary).get("ref", ""))]
	txt += "\n[color=#8f8468]%s[/color]" % str(snap.get("perspective_note", ""))
	return txt

func _ref_links(text: String) -> String:
	return text

func _on_map_location_picked(lid: String) -> void:
	_on_location_link(lid)

func _toggle_focus() -> void:
	_set_focus(not focus_snapshot)

func _open_snapshot_focus() -> void:
	_set_focus(true)

func _set_focus(on: bool) -> void:
	focus_snapshot = on
	focus_overlay.visible = on
	focus_btn.text = "返回会议" if on else "专注态势"
	LearningRecord.log_event("gouba_snapshot_focus", {"on": on, "snapshot": current_snapshot_id})
	if on:
		select_snapshot(current_snapshot_id, false)

# ---------------------------------------------------------------- 判断

func _open_judgment() -> void:
	judgment_panel.visible = true
	judgment_edit.grab_focus()

func _set_pending_stance(s: String) -> void:
	pending_stance = s
	for k in stance_buttons:
		(stance_buttons[k] as Button).button_pressed = str(k) == s
	_refresh_judgment_checklist()

func _refresh_judgment_checklist() -> void:
	if judgment_checklist == null or judgment_edit == null:
		return
	var t := judgment_edit.text.strip_edges()
	var has_stance := _normalize_stance(pending_stance) != ""
	var only := RegEx.new()
	only.compile(_STANCE_ONLY_RE)
	var body := t
	for w in ["我觉得", "我认为", "我主张", "我判断", "赞成进攻", "反对进攻", "支持进攻",
			"能打", "不能打", "可以打", "应该打", "要打", "不打", "打鼓新场", "新场"]:
		body = body.replace(w, "")
	var seps := "，,。；;！!？?\n①②③④"
	var pts := 0
	var seg := ""
	for ch in body:
		if seps.find(ch) >= 0:
			if seg.strip_edges().length() >= 4:
				pts += 1
			seg = ""
		else:
			seg += ch
	if seg.strip_edges().length() >= 4:
		pts += 1
	var has_pts := t.length() >= 8 and only.search(t) == null and pts >= 2
	var time_re := RegEx.new()
	time_re.compile(_TIME_RE)
	var has_time := time_re.search(t) != null
	var aid_re := RegEx.new()
	aid_re.compile(_AID_RE)
	var has_aid := aid_re.search(t) != null
	var all_ok := has_stance and has_pts and has_time and has_aid
	judgment_checklist.text = "自查：%s 选立场 ｜ %s 两条理由 ｜ %s 写到时间 ｜ %s 写到援军 ｜ 已写 %d/8 字" % [
		"✓" if has_stance else "○", "✓" if has_pts else "○",
		"✓" if has_time else "○", "✓" if has_aid else "○", t.length()]
	judgment_checklist.add_theme_color_override("font_color",
		Color(0.56, 0.84, 0.56) if all_ok else C_MUTED)

func _show_later() -> void:
	var snap := _snapshot_by_id(current_snapshot_id)
	if snap.is_empty():
		return
	var txt := "[b][font_size=20]历史后来[/font_size][/b]\n"
	txt += "[color=#b9a77f]%s ｜ %s[/color]\n\n" % [str(snap.get("title", "")), str(snap.get("time_label", ""))]
	var later: Array = snap.get("later", [])
	if later.is_empty():
		txt += "这一段没有额外的后世确认条目。\n"
	else:
		for x in later:
			txt += "· %s [color=#8f8468]（%s）[/color]\n" % [
				str((x as Dictionary).get("text", "")), str((x as Dictionary).get("ref", ""))]
	txt += "\n[color=#8f8468]%s[/color]" % str(snap.get("perspective_note", ""))
	_open_overlay("历史后来", txt, "later")

func _submit_judgment() -> void:
	var text := judgment_edit.text.strip_edges()
	pending_stance = _normalize_stance(pending_stance)
	if pending_stance == "":
		judgment_status.text = "请先选择立场（支持进攻 / 反对进攻 / 信息不足）。"
		return
	if text.length() < 8:
		judgment_status.text = "理由太短：至少写 8 个字。"
		return
	var problem := _judgment_problem(text)
	if problem != "":
		judgment_status.text = problem
		return
	var b := beats[current_beat] as Dictionary
	var bid := str(b.get("id", ""))
	var refs := _extract_cites(text)
	var missing := missing_edit.text.strip_edges()
	var rec := {
		"beat_id": bid, "beat_order": current_beat + 1,
		"stance": pending_stance, "stance_label": _stance_label(pending_stance),
		"text": text, "missing": missing, "refs_cited": refs,
		"time_label": str(b.get("time_label", "")),
	}
	judgments.append(rec)
	var log_text := "[%s] %s" % [_stance_label(pending_stance), text]
	if missing != "":
		log_text += " ｜ 还缺信息：" + missing
	LearningRecord.log_event("gouba_judgment", {
		"text": log_text, "chars": log_text.length(), "refs_cited": refs,
		"stance": pending_stance, "missing": missing, "beat": bid,
		"source": "dialogue_prototype"})
	judgment_status.text = "已记录第 %d 次判断：%s%s" % [
		judgments.size(), _stance_label(pending_stance),
		("；引用 " + "、".join(refs)) if refs.size() > 0 else ""]
	_update_status()
	revealed = true
	_log_reveal_once()
	if reveal_btn != null:
		reveal_btn.visible = true
	_refresh_beat_hint()
	judgment_submitted.emit(rec)
	reveal_requested.emit()

func _normalize_stance(s: String) -> String:
	match s:
		"against", "oppose", "反对", "反对进攻":
			return "oppose"
		"support", "支持", "支持进攻":
			return "support"
		"insufficient", "信息不足":
			return "insufficient"
	return s

## 判断提交门槛（与课堂口播一致）：只写“我觉得能打／不能打”不算完成；
## 理由至少两条；要提到时间（哪天到、谁先到）和援军（滇军鲁旅、周围各路敌军等）。
## 只看理由文本是否齐备，不判定立场对错。返回空串表示可以提交。
const _STANCE_ONLY_RE := "^(我)?(觉得|认为|主张|判断)?(能打|不能打|可以打|不可以打|应该打|不应该打|要打|不打|赞成|反对|支持)?(进攻)?(打鼓新场|新场)?[。！!，,、\\s]*$"
const _POINT_SPLIT_RE := "[，,。；;！!？?\\n①②③④]"
const _TIME_RE := "十二|12\\s*[日号]|\\d{1,2}\\s*[日号]|凌晨|深夜|当夜|当晚|次日|第二天|一早|天亮|白天|时间|赶到|先到|才到|来不及|路程|行程|集中"
const _AID_RE := "援军|增援|支援|跟进|鲁旅|安龚|两旅|孙渡|吴奇伟|周浑元|川军|滇军|中央军|合围|侧击|会合|各路|周围"

static func _judgment_problem(text: String) -> String:
	var t := text.strip_edges()
	var only := RegEx.new()
	only.compile(_STANCE_ONLY_RE)
	if only.search(t) != null:
		return "只写“我觉得能打”或“我觉得不能打”不算完成：请写出理由。"
	# 去掉立场说法后按标点切分，数一数有几条说得开的理由
	var body := t
	for w in ["我觉得", "我认为", "我主张", "我判断", "赞成进攻", "反对进攻", "支持进攻",
			"能打", "不能打", "可以打", "应该打", "要打", "不打", "打鼓新场", "新场"]:
		body = body.replace(w, "")
	var seps := "，,。；;！!？?\n①②③④"
	var points := 0
	var seg := ""
	for ch in body:
		if seps.find(ch) >= 0:
			if seg.strip_edges().length() >= 4:
				points += 1
			seg = ""
		else:
			seg += ch
	if seg.strip_edges().length() >= 4:
		points += 1
	if points < 2:
		return "理由只有一条：至少写两条，用“；”或换行分开。"
	var time_re := RegEx.new()
	time_re.compile(_TIME_RE)
	if time_re.search(t) == null:
		return "还没写到时间：红军主力什么时候能到？滇军鲁旅什么时候能到新场？"
	var aid_re := RegEx.new()
	aid_re.compile(_AID_RE)
	if aid_re.search(t) == null:
		return "还没写到援军：如滇军鲁旅、安龚两旅，或周围还有哪些敌军。"
	return ""

func _stance_label(s: String) -> String:
	match s:
		"support": return "支持进攻"
		"oppose": return "反对进攻"
		"insufficient": return "信息不足"
	return "未选择"

# ---------------------------------------------------------------- 输入与自动化

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ESCAPE:
			if overlay.visible:
				_close_overlay()
			elif focus_snapshot:
				_set_focus(false)
			else:
				exit_requested.emit()
			return
		if overlay.visible:
			return
		if k == KEY_LEFT:
			_prev_beat()
		elif k == KEY_RIGHT:
			_next_beat()
		elif k == KEY_F:
			_toggle_focus()
		elif k >= KEY_1 and k <= KEY_9:
			set_beat(k - KEY_1)
		elif k == KEY_E:
			_open_speaker_viewpoint()
		elif k == KEY_J:
			_open_judgment()

func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _center(c: Control, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if c == null:
		return fallback
	var r := c.get_global_rect()
	if r.size.x < 2.0 or r.size.y < 2.0:
		return fallback if fallback != Vector2.ZERO else Vector2(800, 450)
	return r.position + r.size * 0.5

func _shot(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("[PSHOT] skip (headless) ", path)
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("[PSHOT] ", path)

func _short(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"

# ---------------------------------------------------------------- 自动验收

func _run_prototest() -> void:
	await _frames(6)
	var fails: Array = []
	var checks := {}
	checks["beats_9"] = beats.size() == 9
	checks["snapshots_4"] = snapshots.size() >= 4
	checks["viewpoints_6"] = viewpoints.size() == 6
	checks["evidence_6"] = evidence_items.size() >= 6
	var layers_ok := true
	var refs_ok := true
	for s in snapshots:
		var snap := s as Dictionary
		if (snap.get("known", []) as Array).is_empty() \
				or (snap.get("unknown", []) as Array).is_empty() \
				or (snap.get("later", []) as Array).is_empty():
			layers_ok = false
		# 每个快照至少有一条可直接打开原文的史料；其余 GX 编号作为出处注记保留。
		var resolved := false
		for tag in snap.get("source_refs", []):
			if not _evidence_by_tag(str(tag)).is_empty():
				resolved = true
		if not resolved:
			refs_ok = false
	checks["snapshot_layers"] = layers_ok
	checks["snapshot_refs"] = refs_ok
	var map_ok := true
	for b in beats:
		var bid := str((b as Dictionary).get("id", ""))
		var sid := str(beat_snapshot_map.get(bid, ""))
		if sid == "" or _snapshot_by_id(sid).is_empty():
			map_ok = false
	checks["beat_snapshot_map"] = map_ok
	checks["figure_cards"] = figure_buttons.size() == 6
	checks["portraits_6"] = portrait_persons.size() == 6
	var assets_ok := true
	for p in portrait_persons + portrait_groups:
		var prec := p as Dictionary
		if not ResourceLoader.exists(str(prec.get("asset", ""))):
			assets_ok = false
	checks["portrait_assets"] = assets_ok
	var pmap_ok := true
	for v in viewpoints:
		var vid0 := str((v as Dictionary).get("id", ""))
		var pid0 := _person_for_viewpoint(vid0)
		if pid0 == "" or _portrait_tex(pid0) == null:
			pmap_ok = false
	checks["portrait_map"] = pmap_ok
	checks["snapshot_map"] = snapshot_map != null
	checks["default_snapshot"] = current_snapshot_id != ""
	# 状态连续性：Beat→快照→Beat，快照切换不改变 Beat
	set_beat(3)
	var b0 := current_beat
	select_snapshot("dagu_xinchang", true)
	var b1 := current_beat
	select_snapshot("gouba", true)
	var b2 := current_beat
	set_beat(4)
	var b3 := current_beat
	checks["state_continuity"] = b0 == 3 and b1 == b0 and b2 == b0 and b3 == 4
	# 当前发言者与肖像同步（B4 首位发言者为毛泽东）
	set_beat(3)
	var who4: Array = (beats[3] as Dictionary).get("who", [])
	var expect_pid := _person_for_viewpoint(str(who4[0])) if who4.size() > 0 else ""
	var expect_name := str(_portrait_by_id(expect_pid).get("display", "")) if expect_pid != "" else ""
	checks["speaker_sync"] = speaker_person_id == expect_pid \
		and speaker_name.text == expect_name and center_speaker_label.text.find(expect_name) >= 0
	# 人物档案：朱德为 1955 年照片，档案必须自己写明年份与“非长征时期”
	_open_portrait("zhu")
	var penc_ok := overlay.visible and _overlay_kind == "portrait" and overlay_image.visible \
		and overlay_text.text.find("1955") >= 0 and overlay_text.text.find("非长征时期") >= 0
	_close_overlay()
	checks["portrait_archive"] = penc_ok
	# 史料依据面板默认收起，展开后可见原文按钮
	set_beat(0)
	var ev_closed := not evidence_panel.visible
	_toggle_evidence_panel()
	var ev_panel_open := evidence_panel.visible and evidence_row.get_child_count() > 0
	_toggle_evidence_panel()
	checks["evidence_panel"] = ev_closed and ev_panel_open and not evidence_panel.visible
	# 判断记录（仅用于自检，写入 LearningRecord）
	set_beat(4)
	_set_pending_stance("oppose")
	judgment_edit.text = "反对进攻：滇军可能先到新场，红军主力十二日才能集中（GX-07/GX-10）。"
	missing_edit.text = "滇军鲁旅的精确到达时间"
	_submit_judgment()
	var last_j := _last_judgment_for("B5")
	checks["judgment_record"] = not last_j.is_empty() and (last_j.get("refs_cited", []) as Array).size() == 2
	# 提交门槛（与课堂口播一致）：只写能打／不能打不算完成；至少两条理由；要写到时间和援军
	var rule_cases := [
		["我觉得不能打新场。", "stance"], ["我觉得能打！！！", "stance"], ["不打。", "stance"],
		["敌人太多。", "points"],
		["敌人十二号才到；新场只有黔军。", "aid"],
		["支持进攻：新场驻黔军，似可乘遵义战役之余威歼敌（GX-04）。", "time"],
		["反对进攻：滇军鲁旅可能先到新场，红军主力十二日才能集中（GX-07/GX-10）。", "ok"],
		["打；滇军增援十二号到；红军来不及集中", "ok"],
	]
	var rule_ok := true
	for rc in rule_cases:
		var got := _judgment_problem(str(rc[0]))
		var kind := "ok"
		if got.find("不算完成") >= 0:
			kind = "stance"
		elif got.find("至少写两条") >= 0:
			kind = "points"
		elif got.find("时间") >= 0:
			kind = "time"
		elif got.find("援军") >= 0:
			kind = "aid"
		if kind != str(rc[1]):
			rule_ok = false
			print("[PROTOTEST] 判断门槛不符：期望 %s，实际 %s ｜ %s" % [str(rc[1]), kind, str(rc[0])])
	checks["judgment_rule"] = rule_ok
	# 观点/史料打开路径
	_show_viewpoint("VP-M")
	var vp_open := overlay.visible and _overlay_kind == "viewpoint"
	_close_overlay()
	_show_evidence("GX-04")
	var ev_open := overlay.visible and _overlay_kind == "evidence"
	_close_overlay()
	checks["viewpoint_overlay"] = vp_open
	checks["evidence_overlay"] = ev_open
	_show_evidence("GX-10")
	var refnote_ok := overlay.visible and _overlay_kind == "refnote"
	_close_overlay()
	checks["unresolved_ref_note"] = refnote_ok
	# 地名联动按钮（Beat B4 文本含“打鼓新场”）
	set_beat(3)
	var loc_row_ok := location_buttons.has("dagu_xinchang")
	_on_location_link("dagu_xinchang")
	checks["location_link"] = loc_row_ok and current_snapshot_id == "dagu_xinchang"
	# 专注态势往返不改变 Beat
	var b4 := current_beat
	_set_focus(true)
	var b5 := current_beat
	var focus_vis := focus_overlay.visible
	_set_focus(false)
	var b6 := current_beat
	checks["focus_roundtrip"] = b4 == b5 and b5 == b6 and not focus_snapshot and focus_vis
	# 学习记录导出：追加字段存在，且保留既有 V05/V07 字段
	var w := LearningRecord.build_gouba_walkthrough()
	checks["learning_export"] = w.has("snapshots_viewed") and w.has("judgment_sequence") \
		and (w.get("judgment_sequence", []) as Array).size() >= 1 \
		and w.has("judgment") and w.has("stages_viewed")
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var result := "PASS" if fails.is_empty() else "FAIL"
	print("[PROTOTEST] checks=", checks)
	print("PROTOTEST_%s" % result)
	DirAccess.make_dir_recursive_absolute("E:/ZCODE/work/GOUBA_DIALOGUE")
	var f := FileAccess.open("E:/ZCODE/work/GOUBA_DIALOGUE/prototest.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"generated": Time.get_datetime_string_from_system(false, true),
			"checks": checks, "result": result,
			"beats": beats.size(), "snapshots": snapshots.size(),
			"viewpoints": viewpoints.size(), "evidence": evidence_items.size(),
		}, "  "))
		f.close()
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 截图/演示

func _run_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await _frames(8)
	set_beat(0)
	await _frames(3)
	await _shot(dir + "/00_beat1_lubanchang.png")
	set_beat(2)
	await _frames(3)
	await _shot(dir + "/00b_beat3_gouba.png")
	set_beat(3)
	await _frames(3)
	await _shot(dir + "/01_meeting_beat4.png")
	_show_viewpoint("VP-M")
	await _frames(3)
	await _shot(dir + "/02_viewpoint_mao.png")
	_close_overlay()
	_open_portrait("zhu")
	await _frames(3)
	await _shot(dir + "/02b_portrait_zhu_1955.png")
	_close_overlay()
	_toggle_evidence_panel()
	await _frames(3)
	await _shot(dir + "/02c_evidence_panel_open.png")
	_toggle_evidence_panel()
	select_snapshot("dagu_xinchang", true)
	await _frames(3)
	await _shot(dir + "/03_snapshot_dagu.png")
	_set_focus(true)
	await _frames(4)
	await _shot(dir + "/04_snapshot_focus.png")
	_set_focus(false)
	set_beat(4)
	await _frames(3)
	_set_pending_stance("oppose")
	judgment_edit.text = "反对进攻：滇军可能先到新场，红军主力十二日才能集中（GX-07/GX-10）。"
	missing_edit.text = "滇军鲁旅的精确到达时间"
	await _shot(dir + "/05_judgment.png")
	_submit_judgment()
	await _frames(2)
	await _shot(dir + "/06_judgment_recorded.png")
	set_beat(8)
	select_snapshot("maotai", true)
	await _frames(3)
	await _shot(dir + "/07_beat9_maotai.png")
	_set_focus(true)
	await _frames(4)
	await _shot(dir + "/08_maotai_focus.png")
	_set_focus(false)
	await _frames(2)
	await _shot(dir + "/09_back_meeting.png")
	set_beat(0)
	select_snapshot("lubanchang", true)
	await _frames(3)
	await _shot(dir + "/10_snapshot_lubanchang.png")
	set_beat(2)
	select_snapshot("gouba", true)
	await _frames(3)
	await _shot(dir + "/11_snapshot_gouba.png")
	get_tree().quit(0)

func _setup_demo() -> void:
	await _frames(4)
	_demo = true
	_demo_cursor = Control.new()
	_demo_cursor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_demo_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_demo_cursor.draw.connect(_draw_demo_cursor)
	add_child(_demo_cursor)
	_demo_cursor_visible = true
	# 演示脚本：以帧号驱动，配合 --write-movie --fixed-fps 30 输出连续录像。
	# 这是引擎输入注入的界面演示，不是真人操作录像。
	_demo_actions = [
		{"frame": 45, "pos": func() -> Vector2: return _center(step_buttons[3] as Control),
			"act": func() -> void: set_beat(3)},
		{"frame": 105, "pos": func() -> Vector2: return _center(person_tiles["mao"] as Control),
			"act": func() -> void: _open_portrait("mao")},
		{"frame": 195, "pos": func() -> Vector2: return _center(overlay_close, Vector2(1185, 170)),
			"act": func() -> void: _close_overlay()},
		{"frame": 245, "pos": func() -> Vector2: return _center(evidence_toggle),
			"act": func() -> void: _toggle_evidence_panel()},
		{"frame": 305, "pos": func() -> Vector2: return _center(evidence_toggle),
			"act": func() -> void: _toggle_evidence_panel()},
		{"frame": 355, "pos": func() -> Vector2: return _center(location_buttons.get("dagu_xinchang", snapshot_tabs["dagu_xinchang"]) as Control),
			"act": func() -> void: _on_location_link("dagu_xinchang")},
		{"frame": 415, "pos": func() -> Vector2: return _center(focus_btn),
			"act": func() -> void: _set_focus(true)},
		{"frame": 535, "pos": func() -> Vector2: return Vector2(1520, 36),
			"act": func() -> void: _set_focus(false)},
		{"frame": 595, "pos": func() -> Vector2: return _center(step_buttons[4] as Control),
			"act": func() -> void: set_beat(4)},
		{"frame": 655, "pos": func() -> Vector2: return _center(stance_buttons["support"] as Control),
			"act": func() -> void:
				_set_pending_stance("support")
				judgment_edit.text = "支持进攻：新场驻黔军，似可乘遵义战役之余威歼敌；但要防滇军鲁旅先到（GX-04）。"
				missing_edit.text = "滇军到达新场的准确时间"},
		{"frame": 730, "pos": func() -> Vector2: return _center(judgment_submit_btn),
			"act": func() -> void: _submit_judgment()},
		{"frame": 820, "pos": func() -> Vector2: return _center(step_buttons[8] as Control),
			"act": func() -> void: set_beat(8)},
		{"frame": 865, "pos": func() -> Vector2: return _center(location_buttons.get("lubanchang", snapshot_tabs["lubanchang"]) as Control),
			"act": func() -> void: _on_location_link("lubanchang")},
		{"frame": 915, "pos": func() -> Vector2: return _center(location_buttons.get("maotai", snapshot_tabs["maotai"]) as Control),
			"act": func() -> void: _on_location_link("maotai")},
		{"frame": 970, "pos": func() -> Vector2: return _center(focus_btn),
			"act": func() -> void: _set_focus(true)},
		{"frame": 1090, "pos": func() -> Vector2: return Vector2(1520, 36),
			"act": func() -> void: _set_focus(false)},
		{"frame": 1150, "pos": func() -> Vector2: return _center(stance_buttons["oppose"] as Control),
			"act": func() -> void:
				_set_pending_stance("oppose")
				judgment_edit.text = "会后修正：3/11 指令确认滇军鲁旅十二号可到新场，进攻已失时机（GX-07）。"
				missing_edit.text = "蒋介石在黔全部兵力的合围进度"},
		{"frame": 1225, "pos": func() -> Vector2: return _center(judgment_submit_btn),
			"act": func() -> void: _submit_judgment()},
	]
	_demo_cursor_target = _center(step_buttons[3] as Control)

func _process(_delta: float) -> void:
	if not _demo:
		return
	_demo_frame += 1
	# 光标向下一动作位置移动
	var next_action: Dictionary = {}
	for a in _demo_actions:
		if int((a as Dictionary).get("frame", 0)) > _demo_frame:
			next_action = a as Dictionary
			break
	if not next_action.is_empty():
		var p: Variant = next_action.get("pos", _demo_cursor_target)
		if p is Callable:
			_demo_cursor_target = (p as Callable).call()
		else:
			_demo_cursor_target = p
	_demo_cursor_pos = _demo_cursor_pos.lerp(_demo_cursor_target, 0.12)
	if _demo_cursor != null:
		_demo_cursor.queue_redraw()
	for a2 in _demo_actions:
		if int((a2 as Dictionary).get("frame", -1)) == _demo_frame:
			var act: Callable = a2.get("act", Callable())
			if act.is_valid():
				act.call()
	if _demo_frame == 1300:
		get_tree().quit(0)

func _draw_demo_cursor() -> void:
	if not _demo_cursor_visible or _demo_cursor == null:
		return
	var p := _demo_cursor_pos
	_demo_cursor.draw_circle(p, 7.0, Color(0.95, 0.78, 0.32, 0.95))
	_demo_cursor.draw_arc(p, 11.0, 0, TAU, 24, Color(1.0, 0.92, 0.72, 0.8), 2.0)
	var click_age := 0
	for a in _demo_actions:
		var f := int((a as Dictionary).get("frame", -1))
		if f <= _demo_frame and _demo_frame - f < 8:
			click_age = _demo_frame - f
	if click_age >= 0 and click_age < 8:
		_demo_cursor.draw_arc(p, 11.0 + float(click_age) * 2.0, 0, TAU, 24,
			Color(1.0, 0.85, 0.45, 1.0 - float(click_age) / 8.0), 2.0)