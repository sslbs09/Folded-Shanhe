class_name UITheme
extends Object
## UITheme —— 界面风格助手
##
## 档案纸风格 UI：米纸底、深墨字、琥珀强调。
## 字体由 ThemeDB.fallback_font 全局提供（Fonts autoload 设置）。

const PAPER_BG := Color(0.949, 0.929, 0.871)
const PAPER_DARK := Color(0.885, 0.855, 0.775)
const INK := Color(0.135, 0.115, 0.092)
const INK_SOFT := Color(0.355, 0.315, 0.255)
const ACCENT := Color(0.66, 0.44, 0.16)
const DANGER := Color(0.60, 0.20, 0.14)
const OK := Color(0.28, 0.47, 0.31)
const PANEL_BORDER := Color(0.44, 0.375, 0.275)
const SEAL := Color(0.58, 0.13, 0.10)

static func paper_stylebox(border_color := PANEL_BORDER, bg := PAPER_BG) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_color
	sb.set_border_width_all(1)
	# 题头一横略重：旧档案封皮的“压边”
	sb.border_width_top = 3
	sb.set_content_margin_all(20)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 14
	return sb

## 在纸面板内侧加一道细线与四角短线（档案压边框）
static func apply_frame(panel: Control) -> void:
	var f = load("res://scripts/ui/archive_frame.gd").new()
	f.inset = -14.0   # 面板内边距 20：负内缩把框推到距纸边 6px 处
	panel.add_child(f)

static func title_label(text: String, size := 30, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	if Fonts.get_serif(700) != null:
		l.add_theme_font_override("font", Fonts.get_serif(700))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

## 小节标题：宋体中等字重 + 字间空位，做档案分栏题头（“空 间 步 骤”）
static func section_label(text: String, size := 13, color := ACCENT) -> Label:
	var l := Label.new()
	var out := ""
	for i in text.length():
		out += text[i]
		if i != text.length() - 1:
			out += " "
	l.text = out
	if Fonts.get_serif(550) != null:
		l.add_theme_font_override("font", Fonts.get_serif(550))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

## body_label 默认不换行（宽度不受限的场合必须如此，否则会竖排）；
## 需要自动换行的场合（已在确定宽度容器内）传 wrap=true。
static func body_label(text: String, size := 19, color := INK, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	if Fonts.get_font() != null:
		l.add_theme_font_override("font", Fonts.get_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

## 史料引文：楷体。与正文宋体分层，读者能一眼分开“叙述”与“原话”。
static func quote_label(text: String, size := 14, color := INK_SOFT, wrap := true) -> Label:
	var l := Label.new()
	l.text = text
	var f: Font = Fonts.get_kai() if Fonts.get_kai() != null else Fonts.get_font()
	if f != null:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func button(text: String, cb: Callable, accent := ACCENT) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(96, 38)
	b.add_theme_font_size_override("font_size", 17)
	if Fonts.get_serif(550) != null:
		b.add_theme_font_override("font", Fonts.get_serif(550))
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER_BG
	sb.border_color = accent
	sb.set_border_width_all(1)
	sb.set_content_margin_all(9)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = accent.lightened(0.66)
	var sb_press := sb.duplicate()
	sb_press.bg_color = accent.lightened(0.52)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_hover)
	b.add_theme_stylebox_override("pressed", sb_press)
	b.add_theme_stylebox_override("disabled", _disabled_style(sb))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.42, 0.36))
	b.pressed.connect(cb)
	return b

static func _disabled_style(base: StyleBoxFlat) -> StyleBoxFlat:
	var sb := base.duplicate() as StyleBoxFlat
	sb.bg_color = Color(0.88, 0.86, 0.80)
	sb.border_color = Color(0.55, 0.50, 0.42)
	return sb

## 全屏遮罩 + 中央纸板容器（返回内容容器与遮罩）
## 注意：不在此处隐藏 root——由挂载它的面板统一控制可见性。
static func overlay(dim := 0.55) -> Array:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.03, dim)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", paper_stylebox())
	center.add_child(panel)
	return [root, panel]

## 将 ScrollContainer 内容宽度锁定为容器宽度：
## ScrollContainer 默认给子节点“内容最小宽度”，autowrap 标签因此不收缩换行，
## 长文本会把容器最小宽度撑到全文宽度，面板出现横向溢出。
## 解法：把“可用宽度”递归设为所有换行标签的 custom_minimum_size.x，
## 使容器最小宽度不再被全文顶起，换行真正生效。
static func fix_scroll_width(scroll: ScrollContainer, content: Control, reserve := 26.0) -> void:
	var f := func() -> void:
		var w := maxf(scroll.size.x - reserve, 420.0)
		content.custom_minimum_size.x = w
		fit_wrap(content, w)
	scroll.resized.connect(f)
	f.call()

## 递归为自动换行标签设置“实际可得宽度”作为最小宽度：
## - 纵向容器：子节点占满 w（PanelContainer 另扣自身边框/内边距约 28）；
## - 横向容器：扣除按钮等固定兄弟的最小宽度与间距余量后，
##   换行标签均分剩余、容器兄弟均分剩余再扣自身装饰。
static func fit_wrap(node: Control, w: float) -> void:
	var kids := node.get_children()
	var is_hbox := node is HBoxContainer
	var fixed_min := 0.0
	var n_cont := 0
	var n_lab := 0
	for c in kids:
		if c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			n_lab += 1
		elif c is Container:
			n_cont += 1
		else:
			fixed_min += c.get_combined_minimum_size().x
	var rest := w - fixed_min
	if is_hbox and kids.size() > 0:
		rest -= 20.0 * float(kids.size())
	for c in kids:
		if c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
			var lw := w - 4.0
			if is_hbox:
				lw = rest / maxf(1.0, float(n_lab))
			c.custom_minimum_size = Vector2(maxf(lw, 160.0), c.custom_minimum_size.y)
		elif c is Container:
			var pad := 28.0 if c is PanelContainer else 0.0
			var cw: float
			if is_hbox:
				cw = rest / maxf(1.0, float(n_cont)) - pad
			else:
				cw = w - pad
			fit_wrap(c, cw)

## CanvasLayer 直接子 Control 的锚定兜底：
## 部分场合（CanvasLayer 下）FULL_RECT 预设不产生实际尺寸，这里统一用锚点撑满视口。
static func fill_canvaslayer_rect(c: Control) -> void:
	# 用锚点撑满，避免直接写 size 触发
	# “non-equal opposite anchors … size overridden after _ready()” 警告。
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
