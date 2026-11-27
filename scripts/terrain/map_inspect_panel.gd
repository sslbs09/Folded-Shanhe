extends Control
## 桌 A 纸图查阅层：把同一张战役地图铺成大幅档案图，解决 3D 纸面角度低、
## 字太小、看不清的问题。按 Esc 或点击任意处关闭。

signal closed

var _tex: TextureRect
var _caption: Label
var _hint: Label
var _frame: Panel

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

	var scrim := ColorRect.new()
	scrim.color = Color(0.045, 0.040, 0.034, 0.88)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)

	_frame = Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.949, 0.929, 0.871)
	sb.border_color = Color(0.30, 0.24, 0.18)
	sb.set_border_width_all(1)
	sb.border_width_top = 3
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 18
	_frame.add_theme_stylebox_override("panel", sb)
	add_child(_frame)

	_tex = TextureRect.new()
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_tex)

	_caption = Label.new()
	_caption.text = "桌 A · 历史战役地图（教具示意）"
	_caption.add_theme_font_override("font", Fonts.get_serif(700))
	_caption.add_theme_font_size_override("font_size", 22)
	_caption.add_theme_color_override("font_color", Color(0.135, 0.115, 0.092))
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_caption)

	_hint = Label.new()
	_hint.text = "Esc 关闭　·　M 展开山河"
	_hint.add_theme_font_override("font", Fonts.get_serif(550))
	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_color", Color(0.90, 0.86, 0.76))
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)

	gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			close()
	)

func open(tex: Texture2D) -> void:
	if tex == null:
		return
	_tex.texture = tex
	visible = true
	_layout()

func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()

func _layout() -> void:
	var vp := get_viewport_rect().size
	if vp.x <= 0 or vp.y <= 0:
		return
	set_size(vp)
	var margin_x := vp.x * 0.055
	var margin_y := vp.y * 0.075
	var avail_w := vp.x - margin_x * 2.0
	var avail_h := vp.y - margin_y * 2.0 - 64.0
	var native := Vector2(1400, 972)
	if _tex.texture != null:
		native = Vector2(_tex.texture.get_width(), _tex.texture.get_height())
	var s := minf(avail_w / native.x, avail_h / native.y)
	s = minf(s, 1.15)   # 最多放大 15%，再大就开始糊字
	var w := native.x * s
	var h := native.y * s
	var px := (vp.x - w) * 0.5
	var py := (vp.y - h) * 0.5 + 12.0
	_frame.position = Vector2(px, py)
	_frame.size = Vector2(w, h)
	_tex.position = Vector2(0, 0)
	_tex.size = _frame.size
	_caption.position = Vector2(px + 4, py - 40)
	_hint.position = Vector2(px + 4, py + h + 14)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		_layout()
