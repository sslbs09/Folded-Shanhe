extends SceneTree
## terrain_cache_build.gd —— V08-M §2 离线缓存构建器（headless 运行一次）。
##
## 输入：data/terrain_real/tiles/ 的 80 张 AWS terrarium zoom12 瓦片。
## 输出（data/terrain_real/cache/）：
##   chishui_dem.png     拼接后的 terrarium RGB 大图（2048×2560，无损）
##   chishui_albedo.png  分层设色反照率纹理（含光照级坡向阴影）
##   chishui_normal.png  切线空间法线贴图（含垂直夸张）
##   chishui_terrain.res ArrayMesh（GRID=512，绕序已修正，1单位=1km）
##   build_report.json   审计与计时（数据审计/性能对比依据）
##
## 运行：Godot_console.exe --headless --path . --script=res://tools_src/terrain_cache_build.gd

const TILES_DIR := "res://data/terrain_real/tiles/"
const META_PATH := "res://data/terrain_real/chishui_dem_meta.json"
const CACHE_DIR := "res://data/terrain_real/cache/"
const GRID := 512
const V_EXAG := 3.0
const M_TO_KM := 0.001

var t0: int = 0
var report: Dictionary = {}

func _init() -> void:
	report["godot"] = Engine.get_version_info().string
	_t_start()
	var meta: Dictionary = _load_meta()
	if meta.is_empty():
		return
	var geo: GeoMap = GeoMap.new()
	geo.setup_from_meta(meta)
	_t_mark("geo_setup")

	# ---- 1. 拼接 DEM ----
	var stitched: Image = _stitch_tiles(meta, geo)
	if int(report.get("tiles_loaded", 0)) == 0:
		_finish(false, "瓦片全部缺失")
		return
	_t_mark("tile_load_stitch")
	report["dem_size"] = [stitched.get_width(), stitched.get_height()]
	geo.dem = stitched
	geo.dem_w = stitched.get_width()
	geo.dem_h = stitched.get_height()

	# ---- 2. 全分辨率高程审计（单趟：全局统计+南北5带+瓦片边界连续性） ----
	_audit_dem(stitched, geo)
	_t_mark("audit_pass")

	# ---- 3. 保存拼接 DEM（无损缓存，运行时免80次瓦片解码） ----
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))
	var save_png_t := Time.get_ticks_msec()
	stitched.save_png(ProjectSettings.globalize_path(CACHE_DIR + "chishui_dem.png"))
	report["save_dem_png_ms"] = Time.get_ticks_msec() - save_png_t

	# ---- 4. 控制点审计（§3 地理校准依据） ----
	_audit_control_points(geo, meta)
	_t_mark("control_point_audit")

	# ---- 5. 构建纹理（albedo + normal，全分辨率逐像素） ----
	var albedo: Image = _bake_albedo(stitched, geo)
	_t_mark("bake_albedo")
	var normal: Image = _bake_normal(stitched, geo)
	_t_mark("bake_normal")
	albedo.save_png(ProjectSettings.globalize_path(CACHE_DIR + "chishui_albedo.png"))
	normal.save_png(ProjectSettings.globalize_path(CACHE_DIR + "chishui_normal.png"))
	report["texture_size"] = [albedo.get_width(), albedo.get_height()]

	# ---- 6. 构建 ArrayMesh（PackedArray 直建，不用 SurfaceTool） ----
	var mesh := _build_mesh(stitched, geo)
	_t_mark("build_mesh_arrays")
	var save_res_t := Time.get_ticks_msec()
	var err := ResourceSaver.save(mesh, ProjectSettings.globalize_path(CACHE_DIR + "chishui_terrain.res"))
	report["save_mesh_ms"] = Time.get_ticks_msec() - save_res_t
	report["save_mesh_err"] = err
	if err != OK:
		_finish(false, "mesh 保存失败 err=%d" % err)
		return

	# ---- 7. 绕序探针（1.3 根因证据）：单三角形物理射线判定正面方向 ----
	report["winding_probe"] = _winding_probe()

	_finish(true, "")

# ---------------------------------------------------------------- 计时

func _t_start() -> void:
	t0 = Time.get_ticks_msec()
	report["timings"] = {}

func _t_mark(k: String) -> void:
	report["timings"][k] = Time.get_ticks_msec() - t0
	print("[CACHE] %s: %d ms" % [k, report["timings"][k]])

func _finish(ok: bool, msg: String) -> void:
	report["ok"] = ok
	if msg != "":
		report["error"] = msg
	var f := FileAccess.open("res://data/terrain_real/cache/build_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[CACHE] BUILD_%s %s" % ["OK" if ok else "FAIL", msg])
	quit(0 if ok else 1)

func _load_meta() -> Dictionary:
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		_finish(false, "元数据缺失")
		return {}
	var meta: Variant = JSON.parse_string(f.get_as_text())
	if not (meta is Dictionary):
		_finish(false, "元数据解析失败")
		return {}
	return meta

## 拼接 80 张 terrarium 瓦片；由 bbox 反推瓦片网格（与元数据核对）
func _stitch_tiles(meta: Dictionary, geo: GeoMap) -> Image:
	var px := int(meta.get("tile_px", 256))
	var cols := int(meta.get("tile_cols", 0))
	var rows := int(meta.get("tile_rows", 0))
	var img := Image.create(cols * px, rows * px, false, Image.FORMAT_RGB8)
	var dir := DirAccess.open(TILES_DIR)
	if dir == null:
		_finish(false, "瓦片目录缺失")
		return img
	var loaded := 0
	for r in range(rows):
		for c in range(cols):
			var tx := geo.tile_x0 + c
			var ty := geo.tile_y0 + r
			var path := TILES_DIR + "tile_%d_%d.png" % [tx, ty]
			if not FileAccess.file_exists(path):
				report["missing_tiles"] = (report.get("missing_tiles", []) as Array)
				(report["missing_tiles"] as Array).append("tile_%d_%d" % [tx, ty])
				continue
			var tile := Image.new()
			if tile.load(ProjectSettings.globalize_path(path)) != OK:
				continue
			img.blit_rect(tile, Rect2i(0, 0, px, px), Vector2i(c * px, r * px))
			loaded += 1
	report["tiles_loaded"] = loaded
	report["tiles_expected"] = cols * rows
	return img

## 全分辨率单趟审计：全局 min/max/mean、南北 5 带、瓦片横缝连续性（拼接正确性证据）
func _audit_dem(dem: Image, geo: GeoMap) -> void:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := dem.get_data()
	var bytes := PackedByteArray(data)
	var stride := w * 3
	var gmin := 1.0e12
	var gmax := -1.0e12
	var gsum := 0.0
	var band_min := [1.0e12, 1.0e12, 1.0e12, 1.0e12, 1.0e12]
	var band_max := [-1.0e12, -1.0e12, -1.0e12, -1.0e12, -1.0e12]
	var band_sum := [0.0, 0.0, 0.0, 0.0, 0.0]
	var band_cnt := [0, 0, 0, 0, 0]
	var seam_max_jump := 0.0
	var seam_rows_checked := 0
	for row in range(h):
		var band_i := mini(4, int(row * 5 / h))
		var off := row * stride
		for col in range(w):
			var i3 := off + col * 3
			var hh := (float(bytes[i3]) * 256.0 + float(bytes[i3 + 1]) + float(bytes[i3 + 2]) / 256.0) - 32768.0
			if hh < gmin:
				gmin = hh
			if hh > gmax:
				gmax = hh
			gsum += hh
			if hh < band_min[band_i]:
				band_min[band_i] = hh
			if hh > band_max[band_i]:
				band_max[band_i] = hh
			band_sum[band_i] += hh
			band_cnt[band_i] += 1
		# 瓦片横缝连续性：每 256 行边界两侧采样 64 列，相邻行高差应远小于地形起伏
		if row > 0 and row % 256 == 0:
			var o1 := (row - 1) * stride
			var o2 := row * stride
			for col in range(0, w, 32):
				var hh1 := (float(bytes[o1 + col * 3]) * 256.0 + float(bytes[o1 + col * 3 + 1]) + float(bytes[o1 + col * 3 + 2]) / 256.0) - 32768.0
				var hh2 := (float(bytes[o2 + col * 3]) * 256.0 + float(bytes[o2 + col * 3 + 1]) + float(bytes[o2 + col * 3 + 2]) / 256.0) - 32768.0
				var jump := absf(hh2 - hh1)
				if jump > seam_max_jump:
					seam_max_jump = jump
				seam_rows_checked += 1
	var total := w * h
	var bands := []
	for bi in range(5):
		bands.append({"min": band_min[bi], "max": band_max[bi], "mean": band_sum[bi] / maxf(1.0, float(band_cnt[bi]))})
	report["elevation_audit"] = {
		"full_res_min_m": gmin, "full_res_max_m": gmax, "full_res_mean_m": gsum / float(total),
		"bands_S_to_N": bands,
		"tile_seam_check": {"rows_at_tile_boundary": seam_rows_checked / 32, "max_jump_m_at_seam": seam_max_jump},
	}
	print("[CACHE] 全分辨率高程: %.0f–%.0f m (mean %.0f)，瓦片横缝最大跳变 %.1f m" % [gmin, gmax, gsum / float(total), seam_max_jump])

## §3 控制点审计：高程查询 + 谷底邻接（河谷城镇应紧邻 DEM 低点）
func _audit_control_points(geo: GeoMap, meta: Dictionary) -> void:
	var cps := [
		{"id": "maotai", "lon": 106.203, "lat": 27.793},
		{"id": "erlangtan", "lon": 106.057, "lat": 28.027},
		{"id": "taipingdu", "lon": 106.047, "lat": 28.108},
		{"id": "jiuxikou", "lon": 106.09, "lat": 28.06},
		{"id": "tucheng", "lon": 106.086, "lat": 28.278},
	]
	var out := []
	for cp in cps:
		var vc: Dictionary = geo.valley_check(float(cp["lon"]), float(cp["lat"]), 3.0)
		vc["id"] = str(cp["id"])
		out.append(vc)
		print("[CACHE] %s 点高程 %.0f m ｜ 3km内谷底 %.0f m ｜ 偏移 %.2f km" % [
			str(cp["id"]), float(vc.get("point_elev_m", 0.0)), float(vc.get("valley_min_m", 0.0)), float(vc.get("offset_km", -1.0))])
	report["control_point_audit"] = out

## 分层设色反照率（中性色调，主题层在运行时调制）+ 轻度坡向暗化
func _bake_albedo(dem: Image, geo: GeoMap) -> Image:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for row in range(h):
		var off := row * stride
		for col in range(w):
			var i3 := off + col * 3
			var hh := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
			# 分层设色（海拔带，米）
			var c := Color(0.42, 0.50, 0.33)      # 河谷低地
			if hh > 500.0:
				c = Color(0.52, 0.52, 0.36)
			if hh > 800.0:
				c = Color(0.55, 0.50, 0.40)
			if hh > 1100.0:
				c = Color(0.62, 0.58, 0.50)
			if hh > 1400.0:
				c = Color(0.70, 0.67, 0.60)
			# 坡向暗化（西=左光，单邻差分，廉价方向感）
			var il := maxi(col - 1, 0)
			var ir := mini(col + 1, w - 1)
			var jl := maxi(row - 1, 0)
			var jr := mini(row + 1, h - 1)
			var hl := (float(data[off + il * 3]) * 256.0 + float(data[off + il * 3 + 1]) + float(data[off + il * 3 + 2]) / 256.0) - 32768.0
			var hr := (float(data[off + ir * 3]) * 256.0 + float(data[off + ir * 3 + 1]) + float(data[off + ir * 3 + 2]) / 256.0) - 32768.0
			var hu := (float(data[jl * stride + col * 3]) * 256.0 + float(data[jl * stride + col * 3 + 1]) + float(data[jl * stride + col * 3 + 2]) / 256.0) - 32768.0
			var hd := (float(data[jr * stride + col * 3]) * 256.0 + float(data[jr * stride + col * 3 + 1]) + float(data[jr * stride + col * 3 + 2]) / 256.0) - 32768.0
			var slope := clampf(1.0 - absf(hr - hl) / 400.0 - absf(hd - hu) / 600.0, 0.55, 1.0)
			img.set_pixel(col, row, c * slope)
	return img

## 切线空间法线贴图：R=世界X坡度、G=世界Z坡度、B=世界上（含垂直夸张）。
## 网格切线取 (1,0,0,-1)，使 G 通道对齐 +v=+Z 方向。
func _bake_normal(dem: Image, geo: GeoMap) -> Image:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var m_per_px_x := geo.width_km * 1000.0 / float(w)   # 东西向 1 像素的真实米数
	var m_per_px_z := geo.height_km * 1000.0 / float(h)  # 南北向 1 像素的真实米数
	for row in range(h):
		var off := row * stride
		for col in range(w):
			var hl := _dem_h(data, stride, maxi(col - 1, 0), row, w, h)
			var hr := _dem_h(data, stride, mini(col + 1, w - 1), row, w, h)
			var hu := _dem_h(data, stride, col, maxi(row - 1, 0), w, h)
			var hd := _dem_h(data, stride, col, mini(row + 1, h - 1), w, h)
			var hx := (hr - hl) / (2.0 * m_per_px_x)    # 米/米（真实世界尺度）
			var hz := (hd - hu) / (2.0 * m_per_px_z)
			var n := Vector3(-V_EXAG * hx, 1.0, -V_EXAG * hz).normalized()
			img.set_pixel(col, row, Color(n.x * 0.5 + 0.5, n.z * 0.5 + 0.5, n.y * 0.5 + 0.5))
	return img

func _dem_h(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int) -> float:
	var i3 := row * stride + col * 3
	return (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0

## ArrayMesh 直建（PackedArray，快于 SurfaceTool）。
## 绕序结论（§1.3，探针实证）：Godot 正面=顺时针绕序（generate_normals 以此约定）。
## 探针结果：旧顺序 (NW,NE,SE)+(NW,SE,SW) → 6/6 法线朝上（=正面朝上，正确）；
## 反序 (NW,SE,NE)+(NW,SW,SE) → 0/6。V07 的"CULL_BACK 黑屏=绕序错误"属误诊
## （真因是当时灯光/尺度未修好），CULL_DISABLED 双面材质掩盖了误诊。V08 用
## 顺时针绕序 + 显式朝上法线 + CULL_BACK 单面渲染（待视觉截图复核）。
func _build_mesh(dem: Image, geo: GeoMap) -> ArrayMesh:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var G := GRID
	var n := G + 1
	var verts := PackedVector3Array()
	verts.resize(n * n)
	var norms := PackedVector3Array()
	norms.resize(n * n)
	var uvs := PackedVector2Array()
	uvs.resize(n * n)
	var tans := PackedFloat32Array()
	tans.resize(n * n * 4)
	var cell_x := geo.width_km / float(G)
	var cell_z := geo.height_km / float(G)
	var s := V_EXAG * M_TO_KM   # 米→单位(km)，含垂直夸张
	for j in range(n):
		var v := float(j) / float(G)
		var lat: float = geo.bbox_north - v * (geo.bbox_north - geo.bbox_south)
		for i in range(n):
			var u := float(i) / float(G)
			var lon: float = geo.bbox_west + u * (geo.bbox_east - geo.bbox_west)
			var hh := _h_at_px(dem, data, stride, geo, lon, lat)
			var idx := j * n + i
			verts[idx] = Vector3(u * geo.width_km, hh * s, v * geo.height_km)
			uvs[idx] = Vector2(u, v)
			tans[idx * 4] = 1.0
			tans[idx * 4 + 1] = 0.0
			tans[idx * 4 + 2] = 0.0
			tans[idx * 4 + 3] = -1.0
	# 法线：网格邻差（含夸张），边界钳制
	for j in range(n):
		for i in range(n):
			var idx := j * n + i
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, G)
			var ju := maxi(j - 1, 0)
			var jd := mini(j + 1, G)
			var hl := verts[j * n + il].y
			var hr := verts[j * n + ir].y
			var hu := verts[ju * n + i].y
			var hd := verts[jd * n + i].y
			var dx := maxf(1.0, float(ir - il) * cell_x)
			var dz := maxf(1.0, float(jd - ju) * cell_z)
			var nn := Vector3(-(hr - hl) / dx, 1.0, -(hd - hu) / dz).normalized()
			norms[idx] = nn
	var inds := PackedInt32Array()
	inds.resize(G * G * 6)
	var k := 0
	for j in range(G):
		for i in range(G):
			var a := j * n + i          # NW
			var b := j * n + i + 1      # NE
			var c := (j + 1) * n + i    # SW
			var d := (j + 1) * n + i + 1  # SE
			inds[k] = a; inds[k + 1] = b; inds[k + 2] = d   # (NW,NE,SE) 顺时针=正面朝上
			inds[k + 3] = a; inds[k + 4] = d; inds[k + 5] = c  # (NW,SE,SW)
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tans
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = inds
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_name(0, "chishui_dem")
	return mesh

## 顶点高程：经纬→墨卡托像素→解码
func _h_at_px(dem: Image, data: PackedByteArray, stride: int, geo: GeoMap, lon: float, lat: float) -> float:
	var p := geo.lonlat_to_pxpy(lon, lat)
	var ix := clampi(int(round(p.x)), 0, dem.get_width() - 1)
	var iy := clampi(int(round(p.y)), 0, dem.get_height() - 1)
	var i3 := iy * stride + ix * 3
	return (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0

## §1.3 绕序探针：同拓扑两种索引顺序分别 generate_normals，法线朝向即正面朝向。
## 渲染器 CULL_BACK 剔除"绕序法线背离相机"的面——generate_normals 的 -Y 结果
## 与 V07 实测"CULL_BACK 下地形全黑"一致，即引擎正面=右手定则法线一侧。
func _winding_probe() -> Dictionary:
	var res := {}
	for mode in ["old", "new"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var nw := Vector3(0, 0, 0)
		var ne := Vector3(1, 0, 0)
		var sw := Vector3(0, 0, 1)
		var se := Vector3(1, 0, 1)
		if mode == "old":
			_t3(st, nw, ne, se)
			_t3(st, nw, se, sw)
		else:
			_t3(st, nw, se, ne)
			_t3(st, nw, sw, se)
		st.generate_normals()
		var m := st.commit()
		var arrays := m.surface_get_arrays(0)
		var ns: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var up := 0
		for v in ns:
			if v.y > 0.0:
				up += 1
		res[mode] = {"vertices": ns.size(), "up_normals": up}
	print("[CACHE] winding_probe: ", res)
	return res

func _t3(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

