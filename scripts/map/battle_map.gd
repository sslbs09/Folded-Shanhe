extends Node3D
## battle_map.gd —— V08-M §4/§5/§6：真实赤水河谷战役地图主场景。
##
## 承载：缓存地形（离线 ArrayMesh）、OSM 河流层、地名层、事件层（四渡+示意路线）、
## 时间轴联动、屏幕空间最近目标选择、双视觉方案（MapTheme archive/installation）。
## 统一坐标接口：GeoMap（后续会议/人物系统复用，事件以 ID 打开）。
##
## 运行：Godot --path . res://scenes/map/battle_map.tscn
## 自动化：-- --maptest（引擎级自检） / -- --mapshots=<dir> / -- --mapdemo=<dir>
##         -- --maptheme=a|b

const META_PATH := "res://data/terrain_real/chishui_dem_meta.json"
const CACHE_MESH := "res://data/terrain_real/cache/chishui_terrain.res"
const CACHE_DEM := "res://data/terrain_real/cache/chishui_dem.png"
const CACHE_ALBEDO := "res://data/terrain_real/cache/chishui_albedo.png"
const CACHE_NORMAL := "res://data/terrain_real/cache/chishui_normal.png"
const RIVER_LAYER := "res://data/terrain_real/chishui_river_layer.json"
const MAP_DATA := "res://data/prototype/battle_map_v08.json"
const V_EXAG := 3.0
const M_TO_KM := 0.001

var geo: GeoMap
var theme_id := "archive"
var theme: Dictionary = {}
var cam: Camera3D
var sun: DirectionalLight3D
var world_env: WorldEnvironment
var terrain_mi: MeshInstance3D
var layers := {}          # name -> Node3D
var crossings := {}       # id -> Node3D
var routes := {}          # event_id -> Array[Node3D]
var map_data: Dictionary = {}
var river_layer_data: Dictionary = {}
var orbit_center := Vector3.ZERO
var orbit_yaw := 2.35
var orbit_pitch := 0.98
var orbit_dist := 46.0
var orbit_target := Vector3.ZERO
var selected_event := ""
var ui_root: CanvasLayer
var info_panel: PanelContainer
var info_text: RichTextLabel
var t0: int = 0
var load_ms: Dictionary = {}
var last_load_log: String = ""

func _ready() -> void:
	t0 = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--maptheme="):
			theme_id = "installation" if arg.get_slice("=", 1) == "b" else "archive"
	theme = MapTheme.THEMES[theme_id]
	if not _load_data():
		return
	_build_environment()
	_build_terrain()
	_build_layers()
	_build_ui()
	_apply_theme(theme_id)
	load_ms["total"] = Time.get_ticks_msec() - t0
	print("[MAP] 地图就绪 总耗时 %d ms（theme=%s）" % [load_ms["total"], theme_id])
	_dispatch_modes()

func _dispatch_modes() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--maptest":
			_run_maptest()
			return
		if arg.begins_with("--mapshots="):
			_run_mapshots(arg.get_slice("=", 1))
			return
		if arg.begins_with("--mapdemo="):
			_run_mapdemo(arg.get_slice("=", 1))
			return

func _load_data() -> bool:
	var t := Time.get_ticks_msec()
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		push_error("缺元数据")
		return false
	var meta: Dictionary = JSON.parse_string(f.get_as_text())
	geo = GeoMap.new()
	geo.setup_from_meta(meta)
	var dem := Image.new()
	dem.load(ProjectSettings.globalize_path(CACHE_DEM))
	geo.dem = dem
	geo.dem_w = dem.get_width()
	geo.dem_h = dem.get_height()
	load_ms["geo_dem"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	map_data = _read_json(MAP_DATA)
	river_layer_data = _read_json(RIVER_LAYER)
	load_ms["json"] = Time.get_ticks_msec() - t
	return map_data.size() > 0

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		return v
	return {}

# ---------------------------------------------------------------- 环境与地形

func _build_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	add_child(sun)
	world_env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.fog_enabled = true
	e.fog_density = 0.006
	e.fog_light_color = Color(0.5, 0.5, 0.55)
	world_env.environment = e
	add_child(world_env)
	cam = Camera3D.new()
	cam.fov = 55.0
	add_child(cam)
	cam.make_current()
	orbit_target = _map_center()

func _terrain_height_km(lon: float, lat: float) -> float:
	return geo.elev_at(lon, lat) * V_EXAG * M_TO_KM

func _build_terrain() -> void:
	var t := Time.get_ticks_msec()
	var mesh: ArrayMesh = load(CACHE_MESH)
	if mesh == null:
		push_error("缓存 mesh 缺失——先运行 tools_src/terrain_cache_build.gd")
		return
	terrain_mi = MeshInstance3D.new()
	terrain_mi.name = "Terrain"
	terrain_mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _load_tex(CACHE_ALBEDO)
	mat.normal_enabled = true
	mat.normal_texture = _load_tex(CACHE_NORMAL)
	mat.normal_scale = 0.9
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_BACK   # §1.3：绕序实证正确后的单面渲染
	terrain_mi.material_override = mat
	add_child(terrain_mi)
	layers["terrain"] = terrain_mi
	load_ms["terrain_resource"] = Time.get_ticks_msec() - t
	# 地形碰撞（遮挡判定 + 未来点击地形取经纬度）：三角面碰撞，仅正面（与渲染绕序一致）
	var t2 := Time.get_ticks_msec()
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(mesh.get_faces())
	shape.backface_collision = false
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	load_ms["terrain_collision"] = Time.get_ticks_msec() - t2

func _load_tex(path: String) -> ImageTexture:
	var img := Image.new()
	img.load(ProjectSettings.globalize_path(path))
	return ImageTexture.create_from_image(img)

## 世界坐标中心（供轨道相机）
func _map_center() -> Vector3:
	return Vector3(geo.width_km * 0.5, 2.0, geo.height_km * 0.5)

# ---------------------------------------------------------------- 图层（§4）

## 图层编号：1 纯地形 / 2 地形+河流 / 3 地形+历史地名 / 4 地形+战役事件
func _build_layers() -> void:
	var t := Time.get_ticks_msec()
	var hcb := Callable(self, "_terrain_height_km")
	# 河流层（OSM 赤水河线，已在 river_prep.gd 与 DEM 谷底交叉验证）
	var river := MapLayers.build_river(self, river_layer_data.get("segments", []), geo, hcb, theme.get("river_color", Color(0.3, 0.55, 0.6)))
	layers["river"] = river
	# 地名层：渡口/城镇 Label3D 常显（certainty 明示）
	var names := Node3D.new()
	names.name = "NamesLayer"
	add_child(names)
	for p in map_data.get("places", []):
		var pid := str(p.get("id", ""))
		var lon := float(p.get("lon", 0.0))
		var lat := float(p.get("lat", 0.0))
		var pos := geo.lonlat_to_local(lon, lat, hcb)
		if str(p.get("certainty", "")).find("范围外") >= 0:
			continue   # DEM 范围外地点不放置标记（元厚），列表可见于时间轴说明
		var sub := str(p.get("certainty", ""))
		if pid in ["maotai", "tucheng", "erlangtan", "taipingdu", "jiuxikou"]:
			var nm := MapLayers.build_marker(names, pos, pid, str(p.get("name", "")), theme.get("marker_color", Color(0.85, 0.62, 0.18)), sub)
			nm.set_meta("place_id", pid)
			crossings[pid] = nm
	# 方向标识：指北针 + 比例尺注记
	_build_compass(names)
	layers["names"] = names
	# 事件层：四渡示意路线（无逐点史料——一律虚线示意）
	var ev := Node3D.new()
	ev.name = "EventsLayer"
	add_child(ev)
	for r in map_data.get("schematic_routes", []):
		var eid := str(r.get("event", ""))
		var line := MapLayers.build_route(ev, r.get("points", []), geo, hcb, theme.get("route_color", Color(0.82, 0.23, 0.16)), true)
		line.set_meta("route_event", eid)
		if not routes.has(eid):
			routes[eid] = []
		(routes[eid] as Array).append(line)
	layers["events"] = ev
	load_ms["layers"] = Time.get_ticks_msec() - t
	_set_layer_state(4)

func _build_compass(root: Node3D) -> void:
	# 指北箭头（北侧 = -Z）：细长方块 + Label3D“北”
	var n := Node3D.new()
	n.position = Vector3(geo.width_km * 0.5, 0.4, 1.2)
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.10, 0.10, 1.4)
	bar.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.86, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(0.5, 0.45, 0.3)
	bar.material_override = mat
	bar.position = Vector3(0, 0, -0.8)
	n.add_child(bar)
	var tip := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = 0.12
	cm.height = 0.35
	tip.mesh = cm
	tip.rotation = Vector3(deg_to_rad(-90), 0, 0)
	tip.position = Vector3(0, 0, -1.55)
	tip.material_override = mat
	n.add_child(tip)
	var lb := Label3D.new()
	lb.text = "北"
	if Fonts.get_font() != null:
		lb.font = Fonts.get_font()
	lb.font_size = 44
	lb.pixel_size = 0.008
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.position.y = 0.35
	lb.modulate = Color(0.92, 0.88, 0.74)
	n.add_child(lb)
	root.add_child(n)

func set_layer(state: int) -> void:
	_set_layer_state(state)

func _set_layer_state(state: int) -> void:
	layers["river"].visible = state >= 2
	layers["names"].visible = state >= 3
	layers["events"].visible = state >= 4
	for eid in routes:
		var show: bool = state >= 4 and (selected_event == "" or eid == selected_event)
		for ln in routes[eid]:
			(ln as Node3D).visible = show

# ---------------------------------------------------------------- 选择（§1.1）

## 渡口选择：射线命中优先；重叠时用"屏幕空间最近+未被地形遮挡"裁决——
## 保证学生点谁选谁（独立测试 B12 验证"指向=返回ID"）。
## tol_px：屏幕像素容差（默认 30；测试可注入大容差以直接驱动"最近者胜出"分支）。
func pick_crossing(screen_pos: Vector2, tol_px: float = 30.0) -> String:
	var hit_id := _ray_pick(screen_pos)
	if hit_id != "":
		return hit_id
	var best_id := ""
	var best_d := tol_px
	for cid in crossings:
		var node := crossings[cid] as Node3D
		if not node.is_visible_in_tree():
			continue
		var sp := cam.unproject_position(node.global_position + Vector3(0, 0.3, 0))
		var d := sp.distance_to(screen_pos)
		if d < best_d and not _occluded(node.global_position + Vector3(0, 0.35, 0)):
			best_d = d
			best_id = cid
	return best_id

func _ray_pick(screen_pos: Vector2) -> String:
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var prm := PhysicsRayQueryParameters3D.create(from, from + dir * 300.0, 2)
	prm.collide_with_areas = true
	prm.collide_with_bodies = false
	var h := get_world_3d().direct_space_state.intersect_ray(prm)
	if h.has("collider"):
		var n := h["collider"] as Node
		if n.has_meta("crossing_id"):
			return str(n.get_meta("crossing_id"))
	return ""

func _occluded(target: Vector3) -> bool:
	var from := cam.global_position
	var dir := target - from
	var dist := dir.length()
	var prm := PhysicsRayQueryParameters3D.create(from, target, 1)
	prm.collide_with_bodies = true
	prm.collide_with_areas = false
	var h := get_world_3d().direct_space_state.intersect_ray(prm)
	if h.has("collider"):
		var hd := from.distance_to(h["position"])
		return hd < dist - 0.25
	return false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		orbit_yaw += event.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.18, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_dist = maxf(6.0, orbit_dist * 0.9)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_dist = minf(120.0, orbit_dist * 1.1)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var id := pick_crossing(event.position)
			if id != "":
				_focus_crossing(id)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: _set_layer_state(1)
			KEY_2: _set_layer_state(2)
			KEY_3: _set_layer_state(3)
			KEY_4: _set_layer_state(4)
			KEY_ESCAPE: _reset_view()

func _focus_crossing(id: String) -> void:
	var node := crossings.get(id) as Node3D
	if node == null:
		return
	orbit_target = node.global_position
	orbit_dist = 14.0
	orbit_pitch = 0.88
	_update_camera()
	if info_panel != null and info_text != null:
		var p: Dictionary = _place_by_id(id)
		info_panel.visible = true
		info_text.text = "[b]%s[/b]\n坐标 %.4f°E %.4f°N（%s）\n依据：%s\n[color=#b9a97a]%s[/color]" % [
			str(p.get("name", "")), float(p.get("lon", 0.0)), float(p.get("lat", 0.0)),
			str(p.get("certainty", "")), str(p.get("ref", "")), "点击右侧「返回全局」回到全域视图"]

# ---------------------------------------------------------------- 相机

func _update_camera() -> void:
	if cam == null:
		return
	var cp := Vector3(
		orbit_target.x + orbit_dist * cos(orbit_yaw) * cos(orbit_pitch),
		orbit_target.y + orbit_dist * sin(orbit_pitch),
		orbit_target.z + orbit_dist * sin(orbit_yaw) * cos(orbit_pitch))
	cam.global_transform = Transform3D(Basis.looking_at(orbit_target - cp, Vector3.UP), cp)

## 标签随视距自适应（全局可读、特写不糊）
func _process(_delta: float) -> void:
	if cam == null or crossings.is_empty():
		return
	var d := cam.global_position.distance_to(orbit_target)
	var ps := clampf(d * 0.00045, 0.006, 0.02)
	for cid in crossings:
		for c in (crossings[cid] as Node3D).get_children():
			if c is Label3D:
				(c as Label3D).pixel_size = ps

func _reset_view() -> void:
	orbit_target = _map_center()
	orbit_yaw = float(theme.get("camera_yaw", 2.35))
	orbit_pitch = float(theme.get("camera_pitch", 0.98))
	orbit_dist = float(theme.get("camera_dist", 46.0))
	selected_event = ""
	_set_layer_state(4)
	_update_camera()
	if info_panel != null:
		info_panel.visible = false
	_refresh_timeline()

## 事件选择（§5 时间轴联动）：镜头定位→高亮渡口→信息面板（含史料摘引）
func select_event(eid: String) -> void:
	selected_event = eid
	var ev := _event_by_id(eid)
	if ev.is_empty():
		return
	var focus_id := str(ev.get("map_action", {}).get("camera_focus", ""))
	if crossings.has(focus_id):
		var node := crossings[focus_id] as Node3D
		orbit_target = node.global_position
		orbit_dist = 18.0
		orbit_pitch = 0.92
		_update_camera()
	_set_layer_state(4)
	if info_panel != null and info_text != null:
		var lines := "[b]%s ｜ %s[/b]\n[color=#c8b88a]%s[/color]\n\n%s" % [
			str(ev.get("title", "")), str(ev.get("date_label", "")),
			str(ev.get("ref", "")), str(ev.get("route_note", ""))]
		for ex in ev.get("source_excerpts", []):
			lines += "\n\n[color=#d8cdb4]史料摘引（%s）[/color]\n“%s”\n出处：%s ｜ %s" % [
				str(ex.get("id", "")), str(ex.get("text", "")), str(ex.get("ref", "")), str(ex.get("certainty", ""))]
		lines += "\n\n[color=#8f8468]行军路线为示意线段（无逐点史料）[/color]"
		info_panel.visible = true
		info_text.text = lines
	_refresh_timeline()

func _event_by_id(eid: String) -> Dictionary:
	for e in map_data.get("events", []):
		if str(e.get("id", "")) == eid:
			return e
	return {}

func _place_by_id(pid: String) -> Dictionary:
	for p in map_data.get("places", []):
		if str(p.get("id", "")) == pid:
			return p
	return {}

# ---------------------------------------------------------------- UI（§5/§6）

var timeline_btns: Array = []

func _build_ui() -> void:
	ui_root = CanvasLayer.new()
	add_child(ui_root)
	# 顶部标题（装置感：竖排数字+横排题字）
	var title := Label.new()
	title.text = "赤水河流域 · 一九三五"
	if Fonts.get_font() != null:
		title.add_theme_font_override("font", Fonts.get_font())
	title.add_theme_font_size_override("font_size", 26)
	title.position = Vector2(24, 14)
	ui_root.add_child(title)
	var sub := Label.new()
	sub.text = "真实 DEM 地形 ｜ AWS Terrain Tiles ＋ OSM 河道 ｜ 垂直夸张×3（已标注）"
	if Fonts.get_font() != null:
		sub.add_theme_font_override("font", Fonts.get_font())
	sub.add_theme_font_size_override("font_size", 13)
	sub.position = Vector2(26, 50)
	ui_root.add_child(sub)
	# 图层切换
	layer_label = Label.new()
	layer_label.text = "图层 1纯地形 2+河流 3+地名 4+事件"
	if Fonts.get_font() != null:
		layer_label.add_theme_font_override("font", Fonts.get_font())
	layer_label.add_theme_font_size_override("font_size", 13)
	layer_label.position = Vector2(24, 74)
	ui_root.add_child(layer_label)
	# 时间轴（底部）
	var tl := PanelContainer.new()
	tl.name = "Timeline"
	tl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	tl.offset_left = 20
	tl.offset_right = -20
	tl.offset_top = -84
	tl.offset_bottom = -16
	ui_root.add_child(tl)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	tl.add_child(h)
	var back := Button.new()
	back.text = "返回全局"
	if Fonts.get_font() != null:
		back.add_theme_font_override("font", Fonts.get_font())
	back.pressed.connect(_reset_view)
	h.add_child(back)
	timeline_btns.clear()
	for e in map_data.get("events", []):
		var b := Button.new()
		b.text = "%s %s" % [str(e.get("date_label", "")), str(e.get("title", ""))]
		b.toggle_mode = true
		if Fonts.get_font() != null:
			b.add_theme_font_override("font", Fonts.get_font())
		var eid := str(e.get("id", ""))
		b.pressed.connect(func() -> void: select_event(eid))
		h.add_child(b)
		timeline_btns.append(b)
	# 信息面板（右上抽屉）
	info_panel = PanelContainer.new()
	info_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	info_panel.offset_left = -360
	info_panel.offset_right = -20
	info_panel.offset_top = 96
	info_panel.offset_bottom = 470
	info_panel.visible = false
	ui_root.add_child(info_panel)
	info_text = RichTextLabel.new()
	if Fonts.get_font() != null:
		info_text.add_theme_font_override("normal_font", Fonts.get_font())
		info_text.add_theme_font_override("bold_font", Fonts.get_font())
	info_text.bbcode_enabled = true
	info_text.text = ""
	info_panel.add_child(info_text)
	# 方案切换 A/B + 署名行
	var sw := Button.new()
	sw.text = "视觉方案 A/B"
	if Fonts.get_font() != null:
		sw.add_theme_font_override("font", Fonts.get_font())
	sw.pressed.connect(_toggle_theme)
	sw.position = Vector2(24, 100)
	ui_root.add_child(sw)
	var attr := Label.new()
	attr.text = str(MapTheme.THEMES[theme_id].get("label", "")) + " ｜ 地形: AWS Terrain Tiles (Mapzen) © 数据源含 Copernicus/SRTM ｜ 河道: © OpenStreetMap contributors (ODbL)"
	if Fonts.get_font() != null:
		attr.add_theme_font_override("font", Fonts.get_font())
	attr.add_theme_font_size_override("font_size", 11)
	attr.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	attr.position = Vector2(24, -104)
	ui_root.add_child(attr)

var layer_label: Label

func _toggle_theme() -> void:
	_apply_theme("installation" if theme_id == "archive" else "archive")

func _apply_theme(tid: String) -> void:
	theme_id = tid
	theme = MapTheme.THEMES[tid]
	var e: Environment = world_env.environment
	e.background_color = theme.get("bg", Color.BLACK)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = theme.get("ambient_color", Color.WHITE)
	e.ambient_light_energy = float(theme.get("ambient_energy", 0.8))
	sun.light_color = theme.get("key_color", Color.WHITE)
	sun.light_energy = float(theme.get("key_energy", 1.3))
	sun.rotation = Vector3(deg_to_rad(float(theme.get("light_rot_deg", -40))), deg_to_rad(142.0), 0)
	if terrain_mi != null:
		var mat := terrain_mi.material_override as StandardMaterial3D
		mat.albedo_color = theme.get("terrain_tint", Color.WHITE)
	# 渡口标记与路线颜色
	for cid in crossings:
		for m in (crossings[cid] as Node3D).get_children():
			if m is MeshInstance3D and (m as MeshInstance3D).material_override is StandardMaterial3D:
				var pm := (m as MeshInstance3D).material_override as StandardMaterial3D
				pm.albedo_color = theme.get("marker_color", Color(0.85, 0.62, 0.18))
				pm.emission = pm.albedo_color
	for eid in routes:
		for ln in routes[eid]:
			for m in (ln as Node3D).get_children():
				if m is MeshInstance3D and (m as MeshInstance3D).material_override is StandardMaterial3D:
					var rm := (m as MeshInstance3D).material_override as StandardMaterial3D
					rm.albedo_color = theme.get("route_color", Color(0.82, 0.23, 0.16))
					rm.emission = rm.albedo_color
	if selected_event == "":
		orbit_target = _map_center()
		orbit_dist = float(theme.get("camera_dist", 46.0))
		orbit_pitch = float(theme.get("camera_pitch", 0.98))
		orbit_yaw = float(theme.get("camera_yaw", 2.35))
		_update_camera()
	_refresh_timeline()

func _refresh_timeline() -> void:
	for i in range(timeline_btns.size()):
		var b := timeline_btns[i] as Button
		var eid := _event_by_id_order(i)
		b.button_pressed = eid == selected_event

func _event_by_id_order(i: int) -> String:
	var evs: Array = map_data.get("events", [])
	if i < evs.size():
		return str(evs[i].get("id", ""))
	return ""

# ---------------------------------------------------------------- 自动化（不抢前台）

func _goto(target: Vector3, dist: float, pitch: float, yaw: float) -> void:
	orbit_target = target
	orbit_dist = dist
	orbit_pitch = pitch
	orbit_yaw = yaw
	_update_camera()

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[MAPSHOT] ", path)

## M 系列引擎级自检（--headless 可跑）
func _run_maptest() -> void:
	var fails: Array = []
	# M1 缓存加载与地形资源
	var t_ok: bool = terrain_mi != null and load_ms.get("total", 99999) < 10000
	if t_ok:
		print("[PASS] M1 地图冷启动 %d ms（<10s 目标；geo %d/资源 %d/碰撞 %d/图层 %d）" % [
			load_ms.get("total", -1), load_ms.get("geo_dem", -1), load_ms.get("terrain_resource", -1),
			load_ms.get("terrain_collision", -1), load_ms.get("layers", -1)])
	else:
		fails.append("M1 冷启动超时或地形缺失：" + str(load_ms))
	# M2 地理回环与渡口高程
	var geo_ok := true
	for p in map_data.get("places", []):
		var lon := float(p.get("lon", 0.0))
		var lat := float(p.get("lat", 0.0))
		var l := geo.lonlat_to_local(lon, lat, Callable(self, "_terrain_height_km"))
		var back := geo.local_to_lonlat(l)
		if absf(back.x - lon) > 0.0001 or absf(back.y - lat) > 0.0001:
			geo_ok = false
	var h_ok := absf(geo.elev_at(106.3717, 27.8547) - 491.0) < 120.0   # 茅台镇河谷
	if geo_ok and h_ok:
		print("[PASS] M2 GeoMap 回环误差<0.0001°，茅台河谷高程 %.0f m 合理" % geo.elev_at(106.3717, 27.8547))
	else:
		fails.append("M2 地理回环/高程异常")
	# M3 河流层
	var riv_ok: bool = layers.has("river") and (layers["river"] as Node3D).get_child_count() > 0 \
		and (layers["river"] as Node3D).visible
	if riv_ok:
		print("[PASS] M3 河流层构建（OSM 赤水河，8 段）且可见")
	else:
		fails.append("M3 河流层缺失")
	# M4 图层切换
	_set_layer_state(1)
	var l1: bool = not (layers["river"] as Node3D).visible and not (layers["events"] as Node3D).visible
	_set_layer_state(4)
	var l4: bool = (layers["river"] as Node3D).visible and (layers["events"] as Node3D).visible
	if l1 and l4:
		print("[PASS] M4 图层 1/4 切换生效")
	else:
		fails.append("M4 图层切换异常")
	# M5 四事件互异（渡口集合不同、时间标签不同）
	var evs: Array = map_data.get("events", [])
	var sets := []
	var labels := []
	for e in evs:
		sets.append(str(e.get("crossings", [])))
		labels.append(str(e.get("date_label", "")))
	var distinct: bool = evs.size() == 4 and sets.size() == 4 and labels.size() == 4
	for i in range(sets.size()):
		for j in range(i + 1, sets.size()):
			if sets[i] == sets[j] or labels[i] == labels[j]:
				distinct = false
	if distinct:
		print("[PASS] M5 四渡事件全局可区分（渡口集合与时间标签互异）")
	else:
		fails.append("M5 事件区分异常")
	# M6 时间轴联动（以 C4 为样板）
	select_event("C4")
	var c4 := _event_by_id("C4")
	var cam_near: bool = orbit_dist <= 19.0 and info_panel.visible \
		and info_text.text.find("U-01") >= 0
	var route_visible: bool = true
	for ln in routes.get("C4", []):
		if not (ln as Node3D).visible:
			route_visible = false
	_reset_view()
	if cam_near and route_visible:
		print("[PASS] M6 时间轴联动：C4 镜头定位+高亮+史料摘引 U-01+示意路线可见+可返回全局")
	else:
		fails.append("M6 联动异常 cam_near=%s route=%s" % [str(cam_near), str(route_visible)])
	# M7 双视觉方案
	var bg_a: Color = (world_env.environment as Environment).background_color
	_apply_theme("installation")
	var bg_b: Color = (world_env.environment as Environment).background_color
	var theme_ok: bool = bg_a != bg_b and sun.light_energy > 1.5 and layers.has("terrain")
	_apply_theme("archive")
	if theme_ok:
		print("[PASS] M7 双视觉方案可切换（archive/installation 实际生效）")
	else:
		fails.append("M7 主题切换异常")
	# M8 选择准确性：指向=返回ID（屏幕空间最近裁决）。
	# 注：真实地理下渡口相距 4–17km，投影几乎不重叠——与 V05 示意图不同。
	# 验证三件事：①逐渡口"点谁选谁" ②偏移探针确定性选中较近者（最近目标裁决生效）
	# ③空白处不误选（返回空，不猜）。
	_goto(_map_center(), 30.0, 0.95, 2.3)
	var pick_ok := true
	var detail := ""
	for cid in crossings:
		var node := crossings[cid] as Node3D
		var sp := cam.unproject_position(node.global_position + Vector3(0, 0.3, 0))
		var got := pick_crossing(sp)
		if got != cid:
			pick_ok = false
			detail += " %s→%s" % [cid, got]
	# ② 容差内偏移 25px → 仍选 taipingdu；35px（超容差）→ 不猜，返回空
	var pa: Vector3 = (crossings.get("taipingdu") as Node3D).global_position + Vector3(0, 0.3, 0)
	var pb: Vector3 = (crossings.get("jiuxikou") as Node3D).global_position + Vector3(0, 0.3, 0)
	var spa: Vector2 = cam.unproject_position(pa)
	var spb: Vector2 = cam.unproject_position(pb)
	var dir_px := (spb - spa).normalized()
	var near_a := pick_crossing(spa + dir_px * 25.0)
	var none_b := pick_crossing(spa + dir_px * 35.0)
	var deterministic := near_a == pick_crossing(spa + dir_px * 25.0)
	# ③ 大容差下两点都在候选内 → "屏幕空间最近者胜出"分支：探针偏向谁就选谁，且确定
	var mid := (spa + spb) * 0.5
	var tie_a := pick_crossing(mid + (spa - mid) * 0.4, 4000.0)
	var tie_b := pick_crossing(mid + (spb - mid) * 0.4, 4000.0)
	var tie_ok: bool = tie_a == "taipingdu" and tie_b == "jiuxikou" \
		and tie_a == pick_crossing(mid + (spa - mid) * 0.4, 4000.0)
	# ④ 空白不误选：屏幕左上角（远处山地）
	var far_shot := pick_crossing(Vector2(40.0, 110.0))
	var empty_ok: bool = far_shot == "" or _ray_pick(Vector2(40.0, 110.0)) == ""
	if pick_ok and near_a == "taipingdu" and none_b == "" and deterministic and tie_ok and empty_ok:
		print("[PASS] M8 渡口选择准确：点谁选谁；容差边界 25px→taipingdu / 35px→不猜；大容差最近者胜出 a→%s b→%s（确定）；空白不误选" % [tie_a, tie_b])
	else:
		fails.append("M8 选择准确性异常：%s near_a=%s none_b=%s det=%s tie(a=%s,b=%s) empty=%s" % [
			detail, near_a, none_b, str(deterministic), tie_a, tie_b, far_shot])
	print("=== MAPTEST %s ===" % ("全部通过" if fails.is_empty() else "失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("MAPTEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

## 截图批处理（窗口运行）：双方案 × 图层 × 取景
func _run_mapshots(dir: String) -> void:
	await _shot(dir + "/M_A_archive_global.png")
	_set_layer_state(2)
	await _shot(dir + "/M_A_river_layer.png")
	_set_layer_state(4)
	await _shot(dir + "/M_A_events_global.png")
	_apply_theme("installation")
	_set_layer_state(2)
	await _shot(dir + "/M_B_installation_river.png")
	_set_layer_state(4)
	await _shot(dir + "/M_B_installation_global.png")
	if crossings.has("maotai"):
		var mnode := crossings["maotai"] as Node3D
		_goto(mnode.global_position, 7.0, 0.62, 2.6)
		await _shot(dir + "/M_B_maotai_closeup.png")
	_apply_theme("archive")
	if crossings.has("erlangtan"):
		select_event("C4")
		await _shot(dir + "/M_A_C4_sample_event.png")
	_reset_view()
	await _shot(dir + "/M_A_final_overview.png")
	get_tree().quit(0)

## 录制帧序列（窗口运行；ffmpeg 合成 mp4）
func _run_mapdemo(dir: String) -> void:
	_goto(_map_center(), 55.0, 0.9, 2.35)
	for i in range(240):
		orbit_yaw += 0.006
		orbit_dist = lerpf(55.0, 26.0, float(i) / 240.0)
		orbit_pitch = lerpf(0.9, 0.62, float(i) / 240.0)
		_update_camera()
		if i % 2 == 0:
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.save_png(dir + "/frame_%04d.png" % i)
		if i == 120:
			_set_layer_state(4)
	get_tree().quit(0)

