extends SceneTree
## v09_cache_build.gd —— V09 §三：跨区域地形缓存构建器（离线运行一次）。
## 区域：global（zoom10 全域 104.6–107.3E / 26.8–29.0N，72瓦片，GRID 360）
##       zunyi_gouba（zoom12 106.3–107.1E / 27.35–27.9N，80瓦片，GRID 512）
## 输出 data/terrain_real/cache9/：v09_global_terrain.res / v09_zg_terrain.res + 纹理 + 报告
## 运行：Godot_console.exe --headless --path . --script res://tools_src/v09_cache_build.gd

const OUT := "res://data/terrain_real/cache9/"
const V_EXAG := 3.0
const M_TO_KM := 0.001

func _init() -> void:
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var report := {"regions": {}, "godot": Engine.get_version_info().string, "repair_method": "ring-median neighborhood repair (r3-20, >=6 valid samples), not clamp"}
	# 全局参照系：所有区域网格顶点都用同一 frame 映射（跨区域零错位）
	var frame := GeoMap.new()
	frame.setup_from_meta({"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10})
	for r in [["global", 104.6, 26.8, 107.3, 29.0, 10, "res://data/terrain_real/global_z10/", 360],
			["zg", 106.3, 27.35, 107.1, 27.9, 12, "res://data/terrain_real/zunyi_gouba/", 512]]:
		var name: String = r[0]
		var t := Time.get_ticks_msec()
		var meta := {
			"bbox_west": r[1], "bbox_south": r[2], "bbox_east": r[3], "bbox_north": r[4],
			"zoom": r[5], "tile_px": 256,
		}
		var img := _stitch(meta, r[6])
		if img == null:
			report["regions"][name] = {"ok": false, "error": "tiles missing"}
			continue
		var geo := GeoMap.new()
		geo.setup_from_meta(meta)
		geo.dem = img
		geo.dem_w = img.get_width()
		geo.dem_h = img.get_height()
		# V09.1 任务一：先生成修补后的 DEM 图（无效负值像素→邻域谷底值），后续全部统一使用
		img = _repair_image(img)
		var albedo := _bake_albedo(img)
		var normal := _bake_normal(img, geo)
		albedo.save_png(ProjectSettings.globalize_path(OUT + "v09_%s_albedo.png" % name))
		normal.save_png(ProjectSettings.globalize_path(OUT + "v09_%s_normal.png" % name))
		img.save_png(ProjectSettings.globalize_path(OUT + "v09_%s_dem.png" % name))
		var mesh := _build_mesh(img, geo, frame, int(r[7]))
		var err := ResourceSaver.save(mesh, ProjectSettings.globalize_path(OUT + "v09_%s_terrain.res" % name))
		report["regions"][name] = {
			"ok": err == OK, "dem": [img.get_width(), img.get_height()],
			"elev_min": _gmin, "elev_max": _gmax, "repaired_unique_pixels": _last_repair_count,
			"bbox": [r[1], r[2], r[3], r[4]], "zoom": r[5], "grid": r[7],
			"ms": Time.get_ticks_msec() - t,
		}
		print("[V09CACHE] %s: elev %.0f-%.0f m, %d ms, err=%d" % [name, _gmin, _gmax, report["regions"][name]["ms"], err])
	var f := FileAccess.open(OUT + "v09_build_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[V09CACHE] 总耗时 %d ms" % (Time.get_ticks_msec() - t0))
	quit(0)

var _gmin: float = 1.0e9
var _gmax: float = -1.0e9

func _stitch(meta: Dictionary, dir: String) -> Image:
	var n := float(1 << int(meta["zoom"]))
	var x0 := int((float(meta["bbox_west"]) + 180.0) / 360.0 * n)
	var y0 := int((1.0 - log(tan(deg_to_rad(float(meta["bbox_north"]))) + 1.0 / cos(deg_to_rad(float(meta["bbox_north"])))) / PI) / 2.0 * n)
	var x1 := int((float(meta["bbox_east"]) + 180.0) / 360.0 * n)
	var y1 := int((1.0 - log(tan(deg_to_rad(float(meta["bbox_south"]))) + 1.0 / cos(deg_to_rad(float(meta["bbox_south"])))) / PI) / 2.0 * n)
	var img := Image.create((x1 - x0 + 1) * 256, (y1 - y0 + 1) * 256, false, Image.FORMAT_RGB8)
	var loaded := 0
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var path := dir + "tile_%d_%d.png" % [tx, ty]
			if not FileAccess.file_exists(path):
				continue
			var tile := Image.new()
			if tile.load(ProjectSettings.globalize_path(path)) != OK:
				continue
			img.blit_rect(tile, Rect2i(0, 0, 256, 256), Vector2i((tx - x0) * 256, (ty - y0) * 256))
			loaded += 1
	print("[V09CACHE] tiles loaded=%d expect=%d" % [loaded, (x1 - x0 + 1) * (y1 - y0 + 1)])
	return img if loaded > 0 else null


## 对整图执行邻域修补：负值像素→环形有效最小值；返回修补的唯一像素数（写入报告）
func _repair_image(dem: Image) -> Image:
	var out := Image.new()
	out.copy_from(dem)
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var count := 0
	for row in range(h):
		for col in range(w):
			var i3 := row * stride + col * 3
			var hh := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
			var fix := false
			var v := 0.0
			if hh < 0.0:
				v = _repair_h(data, stride, col, row, w, h)
				fix = true
			elif hh < 100.0:
				# V10 §八：负值同簇的异常低值（1–55m 内陆河谷伪值；该纬度带赤水河实际约250m）——
				# 证据：与负值像素同簇相邻 + 环8中位>200m 强对比。规则：h<100 且环8中位>200 → 环中位修补
				var rm := _ring_median(data, stride, col, row, w, h, 8)
				if rm > 200.0:
					v = rm
					fix = true
			if fix:
				out.set_pixel(col, row, Color(0, 0, 0) if v <= 0.0 else Color(
					float(int(v + 32768.0) >> 8) / 255.0,
					float((int(v + 32768.0) >> 0) % 256) / 255.0,
					0.0))
				count += 1
	_last_repair_count = count
	return out

func _ring_median(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int, r: int) -> float:
	var vals := []
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var iy := clampi(row + dy, 0, h - 1)
			var ix := clampi(col + dx, 0, w - 1)
			var i3 := iy * stride + ix * 3
			var hv := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
			if hv > 0.0:
				vals.append(hv)
	if vals.size() < 12:
		return 0.0
	vals.sort()
	return float(vals[vals.size() / 2])

var _last_repair_count: int = 0

func _dem_h(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int) -> float:
	var i3 := row * stride + col * 3
	var hh := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
	# V09.1 任务一：terrarium 源数据水体/边缘无效像素（审计：zg 2px + 全局 16px，RGB 与公式完全对应）
	# 改为邻域有效高程修补（环 1-12px 内有效最小值=谷底近似），不再钳位 0；真实有效高程不受影响。
	if hh < 0.0:
		hh = _repair_h(data, stride, col, row, w, h)
		_repaired_set["%d_%d_%d" % [col, row, w]] = true
	return hh

var _repaired_set := {}

## 邻域修补：由近及远扩展环形窗口，取首个"有效样本≥6"环的中位数（稳健，抗相邻水体伪值）；
## 无足够样本的环退到下一环；修补为整数米（terrarium 编码 B 通道小数舍弃，误差<1m）
func _repair_h(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int) -> float:
	for r in [3, 5, 8, 12, 20]:
		var vals := []
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue   # 只看环边
				var iy := clampi(row + dy, 0, h - 1)
				var ix := clampi(col + dx, 0, w - 1)
				var i3 := iy * stride + ix * 3
				var hv := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
				if hv > 0.0:
					vals.append(hv)
		if vals.size() >= 6:
			vals.sort()
			return float(vals[vals.size() / 2])
	return 0.0   # 全无效（本数据集未出现）

func _bake_albedo(dem: Image) -> Image:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	_gmin = 1.0e9
	_gmax = -1.0e9
	for row in range(h):
		var off := row * stride
		for col in range(w):
			var hh := _dem_h(data, stride, col, row, w, h)
			if hh < _gmin:
				_gmin = hh
			if hh > _gmax:
				_gmax = hh
			var c := Color(0.42, 0.50, 0.33)
			if hh > 500.0:
				c = Color(0.52, 0.52, 0.36)
			if hh > 800.0:
				c = Color(0.55, 0.50, 0.40)
			if hh > 1100.0:
				c = Color(0.62, 0.58, 0.50)
			if hh > 1400.0:
				c = Color(0.70, 0.67, 0.60)
			img.set_pixel(col, row, c)
	return img

func _bake_normal(dem: Image, geo: GeoMap) -> Image:
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var mx := geo.width_km * 1000.0 / float(w)
	var mz := geo.height_km * 1000.0 / float(h)
	for row in range(h):
		for col in range(w):
			var hl := _dem_h(data, stride, maxi(col - 1, 0), row, w, h)
			var hr := _dem_h(data, stride, mini(col + 1, w - 1), row, w, h)
			var hu := _dem_h(data, stride, col, maxi(row - 1, 0), w, h)
			var hd := _dem_h(data, stride, col, mini(row + 1, h - 1), w, h)
			var nn := Vector3(-V_EXAG * (hr - hl) / (2.0 * mx), 1.0, -V_EXAG * (hd - hu) / (2.0 * mz)).normalized()
			img.set_pixel(col, row, Color(nn.x * 0.5 + 0.5, nn.z * 0.5 + 0.5, nn.y * 0.5 + 0.5))
	return img

func _build_mesh(dem: Image, geo: GeoMap, frame: GeoMap, G: int) -> ArrayMesh:
	# 顶点位置用 frame（全局参照系）映射；高程采样用区域 geo（墨卡托反算查区域 DEM）
	var w := dem.get_width()
	var h := dem.get_height()
	var data := PackedByteArray(dem.get_data())
	var stride := w * 3
	var n := G + 1
	var verts := PackedVector3Array()
	verts.resize(n * n)
	var norms := PackedVector3Array()
	norms.resize(n * n)
	var uvs := PackedVector2Array()
	uvs.resize(n * n)
	var cell_x := geo.width_km / float(G)
	var cell_z := geo.height_km / float(G)
	var s := V_EXAG * M_TO_KM
	for j in range(n):
		var v := float(j) / float(G)
		var lat: float = geo.bbox_north - v * (geo.bbox_north - geo.bbox_south)
		for i in range(n):
			var u := float(i) / float(G)
			var lon: float = geo.bbox_west + u * (geo.bbox_east - geo.bbox_west)
			var p := geo.lonlat_to_pxpy(lon, lat)
			var ix := clampi(int(round(p.x)), 0, w - 1)
			var iy := clampi(int(round(p.y)), 0, h - 1)
			var i3 := iy * stride + ix * 3
			var hh := _dem_h(data, stride, ix, iy, w, h)
			verts[j * n + i] = Vector3(
				(lon - frame.bbox_west) / (frame.bbox_east - frame.bbox_west) * frame.width_km,
				hh * s,
				(frame.bbox_north - lat) / (frame.bbox_north - frame.bbox_south) * frame.height_km)
			uvs[j * n + i] = Vector2(u, v)
	for j in range(n):
		for i in range(n):
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, G)
			var ju := maxi(j - 1, 0)
			var jd := mini(j + 1, G)
			var dx := maxf(1.0, float(ir - il) * cell_x)
			var dz := maxf(1.0, float(jd - ju) * cell_z)
			norms[j * n + i] = Vector3(-(verts[j * n + ir].y - verts[j * n + il].y) / dx, 1.0,
				-(verts[jd * n + i].y - verts[ju * n + i].y) / dz).normalized()
	var inds := PackedInt32Array()
	inds.resize(G * G * 6)
	var k := 0
	for j in range(G):
		for i in range(G):
			var a := j * n + i
			var b := j * n + i + 1
			var c := (j + 1) * n + i
			var d := (j + 1) * n + i + 1
			inds[k] = a; inds[k + 1] = b; inds[k + 2] = d
			inds[k + 3] = a; inds[k + 4] = d; inds[k + 5] = c
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = inds
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
