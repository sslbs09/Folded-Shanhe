extends Node3D
## real_terrain.gd —— V07/阶段C：真实赤水河谷 3D 地形样板
##
## 数据源：AWS Terrain Tiles（Mapzen terrarium）公开 DEM，zoom 12，
## 范围 105.85–106.45E / 27.65–28.35N（仁怀—习水—古蔺核心区，约 55km×86km）。
## 瓦片 PNG 在 data/terrain_real/tiles/，elev_m = (R*256 + G + B/256) - 32768。
## 本脚本在 Godot 内拼接高程、构建 mesh（等比例米制；垂直夸张可调并标注），
## 渡口按乡镇级近似经纬定位（林滩无核准坐标——不放置，显式显示“待核”）。
## 运行：Godot --path <工程> res://scenes/prototype/terrain_real.tscn

const TILES_DIR := "res://data/terrain_real/tiles/"
const META_PATH := "res://data/terrain_real/chishui_dem_meta.json"
const GRID := 150            # mesh 采样格数（单边）
const V_EXAG := 3.0          # 垂直夸张倍数（真实高程×3；必须在标注中说明）
const UNITS_PER_PX := 0.0337  # 水平比例：1 单位 = 1km（zoom12 每像素约33.7m）
const M_TO_UNIT := 0.001      # 高程：米 → 单位（1单位=1km）

var meta: Dictionary = {}
var dem_w := 0
var dem_h := 0
var dem: Image                      # 拼接后的 terrarium RGB 大图
var mesh_root: Node3D
var cam: Camera3D
var orbit_yaw := 1.75
var orbit_pitch := 1.08
var orbit_dist := 38.0
var orbit_center := Vector3.ZERO
var info_label: Label
var focus_label: Label
var dem_min_m := 1000000
var dem_max_m := -1000000

func _ready() -> void:
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f == null:
		add_child(_flat_label("缺少 " + META_PATH))
		return
	meta = JSON.parse_string(f.get_as_text())
	if _stitch_dem() == false:
		return
	_build_mesh()
	_build_markers()
	_build_camera_and_ui()
	orbit_center = Vector3(dem_w * UNITS_PER_PX * 0.5, 2.0, dem_h * UNITS_PER_PX * 0.5)
	orbit_dist = 70.0
	_update_camera()

# ---------------------------------------------------------------- DEM 拼接

func _stitch_dem() -> bool:
	var cols := int(meta.get("tile_cols", 0))
	var rows := int(meta.get("tile_rows", 0))
	var px := int(meta.get("tile_px", 256))
	if cols <= 0 or rows <= 0:
		add_child(_flat_label("元数据瓦片参数缺失"))
		return false
	dem_w = cols * px
	dem_h = rows * px
	dem = Image.create(dem_w, dem_h, false, Image.FORMAT_RGB8)
	var dir := DirAccess.open(TILES_DIR)
	if dir == null:
		add_child(_flat_label("瓦片目录缺失 " + TILES_DIR))
		return false
	# 元数据 bbox ↔ 瓦片网格：由经纬度反推网格起点的正确对应
	var x0 := _lon_to_tile(float(meta.get("bbox_west", 105.85)))
	var y0 := _lat_to_tile(float(meta.get("bbox_north", 28.35)))
	var loaded := 0
	for ty in range(y0, y0 + rows):
		for tx in range(x0, x0 + cols):
			var path := TILES_DIR + "tile_%d_%d.png" % [tx, ty]
			if not FileAccess.file_exists(path):
				continue
			var img := Image.new()
			var err := img.load(ProjectSettings.globalize_path(path))
			if err != OK or img.get_width() != px:
				continue
			var dst_x := (tx - x0) * px
			var dst_y := (ty - y0) * px
			var rect := Rect2i(dst_x, dst_y, px, px)
			dem.blit_rect(img, Rect2i(0, 0, px, px), rect.position)
			loaded += 1
	if loaded < cols * rows:
		info("警告：瓦片加载 %d/%d" % [loaded, cols * rows])
	return loaded > 0

func _lon_to_tile(lon: float) -> int:
	return int((lon + 180.0) / 360.0 * float(1 << int(meta.get("zoom", 12))))

func _lat_to_tile(lat: float) -> int:
	var la := deg_to_rad(lat)
	return int((1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * float(1 << int(meta.get("zoom", 12))))

## 经纬度 → 高程米（精确墨卡托像素反算，避免纬度近似错位）
func elev_at_lonlat(lon: float, lat: float) -> float:
	var p := _lonlat_to_pxpy(lon, lat)
	var c := dem.get_pixel(clampi(int(p.x), 0, dem_w - 1), clampi(int(p.y), 0, dem_h - 1))
	return (c.r8 * 256 + c.g8 + c.b8 / 256.0) - 32768.0

func _lonlat_to_pxpy(lon: float, lat: float) -> Vector2:
	var n := float(1 << int(meta.get("zoom", 12)))
	var gx := (lon + 180.0) / 360.0 * n * 256.0
	var la := deg_to_rad(lat)
	var gy := (1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * n * 256.0
	var x0 := float(_lon_to_tile(float(meta.get("bbox_west", 105.85)))) * 256.0
	var y0 := float(_lat_to_tile(float(meta.get("bbox_north", 28.35)))) * 256.0
	return Vector2(gx - x0, gy - y0)

## 经纬度 → 场景局部坐标（与 _build_mesh 的映射一致）
func lonlat_to_local(lon: float, lat: float) -> Vector3:
	var west := float(meta.get("bbox_west", 105.85))
	var north := float(meta.get("bbox_north", 28.35))
	var u := (lon - west) / (float(meta.get("bbox_east", 106.45)) - west)   # 0..1
	var v := (north - lat) / (north - float(meta.get("bbox_south", 27.65))) # 0..1
	var x := u * dem_w * UNITS_PER_PX
	var z := v * dem_h * UNITS_PER_PX
	var h := elev_at_lonlat(lon, lat)
	return Vector3(x, h * V_EXAG * M_TO_UNIT, z)

# ---------------------------------------------------------------- Mesh

func _height_at_pixel(px: int, py: int) -> float:
	var c := dem.get_pixel(clampi(px, 0, dem_w - 1), clampi(py, 0, dem_h - 1))
	return (c.r8 * 256 + c.g8 + c.b8 / 256.0) - 32768.0

func _build_mesh() -> void:
	mesh_root = Node3D.new()
	mesh_root.name = "RealTerrain"
	add_child(mesh_root)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(35), 0)
	sun.light_energy = 1.5
	add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.06, 0.08)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.55, 0.6)
	e.ambient_light_energy = 0.7
	env.environment = e
	add_child(env)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var west := float(meta.get("bbox_west", 105.85))
	var north := float(meta.get("bbox_north", 28.35))
	var span_x := (float(meta.get("bbox_east", 106.45)) - west)
	var span_z := (north - float(meta.get("bbox_south", 27.65)))
	var step := 1.0 / float(GRID)
	for gz in range(GRID):
		for gx in range(GRID):
			var p00 := _vertex(gx, gz, step, span_x, span_z, north, west)
			var p10 := _vertex(gx + 1, gz, step, span_x, span_z, north, west)
			var p01 := _vertex(gx, gz + 1, step, span_x, span_z, north, west)
			var p11 := _vertex(gx + 1, gz + 1, step, span_x, span_z, north, west)
			_quad(st, p00, p10, p01, p11)
	st.generate_normals()
	var mesh := st.commit()

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.55, 0.42)
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mesh_root.add_child(mi)

func _vertex(gx: int, gz: int, step: float, span_x: float, span_z: float, north: float, west: float) -> Dictionary:
	var u: float = minf(gx * step, 1.0)
	var v: float = minf(gz * step, 1.0)
	var lon: float = west + u * span_x
	var lat: float = north - v * span_z
	var h := elev_at_lonlat(lon, lat)
	dem_min_m = mini(int(dem_min_m), int(h))
	dem_max_m = maxi(dem_max_m, int(h))
	return {"pos": Vector3(u * dem_w * UNITS_PER_PX, h * V_EXAG * M_TO_UNIT, v * dem_h * UNITS_PER_PX),
		"h": h, "u": u, "v": v}

func _quad(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary, d: Dictionary) -> void:
	var pa: Vector3 = a["pos"]; var pb: Vector3 = b["pos"]
	var pc: Vector3 = c["pos"]; var pd: Vector3 = d["pos"]
	var na := _shade(a); var nb := _shade(b); var nc := _shade(c); var nd := _shade(d)
	_t(st, pa, pb, pd, na, nb, nd, a, b, d)
	_t(st, pa, pd, pc, na, nd, nc, a, d, c)

func _shade(v: Dictionary) -> Color:
	# 按高程分层设色（示意性地形色，非植被/地物）
	var h: float = v["h"]
	var c := Color(0.42, 0.50, 0.33)          # 河谷低地
	if h > 500.0: c = Color(0.52, 0.52, 0.36)
	if h > 800.0: c = Color(0.55, 0.50, 0.40)
	if h > 1100.0: c = Color(0.62, 0.58, 0.50)
	if h > 1400.0: c = Color(0.68, 0.66, 0.60)
	return c

func _t(st: SurfaceTool, pa: Vector3, pb: Vector3, pc: Vector3, ca: Color, cb: Color, cc: Color, a: Dictionary, b: Dictionary, c: Dictionary) -> void:
	st.set_color(ca); st.set_uv(Vector2(a["u"], a["v"])); st.add_vertex(pa)
	st.set_color(cb); st.set_uv(Vector2(b["u"], b["v"])); st.add_vertex(pb)
	st.set_color(cc); st.set_uv(Vector2(c["u"], c["v"])); st.add_vertex(pc)

# ---------------------------------------------------------------- 渡口

func _build_markers() -> void:
	for cr in meta.get("crossings_town_level", []):
		var pos := lonlat_to_local(float(cr.get("lon", 0)), float(cr.get("lat", 0)))
		var holder := Node3D.new()
		holder.name = "Real_" + str(cr.get("id", ""))
		holder.position = pos
		mesh_root.add_child(holder)
		var pin := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.06
		cyl.height = 0.5
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.85, 0.62, 0.18)
		pm.emission_enabled = true
		pm.emission = Color(0.5, 0.35, 0.1)
		pin.material_override = pm
		pin.position.y = 0.25
		holder.add_child(pin)
		var area := Area3D.new()
		area.collision_layer = 2
		area.collision_mask = 0
		var acs := CollisionShape3D.new()
		var acyl := CylinderShape3D.new()
		acyl.radius = 0.6
		acyl.height = 1.2
		acs.shape = acyl
		acs.position.y = 0.4
		area.add_child(acs)
		holder.add_child(area)
		var label := Label3D.new()
		label.text = str(cr.get("name", "")) + "（乡镇级近似，待核）"
		if Fonts.get_font() != null:
			label.font = Fonts.get_font()
		label.font_size = 26
		label.pixel_size = 0.012
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 0.62
		holder.add_child(label)
	# 林滩：无核准坐标——显式待核占位
	var pending: Array = meta.get("pending", [])
	if pending.size() > 0:
		var p0: Dictionary = pending[0]
		var lb := Label3D.new()
		lb.text = str(p0.get("name", "")) + "：" + str(p0.get("reason", ""))
		if Fonts.get_font() != null:
			lb.font = Fonts.get_font()
		lb.font_size = 20
		lb.pixel_size = 0.012
		lb.modulate = Color(0.9, 0.75, 0.5)
		lb.position = Vector3(6, 1.2, -4)
		mesh_root.add_child(lb)

# ---------------------------------------------------------------- 相机与UI

func _build_camera_and_ui() -> void:
	cam = Camera3D.new()
	add_child(cam)
	cam.make_current()
	_update_camera()

	info_label = Label.new()
	info_label.text = ("真实赤水河谷 DEM 样板 ｜ 数据源：%s\n范围 105.85–106.45E / 27.65–28.35N（约55×86km）｜ 垂直夸张 ×%.1f（已标注）\n"
		+ "水平比例 1单位=1km ｜ 高程 %d—%d m ｜ 滚轮缩放 右键拖动旋转\n"
		+ "渡口坐标为乡镇级近似、待审图核准；林滩无核准坐标（显式待核）") % [
		str(meta.get("source", "")), V_EXAG,
		dem_min_m, dem_max_m]
	if Fonts.get_font() != null:
		info_label.add_theme_font_override("font", Fonts.get_font())
	info_label.add_theme_font_size_override("font_size", 14)
	info_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78))
	info_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	info_label.position = Vector2(14, 12)
	add_child(info_label)

	focus_label = Label.new()
	focus_label.text = "点击渡口标记：定位并显示来源"
	if Fonts.get_font() != null:
		focus_label.add_theme_font_override("font", Fonts.get_font())
	focus_label.add_theme_font_size_override("font_size", 16)
	focus_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	focus_label.position = Vector2(14, -46)
	add_child(focus_label)

func _update_camera() -> void:
	var cp := Vector3(
		orbit_center.x + orbit_dist * cos(orbit_yaw) * cos(orbit_pitch),
		orbit_center.y + orbit_dist * sin(orbit_pitch),
		orbit_center.z + orbit_dist * sin(orbit_yaw) * cos(orbit_pitch))
	cam.global_transform = Transform3D(Basis.looking_at(orbit_center - cp, Vector3.UP), cp)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		orbit_yaw += event.relative.x * 0.005
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.15, 1.4)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_dist = maxf(15.0, orbit_dist * 0.9)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_dist = minf(400.0, orbit_dist * 1.1)
			_update_camera()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_pick(event.position)

func _pick(screen_pos: Vector2) -> void:
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var prm := PhysicsRayQueryParameters3D.create(from, from + dir * 500.0, 2)
	prm.collide_with_areas = true
	prm.collide_with_bodies = false
	var h := get_world_3d().direct_space_state.intersect_ray(prm)
	if h.has("collider"):
		var n := (h["collider"] as Node).name
		if n.begins_with("Real_"):
			focus_label.text = "定位：%s ｜ 依据：%s" % [n.substr(5), "见 chishui_dem_meta.json crossings_town_level"]

# ---------------------------------------------------------------- 辅助

func info(s: String) -> void:
	print("[REALTERRAIN] ", s)

func _flat_label(s: String) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_size_override("font_size", 22)
	return l
