extends Control
## 沙盘地名层：把三维地点投影到屏幕，用宋体字＋引线标注。
## 三维 Label3D 在近景会互相叠字、被山脊遮挡；屏幕层可以自动避让，
## 保证任意镜头下地名都清楚，同时保留“图注”一样的档案气质。
## 配色与桌 A 2D 平面图 `_txt_halo` 一致：深墨字 + 纸色描边（白模底上清晰，不再是夜景白字）。
## 另有省名大字（province=true）：淡棕水印、无引线，排在地名之后；放不下就跳过，绝不挤到屏幕外。

const FONT_SIZE := 24
const LINE_H := 30
const DOT_R := 2.6
const PROV_FONT_SIZE := 36
const PROV_LINE_H := 44
const INK := Color(0.118, 0.145, 0.196)
const RED_DEEP := Color(0.612, 0.153, 0.110)
const PAPER_LIGHT := Color(0.985, 0.972, 0.940)
const INK_SOFT := Color(0.365, 0.315, 0.245)
const PROV_TEXT := Color(0.44, 0.37, 0.29, 0.86)

var _items: Array = []          # [{anchor: Vector2, text: String, focused: bool, province?: bool}]
var _font: Font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_font = Fonts.get_serif(700) if Fonts.get_serif(700) != null else ThemeDB.fallback_font
	if _font == null:
		_font = ThemeDB.fallback_font

func set_items(items: Array) -> void:
	_items = items
	queue_redraw()

func _hit_any(rect: Rect2, placed: Array) -> bool:
	for r in placed:
		if rect.intersects((r as Rect2).grow(3.0)):
			return true
	return false

func _draw() -> void:
	if _font == null or _items.is_empty():
		return
	var bounds := Rect2(Vector2(6, 6), get_viewport_rect().size - Vector2(12, 12))
	var placed: Array = []
	# 地名先排（按屏幕 y）
	var order: Array = []
	for it in _items:
		if not bool(it.get("province", false)):
			order.append(it)
	order.sort_custom(func(a, b): return float(a["anchor"].y) < float(b["anchor"].y))
	for it in order:
		var anchor: Vector2 = it["anchor"]
		var text := str(it["text"])
		var focused := bool(it.get("focused", false))
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var rect := Rect2(anchor.x + 9.0, anchor.y - LINE_H * 0.5, w, LINE_H)
		# 自动避让：与已放置的图注重叠就向下挪一行，直到让开
		var guard := 0
		while guard < 12:
			if not _hit_any(rect, placed):
				break
			rect.position.y += LINE_H + 2.0
			guard += 1
		placed.append(rect)
		var col := RED_DEEP if focused else INK
		var line_col := Color(INK_SOFT.r, INK_SOFT.g, INK_SOFT.b, 0.72 if focused else 0.50)
		# 引线：地点圆点 → 图注左端
		draw_line(anchor + Vector2(4, 0), Vector2(rect.position.x - 2, rect.position.y + LINE_H * 0.5), line_col, 1.4)
		# 圆点：纸色圈 + 墨点（与 2D 平面图地点圆点同法）；当前关注地点用朱砂
		draw_circle(anchor, DOT_R + 2.0, PAPER_LIGHT)
		draw_circle(anchor, DOT_R + 0.4, RED_DEEP if focused else INK)
		draw_string_outline(_font, rect.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 6, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.94))
		draw_string(_font, rect.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, col)
	# 省名水印最后排：围绕锚点试几个候选位（居中/上/右/左），都放不下就跳过
	for it in _items:
		if not bool(it.get("province", false)):
			continue
		var anchor: Vector2 = it["anchor"]
		var text := str(it["text"])
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PROV_FONT_SIZE).x
		var base := Vector2(anchor.x - w * 0.5, anchor.y - PROV_LINE_H * 0.5)
		var cands := [
			base,
			base + Vector2(0, -PROV_LINE_H - 4.0),
			base + Vector2(w * 0.42, -PROV_LINE_H * 0.55),
			base + Vector2(-w * 0.42, -PROV_LINE_H * 0.55),
			base + Vector2(0, PROV_LINE_H + 4.0),
		]
		var chosen := Rect2()
		var ok := false
		for c in cands:
			var rect := Rect2(c, Vector2(w, PROV_LINE_H))
			if not bounds.encloses(rect):
				continue
			if _hit_any(rect, placed):
				continue
			chosen = rect
			ok = true
			break
		if not ok:
			continue
		placed.append(chosen)
		# 省名水印：只画淡棕大字 + 纸色淡描边，不画引线与圆点
		draw_string_outline(_font, chosen.position + Vector2(0, PROV_FONT_SIZE + 2), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, PROV_FONT_SIZE, 4,
			Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.55))
		draw_string(_font, chosen.position + Vector2(0, PROV_FONT_SIZE + 2), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, PROV_FONT_SIZE, PROV_TEXT)