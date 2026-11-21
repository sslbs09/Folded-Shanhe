extends SceneTree
## river_prep.gd —— V08-M §3/§4：OSM 赤水河线 × DEM 谷底交叉验证 + 河流图层准备。
##
## 两个独立数据源（OSM 矢量河道 vs 地形栅格谷底）一致 → 地理标定成立。
## 输出：data/terrain_real/chishui_river_layer.json（DEM 范内河道线，经纬度）
##       stdout 报告（计入交接报告）
##
## 运行：Godot_console.exe --headless --path . --script res://tools_src/river_prep.gd

const RIVER_JSON := "res://data/terrain_real/chishui_river_osm.json"
const META_PATH := "res://data/terrain_real/chishui_dem_meta.json"
const OUT_LAYER := "res://data/terrain_real/chishui_river_layer.json"

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var meta: Dictionary = _load_json(META_PATH)
	if meta.is_empty():
		print("[RIVER] FAIL 元数据缺失")
		quit(1)
		return
	var geo := GeoMap.new()
	geo.setup_from_meta(meta)
	var dem_img := _stitch(meta)
	geo.dem = dem_img
	geo.dem_w = dem_img.get_width()
	geo.dem_h = dem_img.get_height()
	var t_dem := Time.get_ticks_msec() - t0
	print("[RIVER] DEM就绪 %dx%d (%d ms)" % [geo.dem_w, geo.dem_h, t_dem])
	var river: Dictionary = _load_json(RIVER_JSON)
	var els: Array = river.get("elements", [])
	print("[RIVER] OSM ways: %d" % els.size())

	# ---- 1. 收集 DEM 范内河道点 + 逐点高程 ----
	var segs := []
	var elevs := PackedFloat64Array()
	var valley_diff := PackedFloat64Array()
	for e in els:
		var g: Array = e.get("geometry", [])
		var seg := []
		for pt in g:
			var lon: float = pt.get("lon", 0.0)
			var lat: float = pt.get("lat", 0.0)
			if lon < geo.bbox_west or lon > geo.bbox_east or lat < geo.bbox_south or lat > geo.bbox_north:
				continue
			seg.append([lon, lat])
			var h := geo.elev_at(lon, lat)
			elevs.append(h)
			valley_diff.append(h - _local_min(geo, lon, lat, 1.2))
		if seg.size() >= 2:
			segs.append({"way": e.get("id"), "pts": seg})
	print("[RIVER] 范内河道段: %d, 点: %d" % [segs.size(), elevs.size()])
	if elevs.size() == 0:
		print("[RIVER] FAIL 范围内无河道点")
		quit(1)
		return
	var stats := _stats(elevs)
	var vd := _stats(valley_diff)
	print("[RIVER] 河道点高程: min %.0f / 中位 %.0f / max %.0f m" % [stats["min"], stats["median"], stats["max"]])
	print("[RIVER] 河道点 vs 1.2km邻域谷底差: mean %.0f m / p90 %.0f m / max %.0f m (n=%d)" % [
		vd["mean"], vd["p90"], vd["max"], valley_diff.size()])

	# ---- 2. 城镇坐标核对：到河道线距离 + DEM 高程 ----
	var towns := [
		{"id": "maotai_osm", "lon": 106.3716667, "lat": 27.8547011},
		{"id": "erlang_osm", "lon": 106.1708609, "lat": 28.1487737},
		{"id": "taiping_osm", "lon": 106.0372848, "lat": 28.1392281},
		{"id": "tucheng_osm", "lon": 106.0025970, "lat": 28.2764088},
		{"id": "maotai_old", "lon": 106.203, "lat": 27.793},
		{"id": "erlang_old", "lon": 106.057, "lat": 28.027},
		{"id": "taiping_old", "lon": 106.047, "lat": 28.108},
		{"id": "tucheng_old", "lon": 106.086, "lat": 28.278},
	]
	var town_out := []
	for t in towns:
		var lon: float = t.get("lon", 0.0)
		var lat: float = t.get("lat", 0.0)
		var d := _river_dist(els, lon, lat)
		t["dist_to_river_km"] = d
		if lon >= geo.bbox_west and lon <= geo.bbox_east and lat >= geo.bbox_south and lat <= geo.bbox_north:
			t["dem_elev_m"] = geo.elev_at(lon, lat)
		town_out.append(t)
		print("[RIVER] %s 距河道 %.2f km ｜ DEM高程 %s" % [str(t.get("id", "")).strip_edges(), d, str(t.get("dem_elev_m", "范围外"))])

	# ---- 3. 写河流图层 JSON（经纬度；世界坐标由运行时 GeoMap 转换） ----
	var layer := {
		"schema": "river_layer_v08",
		"source": "OpenStreetMap waterway=river, code=AFA66006, name=赤水河",
		"attribution": "© OpenStreetMap contributors (ODbL)",
		"license_note": "ODbL 署名共享；教学作品可用，需保留署名",
		"fetched": "2026-11-21",
		"honesty": "矢量河道中线（OSM），非官方水文岸线；已与 DEM 谷底交叉验证（见 geo_audit 输出）",
		"segments": segs,
	}
	var lf := FileAccess.open(OUT_LAYER, FileAccess.WRITE)
	if lf == null:
		print("[RIVER] FAIL 写图层失败")
		quit(1)
		return
	lf.store_string(JSON.stringify(layer, " "))
	lf.close()
	print("[RIVER] 图层已写 %s（%d 段）" % [OUT_LAYER, segs.size()])
	print("[RIVER] 总耗时 %d ms" % (Time.get_ticks_msec() - t0))
	quit(0)

# ---------------------------------------------------------------- helpers

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		return v
	return {}


func _stitch(meta: Dictionary) -> Image:
	var cols := int(meta.get("tile_cols", 0))
	var rows := int(meta.get("tile_rows", 0))
	var px := int(meta.get("tile_px", 256))
	var img := Image.create(cols * px, rows * px, false, Image.FORMAT_RGB8)
	for r in range(rows):
		for c in range(cols):
			var tx := int(meta.get("tile_x0", 3252)) + c
			var ty := int(meta.get("tile_y0", 1711)) + r
			var path := "res://data/terrain_real/tiles/tile_%d_%d.png" % [tx, ty]
			if not FileAccess.file_exists(path):
				continue
			var tile := Image.new()
			if tile.load(ProjectSettings.globalize_path(path)) != OK:
				continue
			img.blit_rect(tile, Rect2i(0, 0, px, px), Vector2i(c * px, r * px))
	return img


func _local_min(geo: GeoMap, lon: float, lat: float, radius_km: float) -> float:
	var c := geo.lonlat_to_pxpy(lon, lat)
	var m_per_px := 156543.03392 * cos(deg_to_rad(geo.lat_mid)) / float(1 << geo.zoom)
	var rp := radius_km * 1000.0 / m_per_px
	var best := 1.0e9
	for iy in range(int(max(0.0, c.y - rp)), int(min(float(geo.dem_h - 1), c.y + rp)) + 1):
		for ix in range(int(max(0.0, c.x - rp)), int(min(float(geo.dem_w - 1), c.x + rp)) + 1):
			var cc := geo.dem.get_pixel(ix, iy)
			var h := (float(cc.r8) * 256.0 + float(cc.g8) + float(cc.b8) / 256.0) - 32768.0
			if h < best:
				best = h
	return best


func _river_dist(els: Array, lon: float, lat: float) -> float:
	var best := 1.0e9
	for e in els:
		for pt in e.get("geometry", []):
			var dlon := (float(pt.get("lon", 0.0)) - lon) * geo_km_per_deg_lon(lat)
			var dlat := (float(pt.get("lat", 0.0)) - lat) * 110.82
			var d := sqrt(dlon * dlon + dlat * dlat)
			if d < best:
				best = d
	return best


func geo_km_per_deg_lon(lat: float) -> float:
	return 111.320 * cos(deg_to_rad(lat))


func _stats(arr: PackedFloat64Array) -> Dictionary:
	var a := Array(arr)
	a.sort()
	var s := 0.0
	for v in a:
		s += v
	var med: float = a[a.size() / 2] if a.size() > 0 else 0.0
	var p90: float = a[mini(a.size() - 1, int(a.size() * 0.9))] if a.size() > 0 else 0.0
	return {"min": a[0] if a.size() > 0 else 0.0, "max": a[a.size() - 1] if a.size() > 0 else 0.0,
		"median": med, "p90": p90, "mean": s / maxf(1.0, float(a.size()))}
