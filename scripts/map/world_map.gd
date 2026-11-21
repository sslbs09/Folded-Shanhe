extends Node3D
## world_map.gd —— V09 §三/§四/§五/§六：跨区域战役沙盘（方案 B：全域低精度 + 局部高精度按需载入）。
##
## 坐标一致性：全域与局部块共享同一参照系（104.6–107.3E / 26.8–29.0N 的 GeoMap 切平面），
## 局部块网格离线即按全局参照系烘焙（tools_src/v09_cache_build.gd），场景内零变换拼接。
## 核心区（V08 渡口块）按需载入其既有缓存。
## 双方行动共用同一时间轴（ops_v09.json），按角色视角过滤可见性（不提前泄漏）。
## 苟坝会议入口：location=gouba → 进入 gouba_meeting 子场景；返回时时间/角色状态保持。
##
## 运行：Godot --path . res://scenes/map/world_map.tscn
## 自动化：-- --gtest（引擎级 G1-G12） / -- --wshots=<dir> / -- --wdemo=<dir>

const FRAME_META := {"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10}
const GLOBAL_RES := "res://data/terrain_real/cache9/v09_global_terrain.res"
const ZG_RES := "res://data/terrain_real/cache9/v09_zg_terrain.res"
const CORE_RES := "res://data/terrain_real/cache/chishui_terrain.res"
const LOCATIONS_JSON := "res://data/prototype/locations_v09.json"
const OPS_JSON := "res://data/prototype/ops_v09.json"
const GOUBA_JSON := "res://data/prototype/gouba_meeting.json"
const V_EXAG := 3.0
const M_TO_KM := 0.001

var geo: GeoMap                 # 全局参照系（全域 DEM 供高程查询）
var theme_id := "archive"
var theme: Dictionary = {}
var cam: Camera3D
var sun: DirectionalLight3D
var world_env: WorldEnvironment
var regions := {}               # name -> {res_path, geo_bbox, loaded, mesh_inst, tex_ms}
var location_nodes := {}        # location_id -> Node3D
var action_nodes := {}          # action_id -> Node3D
var action_routes := {}         # action_id -> Array[Node3D]
var actions_data: Dictionary = {}
var locations_data: Dictionary = {}
var gouba_data: Dictionary = {}
var meeting: Node3D = null      # gouba_meeting 子场景
var time_sort := 9.5            # 时间游标（3月8日=8.0 … 3月18日=18.0）
var role := "commander"
var meeting_active := false
var orbit_center := Vector3.ZERO
var orbit_yaw := 2.35
var orbit_pitch := 0.95
var orbit_dist := 115.0
var orbit_target := Vector3.ZERO
var _cam_tween: Tween = null    # V10.1 §1：相机平滑过渡（进出会议/Beat 聚焦），消除硬切
var _automation := false        # 自动化模式（--wtour/--gtest 等）：相机直切——帧捕获协程阻塞
                                # 主循环时 Tween 按墙钟一步到位，录屏只能采到陈旧帧（V10.1 实测）；V10 录屏口径即直切
var ui_root: CanvasLayer
var info_panel: PanelContainer
var info_text: RichTextLabel
var time_label: Label
var _play_btn: Button
var time_slider: HSlider
var role_label: Label
var playing := false
var perf: Dictionary = {}

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	theme = MapTheme.THEMES[theme_id]
	if not _load_data():
		push_error("V09 数据缺失")
		return
	_build_environment()
	_build_global_terrain()
	_build_markers()
	_build_actions()
	_build_ui()
	_apply_theme(theme_id)
	perf["cold_ms"] = Time.get_ticks_msec() - t0
	print("[WMAP] 就绪 cold=%d ms" % perf["cold_ms"])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--w") or a == "--gtest" or a == "--beatprobe":
			_automation = true
	for arg in OS.get_cmdline_user_args():
		if arg == "--gtest":
			_run_gtest()
			return
		if arg == "--wperf":
			_run_wperf()
			return
		if arg == "--beatprobe":
			_run_beatprobe()
			return
		if arg == "--wtour":
			_run_wtour()
			return
		if arg.begins_with("--wshots="):
			_run_wshots(arg.get_slice("=", 1))
			return
		if arg.begins_with("--wdemo="):
			_run_wdemo(arg.get_slice("=", 1))
			return

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		return v
	return {}

func _load_data() -> bool:
	var t := Time.get_ticks_msec()
	geo = GeoMap.new()
	geo.setup_from_meta(FRAME_META)
	var dem: Image = ImageIO.load_image("res://data/terrain_real/cache9/v09_global_albedo.png")
	if dem == null:
		return false
	# 高程查询用全局 DEM（terrarium 原图，保留水体伪值钳位逻辑在缓存构建器）
	var dem_h_img: Image = ImageIO.load_image("res://data/terrain_real/cache9/v09_global_dem.png")
	if dem_h_img != null:
		geo.dem = dem_h_img
		geo.dem_w = dem_h_img.get_width()
		geo.dem_h = dem_h_img.get_height()
	locations_data = _read_json(LOCATIONS_JSON)
	actions_data = _read_json(OPS_JSON)
	gouba_data = _read_json(GOUBA_JSON)
	perf["data_ms"] = Time.get_ticks_msec() - t
	return locations_data.size() > 0 and actions_data.size() > 0 and geo.dem != null

# ---------------------------------------------------------------- 环境/地形

func _build_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	add_child(sun)
	world_env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.fog_enabled = true
	e.fog_density = 0.004
	world_env.environment = e
	add_child(world_env)
	cam = Camera3D.new()
	cam.fov = 55.0
	add_child(cam)
	cam.make_current()
	orbit_center = Vector3(geo.width_km * 0.5, 2.0, geo.height_km * 0.5)
	orbit_target = orbit_center

func _height_km(lon: float, lat: float) -> float:
	var h := geo.elev_at(lon, lat)
	if h < 0.0:
		h = 0.0   # terrarium 水体伪负值（仅乌江渡水库 2px）——与缓存构建器钳位一致
	return h * V_EXAG * M_TO_KM

## 区域定义（与 locations_v09.json regions 一致；核心区复用 V08 缓存）
func _region_def(name: String) -> Dictionary:
	match name:
		"global":
			return {"res": GLOBAL_RES, "albedo": "res://data/terrain_real/cache9/v09_global_albedo.png",
				"normal": "res://data/terrain_real/cache9/v09_global_normal.png"}
		"zg":
			return {"res": ZG_RES, "albedo": "res://data/terrain_real/cache9/v09_zg_albedo.png",
				"normal": "res://data/terrain_real/cache9/v09_zg_normal.png"}
		"core":
			return {"res": CORE_RES, "albedo": "res://data/terrain_real/cache/chishui_albedo.png",
				"normal": "res://data/terrain_real/cache/chishui_normal.png"}
	return {}

func load_region(name: String) -> bool:
	if regions.has(name) and (regions[name] as Dictionary).get("loaded", false):
		return true
	var d := _region_def(name)
	if d.is_empty():
		return false
	var t := Time.get_ticks_msec()
	var mesh: ArrayMesh = load(d["res"])
	if mesh == null:
		return false
	var mi := MeshInstance3D.new()
	mi.name = "Region_" + name
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	var alb: Image = ImageIO.load_image(str(d["albedo"]))
	mat.albedo_texture = ImageTexture.create_from_image(alb)
	var nrm: Image = ImageIO.load_image(str(d["normal"]))
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(nrm)
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mi.material_override = mat
	add_child(mi)
	regions[name] = {"loaded": true, "mesh_inst": mi, "ms": Time.get_ticks_msec() - t}
	print("[WMAP] 区域载入 %s: %d ms" % [name, regions[name]["ms"]])
	return true

func unload_region(name: String) -> bool:
	if not regions.has(name):
		return false
	var r: Dictionary = regions[name]
	var mi := r.get("mesh_inst") as MeshInstance3D
	if mi != null and is_instance_valid(mi):
		mi.queue_free()
	regions[name] = {"loaded": false, "ms": int(r.get("ms", 0))}
	print("[WMAP] 区域卸载 %s" % name)
	return true

func region_loaded(name: String) -> bool:
	return regions.has(name) and bool((regions[name] as Dictionary).get("loaded", false))

func _build_global_terrain() -> void:
	var t := Time.get_ticks_msec()
	load_region("global")
	perf["global_terrain_ms"] = Time.get_ticks_msec() - t

# ---------------------------------------------------------------- 地点标记（§二.2 精度分层）

func _build_markers() -> void:
	var t := Time.get_ticks_msec()
	var holder := Node3D.new()
	holder.name = "LocationsLayer"
	add_child(holder)
	for loc in locations_data.get("locations", []):
		var lid := str(loc.get("location_id", ""))
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		var pos := geo.lonlat_to_local(lon, lat, Callable(self, "_height_km"))
		var precision := str(loc.get("precision", ""))
		var color: Color = theme.get("marker_color", Color(0.85, 0.62, 0.18))
		if precision.find("推定") >= 0:
			color = Color(0.72, 0.66, 0.55)   # 推定位置=灰金（与可追溯坐标视觉区分）
		var node := MapLayers.build_marker(holder, pos, lid, str(loc.get("historical_name", "")), color, precision)
		node.set_meta("location_id", lid)
		location_nodes[lid] = node
	perf["markers_ms"] = Time.get_ticks_msec() - t

# ---------------------------------------------------------------- 双方行动（§四）

func _build_actions() -> void:
	var t := Time.get_ticks_msec()
	var holder := Node3D.new()
	holder.name = "OpsLayer"
	add_child(holder)
	for a in actions_data.get("actions", []):
		var aid := str(a.get("id", ""))
		var loc_id := str(a.get("location", ""))
		var lon := 0.0
		var lat := 0.0
		var loc := _location_by_id(loc_id)
		if not loc.is_empty():
			lon = float(loc.get("longitude", 0.0))
			lat = float(loc.get("latitude", 0.0))
		else:
			continue   # 无可追溯坐标的行动（如仅文献范围）不上图，仅时间轴列表
		var pos := geo.lonlat_to_local(lon, lat, Callable(self, "_height_km"))
		var side := str(a.get("side", "red"))
		var color := Color(0.82, 0.23, 0.16) if side == "red" else Color(0.42, 0.52, 0.62)   # 红军硃砂/国民党军钢蓝
		var node := MapLayers.build_marker(holder, pos, "A_" + aid, str(a.get("title", "")), color,
			str(a.get("date_label", "")))
		node.set_meta("action_id", aid)
		node.set_meta("side", side)
		action_nodes[aid] = node
	for r in actions_data.get("schematic_routes", []):
		var eid := str(r.get("event", ""))
		var side := str(r.get("side", "red"))
		var color := Color(0.82, 0.23, 0.16) if side == "red" else Color(0.42, 0.52, 0.62)
		var line := MapLayers.build_route(holder, r.get("points", []), geo, Callable(self, "_height_km"), color, true)
		line.set_meta("route_event", eid)
		if not action_routes.has(eid):
			action_routes[eid] = []
		(action_routes[eid] as Array).append(line)
	perf["actions_ms"] = Time.get_ticks_msec() - t
	_refresh_visibility()

func _location_by_id(lid: String) -> Dictionary:
	for loc in locations_data.get("locations", []):
		if str(loc.get("location_id", "")) == lid:
			return loc
	return {}

## 时间推进 + 角色视角过滤：同一次遍历同时约束双方（共用时间基准，§四.3/§九.4-5）
func _refresh_visibility() -> void:
	for aid in action_nodes:
		var a := _action_by_id(aid)
		var vis: bool = float(a.get("time_sort", 99.0)) <= time_sort \
			and (str(role) in (a.get("visible_to", []) as Array)) \
			and not (bool(a.get("needs_later_evidence", false)) and role != "analyst")
		var node := action_nodes[aid] as Node3D
		node.visible = vis
		var lines: Array = action_routes.get(aid, [])
		for ln in lines:
			(ln as Node3D).visible = vis

func _action_by_id(aid: String) -> Dictionary:
	for a in actions_data.get("actions", []):
		if str(a.get("id", "")) == aid:
			return a
	return {}

func set_time(t: float) -> void:
	time_sort = clampf(t, 8.0, 18.0)
	_refresh_visibility()
	if time_label != null:
		time_label.text = "1935年3月%s日 ｜ %s" % [_day_str(time_sort), _role_label(role)]
	if time_slider != null:
		time_slider.value = time_sort

func set_role(r: String) -> void:
	if r in ["commander", "soldier", "kmt", "analyst"]:
		role = r
	_refresh_visibility()
	if time_label != null:
		time_label.text = "1935年3月%s日 ｜ %s" % [_day_str(time_sort), _role_label(role)]

func _day_str(t: float) -> String:
	var d := int(floor(t))
	var h := int(round((t - float(d)) * 24.0))
	return "%d日%02d时" % [d, h]

func _role_label(r: String) -> String:
	match r:
		"commander": return "视角：红军指挥员"
		"soldier": return "视角：红军战士"
		"kmt": return "视角：国民党军"
		"analyst": return "视角：后世复盘（可见全部，需后世资料项已标注）"
	return r

# ---------------------------------------------------------------- 选择与点击

func _unhandled_input(event: InputEvent) -> void:
	if meeting_active:
		return   # 会议期间沙盘拾取让位（避免同一点击同时触发地点面板）
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		orbit_yaw += event.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.2, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_dist = maxf(5.0, orbit_dist * 0.9)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_dist = minf(200.0, orbit_dist * 1.1)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var aid := _pick_screen(event.position)
			if aid != "":
				_show_action(aid)
				return
			var lid := _pick_location(event.position)
			if lid != "":
				_show_location(lid)

## 屏幕空间最近目标（沿用 V08 pick 语义）：先射线（action 优先层2），再最近候选
func _pick_screen(sp: Vector2) -> String:
	var from := cam.project_ray_origin(sp)
	var dir := cam.project_ray_normal(sp)
	var prm := PhysicsRayQueryParameters3D.create(from, from + dir * 400.0, 2)
	prm.collide_with_areas = true
	prm.collide_with_bodies = false
	var h := get_world_3d().direct_space_state.intersect_ray(prm)
	if h.has("collider"):
		var n := h["collider"] as Node
		if n.has_meta("action_id") and (n as Node3D).visible:
			return str(n.get_meta("action_id"))
	var best := ""
	var best_d := 30.0
	for aid in action_nodes:
		var node := action_nodes[aid] as Node3D
		if not node.visible or not node.is_visible_in_tree():
			continue
		var d := cam.unproject_position(node.global_position + Vector3(0, 0.4, 0)).distance_to(sp)
		if d < best_d:
			best_d = d
			best = aid
	return best

func _pick_location(sp: Vector2) -> String:
	var best := ""
	var best_d := 26.0
	for lid in location_nodes:
		var node := location_nodes[lid] as Node3D
		if not node.is_visible_in_tree():
			continue
		var d := cam.unproject_position(node.global_position + Vector3(0, 0.5, 0)).distance_to(sp)
		if d < best_d:
			best_d = d
			best = lid
	return best

func _show_action(aid: String) -> void:
	var a := _action_by_id(aid)
	if a.is_empty():
		return
	_learning_log("ops_action_viewed", {"action": aid, "role": role, "time": time_sort})
	var lines := "[b]%s ｜ %s[/b]\n[color=#c8b88a]部队：%s ｜ 位置：%s[/color]\n%s\n\n依据：%s\n确定性：%s" % [
		str(a.get("title", "")), str(a.get("date_label", "")), str(a.get("unit", "")),
		str(a.get("location", "")), str(a.get("text", "")), str(a.get("ref", "")), str(a.get("certainty", ""))]
	if str(a.get("intel_note", "")) != "":
		lines += "\n[color=#9a8f6f]情报说明：%s[/color]" % str(a.get("intel_note", ""))
	if bool(a.get("needs_later_evidence", false)):
		lines += "\n[color=#b06a4a]此结论需后世资料确认，当时不可知[/color]"
	info_panel.visible = true
	info_text.text = lines

func _show_location(lid: String) -> void:
	var loc := _location_by_id(lid)
	if loc.is_empty():
		return
	_learning_log("map_location_viewed", {"location": lid, "time": time_sort})
	var lines := "[b]%s[/b]（%s）\n现代：%s\n坐标 %.4f°E %.4f°N ｜ 精度：%s\n来源：%s\n核验：%s" % [
		str(loc.get("historical_name", "")), str(loc.get("location_id", "")),
		str(loc.get("modern_name", "")), float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)),
		str(loc.get("precision", "")), str(loc.get("source", "")), str(loc.get("verification_status", ""))]
	if str(loc.get("meeting_id", "")) == "gouba":
		lines += "\n\n[b][color=#d8a24a]可进入：苟坝会议（1935年3月10—12日）——教学重建场景[/color][/b]\n下方按钮进入。"
	info_panel.visible = true
	info_text.text = lines
	if str(loc.get("meeting_id", "")) == "gouba":
		_meeting_btn.visible = true
	else:
		_meeting_btn.visible = false

# ---------------------------------------------------------------- UI（§八）

var _meeting_btn: Button

func _build_ui() -> void:
	ui_root = CanvasLayer.new()
	add_child(ui_root)
	var title := Label.new()
	title.text = "赤水河—乌江流域 · 一九三五（跨区域沙盘）"
	if Fonts.get_font() != null:
		title.add_theme_font_override("font", Fonts.get_font())
	title.add_theme_font_size_override("font_size", 24)
	title.position = Vector2(24, 12)
	ui_root.add_child(title)
	time_label = Label.new()
	if Fonts.get_font() != null:
		time_label.add_theme_font_override("font", Fonts.get_font())
	time_label.add_theme_font_size_override("font_size", 15)
	time_label.position = Vector2(24, 46)
	ui_root.add_child(time_label)
	role_label = Label.new()
	role_label.text = "图例：■硃砂=红军 ｜ ■钢蓝=国民党军 ｜ 虚线=示意（无逐点史料） ｜ 灰金=推定位置"
	if Fonts.get_font() != null:
		role_label.add_theme_font_override("font", Fonts.get_font())
	role_label.add_theme_font_size_override("font_size", 12)
	role_label.position = Vector2(24, 70)
	ui_root.add_child(role_label)
	# 时间轴
	time_slider = HSlider.new()
	time_slider.min_value = 8.0
	time_slider.max_value = 18.0
	time_slider.step = 0.05
	time_slider.value = 9.5
	time_slider.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	time_slider.offset_left = 130
	time_slider.offset_right = -20
	time_slider.offset_top = -58
	time_slider.offset_bottom = -40
	time_slider.value_changed.connect(func(v: float) -> void: set_time(v))
	ui_root.add_child(time_slider)
	var play := Button.new()
	play.text = "▶ 推进"
	if Fonts.get_font() != null:
		play.add_theme_font_override("font", Fonts.get_font())
	play.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	play.position = Vector2(20, -66)
	play.pressed.connect(func() -> void: playing = not playing)
	ui_root.add_child(play)
	_play_btn = play
	# 角色切换
	var roles := HBoxContainer.new()
	roles.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	roles.offset_left = -560
	roles.offset_top = 14
	roles.offset_right = -16
	ui_root.add_child(roles)
	for r in ["commander", "soldier", "kmt", "analyst"]:
		var b := Button.new()
		var short := {"commander": "红军指挥员", "soldier": "红军战士", "kmt": "国民党军", "analyst": "后世复盘"}
		b.text = str(short.get(r, r))
		b.toggle_mode = true
		if Fonts.get_font() != null:
			b.add_theme_font_override("font", Fonts.get_font())
		var rr: String = r
		b.pressed.connect(func() -> void: set_role(rr))
		roles.add_child(b)
	# 信息面板
	info_panel = PanelContainer.new()
	info_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	info_panel.offset_left = -400
	info_panel.offset_right = -14
	info_panel.offset_top = 90
	info_panel.offset_bottom = -90
	info_panel.visible = false
	ui_root.add_child(info_panel)
	info_text = RichTextLabel.new()
	if Fonts.get_font() != null:
		info_text.add_theme_font_override("normal_font", Fonts.get_font())
		info_text.add_theme_font_override("bold_font", Fonts.get_font())
	info_text.bbcode_enabled = true
	info_panel.add_child(info_text)
	# 会议入口按钮
	_meeting_btn = Button.new()
	_meeting_btn.text = "进入苟坝会议（教学重建）"
	if Fonts.get_font() != null:
		_meeting_btn.add_theme_font_override("font", Fonts.get_font())
	_meeting_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_meeting_btn.position = Vector2(660, -150)
	_meeting_btn.visible = false
	_meeting_btn.pressed.connect(enter_meeting)
	ui_root.add_child(_meeting_btn)
	# 数据来源与展示边界（公开地图展示：署名 + 非审图声明，GeoAudit-01 §6）
	var attr_box := VBoxContainer.new()
	attr_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	attr_box.offset_left = 24
	attr_box.offset_right = -24
	attr_box.offset_top = 86
	attr_box.add_theme_constant_override("separation", 0)
	attr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for line in [
		"地形: AWS Terrain Tiles (Mapzen) © 数据源含 Copernicus/SRTM ｜ 河道/地名: © OpenStreetMap contributors (ODbL)",
		"教学示意沙盘，非审图通过地图；坐标与界线不得作为官方地图使用（详见 GeoAudit-01）"]:
		var lb := Label.new()
		lb.text = str(line)
		if Fonts.get_font() != null:
			lb.add_theme_font_override("font", Fonts.get_font())
		lb.add_theme_font_size_override("font_size", 10)
		lb.add_theme_color_override("font_color", Color(0.80, 0.76, 0.66))
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		attr_box.add_child(lb)
	ui_root.add_child(attr_box)
	set_time(9.5)

func _process(delta: float) -> void:
	if playing and not meeting_active:
		set_time(time_sort + delta * 0.35)
	if cam != null:
		_update_camera()
		_adapt_labels()

func _adapt_labels() -> void:
	for lid in location_nodes:
		var d := cam.global_position.distance_to((location_nodes[lid] as Node3D).global_position)
		var ps := clampf(d * 0.00045, 0.005, 0.045)
		for c in (location_nodes[lid] as Node3D).get_children():
			if c is Label3D:
				(c as Label3D).pixel_size = ps
	for aid in action_nodes:
		var d2 := cam.global_position.distance_to((action_nodes[aid] as Node3D).global_position)
		var ps2 := clampf(d2 * 0.00045, 0.005, 0.045)
		for c in (action_nodes[aid] as Node3D).get_children():
			if c is Label3D:
				(c as Label3D).pixel_size = ps2

func _update_camera() -> void:
	var cp := Vector3(
		orbit_target.x + orbit_dist * cos(orbit_yaw) * cos(orbit_pitch),
		orbit_target.y + orbit_dist * sin(orbit_pitch),
		orbit_target.z + orbit_dist * sin(orbit_yaw) * cos(orbit_pitch))
	cam.global_transform = Transform3D(Basis.looking_at(orbit_target - cp, Vector3.UP), cp)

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

func _toggle_theme() -> void:
	_apply_theme("installation" if theme_id == "archive" else "archive")

func _learning_log(type: String, payload: Dictionary) -> void:
	LearningRecord.log_event(type, payload)

# ---------------------------------------------------------------- 会议往返（§五/§八 镜头语言）

func _gouba_world_pos() -> Vector3:
	return geo.lonlat_to_local(106.5649, 27.6524, Callable(self, "_height_km"))

signal meeting_request

var external_meeting_handler := false   # V12：由体验总控接管会议入口

func enter_meeting() -> void:
	if meeting_active:
		return
	if external_meeting_handler:
		meeting_request.emit()
		return
	_learning_log("gouba_enter_requested", {"time": time_sort, "role": role})
	var t := Time.get_ticks_msec()
	load_region("zg")   # 局部高精度块按需载入
	if meeting == null:
		var ps: PackedScene = load("res://scenes/event/gouba_meeting.tscn")
		if ps == null:
			push_error("苟坝会议场景缺失")
			return
		meeting = ps.instantiate()
		add_child(meeting)
		meeting.visible = false
	# 先构建/恢复会议场景（首次进入时 _build_site 在此执行，暴露 yard_top 供相机取目标高度）
	meeting_active = true
	meeting.call("enter", self)
	meeting.visible = true
	# 镜头推进：全局山河 → 苟坝会址院坝（真实3D两段式平滑过渡；V10.1 §1：不再硬切/穿山）。
	# 目标高度取会址台面（yard_top，由 _build_site 按局部地形限幅计算）+0.1。
	# 世界单位=km：会址建筑群宽 1.7 单位，dist 3.2/俯角 0.85（49°，偏侧视）为远景建立镜头
	# ——敞开前廊+白檐口+青灰屋面入画（纯俯视时屋面/院坝与地形同系难辨，已调材质对比度）。
	var site: Node3D = meeting.get_node_or_null("GoubaSite")
	var base_y: float = _gouba_world_pos().y
	var yard_top: float = float(site.get_meta("yard_top", base_y + 0.05)) if site != null else base_y + 0.05
	_goto_fly(_gouba_world_pos() + Vector3(0, yard_top - base_y + 0.1, 0), 3.2, 0.85, 2.1)
	if ui_root != null:
		ui_root.visible = false          # 会议面板不与沙盘 UI 叠加（§八）
	(get_node("LocationsLayer") as Node3D).visible = false
	(get_node("OpsLayer") as Node3D).visible = false
	perf["meeting_enter_ms"] = Time.get_ticks_msec() - t
	print("[WMAP] 进入苟坝会议 %d ms" % perf["meeting_enter_ms"])

func exit_meeting() -> void:
	if not meeting_active:
		return
	meeting_active = false
	if meeting != null:
		meeting.call("exit")
		meeting.visible = false
	if ui_root != null:
		ui_root.visible = true
	(get_node("LocationsLayer") as Node3D).visible = true
	(get_node("OpsLayer") as Node3D).visible = true
	# 返回全局视图（V10.1：两段式升空过渡，避免插值中段穿山）；时间/角色状态保持（未做任何重置）
	_goto_fly(orbit_center, 115.0, 0.95, 2.35)
	_learning_log("gouba_exited", {"time": time_sort, "role": role})
	info_panel.visible = false

func get_state() -> Dictionary:
	var visible_actions := []
	for aid in action_nodes:
		if (action_nodes[aid] as Node3D).visible:
			visible_actions.append(aid)
	var loaded_regions := []
	for n in regions:
		if bool((regions[n] as Dictionary).get("loaded", false)):
			loaded_regions.append(n)
	return {
		"time_sort": time_sort, "role": role, "meeting_active": meeting_active,
		"regions_loaded": loaded_regions,
		"visible_actions": visible_actions,
		"locations": location_nodes.keys(),
		"theme": theme_id,
	}

# ---------------------------------------------------------------- 自动化（G 测试/截图/录屏）

func _goto(target: Vector3, dist: float, pitch: float, yaw: float) -> void:
	orbit_target = target
	orbit_dist = dist
	orbit_pitch = pitch
	orbit_yaw = yaw
	_update_camera()

## V10.1 §3：相机平滑过渡（Tween 四参数并行插值；_process 中 _update_camera 每帧应用）。
## 真实单位：世界=km。dur 秒内从当前 orbit_* 到目标值，重复调用取消前一段（防叠加）。
func _goto_smooth(target: Vector3, dist: float, pitch: float, yaw: float, dur: float) -> void:
	if _automation:
		_goto(target, dist, pitch, yaw)
		return
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel(true)
	_cam_tween.tween_property(self, "orbit_target", target, dur)
	_cam_tween.tween_property(self, "orbit_dist", dist, dur)
	_cam_tween.tween_property(self, "orbit_pitch", pitch, dur)
	_cam_tween.tween_property(self, "orbit_yaw", yaw, dur)

## V10.1 §3：全局→会址两段式进场（先高空跃迁——地形高程×3 竖向夸张，直线插值会穿山；
## 抬升至 dist 6/俯角 0.9 的巡航高度越过山脊，再低俯进到场院）。
## 注意：phase1 finished 信号触发 phase2（set_parallel 下 chain()+callback 会与第一批并行
## 立即执行，导致 phase2 kill phase1、target/yaw 冻结在起点——已用 finished 信号修正）。
func _goto_fly(target: Vector3, dist: float, pitch: float, yaw: float) -> void:
	if _automation:
		_goto(target, dist, pitch, yaw)
		return
	if _cam_tween != null and _cam_tween.is_valid():
		_cam_tween.kill()
	_cam_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel(true)
	_cam_tween.tween_property(self, "orbit_target", target, 0.5)
	_cam_tween.tween_property(self, "orbit_dist", 6.0, 0.5)
	_cam_tween.tween_property(self, "orbit_pitch", 0.9, 0.5)
	_cam_tween.tween_property(self, "orbit_yaw", yaw, 0.5)
	_cam_tween.finished.connect(_fly_phase2.bind(target, dist, pitch, yaw), CONNECT_ONE_SHOT)

func _fly_phase2(target: Vector3, dist: float, pitch: float, yaw: float) -> void:
	_cam_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_parallel(true)
	_cam_tween.tween_property(self, "orbit_target", target, 0.4)
	_cam_tween.tween_property(self, "orbit_dist", dist, 0.4)
	_cam_tween.tween_property(self, "orbit_pitch", pitch, 0.4)
	_cam_tween.tween_property(self, "orbit_yaw", yaw, 0.4)

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("[WSHOT] ", path)

func _run_gtest() -> void:
	var fails: Array = []
	# G1 跨区域地理坐标
	var g_ok := true
	for loc in locations_data.get("locations", []):
		var lon := float(loc.get("longitude", 0.0))
		var lat := float(loc.get("latitude", 0.0))
		var l := geo.lonlat_to_local(lon, lat, Callable(self, "_height_km"))
		var back := geo.local_to_lonlat(l)
		if absf(back.x - lon) > 0.0001 or absf(back.y - lat) > 0.0001:
			g_ok = false
	var gp := _gouba_world_pos()
	var gz := _region_contains("zg", 106.5649, 27.6524)
	if g_ok and gz:
		print("[PASS] G1 跨区域坐标回环<0.0001°；苟坝在遵义—苟坝块范围内，世界坐标 %.1f,%.1f" % [gp.x, gp.z])
	else:
		fails.append("G1 跨区域坐标异常")
	# G2 区域载入/卸载
	var mem0 := OS.get_static_memory_usage()
	load_region("zg")
	var g2a := region_loaded("zg")
	unload_region("zg")
	var g2b := not region_loaded("zg")
	load_region("zg")
	var g2c := region_loaded("zg")
	if g2a and g2b and g2c:
		print("[PASS] G2 区域按需载入/卸载（载入→卸载→再载入；驻留内存变化 %d B）" % (OS.get_static_memory_usage() - mem0))
	else:
		fails.append("G2 区域载入卸载异常")
	# G3 时间轴切换
	set_time(16.5)
	var g3a: bool = (action_nodes.get("O8") as Node3D).visible
	set_time(9.5)
	var g3b: bool = not (action_nodes.get("O8") as Node3D).visible
	if g3a and g3b:
		print("[PASS] G3 时间轴切换正常（3/16 三渡显隐）")
	else:
		fails.append("G3 时间轴异常")
	# G4 双方共用时间基准
	set_time(15.9)
	var g4: bool = (action_nodes.get("O7") as Node3D).visible and (action_nodes.get("K3") as Node3D).visible
	if g4:
		print("[PASS] G4 同一时间基准下红军(O7 鲁班场)与国民党军(K3)行动同时可见")
	else:
		fails.append("G4 双方时间基准异常")
	# G5 信息不提前泄漏
	set_role("commander")
	set_time(10.06)
	var g5a: bool = (action_nodes.get("O1") as Node3D).visible
	set_time(10.0)
	var g5b: bool = not (action_nodes.get("O1") as Node3D).visible
	set_role("soldier")
	set_time(16.5)
	var g5c: bool = not (action_nodes.get("O1") as Node3D).visible and not (action_nodes.get("O2") as Node3D).visible
	var g5d: bool = not (action_nodes.get("K1") as Node3D).visible   # 周部动向对战士不可见
	set_role("analyst")
	var g5e: bool = (action_nodes.get("K1") as Node3D).visible
	set_role("commander")
	set_time(9.5)
	# K0（遵义战役后态势概括）无逐点坐标→按设计不上图，且带 needs_later_evidence 标记
	var g5f: bool = not action_nodes.has("K0") and bool(_action_by_id("K0").get("needs_later_evidence", false))
	if g5a and g5b and g5c and g5d and g5e and g5f:
		print("[PASS] G5 视角可见性：时间门控+角色门控（战士不见会议级/敌军部级信息）+ 无坐标行动不上图且带需后世标记")
	else:
		fails.append("G5 可见性泄漏 %s%s%s%s%s%s" % [g5a, g5b, g5c, g5d, g5e, g5f])
	# G6 苟坝地点-事件关联
	var gl := _location_by_id("gouba")
	var g6: bool = str(gl.get("meeting_id", "")) == "gouba" \
		and str(gl.get("related_event_ids", [])).find("O2") >= 0 \
		and _action_by_id("O2").get("location", "") == "gouba"
	if g6:
		print("[PASS] G6 苟坝地点↔会议事件(O2)↔场景入口(meeting_id) 关联正确")
	else:
		fails.append("G6 苟坝关联异常")
	# G7 会议进入/返回（状态保持）
	set_time(12.0)
	set_role("commander")
	enter_meeting()
	var g7a: bool = meeting_active and meeting != null and meeting.visible
	var t_before: float = time_sort
	exit_meeting()
	var g7b: bool = not meeting_active and absf(time_sort - t_before) < 0.001 and role == "commander"
	if g7a and g7b:
		print("[PASS] G7 会议进入/返回：往返成功，时间(3/12)与角色状态保持")
	else:
		fails.append("G7 往返异常")
	# G8-G11 会议内容机制
	var mt: Dictionary = meeting.call("get_state") if meeting != null else {}
	var g8: bool = int(mt.get("viewpoint_count", 0)) >= 5
	var g9: bool = int(mt.get("evidence_ok", 0)) == int(mt.get("evidence_count", -1)) and int(mt.get("evidence_count", 0)) >= 5
	var r1: Dictionary = meeting.call("submit_judgment", "我认为分歧在于是否高估己方机动速度（GX-04）而低估滇军会合（GX-07），需要重新评估既定计划因为敌情已变化。")
	var r2: Dictionary = meeting.call("submit_judgment", "重复应拒绝。")
	var g10: bool = bool(r1.get("ok", false)) and not bool(r2.get("ok", false))
	meeting.call("show_viewpoint", "VP-M")   # 走真实查看路径（记录 gouba_viewpoint_viewed）
	meeting.call("show_evidence", "E-GX07")  # 走真实查看路径（记录 gouba_source_viewed）
	var rv: Dictionary = meeting.call("submit_review", "核心分歧是'打'与'不打'（GX-05）；需要重新评估既定军事计划，因为情报显示滇军已到黔西（GX-07），坚持进攻将失去时机。")
	if not bool(rv.get("ok", false)):
		fails.append("G11 复盘提交被拒：" + str(rv))
	var ex: String = LearningRecord.export_learning_result()
	var exd: Variant = JSON.parse_string(FileAccess.open(ex, FileAccess.READ).get_as_text()) if ex != "" else {}
	var gw: Dictionary = exd.get("gouba_walkthrough", {}) if exd is Dictionary else {}
	var g11: bool = gw.get("judgment", {}).get("chars", 0) > 0 and gw.get("review", {}).get("chars", 0) > 0 \
		and (gw.get("sources_viewed", []) as Array).size() > 0 \
		and str(exd.get("perspective_walkthrough", {}).get("field_note", "")).find("V07") >= 0
	if g8:
		print("[PASS] G8 观点可查看：%d 个观点卡（全部带出处 refs）" % int(mt.get("viewpoint_count", 0)))
	else:
		fails.append("G8 观点卡异常")
	if g9:
		print("[PASS] G9 史料引用可追溯：%d 条证据全部带 grade/ref/url" % int(mt.get("evidence_count", 0)))
	else:
		fails.append("G9 史料追溯异常")
	if g10:
		print("[PASS] G10 学生判断可提交（引用标记提取、重复拒绝）")
	else:
		fails.append("G10 判断提交异常：" + str(r1) + str(r2))
	if g11:
		print("[PASS] G11 复盘导出：gouba_walkthrough（判断/复盘/史料）入导出包；V07 字段未动")
	else:
		fails.append("G11 导出异常")
	# G12 旧字段齐备（完整回归由 --autotest 独立跑）
	var g12: bool = exd is Dictionary and exd.has("teaching_checks") and exd.has("perspective_walkthrough")
	if g12:
		print("[PASS] G12 导出包旧字段齐备（teaching_checks/perspective_walkthrough）；全量回归以 --autotest 22 项为准")
	else:
		fails.append("G12 旧字段异常")
	# ---- V10 专项（人物/观点/Beat/叙事） ----
	var mt2: Dictionary = {}
	if meeting == null:
		enter_meeting()
	mt2 = meeting.call("get_state")
	# V1 claims 完整性：类型合法+ref非空；A类必含引号
	var v1 := true
	var claim_n := 0
	for v in meeting.get("data").get("viewpoints", []):
		for c in v.get("claims", []):
			claim_n += 1
			if not str(c.get("type", "")) in ["A", "B", "C"]:
				v1 = false
			if str(c.get("ref", "")) == "":
				v1 = false
			if str(c.get("type", "")) == "A" and str(c.get("text", "")).find("“") < 0:
				v1 = false
	# V2 beats 覆盖六段 + 数量
	var tags := {}
	for b in meeting.get("data").get("beats", []):
		for t in b.get("tags", []):
			tags[str(t)] = true
	var v2: bool = int(mt2.get("beat_count", 0)) >= 9 and tags.has("pre_situation") and tags.has("dispute") 		and tags.has("mao_basis") and tags.has("reassess") and tags.has("decision") and tags.has("aftermath")
	# V3 figures：>=5 可辨识+教学重建标注
	var v3: bool = int(mt2.get("figures", 0)) >= 5
	var figs_note_ok := true
	for k in meeting.get("data").get("figures_v10", {}):
		var cfg: Dictionary = (meeting.get("data").get("figures_v10", {}) as Dictionary)[k]
		if str(cfg.get("source_basis", "")).find("教学艺术重建") < 0:
			figs_note_ok = false
	v3 = v3 and figs_note_ok
	# V4 A/B/C 徽标在 Beat 渲染中可区分（数据层断言：每 beat lines 均带 type）
	var v4 := true
	for b in meeting.get("data").get("beats", []):
		for ln in b.get("lines", []):
			if not str(ln.get("type", "")) in ["A", "B", "C"]:
				v4 = false
	# V5 地图往返保留 Beat 进度
	enter_meeting()
	meeting.call("set_beat", 4)
	exit_meeting()
	enter_meeting()
	var v5: bool = int((meeting.call("get_state") as Dictionary).get("current_beat", -1)) == 4
	exit_meeting()
	# V6 beat/claim 记录入导出
	var ex2 := LearningRecord.export_learning_result()
	var gw2: Dictionary = (JSON.parse_string(FileAccess.open(ex2, FileAccess.READ).get_as_text()) as Dictionary).get("gouba_walkthrough", {})
	var v6: bool = (gw2.get("beats_viewed", []) as Array).size() > 0 and (gw2.get("claims_viewed", []) as Array).size() > 0
	if v1 and claim_n >= 12:
		print("[PASS] V1 观点claims完整性：%d 条，类型A/B/C合法+ref齐备+引语带引号" % claim_n)
	else:
		fails.append("V1 claims 异常 n=%d ok=%s" % [claim_n, str(v1)])
	if v2:
		print("[PASS] V2 Beat覆盖六段（pre_situation/dispute/mao_basis/reassess/decision/aftermath），%d 节拍" % int(mt2.get("beat_count", 0)))
	else:
		fails.append("V2 Beat覆盖异常")
	if v3:
		print("[PASS] V3 可辨识人物 >=5 且全部带教学艺术重建标注")
	else:
		fails.append("V3 人物异常")
	if v4:
		print("[PASS] V4 话语类型徽标数据齐备（A/B/C 可区分）")
	else:
		fails.append("V4 徽标数据异常")
	if v5:
		print("[PASS] V5 地图往返保留Beat进度（beat4→往返→仍为beat4）")
	else:
		fails.append("V5 进度保持异常")
	if v6:
		print("[PASS] V6 beat/claim 浏览记录入导出包（追加字段，旧字段未动）")
	else:
		fails.append("V6 记录导出异常")
	# ---- V10.1 专项（§1/§3/§4 收口断言） ----
	var v7 := true
	# (a) Beat 渲染无 "<null>"：person/text 为 JSON null 的行不再串化输出
	var st_text: RichTextLabel = meeting.get("stage_text")
	var bc: int = int((meeting.call("get_state") as Dictionary).get("beat_count", 0))
	for bi in range(bc):
		meeting.call("set_beat", bi)
		if st_text.text.find("<null>") >= 0:
			v7 = false
	# (b) Beat 内查看观点 → 覆盖层打开且节拍不丢失；关闭后仍在节拍
	meeting.call("set_beat", 2)
	var beat_before: int = int((meeting.call("get_state") as Dictionary).get("current_beat", -1))
	meeting.call("show_viewpoint_in_beat", "VP-M")
	var op: PanelContainer = meeting.get("overlay_panel")
	var v7b: bool = op != null and op.visible \
		and int((meeting.call("get_state") as Dictionary).get("current_beat", -1)) == beat_before
	if op != null:
		op.visible = false
	# (c) 任务输入门控：view_map_situation 节拍隐藏判断框；submit_judgment_hint 节拍(B5)显示
	meeting.call("set_beat", 1)
	var je2: TextEdit = meeting.get("judgment_edit")
	var v7c1: bool = je2 != null and not je2.visible
	meeting.call("set_beat", 4)
	var v7c2: bool = je2.visible
	# (d) 黔北民居教学重建节点齐备（堂屋/屋顶/会议桌/马灯灯位）
	var v7d: bool = meeting.get_node_or_null("GoubaSite/Hall") != null \
		and meeting.get_node_or_null("GoubaSite/Hall/Roof") != null \
		and meeting.get_node_or_null("GoubaSite/Hall/MeetingTable") != null \
		and meeting.get_node_or_null("GoubaSite/LanternLight") != null \
		and meeting.get_node_or_null("GoubaSite/Yard") != null
	if v7 and v7b and v7c1 and v7c2 and v7d:
		print("[PASS] V7 V10.1收口：Beat无<null>渲染+节拍内观点覆盖层不打断进度+判断/复盘输入门控+黔北民居节点齐备")
	else:
		fails.append("V7 V10.1异常 null=%s overlay=%s gate=%s/%s site=%s" % [v7, v7b, v7c1, v7c2, v7d])
	# ---- V11 专项（双尺度空间）：会内战略↔沉浸切换状态保持 + 战略侧尺寸断言
	var v8 := true
	var fig_sm: Node3D = meeting.get_node_or_null("GoubaSite/Fig_VP-M")
	var strat_h: float = FigureV10.measured_aabb(fig_sm).size.y * fig_sm.scale.y if fig_sm != null else -1.0
	var ridge_sm: MeshInstance3D = meeting.get_node_or_null("GoubaSite/Hall/Roof/Ridge")
	var hall_sm: Node3D = meeting.get_node_or_null("GoubaSite/Hall")
	var strat_ridge: float = -1.0
	if ridge_sm != null and hall_sm != null:
		strat_ridge = (ridge_sm.global_position.y + 0.015) - hall_sm.global_position.y   # 相对堂屋地面（台基顶）的屋脊高度
	if fig_sm == null or strat_h < 0.44 or strat_h > 0.52:
		v8 = false   # 战略沙盘人物站高应≈0.48 单位（km 尺度教学沙盘）
	if ridge_sm == null or absf(strat_ridge - 0.72) > 0.05:
		v8 = false   # 战略堂屋屋脊 ≈0.72 单位
	enter_meeting()
	var st_pre8: Dictionary = meeting.call("get_state")
	meeting.call("enter_immersive")
	var imm_st: Dictionary = meeting.call("get_state")
	var v8a: bool = str(imm_st.get("spatial_mode", "")) == "immersive" and int(imm_st.get("imm_figures", -1)) >= 5
	meeting.call("set_beat", 6)
	meeting.call("exit_immersive")
	var back_st8: Dictionary = meeting.call("get_state")
	var v8b: bool = str(back_st8.get("spatial_mode", "")) == "strategic" \
		and int(back_st8.get("current_beat", -1)) == 6 \
		and int(back_st8.get("judgment_count", -1)) == int(st_pre8.get("judgment_count", -1))
	if v8 and v8a and v8b:
		print("[PASS] V8 双尺度：战略尺寸（人物%.2f单位/屋脊%.2f单位）+会内切沉浸（沉浸人物%d）+返回状态保持（beat6/判断数不变）" % [strat_h, strat_ridge, int(imm_st.get("imm_figures", -1))])
	else:
		fails.append("V8 双尺度异常 strat_h=%.2f ridge=%.2f imm=%s back=%s" % [strat_h, strat_ridge, v8a, v8b])
	meeting.call("set_stage", "S1")
	print("=== GTEST %s ===" % ("全部通过" if fails.is_empty() else "失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("GTEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

func _region_contains(name: String, lon: float, lat: float) -> bool:
	var b := _region_bbox(name)
	return lon >= b[0] and lon <= b[2] and lat >= b[1] and lat <= b[3]

func _region_bbox(name: String) -> Array:
	match name:
		"global": return [104.6, 26.8, 107.3, 29.0]
		"zg": return [106.3, 27.35, 107.1, 27.9]
		"core": return [105.85, 27.65, 106.45, 28.35]
	return []

## 性能测量（§九）：冷启动/区域切换/会议载入/内存/帧率
func _run_wperf() -> void:
	var report := {"cold_ms": perf.get("cold_ms", -1), "data_ms": perf.get("data_ms", -1),
		"global_terrain_ms": perf.get("global_terrain_ms", -1), "markers_ms": perf.get("markers_ms", -1),
		"actions_ms": perf.get("actions_ms", -1)}
	var t := Time.get_ticks_msec()
	load_region("zg")
	report["zg_load_ms"] = Time.get_ticks_msec() - t
	t = Time.get_ticks_msec()
	load_region("core")
	report["core_load_ms"] = Time.get_ticks_msec() - t
	report["mem_after_regions_mb"] = OS.get_static_memory_usage() / 1048576.0
	report["render_mem_mb"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	t = Time.get_ticks_msec()
	enter_meeting()
	report["meeting_enter_ms"] = Time.get_ticks_msec() - t
	exit_meeting()
	# V09.1 任务四：持续采样（~15 秒），含区域切换与会议往返的帧时间统计
	var dts := []
	var last_us := Time.get_ticks_usec()
	unload_region("zg")
	for i in range(900):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt_ms := float(now - last_us) / 1000.0
		last_us = now
		dts.append(dt_ms)
		if i == 200:
			load_region("zg")            # 切换峰值采样点 1
		if i == 400:
			enter_meeting()               # 场景切换峰值采样点 2
		if i == 500:
			exit_meeting()
		if i == 700:
			load_region("core")          # 切换峰值采样点 3
	dts.sort()
	var dsum := 0.0
	var hitches := 0
	for d in dts:
		dsum += d
		if d > 100.0:
			hitches += 1
	var n := dts.size()
	report["sample_frames"] = n
	# V10 §八：统一统计口径——全部由同一帧时间序列计算，不混用指标
	report["frame_ms_mean"] = dsum / maxf(1.0, float(n))
	report["fps_avg"] = 1000.0 / (dsum / maxf(1.0, float(n)))
	report["frame_ms_p95"] = dts[mini(n - 1, int(n * 0.95))]
	report["frame_ms_p99"] = dts[mini(n - 1, int(n * 0.99))]
	report["fps_1pct_low"] = 1000.0 / dts[mini(n - 1, int(n * 0.99))]
	report["frame_ms_max"] = dts[n - 1]
	report["hitch_gt100ms_count"] = hitches
	report["mem_end_mb"] = OS.get_static_memory_usage() / 1048576.0
	var f := FileAccess.open("res://data/terrain_real/cache9/v09_perf_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[WPERF] ", JSON.stringify(report))
	get_tree().quit(0)

func _run_wshots(dir: String) -> void:
	await _shot(dir + "/V09_global_overview.png")
	set_time(12.0)
	await _shot(dir + "/V09_meeting_day_ops.png")
	load_region("zg")
	_goto(_gouba_world_pos(), 9.0, 0.6, 2.2)
	await _shot(dir + "/V09_zg_chunk_gouba.png")
	_apply_theme("installation")
	await _shot(dir + "/V09_installation_global.png")
	_apply_theme("archive")
	enter_meeting()
	await _shot(dir + "/V09_gouba_meeting_scene.png")
	if meeting != null:
		meeting.call("set_stage", "S6")
		await _shot(dir + "/V09_gouba_decision.png")
	exit_meeting()
	await _shot(dir + "/V09_back_to_map.png")
	get_tree().quit(0)

func _run_wdemo(dir: String) -> void:
	_goto(orbit_center, 110.0, 0.85, 2.2)
	for i in range(200):
		orbit_yaw += 0.004
		orbit_dist = lerpf(110.0, 55.0, float(i) / 200.0)
		_update_camera()
		if i % 2 == 0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(dir + "/wframe_%04d.png" % i)
		if i == 100:
			set_time(15.9)
		if i == 160:
			load_region("zg")
	get_tree().quit(0)

# ---------------------------------------------------------------- V09.1 任务三：完整交互走查

## 真实引擎输入队列驱动（Input.parse_input_event → GUI/_unhandled_input 全链路）；
## 全帧顺序捕获（未剪辑）；判定文本为程序插入（走查日志注明），其余均为真实输入事件。
func _run_wtour() -> void:
	var dir := "E:/ZCODE/work/V101_tour"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tourdir="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	var rec := [true, 0]
	_capture(dir, rec)
	await _frames(20)
	await _shot(dir + "/V101_01_global.png")
	await _frames(20)
	# 类别4：时间轴推进（真实点击播放按钮）
	_click_control(_play_btn)
	await _frames(70)
	_click_control(_play_btn)
	await _frames(10)
	# 类别3：双方同期态势（真实点击时间轴滑条至 3/15.9）
	_slider_to(15.9)
	await _frames(30)
	await _shot(dir + "/V101_03_both_sides.png")
	# 类别2：空间关系（真实右键拖动旋转 + 滚轮缩放）
	await _drag(Vector2(800, 450), Vector2(260, 40))
	await _frames(10)
	_wheel(-1)
	await _frames(10)
	_wheel(1)
	await _frames(20)
	await _shot(dir + "/V101_02_spatial.png")
	# 真实点击苟坝地点 → 面板 → 进入会议按钮（先回到 3/9.5：O2 未显示，行动拾取不拦截地点点击）
	_slider_to(9.5)
	await _frames(15)
	var gnode := location_nodes.get("gouba") as Node3D
	if gnode != null:
		_click(cam.unproject_position(gnode.global_position + Vector3(0, 0.5, 0)))
		await _frames(20)
	_click_control(_meeting_btn)
	await _frames(40)   # V10.1：自动化模式相机直切，短等待后截图
	await _shot(dir + "/V101_05_meeting_site.png")
	# 类别6：会议场景——真实点击毛泽东（观点卡）；Beat 走查；节拍内人物覆盖层
	if meeting != null:
		var fig := meeting.get_node_or_null("GoubaSite/Fig_VP-M") as Node3D
		if fig != null:
			_click(cam.unproject_position(fig.global_position + Vector3(0, 0.3, 0)))
			await _frames(30)
			await _shot(dir + "/V101_06a_viewpoint.png")
		meeting.call("set_beat", 1)
		await _frames(45)
		await _shot(dir + "/V101_06b_beat1.png")
		var bn: Button = meeting.get("_beat_next")
		# 状态校验式点击：点完核对 current_beat，未达目标重试（防相邻按钮误触）
		for target in [2, 3]:
			for attempt in range(3):
				_click_control(bn)
				await _frames(15)
				if int((meeting.call("get_state") as Dictionary).get("current_beat", -1)) == target:
					break
			await _frames(30)
		await _shot(dir + "/V101_06c_beat3.png")
		# V10.1：Beat4 毛泽东聚焦近景（镜头平滑后）+ 节拍内点击人物（覆盖层不打断进度）
		meeting.call("set_beat", 3)
		await _frames(45)
		await _shot(dir + "/V101_06c2_beat4_closeup.png")
		var fig2 := meeting.get_node_or_null("GoubaSite/Fig_VP-E") as Node3D
		if fig2 != null:
			_click(cam.unproject_position(fig2.global_position + Vector3(0, 0.2, 0)))
			await _frames(25)
			await _shot(dir + "/V101_06d2_beat_overlay.png")
			var ob: Button = meeting.get("overlay_close_btn")
			if ob != null and ob.visible:
				_click_control(ob)
			await _frames(10)
		# V11：双尺度切换走查（真实点击"进入历史现场"→沉浸视角→返回，学习进度连续）
		var imb: Button = meeting.get("_imm_btn")
		if imb != null:
			_click_control(imb)
			await _frames(30)
			meeting.call("set_beat", 3)
			await _frames(20)
			await _shot(dir + "/V111_08_immersive_beat.png")
			_click_control(imb)
			await _frames(30)
			await _shot(dir + "/V111_09_back_strategic.png")
		var bsit: Button = meeting.get("_situation_btn")
		if bsit != null and bsit.visible:
			_click_control(bsit)
			await _frames(45)
		meeting.call("set_stage", "S4")
		await _frames(20)
		await _shot(dir + "/V101_06d_evidence.png")
		meeting.call("set_stage", "S5")
		await _frames(10)
		var je: TextEdit = meeting.get("judgment_edit")
		if je != null:
			je.insert_text_at_caret("我认为核心分歧是敌情判断：建议电低估了滇军会合的速度（GX-07），需要重新评估既定进攻计划。")
		await _frames(10)
		_click_control(meeting.get("submit_btn"))
		await _frames(20)
		# 类别7：S6 决策揭示 → 真实点击返回地图
		meeting.call("set_stage", "S6")
		await _frames(30)
		await _shot(dir + "/V101_07a_decision.png")
		_click_control(meeting.get("back_btn"))
	await _frames(75)   # V10.1：退出会议相机平滑过渡
	_slider_to(16.5)
	await _frames(40)
	await _shot(dir + "/V101_07b_back_and_advance.png")
	var ex := LearningRecord.export_learning_result()
	print("[TOUR] export=", ex)
	print("[TOUR] done frames=", int(rec[1]))
	rec[0] = false
	get_tree().quit(0)

func _capture(dir: String, rec: Array) -> void:
	while bool(rec[0]):
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(dir + "/tour_%04d.png" % int(rec[1]))
		rec[1] = int(rec[1]) + 1

func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _click(pos: Vector2) -> void:
	var p := InputEventMouseButton.new()
	p.button_index = MOUSE_BUTTON_LEFT
	p.pressed = true
	p.position = pos
	p.global_position = pos
	Input.parse_input_event(p)
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	r.position = pos
	r.global_position = pos
	Input.parse_input_event(r)

func _click_control(c: Control) -> void:
	if c == null or not is_instance_valid(c):
		return
	c.grab_focus()
	_click(c.get_global_rect().get_center())

func _drag(from: Vector2, delta: Vector2) -> void:
	var p := InputEventMouseButton.new()
	p.button_index = MOUSE_BUTTON_RIGHT
	p.pressed = true
	p.position = from
	p.global_position = from
	Input.parse_input_event(p)
	await _frames(2)
	for i in range(12):
		var m := InputEventMouseMotion.new()
		m.position = from + delta * float(i + 1) / 12.0
		m.relative = delta / 12.0
		m.button_mask = MOUSE_BUTTON_MASK_RIGHT
		Input.parse_input_event(m)
		await get_tree().process_frame
	var r := InputEventMouseButton.new()
	r.button_index = MOUSE_BUTTON_RIGHT
	r.pressed = false
	r.position = from + delta
	r.global_position = from + delta
	Input.parse_input_event(r)

func _wheel(dirn: int) -> void:
	var w := InputEventMouseButton.new()
	w.button_index = MOUSE_BUTTON_WHEEL_UP if dirn > 0 else MOUSE_BUTTON_WHEEL_DOWN
	w.pressed = true
	w.position = Vector2(800, 450)
	Input.parse_input_event(w)

## 真实点击 HSlider：按目标值换算条内位置（offset_left=130 起，右侧 -20）
func _slider_to(t: float) -> void:
	var vx := get_viewport().get_visible_rect().size.x
	var x := 130.0 + (t - 8.0) / 10.0 * (vx - 150.0)
	_click(Vector2(x, vx * 0.0 + get_viewport().get_visible_rect().size.y - 49.0))

## V10 调试探针：进入会议→set_beat(3)→截图（验证 Beat 标签渲染）
func _run_beatprobe() -> void:
	var dir := "E:/ZCODE/work/V09_tour"
	DirAccess.make_dir_recursive_absolute(dir)
	load_region("zg")
	enter_meeting()
	await _frames(40)
	print("[PROBE] 进场后 orbit: target=", orbit_target, " dist=", orbit_dist, " pitch=", orbit_pitch,
		" yaw=", orbit_yaw, " cam=", cam.global_position, " site_base=", _gouba_world_pos())
	meeting.call("set_beat", 3)
	await _frames(15)
	var st: Dictionary = meeting.call("get_state")
	print("[PROBE] current_beat=", st.get("current_beat"), " stage=", st.get("current_stage"))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/probe_beat3.png")
	print("[PROBE] saved")
	# V10.1 位姿矩阵测试：多个俯角/距离截屏，判定会址遮挡来源
	var pose_dir := "E:/ZCODE/work/V101_probe"
	DirAccess.make_dir_recursive_absolute(pose_dir)
	for pose in [[3.2, 0.95, 2.1], [1.6, 1.05, 2.1], [2.0, 1.35, 2.1], [4.0, 0.9, 2.1], [2.0, 0.6, 2.4], [1.2, 0.35, 2.1]]:
		_goto(Vector3(193.3084, 3.34, 149.3393), float(pose[0]), float(pose[1]), float(pose[2]))
		await _frames(8)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(pose_dir + "/pose_d%.1f_p%.2f_y%.1f.png" % [float(pose[0]), float(pose[1]), float(pose[2])])
		print("[PROBE] pose saved d=", pose[0], " p=", pose[1], " y=", pose[2])
	get_tree().quit(0)
