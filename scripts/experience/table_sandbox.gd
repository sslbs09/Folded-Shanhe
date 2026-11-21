class_name TableSandbox
extends Node3D
## V12：会议桌上的立体战役沙盘（米制，1 unit = 1 m）。
##
## 数据来源与精度（继承 GeoAudit-01）：
##   - 全域块：v09_global_dem.png（zoom10，约 138 m/px）
##   - 局部块：v09_zg_dem.png（zoom12，约 34 m/px；仅 106.3–107.1E / 27.35–27.9N 内）
##   目标点不在局部块内时自动降级到全域块，并在 label 注记“全域精度”。
## 坐标：经纬度经 GeoMap 采样高程；沙盘内 x/z 由 bbox 线性映射，不移动玩家或相机。
## 参考：GeoAudit-01 §9；禁止把示意线画成实线行军路线。

signal location_pressed(lid: String)
signal focus_changed(lid: String, span_km: float)

const GRID_X := 96
const GRID_Y := 72
const RELIEF_M := 0.24          # 最高峰在沙盘上的高度（米制）
const MARKER_R := 0.006

var geo_global: GeoMap
var geo_local: GeoMap
var locations: Array = []
var actions: Array = []
var routes: Array = []
var action_nodes: Dictionary = {}     # action_id -> Node3D
var route_nodes: Dictionary = {}      # route_id -> Node3D
var markers: Dictionary = {}          # location_id -> Node3D
var current_center := Vector2(106.45, 27.62)
var current_span_km := 120.0
var current_lid := ""
var source_tag := "global"
var table_size := Vector2(1.44, 0.86)
var mesh_root: Node3D
var mesh_inst: MeshInstance3D
var marker_root: Node3D
var line_root: Node3D
var caption: Label3D
var time_filter := -1.0               # <0 = 不按时间过滤（会议沙盘只显示当前 Beat 相关）
var plan_root: Node3D
var _plan_pts: Array = []

func setup(gg: GeoMap, gl: GeoMap, locs: Array, acts: Array, rts: Array) -> void:
	geo_global = gg
	geo_local = gl
	locations = locs
	actions = acts
	routes = rts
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
	caption = Label3D.new()
	caption.name = "SandboxCaption"
	caption.font_size = 28
	caption.pixel_size = 0.0008
	caption.modulate = Color(0.86, 0.80, 0.64)
	caption.outline_size = 8
	caption.outline_modulate = Color(0.05, 0.05, 0.04, 0.9)
	caption.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	caption.position = Vector3(0, 0.012, table_size.y * 0.5 + 0.05)
	add_child(caption)
	_show_global(false)

func _sources() -> Array:
	# 返回可用采样器：局部块优先（更高分辨率），全域兜底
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
	var h := g.elev_at(lon, lat)
	return maxf(0.0, h)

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
	var bb := _bbox_for(current_center, current_span_km)
	var west := float(bb[0])
	var south := float(bb[1])
	var east := float(bb[2])
	var north := float(bb[3])
	# 采样并记录高程范围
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
	# 建网格
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	var cell_x := current_span_km * 1000.0 / float(GRID_X - 1)
	var cell_y := current_span_km * float(GRID_Y) / float(GRID_X) * 1000.0 / float(GRID_Y - 1)
	var ldir := Vector3(0.45, 0.78, 0.44).normalized()
	for j in range(GRID_Y):
		for i in range(GRID_X):
			var h := heights[j * GRID_X + i]
			var x := (float(i) / float(GRID_X - 1) - 0.5) * table_size.x
			var z := (float(j) / float(GRID_Y - 1) - 0.5) * table_size.y
			var y := (h - hmin) / relief * RELIEF_M
			verts.append(Vector3(x, y, z))
			# 烘焙山体阴影（不依赖室内灯光，桌面/XR 一致）
			var iL := maxi(i - 1, 0)
			var iR := mini(i + 1, GRID_X - 1)
			var jU := maxi(j - 1, 0)
			var jD := mini(j + 1, GRID_Y - 1)
			var dzdx := (heights[j * GRID_X + iR] - heights[j * GRID_X + iL]) / (float(iR - iL) * cell_x)
			var dzdy := (heights[jD * GRID_X + i] - heights[jU * GRID_X + i]) / (float(jD - jU) * cell_y)
			var nrm := Vector3(-dzdx, 1.0, -dzdy).normalized()
			var lam := clampf(nrm.dot(ldir), 0.0, 1.0)
			var shade := 0.48 + 0.70 * lam
			var tq := floorf((h - hmin) / relief * 12.0) / 12.0   # 量化成 12 级 = 类等高带
			var cc := _color_rel(tq) * shade
			cc.a = 1.0
			cols.append(cc)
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
	mat.roughness = 0.95
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.emission_enabled = false
	mesh_inst.material_override = mat
	mesh_root.add_child(mesh_inst)
	print("[SANDBOX] verts=", verts.size(), " h=", int(hmin), "-", int(hmax), " aabb=", mesh.get_aabb())
	# 边界框（桌面范围提示）
	var base_plate := _box_mesh(Vector3(table_size.x + 0.02, 0.012, table_size.y + 0.02),
		Color(0.16, 0.13, 0.10), false)
	base_plate.position = Vector3(0, -0.010, 0)
	mesh_root.add_child(base_plate)
	# 标记与兵线
	_place_markers(bb, hmin, relief)
	_place_actions(bb, hmin, relief)
	# 说明文字
	var tag := "局部 z12" if source_tag == "local" else "全域 z10"
	caption.text = "%s ｜ %.0f×%.0f km ｜ %s\n高程 %d–%d m（×竖直放大）｜ 示意地形，非官方审图" % [
		"全局战局" if current_lid == "" else _title_of(current_lid),
		current_span_km, current_span_km * float(GRID_Y) / float(GRID_X), tag,
		int(hmin), int(hmax)]
	if animate:
		mesh_root.scale = Vector3(1, 0.12, 1)
		var tw := create_tween()
		tw.tween_property(mesh_root, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _tri(st: SurfaceTool, verts: Array[Vector3], cols: Array[Color], a: int, b: int, c: int) -> void:
	st.set_color(cols[a]); st.add_vertex(verts[a])
	st.set_color(cols[b]); st.add_vertex(verts[b])
	st.set_color(cols[c]); st.add_vertex(verts[c])

func _color_rel(t: float) -> Color:
	# 相对高程分带（按当前视野 min/max 拉伸），比绝对高程更容易读出地形起伏
	if t < 0.12:
		return Color(0.24, 0.44, 0.24)
	if t < 0.35:
		return Color(0.38, 0.54, 0.27)
	if t < 0.55:
		return Color(0.57, 0.62, 0.32)
	if t < 0.72:
		return Color(0.74, 0.68, 0.42)
	if t < 0.86:
		return Color(0.87, 0.81, 0.62)
	return Color(0.97, 0.95, 0.90)

func _pos_for(lon: float, lat: float, bb: Array, hmin: float, relief: float) -> Vector3:
	var u := (lon - float(bb[0])) / (float(bb[2]) - float(bb[0]))
	var v := (lat - float(bb[1])) / (float(bb[3]) - float(bb[1]))
	var h := _elev(lon, lat)
	return Vector3((u - 0.5) * table_size.x, (h - hmin) / relief * RELIEF_M, (0.5 - v) * table_size.y)

func _place_markers(bb: Array, hmin: float, relief: float) -> void:
	for l in locations:
		var loc := l as Dictionary
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		if lon < float(bb[0]) or lon > float(bb[2]) or lat < float(bb[1]) or lat > float(bb[3]):
			continue
		var lid := str(loc.get("location_id", ""))
		var p := _pos_for(lon, lat, bb, hmin, relief)
		var node := Node3D.new()
		node.name = "Loc_" + lid
		node.position = p + Vector3(0, 0.004, 0)
		var pin := _sph(0.0075, Color(0.92, 0.74, 0.32))
		node.add_child(pin)
		var key_labels := ["gouba", "dagu_xinchang", "lubanchang", "maotai"]
		var lb := Label3D.new()
		lb.text = str(loc.get("historical_name", lid))
		lb.visible = lid in key_labels
		lb.font_size = 36
		lb.pixel_size = 0.0009
		lb.outline_size = 6
		lb.outline_modulate = Color(0.04, 0.04, 0.03, 0.9)
		lb.position = Vector3(0, 0.022, 0)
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
		if lon < float(bb[0]) or lon > float(bb[2]) or lat < float(bb[1]) or lat > float(bb[3]):
			continue
		var p := _pos_for(lon, lat, bb, hmin, relief)
		var side := str(act.get("side", "red"))
		var c := Color(0.80, 0.28, 0.20) if side == "red" else Color(0.36, 0.55, 0.72)
		var node := Node3D.new()
		node.position = p + Vector3(0, 0.012, 0)
		var m := _cyl(0.006, 0.016, c)
		node.add_child(m)
		action_nodes[str(act.get("id", ""))] = node
		marker_root.add_child(node)
	# 示意路线（虚线 ribbon，端点均需在当前视野内）
	for r in routes:
		var rt := r as Dictionary
		var pts: Array = rt.get("points", [])
		if pts.size() < 2:
			continue
		var inside := 0
		for p2 in pts:
			var lon := float((p2 as Array)[0])
			var lat := float((p2 as Array)[1])
			if lon >= float(bb[0]) and lon <= float(bb[2]) and lat >= float(bb[1]) and lat <= float(bb[3]):
				inside += 1
		if inside < 2:
			continue
		var node2 := Node3D.new()
		var col := Color(0.82, 0.42, 0.26, 0.9)
		for i in range(pts.size() - 1):
			var a2 := pts[i] as Array
			var b2 := pts[i + 1] as Array
			var a_lon := float(a2[0])
			var a_lat := float(a2[1])
			var b_lon := float(b2[0])
			var b_lat := float(b2[1])
			var a_in := a_lon >= float(bb[0]) and a_lon <= float(bb[2]) and a_lat >= float(bb[1]) and a_lat <= float(bb[3])
			var b_in := b_lon >= float(bb[0]) and b_lon <= float(bb[2]) and b_lat >= float(bb[1]) and b_lat <= float(bb[3])
			if not (a_in and b_in):
				continue
			var pa := _pos_for(a_lon, a_lat, bb, hmin, relief) + Vector3(0, 0.006, 0)
			var pb := _pos_for(b_lon, b_lat, bb, hmin, relief) + Vector3(0, 0.006, 0)
			var seg := _dashed_segment(pa, pb, 8, col)
			node2.add_child(seg)
		line_root.add_child(node2)
		route_nodes[str(rt.get("id", ""))] = node2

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
		var seg := _cyl(0.0022, pa.distance_to(pb), c)
		seg.position = mid
		if dir.length() > 0.0001:
			var up := Vector3.UP
			var axis := up.cross(dir.normalized())
			if axis.length() > 0.0001:
				seg.quaternion = Quaternion(axis.normalized(), up.angle_to(dir.normalized()))
		holder.add_child(seg)
	return holder

## 学生推演线：两点，青色虚线 + “非史实”标签；与史料示意线（橙）视觉区分
func add_plan_point(world_pos: Vector3) -> bool:
	var local := to_local(world_pos)
	local.y = maxf(local.y, 0.004)
	_plan_pts.append(local)
	if _plan_pts.size() < 2:
		return false
	var a: Vector3 = _plan_pts[_plan_pts.size() - 2]
	var b: Vector3 = _plan_pts[_plan_pts.size() - 1]
	var seg := _dashed_segment(a + Vector3(0, 0.008, 0), b + Vector3(0, 0.008, 0), 10,
		Color(0.35, 0.85, 0.95, 0.95))
	plan_root.add_child(seg)
	var lb := Label3D.new()
	lb.text = "学生推演（非史实）"
	lb.font_size = 30
	lb.pixel_size = 0.0007
	lb.modulate = Color(0.55, 0.90, 1.0)
	lb.outline_size = 6
	lb.outline_modulate = Color(0.02, 0.05, 0.06, 0.9)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.position = (a + b) * 0.5 + Vector3(0, 0.03, 0)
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
	# 选取距点击点最近的标记（沙盘尺度 1.4m，容差 0.03m）
	var best := ""
	var best_d := 0.032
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
	mat.emission_energy_multiplier = 0.6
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
	mat.emission_energy_multiplier = 0.5
	mi.material_override = mat
	return mi

func _box_mesh(size: Vector3, c: Color, wire: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 1.0
	if wire:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = 0.0
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi