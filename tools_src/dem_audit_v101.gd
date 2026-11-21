extends SceneTree
## V10.1 §五：DEM 异常修复规则审计——
## 1) 重拼原始 terrarium 瓦片（不经过修补），逐像素找出负值/异常低值家族；
## 2) 对每个异常像素记录：经纬度、原始 RGB/解码值、环 3/5/10 中位、修补后值（读已修补 DEM）；
## 3) 输出 JSON（保留原始值与修改记录）+ 交叉核查坐标表（供独立高程源比对）。
## 运行：Godot_console.exe --headless --path . --script res://tools_src/dem_audit_v101.gd

const OUT := "E:/ZCODE/work/V101_evidence"

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var report := {"method": "ring-median neighborhood repair (r3-20, >=6 valid samples); V10 扩展: h<100 且环8中位>200 -> 环中位",
		"pixels": [], "crosscheck_points": []}
	# 全局区（72 瓦片）
	var regions := [
		{"name": "global", "dir": "res://data/terrain_real/global_z10/", "west": 104.6, "south": 26.8, "east": 107.3, "north": 29.0, "zoom": 10,
		 "repaired": "res://data/terrain_real/cache9/v09_global_dem.png"},
		{"name": "zg", "dir": "res://data/terrain_real/zunyi_gouba/", "west": 106.3, "south": 27.35, "east": 107.1, "north": 27.9, "zoom": 12,
		 "repaired": "res://data/terrain_real/cache9/v09_zg_dem.png"},
	]
	for r in regions:
		var meta := {"bbox_west": r["west"], "bbox_south": r["south"], "bbox_east": r["east"], "bbox_north": r["north"], "zoom": r["zoom"], "tile_px": 256}
		var orig := _stitch(meta, r["dir"])
		var rep_img := Image.load_from_file(ProjectSettings.globalize_path(r["repaired"]))
		if orig == null or rep_img == null:
			print("[AUDIT] %s 数据缺失" % r["name"])
			continue
		var geo := GeoMap.new()
		geo.setup_from_meta(meta)
		var w := orig.get_width()
		var h := orig.get_height()
		var od := PackedByteArray(orig.get_data())
		var rd := PackedByteArray(rep_img.get_data())
		var stride := w * 3
		var n_neg := 0
		var n_low := 0
		for row in range(h):
			for col in range(w):
				var i3 := row * stride + col * 3
				var hv := (float(od[i3]) * 256.0 + float(od[i3 + 1]) + float(od[i3 + 2]) / 256.0) - 32768.0
				var is_anom := false
				if hv < 0.0:
					is_anom = true
					n_neg += 1
				elif hv < 100.0:
					var rm := _ring_median(od, stride, col, row, w, h, 8)
					if rm > 200.0:
						is_anom = true
						n_low += 1
				if is_anom:
					# 修补后值（同坐标读修补图）；经纬度按瓦片墨卡托反算（线性纬度映射偏差可达 0.2°，已修）
					var rv := (float(rd[i3]) * 256.0 + float(rd[i3 + 1]) + float(rd[i3 + 2]) / 256.0) - 32768.0
					var uv := _pixel_to_lonlat(meta, col, row)
					var px := {"region": r["name"], "col": col, "row": row,
						"lonlat": [snappedf(uv.x, 0.000001), snappedf(uv.y, 0.000001)],
						"orig_value_m": snappedf(hv, 0.01),
						"ring3_median": snappedf(_ring_median(od, stride, col, row, w, h, 3), 0.1),
						"ring5_median": snappedf(_ring_median(od, stride, col, row, w, h, 5), 0.1),
						"ring10_median": snappedf(_ring_median(od, stride, col, row, w, h, 10), 0.1),
						"repaired_value_m": snappedf(rv, 0.01)}
					report["pixels"].append(px)
					if report["crosscheck_points"].size() < 24:
						report["crosscheck_points"].append({"lon": px["lonlat"][0], "lat": px["lonlat"][1],
							"orig": px["orig_value_m"], "repaired": px["repaired_value_m"], "tag": "%s-%d-%d" % [r["name"], col, row]})
		print("[AUDIT] %s: 负值 %d px + 异常低值 %d px（保留原始值与修补记录）" % [r["name"], n_neg, n_low])
	# 会址点与已知参考点（供独立数据源比对）
	var gouba_elev: float = geo_elev(true, 106.5649, 27.6524)
	report["crosscheck_points"].append({"lon": 106.5649, "lat": 27.6524, "tag": "gouba-site", "our_dem_m": gouba_elev})
	var f := FileAccess.open(OUT + "/dem_audit_v101.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[AUDIT] pixels=%d crosscheck=%d -> %s/dem_audit_v101.json" % [report["pixels"].size(), report["crosscheck_points"].size(), OUT])
	quit(0)

var _g: GeoMap = null

func geo_elev(r: bool, lon: float, lat: float) -> float:
	if _g == null:
		_g = GeoMap.new()
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://data/terrain_real/cache9/v09_global_dem.png"))
		_g.setup_from_meta({"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10, "tile_px": 256})
		_g.dem = img
		_g.dem_w = img.get_width()
		_g.dem_h = img.get_height()
	return _g.elev_at(lon, lat)

## 瓦片墨卡托反算：拼接图像素 (col,row) -> (lon,lat)（与 _stitch 的整数原点一致）
func _pixel_to_lonlat(meta: Dictionary, col: int, row: int) -> Vector2:
	var n := float(1 << int(meta["zoom"]))
	var x0 := int((float(meta["bbox_west"]) + 180.0) / 360.0 * n)
	var y0 := int((1.0 - log(tan(deg_to_rad(float(meta["bbox_north"]))) + 1.0 / cos(deg_to_rad(float(meta["bbox_north"])))) / PI) / 2.0 * n)
	var lon: float = (float(x0) + float(col) / 256.0) / n * 360.0 - 180.0
	var lat: float = rad_to_deg(atan(sinh(PI * (1.0 - 2.0 * (float(y0) + float(row) / 256.0) / n))))
	return Vector2(lon, lat)

func _stitch(meta: Dictionary, dir: String) -> Image:
	var n := float(1 << int(meta["zoom"]))
	var x0 := int((float(meta["bbox_west"]) + 180.0) / 360.0 * n)
	var y0 := int((1.0 - log(tan(deg_to_rad(float(meta["bbox_north"]))) + 1.0 / cos(deg_to_rad(float(meta["bbox_north"])))) / PI) / 2.0 * n)
	var x1 := int((float(meta["bbox_east"]) + 180.0) / 360.0 * n)
	var y1 := int((1.0 - log(tan(deg_to_rad(float(meta["bbox_south"]))) + 1.0 / cos(deg_to_rad(float(meta["bbox_south"])))) / PI) / 2.0 * n)
	var img := Image.create((x1 - x0 + 1) * 256, (y1 - y0 + 1) * 256, false, Image.FORMAT_RGB8)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var path := dir + "tile_%d_%d.png" % [tx, ty]
			if not FileAccess.file_exists(path):
				continue
			var tile := Image.new()
			if tile.load(ProjectSettings.globalize_path(path)) != OK:
				continue
			img.blit_rect(tile, Rect2i(0, 0, 256, 256), Vector2i((tx - x0) * 256, (ty - y0) * 256))
	return img

func _ring_median(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int, r: int) -> float:
	var vals := []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if absi(dx) != r and absi(dy) != r:
				continue
			var iy := clampi(row + dy, 0, h - 1)
			var ix := clampi(col + dx, 0, w - 1)
			var i3 := iy * stride + ix * 3
			var hv := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
			if hv > 0.0:
				vals.append(hv)
	if vals.size() < 6:
		return 0.0
	vals.sort()
	return float(vals[vals.size() / 2])
