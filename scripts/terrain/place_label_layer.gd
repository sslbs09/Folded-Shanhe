extends Control
## 沙盘地名层：把三维地点投影到屏幕，用宋体字＋引线标注。
## 三维 Label3D 在近景会互相叠字、被山脊遮挡；屏幕层可以自动避让，
## 保证任意镜头下地名都清楚，同时保留“图注”一样的档案气质。
## 配色与桌 A 2D 平面图 `_txt_halo` 一致：深墨字 + 纸色描边。
## 避让：像 2D `_plan_label` 一样围绕圆点试 8 个方位（右/左/右上/左上/右下/左下/正上/正下），
## 全部放不下就只留圆点不写字，绝不把标签堆成一列或挤出屏幕。
## 省名大字（province=true）：淡棕水印、无引线，排在地名之后；只在其附近水平/向下微调，
## 放不下就跳过（不会飘到模型外的墙上）；text 为空表示只画圆点（宽视野时的非关键地点）。

const FONT_SIZE := 24
const LINE_H := 30
const DOT_R := 2.6
const PROV_FONT_SIZE := 28
const PROV_LINE_H := 34
const INK := Color(0.118, 0.145, 0.196)
const RED_DEEP := Color(0.612, 0.153, 0.110)
const PAPER_LIGHT := Color(0.985, 0.972, 0.940)
const INK_SOFT := Color(0.365, 0.315, 0.245)
const PROV_TEXT := Color(0.44, 0.37, 0.29, 0.72)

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

func _draw_dot(anchor: Vector2, focused: bool) -> void:
	# 圆点：纸色圈 + 墨点（与 2D 平面图地点圆点同法）；当前关注地点用朱砂
	draw_circle(anchor, DOT_R + 2.0, PAPER_LIGHT)
	draw_circle(anchor, DOT_R + 0.4, RED_DEEP if focused else INK)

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
		_draw_dot(anchor, focused)
		if text == "":
			continue
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var h := float(LINE_H)
		# 8 个候选方位：右、左、右上、左上、右下、左下、正上、正下
		var cands := [
			Vector2(10.0, -h * 0.5),
			Vector2(-w - 10.0, -h * 0.5),
			Vector2(10.0, -h - 2.0),
			Vector2(-w - 10.0, -h - 2.0),
			Vector2(10.0, 4.0),
			Vector2(-w - 10.0, 4.0),
			Vector2(-w * 0.5, -h - 8.0),
			Vector2(-w * 0.5, 8.0),
		]
		var chosen := Rect2()
		var ok := false
		for off in cands:
			var rect := Rect2(anchor + off, Vector2(w, h))
			if not bounds.encloses(rect):
				continue
			if _hit_any(rect, placed):
				continue
			chosen = rect
			ok = true
			break
		if not ok:
			# 8 个方位都放不下：只留圆点，不硬挤
			continue
		placed.append(chosen)
		var col := RED_DEEP if focused else INK
		var line_col := Color(INK_SOFT.r, INK_SOFT.g, INK_SOFT.b, 0.72 if focused else 0.50)
		# 引线：地点圆点 → 文字框最近边（短引线，不再拉成长竖线）
		var near := Vector2(clampf(anchor.x, chosen.position.x, chosen.end.x),
			clampf(anchor.y, chosen.position.y, chosen.end.y))
		draw_line(anchor, near, line_col, 1.3)
		draw_string_outline(_font, chosen.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 6, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.94))
		draw_string(_font, chosen.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, col)
	# 省名水印最后排：居中 → 略左/略右/略下；都在地形附近，放不下就跳过
	for it in _items:
		if not bool(it.get("province", false)):
			continue
		var anchor: Vector2 = it["anchor"]
		var text := str(it["text"])
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PROV_FONT_SIZE).x
		var base := Vector2(anchor.x - w * 0.5, anchor.y - PROV_LINE_H * 0.5)
		var cands := [
			base,
			base + Vector2(-w * 0.28, 0.0),
			base + Vector2(w * 0.28, 0.0),
			base + Vector2(0.0, PROV_LINE_H + 2.0),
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
			Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.45))
		draw_string(_font, chosen.position + Vector2(0, PROV_FONT_SIZE + 2), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, PROV_FONT_SIZE, PROV_TEXT)