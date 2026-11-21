extends SceneTree
## V10.1 §1：会址周边相机位探针——采样各方向/距离的地形高度（含×3竖向夸张），
## 计算满足"相机高于地形+0.1"的 (dist, pitch) 组合，为进场镜头选位提供实测依据。

const V_EXAG := 3.0
const M_TO_KM := 0.001

func _init() -> void:
	var geo := GeoMap.new()
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://data/terrain_real/cache9/v09_zg_dem.png"))
	if img == null:
		print("[PROBE] DEM 缺失")
		quit(1)
		return
	geo.setup_from_meta({"bbox_west": 106.3, "bbox_south": 27.35, "bbox_east": 107.1, "bbox_north": 27.9, "zoom": 12, "tile_px": 256})
	geo.dem = img
	geo.dem_w = img.get_width()
	geo.dem_h = img.get_height()
	var gimg := Image.load_from_file(ProjectSettings.globalize_path("res://data/terrain_real/cache9/v09_global_dem.png"))
	var ggeo := GeoMap.new()
	ggeo.setup_from_meta({"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10, "tile_px": 256})
	if gimg != null:
		ggeo.dem = gimg
		ggeo.dem_w = gimg.get_width()
		ggeo.dem_h = gimg.get_height()
	var base := Vector2(106.5649, 27.6524)
	var base_y: float = geo.elev_at(base.x, base.y) * V_EXAG * M_TO_KM
	print("[PROBE] 会址地面 zg(zoom12) y=%.2f（%.0f m）" % [base_y, geo.elev_at(base.x, base.y)])
	if gimg != null:
		print("[PROBE] 会址地面 global(zoom10) y=%.2f（%.0f m）" % [ggeo.elev_at(base.x, base.y) * V_EXAG * M_TO_KM, ggeo.elev_at(base.x, base.y)])
		# 全局粗网格在会址周边（0.1–0.5km）的表面高度——决定台面必须高于多少才不被盖住
		var gl := _lonlat_to_local_km_g(ggeo, base.x, base.y)
		var line := "[PROBE] global 周边:"
		for d in [0.1, 0.2, 0.3, 0.4, 0.5]:
			var dv: float = float(d)
			for ang in [0.0, 90.0, 180.0, 270.0]:
				var a: float = deg_to_rad(float(ang))
				var p2: Vector2 = gl + Vector2(cos(a), sin(a)) * dv
				var llg: Vector2 = _local_km_to_lonlat_g(ggeo, p2)
				line += " d%.1f@%d:%.2f" % [dv, int(ang), ggeo.elev_at(llg.x, llg.y) * V_EXAG * M_TO_KM]
		print(line)
	var target_y := base_y + 0.15
	var lpt := _lonlat_to_local_km(base.x, base.y)
	# 谷壁剖面：每 10° 采样 0.2–2.0km，找"视线从相机到会址不被谷壁挡住"的进场方向
	for yaw_deg in range(0, 360, 10):
		var yaw: float = deg_to_rad(float(yaw_deg))
		var dir := Vector2(cos(yaw), sin(yaw))
		var line := "yaw %3d°:" % yaw_deg
		var blocked := false
		for dist_v in [0.2, 0.4, 0.6, 0.8, 1.0, 1.3, 1.6, 2.0]:
			var d: float = float(dist_v)
			var p: Vector2 = lpt + dir * d
			var ll2 := _local_km_to_lonlat(p)
			var terr_y: float = geo.elev_at(ll2.x, ll2.y) * V_EXAG * M_TO_KM
			# 视线高度（dist 1.6 俯角 1.05 的相机 → 目标）：距会址 d 处的视线 y
			var sight_y: float = 3.438 + (4.826 - 3.438) * (1.0 - d / 1.6) - 0.0
			if d >= 1.6:
				sight_y = 4.826
			var mark := ""
			if terr_y > sight_y + 0.02:
				mark = "!"
				blocked = true
			line += " %.1f:%.2f%s" % [d, terr_y, mark]
		line += "  " + ("被挡" if blocked else "可通")
		print(line)
	quit(0)

func _lonlat_to_local_km(lon: float, lat: float) -> Vector2:
	var u := (lon - 106.3) / 0.8 * 74.247
	var v := (27.9 - lat) / 0.55 * 61.02
	return Vector2(u, v)

func _lonlat_to_local_km_g(geo: GeoMap, lon: float, lat: float) -> Vector2:
	var u := (lon - geo.bbox_west) / (geo.bbox_east - geo.bbox_west) * geo.width_km
	var v := (geo.bbox_north - lat) / (geo.bbox_north - geo.bbox_south) * geo.height_km
	return Vector2(u, v)

func _local_km_to_lonlat_g(geo: GeoMap, p: Vector2) -> Vector2:
	var lon := geo.bbox_west + p.x / geo.width_km * (geo.bbox_east - geo.bbox_west)
	var lat := geo.bbox_north - p.y / geo.height_km * (geo.bbox_north - geo.bbox_south)
	return Vector2(lon, lat)

func _local_km_to_lonlat(p: Vector2) -> Vector2:
	var lon := 106.3 + p.x / 74.247 * 0.8
	var lat := 27.9 - p.y / 61.02 * 0.55
	return Vector2(lon, lat)
