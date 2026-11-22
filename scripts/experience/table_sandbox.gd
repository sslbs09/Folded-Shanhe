class_name TableSandbox
extends Node3D
## V15：实体木质战役沙盘（厚木框 + 内嵌地形切片 + 侧壁/底座）。
##
## 数据来源与精度（继承 GeoAudit-01）：
##   - 全域块：v09_global_dem.png（zoom10，约 138 m/px）
##   - 局部块：v09_zg_dem.png（zoom12，约 34 m/px；仅 106.3–107.1E / 27.35–27.9N 内）
##   目标点不在局部块内时自动降级到全域块，并在图注标明“全域 z10”。
##
## 视觉：1 单位 = 1 米；地形是桌面上的一件**实体模型**——外框、底座、侧壁与内嵌地形切片；
## 高程按当前视野 min/max 归一化后显示，垂直夸大倍数写进图注（真实高程数据未改）。
## 战略尺度是概括地形（DEM 直接采样，非逐点实测）；局部观察仍用原 V09 大地形。

signal location_pressed(lid: String)
signal focus_changed(lid: String, span_km: float)

const GRID_X := 120
const GRID_Y := 84
const RELIEF_M := 0.300              # 地形切片最高点相对底座的高度（米）
const TRAY_W := 1.40                 # 木框内沿（米）
const TRAY_D := 0.82
const FRAME_W := 0.055               # 木框厚度
const WALL_H := 0.075                # 侧壁高度
const BASE_H := 0.035                # 底座厚度
const TERRAIN_Y := 0.012             # 地形切片底面（相对底座顶面）
const MARKER_R := 0.006

var geo_global: GeoMap
var geo_local: GeoMap
var locations: Array = []
var actions: Array = []
var routes: Array = []
var river_segments: Array = []
var action_nodes: Dictionary = {}
var route_nodes: Dictionary = {}
var markers: Dictionary = {}
var current_center := Vector2(106.45, 27.62)
var current_span_km := 130.0
var current_lid := ""
var source_tag := "global"
var table_size := Vector2(TRAY_W, TRAY_D)
var mesh_root: Node3D
var mesh_inst: MeshInstance3D
var marker_root: Node3D
var line_root: Node3D
var frame_root: Node3D
var caption: Label3D
var plan_root: Node3D
var plan_root_pts: Array = []
var highlight_node: Node3D
var _plan_pts: Array = []
var time_filter := -1.0
const ROUTE_META := {
	"SR1": [10.5, "red"], "SR2": [14.9, "red"], "SR3": [15.9, "red"],
	"SR4": [11.1, "kmt"], "SR5": [14.8, "kmt"],
}
const BATTLE_SITES := {"lubanchang": "3/15 鲁班场战斗", "tucheng": "1/28 土城战斗"}
var _last_hmin := 0.0
var _last_relief := 1.0

func setup(gg: GeoMap, gl: GeoMap, locs: Array, acts: Array, rts: Array, rivers: Array = []) -> void:
	geo_global = gg
	geo_local = gl
	locations = locs
	actions = acts
	routes = rts
	river_segments = rivers
	frame_root = Node3D.new()
	frame_root.name = "SandboxFrame"
	add_child(frame_root)
	mesh_root = Node3D.new()
	mesh_root.name = "SandboxMesh"
	add_child(mesh_root)
	marker_root = Node3D.new()
	marker_root.name = "SandboxMarkers"
	add_child(marker_root)
	line_root = Node3D.new()
	line_root.name = "SandboxLines"
	add_child(line_root)
	plan_root = Node3D.new()
	plan_root.name = "StudentPlan"
	add_child(plan_root)
	_build_frame()
	caption = Label3D.new()
	caption.name = "SandboxCaption"
	caption.font_size = 26
	caption.pixel_size = 0.00055
	caption.modulate = Color(0.93, 0.86, 0.68)
	caption.outline_size = 0
	caption.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	caption.position = Vector3(0, WALL_H * 0.52, TRAY_D * 0.5 + FRAME_W + 0.002)
	add_child(caption)
	_show_global(false)

# ---------------------------------------------------------------- 木框 / 底座 / 侧壁

func _build_frame() -> void:
	for c in frame_root.get_children():
		c.queue_free()
	# 底座（略大于木框）
	var base := _box_mesh(Vector3(TRAY_W + FRAME_W * 2 + 0.03, BASE_H, TRAY_D + FRAME_W * 2 + 0.03),
		Color(0.24, 0.17, 0.11))
	base.position.y = -BASE_H * 0.5
	frame_root.add_child(base)
	# 木框四边（上沿高于桌面）
	var fw := FRAME_W
	var fh := WALL_H + 0.02
	var frame_col := Color(0.50, 0.36, 0.23)
	var along_x := _box_mesh(Vector3(TRAY_W + fw * 2, fh, fw), frame_col)
	along_x.position = Vector3(0, fh * 0.5, -TRAY_D * 0.5 - fw * 0.5)
	frame_root.add_child(along_x)
	var along_x2 := _box_mesh(Vector3(TRAY_W + fw * 2, fh, fw), frame_col)
	along_x2.position = Vector3(0, fh * 0.5, TRAY_D * 0.5 + fw * 0.5)
	frame_root.add_child(along_x2)
	var along_z := _box_mesh(Vector3(fw, fh, TRAY_D), frame_col.darkened(0.05))
	along_z.position = Vector3(-TRAY_W * 0.5 - fw * 0.5, fh * 0.5, 0)
	frame_root.add_child(along_z)
	var along_z2 := _box_mesh(Vector3(fw, fh, TRAY_D), frame_col.darkened(0.05))
	along_z2.position = Vector3(TRAY_W * 0.5 + fw * 0.5, fh * 0.5, 0)
	frame_root.add_child(along_z2)
	# 内壁土层（地形切片侧壁，避免看到空洞）
	var soil := Color(0.30, 0.23, 0.16)
	var wall_n := _box_mesh(Vector3(TRAY_W, WALL_H, 0.012), soil)
	wall_n.position = Vector3(0, WALL_H * 0.5, -TRAY_D * 0.5 + 0.006)
	frame_root.add_child(wall_n)
	var wall_s := _box_mesh(Vector3(TRAY_W, WALL_H, 0.012), soil)
	wall_s.position = Vector3(0, WALL_H * 0.5, TRAY_D * 0.5 - 0.006)
	frame_root.add_child(wall_s)
	var wall_w := _box_mesh(Vector3(0.012, WALL_H, TRAY_D), soil.darkened(0.05))
	wall_w.position = Vector3(-TRAY_W * 0.5 + 0.006, WALL_H * 0.5, 0)
	frame_root.add_child(wall_w)
	var wall_e := _box_mesh(Vector3(0.012, WALL_H, TRAY_D), soil.darkened(0.05))
	wall_e.position = Vector3(TRAY_W * 0.5 - 0.006, WALL_H * 0.5, 0)
	frame_root.add_child(wall_e)
	# 框顶亮边（木框受光面）
	for pair in [[0.0, -1.0], [0.0, 1.0], [-1.0, 0.0], [1.0, 0.0]]:
		var ex := float(pair[0])
		var ez := float(pair[1])
		var len_x := TRAY_W + fw * 2 if absf(ez) > 0.5 else fw
		var len_z := TRAY_D + fw * 2 if absf(ex) > 0.5 else fw
		var rim := _box_mesh(Vector3(len_x, 0.006, len_z), Color(0.58, 0.45, 0.29))
		rim.position = Vector3(ex * (TRAY_W * 0.5 + fw * 0.5), fh + 0.003, ez * (TRAY_D * 0.5 + fw * 0.5))
		frame_root.add_child(rim)
	# 框上黄铜角片（少量）
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var corner := _box_mesh(Vector3(0.05, 0.006, 0.05), Color(0.55, 0.44, 0.22))
			corner.position = Vector3(sx * (TRAY_W * 0.5 + fw * 0.5), fh + 0.003, sz * (TRAY_D * 0.5 + fw * 0.5))
			frame_root.add_child(corner)

# ---------------------------------------------------------------- 采样

func _sources() -> Array:
	var out: Array = []
	if geo_local != null and geo_local.dem != null:
		out.append(["local", geo_local])
	if geo_global != null and geo_global.dem != null:
		out.append(["global", geo_global])
	return out

func _pick_source(lon: float, lat: float) -> Array:
	for s in _sources():
		var tag := str((s as Array)[0])
		var g := (s as Array)[1] as GeoMap
		if tag == "local":
			if lon >= g.bbox_west and lon <= g.bbox_east and lat >= g.bbox_south and lat <= g.bbox_north:
				return s
		else:
			return s
	return ["none", null]

func _elev(lon: float, lat: float) -> float:
	var s := _pick_source(lon, lat)
	if s[1] == null:
		return 0.0
	var g := s[1] as GeoMap
	return maxf(0.0, g.elev_at(lon, lat))

func _bbox_for(center: Vector2, span_km: float) -> Array:
	var dlat := span_km * float(GRID_Y) / float(GRID_X) / 110.574
	var dlon := span_km / (111.320 * cos(deg_to_rad(center.y)))
	return [center.x - dlon * 0.5, center.y - dlat * 0.5, center.x + dlon * 0.5, center.y + dlat * 0.5]

func _show_global(animate: bool) -> void:
	current_lid = ""
	current_center = Vector2(106.45, 27.62)
	current_span_km = 130.0
	source_tag = "global"
	_rebuild(animate)
	focus_changed.emit("", current_span_km)

func focus_on(lid: String, span_km: float = 26.0) -> bool:
	var loc := _loc(lid)
	if loc.is_empty():
		return false
	var lon := float(loc.get("longitude", 0.0))
	var lat := float(loc.get("latitude", 0.0))
	current_lid = lid
	current_center = Vector2(lon, lat)
	current_span_km = span_km
	var s := _pick_source(lon, lat)
	source_tag = str(s[0])
	_rebuild(true)
	focus_changed.emit(lid, span_km)
	return true

func back_to_global() -> void:
	_show_global(true)

# ---------------------------------------------------------------- 地形网格

func _rebuild(animate: bool) -> void:
	if geo_global == null:
		return
	for c in mesh_root.get_children():
		c.queue_free()
	for c in marker_root.get_children():
		c.queue_free()
	for c in line_root.get_children():
		c.queue_free()
	markers.clear()
	action_nodes.clear()
	route_nodes.clear()
	highlight_node = null
	var bb := _bbox_for(current_center, current_span_km)
	var west := float(bb[0])
	var south := float(bb[1])
	var east := float(bb[2])
	var north := float(bb[3])
	var heights := PackedFloat32Array()
	heights.resize(GRID_X * GRID_Y)
	var hmin := 1.0e9
	var hmax := -1.0e9
	for j in range(GRID_Y):
		var lat := north - (north - south) * float(j) / float(GRID_Y - 1)
		for i in range(GRID_X):
			var lon := west + (east - west) * float(i) / float(GRID_X - 1)
			var h := _elev(lon, lat)
			heights[j * GRID_X + i] = h
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	var relief := maxf(1.0, hmax - hmin)
	# 展示级 3×3 两次平滑，压低三角面高频噪声；原始 DEM 高程不变
	var smoothed := heights.duplicate()
	for _p in 2:
		var src := smoothed.duplicate()
		for j in range(GRID_Y):
			for i in range(GRID_X):
				var sum := 0.0
				var cnt := 0
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var ii := clampi(i + di, 0, GRID_X - 1)
						var jj := clampi(j + dj, 0, GRID_Y - 1)
						sum += src[jj * GRID_X + ii]
						cnt += 1
				smoothed[j * GRID_X + i] = sum / float(cnt)
	heights = smoothed
	_last_hmin = hmin
	_last_relief = relief
	var cell_x := current_span_km * 1000.0 / float(GRID_X - 1)
	var cell_y := current_span_km * float(GRID_Y) / float(GRID_X) * 1000.0 / float(GRID_Y - 1)
	var ldir := Vector3(0.48, 0.72, 0.50).normalized()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	for j in range(GRID_Y):
		for i in range(GRID_X):
			var h := heights[j * GRID_X + i]
			var x := (float(i) / float(GRID_X - 1) - 0.5) * TRAY_W
			var z := (float(j) / float(GRID_Y - 1) - 0.5) * TRAY_D
			var y := TERRAIN_Y + (h - hmin) / relief * RELIEF_M
			verts.append(Vector3(x, y, z))
			var iL := maxi(i - 1, 0)
			var iR := mini(i + 1, GRID_X - 1)
			var jU := maxi(j - 1, 0)
			var jD := mini(j + 1, GRID_Y - 1)
			var dzdx := (heights[j * GRID_X + iR] - heights[j * GRID_X + iL]) / (float(iR - iL) * cell_x)
			var dzdy := (heights[jD * GRID_X + i] - heights[jU * GRID_X + i]) / (float(jD - jU) * cell_y)
			var nrm := Vector3(-dzdx, 1.0, -dzdy).normalized()
			var lam := clampf(nrm.dot(ldir), 0.0, 1.0)
			var t := (h - hmin) / relief
			# 分带（类等高线）：让平缓台地也有可读的地形层次
			var band_f := t * 22.0
			var band := floorf(band_f) / 22.0
			var c := _terrain_color(band)
			# 交替明暗带 + 带边暗线：平缓台地也能读出等高层次
			if int(floorf(band_f)) % 2 == 0:
				c = c.lightened(0.035)
			else:
				c = c.darkened(0.025)
			if absf(band_f - roundf(band_f)) < 0.10:
				c = c.darkened(0.09)
			var shade := 0.44 + 0.74 * lam
			if dzdx * dzdx + dzdy * dzdy > 0.09:
				shade *= 0.92
			c = Color(c.r * shade, c.g * shade, c.b * shade, 1.0)
			cols.append(c)
	for j in range(GRID_Y - 1):
		for i in range(GRID_X - 1):
			var a := j * GRID_X + i
			var b := a + 1
			var c := a + GRID_X
			var d := c + 1
			_tri(st, verts, cols, a, c, b)
			_tri(st, verts, cols, b, c, d)
	st.generate_normals()
	var mesh := st.commit()
	mesh_inst = MeshInstance3D.new()
	mesh_inst.name = "Heightfield"
	mesh_inst.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.95
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mesh_inst.material_override = mat
	mesh_root.add_child(mesh_inst)
	# 地形切片侧壁（土色），把网格边缘与木框之间填实，形成“切片”厚度
	_add_slice_walls(bb, hmin, relief)
	_place_rivers(bb, hmin, relief)
	_place_markers(bb, hmin, relief)
	_place_actions(bb, hmin, relief)
	_highlight(current_lid, bb, hmin, relief)
	var tag := "局部 z12" if source_tag == "local" else "全域 z10"
	var exag := (RELIEF_M / relief) / (TRAY_W / (current_span_km * 1000.0))
	caption.text = "%s ｜ %.0f×%.0f km ｜ %s ｜ 垂直夸大 ×%.1f（高程数据未改）\n高程 %d–%d m ｜ 战略尺度为 DEM 概括，非逐点实测" % [
		"全局战局" if current_lid == "" else _title_of(current_lid),
		current_span_km, current_span_km * float(GRID_Y) / float(GRID_X), tag,
		exag, int(hmin), int(hmax)]
	if animate:
		mesh_root.scale = Vector3(1, 0.14, 1)
		var tw := create_tween()
		tw.tween_property(mesh_root, "scale", Vector3.ONE, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 时间门禁：只显示 time_sort ≤ 当前时刻的史料行动与示意线
func set_time(t: float) -> void:
	if is_equal_approx(time_filter, t):
		return
	time_filter = t
	if mesh_inst != null:
		_rebuild(false)

## 供 UI 引用的比例/精度说明（标注在史料面板默认页）
func scale_note() -> String:
	var exag := (RELIEF_M / _last_relief) / (TRAY_W / (current_span_km * 1000.0))
	return "沙盘 %.0f×%.0f km ｜ %s ｜ 垂直夸大 ×%.1f ｜ 高程 %d–%d m（高程数据未改；战略尺度为 DEM 概括，非逐点实测）" % [
		current_span_km, current_span_km * float(GRID_Y) / float(GRID_X),
		("局部 z12" if source_tag == "local" else "全域 z10"),
		exag, int(_last_hmin), int(_last_hmin + _last_relief)]

func _terrain_color(t: float) -> Color:
	# 实体沙盘配色：暗绿→土黄→褐灰→浅灰，低饱和
	if t < 0.14:
		return Color(0.30, 0.33, 0.22)
	if t < 0.34:
		return Color(0.38, 0.40, 0.26)
	if t < 0.54:
		return Color(0.48, 0.45, 0.30)
	if t < 0.72:
		return Color(0.58, 0.51, 0.37)
	if t < 0.87:
		return Color(0.67, 0.61, 0.47)
	return Color(0.78, 0.74, 0.63)

func _add_slice_walls(bb: Array, hmin: float, relief: float) -> void:
	# 四边竖直切片：沿网格边缘下探到 TERRAIN_Y，避免看到“漂浮薄片”
	var wall_col := Color(0.29, 0.22, 0.15)
	for side in range(4):
		var pts: Array[Vector3] = []
		var n := GRID_X if side < 2 else GRID_Y
		for k in range(n):
			var i := k if side < 2 else (0 if side == 2 else GRID_X - 1)
			var j := (0 if side == 0 else GRID_Y - 1) if side < 2 else k
			var lon := float(bb[0]) + (float(bb[2]) - float(bb[0])) * float(i) / float(GRID_X - 1)
			var lat := float(bb[3]) - (float(bb[3]) - float(bb[1])) * float(j) / float(GRID_Y - 1)
			var h := _elev(lon, lat)
			pts.append(Vector3((float(i) / float(GRID_X - 1) - 0.5) * TRAY_W,
				TERRAIN_Y + (h - hmin) / relief * RELIEF_M,
				(float(j) / float(GRID_Y - 1) - 0.5) * TRAY_D))
		var st2 := SurfaceTool.new()
		st2.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(pts.size() - 1):
			var a := pts[k]
			var b := pts[k + 1]
			var a2 := Vector3(a.x, TERRAIN_Y, a.z)
			var b2 := Vector3(b.x, TERRAIN_Y, b.z)
			st2.set_color(wall_col); st2.add_vertex(a)
			st2.set_color(wall_col); st2.add_vertex(a2)
			st2.set_color(wall_col); st2.add_vertex(b)
			st2.set_color(wall_col); st2.add_vertex(b)
			st2.set_color(wall_col); st2.add_vertex(a2)
			st2.set_color(wall_col); st2.add_vertex(b2)
		var mi := MeshInstance3D.new()
		mi.mesh = st2.commit()
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		mesh_root.add_child(mi)

func _tri(st: SurfaceTool, verts: Array[Vector3], cols: Array[Color], a: int, b: int, c: int) -> void:
	st.set_color(cols[a]); st.add_vertex(verts[a])
	st.set_color(cols[b]); st.add_vertex(verts[b])
	st.set_color(cols[c]); st.add_vertex(verts[c])

# ---------------------------------------------------------------- 点位 / 行动 / 水系

func _pos_for(lon: float, lat: float, bb: Array, hmin: float, relief: float) -> Vector3:
	var u := (lon - float(bb[0])) / (float(bb[2]) - float(bb[0]))
	var v := (lat - float(bb[1])) / (float(bb[3]) - float(bb[1]))
	var h := _elev(lon, lat)
	return Vector3((u - 0.5) * TRAY_W, TERRAIN_Y + (h - hmin) / relief * RELIEF_M,
		(0.5 - v) * TRAY_D)

func _place_rivers(bb: Array, hmin: float, relief: float) -> void:
	for seg in river_segments:
		var pts: Array = (seg as Dictionary).get("pts", [])
		if pts.size() < 2:
			continue
		for i in range(pts.size() - 1):
			var a := pts[i] as Array
			var b := pts[i + 1] as Array
			if not (_inside(float(a[0]), float(a[1]), bb) and _inside(float(b[0]), float(b[1]), bb)):
				continue
			var pa := _pos_for(float(a[0]), float(a[1]), bb, hmin, relief) + Vector3(0, 0.005, 0)
			var pb := _pos_for(float(b[0]), float(b[1]), bb, hmin, relief) + Vector3(0, 0.005, 0)
			var segm := _cyl(0.0042, pa.distance_to(pb), Color(0.22, 0.36, 0.48))
			segm.position = (pa + pb) * 0.5
			var dir := pb - pa
			if dir.length() > 0.0001:
				var up := Vector3.UP
				var axis := up.cross(dir.normalized())
				if axis.length() > 0.0001:
					segm.quaternion = Quaternion(axis.normalized(), up.angle_to(dir.normalized()))
			line_root.add_child(segm)

func _clamp_lon(lon: float, bb: Array) -> float:
	return clampf(lon, float(bb[0]), float(bb[2]))

func _clamp_lat(lat: float, bb: Array) -> float:
	return clampf(lat, float(bb[1]), float(bb[3]))

func _inside(lon: float, lat: float, bb: Array) -> bool:
	return lon >= float(bb[0]) and lon <= float(bb[2]) and lat >= float(bb[1]) and lat <= float(bb[3])

func _place_markers(bb: Array, hmin: float, relief: float) -> void:
	for l in locations:
		var loc := l as Dictionary
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if not _inside(lon, lat, bb):
			continue
		var lid := str(loc.get("location_id", ""))
		var p := _pos_for(lon, lat, bb, hmin, relief)
		var node := Node3D.new()
		node.name = "Loc_" + lid
		node.position = p + Vector3(0, 0.003, 0)
		var pin := _sph(0.008, Color(0.90, 0.68, 0.26))
		node.add_child(pin)
		var key_labels := ["gouba", "dagu_xinchang", "lubanchang", "maotai"]
		if lid in key_labels:
			var lb := Label3D.new()
			lb.text = str(loc.get("historical_name", lid))
			lb.font_size = 30
			lb.pixel_size = 0.0007
			lb.outline_size = 4
			lb.outline_modulate = Color(0.18, 0.13, 0.09, 0.9)
			lb.modulate = Color(0.95, 0.91, 0.80)
			lb.position = Vector3(0, 0.016, 0)
			lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			node.add_child(lb)
		marker_root.add_child(node)
		markers[lid] = node

func visible_actions() -> Array:
	var out: Array = []
	for a in actions:
		var act := a as Dictionary
		if time_filter >= 0.0 and float(act.get("t0", -1.0)) > time_filter:
			continue
		if str(act.get("location", "")) != "" and _loc(str(act.get("location", ""))).is_empty():
			continue
		out.append(act)
	return out

func _place_actions(bb: Array, hmin: float, relief: float) -> void:
	for a in visible_actions():
		var act := a as Dictionary
		var lid := str(act.get("location", ""))
		if lid == "":
			continue
		var loc := _loc(lid)
		if loc.is_empty():
			continue
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if not _inside(lon, lat, bb):
			continue
		var p := _pos_for(lon, lat, bb, hmin, relief)
		var side := str(act.get("side", "red"))
		var c := Color(0.80, 0.28, 0.20) if side == "red" else Color(0.32, 0.48, 0.64)
		var node := Node3D.new()
		node.position = p + Vector3(0, 0.010, 0)
		node.add_child(_cyl(0.006, 0.016, c))
		action_nodes[str(act.get("id", ""))] = node
		marker_root.add_child(node)
	# 交战地点标记（史料有明确交战记载的地点）
	for lid in BATTLE_SITES:
		if not markers.has(lid):
			continue
		if time_filter >= 0.0 and time_filter < 14.0 and lid == "lubanchang":
			continue
		var mp := (markers[lid] as Node3D).position
		var bm := Node3D.new()
		var r1 := _box_mesh(Vector3(0.050, 0.005, 0.008), Color(0.86, 0.24, 0.18))
		r1.rotation_degrees.y = 45.0
		bm.add_child(r1)
		var r2 := _box_mesh(Vector3(0.050, 0.005, 0.008), Color(0.22, 0.34, 0.62))
		r2.rotation_degrees.y = -45.0
		bm.add_child(r2)
		var bl := Label3D.new()
		bl.text = "交战 " + str(BATTLE_SITES[lid])
		bl.font_size = 30
		bl.pixel_size = 0.0006
		bl.modulate = Color(1.0, 0.86, 0.62)
		bl.outline_size = 4
		bl.outline_modulate = Color(0.16, 0.10, 0.06, 0.9)
		bl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bl.position = Vector3(0, 0.024, 0)
		bm.add_child(bl)
		bm.position = mp + Vector3(0, 0.004, 0)
		marker_root.add_child(bm)
	for r in routes:
		var rt := r as Dictionary
		var rid := str(rt.get("id", ""))
		var meta: Array = ROUTE_META.get(rid, [0.0, "red"])
		if time_filter >= 0.0 and float(meta[0]) > time_filter:
			continue
		var pts: Array = rt.get("points", [])
		if pts.size() < 2:
			continue
		var node2 := Node3D.new()
		var col := Color(0.88, 0.16, 0.10) if str(meta[1]) == "red" else Color(0.14, 0.24, 0.66)
		for i in range(pts.size() - 1):
			var a2 := pts[i] as Array
			var b2 := pts[i + 1] as Array
			var a_in := _inside(float(a2[0]), float(a2[1]), bb)
			var b_in := _inside(float(b2[0]), float(b2[1]), bb)
			if not (a_in or b_in):
				continue
			var la := _clamp_lon(float(a2[0]), bb)
			var lb := _clamp_lat(float(a2[1]), bb)
			var lc := _clamp_lon(float(b2[0]), bb)
			var ld := _clamp_lat(float(b2[1]), bb)
			var pa := _pos_for(la, lb, bb, hmin, relief) + Vector3(0, 0.006, 0)
			var pb := _pos_for(lc, ld, bb, hmin, relief) + Vector3(0, 0.006, 0)
			node2.add_child(_dashed_segment(pa, pb, 8, col))
		if node2.get_child_count() > 0:
			# 末端箭头（方向感）
			var last_a: Array = pts[pts.size() - 2]
			var last_b: Array = pts[pts.size() - 1]
			if _inside(float(last_a[0]), float(last_a[1]), bb) and _inside(float(last_b[0]), float(last_b[1]), bb):
				var pa2 := _pos_for(float(last_a[0]), float(last_a[1]), bb, hmin, relief) + Vector3(0, 0.008, 0)
				var pb2 := _pos_for(float(last_b[0]), float(last_b[1]), bb, hmin, relief) + Vector3(0, 0.008, 0)
				node2.add_child(_arrow(pa2, pb2, col))
			line_root.add_child(node2)
			route_nodes[rid] = node2

func _arrow(a: Vector3, b: Vector3, c: Color) -> Node3D:
	var holder := Node3D.new()
	var dir := b - a
	if dir.length() < 0.0001:
		return holder
	var head := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.016, 0.026, 0.016)
	head.mesh = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 0.35
	head.material_override = mat
	head.position = b + dir.normalized() * 0.010
	var up := Vector3.UP
	var axis := up.cross(dir.normalized())
	if axis.length() > 0.0001:
		head.quaternion = Quaternion(axis.normalized(), up.angle_to(dir.normalized()))
	holder.add_child(head)
	return holder

func _dashed_segment(a: Vector3, b: Vector3, dashes: int, c: Color) -> Node3D:
	var holder := Node3D.new()
	var dir := b - a
	for i in range(dashes):
		if i % 2 == 1:
			continue
		var t0 := float(i) / float(dashes)
		var t1 := float(i + 1) / float(dashes) * 0.9
		var pa := a + dir * t0
		var pb := a + dir * t1
		var mid := (pa + pb) * 0.5
		var seg := _cyl(0.0042, pa.distance_to(pb), c)
		seg.position = mid
		if dir.length() > 0.0001:
			var up := Vector3.UP
			var axis := up.cross(dir.normalized())
			if axis.length() > 0.0001:
				seg.quaternion = Quaternion(axis.normalized(), up.angle_to(dir.normalized()))
		holder.add_child(seg)
	return holder

func _highlight(lid: String, bb: Array, hmin: float, relief: float) -> void:
	if highlight_node != null and is_instance_valid(highlight_node):
		highlight_node.queue_free()
	highlight_node = null
	if lid == "":
		return
	var loc := _loc(lid)
	if loc.is_empty():
		return
	var p := _pos_for(float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)), bb, hmin, relief)
	var ring := Node3D.new()
	var mi := _torus(0.030, 0.0035, Color(0.92, 0.70, 0.26))
	mi.rotation_degrees.x = 90.0
	ring.add_child(mi)
	var mi2 := _torus(0.042, 0.002, Color(0.82, 0.58, 0.20))
	mi2.rotation_degrees.x = 90.0
	ring.add_child(mi2)
	ring.position = p + Vector3(0, 0.008, 0)
	marker_root.add_child(ring)
	highlight_node = ring

func add_plan_point(world_pos: Vector3) -> bool:
	var local := to_local(world_pos)
	local.y = maxf(local.y, TERRAIN_Y + 0.004)
	_plan_pts.append(local)
	if _plan_pts.size() < 2:
		return false
	var a: Vector3 = _plan_pts[_plan_pts.size() - 2]
	var b: Vector3 = _plan_pts[_plan_pts.size() - 1]
	var seg := _dashed_segment(a + Vector3(0, 0.006, 0), b + Vector3(0, 0.006, 0), 10,
		Color(0.30, 0.62, 0.78))
	plan_root.add_child(seg)
	var lb := Label3D.new()
	lb.text = "学生推演（非史实）"
	lb.font_size = 26
	lb.pixel_size = 0.0006
	lb.modulate = Color(0.72, 0.90, 1.0)
	lb.outline_size = 4
	lb.outline_modulate = Color(0.10, 0.14, 0.18, 0.9)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.position = (a + b) * 0.5 + Vector3(0, 0.022, 0)
	plan_root.add_child(lb)
	_plan_pts = []
	return true

func plan_point_count() -> int:
	return _plan_pts.size()

func clear_plan() -> void:
	for c in plan_root.get_children():
		c.queue_free()
	_plan_pts = []

func press_at(world_pos: Vector3) -> String:
	var best := ""
	var best_d := 0.028
	for lid in markers:
		var n := markers[lid] as Node3D
		var d := n.global_position.distance_to(world_pos)
		if d < best_d:
			best_d = d
			best = str(lid)
	if best != "":
		location_pressed.emit(best)
	return best

func _loc(lid: String) -> Dictionary:
	for l in locations:
		if str((l as Dictionary).get("location_id", "")) == lid:
			return l as Dictionary
	return {}

func _title_of(lid: String) -> String:
	var loc := _loc(lid)
	return str(loc.get("historical_name", lid))

# ---------------------------------------------------------------- 基础几何

func _sph(r: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 0.5
	mi.material_override = mat
	return mi

func _torus(ring_r: float, tube: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := TorusMesh.new()
	m.inner_radius = ring_r - tube
	m.outer_radius = ring_r
	m.rings = 20
	m.ring_segments = 8
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 0.45
	mi.material_override = mat
	return mi

func _cyl(r: float, h: float, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = maxf(h, 0.001)
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 0.4
	mi.material_override = mat
	return mi

func _box_mesh(size: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.9
	mi.material_override = mat
	return mi