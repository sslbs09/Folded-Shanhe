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


func _ready() -> void:
	get_window().title = "折叠的山河 · 入口"
	# 从研究室/堂屋按 F10 返回时，3D 环视可能把鼠标锁在 CAPTURED，入口页必须恢复可见鼠标。
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if AppNav != null:
		# 回到入口即结束上一次「VR 全作品」请求，避免之后点完整课程仍带着 XR 标志。
		AppNav.vr_requested = false
	_parse_args()
	_build_ui()
	if _hubtest:
		call_deferred("_run_hubtest")
	elif not _route.is_empty():
		call_deferred("_run_route")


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
	bg.color = C_BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var top_wash := ColorRect.new()
	top_wash.color = Color(0.10, 0.16, 0.18, 0.32)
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

	var kicker := _label("长征胜利九十周年  ·  纪念切片", 14, C_GOLD)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(kicker)

	var title := _label("折叠的山河", 72, C_INK, TITLE_FONT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(title)

	var subtitle := _label("一封电报与一条河", 27, C_GOLD, TITLE_FONT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_main_root.add_child(subtitle)

	var desc := _label("同一部作品，四种走法：完整课程、25 分钟切片、苟坝会议推演（发言记录），或者先读纪念稿；也可以整部作品进 VR。", 16, C_MUTED)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(820, 0)
	_main_root.add_child(desc)

	_main_root.add_child(_spacer(8))

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 16)
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_root.add_child(cards)

	cards.add_child(_card(
		"完整课程",
		"历史研究室",
		"从第一关完整走完，保留主工程的地图、档案卡、教师端与学习记录。",
		"进入完整课程  →",
		false,
		_on_full_course,
		true,
	))
	cards.add_child(_card(
		"90 周年",
		"25 分钟切片",
		"8 章，从湘江到皎平渡。片头进入，适合一节课或自主观看。",
		"进入纪念切片  →",
		true,
		_on_slice,
		false,
	))
	cards.add_child(_card(
		"苟坝会议",
		"发言记录与推演",
		"之前设计的会议 UI：六人逐拍发言记录、立场判断、四张态势快照；可再进 1:1 堂屋漫游。",
		"进入苟坝会议  →",
		false,
		_on_meeting,
		false,
	))
	cards.add_child(_card(
		"自主阅读",
		"四渡赤水纪念稿",
		"不依赖老师讲解，8 节读完四渡赤水；含史料口径差异说明。",
		"阅读纪念稿  →",
		false,
		_on_reader,
		true,
	))

	_main_root.add_child(_spacer(6))
	_main_root.add_child(_build_vr_strip())

	_main_root.add_child(_spacer(4))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	_main_root.add_child(footer)
	var foot_left := _label("桌面键鼠  ·  F11 全屏  ·  进入后按 F10 返回入口  ·  VR 全作品：有 OpenXR 头显直连，无头显时进桌面模拟头显视野", 12, C_MUTED)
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
	strip.add_theme_stylebox_override("panel", _panel_style(C_PANEL_2, C_GOLD))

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
	col.add_child(_label("VR  ·  整部作品（不是单个场景）", 12, C_GOLD))
	var body := _label("整间研究室进入 VR：世界空间课程板、讲台、地图与苟坝会议。有 OpenXR 头显时双眼立体；无头显时进入桌面模拟头显视野（鼠标转头 · Q/E 转 30° · W/S 走动 · Esc 退出）。", 13, C_MUTED)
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
	bg.color = Color("#070b0e")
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
	panel.add_theme_stylebox_override("panel", _panel_style(C_PANEL, C_LINE))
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

	var heading := _label("纪念稿  ·  四渡赤水", 20, C_INK, TITLE_FONT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(heading)
	var hint := _label("滚轮阅读  ·  Esc 返回", 12, C_MUTED)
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
	scroll.add_theme_constant_override("line_separation", 6)
	box.add_child(scroll)

	_reader_text = scroll


func _card(kicker_text: String, title_text: String, body_text: String, button_text: String,
		primary: bool, callback: Callable, outlined: bool) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(280, 270)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(C_PANEL_2, C_LINE))

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 20)
	pad.add_theme_constant_override("margin_right", 20)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(pad)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	pad.add_child(box)

	var kicker := _label(kicker_text, 12, C_GOLD)
	box.add_child(kicker)
	var title := _label(title_text, 25, C_INK, TITLE_FONT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var desc := _label(body_text, 14, C_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(desc)

	var btn := _button(button_text, primary)
	btn.pressed.connect(callback)
	box.add_child(btn)
	if title_text == "历史研究室":
		_full_button = btn
	elif title_text == "25 分钟切片":
		_slice_button = btn
	elif title_text == "发言记录与推演":
		_meeting_button = btn
	elif title_text == "四渡赤水纪念稿":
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
	var fg := C_BG if primary else C_INK
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", C_BG if primary else C_GOLD)
	b.add_theme_color_override("font_pressed_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	if primary:
		b.add_theme_stylebox_override("normal", _button_style(C_GOLD, C_GOLD, C_BG))
		b.add_theme_stylebox_override("hover", _button_style(Color("#e0bd7a"), Color("#e0bd7a"), C_BG))
		b.add_theme_stylebox_override("pressed", _button_style(Color("#b99350"), Color("#b99350"), C_BG))
	else:
		b.add_theme_stylebox_override("normal", _button_style(C_PANEL, C_LINE, C_INK))
		b.add_theme_stylebox_override("hover", _button_style(C_PANEL_2, C_GOLD, C_GOLD))
		b.add_theme_stylebox_override("pressed", _button_style(Color("#0c1317"), C_GOLD, C_GOLD))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _small_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", BODY_FONT)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", C_MUTED)
	b.add_theme_color_override("font_hover_color", C_GOLD)
	b.add_theme_stylebox_override("normal", _button_style(Color(0, 0, 0, 0), C_LINE, C_MUTED))
	b.add_theme_stylebox_override("hover", _button_style(C_PANEL_2, C_GOLD, C_GOLD))
	b.add_theme_stylebox_override("pressed", _button_style(C_PANEL, C_GOLD, C_GOLD))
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
