extends Control
## ArchiveFrame —— 档案纸内框
##
## 在纸面板内侧画一道细线与四角短线，模拟档案袋/旧地图的压边框。
## 纯绘制、不吃鼠标、不参与布局：挂在 PanelContainer 里，随面板尺寸重绘。

var line_color := Color(0.42, 0.33, 0.22, 0.55)
var accent_color := Color(0.55, 0.42, 0.24, 0.85)
var inset := 6.0
var tick := 16.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _draw() -> void:
	var r := Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)
	if r.size.x <= 24.0 or r.size.y <= 24.0:
		return
	draw_rect(r, line_color, false, 1.0)
	# 四角加粗短线：旧图的角标
	var L := tick
	var t := 2.0
	var c := accent_color
	draw_line(r.position, r.position + Vector2(L, 0), c, t)
	draw_line(r.position, r.position + Vector2(0, L), c, t)
	draw_line(Vector2(r.end.x, r.position.y), Vector2(r.end.x - L, r.position.y), c, t)
	draw_line(Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + L), c, t)
	draw_line(Vector2(r.position.x, r.end.y), Vector2(r.position.x + L, r.end.y), c, t)
	draw_line(Vector2(r.position.x, r.end.y), Vector2(r.position.x, r.end.y - L), c, t)
	draw_line(r.end, r.end - Vector2(L, 0), c, t)
	draw_line(r.end, r.end - Vector2(0, L), c, t)
