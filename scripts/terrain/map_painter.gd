class_name MapPainter
extends Control
## MapPainter —— 概略教学地图绘制
##
## 程序生成“四渡赤水”教学示意地图（羊皮纸风格）：
## 河道折线、示意等高环、坐标网格、图例与免责说明。
## 全部为示意内容：不标注经纬度，不标注精确行军轨迹。

var river_points: PackedVector2Array = []   # 0..1 uv 河道折线
var contour_seeds: Array = []               # 每项 {center: Vector2, radii: Array, squash: float}
var label_color := Color(0.23, 0.18, 0.12)
var river_color := Color(0.35, 0.52, 0.55)
var paper_color := Color(0.87, 0.82, 0.70)
var line_color := Color(0.55, 0.48, 0.38, 0.55)

func configure() -> void:
	# 河道：与 TerrainGenerator.river_center_u 保持同一函数形态（示意河道）
	river_points = PackedVector2Array()
	var steps := 48
	for i in steps + 1:
		var v := 0.02 + 0.96 * i / steps
		river_points.append(Vector2(_river_center_u(v), v))
	# 示意等高环（装饰性，不表示真实高程）
	contour_seeds = [
		{"center": Vector2(0.16, 0.22), "radii": [0.05, 0.09, 0.13], "squash": 0.62},
		{"center": Vector2(0.82, 0.30), "radii": [0.06, 0.10], "squash": 0.70},
		{"center": Vector2(0.14, 0.72), "radii": [0.05, 0.09, 0.12], "squash": 0.60},
		{"center": Vector2(0.80, 0.76), "radii": [0.07, 0.11, 0.14], "squash": 0.66},
		{"center": Vector2(0.30, 0.50), "radii": [0.045, 0.085], "squash": 0.58},
	]
	queue_redraw()

func _river_center_u(v: float) -> float:
	return 0.5 + 0.05 * sin(v * PI * 1.7 + 0.5) + 0.025 * sin(v * PI * 4.3 + 1.2)

func _uv2px(uv: Vector2) -> Vector2:
	return Vector2(uv.x * size.x, uv.y * size.y)

func _draw() -> void:
	# 纸底
	draw_rect(Rect2(Vector2.ZERO, size), paper_color)
	# 边框（双线装订风格）
	draw_rect(Rect2(Vector2(10, 10), size - Vector2(20, 20)), Color(0.35, 0.28, 0.20), false, 3.0)
	draw_rect(Rect2(Vector2(16, 16), size - Vector2(32, 32)), Color(0.35, 0.28, 0.20, 0.5), false, 1.0)
	# 网格（经纬示意网格，非真实坐标）
	var cols := 8
	var rows := 6
	for i in cols + 1:
		var x := size.x * i / cols
		draw_line(Vector2(x, 16), Vector2(x, size.y - 16), line_color, 1.0)
	for j in rows + 1:
		var y := size.y * j / rows
		draw_line(Vector2(16, y), Vector2(size.x - 16, y), line_color, 1.0)
	# 示意等高环
	for seed in contour_seeds:
		var c: Vector2 = _uv2px(seed["center"])
		var squash: float = seed["squash"]
		for r0 in seed["radii"]:
			var r: float = r0 * minf(size.x, size.y)
			var pts := PackedVector2Array()
			for k in 33:
				var a := TAU * k / 32.0
				pts.append(c + Vector2(cos(a) * r, sin(a) * r * squash))
			draw_polyline(pts, Color(0.45, 0.38, 0.28, 0.5), 1.2)
	# 河道（双线：深色主河道 + 浅色水缘）
	if river_points.size() >= 2:
		var px := PackedVector2Array()
		for p in river_points:
			px.append(_uv2px(p))
		draw_polyline(px, river_color.darkened(0.25), 12.0)
		draw_polyline(px, river_color, 8.0)
		draw_polyline(px, river_color.lightened(0.35), 2.5)
	# 河道流向箭头（赤水河总体北流，仅示意）
	var arrow_v: Vector2 = _uv2px(Vector2(_river_center_u(0.18), 0.18))
	_draw_arrow(arrow_v + Vector2(26, -18), 16.0)
	# 指北针（右上角）
	var nc := Vector2(size.x - 52, 56)
	draw_line(nc, nc + Vector2(0, 34), Color(0.23, 0.18, 0.12), 2.5)
	var tri := PackedVector2Array([nc + Vector2(0, -14), nc + Vector2(-7, 2), nc + Vector2(7, 2)])
	draw_colored_polygon(tri, Color(0.55, 0.30, 0.20))

func _draw_arrow(tip: Vector2, h: float) -> void:
	var up := Vector2(0, -h)
	var wing := Vector2(6, 6)
	draw_line(tip - up, tip, Color(0.30, 0.42, 0.45), 2.0)
	draw_colored_polygon(PackedVector2Array([tip, tip + wing - up * 0.35, tip - wing - up * 0.35]), Color(0.30, 0.42, 0.45))
