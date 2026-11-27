extends Control
## 沙盘地名层：把三维地点投影到屏幕，用宋体字＋引线标注。
## 三维 Label3D 在近景会互相叠字、被山脊遮挡；屏幕层可以自动避让，
## 保证任意镜头下地名都清楚，同时保留“图注”一样的档案气质。

const FONT_SIZE := 24
const LINE_H := 30
const DOT_R := 2.6

var _items: Array = []          # [{anchor: Vector2, text: String, focused: bool}]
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

func _draw() -> void:
	if _font == null or _items.is_empty():
		return
	var placed: Array = []
	var order := _items.duplicate()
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
			var hit := false
			for r in placed:
				if rect.intersects((r as Rect2).grow(3.0)):
					hit = true
					rect.position.y += LINE_H + 2.0
					break
			if not hit:
				break
			guard += 1
		placed.append(rect)
		var col := Color(1.0, 0.90, 0.76) if focused else Color(1.0, 0.965, 0.885)
		var line_col := Color(0.98, 0.90, 0.74, 0.62) if focused else Color(0.96, 0.92, 0.82, 0.42)
		# 引线：地点圆点 → 图注左端
		draw_line(anchor + Vector2(4, 0), Vector2(rect.position.x - 2, rect.position.y + LINE_H * 0.5), line_col, 1.0)
		draw_circle(anchor, DOT_R + 1.4, Color(0.55, 0.12, 0.09, 0.85) if focused else Color(0.16, 0.13, 0.10, 0.75))
		draw_circle(anchor, DOT_R, Color(1.0, 0.86, 0.55) if focused else Color(0.96, 0.90, 0.76))
		draw_string_outline(_font, rect.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color(0.05, 0.04, 0.03, 0.92))
		draw_string(_font, rect.position + Vector2(0, LINE_H - 6), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, col)

