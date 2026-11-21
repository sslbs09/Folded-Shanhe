extends SceneTree
## geo_audit_v12.gd —— GeoAudit-01 可复跑检查（离线，不改运行时逻辑）。
##
## 检查项：
##   A1 坐标系元数据：WGS84 声明存在、未应用 GCJ-02 偏移
##   A2 全部地点落在全域参照系 bbox 内
##   A3 区域覆盖：苟坝在 zunyi_gouba 高精度块内；打鼓新场在块外（记录距离，供 VR-01 决策）
##   A4 GeoMap 经纬↔世界回环误差 < 1e-4°
##   A5 关键点 DEM 高程落在可解释区间（苟坝 900–1300、打鼓新场 850–1000、茅台 400–600）
##   A6 全局(z10) 与 局部(z12) DEM 在共享点差异 ≤ 30 m（同一 AWS 源、不同分辨率）
##   A7 局部块 DEM 尺寸与声明 bbox/zoom 一致
##   A8 缓存 DEM 无未修补负值（抽样 1/8 像素）
##
## 运行：Godot_console.exe --headless --path . --script res://tools_src/geo_audit_v12.gd

const LOC_JSON := "res://data/prototype/locations_v09.json"
const DEM_META := "res://data/terrain_real/chishui_dem_meta.json"
const GLOBAL_DEM := "res://data/terrain_real/cache9/v09_global_dem.png"
const ZG_DEM := "res://data/terrain_real/cache9/v09_zg_dem.png"
const OUT_JSON := "res://docs/evidence/GEOAUDIT/geo_audit_report.json"

const ZG_META := {"bbox_west": 106.3, "bbox_south": 27.35, "bbox_east": 107.1, "bbox_north": 27.9, "zoom": 12}
const GLOBAL_META := {"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10}

var checks := {}
var details := {}
var fails: Array = []

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://docs/evidence/GEOAUDIT"))
	var loc := _json(LOC_JSON)
	var meta := _json(DEM_META)
	_check_crs(loc, meta)
	_check_bbox(loc)
	_check_coverage(loc)
	_check_loop(loc)
	_check_elev(loc)
	_check_alignment()
	_check_region_size()
	_check_negative(ZG_DEM, "zg")
	_check_negative(GLOBAL_DEM, "global")
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var result := "PASS" if fails.is_empty() else "FAIL"
	print("[GEOAUDIT] ", checks)
	print("[GEOAUDIT] details ", JSON.stringify(details))
	var f := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"generated": Time.get_datetime_string_from_system(false, true),
			"result": result, "checks": checks, "details": details,
		}, "  "))
		f.close()
	print("GEOAUDIT_%s" % result)
	quit(0 if fails.is_empty() else 1)

func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	return v if v is Dictionary else {}

func _load_dem(path: String) -> Image:
	var img := Image.new()
	if img.load(ProjectSettings.globalize_path(path)) != OK:
		return null
	return img

func _decode(c: Color) -> float:
	return (float(c.r8) * 256.0 + float(c.g8) + float(c.b8) / 256.0) - 32768.0

func _elev(geo: GeoMap, lon: float, lat: float) -> float:
	return geo.elev_at(lon, lat)

# A1 -------------------------------------------------------------------
func _check_crs(loc: Dictionary, meta: Dictionary) -> void:
	var lc: Dictionary = loc.get("crs", {})
	var mc: Dictionary = meta.get("crs", {})
	var ok: bool = str(lc.get("geographic", "")) == "WGS84 (EPSG:4326)" \
		and not bool(lc.get("gcj02_applied", true)) \
		and str(mc.get("geographic", "")) == "WGS84 (EPSG:4326)" \
		and not bool(mc.get("gcj02_applied", true))
	checks["A1_crs_wgs84_no_gcj"] = ok
	details["crs"] = {"locations": lc, "dem": mc}

# A2 -------------------------------------------------------------------
func _check_bbox(loc: Dictionary) -> void:
	var g := GeoMap.new()
	g.setup_from_meta(GLOBAL_META)
	var bad: Array = []
	for l in loc.get("locations", []):
		var lo := float((l as Dictionary).get("longitude", 0.0))
		var la := float((l as Dictionary).get("latitude", 0.0))
		if lo < g.bbox_west or lo > g.bbox_east or la < g.bbox_south or la > g.bbox_north:
			bad.append(str((l as Dictionary).get("location_id", "")))
	checks["A2_all_in_global_bbox"] = bad.is_empty()
	details["outside_global"] = bad

# A3 -------------------------------------------------------------------
func _check_coverage(loc: Dictionary) -> void:
	var zg_w := float(ZG_META["bbox_west"])
	var zp := GeoMap.new()
	zp.setup_from_meta(ZG_META)
	var gouba_in := false
	var dagu_in := false
	var dagu_out_km := 0.0
	for l in loc.get("locations", []):
		var ld := l as Dictionary
		var lo := float(ld.get("longitude", 0.0))
		var la := float(ld.get("latitude", 0.0))
		var inside := lo >= float(ZG_META["bbox_west"]) and lo <= float(ZG_META["bbox_east"]) \
			and la >= float(ZG_META["bbox_south"]) and la <= float(ZG_META["bbox_north"])
		if str(ld.get("location_id", "")) == "gouba":
			gouba_in = inside
		elif str(ld.get("location_id", "")) == "dagu_xinchang":
			dagu_in = inside
			if not inside:
				dagu_out_km = (zg_w - lo) * 111.320 * cos(deg_to_rad(la))
	checks["A3_gouba_in_local_block"] = gouba_in
	# 打鼓新场在块外是已知覆盖缺口，不是错误：断言“确实记录到了这个缺口”
	checks["A3_gap_recorded"] = (not dagu_in) and dagu_out_km > 5.0 and dagu_out_km < 12.0
	details["coverage"] = {"gouba_in_zg": gouba_in, "dagu_in_zg": dagu_in,
		"dagu_outside_km": snappedf(dagu_out_km, 0.1)}

# A4 -------------------------------------------------------------------
func _check_loop(loc: Dictionary) -> void:
	var g := GeoMap.new()
	g.setup_from_meta(GLOBAL_META)
	var worst := 0.0
	for l in loc.get("locations", []):
		var ld := l as Dictionary
		var lon := float(ld.get("longitude", 0.0))
		var lat := float(ld.get("latitude", 0.0))
		var p := g.lonlat_to_local(lon, lat)
		var back := g.local_to_lonlat(p)
		worst = maxf(worst, maxf(absf(back.x - lon), absf(back.y - lat)))
	checks["A4_loop_error_lt_1e4deg"] = worst < 0.0001
	details["loop_worst_deg"] = worst

# A5 -------------------------------------------------------------------
func _check_elev(loc: Dictionary) -> void:
	var g := GeoMap.new()
	g.setup_from_meta(GLOBAL_META)
	g.dem = _load_dem(GLOBAL_DEM)
	if g.dem == null:
		checks["A5_elev_plausible"] = false
		return
	g.dem_w = g.dem.get_width()
	g.dem_h = g.dem.get_height()
	var bands := {"gouba": [900.0, 1300.0], "dagu_xinchang": [850.0, 1000.0], "maotai": [400.0, 600.0]}
	var out: Dictionary = {}
	var ok := true
	for l in loc.get("locations", []):
		var ld := l as Dictionary
		var lid := str(ld.get("location_id", ""))
		if not bands.has(lid):
			continue
		var h := _elev(g, float(ld.get("longitude", 0.0)), float(ld.get("latitude", 0.0)))
		out[lid] = snappedf(h, 0.1)
		var band: Array = bands[lid]
		if h < float(band[0]) or h > float(band[1]):
			ok = false
	checks["A5_elev_plausible"] = ok
	details["elev_m"] = out

# A6 -------------------------------------------------------------------
func _check_alignment() -> void:
	var gl := GeoMap.new()
	gl.setup_from_meta(GLOBAL_META)
	gl.dem = _load_dem(GLOBAL_DEM)
	var zg := GeoMap.new()
	zg.setup_from_meta(ZG_META)
	zg.dem = _load_dem(ZG_DEM)
	if gl.dem == null or zg.dem == null:
		checks["A6_global_local_dem_agree"] = false
		return
	gl.dem_w = gl.dem.get_width(); gl.dem_h = gl.dem.get_height()
	zg.dem_w = zg.dem.get_width(); zg.dem_h = zg.dem.get_height()
	var samples := [[106.5649, 27.6524], [106.3108, 27.7247], [106.38, 27.75],
		[106.3717, 27.8547], [106.9161, 27.6915]]
	var worst := 0.0
	var rows: Array = []
	for s in samples:
		var lo := float((s as Array)[0])
		var la := float((s as Array)[1])
		var a := gl.elev_at(lo, la)
		var b := zg.elev_at(lo, la)
		worst = maxf(worst, absf(a - b))
		rows.append([lo, la, snappedf(a, 0.1), snappedf(b, 0.1), snappedf(b - a, 0.1)])
	checks["A6_global_local_dem_agree"] = worst <= 30.0
	details["alignment"] = {"worst_diff_m": snappedf(worst, 0.1), "rows": rows}

# A7 -------------------------------------------------------------------
func _check_region_size() -> void:
	var img := _load_dem(ZG_DEM)
	if img == null:
		checks["A7_local_size_matches_bbox"] = false
		return
	var n := float(1 << int(ZG_META["zoom"]))
	var x0 := int((float(ZG_META["bbox_west"]) + 180.0) / 360.0 * n)
	var x1 := int((float(ZG_META["bbox_east"]) + 180.0) / 360.0 * n)
	var y0 := int((1.0 - log(tan(deg_to_rad(float(ZG_META["bbox_north"]))) + 1.0 / cos(deg_to_rad(float(ZG_META["bbox_north"])))) / PI) / 2.0 * n)
	var y1 := int((1.0 - log(tan(deg_to_rad(float(ZG_META["bbox_south"]))) + 1.0 / cos(deg_to_rad(float(ZG_META["bbox_south"])))) / PI) / 2.0 * n)
	var ew := (x1 - x0 + 1) * 256
	var eh := (y1 - y0 + 1) * 256
	checks["A7_local_size_matches_bbox"] = img.get_width() == ew and img.get_height() == eh
	details["local_size"] = {"actual": [img.get_width(), img.get_height()], "expected": [ew, eh]}

# A8 -------------------------------------------------------------------
func _check_negative(path: String, tag: String) -> void:
	var img := _load_dem(path)
	if img == null:
		checks["A8_no_negative_%s" % tag] = false
		return
	var neg := 0
	var step := 4
	var y := 0
	while y < img.get_height():
		var x := 0
		while x < img.get_width():
			if _decode(img.get_pixel(x, y)) < 0.0:
				neg += 1
			x += step
		y += step
	checks["A8_no_negative_%s" % tag] = neg == 0
	details["negatives_%s" % tag] = neg