extends Control
## hub.gd —— 《折叠的山河》统一入口
##
## 一个桌面包内提供四条入口 + 一条「整部作品 VR」通道：
##   1. 完整课程：研究教室（主工程 r9 路径）
##   2. 90 周年切片：8 章 / 约 25 分钟
##   3. 苟坝会议：之前设计的会议推演 UI（逐拍发言记录 + 立场判断 + 四张态势快照），
##      其中的「进入堂屋漫游 (3D)」按钮再进 1:1 堂屋（参观模式 visit_only）
##   4. 纪念稿：不依赖讲解的自主阅读版
##   VR 全作品：整间研究室进入 VR（research_room_xr）。有 OpenXR 运行时/头显即双眼立体 VR；
##       没有头显时退到「桌面模拟头显视野」（世界空间课程板 + 鼠标转头 / W/S 走动 / Q/E 转身），
##       覆盖整部作品而不是单个堂屋场景。
##
## 切片和完整课程仍是各自独立的场景，入口只负责选择，不把两套状态混在一起。
## 多主机课堂：入口页连上教师端即把状态记为「作品入口」，收到教师 state 自动进入对应场景
## （完整课程/苟坝会议/纪念切片）并跟随后续状态；学生按 F10/Esc 主动回入口那一次不弹回。

const BODY_FONT := preload("res://assets/fonts/SourceHanSansCN-Regular.otf")
const TITLE_FONT := preload("res://assets/fonts/NotoSerifSC-VF.ttf")
const MEMORIAL_PATH := "res://data/memorial/memorial.txt"

const C_BG := Color("#080d10")
const C_PANEL := Color("#10181d")
const C_PANEL_2 := Color("#141f25")
const C_INK := Color("#ece5d8")
const C_MUTED := Color("#9e9484")
const C_GOLD := Color("#d2aa63")
const C_LINE := Color("#2c3b42")

var _c_bg := C_BG
var _c_panel := C_PANEL
var _c_panel_2 := C_PANEL_2
var _c_ink := C_INK
var _c_muted := C_MUTED
var _c_gold := C_GOLD
var _c_line := C_LINE
var _c_primary_fg := C_BG
var _is_maoxuan := false

var _main_root: VBoxContainer
var _reader_layer: Control
var _reader_text: RichTextLabel
var _full_button: Button
var _slice_button: Button
var _meeting_button: Button
var _vr_button: Button
var _reader_button: Button
var _hubtest := false
var _route := ""
## 教师端状态自动跟随（多主机课堂）：入口页连上教师端后，收到 state 就自动进入对应场景，
## 并把「作品入口」状态回传给教师主机表；从场景里主动回入口（F10/Esc）那一次不弹回去。
var _entering := false


func _apply_edition_palette() -> void:
	var ed := get_node_or_null("/root/Edition")
	_is_maoxuan = ed != null and bool(ed.call("is_maoxuan"))
	if _is_maoxuan:
		_c_bg = Color("#efe5d1")
		_c_panel = Color("#fbf5e8")
		_c_panel_2 = Color("#f6efdf")
		_c_ink = Color("#201a14")
		_c_muted = Color("#594b3d")
		_c_gold = Color("#9c3125")
		_c_line = Color("#c4b095")
		_c_primary_fg = Color("#fff5e8")
	else:
		_c_bg = C_BG
		_c_panel = C_PANEL
		_c_panel_2 = C_PANEL_2
		_c_ink = C_INK
		_c_muted = C_MUTED
		_c_gold = C_GOLD
		_c_line = C_LINE
		_c_primary_fg = C_BG


func _ready() -> void:
	_apply_edition_palette()
	var ed := get_node_or_null("/root/Edition")
	get_window().title = str(ed.call("window_title", "入口")) if (ed != null and ed.has_method("window_title")) else "折叠的山河 · 入口"
	# 从研究室/堂屋按 F10 返回时，3D 环视可能把鼠标锁在 CAPTURED，入口页必须恢复可见鼠标。
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var came_back := false
	if AppNav != null:
		# 回到入口即结束上一次「VR 全作品」请求，避免之后点完整课程仍带着 XR 标志。
		AppNav.vr_requested = false
		came_back = bool(AppNav.hub_back_suppress)
		AppNav.hub_back_suppress = false
	_parse_args()
	_build_ui()
	if _hubtest:
		call_deferred("_run_hubtest")
		return
	if not _route.is_empty():
		call_deferred("_run_route")
		return
	if TeachingSession != null:
		TeachingSession.state_changed.connect(_on_teacher_state)
		TeachingSession.connection_changed.connect(_on_teacher_conn)
		if TeachingSession.is_connected_to_teacher():
			_report_hub_status()
		# 老师可能先发布、主机后开机：TeachingSession 已缓存最后一帧状态，直接跟随进入；
		# 但学生主动回入口（F10/Esc）那一次不拉回去，等教师发来新状态再进。
		if not came_back and not TeachingSession.state.is_empty():
			call_deferred("_follow_teacher_state", TeachingSession.state)


func _on_teacher_conn(ok: bool) -> void:
	if ok:
		_report_hub_status()


func _on_teacher_state(s: Dictionary) -> void:
	if _entering:
		return
	_follow_teacher_state(s)


## 把入口页状态回传教师主机表：learning_mode=free_browse + scene=entrance → 教师页显示「作品入口」。
func _report_hub_status() -> void:
	if TeachingSession == null or not TeachingSession.is_connected_to_teacher():
		return
	TeachingSession.report_status({
		"student_id": "local",
		"scene": "entrance",
		"scene_mode": "hub",
		"learning_mode": "free_browse",
		"gouba_revealed": false,
		"ts": int(Time.get_unix_time_from_system()),
	})


func _follow_teacher_state(s: Dictionary) -> void:
	if _entering:
		return
	# --hubtest / --hubroute=… 是自动化探针入口：教师端服务若正开着并缓存了上一帧状态，
	# 不能让它把探针从指定路线里拽走（真实用户不带这些参数，照常跟随教师端）。
	if _hubtest or not _route.is_empty():
		return
	var scene_mode := str(s.get("scene_mode", "research_room"))
	var chapter := str(s.get("chapter_id", ""))
	var target := "res://scenes/experience/research_room.tscn"
	var label := "完整课程"
	if scene_mode == "anniversary":
		target = "res://scenes/experience/anniversary_slice.tscn"
		label = "90 周年切片"
	elif scene_mode == "meeting" and chapter == "N4_gouba":
		label = "完整课程 · 苟坝会议"
	# research_room / meeting 都进完整课程：研究室 _on_started 会按缓存的 state 应用章节、桌 A/B，
	# scene_mode=meeting 时直接进苟坝会议；切片场景也会自己读缓存 state 翻到对应章。
	_entering = true
	print("[HUB] 教师端状态到达 → 自动进入%s（chapter=%s scene=%s rev=%d）" % [
		label, chapter, scene_mode, int(s.get("revision", -1))])
	get_tree().change_scene_to_file.call_deferred(target)


func _process(_delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--hubtest":
			_hubtest = true
		elif a.begins_with("--hubroute="):
			_route = a.get_slice("=", 1)


func _run_route() -> void:
	match _route:
		"course":
			_on_full_course()
		"slice":
			_on_slice()
		"meeting":
			_on_meeting()
		"vr":
			_on_vr_whole()
		"reader":
			_on_reader()
		_:
			push_warning("[HUB] 未知入口：%s" % _route)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = _c_bg
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var top_wash := ColorRect.new()
	top_wash.color = Color(0.61, 0.19, 0.15, 0.08) if _is_maoxuan else Color(0.10, 0.16, 0.18, 0.32)
	top_wash.anchor_right = 1.0
	top_wash.anchor_bottom = 0.30
	top_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_wash)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	center.add_child(margin)

	_main_root = VBoxContainer.new()
	_main_root.custom_minimum_size = Vector2(1000, 0)
	_main_root.add_theme_constant_override("separation", 16)
	_main_root.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(_main_root)

	var kicker_txt := "毛选讲课版  ·  七讲原文讲读与历史对照" if _is_maoxuan else "正常讲座版  ·  长征胜利九十周年纪念"
	var kicker := _label(kicker_txt, 14, _c_gold)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(kicker)

	var title := _label("折叠的山河", 72, _c_ink, TITLE_FONT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(title)

	var sub_txt := "七讲原文讲读 · 四渡赤水历史对照" if _is_maoxuan else "一封电报与一条河"
	var subtitle := _label(sub_txt, 27, _c_gold, TITLE_FONT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(subtitle)

	var desc_txt := "毛选讲课版：进入七讲原文讲读与史实对照，也可以看 25 分钟切片、苟坝会议发言记录、纪念稿，或整部作品进 VR。" if _is_maoxuan else "正常讲座版：同一部作品，四种走法——完整课程、25 分钟切片、苟坝会议推演（发言记录），或者先读纪念稿；也可以整部作品进 VR。"
	var desc := _label(desc_txt, 16, _c_muted)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(820, 0)
	_main_root.add_child(desc)

	_main_root.add_child(_spacer(8))

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 16)
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_root.add_child(cards)

	if _is_maoxuan:
		cards.add_child(_card(
			"七讲讲读",
			"毛选讲读室",
			"七讲原文讲读、读思题、批注任务与四渡赤水史实对照；结合地图、白模地形与苟坝会议理解实事求是。",
			"进入讲读室  →",
			true,
			_on_full_course,
			true,
			"full",
		))
	else:
		cards.add_child(_card(
			"完整课程",
			"历史研究室",
			"在历史研究室里走完七个阶段：读图、看地形、读史料、写判断、揭示历史后来。",
			"进入完整课程  →",
			false,
			_on_full_course,
			true,
			"full",
		))
	cards.add_child(_card(
		"90 周年",
		"25 分钟切片",
		"8 章，从湘江到皎平渡。片头进入，适合一节课或自主观看。",
		"进入纪念切片  →",
		not _is_maoxuan,
		_on_slice,
		false,
		"slice",
	))
	cards.add_child(_card(
		"苟坝会议",
		"发言记录与推演",
		"苟坝会议发言记录：六人依次发言的会议记录、立场判断、四张态势快照；还能进 1:1 堂屋漫游。",
		"进入苟坝会议  →",
		false,
		_on_meeting,
		false,
		"meeting",
	))
	cards.add_child(_card(
		"自主阅读",
		"四渡赤水纪念稿",
		"不依赖老师讲解，8 节读完四渡赤水；含史料口径差异说明。",
		"阅读纪念稿  →",
		false,
		_on_reader,
		true,
		"reader",
	))

	_main_root.add_child(_spacer(6))
	_main_root.add_child(_build_vr_strip())

	_main_root.add_child(_spacer(4))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	_main_root.add_child(footer)
	var foot_left := _label("桌面键鼠  ·  F11 全屏  ·  进入后按 F10 返回入口  ·  VR 全作品：有 OpenXR 头显直连，无头显时是单眼模拟演示视野（不是真立体 VR）", 12, _c_muted)
	foot_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(foot_left)
	var quit_btn := _small_button("退出")
	quit_btn.pressed.connect(func(): get_tree().quit())
	footer.add_child(quit_btn)

	_build_reader()


## 整部作品的 VR 通道：放在四张卡片下面的一条横幅，不再占一张卡片。
func _build_vr_strip() -> PanelContainer:
	var strip := PanelContainer.new()
	strip.name = "VRWholeStrip"
	strip.custom_minimum_size = Vector2(1000, 0)
	strip.add_theme_stylebox_override("panel", _panel_style(_c_panel_2, _c_gold))

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 18)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 10)
	strip.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	pad.add_child(row)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)
	col.add_child(_label("VR  ·  整部作品（不是单个场景）", 12, _c_gold))
	var body := _label("整间研究室进入 VR：世界空间课程板可逐阶段翻看、查桌 A 地图、展开桌 B 三维山河、进入苟坝会议。有 OpenXR 头显时双眼立体；无头显时进入单眼模拟演示视野，不是真立体 VR（鼠标转头 · 准星对准后左键/空格点击 · Tab/K 开合课程板 · Q/E 转 30° · W/S 走动 · Esc 退出）。", 13, _c_muted)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(body)

	var btn := _button("进入 VR · 全作品  →", false)
	btn.custom_minimum_size = Vector2(210, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.pressed.connect(_on_vr_whole)
	row.add_child(btn)
	_vr_button = btn
	return strip


func _build_reader() -> void:
	_reader_layer = Control.new()
	_reader_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reader_layer.visible = false
	add_child(_reader_layer)

	var bg := ColorRect.new()
	bg.color = Color("#efe5d1") if _is_maoxuan else Color("#070b0e")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reader_layer.add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	_reader_layer.add_child(margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(_c_panel, _c_line))
	margin.add_child(panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	pad.add_child(box)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 14)
	box.add_child(bar)

	var back := _small_button("← 返回入口")
	back.pressed.connect(_close_reader)
	bar.add_child(back)

	var heading := _label("纪念稿  ·  四渡赤水", 20, _c_ink, TITLE_FONT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(heading)
	var hint := _label("滚轮阅读  ·  Esc 返回", 12, _c_muted)
	bar.add_child(hint)

	var scroll := RichTextLabel.new()
	scroll.bbcode_enabled = true
	scroll.fit_content = false
	scroll.scroll_active = true
	scroll.scroll_following = false
	scroll.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.add_theme_font_override("normal_font", BODY_FONT)
	scroll.add_theme_font_override("bold_font", TITLE_FONT)
	scroll.add_theme_font_override("italics_font", TITLE_FONT)
	scroll.add_theme_font_size_override("normal_font_size", 17)
	scroll.add_theme_color_override("default_color", _c_ink)
	scroll.add_theme_constant_override("line_separation", 6)
	box.add_child(scroll)

	_reader_text = scroll


func _card(kicker_text: String, title_text: String, body_text: String, button_text: String,
		primary: bool, callback: Callable, outlined: bool, slot: String = "") -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(280, 270)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(_c_panel_2, _c_line))

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 20)
	pad.add_theme_constant_override("margin_right", 20)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var kicker := _label(kicker_text, 12, _c_gold)
	box.add_child(kicker)
	var title := _label(title_text, 25, _c_ink, TITLE_FONT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var desc := _label(body_text, 14, _c_muted)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(desc)

	var btn := _button(button_text, primary)
	btn.pressed.connect(callback)
	box.add_child(btn)
	if slot == "full" or title_text == "历史研究室" or title_text == "毛选讲读室":
		_full_button = btn
	elif slot == "slice" or title_text == "25 分钟切片":
		_slice_button = btn
	elif slot == "meeting" or title_text == "发言记录与推演":
		_meeting_button = btn
	elif slot == "reader" or title_text == "四渡赤水纪念稿":
		_reader_button = btn
	if outlined:
		# 标记式参数只为保留三种入口的扩展位；按钮样式由 primary 决定。
		btn.set_meta("outlined", true)
	return panel


func _label(text: String, size: int, color: Color, font: Font = BODY_FONT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _spacer(height: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	return c


func _panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 1
	s.content_margin_right = 1
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	return s


func _button_style(bg: Color, border: Color, text: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 44)
	b.add_theme_font_override("font", BODY_FONT)
	b.add_theme_font_size_override("font_size", 15)
	var fg := _c_primary_fg if primary else _c_ink
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", _c_primary_fg if primary else _c_gold)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	if primary:
		var hover_bg := Color("#b03a2c") if _is_maoxuan else Color("#e0bd7a")
		var press_bg := Color("#83251b") if _is_maoxuan else Color("#b99350")
		b.add_theme_stylebox_override("normal", _button_style(_c_gold, _c_gold, _c_primary_fg))
		b.add_theme_stylebox_override("hover", _button_style(hover_bg, hover_bg, _c_primary_fg))
		b.add_theme_stylebox_override("pressed", _button_style(press_bg, press_bg, _c_primary_fg))
	else:
		var press_bg2 := Color("#ecdfc8") if _is_maoxuan else Color("#0c1317")
		b.add_theme_stylebox_override("normal", _button_style(_c_panel, _c_line, _c_ink))
		b.add_theme_stylebox_override("hover", _button_style(_c_panel_2, _c_gold, _c_gold))
		b.add_theme_stylebox_override("pressed", _button_style(press_bg2, _c_gold, _c_gold))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _small_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", BODY_FONT)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", _c_muted)
	b.add_theme_color_override("font_hover_color", _c_gold)
	b.add_theme_stylebox_override("normal", _button_style(Color(0, 0, 0, 0), _c_line, _c_muted))
	b.add_theme_stylebox_override("hover", _button_style(_c_panel_2, _c_gold, _c_gold))
	b.add_theme_stylebox_override("pressed", _button_style(_c_panel, _c_gold, _c_gold))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.custom_minimum_size = Vector2(86, 30)
	return b


func _on_full_course() -> void:
	get_tree().change_scene_to_file("res://scenes/experience/research_room.tscn")


func _on_slice() -> void:
	get_tree().change_scene_to_file("res://scenes/experience/anniversary_slice.tscn")


func _on_meeting() -> void:
	get_tree().change_scene_to_file("res://scenes/experience/gouba_meeting_entry.tscn")


func _on_vr_whole() -> void:
	# 整部作品进 VR：进 XR 版研究室（research_room_xr → research_room + XRFallback）。
	# main.gd 的 _detect_mode 会读 AppNav.vr_requested 去尝试 OpenXR；
	# 没有运行时/头显时 XRFallback 接管为「桌面模拟头显视野」，不是单场景堂屋。
	if AppNav != null:
		AppNav.vr_requested = true
	get_tree().change_scene_to_file("res://scenes/xr/research_room_xr.tscn")


func _on_reader() -> void:
	var f := FileAccess.open(MEMORIAL_PATH, FileAccess.READ)
	if f == null:
		_reader_text.text = "纪念稿文件未找到。"
	else:
		_reader_text.text = f.get_as_text()
	_reader_layer.visible = true
	_main_root.visible = false
	_reader_text.scroll_to_line(0)


func _close_reader() -> void:
	_reader_layer.visible = false
	_main_root.visible = true
	if _reader_button != null:
		_reader_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and _reader_layer != null and _reader_layer.visible:
			_close_reader()
			get_viewport().set_input_as_handled()


func _run_hubtest() -> void:
	await get_tree().process_frame
	_on_reader()
	await get_tree().process_frame
	await get_tree().process_frame
	var chars := 0
	if _reader_text != null:
		chars = _reader_text.get_total_character_count()
	_close_reader()
	var ok := _full_button != null and _slice_button != null and _meeting_button != null \
		and _vr_button != null and _reader_button != null and chars > 500
	print("[HUB] %s：完整课程=%s / 切片=%s / 苟坝会议=%s / 纪念稿=%s / VR全作品=%s / 文本=%d" % [
		"PASS" if ok else "FAIL",
		str(_full_button != null), str(_slice_button != null), str(_meeting_button != null),
		str(_reader_button != null), str(_vr_button != null), chars,
	])
	get_tree().quit(0 if ok else 1)
