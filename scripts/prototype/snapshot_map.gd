extends Control
## 苟坝会议推演版：地点快照 2D 态势图。
##
## 只做既有数据的可视化：现代 DEM/OSM 底图裁剪 + 河流 + 地点标记 +
## ops_v09 的行动/示意线。不是逐小时部队位置图；示意线在图例中标注。
## 无外部地图瓦片依赖（复用仓库内 v09 全域反照率与河流层）。

signal location_picked(location_id: String)

const FRAME_META := {"west": 104.6, "south": 26.8, "east": 107.3, "north": 29.0}
const RED := Color(0.86, 0.30, 0.22)
const BLUE := Color(0.42, 0.56, 0.70)
const RIVER := Color(0.33, 0.56, 0.62)
const INK := Color(0.91, 0.86, 0.74)
const MUTED := Color(0.66, 0.61, 0.50)
const PANEL := Color(0.055, 0.055, 0.062, 0.72)

var snapshot: Dictionary = {}
var locations: Array = []       # 当前快照范围内的地点字典
var actions: Array = []         # 当前快照指定的行动字典
var routes: Array = []          # 当前快照指定的示意线字典
var river_segments: Array = []  # 河流层 segments
var albedo: Image = null
var map_texture: Texture2D = null
var west := 0.0
var east := 0.0
var north := 0.0
var south := 0.0
var _hover_id := ""

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)

func set_snapshot(snap: Dictionary, locs: Array, acts: Array, rts: Array,
		river: Array, img: Image) -> void:
	snapshot = snap
	locations = locs
	actions = acts
	routes = rts
	river_segments = river
	albedo = img
	_build_bbox()
	_build_texture()
	queue_redraw()

func _build_bbox() -> void:
	var c: Array = snapshot.get("center", [106.56, 27.65])
	var sp: Array = snapshot.get("span", [0.56, 0.38])
	west = float(c[0]) - float(sp[0]) * 0.5
	east = float(c[0]) + float(sp[0]) * 0.5
	south = float(c[1]) - float(sp[1]) * 0.5
	north = float(c[1]) + float(sp[1]) * 0.5

func _build_texture() -> void:
	map_texture = null
	if albedo == null or albedo.is_empty():
		return
	var iw := albedo.get_width()
	var ih := albedo.get_height()
	var fw := float(FRAME_META["east"]) - float(FRAME_META["west"])
	var fh := float(FRAME_META["north"]) - float(FRAME_META["south"])
	var x0 := int(clampf((west - float(FRAME_META["west"])) / fw * float(iw), 0.0, float(iw - 2)))
	var x1 := int(clampf((east - float(FRAME_META["west"])) / fw * float(iw), 1.0, float(iw - 1)))
	var y0 := int(clampf((float(FRAME_META["north"]) - north) / fh * float(ih), 0.0, float(ih - 2)))
	var y1 := int(clampf((float(FRAME_META["north"]) - south) / fh * float(ih), 1.0, float(ih - 1)))
	if x1 <= x0 + 1 or y1 <= y0 + 1:
		return
	var sub := albedo.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
	map_texture = ImageTexture.create_from_image(sub)

## 保持地理纵横比的绘图区（避免宽面板把地形拉扁）；空白处用底色遮罩。
func _view_rect() -> Rect2:
	var mid_lat := (north + south) * 0.5
	var aspect := ((east - west) * cos(deg_to_rad(mid_lat))) / maxf(north - south, 0.0001)
	var w := size.x
	var h := w / maxf(aspect, 0.0001)
	if h > size.y:
		h = size.y
		w = h * aspect
	return Rect2((size - Vector2(w, h)) * 0.5, Vector2(w, h))

func _ll(lon: float, lat: float) -> Vector2:
	var v := _view_rect()
	return v.position + Vector2(
		(lon - west) / (east - west) * v.size.x,
		(north - lat) / (north - south) * v.size.y)

func _draw() -> void:
	if size.x < 20.0 or size.y < 20.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.075, 0.08, 0.085))
	var v := _view_rect()
	if map_texture != null:
		draw_texture_rect(map_texture, v, false)
	else:
		draw_rect(v, Color(0.10, 0.12, 0.12))
	# 统一压暗，保证叠加线条与文字可读；保留地形明暗层次。
	draw_rect(v, Color(0.03, 0.035, 0.03, 0.30))
	_draw_graticule()
	_draw_river()
	_draw_routes()
	_draw_locations()
	_draw_actions()
	_draw_letterbox_mask(v)
	_draw_legend()
	_draw_scale()
	_draw_compass()

func _draw_letterbox_mask(v: Rect2) -> void:
	var bg := Color(0.075, 0.08, 0.085)
	if v.position.x > 0.5:
		draw_rect(Rect2(0, 0, v.position.x, size.y), bg)
	if v.end.x < size.x - 0.5:
		draw_rect(Rect2(v.end.x, 0, size.x - v.end.x, size.y), bg)
	if v.position.y > 0.5:
		draw_rect(Rect2(0, 0, size.x, v.position.y), bg)
	if v.end.y < size.y - 0.5:
		draw_rect(Rect2(0, v.end.y, size.x, size.y - v.end.y), bg)

func _draw_graticule() -> void:
	var v := _view_rect()
	var lon := ceilf(west * 10.0) / 10.0
	while lon < east:
		var x := _ll(lon, north).x
		draw_line(Vector2(x, v.position.y), Vector2(x, v.end.y), Color(0.75, 0.72, 0.62, 0.08), 1.0)
		lon += 0.1
	var lat := ceilf(south * 10.0) / 10.0
	while lat < north:
		var y := _ll(west, lat).y
		draw_line(Vector2(v.position.x, y), Vector2(v.end.x, y), Color(0.75, 0.72, 0.62, 0.08), 1.0)
		lat += 0.1

func _draw_river() -> void:
	for seg in river_segments:
		var pts_in: Array = (seg as Dictionary).get("pts", [])
		if pts_in.size() < 2:
			continue
		var pts := PackedVector2Array()
		for p in pts_in:
			pts.append(_ll(float(p[0]), float(p[1])))
		draw_polyline(pts, RIVER, 2.2, true)
		# 河名标注在可见段中点
		if pts.size() > 8:
			var mid := pts[pts.size() / 2]
			if Rect2(Vector2.ZERO, size).has_point(mid):
				_draw_text("赤水河", mid + Vector2(6, -4), 11, RIVER.lightened(0.35))

func _draw_routes() -> void:
	for r in routes:
		var rd := r as Dictionary
		var raw: Array = rd.get("points", [])
		if raw.size() < 2:
			continue
		var pts := PackedVector2Array()
		for p in raw:
			pts.append(_ll(float(p[0]), float(p[1])))
		var col := RED if str(rd.get("side", "red")) == "red" else BLUE
		for i in range(pts.size() - 1):
			_draw_dashed(pts[i], pts[i + 1], Color(col.r, col.g, col.b, 0.85), 2.2)
		_draw_arrow(pts[pts.size() - 2], pts[pts.size() - 1], col)
		var note := str(rd.get("note", ""))
		if note != "":
			var mid := pts[pts.size() / 2]
			_draw_text(_short(note, 18), mid + Vector2(6, 14), 10, Color(col.r, col.g, col.b, 0.92))

func _draw_locations() -> void:
	for l in locations:
		var loc := l as Dictionary
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if lon < west or lon > east or lat < south or lat > north:
			continue
		var p := _ll(lon, lat)
		var name := str(loc.get("historical_name", ""))
		if name == "":
			continue
		var id := str(loc.get("location_id", ""))
		var is_focus := id == str(snapshot.get("location_id", ""))
		draw_circle(p, 5.5 if is_focus else 4.0, Color(0.95, 0.86, 0.62, 0.95))
		draw_arc(p, 8.0 if is_focus else 6.0, 0, TAU, 20, Color(0.12, 0.10, 0.07, 0.9), 1.5)
		var label := name
		if label.length() > 10:
			label = label.substr(0, 10)
		_draw_text(label, p + Vector2(8, -7), 13 if is_focus else 11,
			Color(1.0, 0.95, 0.80) if is_focus else INK)

func _draw_actions() -> void:
	for a in actions:
		var act := a as Dictionary
		var loc := _location_by_id(str(act.get("location", "")))
		if loc.is_empty():
			continue
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if lon < west or lon > east or lat < south or lat > north:
			continue
		var p := _ll(lon, lat)
		var side := str(act.get("side", "red"))
		var col := RED if side == "red" else BLUE
		# 菱形行动标记（与地点圆点区分）
		var tri := PackedVector2Array([
			p + Vector2(0, -9), p + Vector2(7, 0), p + Vector2(0, 9), p + Vector2(-7, 0)
		])
		draw_colored_polygon(tri, Color(col.r, col.g, col.b, 0.95))
		draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[3], tri[0]]),
			Color(0.08, 0.07, 0.05, 0.9), 1.2)
		var txt := "%s %s" % [str(act.get("date_label", "")), str(act.get("title", ""))]
		_draw_text(_short(txt, 20), p + Vector2(10, 18), 10, Color(col.r, col.g, col.b, 0.95))

func _draw_legend() -> void:
	var v := _view_rect()
	var box := Rect2(v.position + Vector2(10, v.size.y - 54), Vector2(minf(v.size.x - 20, 300), 44))
	draw_rect(box, PANEL)
	draw_line(box.position + Vector2(8, 14), box.position + Vector2(28, 14), RED, 2.5)
	_draw_text("红军 / 行动方向", box.position + Vector2(34, 18), 10, INK)
	draw_line(box.position + Vector2(150, 14), box.position + Vector2(170, 14), BLUE, 2.5)
	_draw_text("国民党军", box.position + Vector2(176, 18), 10, INK)
	_draw_dashed(box.position + Vector2(8, 32), box.position + Vector2(28, 32), MUTED, 1.5)
	_draw_text("虚线=示意线（非逐时位置）", box.position + Vector2(34, 35), 9, MUTED)

func _draw_scale() -> void:
	# 10 km 比例尺（按快照中心纬度近似：1° 经度≈98.5km，1° 纬度≈110.9km）
	var v := _view_rect()
	var km_per_px := (east - west) * 98.5 / maxf(v.size.x, 1.0)
	var bar := 10.0 / km_per_px
	var y := v.end.y - 16.0
	var x := v.end.x - bar - 18.0
	draw_line(Vector2(x, y), Vector2(x + bar, y), INK, 2.0)
	draw_line(Vector2(x, y - 4), Vector2(x, y + 4), INK, 1.5)
	draw_line(Vector2(x + bar, y - 4), Vector2(x + bar, y + 4), INK, 1.5)
	_draw_text("10 km", Vector2(x, y - 7), 9, MUTED)

func _draw_compass() -> void:
	var v := _view_rect()
	var c := Vector2(v.end.x - 26, v.position.y + 26)
	draw_line(c + Vector2(0, 12), c + Vector2(0, -10), INK, 1.5)
	var tri := PackedVector2Array([c + Vector2(0, -15), c + Vector2(-4, -7), c + Vector2(4, -7)])
	draw_colored_polygon(tri, INK)
	_draw_text("N", c + Vector2(-5, 24), 10, MUTED)

func _draw_dashed(a: Vector2, b: Vector2, color: Color, width: float) -> void:
	var length := a.distance_to(b)
	if length < 0.5:
		return
	var dir := (b - a) / length
	var t := 0.0
	while t < length:
		var t2 := minf(t + 7.0, length)
		draw_line(a + dir * t, a + dir * t2, color, width)
		t += 12.0

func _draw_arrow(a: Vector2, b: Vector2, color: Color) -> void:
	var dir := (b - a).normalized()
	if dir == Vector2.ZERO:
		return
	var n := Vector2(-dir.y, dir.x)
	var tri := PackedVector2Array([b, b - dir * 11.0 + n * 5.0, b - dir * 11.0 - n * 5.0])
	draw_colored_polygon(tri, Color(color.r, color.g, color.b, 0.95))

func _draw_text(text: String, pos: Vector2, px: int, color: Color) -> void:
	var font := Fonts.get_font()
	if font == null:
		return
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var bg := Rect2(pos + Vector2(-2, -sz.y + 3), sz + Vector2(4, 2))
	draw_rect(bg, Color(0.03, 0.03, 0.035, 0.55))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _short(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"

func _location_by_id(lid: String) -> Dictionary:
	for l in locations:
		if str((l as Dictionary).get("location_id", "")) == lid:
			return l as Dictionary
	return {}

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var pos := (event as InputEventMouseMotion).position
		var best := ""
		var best_d := 16.0
		for l in locations:
			var loc := l as Dictionary
			var p := _ll(float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)))
			var d := p.distance_to(pos)
			if d < best_d:
				best_d = d
				best = str(loc.get("location_id", ""))
		if best != _hover_id:
			_hover_id = best
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if best != "" else Control.CURSOR_ARROW
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var best2 := ""
			var best_d2 := 18.0
			for l in locations:
				var loc2 := l as Dictionary
				var p2 := _ll(float(loc2.get("longitude", 0.0)), float(loc2.get("latitude", 0.0)))
				var d2 := p2.distance_to(mb.position)
				if d2 < best_d2:
					best_d2 = d2
					best2 = str(loc2.get("location_id", ""))
			if best2 != "":
				location_picked.emit(best2)