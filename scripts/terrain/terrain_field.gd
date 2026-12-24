class_name TerrainField
extends RefCounted
## V17：由真实 DEM 生成的桌 B 地形（替代 V0.2 程序噪声河谷）。
##
## 视野 bbox 与桌 A 二维地图完全一致：同一个 GeoData.project 把经纬度映射到
## 同一 u/v，因此纸图飞行到桌 B 后，地形与纸面地点一一对应。
## 高程为 DEM 双线性采样后按当前视野 min/max 归一化，垂直夸大倍数写入图注；
## 真实高程数据未被修改，也不插值出 z12 不存在的细节。

const BASE_Y := 0.006
const RELIEF := 0.320
const MAX_W := 2.55
const MAX_D := 1.86

var geo: Node
var bbox: Array = [104.6, 26.8, 107.3, 29.0]
var size_u := MAX_W
var size_v := 1.80
var grid_u := 128
var grid_v := 90
var norms := PackedFloat32Array()
var elev_min := 0.0
var elev_max := 0.0
var layer_id := "global"
var m_per_px := 135.0
var span_km := 200.0
var valid_count := 0
var quality := "medium"
var build_ms := 0

const QUALITY_GRID := {
	"low": Vector2i(96, 68),
	"medium": Vector2i(128, 90),
	"high": Vector2i(192, 135),
}

func setup(p_geo: Node, p_bbox: Array, gu: int = 128, gv: int = 90) -> void:
	geo = p_geo
	bbox = p_bbox.duplicate()
	grid_u = gu
	grid_v = gv
	var aspect := float(geo.call("bbox_aspect", bbox))
	size_u = minf(MAX_W, MAX_D * aspect)
	size_v = size_u / maxf(0.35, aspect)
	span_km = float(geo.call("bbox_span_km", bbox))
	var t0 := Time.get_ticks_usec()
	_sample()
	build_ms = (Time.get_ticks_usec() - t0) / 1000.0

## V19：质量档（low/medium/high）只改变渲染网格密度，不改 DEM 真实分辨率与地理范围；
## 分辨率不足处不伪造细节，仅用更密网格拟合同一 DEM。
func set_quality(q: String) -> void:
	if not QUALITY_GRID.has(q):
		return
	quality = q

func contour_intervals() -> Vector2:
	# 真实米等高线间距：按本视野真实高程跨度选择，写入图注
	var span := maxf(1.0, elev_max - elev_min)
	if span > 900.0:
		return Vector2(100.0, 500.0)
	return Vector2(50.0, 250.0)

func stats() -> Dictionary:
	return {
		"grid_u": grid_u, "grid_v": grid_v,
		"tris": (grid_u - 1) * (grid_v - 1) * 2,
		"verts": grid_u * grid_v,
		"build_ms": build_ms,
		"elev_min_m": elev_min, "elev_max_m": elev_max,
		"m_per_px": m_per_px, "quality": quality,
	}

func _sample() -> void:
	norms.resize(grid_u * grid_v)
	var hmin := 1.0e9
	var hmax := -1.0e9
	valid_count = 0
	for j in grid_v:
		var v := float(j) / float(grid_v - 1)
		for i in grid_u:
			var u := float(i) / float(grid_u - 1)
			var ll: Vector2 = geo.call("unproject", u, v, bbox)
			var h: float = float(geo.call("elev_at", ll.x, ll.y))
			if h < -9000.0:
				h = 0.0
			else:
				valid_count += 1
				hmin = minf(hmin, h)
				hmax = maxf(hmax, h)
			norms[j * grid_u + i] = h
	elev_min = hmin if valid_count > 0 else 0.0
	elev_max = hmax if valid_count > 0 else 0.0
	var span := maxf(1.0, elev_max - elev_min)
	for k in norms.size():
		norms[k] = clampf((norms[k] - elev_min) / span, 0.0, 1.0)
	# 展示级 3×3 两次平滑：只作用于渲染网格，不修改原始 DEM 高程与地理坐标；
	# 目的是压低三角面高频噪声，让山脊/河谷轮廓可读。
	var smoothed := norms.duplicate()
	for _p in 2:
		var src := smoothed.duplicate()
		for j in grid_v:
			for i in grid_u:
				var sum := 0.0
				var cnt := 0
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var ii := clampi(i + di, 0, grid_u - 1)
						var jj := clampi(j + dj, 0, grid_v - 1)
						sum += src[jj * grid_u + ii]
						cnt += 1
				smoothed[j * grid_u + i] = sum / float(cnt)
	norms = smoothed
	var layer: Dictionary = geo.call("relief_for", bbox)
	layer_id = str(layer.get("id", "global"))
	m_per_px = float(layer.get("m_per_px", 135.0))

func norm_at(u: float, v: float) -> float:
	var x := clampf(u, 0.0, 1.0) * float(grid_u - 1)
	var y := clampf(v, 0.0, 1.0) * float(grid_v - 1)
	var x0 := clampi(int(floor(x)), 0, grid_u - 2)
	var y0 := clampi(int(floor(y)), 0, grid_v - 2)
	var fx := x - float(x0)
	var fy := y - float(y0)
	var n00 := norms[y0 * grid_u + x0]
	var n10 := norms[y0 * grid_u + x0 + 1]
	var n01 := norms[(y0 + 1) * grid_u + x0]
	var n11 := norms[(y0 + 1) * grid_u + x0 + 1]
	return lerpf(lerpf(n00, n10, fx), lerpf(n01, n11, fx), fy)

func local_pos(u: float, v: float) -> Vector3:
	var n := norm_at(u, v)
	# 边缘裙边：让切片贴合展示台衬板
	var edge := smoothstep(0.0, 0.035, u) * smoothstep(1.0, 0.965, u) \
		* smoothstep(0.0, 0.035, v) * smoothstep(1.0, 0.965, v)
	var y := BASE_Y + n * RELIEF * (0.25 + 0.75 * edge)
	return Vector3((u - 0.5) * size_u, y, (v - 0.5) * size_v)

func local_for_lonlat(lon: float, lat: float) -> Vector3:
	var uv: Vector2 = geo.call("project", lon, lat, bbox)
	return local_pos(uv.x, uv.y)

## 与 build_mesh() 三角剖分一致的精确表面高度（三角形 a-b-d / a-d-c，对角线 a–d）。
## 贴地叠层（省界、河道）用它取高度，双线性插值在陡坡处会与三角面有厘米级偏差导致埋线/闪面。
func _grid_y(i: int, j: int) -> float:
	var u := float(i) / float(grid_u - 1)
	var v := float(j) / float(grid_v - 1)
	var edge := smoothstep(0.0, 0.035, u) * smoothstep(1.0, 0.965, u) \
		* smoothstep(0.0, 0.035, v) * smoothstep(1.0, 0.965, v)
	return BASE_Y + norms[j * grid_u + i] * RELIEF * (0.25 + 0.75 * edge)

func surface_y(u: float, v: float) -> float:
	var x := clampf(u, 0.0, 1.0) * float(grid_u - 1)
	var y := clampf(v, 0.0, 1.0) * float(grid_v - 1)
	var x0 := clampi(int(floor(x)), 0, grid_u - 2)
	var y0 := clampi(int(floor(y)), 0, grid_v - 2)
	var fx := x - float(x0)
	var fy := y - float(y0)
	var ya := _grid_y(x0, y0)
	var yb := _grid_y(x0 + 1, y0)
	var yc := _grid_y(x0, y0 + 1)
	var yd := _grid_y(x0 + 1, y0 + 1)
	if fx >= fy:
		return ya + (yb - ya) * fx + (yd - yb) * fy
	return ya + (yd - yc) * fx + (yc - ya) * fy

## 经纬度 → 贴地表面坐标：xz 与 local_for_lonlat 一致，y 取精确三角面高度 + lift
func draped_for_lonlat(lon: float, lat: float, lift: float) -> Vector3:
	var uv: Vector2 = geo.call("project", lon, lat, bbox)
	var u := clampf(uv.x, 0.0, 1.0)
	var v := clampf(uv.y, 0.0, 1.0)
	return Vector3((u - 0.5) * size_u, surface_y(u, v) + lift, (v - 0.5) * size_v)

func contains_lonlat(lon: float, lat: float) -> bool:
	return bool(geo.call("bbox_contains", bbox, lon, lat, 0.0))

func build_mesh() -> ArrayMesh:
	# 直接构造 Packed 数组：11k 顶点时比 SurfaceTool 逐顶点调用快一个量级，
	# 教师切换关注地点后桌面端不会因重建地形而卡住数秒。
	var nv := grid_u * grid_v
	var verts := PackedVector3Array()
	var norms_out := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	verts.resize(nv)
	norms_out.resize(nv)
	uvs.resize(nv)
	colors.resize(nv)
	var du := 1.0 / float(grid_u - 1)
	var dv := 1.0 / float(grid_v - 1)
	for j in grid_v:
		for i in grid_u:
			var idx := j * grid_u + i
			var u := float(i) * du
			var v := float(j) * dv
			var n := norms[idx]
			var edge := smoothstep(0.0, 0.035, u) * smoothstep(1.0, 0.965, u) \
				* smoothstep(0.0, 0.035, v) * smoothstep(1.0, 0.965, v)
			verts[idx] = Vector3((u - 0.5) * size_u, BASE_Y + n * RELIEF * (0.25 + 0.75 * edge), (v - 0.5) * size_v)
			var nor := _normal_grid(i, j, du, dv)
			norms_out[idx] = nor
			uvs[idx] = Vector2(u, v)
			# 顶点色 R = 归一化高程（着色器据此分层设色/画等高线）；不再烘焙明暗，
			# 明暗由真实法线在着色器内按多方向光重算，保证近看可复算。
			colors[idx] = Color(n, 0.0, 0.0)
	var indices := PackedInt32Array()
	indices.resize((grid_u - 1) * (grid_v - 1) * 6)
	var k := 0
	for j in range(grid_v - 1):
		for i in range(grid_u - 1):
			var a := j * grid_u + i
			var b := a + 1
			var c := a + grid_u
			var d := c + 1
			indices[k] = a; indices[k + 1] = b; indices[k + 2] = d; k += 3
			indices[k] = a; indices[k + 1] = d; indices[k + 2] = c; k += 3
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms_out
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _normal_grid(i: int, j: int, du: float, dv: float) -> Vector3:
	var il := maxi(i - 1, 0)
	var ir := mini(i + 1, grid_u - 1)
	var jd := maxi(j - 1, 0)
	var ju := mini(j + 1, grid_v - 1)
	var hl := norms[j * grid_u + il]
	var hr := norms[j * grid_u + ir]
	var hd := norms[jd * grid_u + i]
	var hu := norms[ju * grid_u + i]
	var span_u := float(ir - il) * du * size_u
	var span_v := float(ju - jd) * dv * size_v
	var dx := (hr - hl) * RELIEF / maxf(0.0001, span_u)
	var dz := (hu - hd) * RELIEF / maxf(0.0001, span_v)
	return Vector3(-dx, 1.0, -dz).normalized()

func _tri(st: SurfaceTool, p0: Vector3, n0: Vector3, uv0: Vector2, c0: Color,
		p1: Vector3, n1: Vector3, uv1: Vector2, c1: Color,
		p2: Vector3, n2: Vector3, uv2: Vector2, c2: Color) -> void:
	st.set_normal(n0); st.set_uv(uv0); st.set_color(c0); st.add_vertex(p0)
	st.set_normal(n1); st.set_uv(uv1); st.set_color(c1); st.add_vertex(p1)
	st.set_normal(n2); st.set_uv(uv2); st.set_color(c2); st.add_vertex(p2)

func _shade(n: Vector3) -> float:
	var light := Vector3(-0.55, 0.72, -0.42).normalized()
	return clampf(0.35 + 0.75 * n.dot(light), 0.0, 1.0)

func _normal(u: float, v: float, eps: float) -> Vector3:
	var hl := norm_at(maxf(0.0, u - eps), v)
	var hr := norm_at(minf(1.0, u + eps), v)
	var hd := norm_at(u, maxf(0.0, v - eps))
	var hu := norm_at(u, minf(1.0, v + eps))
	var dx := (hr - hl) * RELIEF / (2.0 * eps * size_u)
	var dz := (hu - hd) * RELIEF / (2.0 * eps * size_v)
	return Vector3(-dx, 1.0, -dz).normalized()

## 真实河道叠在真实地形上（不是示意曲线）
## 侧壁：把地形切片边缘落到基座，形成实体沙盘而不是悬空面片
func build_skirt_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bottom := BASE_Y - 0.001
	for i in range(grid_u - 1):
		var u0 := float(i) / float(grid_u - 1)
		var u1 := float(i + 1) / float(grid_u - 1)
		_skirt_quad(st, Vector2(u0, 0.0), Vector2(u1, 0.0), bottom)
		_skirt_quad(st, Vector2(u0, 1.0), Vector2(u1, 1.0), bottom)
	for j in range(grid_v - 1):
		var v0 := float(j) / float(grid_v - 1)
		var v1 := float(j + 1) / float(grid_v - 1)
		_skirt_quad(st, Vector2(0.0, v0), Vector2(0.0, v1), bottom)
		_skirt_quad(st, Vector2(1.0, v0), Vector2(1.0, v1), bottom)
	return st.commit()

func _skirt_quad(st: SurfaceTool, a: Vector2, b: Vector2, bottom: float) -> void:
	var pa := local_pos(a.x, a.y)
	var pb := local_pos(b.x, b.y)
	var q0 := Vector3(pa.x, pa.y, pa.z)
	var q1 := Vector3(pb.x, pb.y, pb.z)
	var q2 := Vector3(pa.x, bottom, pa.z)
	var q3 := Vector3(pb.x, bottom, pb.z)
	var n := Vector3(q1.z - q0.z, 0, -(q1.x - q0.x)).normalized()
	st.set_normal(n); st.add_vertex(q0)
	st.set_normal(n); st.add_vertex(q2)
	st.set_normal(n); st.add_vertex(q1)
	st.set_normal(n); st.add_vertex(q1)
	st.set_normal(n); st.add_vertex(q2)
	st.set_normal(n); st.add_vertex(q3)

func build_water_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := 0.016
	var up := Vector3.UP
	var rivers: Array = geo.get("rivers") as Array
	for seg in rivers:
		var d: Dictionary = seg
		var pts: Array = d.get("pts", [])
		var runs: Array = []
		var cur: Array[Vector3] = []
		for p in pts:
			if p is Array and (p as Array).size() >= 2:
				var arr: Array = p
				var lon := float(arr[0])
				var lat := float(arr[1])
				if contains_lonlat(lon, lat):
					cur.append(draped_for_lonlat(lon, lat, 0.012))
				elif not cur.is_empty():
					if cur.size() >= 2:
						runs.append(cur)
					cur = []
		if cur.size() >= 2:
			runs.append(cur)
		for world in runs:
			for k in range(world.size() - 1):
				var a: Vector3 = world[k]
				var b: Vector3 = world[k + 1]
				if a.distance_to(b) < 0.0005:
					continue
				var dir := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
				var perp := Vector3(dir.z, 0, -dir.x) * half
				var q0 := a - perp
				var q1 := a + perp
				var q2 := b - perp
				var q3 := b + perp
				_tri(st, q0, up, Vector2.ZERO, Color.WHITE, q1, up, Vector2.ZERO, Color.WHITE, q3, up, Vector2.ZERO, Color.WHITE)
				_tri(st, q0, up, Vector2.ZERO, Color.WHITE, q3, up, Vector2.ZERO, Color.WHITE, q2, up, Vector2.ZERO, Color.WHITE)
	return st.commit()

func vertical_exaggeration() -> float:
	var relief_m := maxf(1.0, elev_max - elev_min)
	var horizontal := span_km * 1000.0 / maxf(0.01, size_u)
	return (RELIEF / relief_m) / (1.0 / horizontal)

func note() -> String:
	var ci := contour_intervals()
	return "视野 %.0f×%.0f km · DEM z%d（%.0f m/px）· 高程 %.0f–%.0f m · 等高线 %.0f/%.0f m · 垂直夸大 ×%.1f（展示级，非真实坡度）· 网格 %d×%d" % [
		span_km, span_km / maxf(0.35, float(geo.call("bbox_aspect", bbox))),
		12 if layer_id == "zg" else 10, m_per_px, elev_min, elev_max, ci.x, ci.y,
		vertical_exaggeration(), grid_u, grid_v]