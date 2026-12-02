class_name FieldMapPainter
extends Control
## V17：桌 A 的二维历史战役地图（真实地理数据驱动）。
##
## 底图 = 预生成 DEM 山体阴影（与教师网页同一份 JPEG）；
## 叠加 = V09 地点、V09 行动、带时间门控的示意路线、赤水河、交战标记。
## 不是卫星影像，不新造路线；路线一律标注“示意”，点位精度写入图注。

const PAPER := Color(0.918, 0.878, 0.788)
const INK := Color(0.225, 0.185, 0.135)
const INK_SOFT := Color(0.365, 0.315, 0.245)
const RED := Color(0.665, 0.192, 0.145)
const BLUE := Color(0.175, 0.300, 0.545)
const RIVER := Color(0.235, 0.455, 0.545)
const GOLD := Color(0.690, 0.505, 0.160)

var bbox: Array = [104.6, 26.8, 107.3, 29.0]
var focus_id := ""
var time_sort := 10.0
var chapter_id := "N4_gouba"
var layers: Array = ["terrain", "red_ops", "kmt_ops", "battle_sites"]
var scope := "global"
var overview := false
var show_debug := false
var compact := false
var _font: Font
var _placed: Array = []
var _label_bounds := Rect2()

func _ready() -> void:
	_font = Fonts.get_font()
	if _font == null:
		_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()

func set_compact(v: bool) -> void:
	compact = v
	queue_redraw()

func set_overview(v: bool) -> void:
	overview = v
	queue_redraw()

func set_view(p_bbox: Array, p_focus: String, p_time: float, p_chapter: String,
		p_layers: Array, p_scope: String) -> void:
	bbox = p_bbox.duplicate()
	focus_id = p_focus
	time_sort = p_time
	chapter_id = p_chapter
	layers = p_layers.duplicate()
	scope = p_scope
	queue_redraw()

# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	_draw_paper_texture()
	# 双线档案边框
	draw_rect(Rect2(Vector2(13, 13), size - Vector2(26, 26)), INK, false, 2.6)
	draw_rect(Rect2(Vector2(18, 18), size - Vector2(36, 36)), INK_SOFT, false, 1.0)
	var title := "%s · %s" % [GeoData.node_title(chapter_id), GeoData.node_date_label(chapter_id)]
	var sub := "历史战役地图（教学用）· %s ｜ 当前 t=%.2f ｜ %s" % [
		"全局" if scope == "global" else "事件", time_sort, GeoData.time_key(time_sort)]
	if overview:
		title = "中央红军四渡赤水 · 1935年1—3月"
		sub = "历史战役地图（教学示意）｜全局态势 ｜ 当前阶段：%s %s" % [
			GeoData.node_title(chapter_id), GeoData.node_date_label(chapter_id)]
	_txt(Vector2(30 if not compact else 24, 42 if not compact else 34), title, 25 if not compact else 19, INK)
	_txt(Vector2(30 if not compact else 24, 67 if not compact else 54), sub, 13 if not compact else 10, INK_SOFT)
	var mr := map_rect()
	_placed.clear()
	_label_bounds = mr.grow(-2.0)
	_draw_relief(mr)
	_draw_graticule(mr)
	_draw_rivers(mr)
	if overview:
		_draw_campaign_routes(mr)
		_draw_campaign_waypoints(mr)
		_draw_campaign_battles(mr)
		_draw_campaign_places(mr)
		_draw_campaign(mr)
	else:
		_draw_routes(mr)
		_draw_actions(mr)
		_draw_battles(mr)
		_draw_campaign(mr)
		_draw_locations(mr)
	_draw_focus(mr)
	_draw_map_frame(mr)
	_draw_legend(mr)
	_draw_footer(mr)

func map_rect() -> Rect2:
	var legend_w := 240.0 if compact else 292.0
	var left := 24.0 if compact else 30.0
	var top := 66.0 if compact else 86.0
	var bottom := 28.0 if compact else 46.0
	var right := size.x - legend_w - 24.0
	var avail := Rect2(left, top, maxf(120.0, right - left), maxf(120.0, size.y - top - bottom))
	var w := (float(bbox[2]) - float(bbox[0]))
	var h := (float(bbox[3]) - float(bbox[1]))
	var aspect := w * cos(deg_to_rad((float(bbox[1]) + float(bbox[3])) * 0.5)) / maxf(0.0001, h)
	var fit_w := minf(avail.size.x, avail.size.y * aspect)
	var fit_h := fit_w / maxf(0.0001, aspect)
	return Rect2(avail.position + (avail.size - Vector2(fit_w, fit_h)) * 0.5, Vector2(fit_w, fit_h))

func _p(lon: float, lat: float, mr: Rect2) -> Vector2:
	return mr.position + GeoData.project(lon, lat, bbox) * mr.size

func _relief_layer() -> Dictionary:
	return GeoData.relief_for(bbox)

func _draw_relief(mr: Rect2) -> void:
	if not layers.has("terrain"):
		draw_rect(mr, Color(0.80, 0.77, 0.68))
		return
	# 分层铺底：global 粗底图铺满视野，zg 细底图只画与视野相交的那一块。
	# 旧写法把“相交子区域”拉伸到整幅图，一旦视野跨出图层范围就会错位或留白。
	var drew := false
	for layer in GeoData.relief_layers:
		var d: Dictionary = layer
		var lb: Array = d.get("bbox", [])
		if lb.size() < 4:
			continue
		var tex := GeoData.relief_texture_by_id(str(d.get("id", "global")))
		if tex == null:
			continue
		var ix0 := maxf(float(bbox[0]), float(lb[0]))
		var ix1 := minf(float(bbox[2]), float(lb[2]))
		var iy0 := maxf(float(bbox[1]), float(lb[1]))
		var iy1 := minf(float(bbox[3]), float(lb[3]))
		if ix1 <= ix0 or iy1 <= iy0:
			continue
		var iw := float(d.get("width", 1))
		var ih := float(d.get("height", 1))
		var su := iw / maxf(0.0001, float(lb[2]) - float(lb[0]))
		var sv := ih / maxf(0.0001, float(lb[3]) - float(lb[1]))
		var src := Rect2((ix0 - float(lb[0])) * su, (float(lb[3]) - iy1) * sv,
			(ix1 - ix0) * su, (iy1 - iy0) * sv)
		var dx0 := mr.position.x + (ix0 - float(bbox[0])) / (float(bbox[2]) - float(bbox[0])) * mr.size.x
		var dx1 := mr.position.x + (ix1 - float(bbox[0])) / (float(bbox[2]) - float(bbox[0])) * mr.size.x
		var dy0 := mr.position.y + (float(bbox[3]) - iy1) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		var dy1 := mr.position.y + (float(bbox[3]) - iy0) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		draw_texture_rect_region(tex, Rect2(dx0, dy0, dx1 - dx0, dy1 - dy0), src, Color(1, 1, 1, 1) if drew == false else Color(1, 0.99, 0.95, 0.86))
		drew = true
	if not drew:
		draw_rect(mr, Color(0.80, 0.77, 0.68))
		return
	# 暖赭罩染：让山体阴影与三维地形同调，像手工设色的历史地图
	draw_rect(mr, Color(0.72, 0.58, 0.34, 0.22))
	# 低地（河谷）略偏橄榄绿，高坡偏暖赭
	draw_rect(mr, Color(0.40, 0.42, 0.26, 0.10))

func _draw_graticule(mr: Rect2) -> void:
	var span := float(bbox[2]) - float(bbox[0])
	var step := 0.5
	if span < 0.45:
		step = 0.1
	elif span < 1.1:
		step = 0.25
	elif span < 2.0:
		step = 0.5
	else:
		step = 1.0
	var lon := ceilf(float(bbox[0]) / step) * step
	while lon < float(bbox[2]):
		var x := mr.position.x + (lon - float(bbox[0])) / span * mr.size.x
		draw_line(Vector2(x, mr.position.y), Vector2(x, mr.end.y), Color(0.30, 0.26, 0.20, 0.16), 1.0)
		_txt(Vector2(x + 3, mr.position.y + 13), "%.2f°E" % lon, 10, Color(0.25, 0.22, 0.17, 0.55))
		lon += step
	var lat := ceilf(float(bbox[1]) / step) * step
	while lat < float(bbox[3]):
		var y := mr.position.y + (float(bbox[3]) - lat) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		draw_line(Vector2(mr.position.x, y), Vector2(mr.end.x, y), Color(0.30, 0.26, 0.20, 0.16), 1.0)
		_txt(Vector2(mr.position.x + 4, y - 4), "%.2f°N" % lat, 10, Color(0.25, 0.22, 0.17, 0.55))
		lat += step

func _draw_rivers(mr: Rect2) -> void:
	for seg in GeoData.rivers:
		var d: Dictionary = seg
		var pts: Array = d.get("pts", [])
		if pts.size() < 2:
			continue
		var poly := PackedVector2Array()
		for p in pts:
			if p is Array and (p as Array).size() >= 2:
				var arr: Array = p
				var lon := float(arr[0])
				var lat := float(arr[1])
				if GeoData.bbox_contains(bbox, lon, lat, 0.4):
					poly.append(_p(lon, lat, mr))
		if poly.size() >= 2:
			# 河岸深色双线 + 青绿水面 + 高光，保证河与谷可辨
			draw_polyline(poly, Color(0.16, 0.28, 0.30, 0.85), 6.0)
			draw_polyline(poly, RIVER, 3.6)
			draw_polyline(poly, Color(0.62, 0.80, 0.82, 0.85), 1.1)

func _draw_routes(mr: Rect2) -> void:
	for r in GeoData.routes_at(time_sort):
		var d: Dictionary = r
		var side := str(d.get("side", "red"))
		if side == "red" and not layers.has("red_ops"):
			continue
		if side == "kmt" and not layers.has("kmt_ops"):
			continue
		var pts: Array = d.get("points", [])
		var col := RED if side == "red" else BLUE
		var drawn := 0
		var prev := Vector2.ZERO
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, mr.grow(-1.0))
			if clipped.is_empty():
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_line(ca, cb, Color(col.r, col.g, col.b, 0.30), 9.0)
			draw_line(ca, cb, col, 4.6)
			last_a = ca
			last_b = cb
			prev = cb
			drawn += 1
		if drawn > 0:
			_arrowhead(last_b, last_b - last_a, col)
			var mid := (last_a + last_b) * 0.5
			var lab := str(d.get("label", d.get("note", "")))
			if lab.length() > 26:
				lab = lab.substr(0, 26) + "…"
			if lab != "" and not compact:
				_label(mid + Vector2(6, -8), lab, col.darkened(0.15), 10)

# ---------------------------------------------------------------- 全局态势（四渡赤水）

func _draw_campaign_routes(mr: Rect2) -> void:
	for r in GeoData.campaign_routes:
		var d: Dictionary = r
		var pts: Array = d.get("points", [])
		if pts.size() < 2:
			continue
		var col := Color(str(d.get("color", "#9E2B22")))
		var width := float(d.get("width", 4.0))
		var poly := PackedVector2Array()
		for p in pts:
			var arr: Array = p
			poly.append(_p(float(arr[0]), float(arr[1]), mr))
		draw_polyline(poly, Color(0.98, 0.93, 0.80, 0.82), width + 5.0)
		draw_polyline(poly, col, width)
		draw_polyline(poly, col.lightened(0.22), 1.2)
		if poly.size() >= 2:
			_arrowhead(poly[poly.size() - 1], poly[poly.size() - 1] - poly[poly.size() - 2], col)
		# 路线名称与日期统一放到四渡序号标记和图例里，避免四条线在土城—古蔺一带叠字
	for r in GeoData.campaign_kmt_routes:
		var d: Dictionary = r
		var pts: Array = d.get("points", [])
		if pts.size() < 2:
			continue
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, mr.grow(-1.0))
			if clipped.is_empty():
				continue
			_dashed(clipped[0], clipped[1], Color(0.16, 0.30, 0.55, 0.78), 3.0, 9.0, 6.0)
		# 敌军追堵方向只画蓝色虚线，说明放图例；避免文字压住茅台/三渡标签

func _dashed(a: Vector2, b: Vector2, col: Color, width: float, dash: float, gap: float) -> void:
	var length := a.distance_to(b)
	if length < 1.0:
		return
	var dir := (b - a) / length
	var t := 0.0
	while t < length:
		var t1 := minf(t + dash, length)
		draw_line(a + dir * t, a + dir * t1, col, width)
		t += dash + gap

func _draw_campaign_waypoints(mr: Rect2) -> void:
	for w in GeoData.campaign_waypoints:
		var d: Dictionary = w
		var nm := str(d.get("name", ""))
		if nm == "乌江渡口" or nm == "娄山关":
			continue   # 这两个点分别由关键地点标签和战斗标签负责，避免重字
		var p := _p(float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), mr)
		var kind := str(d.get("kind", ""))
		if kind == "渡口":
			draw_circle(p, 4.2, Color(0.20, 0.38, 0.50))
			draw_circle(p, 1.6, Color(0.94, 0.90, 0.78))
		else:
			draw_rect(Rect2(p - Vector2(2.6, 2.6), Vector2(5.2, 5.2)), Color(0.30, 0.25, 0.18))
			draw_rect(Rect2(p - Vector2(3.6, 3.6), Vector2(7.2, 7.2)), Color(0.30, 0.25, 0.18), false, 0.8)
		_label_place(p, str(d.get("name", "")), INK, 11)

func _draw_campaign_battles(mr: Rect2) -> void:
	for b in GeoData.campaign_battles:
		var d: Dictionary = b
		var p := _p(float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), mr)
		draw_line(p + Vector2(-7, -7), p + Vector2(7, 7), GOLD.darkened(0.30), 2.6)
		draw_line(p + Vector2(7, -7), p + Vector2(-7, 7), GOLD.darkened(0.30), 2.6)
		_label_place(p, str(d.get("label", "")), GOLD.darkened(0.38), 10)

func _draw_campaign_places(mr: Rect2) -> void:
	## 全局图上只标 4 个不会被渡口序号覆盖的关键节点；其余交给序号、渡口和战斗标记
	var ids := ["zunyi_site", "zhaxi", "gouba", "wujiang_crossings"]
	var aliases := {"zunyi_site": "遵义", "zhaxi": "扎西（威信）", "gouba": "苟坝", "wujiang_crossings": "乌江渡口"}
	for lid in ids:
		if str(lid) == focus_id:
			continue   # 当前关注点由红色双环标签单独标出，避免同一地名出现两次
		var l := GeoData.location(str(lid))
		if l.is_empty():
			continue
		var p := _p(float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), mr)
		draw_circle(p, 3.6, Color(0.34, 0.26, 0.15))
		draw_circle(p, 1.4, Color(0.96, 0.93, 0.84))
		_label_place(p, str(aliases.get(lid, l.get("name", ""))), INK, 12)

func _label_place(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	if text == "":
		return
	var w := _text_width(text, size_px) + 6.0
	var h := float(size_px) + 5.0
	var candidates := [
		Vector2(8, -size_px - 2), Vector2(-w - 8, -size_px - 2),
		Vector2(8, 6), Vector2(-w - 8, 6),
		Vector2(8, -h * 0.5), Vector2(-w - 8, -h * 0.5),
		Vector2(8, -h - 8), Vector2(-w - 8, -h - 8),
	]
	for off in candidates:
		var r := Rect2(pos + off, Vector2(w, h))
		if not _label_bounds.encloses(r):
			continue
		var clash := false
		for other in _placed:
			if (other as Rect2).grow(1.0).intersects(r):
				clash = true
				break
		if clash:
			continue
		draw_rect(r, Color(0.965, 0.935, 0.855, 0.94))
		draw_rect(r, Color(0.42, 0.34, 0.22, 0.38), false, 0.7)
		_txt(r.position + Vector2(3, float(size_px) - 1), text, size_px, color)
		_placed.append(r)
		return

func _arrowhead(tip: Vector2, dir: Vector2, col: Color) -> void:
	if dir.length() < 0.5:
		return
	var d := dir.normalized()
	var n := Vector2(-d.y, d.x)
	var p := PackedVector2Array([
		tip + d * 15.0,
		tip - d * 2.0 + n * 7.0,
		tip - d * 2.0 - n * 7.0,
	])
	draw_colored_polygon(p, col)

func _draw_actions(mr: Rect2) -> void:
	var shown := 0
	for a in GeoData.actions_in_view(time_sort, bbox):
		var d: Dictionary = a
		var side := str(d.get("side", "red"))
		if side == "red" and not layers.has("red_ops"):
			continue
		if side == "kmt" and not layers.has("kmt_ops"):
			continue
		var loc := GeoData.action_location(d)
		if loc.is_empty():
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		var col := RED if side == "red" else BLUE
		var dir := -1.0 if side == "red" else 1.0
		var poly := PackedVector2Array([
			p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0),
		])
		draw_colored_polygon(poly, col)
		draw_polyline(PackedVector2Array([p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0), p + Vector2(0, -13 * dir)]), col.darkened(0.3), 0.8)
		if shown < 7 and scope == "event" and not compact:
			var unit := str(d.get("unit", ""))
			if unit.length() > 12:
				unit = unit.substr(0, 12) + "…"
			_label(p + Vector2(11, -7), unit, col.darkened(0.2), 10)
		shown += 1

func _draw_battles(mr: Rect2) -> void:
	if not layers.has("battle_sites"):
		return
	for bs in GeoData.battle_sites(time_sort):
		var d: Dictionary = bs
		var loc := GeoData.location(str(d.get("location", "")))
		if loc.is_empty():
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		draw_line(p + Vector2(-7, -7), p + Vector2(7, 7), GOLD.darkened(0.28), 2.4)
		draw_line(p + Vector2(7, -7), p + Vector2(-7, 7), GOLD.darkened(0.28), 2.4)
		_label(p + Vector2(10, 14), str(d.get("label", "")), GOLD.darkened(0.35), 10)

func _draw_campaign(mr: Rect2) -> void:
	if scope != "global":
		return
	for item in GeoData.campaign_in(bbox):
		var e: Dictionary = item
		var pts: Array = e.get("points", [])
		if pts.is_empty():
			continue
		var first: Dictionary = pts[0]
		var p := _p(float(first.get("lon", 0.0)), float(first.get("lat", 0.0)), mr)
		var order := int(e.get("order", 0))
		draw_circle(p, 12.0, Color(0.96, 0.92, 0.82, 0.98))
		draw_arc(p, 12.0, 0, TAU, 36, Color(0.52, 0.16, 0.10, 0.96), 2.0)
		_txt(p + Vector2(-3.5 if order < 10 else -7, 5), str(order), 14, Color(0.48, 0.14, 0.09))
		var shorts := ["一渡 1/29", "二渡 2/18—21", "三渡 3/16—17", "四渡 3/21—22"]
		var lab: String = shorts[order - 1] if order >= 1 and order <= 4 else str(e.get("title", ""))
		# ②④ 渡口相距很近：②标签向左上、④标签向右下，避免两枚圆章和长标签叠在一起
		var lab_pos := p
		match order:
			2: lab_pos = p + Vector2(-96, -30)
			4: lab_pos = p + Vector2(18, 18)
			3: lab_pos = p + Vector2(16, -16)
		_label_place(lab_pos, lab, Color(0.42, 0.14, 0.09), 11)

func _draw_locations(mr: Rect2) -> void:
	for l in GeoData.locations_in(bbox):
		var d: Dictionary = l
		var p := _p(float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), mr)
		var precise := str(d.get("precision", "")).find("推定") < 0
		draw_circle(p, 3.2, Color(0.42, 0.32, 0.18) if precise else Color(0.52, 0.48, 0.40))
		draw_circle(p, 1.2, Color(0.96, 0.93, 0.84))
		var name := str(d.get("name", ""))
		if compact and not ["gouba", "dagu_xinchang", "lubanchang", "maotai", "tucheng", "zunyi_site"].has(str(d.get("location_id", ""))):
			continue
		_label(p + Vector2(7, -5), name, INK, 11 if compact else 13)

func _draw_focus(mr: Rect2) -> void:
	if focus_id == "":
		return
	var l := GeoData.location(focus_id)
	if l.is_empty():
		return
	if not GeoData.bbox_contains(bbox, float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), 0.02):
		return
	var p := _p(float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), mr)
	draw_arc(p, 12.0, 0, TAU, 40, Color(0.72, 0.16, 0.10, 0.95), 2.4)
	draw_arc(p, 17.0, 0, TAU, 40, Color(0.72, 0.16, 0.10, 0.45), 1.0)
	var label := "关注：%s" % GeoData.focus_name(focus_id)
	var w := _text_width(label, 12)
	var box := Rect2(p + Vector2(14, -32), Vector2(w + 14, 22))
	draw_rect(box, Color(0.96, 0.92, 0.82, 0.92))
	draw_rect(box, Color(0.55, 0.20, 0.14, 0.7), false, 1.0)
	_txt(box.position + Vector2(7, 15), label, 12, Color(0.48, 0.16, 0.10))

func _draw_map_frame(mr: Rect2) -> void:
	draw_rect(mr, INK, false, 1.8)
	draw_rect(mr.grow(3.0), Color(0.30, 0.25, 0.19, 0.35), false, 1.0)
	# 指北针
	var n := mr.end - Vector2(26, 26)
	draw_line(n, n + Vector2(0, -24), INK, 1.6)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -31), n + Vector2(-5, -20), n + Vector2(5, -20)]), INK)
	_txt(n + Vector2(-3, 12), "N", 11, INK)
	# 比例尺
	var span_km := GeoData.bbox_span_km(bbox)
	var km := 20.0
	if span_km < 40:
		km = 10.0
	elif span_km > 140:
		km = 50.0
	var px := km / maxf(0.001, span_km) * mr.size.x
	var s0 := mr.position + Vector2(14, mr.size.y - 14)
	draw_line(s0, s0 + Vector2(px, 0), INK, 2.2)
	draw_line(s0 + Vector2(0, -4), s0 + Vector2(0, 4), INK, 1.4)
	draw_line(s0 + Vector2(px, -4), s0 + Vector2(px, 4), INK, 1.4)
	_txt(s0 + Vector2(px + 6, 4), "%d km" % int(km), 10, INK)

func _draw_legend(mr: Rect2) -> void:
	var lw := 228.0 if compact else 278.0
	var x := size.x - (250.0 if compact else 292.0)
	var y := 70.0 if compact else 92.0
	var col := Color(0.955, 0.925, 0.845, 0.96)
	var box_h := 380.0 if compact else 470.0
	var box := Rect2(x - 10, y - 24, lw, box_h)
	draw_rect(box, col)
	draw_rect(box, Color(0.32, 0.26, 0.18, 0.72), false, 1.2)
	_txt(Vector2(x, y), "图 例", 15 if compact else 17, INK)
	y += 22 if compact else 26
	var step := 21.0 if compact else 24.0
	if overview:
		_legend_line(x, y, RED, "━→", "红军行军 / 渡河方向（示意）"); y += step
		_legend_line(x, y, BLUE, "┅→", "国民党军追堵方向（示意）"); y += step
		_legend_line(x, y, GOLD.darkened(0.3), "✕", "交战地点（青杠坡 / 娄山关 / 鲁班场）"); y += step
		_legend_line(x, y, Color(0.20, 0.38, 0.50), "●", "渡口"); y += step
		_legend_line(x, y, Color(0.30, 0.25, 0.18), "■", "城镇 / 关隘"); y += step
		_legend_line(x, y, Color(0.72, 0.16, 0.10), "◎", "当前关注地点"); y += step
		_legend_line(x, y, RIVER, "〜", "赤水河（OSM 河道层）"); y += 26
		_txt(Vector2(x, y), "四渡顺序", 13, INK)
		y += 19
		_txt(Vector2(x, y), "① 1/29 土城·元厚  ② 2/18—21 太平渡·二郎滩", 9, INK_SOFT); y += 14
		_txt(Vector2(x, y), "③ 3/16—17 茅台      ④ 3/21—22 二郎滩·太平渡", 9, INK_SOFT); y += 20
		_txt(Vector2(x, y), "本图数据", 12 if compact else 13, INK)
		y += 17
		_txt(Vector2(x, y), "四渡路线 %d · 敌军追堵 %d · 关键点位 %d" % [
			GeoData.campaign_routes.size(), GeoData.campaign_kmt_routes.size(),
			GeoData.campaign_waypoints.size() + 4], 9, INK_SOFT)
		y += 15
		_txt(Vector2(x, y), "河道段 %d · 比例尺见左下" % GeoData.rivers.size(), 9, INK_SOFT)
		y += 18
		var note0 := GeoData.relief_source_note(bbox)
		if note0.length() > 34:
			note0 = note0.substr(0, 34) + "…"
		_txt(Vector2(x, y), note0, 9, INK_SOFT)
		y += 17
		_txt(Vector2(x, y), "路线为教学示意，不作逐点行军轨迹。", 9, INK_SOFT); y += 13
		_txt(Vector2(x, y), "渡口/时间据中央党史和文献研究院等权威资料。", 9, INK_SOFT); y += 13
		_txt(Vector2(x, y), "底图非审图成果，不作为边界依据。", 9, INK_SOFT)
		return
	_legend_line(x, y, RED, "→", "红军行动 / 部署"); y += step
	_legend_line(x, y, BLUE, "→", "国民党军行动 / 部署"); y += step
	_legend_line(x, y, GOLD.darkened(0.3), "✕", "交战地点"); y += step
	_legend_line(x, y, Color(0.72, 0.16, 0.10), "◎", "当前关注地点"); y += step
	_legend_line(x, y, RIVER, "〜", "赤水河（OSM 河道层）"); y += step
	_legend_line(x, y, Color(0.42, 0.32, 0.18), "•", "历史地点（含候选点位）"); y += 24 if compact else 30
	_txt(Vector2(x, y), "本图数据", 12 if compact else 13, INK)
	y += 18
	var n_r := GeoData.routes_at(time_sort).size()
	var n_a := GeoData.actions_at(time_sort).size()
	_txt(Vector2(x, y), "t=%.2f · 行动 %d · 路线 %d" % [time_sort, n_a, n_r], 10, INK_SOFT)
	y += 16
	_txt(Vector2(x, y), "地点 %d · 河道段 %d" % [
		GeoData.locations_in(bbox).size(), GeoData.rivers.size()], 10, INK_SOFT)
	y += 16
	var note := GeoData.relief_source_note(bbox)
	if note.length() > 38:
		note = note.substr(0, 38) + "…"
	_txt(Vector2(x, y), note, 9, INK_SOFT)
	y += 20
	var f := GeoData.location(focus_id)
	if not f.is_empty():
		_txt(Vector2(x, y), "关注：" + str(f.get("name", "")), 11, Color(0.48, 0.16, 0.10)); y += 16
		_txt(Vector2(x, y), "精度：" + str(f.get("precision", "")), 9, INK_SOFT); y += 14
		var src := str(f.get("source", ""))
		if src.length() > 34:
			src = src.substr(0, 34) + "…"
		_txt(Vector2(x, y), "来源：" + src, 8, INK_SOFT); y += 16
	_txt(Vector2(x, y), "路线为示意，不作逐点行军轨迹。", 8, INK_SOFT); y += 12
	_txt(Vector2(x, y), "苟坝为候选点位（±300m），审图待核。", 8, INK_SOFT)

func _legend_line(x: float, y: float, col: Color, glyph: String, label: String) -> void:
	_txt(Vector2(x, y + 4), glyph, 15, col)
	_txt(Vector2(x + 26, y + 4), label, 11, INK_SOFT)

func _draw_footer(mr: Rect2) -> void:
	if compact:
		return
	var y := size.y - 16.0
	_txt(Vector2(30, y), "底图：AWS Terrain Tiles / Copernicus DEM·SRTM（离线 hillshade）｜点位与行动：locations_v09 / ops_v09｜非审图，不作为边界依据", 9, Color(0.30, 0.26, 0.20, 0.72))
	draw_line(Vector2(30, mr.end.y + 8), Vector2(size.x - 24, mr.end.y + 8), Color(0.35, 0.30, 0.22, 0.35), 1.0)

func _draw_paper_texture() -> void:
	# 轻纸纹：等距细线，避免大面积纯色
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(0.62, 0.55, 0.42, 0.035), 1.0)
		y += 4.0

# ---------------------------------------------------------------- 文本与裁剪

func _txt(pos: Vector2, text: String, size_px: int, color: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

func _text_width(text: String, size_px: int) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x

func _label(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	if text == "":
		return
	var w := _text_width(text, size_px)
	var box := Rect2(pos + Vector2(-2, -size_px + 2), Vector2(w + 5, size_px + 3))
	draw_rect(box, Color(0.945, 0.915, 0.835, 0.72))
	_txt(pos, text, size_px, color)

## Liang-Barsky 线段裁剪，避免行动线越出图框
func _clip(a: Vector2, b: Vector2, r: Rect2) -> Array:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	var p: Array[float] = [-d.x, d.x, -d.y, d.y]
	var q: Array[float] = [a.x - r.position.x, r.end.x - a.x, a.y - r.position.y, r.end.y - a.y]
	for i in 4:
		if absf(p[i]) < 0.00001:
			if q[i] < 0.0:
				return []
		else:
			var t := q[i] / p[i]
			if p[i] < 0.0:
				t0 = maxf(t0, t)
			else:
				t1 = minf(t1, t)
			if t0 > t1:
				return []
	return [a + d * t0, a + d * t1]
