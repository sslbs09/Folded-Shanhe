extends Node
## V17：统一历史地理数据层。
##
## 唯一职责：把 V09/V15 已有的地点、行动、示意路线、河道、DEM、时间轴与视野规则
## 收束到一处，供研究室桌 A、桌 B、苟坝会议沙盘与教师网页共用。
## 不新造坐标、不新造路线、不下载新瓦片；精度与不确定性字段原样保留。

const LOC_PATH := "res://data/prototype/locations_v09.json"
const OPS_PATH := "res://data/prototype/ops_v09.json"
const NODES_PATH := "res://data/experience/timeline_nodes.json"
const VIEW_PATH := "res://data/experience/map_view.json"
const RIVER_PATH := "res://data/terrain_real/chishui_river_layer.json"
const BATTLE_MAP_PATH := "res://data/prototype/battle_map_v08.json"
const CAMPAIGN_PATH := "res://data/prototype/campaign_routes_1935.json"
const RELIEF_MANIFEST := "res://data/terrain_real/hillshade/manifest.json"

const DEM_GLOBAL_PATH := "res://data/terrain_real/cache9/v09_global_dem.png"
const DEM_ZG_PATH := "res://data/terrain_real/cache9/v09_zg_dem.png"

const GLOBAL_BBOX_DEFAULT: Array = [104.6, 26.8, 107.3, 29.0]
const ZG_BBOX_DEFAULT: Array = [106.3, 27.35, 107.1, 27.9]
const KM_PER_DEG_LAT := 111.133
const KM_PER_DEG_LON_BASE := 111.320

var locations: Array = []
var location_by_id: Dictionary = {}
var nodes: Array = []
var node_by_id: Dictionary = {}
var lectures: Array = []
var lecture_by_node: Dictionary = {}
var actions: Array = []
var routes: Array = []
var rivers: Array = []
var campaign: Array = []
var campaign_routes: Array = []
var campaign_kmt_routes: Array = []
var campaign_waypoints: Array = []
var campaign_battles: Array = []
var map_view: Dictionary = {}
var relief_layers: Array = []
var global_bbox: Array = GLOBAL_BBOX_DEFAULT.duplicate()
var zg_bbox: Array = ZG_BBOX_DEFAULT.duplicate()

var _dem_cache: Dictionary = {}
var _relief_tex: Dictionary = {}
var _loaded := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_all()

# ---------------------------------------------------------------- 载入

func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		return v as Dictionary
	return {}

func _load_all() -> void:
	if _loaded:
		return
	var view := _read_json(VIEW_PATH)
	if not view.is_empty():
		map_view = view
		if view.has("global_bbox"):
			global_bbox = (view.get("global_bbox", GLOBAL_BBOX_DEFAULT) as Array).duplicate()
	var loc_root := _read_json(LOC_PATH)
	locations = loc_root.get("locations", []) as Array
	var regions: Dictionary = loc_root.get("regions", {})
	if regions.has("zunyi_gouba"):
		var zg: Dictionary = regions.get("zunyi_gouba", {})
		if zg.has("bbox"):
			zg_bbox = (zg.get("bbox", ZG_BBOX_DEFAULT) as Array).duplicate()
	for i in locations.size():
		var l: Dictionary = locations[i]
		l["name"] = str(l.get("historical_name", l.get("location_id", "")))
		l["lon"] = float(l.get("longitude", 0.0))
		l["lat"] = float(l.get("latitude", 0.0))
		location_by_id[str(l.get("location_id", ""))] = l
	var ed := get_node_or_null("/root/Edition")
	var nodes_file := str(ed.call("nodes_path")) if (ed != null and ed.has_method("nodes_path")) else NODES_PATH
	var node_root := _read_json(nodes_file)
	if node_root.is_empty() and nodes_file != NODES_PATH:
		node_root = _read_json(NODES_PATH)
	nodes = node_root.get("nodes", []) as Array
	for i in nodes.size():
		var n: Dictionary = nodes[i]
		n["time_sort"] = float(n.get("sandbox_time", 10.0))
		n["focus"] = str(n.get("location_id", ""))
		node_by_id[str(n.get("id", ""))] = n
	lectures.clear()
	lecture_by_node.clear()
	if ed != null and ed.has_method("load_lectures"):
		var lecs: Variant = ed.call("load_lectures")
		if lecs is Array:
			lectures = (lecs as Array).duplicate(true)
			for item in lectures:
				if item is Dictionary:
					var ld := item as Dictionary
					var nid := str(ld.get("node_id", ""))
					if nid != "":
						lecture_by_node[nid] = ld
	var ops := _read_json(OPS_PATH)
	actions = ops.get("actions", []) as Array
	routes = ops.get("schematic_routes", []) as Array
	var river_root := _read_json(RIVER_PATH)
	rivers = river_root.get("segments", []) as Array
	var battle_root := _read_json(BATTLE_MAP_PATH)
	campaign = battle_root.get("events", []) as Array
	var campaign_root := _read_json(CAMPAIGN_PATH)
	campaign_routes = campaign_root.get("routes", []) as Array
	campaign_kmt_routes = campaign_root.get("kmt_routes", []) as Array
	campaign_waypoints = campaign_root.get("waypoints", []) as Array
	campaign_battles = campaign_root.get("battles", []) as Array
	var manifest := _read_json(RELIEF_MANIFEST)
	relief_layers = manifest.get("layers", []) as Array
	_loaded = true
	print("[GEO] 载入 %d 地点 / %d 章节 / %d 讲读 / %d 行动 / %d 示意路线 / %d 河道段" % [
		locations.size(), nodes.size(), lectures.size(), actions.size(), routes.size(), rivers.size()])

func lecture(nid: String) -> Dictionary:
	return lecture_by_node.get(nid, {}) as Dictionary

func display_title(nid: String) -> String:
	var lec := lecture(nid)
	if not lec.is_empty():
		return "第%d讲 · %s" % [int(lec.get("order", 0)), str(lec.get("short", lec.get("title", node_title(nid))))]
	return node_title(nid)

# ---------------------------------------------------------------- 查询

func location(lid: String) -> Dictionary:
	return location_by_id.get(lid, {}) as Dictionary

func node(nid: String) -> Dictionary:
	return node_by_id.get(nid, {}) as Dictionary

func node_time(nid: String) -> float:
	var n := node(nid)
	return float(n.get("time_sort", 10.0))

func node_title(nid: String) -> String:
	var n := node(nid)
	return str(n.get("title", nid))

func node_date_label(nid: String) -> String:
	var n := node(nid)
	return str(n.get("date_label", ""))

func node_summary(nid: String) -> String:
	var n := node(nid)
	return str(n.get("summary", ""))

func focus_name(fid: String) -> String:
	var l := location(fid)
	if l.is_empty():
		return fid
	return str(l.get("name", fid))

func focus_precision(fid: String) -> String:
	var l := location(fid)
	return str(l.get("precision", "未标注"))

func focus_source(fid: String) -> String:
	var l := location(fid)
	return str(l.get("source", "未登记"))

func node_focus(nid: String) -> String:
	var n := node(nid)
	return str(n.get("focus", ""))

func span_for_node(nid: String) -> float:
	var table: Dictionary = map_view.get("node_span_km", {})
	return float(table.get(nid, map_view.get("default_span_km", 70.0)))

func time_range() -> Vector2:
	return Vector2(float(map_view.get("time_min", 8.0)), float(map_view.get("time_max", 18.0)))

func time_label(t: float) -> String:
	var labels: Array = map_view.get("time_labels", [])
	var best := ""
	for item in labels:
		var d: Dictionary = item
		if t + 0.001 >= float(d.get("t", 0.0)):
			best = str(d.get("label", ""))
	return best if best != "" else "3/10"

func time_key(t: float) -> String:
	var lab := time_label(t)
	var parts := lab.split("/")
	if parts.size() != 2:
		# 回退值：沙盘/DEM 内部数据基线（3 月上旬），仅用于军事图层时间轴；
		# 不是当前教学历史日期（教学日期取自节点 date_label，见 research_room._update_objective）。
		return "1935-03-10"
	return "1935-%02d-%02d" % [int(parts[0]), int(parts[1])]

## 教师浏览器与 Godot 共用的视野规则：以关注地点为中心，长边 span_km，宽高比来自 map_view.json
func bbox_around(lon: float, lat: float, span_km: float) -> Array:
	var aspect := float(map_view.get("aspect", 1.42))
	var half_w := span_km * 0.5
	var half_h := half_w / aspect
	var km_lon := KM_PER_DEG_LON_BASE * cos(deg_to_rad(lat))
	var dlon := half_w / maxf(1.0, km_lon)
	var dlat := half_h / KM_PER_DEG_LAT
	return [lon - dlon, lat - dlat, lon + dlon, lat + dlat]

func bbox_for_state(s: Dictionary) -> Array:
	var scope := str(s.get("map_scope", ""))
	var focus := str(s.get("focus_location", ""))
	var chapter := str(s.get("chapter_id", ""))
	if scope == "":
		scope = "global" if focus == "" else "event"
	if scope == "global":
		return global_bbox.duplicate()
	if focus == "":
		focus = node_focus(chapter)
	if focus == "":
		focus = "gouba"
	var l := location(focus)
	if l.is_empty():
		return global_bbox.duplicate()
	return bbox_around(float(l.get("lon", 106.5)), float(l.get("lat", 27.7)), span_for_node(chapter))

func bbox_center(bbox: Array) -> Vector2:
	return Vector2((float(bbox[0]) + float(bbox[2])) * 0.5, (float(bbox[1]) + float(bbox[3])) * 0.5)

func bbox_contains(bbox: Array, lon: float, lat: float, margin: float = 0.0) -> bool:
	return lon >= float(bbox[0]) - margin and lon <= float(bbox[2]) + margin \
		and lat >= float(bbox[1]) - margin and lat <= float(bbox[3]) + margin

func bbox_span_km(bbox: Array) -> float:
	var c := bbox_center(bbox)
	return (float(bbox[2]) - float(bbox[0])) * KM_PER_DEG_LON_BASE * cos(deg_to_rad(c.y))

func bbox_aspect(bbox: Array) -> float:
	var c := bbox_center(bbox)
	var w := (float(bbox[2]) - float(bbox[0])) * KM_PER_DEG_LON_BASE * cos(deg_to_rad(c.y))
	var h := (float(bbox[3]) - float(bbox[1])) * KM_PER_DEG_LAT
	return w / maxf(0.001, h)

# ---------------------------------------------------------------- 投影

func project(lon: float, lat: float, bbox: Array) -> Vector2:
	return Vector2(
		(lon - float(bbox[0])) / (float(bbox[2]) - float(bbox[0])),
		(float(bbox[3]) - lat) / (float(bbox[3]) - float(bbox[1])))

func unproject(u: float, v: float, bbox: Array) -> Vector2:
	return Vector2(
		float(bbox[0]) + u * (float(bbox[2]) - float(bbox[0])),
		float(bbox[3]) - v * (float(bbox[3]) - float(bbox[1])))

## 经纬度 → 屏幕/纹理像素（bbox 左上为 0,0）
func project_px(lon: float, lat: float, bbox: Array, size: Vector2) -> Vector2:
	var uv := project(lon, lat, bbox)
	return Vector2(uv.x * size.x, uv.y * size.y)

func locations_in(bbox: Array) -> Array:
	var out: Array = []
	for l in locations:
		var d: Dictionary = l
		if bbox_contains(bbox, float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), 0.02):
			out.append(d)
	return out

# ---------------------------------------------------------------- 时间门控

func actions_at(t: float) -> Array:
	var out: Array = []
	for a in actions:
		var d: Dictionary = a
		if float(d.get("time_sort", 0.0)) <= t + 0.001:
			out.append(d)
	return out

func routes_at(t: float) -> Array:
	var out: Array = []
	for r in routes:
		var d: Dictionary = r
		if float(d.get("time_sort", 0.0)) <= t + 0.001:
			out.append(d)
	return out

func route_points_inside(points: Array, bbox: Array) -> Array:
	var out: Array = []
	for p in points:
		if p is Array and (p as Array).size() >= 2:
			var arr: Array = p
			var lon := float(arr[0])
			var lat := float(arr[1])
			if bbox_contains(bbox, lon, lat, 0.25):
				out.append([lon, lat])
	return out

func actions_in_view(t: float, bbox: Array) -> Array:
	var out: Array = []
	for a in actions_at(t):
		var d: Dictionary = a
		var loc := _action_location(d)
		if loc.is_empty():
			continue
		if bbox_contains(bbox, float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), 0.05):
			out.append(d)
	return out

func action_location(a: Dictionary) -> Dictionary:
	return _action_location(a)

func _action_location(a: Dictionary) -> Dictionary:
	var raw := str(a.get("location", ""))
	if location_by_id.has(raw):
		return location(raw)
	for lid in location_by_id:
		if raw.find(str(lid)) >= 0:
			return location(str(lid))
	if raw.find("gouba") >= 0:
		return location("gouba")
	return {}

func battle_sites(t: float) -> Array:
	var out: Array = []
	if t >= 14.9:
		out.append({"id": "lubanchang", "label": "3/15 鲁班场战斗", "location": "lubanchang"})
	if t >= 8.0 and t < 9.0:
		out.append({"id": "tucheng", "label": "1/28 土城战斗（前史）", "location": "tucheng"})
	return out

## 四次渡河事件（battle_map_v08）：只给渡口与阶段，不补画无史料的分段路线
func campaign_in(bbox: Array) -> Array:
	var out: Array = []
	for item in campaign:
		var e: Dictionary = item
		var crossings: Array = e.get("crossings", []) as Array
		var pts: Array = []
		for cid in crossings:
			var l := location(str(cid))
			if l.is_empty():
				continue
			if bbox_contains(bbox, float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), 0.02):
				pts.append(l)
		if pts.is_empty():
			continue
		out.append({"order": int(e.get("order", 0)), "title": str(e.get("title", "")),
			"date": str(e.get("date_label", "")), "points": pts})
	return out

# ---------------------------------------------------------------- 山体阴影与 DEM

func relief_for(bbox: Array) -> Dictionary:
	for layer in relief_layers:
		var d: Dictionary = layer
		var lb: Array = d.get("bbox", [])
		if lb.size() < 4:
			continue
		if float(bbox[0]) >= float(lb[0]) - 0.0001 and float(bbox[2]) <= float(lb[2]) + 0.0001 \
				and float(bbox[1]) >= float(lb[1]) - 0.0001 and float(bbox[3]) <= float(lb[3]) + 0.0001:
			return d
	return relief_layers[0] if relief_layers.size() > 0 else {}

func relief_texture(bbox: Array) -> Texture2D:
	var layer := relief_for(bbox)
	return relief_texture_by_id(str(layer.get("id", "global")))

func relief_texture_by_id(lid: String) -> Texture2D:
	if _relief_tex.has(lid) and _relief_tex[lid] != null:
		return _relief_tex[lid] as Texture2D
	var path := "res://data/terrain_real/hillshade/%s_relief.jpg" % lid
	var tex: Resource = load(path)
	if tex is Texture2D:
		_relief_tex[lid] = tex
		return tex as Texture2D
	return null

func relief_source_note(bbox: Array) -> String:
	var layer := relief_for(bbox)
	var z := int(layer.get("zoom", 10))
	var mpp := float(layer.get("m_per_px", 135.0))
	var note := str(layer.get("note", ""))
	return "地形底图 z%d（约 %.0f m/px）· %s" % [z, mpp, note]

func dem_kind_for(lon: float, lat: float) -> String:
	if bbox_contains(zg_bbox, lon, lat):
		return "zg"
	return "global"

func _load_dem(kind: String) -> Image:
	if _dem_cache.has(kind) and _dem_cache[kind] != null:
		return _dem_cache[kind] as Image
	var img: Image = null
	if kind == "zg":
		img = ImageIO.load_image(DEM_ZG_PATH)
	else:
		img = ImageIO.load_image(DEM_GLOBAL_PATH)
	if img == null:
		push_warning("V17 DEM 载入失败：%s" % kind)
	_dem_cache[kind] = img
	return img

func dem_resolution(kind: String) -> float:
	var bbox: Array = zg_bbox if kind == "zg" else global_bbox
	var layer := relief_for(bbox)
	return float(layer.get("m_per_px", 135.0))

## 双线性采样；返回米。失败返回 -9999。
func elev_at(lon: float, lat: float) -> float:
	var kind := dem_kind_for(lon, lat)
	var img := _load_dem(kind)
	if img == null:
		return -9999.0
	var bbox: Array = zg_bbox if kind == "zg" else global_bbox
	if not bbox_contains(bbox, lon, lat):
		return -9999.0
	var zoom := 12 if kind == "zg" else 10
	var p := _lonlat_to_dem_px(lon, lat, bbox, zoom)
	var w := img.get_width()
	var h := img.get_height()
	var x0 := clampi(int(floor(p.x)), 0, w - 2)
	var y0 := clampi(int(floor(p.y)), 0, h - 2)
	var fx := clampf(p.x - float(x0), 0.0, 1.0)
	var fy := clampf(p.y - float(y0), 0.0, 1.0)
	var h00 := _decode(img.get_pixel(x0, y0))
	var h10 := _decode(img.get_pixel(x0 + 1, y0))
	var h01 := _decode(img.get_pixel(x0, y0 + 1))
	var h11 := _decode(img.get_pixel(x0 + 1, y0 + 1))
	var top := lerpf(h00, h10, fx)
	var bot := lerpf(h01, h11, fx)
	return lerpf(top, bot, fy)

func _decode(c: Color) -> float:
	return c.r8 * 256.0 + c.g8 + c.b8 / 256.0 - 32768.0

func _lonlat_to_dem_px(lon: float, lat: float, bbox: Array, zoom: int) -> Vector2:
	var n := float(1 << zoom)
	var gx := (lon + 180.0) / 360.0 * n * 256.0
	var la := deg_to_rad(lat)
	var gy := (1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * n * 256.0
	var tx := int((float(bbox[0]) + 180.0) / 360.0 * n)
	var ty := _lat_to_tile_y(float(bbox[3]), zoom)
	return Vector2(gx - float(tx) * 256.0, gy - float(ty) * 256.0)

func _lat_to_tile_y(lat: float, zoom: int) -> int:
	var la := deg_to_rad(lat)
	return int((1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * float(1 << zoom))

# ---------------------------------------------------------------- 自检

## 三个有既有数据依据的控制点：经纬度 → 视野 uv → 反算经纬度，记录误差
func verify_control_points() -> bool:
	var ids := ["gouba", "dagu_xinchang", "lubanchang"]
	var bbox_n4 := bbox_for_state({"chapter_id": "N4_gouba", "focus_location": "dagu_xinchang", "map_scope": "event"})
	var ok := true
	for lid in ids:
		var l := location(lid)
		if l.is_empty():
			ok = false
			continue
		var lon := float(l.get("lon", 0.0))
		var lat := float(l.get("lat", 0.0))
		var uv := project(lon, lat, bbox_n4)
		var back := unproject(uv.x, uv.y, bbox_n4)
		var km_lon := KM_PER_DEG_LON_BASE * cos(deg_to_rad(lat))
		var err_m := Vector2((back.x - lon) * km_lon, (back.y - lat) * KM_PER_DEG_LAT).length() * 1000.0
		var layer := relief_for(bbox_n4)
		var inside := bbox_contains(bbox_n4, lon, lat)
		print("[V17GEO] %s lon=%.4f lat=%.4f uv=(%.4f,%.4f) roundtrip_err=%.3fm bbox=%s layer=%s inside=%s" % [
			lid, lon, lat, uv.x, uv.y, err_m, str(bbox_n4), str(layer.get("id", "?")), str(inside)])
		if err_m > 1.0 or not inside:
			ok = false
	return ok

func verify_time_gates() -> bool:
	var ok := true
	for t in [9.0, 10.2, 11.1, 14.9, 16.5]:
		var a := actions_at(t).size()
		var r := routes_at(t).size()
		print("[V17GATE] t=%.1f time_key=%s actions=%d routes=%d" % [t, time_key(t), a, r])
		if t < 10.0 and (a < 1 or r < 0):
			ok = false
	return ok
# One gate for paper, reader and terrain. Dates describe knowledge, not sandbox time.
func map_access(s: Dictionary) -> Dictionary:
	var out := s.duplicate(true)
	var chapter := str(s.get("chapter_id", "N1_zunyi"))
	var early: bool = chapter in map_view.get("early_chapters", ["N1_zunyi", "N2_tucheng", "N3_zhaxi"])
	var free := str(s.get("learning_mode", "course")) == "free_browse"
	var review := free or (chapter == str(map_view.get("course_review_chapter", "N7_sidu")) and bool(s.get("course_completed", false)) and bool(s.get("campaign_review", false)))
	var cutoffs: Dictionary = map_view.get("chapter_cutoffs", {})
	var revealed: Dictionary = map_view.get("chapter_revealed_cutoffs", {})
	var ceiling := str(revealed.get(chapter, "1935-01-15")) if bool(s.get("stage_revealed", false)) else str(cutoffs.get(chapter, "1935-01-15"))
	out["historical_cutoff"] = str(map_view.get("course_review_cutoff", "1935-03-31")) if review else ceiling
	out["campaign_review"] = review
	out["learning_mode"] = "free_browse" if free else "course"
	var full_layers: Array = map_view.get("default_layers", ["terrain", "red_ops", "kmt_ops", "battle_sites"])
	var requested_layers: Array = s.get("layers", full_layers)
	if free:
		out["layers"] = full_layers.duplicate()
	elif early:
		# 前三个阶段未揭示时只显示地形；学生揭示后允许显示已完成的渡河阶段徽标。
		out["layers"] = requested_layers.duplicate() if bool(s.get("stage_revealed", false)) else ["terrain"]
	else:
		out["layers"] = requested_layers.duplicate()
	# The military axis contains March observations only; never let teacher time advance a course stage.
	var time_ceiling := float((map_view.get("node_end_time", {}) as Dictionary).get(chapter, node_time(chapter))) if bool(s.get("stage_revealed", false)) else node_time(chapter)
	out["time_sort"] = 99.0 if review else clampf(float(s.get("time_sort", node_time(chapter))), float(map_view.get("time_min", 8.0)), time_ceiling)
	out["chapter_id"] = chapter
	if chapter != str(map_view.get("meeting_chapter", "N4_gouba")):
		out["scene_mode"] = "research_room"
	return out

func campaign_visible(s: Dictionary) -> Array:
	var access := map_access(s)
	var result: Array = []
	var active_layers: Array = access.get("layers", [])
	if not active_layers.has("red_ops"):
		return result
	for item in campaign_routes:
		var event: Dictionary = item
		# Use completion dates so an unfinished crossing is never presented as a completed result.
		if str(event.get("available_from", "9999")) <= str(access.get("historical_cutoff", "")):
			result.append(event)
	return result


## B2-源级路线段：只返回已完成阶段的主纵队行动方向。
## 每个 segment 带 route_id/title/date_note/unit/source_date/points，供二维与三维共用。
func campaign_route_segments(s: Dictionary) -> Array:
	var out: Array = []
	var cutoff := str(map_access(s).get("historical_cutoff", ""))
	for item in campaign_visible(s):
		var event: Dictionary = item
		var segments: Array = event.get("segments", []) as Array
		for raw in segments:
			if not raw is Dictionary:
				continue
			var seg: Dictionary = (raw as Dictionary).duplicate(true)
			# 事件已完成，不代表其中每一段都已发生：C2 的“过河后向黔北展开”
			# 是 2/25，不能在 2/21 的二渡阶段提前画出来。
			var seg_from := str(seg.get("available_from", ""))
			if seg_from != "" and seg_from > cutoff:
				continue
			seg["route_id"] = str(event.get("id", ""))
			seg["order"] = int(event.get("order", 0))
			seg["title"] = str(event.get("title", ""))
			seg["date_label"] = str(event.get("date_label", ""))
			out.append(seg)
	return out


func campaign_route_segment_count(s: Dictionary) -> int:
	return campaign_route_segments(s).size()


## 所有已完成路线的原始点，用于越界/配准审计；不去重、不插值。
func campaign_route_points(s: Dictionary) -> Array:
	var out: Array = []
	for seg in campaign_route_segments(s):
		var points: Array = (seg as Dictionary).get("points", []) as Array
		for p in points:
			if p is Array and (p as Array).size() >= 2:
				out.append([float((p as Array)[0]), float((p as Array)[1])])
	return out
