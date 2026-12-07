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
var access_state: Dictionary = {}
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
	if not _valid_bbox(p_bbox):
		push_warning("[FieldMapPainter] 拒绝非法 bbox: %s" % str(p_bbox))
		return
	bbox = p_bbox.duplicate()
	focus_id = p_focus
	time_sort = p_time
	chapter_id = p_chapter
	layers = p_layers.duplicate()
	scope = p_scope
	queue_redraw()

func _valid_bbox(b: Array) -> bool:
	if b.size() != 4:
		return false
	for v in b:
		var t := typeof(v)
		if t != TYPE_FLOAT and t != TYPE_INT:
			return false
		if not is_finite(float(v)):
			return false
	return float(b[2]) > float(b[0]) and float(b[3]) > float(b[1])

# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	_draw_paper_texture()
	# 双线档案边框
	draw_rect(Rect2(Vector2(13, 13), size - Vector2(26, 26)), INK, false, 2.6)
	draw_rect(Rect2(Vector2(18, 18), size - Vector2(36, 36)), INK_SOFT, false, 1.0)
	var title := "四渡赤水 · 历史地图查阅"
	var gate := GeoData.map_access(access_state if not access_state.is_empty() else {"chapter_id": chapter_id, "time_sort": time_sort, "layers": layers})
	var sub := "课程地点定位｜当前：%s｜史实截止到 %s" % [GeoData.node_title(chapter_id), str(gate.get("historical_cutoff", ""))]
	if chapter_id == "N7_sidu" and not bool(gate.get("campaign_review", false)):
		sub = "课程地点定位｜%s｜历史节点 %s｜沙盘时间轴止于 3/18" % [
			GeoData.node_title(chapter_id), GeoData.node_date_label(chapter_id)]
	if bool(gate.get("campaign_review", false)):
		sub = "完整战役复盘 · 1935年1—3月｜史料截止 3/31｜沙盘止于 3/18｜" + ("独立自由查阅" if str(gate.get("learning_mode", "")) == "free_browse" else "课程完成后复盘")
	_txt(Vector2(30, 44), title, 29, INK)
	_txt(Vector2(30, 72), sub, 18, INK_SOFT)
	var mr := map_rect()
	_placed.clear()
	_label_bounds = mr.grow(-2.0)
	_draw_relief(mr)
	_draw_graticule(mr)
	_draw_rivers(mr)
	if overview:
		_draw_focus(mr)
		_draw_campaign_routes(mr)
		_draw_campaign(mr)
		_draw_campaign_places(mr)
	else:
		_draw_routes(mr)
		_draw_actions(mr)
		_draw_battles(mr)
		_draw_campaign(mr)
		_draw_locations(mr)
	if not overview:
		_draw_focus(mr)
	_draw_map_frame(mr)
	_draw_legend(mr)
	_draw_footer(mr)

func map_rect() -> Rect2:
	var legend_w := 346.0
	var left := 24.0 if compact else 30.0
	var top := 98.0
	var bottom := 58.0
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

func set_access_state(s: Dictionary) -> void:
	access_state = GeoData.map_access(s)
	layers = (access_state.get("layers", ["terrain"]) as Array).duplicate()
	time_sort = float(access_state.get("time_sort", 8.0))
	chapter_id = str(access_state.get("chapter_id", "N1_zunyi"))
	queue_redraw()

func _visible_campaign() -> Array:
	return GeoData.campaign_visible(_campaign_access_state())


func _campaign_access_state() -> Dictionary:
	var st: Dictionary = access_state if not access_state.is_empty() else {"chapter_id": chapter_id, "time_sort": time_sort, "layers": layers}
	# 前三个阶段以地形为主；一旦学生揭示史实，二维读图应能显示已完成的渡河阶段，
	# 否则会出现“已揭示二渡、右侧仍写后续未开放”的自相矛盾。
	if bool(st.get("stage_revealed", false)):
		var active: Array = st.get("layers", []) as Array
		if not active.has("red_ops"):
			var st2 := st.duplicate(true)
			var active2: Array = active.duplicate()
			active2.append("red_ops")
			st2["layers"] = active2
			st = st2
	return st

func _draw_campaign_places(mr: Rect2) -> void:
	_draw_locations(mr)

func _label_place(pos: Vector2, text: String, color: Color, size_px: int) -> bool:
	if text == "":
		return false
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
		_draw_label_box(r.position, text, color, size_px)
		_placed.append(r)
		return true
	return false

func _draw_label_box(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	var w := _text_width(text, size_px) + 6.0
	var h := float(size_px) + 5.0
	var r := Rect2(pos, Vector2(w, h))
	draw_rect(r, Color(0.965, 0.935, 0.855, 0.94))
	draw_rect(r, Color(0.42, 0.34, 0.22, 0.38), false, 0.7)
	_txt(r.position + Vector2(3, float(size_px) - 1), text, size_px, color)

## 近河小地名（九溪口等）与相邻渡口过近，自动避让会放不下；用引线把
## 标签移到空白处，保证任务卡要求“在桌 A 找到”的地名确实可见。
func _label_with_leader(p: Vector2, text: String, off: Vector2) -> void:
	var w := _text_width(text, 16) + 6.0
	var h := 21.0
	var lp := p + off
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p + Vector2(-w - off.x, off.y)
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p + Vector2(off.x, -h - 8)
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p - Vector2(w * 0.5, h + 8)
	var r := Rect2(lp, Vector2(w, h))
	var attach := Vector2(clampf(p.x, r.position.x, r.end.x), r.position.y if p.y < r.position.y else r.end.y)
	draw_line(p, attach, Color(0.42, 0.34, 0.22, 0.55), 1.0)
	_draw_label_box(lp, text, INK, 16)
	_placed.append(r)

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

func _draw_campaign_routes(mr: Rect2) -> void:
	if scope != "global":
		return
	var st := _campaign_access_state()
	var segments := GeoData.campaign_route_segments(st)
	if segments.is_empty():
		return
	var route_col := Color(0.55, 0.13, 0.10, 0.70)
	for raw in segments:
		var seg: Dictionary = raw
		var route_id := str(seg.get("route_id", ""))
		var pts: Array = seg.get("points", []) as Array
		if pts.size() < 2:
			continue
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		var drew := false
		var width := 2.6 if chapter_id == "N7_sidu" and route_id == "C4" else 2.0
		for i in range(1, pts.size()):
			var a := _p(float(pts[i - 1][0]), float(pts[i - 1][1]), mr)
			var b := _p(float(pts[i][0]), float(pts[i][1]), mr)
			var clipped := _clip(a, b, mr)
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_line(ca, cb, route_col, width, true)
			last_a = ca
			last_b = cb
			drew = true
		if not drew:
			continue
		_arrowhead(last_b, last_b - last_a, route_col)
		if chapter_id == "N7_sidu" and route_id == "C4":
			var start := _p(float(pts[0][0]), float(pts[0][1]), mr)
			if mr.has_point(start):
				draw_circle(start, 3.6, route_col)
				_label(start + Vector2(8, 18), "西岸集结", route_col.darkened(0.12), 13)


func _draw_campaign(mr: Rect2) -> void:
	if scope != "global":
		return
	for item in _visible_campaign():
		var event: Dictionary = item
		var order := int(event.get("order", 0))
		var ids: Array = event.get("crossings", [])
		var primary := str(event.get("primary_crossing", ""))
		if primary == "" and not ids.is_empty():
			primary = str(ids[0])
		if primary == "":
			continue
		var place := GeoData.location(primary)
		if place.is_empty():
			continue
		var p := _p(float(place.get("lon", 0)), float(place.get("lat", 0)), mr)
		if not mr.has_point(p):
			continue
		# One stage badge per event. 2 and 4 share the Taiping area: 2 sits on the
		# C2 approach west of the label, 4 sits on the short C4 line toward
		# 二郎滩. This avoids stacking 1/2 above 土城 and keeps 2 off the C4 line.
		var offset := Vector2(-40, 12) if order == 2 else (Vector2(26, 24) if order == 4 else Vector2(-22, -22))
		# 徽标与本阶段关注点同一渡口时，向外再让一圈，避免盖住关注圆环。
		if primary == focus_id and offset.length() > 0.1:
			offset = offset.normalized() * 46.0
		var badge := p + offset
		draw_line(p, badge, RED, 1.5)
		draw_circle(badge, 13, PAPER.lightened(0.2))
		draw_arc(badge, 13, 0, TAU, 32, RED, 2)
		_txt(badge + Vector2(-5, 6), str(order), 18, RED)
		_placed.append(Rect2(badge - Vector2(15, 15), Vector2(30, 30)))

func _draw_locations(mr: Rect2) -> void:
	for l in GeoData.locations_in(bbox):
		var d: Dictionary = l
		if str(d.get("location_id", "")) == focus_id:
			continue
		var p := _p(float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), mr)
		var precise := str(d.get("precision", "")).find("推定") < 0
		draw_circle(p, 3.2, Color(0.42, 0.32, 0.18) if precise else Color(0.52, 0.48, 0.40))
		draw_circle(p, 1.2, Color(0.96, 0.93, 0.84))
		var name := str(d.get("name", ""))
		if not precise:
			name += "（推定）"
		if compact and not ["gouba", "dagu_xinchang", "lubanchang", "maotai", "tucheng", "zunyi_site"].has(str(d.get("location_id", ""))):
			continue
		if str(d.get("location_id", "")) == "jiuxikou":
			# 1/29 一渡阶段还没有二渡的九溪口事象；只保留地理点，不提前放
			# 这个后阶段渡口的名称。
			if chapter_id in ["N1_zunyi", "N2_tucheng"]:
				continue
			_label_with_leader(p, name, Vector2(76, -42))
			continue
		_label_place(p, name, INK, 16)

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
	_label_place(p, GeoData.focus_name(focus_id), INK, 16)
	# 关注点名称固定在地图左上角；贴着圆环放会压住渡口、徽标与路线。
	var note := "◎ 当前关注：%s" % GeoData.focus_name(focus_id)
	var nw := _text_width(note, 16) + 14.0
	var nr := Rect2(mr.position + Vector2(12, 12), Vector2(nw, 27))
	draw_rect(nr, Color(0.96, 0.94, 0.87, 0.94))
	draw_rect(nr, Color(0.72, 0.16, 0.10, 0.55), false, 1.0)
	_txt(nr.position + Vector2(7, 16), note, 16, RED.darkened(0.2))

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

func _draw_legend(_mr: Rect2) -> void:
	var x := size.x - 342.0
	var y := 124.0
	draw_rect(Rect2(x - 14, 98, 326, size.y - 156), Color(0.96, 0.94, 0.87, 0.98))
	_txt(Vector2(x, y), "读图与历史时序", 21, INK)
	y += 34
	_legend_line(x, y, RED, "→", "渡河阶段 + 主纵队行动方向"); y += 30
	_legend_line(x, y, RIVER, "〜", "河道 · OpenStreetMap"); y += 30
	_legend_line(x, y, INK, "•", "地点 · 现代坐标 / 灰点推定"); y += 30
	_legend_line(x, y, RED, "◎", "当前关注地点"); y += 40
	var events := _visible_campaign()
	if events.is_empty():
		_txt(Vector2(x, y), "本阶段先看地形与地点", 18, INK); y += 30
		_txt(Vector2(x, y), "渡河路线会在阶段完成后出现。", 16, INK_SOFT); y += 30
	else:
		for item in events:
			var event: Dictionary = item
			_txt(Vector2(x, y), "%d  %s · %s" % [int(event.get("order", 0)), str(event.get("title", "")), str(event.get("date_label", ""))], 17, RED); y += 28
			for line_index in (event.get("summary_lines", []) as Array).size():
				var line := str(event.get("summary_lines", [])[line_index])
				if line_index == 0:
					line = ("← " + line) if str(event.get("direction", "")) == "west" else (line + " →")
				_txt(Vector2(x + 8, y), str(line), 16, INK); y += 25
			y += 14
	if chapter_id != "N7_sidu" and not events.is_empty():
		_txt(Vector2(x, y + 6), "C1 线经太平渡—二郎滩走廊西转，", 14, INK_SOFT); y += 24
		_txt(Vector2(x, y + 6), "不是在这两处渡河。", 14, INK_SOFT); y += 24
	_txt(Vector2(x, y + 8), "路线源：天地图“图”步长征路", 14, INK_SOFT); y += 26
	_txt(Vector2(x, y + 8), "源图审图号：GS（2026）5208号", 14, INK_SOFT); y += 30
	_txt(Vector2(x, y), "按部队/日期分段；非逐日 GPS 轨迹", 15, INK_SOFT); y += 28
	_txt(Vector2(x, y), "教学示意 · 非精确复原 · 非审图成果", 15, INK_SOFT); y += 28
	if chapter_id == "N7_sidu":
		_txt(Vector2(x, y), "沙盘时间轴止于 3/18；3/21—22 为文字复盘。", 14, INK_SOFT); y += 24
		_txt(Vector2(x, y), "C4 为复盘叠加线，不代表沙盘时轴推进。", 14, INK_SOFT); y += 24
		_txt(Vector2(x, y), "C4 线到太平渡方向；二郎滩只标地名。", 14, INK_SOFT); y += 24
		_txt(Vector2(x, y), "林滩（淋滩）位置待核实，只写地名、不标点。", 14, INK_SOFT); y += 24

func _legend_line(x: float, y: float, col: Color, glyph: String, label: String) -> void:
	_txt(Vector2(x, y + 4), glyph, 15, col)
	_txt(Vector2(x + 26, y + 4), label, 16, INK_SOFT)

func _draw_footer(mr: Rect2) -> void:
	if compact:
		return
	var y := size.y - 32.0
	_txt(Vector2(30, y), "底图：AWS Terrain Tiles（DEM）· 河道：© OpenStreetMap contributors · 地点为候选位置｜教学示意，非精确还原，非审图成果", 14, INK_SOFT)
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
