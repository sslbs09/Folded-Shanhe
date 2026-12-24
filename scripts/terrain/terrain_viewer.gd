class_name TerrainViewer
extends Node3D
## TerrainViewer —— 桌 A 二维地图 → 桌 B 三维地形
##
## V17：保留 V0.2 的“对折 → 展开 → 飞向展示台 → 隆起”演出，
## 但数据源改为 GeoData（V09 地点/行动 + 真实 DEM）：
##   - 桌 A 纹理由 FieldMapPainter 实时绘制到 SubViewport，随章节/时间/关注地点更新；
##   - 桌 B 地形由 TerrainField 按同一 bbox 采样 DEM，地点 u/v 与纸图完全一致；
##   - 教师改变关注地点时，纸图与地形一起切到同一视野，不再出现“两张不相关的地图”。

signal map_inspect_opened()
signal map_inspect_closed()
signal unfold_started()
signal unfold_finished()
signal place_focused(place_id: String)
## V19：展开分阶段信号，供声音/灯光/主控接线。phase ∈
## paper_takeoff / paper_in_flight / paper_landed / terrain_growing /
## rivers_appear / labels_appear / terrain_complete / fold_back
signal unfold_phase(phase: String)

enum State { FOLDED, UNFOLDING, REVEALING, INTERACTIVE, FOLDING }

const SCALE_MIN := 0.85
const SCALE_MAX := 1.45
const MAP_RENDER_SIZE := Vector2i(1400, 972)
const DEFAULT_LAYERS := ["terrain", "red_ops", "kmt_ops", "battle_sites"]
const LABEL_IDS := ["gouba", "dagu_xinchang", "lubanchang", "maotai", "tucheng", "zunyi_site", "zhaxi", "erlangtan", "taipingdu", "jiuxikou"]
## 宽视野（全域/复盘，跨度 > 150 km）只标这些关键地名，其余地点只留圆点，避免 10 个标签挤成一团
const WIDE_KEY_LABELS := ["gouba", "zunyi_site", "zhaxi", "tucheng", "taipingdu", "lubanchang"]
const WIDE_SPAN_KM := 150.0
const DESK_PAPER_SCALE := 0.72   # 桌 A 纸图缩到桌面内，避免铺出桌沿
const PAPER_W := 2.35            # 与 1400×972 纹理同比例（约 1.44），避免纸面拉伸
const PAPER_H := 1.63

var state: int = State.FOLDED
var geo: Node
var field: TerrainField
var bbox: Array = [104.6, 26.8, 107.3, 29.0]

var terrain_root: Node3D
var terrain_mesh: MeshInstance3D
var water_mesh: MeshInstance3D
var skirt_mesh: MeshInstance3D
var tray_root: Node3D
var military_root: Node3D
var province_root: Node3D
var _provinces_loaded := false
var _provinces_data: Array = []
var terrain_mat: ShaderMaterial
var water_mat: StandardMaterial3D
var paper_root: Node3D
var panel_north: MeshInstance3D
var panel_south: MeshInstance3D
var paper_mat: StandardMaterial3D
var paper_area: CallbackInteractable
var markers_root: Node3D
var markers: Dictionary = {}
var beacons: Dictionary = {}
var labels: Dictionary = {}
var highlight_id := ""
var note_label: Label3D
var quality_name := "medium"

var map_viewport: SubViewport
var map_painter: FieldMapPainter
var map_texture: ViewportTexture

var _desk_anchor: Node3D
var _display_anchor: Node3D
var _active_tween: Tween
var _current_state: Dictionary = {}
var _pending_focus := ""
var _label_layer: CanvasLayer
var _place_labels: Control
var _inspect_layer: CanvasLayer
var _inspect_panel: Control

func _ready() -> void:
	_label_layer = CanvasLayer.new()
	_label_layer.name = "PlaceLabelLayer"
	_label_layer.layer = 6
	add_child(_label_layer)
	_place_labels = preload("res://scripts/terrain/place_label_layer.gd").new()
	_place_labels.name = "PlaceLabels"
	_label_layer.add_child(_place_labels)
	_inspect_layer = CanvasLayer.new()
	_inspect_layer.name = "MapInspectLayer"
	_inspect_layer.layer = 100
	add_child(_inspect_layer)
	_inspect_panel = preload("res://scripts/map/map_reader_panel.gd").new()
	_inspect_panel.name = "MapInspect"
	_inspect_layer.add_child(_inspect_panel)
	_inspect_panel.connect("closed", func(): map_inspect_closed.emit())
	set_process_unhandled_input(true)

func _unhandled_input(ev: InputEvent) -> void:
	if _inspect_panel == null or not _inspect_panel.visible:
		return
	if ev is InputEventKey and (ev as InputEventKey).pressed:
		var kc := (ev as InputEventKey).keycode
		if kc == KEY_ESCAPE or kc == KEY_E:
			_inspect_panel.call("close")
			get_viewport().set_input_as_handled()

func open_map_inspect() -> void:
	if _inspect_panel != null and map_texture != null:
		_inspect_panel.call("open", map_texture, _current_state)
		map_inspect_opened.emit()

func is_map_inspecting() -> bool:
	return _inspect_panel != null and _inspect_panel.visible

func close_map_inspect() -> void:
	if _inspect_panel != null:
		_inspect_panel.call("close")

func _process(_dt: float) -> void:
	_update_place_labels()

func _is_xr() -> bool:
	## 注意：桌面端也可能注册了 OpenXR 接口（primary_interface != null），
	## 真正判断“正在用 XR 渲染”要看 Viewport.use_xr。
	return get_viewport() != null and get_viewport().use_xr


## 九溪口是二渡的渡口；一渡阶段只在底图上保留地理点，不提前放名字。
## 二维在 N1/N2 已这样处理，三维屏幕图注必须同口径。
func _label_allowed(pid: String) -> bool:
	var chapter := str(_current_state.get("chapter_id", ""))
	return not (pid == "jiuxikou" and chapter in ["N1_zunyi", "N2_tucheng"])


func _update_place_labels() -> void:
	if _place_labels == null:
		return
	if _is_xr():
		_place_labels.call("set_items", [])
		return
	var cam := get_viewport().get_camera_3d()
	var items: Array = []
	var vs := get_viewport().get_visible_rect().size
	if cam != null and is_interactive() and terrain_root != null and terrain_root.is_visible_in_tree() \
			and cam.global_position.distance_to(terrain_root.global_position) < 5.2:
		for pid in markers:
			if not labels.has(pid) or not _label_allowed(pid):
				continue
			var holder: Node3D = markers[pid]
			var text := (labels[pid] as Label3D).text
			if text == "":
				text = pid
			var wp: Vector3 = holder.global_position + Vector3(0, 0.055, 0)
			if cam.is_position_behind(wp):
				continue
			var sp := cam.unproject_position(wp)
			if sp.x < -40 or sp.y < -40 or sp.x > vs.x + 40 or sp.y > vs.y + 40:
				continue
			var wide := field != null and field.span_km > WIDE_SPAN_KM
			if wide and not WIDE_KEY_LABELS.has(pid):
				# 宽视野：非关键地点只留圆点，不写字
				items.append({"anchor": sp, "text": "", "focused": pid == highlight_id})
			else:
				items.append({"anchor": sp, "text": text, "focused": pid == highlight_id})
		# 省名大字（淡棕水印）：与地名同一屏幕层，参与自动避让（地名优先，省名让位）
		if field != null:
			_load_provinces_data()
			for pv in _provinces_data:
				var prov: Dictionary = pv
				var pname := str(prov.get("name", ""))
				var at: Array = PROV_LABEL_AT.get(pname, prov.get("label_at", [])) as Array
				if at.size() < 2:
					continue
				var uv: Vector2 = geo.call("project", float(at[0]), float(at[1]), bbox)
				# 省名落点必须真的在模型范围内（留一点边）：放不下就不画，绝不飘到墙上
				if uv.x < 0.08 or uv.x > 0.92 or uv.y < 0.12 or uv.y > 0.88:
					continue
				var pwp := field.local_pos(uv.x, uv.y)
				var gw: Vector3 = terrain_root.global_transform * pwp
				if cam.is_position_behind(gw):
					continue
				var psp := cam.unproject_position(gw)
				if psp.x < -40 or psp.y < -40 or psp.x > vs.x + 40 or psp.y > vs.y + 40:
					continue
				items.append({"anchor": psp, "text": _spaced_name(pname), "focused": false, "province": true})
	_place_labels.call("set_items", items)

func setup(desk_anchor: Node3D, display_anchor: Node3D) -> void:
	_desk_anchor = desk_anchor
	_display_anchor = display_anchor

func configure_geo(p_geo: Node) -> void:
	geo = p_geo

func build(_map_tex: Texture2D = null) -> void:
	if geo == null:
		geo = GeoData
	_build_map_viewport()
	_rebuild_field(bbox)
	_build_paper()
	_build_terrain()
	_build_markers()
	if _desk_anchor != null:
		paper_root.global_transform = _desk_anchor.global_transform
	paper_root.scale = Vector3(DESK_PAPER_SCALE, 1.0, DESK_PAPER_SCALE)
	paper_root.visible = true
	# V19：不再用整体 y 缩放做假隆起；地形网格始终是同一套顶点，生长由着色器 growth 驱动
	terrain_root.visible = false
	terrain_root.scale = Vector3.ONE
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("growth", 0.0)
		terrain_mat.set_shader_parameter("paper_mix", 1.0)
	_build_note()

# ---------------------------------------------------------------- 桌 A 实时地图

func _build_map_viewport() -> void:
	map_viewport = SubViewport.new()
	map_viewport.name = "TableAMapViewport"
	map_viewport.size = MAP_RENDER_SIZE
	map_viewport.disable_3d = true
	map_viewport.transparent_bg = false
	map_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	map_viewport.gui_disable_input = true
	add_child(map_viewport)
	map_painter = FieldMapPainter.new()
	map_painter.name = "TableAMap"
	map_painter.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_viewport.add_child(map_painter)
	map_painter.set_overview(true)
	_current_state = geo.call("map_access", {"chapter_id": "N1_zunyi", "layers": ["terrain"]})
	map_painter.set_view(geo.global_bbox if geo != null else bbox, "", 8.0, "N1_zunyi", ["terrain"], "global")
	map_painter.set_access_state(_current_state)
	map_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	map_texture = map_viewport.get_texture()

## 教师/学生状态 → 同一视野、同一时间门控
func apply_teaching_state(s: Dictionary) -> void:
	# Always close before changing chapter/date/mode; reopening begins with a full-page fit.
	close_map_inspect()
	s = geo.call("map_access", s)
	_current_state = s.duplicate(true)
	var new_bbox: Array = geo.call("bbox_for_state", s)
	var focus := str(s.get("focus_location", ""))
	var t := float(s.get("time_sort", 10.2))
	var chapter := str(s.get("chapter_id", "N4_gouba"))
	var layers: Array = s.get("layers", DEFAULT_LAYERS) as Array
	var scope := str(s.get("map_scope", ""))
	if scope == "":
		scope = "global" if focus == "" else "event"
	_pending_focus = focus
	if not _same_bbox(new_bbox):
		_rebuild_field(new_bbox)
	if map_painter != null:
		# 桌 A 始终保留全域地理视野；日期与信息仍遵守同一课程门禁。
		# 桌 B 的三维地形仍按事件视野展开，保证沙盘细节。
		var paper_bbox: Array = geo.global_bbox
		map_painter.set_overview(true)
		map_painter.set_view(paper_bbox, focus, t, chapter, layers, "global")
		map_painter.set_access_state(s)
		map_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rebuild_military()
	var mode := str(s.get("map_mode", "paper_2d"))
	if mode == "terrain_3d":
		if can_unfold():
			start_unfold(bool(s.get("fast", false)))
		elif is_interactive():
			_apply_focus()
	else:
		if not can_unfold():
			fold_back(true)
		else:
			_apply_focus()
	print("[MAP] bbox=", bbox, " focus=", focus, " t=%.2f" % t,
		" layer=", str(geo.call("relief_for", bbox).get("id", "?")), " mode=", mode)

func _same_bbox(b: Array) -> bool:
	if b.size() < 4:
		return false
	for i in 4:
		if absf(float(b[i]) - float(bbox[i])) > 0.00001:
			return false
	return true

func _rebuild_field(new_bbox: Array) -> void:
	bbox = new_bbox.duplicate()
	var t0 := Time.get_ticks_msec()
	field = TerrainField.new()
	var qg: Vector2i = TerrainField.QUALITY_GRID.get(quality_name, TerrainField.QUALITY_GRID["medium"])
	field.set_quality(quality_name)
	field.setup(geo, bbox, qg.x, qg.y)
	if terrain_mesh != null:
		terrain_mesh.mesh = field.build_mesh()
		water_mesh.mesh = field.build_water_mesh()
		skirt_mesh.mesh = field.build_skirt_mesh()
		_build_tray()
		_apply_terrain_elevation_uniforms()
		_rebuild_provinces()
		_rebuild_military()
	print("[MAP] field rebuilt %d ms bbox=%s grid=%dx%d" % [
		Time.get_ticks_msec() - t0, str(bbox), qg.x, qg.y])
	if note_label != null:
		note_label.text = field.note()
	if markers_root != null:
		_build_markers()
		_apply_marker_state()

func _build_note() -> void:
	note_label = Label3D.new()
	note_label.name = "FieldNote"
	note_label.text = field.note() if field != null else ""
	note_label.font_size = 22
	note_label.pixel_size = 0.00042
	note_label.modulate = Color(0.90, 0.84, 0.68)
	note_label.outline_size = 6
	note_label.outline_modulate = Color(0.08, 0.07, 0.05, 0.8)
	note_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	note_label.position = Vector3(0, 0.06, 1.02)
	add_child(note_label)

# ---------------------------------------------------------------- 纸质地图

func _paper_half_mesh(u_min: float, u_max: float, v_min: float, v_max: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := (u_min - 0.5) * PAPER_W
	var x1 := (u_max - 0.5) * PAPER_W
	var z0 := (v_min - 0.5) * PAPER_H
	var z1 := (v_max - 0.5) * PAPER_H
	var up := Vector3.UP
	var pts := [
		[Vector3(x0, 0, z0), Vector2(u_min, v_min)],
		[Vector3(x1, 0, z0), Vector2(u_max, v_min)],
		[Vector3(x1, 0, z1), Vector2(u_max, v_max)],
		[Vector3(x0, 0, z1), Vector2(u_min, v_max)],
	]
	_tri_paper(st, pts[0], pts[1], pts[2], up)
	_tri_paper(st, pts[0], pts[2], pts[3], up)
	return st.commit()

func _tri_paper(st: SurfaceTool, a: Array, b: Array, c: Array, n: Vector3) -> void:
	st.set_normal(n); st.set_uv(a[1]); st.add_vertex(a[0])
	st.set_normal(n); st.set_uv(b[1]); st.add_vertex(b[0])
	st.set_normal(n); st.set_uv(c[1]); st.add_vertex(c[0])

func _build_paper() -> void:
	paper_root = Node3D.new()
	paper_root.name = "PaperMap"
	add_child(paper_root)
	paper_mat = StandardMaterial3D.new()
	paper_mat.albedo_texture = map_texture
	paper_mat.albedo_color = Color(0.72, 0.71, 0.68, 1)
	paper_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paper_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	paper_mat.roughness = 1.0
	paper_mat.metallic = 0.0
	# V19.1：纸图改为单张完整网格（UV 0—1），不再需要为双半页做 v 轴翻转
	paper_mat.uv1_scale = Vector3(1, 1, 1)
	paper_mat.uv1_offset = Vector3(0, 0, 0)
	panel_north = MeshInstance3D.new()
	panel_north.name = "PanelNorth"
	panel_north.visible = false   # V19.1：纸图改为单张完整图面，避免双半页各取一半 UV 导致半张空白
	paper_root.add_child(panel_north)
	panel_south = MeshInstance3D.new()
	panel_south.name = "PanelSouth"
	panel_south.mesh = _paper_half_mesh(0.0, 1.0, 0.0, 1.0)
	panel_south.material_override = paper_mat
	# 单张纸平铺在桌面；旧版双页各取一半 UV 会让半张图空白，且 6° 抬角会把纸压进桌面
	panel_south.rotation.x = 0.0
	paper_root.add_child(panel_south)
	paper_area = CallbackInteractable.new()
	paper_area.name = "PaperMapArea"
	paper_area.display_name = "历史战役地图"
	paper_area.prompt = "查阅地图"
	paper_area.grabbable = true
	paper_area.collision_layer = 2
	paper_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(PAPER_W + 0.1, 0.16, PAPER_H + 0.08)
	cs.shape = box
	cs.position = Vector3(0, 0.05, 0.0)
	paper_area.add_child(cs)
	paper_area.on_call = func(_actor: Node) -> void:
		open_map_inspect()
	paper_root.add_child(paper_area)

# ---------------------------------------------------------------- 三维地形

func _build_terrain() -> void:
	terrain_root = Node3D.new()
	terrain_root.name = "TerrainModel"
	add_child(terrain_root)
	if _display_anchor != null:
		terrain_root.global_transform = _display_anchor.global_transform
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = load("res://scripts/terrain/terrain_overlay.gdshader")
	terrain_mat.set_shader_parameter("map_tex", map_texture)
	terrain_mat.set_shader_parameter("paper_mix", 1.0)
	terrain_mat.set_shader_parameter("growth", 0.0)
	terrain_mat.set_shader_parameter("flat_y", TerrainField.BASE_Y)
	_apply_terrain_elevation_uniforms()
	terrain_mat.set_shader_parameter("highlight_uv", Vector2(-10, -10))
	terrain_mat.set_shader_parameter("highlight_active", 0.0)
	terrain_mesh = MeshInstance3D.new()
	terrain_mesh.name = "TerrainMesh"
	terrain_mesh.mesh = field.build_mesh()
	terrain_mesh.material_override = terrain_mat
	terrain_root.add_child(terrain_mesh)
	water_mat = StandardMaterial3D.new()
	# 河道：与 2D 平面图 RIVER(0.541,0.722,0.855) 同色板，在白模上是一道浅蓝水线
	water_mat.albedo_color = Color(0.44, 0.63, 0.80, 0.0)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.30
	water_mat.metallic = 0.0
	water_mat.emission_enabled = true
	water_mat.emission = Color(0.18, 0.32, 0.46)
	water_mat.emission_energy_multiplier = 0.22
	water_mesh = MeshInstance3D.new()
	water_mesh.name = "WaterMesh"
	water_mesh.mesh = field.build_water_mesh()
	water_mesh.material_override = water_mat
	terrain_root.add_child(water_mesh)
	skirt_mesh = MeshInstance3D.new()
	skirt_mesh.name = "TerrainSkirt"
	skirt_mesh.mesh = field.build_skirt_mesh()
	var skirt_mat := StandardMaterial3D.new()
	# 切片侧壁：白模基座色（比顶面略深一档的象牙灰），与 2D 纸色 PAPER 同家族
	skirt_mat.albedo_color = Color(0.78, 0.75, 0.69)
	skirt_mat.roughness = 1.0
	skirt_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	skirt_mesh.material_override = skirt_mat
	terrain_root.add_child(skirt_mesh)
	_build_tray()
	province_root = Node3D.new()
	province_root.name = "ProvinceOverlay"
	terrain_root.add_child(province_root)
	_rebuild_provinces()
	military_root = Node3D.new()
	military_root.name = "MilitaryOverlay"
	terrain_root.add_child(military_root)
	_rebuild_military()

func _build_tray() -> void:
	if tray_root != null:
		tray_root.queue_free()
	tray_root = Node3D.new()
	tray_root.name = "TerrainTray"
	terrain_root.add_child(tray_root)
	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.20, 0.15, 0.11)
	base_mat.roughness = 0.95
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.30, 0.22, 0.15)
	wood_mat.roughness = 0.75
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.55, 0.42, 0.20)
	brass_mat.roughness = 0.45
	brass_mat.metallic = 0.65
	var w := field.size_u + 0.06
	var d := field.size_v + 0.06
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.020, d)
	base.mesh = bm
	base.material_override = base_mat
	base.position.y = -0.012
	tray_root.add_child(base)
	# 氧化黄铜包边：让沙盘有实体底座而非悬空面片
	var rim := MeshInstance3D.new()
	var rm0 := BoxMesh.new()
	rm0.size = Vector3(w + 0.01, 0.010, d + 0.01)
	rim.mesh = rm0
	rim.material_override = brass_mat
	rim.position.y = 0.002
	tray_root.add_child(rim)
	var rail_h := 0.016
	var rail_t := 0.022
	for item in [[Vector3(w, rail_h, rail_t), Vector3(0, rail_h * 0.5 - 0.002, -d * 0.5 + rail_t * 0.5)],
			[Vector3(w, rail_h, rail_t), Vector3(0, rail_h * 0.5 - 0.002, d * 0.5 - rail_t * 0.5)],
			[Vector3(rail_t, rail_h, d), Vector3(-w * 0.5 + rail_t * 0.5, rail_h * 0.5 - 0.002, 0)],
			[Vector3(rail_t, rail_h, d), Vector3(w * 0.5 - rail_t * 0.5, rail_h * 0.5 - 0.002, 0)]]:
		var rail := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = item[0]
		rail.mesh = rm
		rail.material_override = wood_mat
		rail.position = item[1]
		tray_root.add_child(rail)

## 把本视野真实高程（米）与等高线间距写入着色器；等高线用真实米数，不伪造分辨率外细节
func _apply_terrain_elevation_uniforms() -> void:
	if terrain_mat == null or field == null:
		return
	terrain_mat.set_shader_parameter("elev_min_m", field.elev_min)
	terrain_mat.set_shader_parameter("elev_max_m", field.elev_max)
	var ci := field.contour_intervals()
	terrain_mat.set_shader_parameter("contour_minor", ci.x)
	terrain_mat.set_shader_parameter("contour_major", ci.y)

## V19 公开：地形质量档（low/medium/high），供画质档位/教师端调用；只改网格密度。
func set_quality(level: String) -> void:
	if not TerrainField.QUALITY_GRID.has(level):
		return
	quality_name = level
	if terrain_mesh != null:
		_rebuild_field(bbox)

## V19 公开：三角形数 / draw call / 生成耗时，供自检与性能测量。
func terrain_stats() -> Dictionary:
	var s := field.stats() if field != null else {}
	var draw_calls := 1
	if water_mesh != null and not water_mesh.mesh.is_empty():
		draw_calls += 1
	if skirt_mesh != null and not skirt_mesh.mesh.is_empty():
		draw_calls += 1
	if military_root != null:
		draw_calls += military_root.get_child_count()
	if province_root != null:
		draw_calls += province_root.get_child_count()
	s["draw_calls"] = draw_calls
	s["state"] = State.keys()[state]
	return s

## 调试/自检：省界层当前子节点数（1 条省线 mesh + N 个省名）与是否可见
func province_debug() -> Array:
	if province_root == null:
		return [0, false]
	return [province_root.get_child_count(), province_root.visible]

# ---------------------------------------------------------------- 地点标记

func _build_markers() -> void:
	if markers_root != null:
		markers_root.queue_free()
	markers.clear()
	beacons.clear()
	labels.clear()
	markers_root = Node3D.new()
	markers_root.name = "PlaceMarkers"
	terrain_root.add_child(markers_root)
	var locs: Array = geo.call("locations_in", bbox)
	for item in locs:
		var p: Dictionary = item
		var pid := str(p.get("location_id", ""))
		var lon := float(p.get("lon", 0.0))
		var lat := float(p.get("lat", 0.0))
		if pid.is_empty() or not bool(geo.call("bbox_contains", bbox, lon, lat, 0.0)):
			continue
		var base: Vector3 = field.local_for_lonlat(lon, lat)
		var holder := Node3D.new()
		holder.name = "Marker_" + pid
		holder.position = base
		markers_root.add_child(holder)
		var pin := MeshInstance3D.new()
		var pin_mesh := CylinderMesh.new()
		pin_mesh.top_radius = 0.010
		pin_mesh.bottom_radius = 0.010
		pin_mesh.height = 0.045
		var pin_mat := StandardMaterial3D.new()
		pin_mat.albedo_color = Color(0.85, 0.65, 0.25)
		pin_mat.emission_enabled = true
		pin_mat.emission = Color(0.55, 0.40, 0.12)
		pin_mat.emission_energy_multiplier = 0.6
		pin.material_override = pin_mat
		pin.position.y = 0.019
		holder.add_child(pin)
		var beacon := MeshInstance3D.new()
		var bc_mesh := CylinderMesh.new()
		bc_mesh.top_radius = 0.008
		bc_mesh.bottom_radius = 0.008
		bc_mesh.height = 0.72
		var bc_mat := StandardMaterial3D.new()
		bc_mat.albedo_color = Color(0.95, 0.78, 0.30, 0.30)
		bc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bc_mat.emission_enabled = true
		bc_mat.emission = Color(0.75, 0.58, 0.20)
		bc_mat.emission_energy_multiplier = 1.5
		bc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		beacon.material_override = bc_mat
		beacon.position.y = 0.36
		beacon.visible = false
		holder.add_child(beacon)
		beacons[pid] = beacon
		if LABEL_IDS.has(pid):
			var label := Label3D.new()
			label.text = str(p.get("name", pid))
			if Fonts.get_font() != null:
				label.font = Fonts.get_font()
			# 沙盘地名：固定屏幕字号（不随镜头远近缩小），不参与深度测试，
			# 保证近景俯视时也始终能读出地名，不会被山脊挡住。
			label.font_size = 30
			label.pixel_size = 0.001
			label.fixed_size = true
			label.no_depth_test = true
			label.render_priority = 3
			label.outline_size = 16
			label.modulate = Color(1.0, 0.965, 0.88)
			label.outline_modulate = Color(0.06, 0.045, 0.03, 0.96)
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED			# 相邻地名在屏幕上容易叠字：按经度顺序交错抬高，错开基线
			var idx := LABEL_IDS.find(pid)
			label.position.y = 0.145 + 0.055 * float(idx % 2)
			# 桌面端由屏幕图注层统一排版（可自动避让）；XR 里才直接显示三维字
			label.visible = _is_xr() and _label_allowed(pid)
			holder.add_child(label)
			labels[pid] = label
		var area := CallbackInteractable.new()
		area.display_name = str(p.get("name", pid))
		area.prompt = "定位地点"
		area.collision_layer = 2
		area.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 0.055
		cs.shape = sph
		cs.position = Vector3(0, 0.03, 0)
		area.add_child(cs)
		area.on_call = func(_actor: Node) -> void:
			focus_place(pid)
		holder.add_child(area)
		markers[pid] = holder
	_apply_marker_state()

# ---------------------------------------------------------------- 省界（白模上的今省界示意线）
## 与桌 A 2D 战役图同源同色：data/prototype/provinces_plan.json 的今省界示意折线，
## 按当前视野 bbox 裁剪后贴地（沿 DEM 高程采样）画成棕灰虚线；省名用淡棕大字。
## 数据口径与 2D 一致：今省界示意，非 1935 年省界。

const PROV_LINE_COL := Color(0.42, 0.35, 0.27, 0.78)
const PROV_TEXT_COL := Color(0.40, 0.34, 0.26, 0.72)
const PROV_HALO_COL := Color(0.97, 0.95, 0.90, 0.45)
## 省名落点（均在模型范围内，留边 8%/12%；贵州略移向黔南避开遵义/苟坝地名簇）
const PROV_LABEL_AT := {
	"四川": [105.15, 28.66],
	"重庆": [106.86, 28.62],
	"贵州": [106.78, 27.22],
	"云南": [104.88, 27.42],
}

func _load_provinces_data() -> void:
	if _provinces_loaded:
		return
	_provinces_loaded = true
	var path := "res://data/prototype/provinces_plan.json"
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		_provinces_data = (parsed as Dictionary).get("provinces", []) as Array

func _rebuild_provinces() -> void:
	if province_root == null or field == null:
		return
	for c in province_root.get_children():
		province_root.remove_child(c)
		c.queue_free()
	_load_provinces_data()
	if _provinces_data.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := 0.0045
	var dash_len := 0.042
	var gap_len := 0.028
	var lift := 0.0075
	var dashes := 0
	for item in _provinces_data:
		var prov: Dictionary = item
		for raw in prov.get("polylines", []) as Array:
			var runs: Array = _clip_polyline(raw as Array, bbox)
			for run in runs:
				var world: PackedVector3Array = _drape_polyline(run as Array, lift)
				dashes += _append_dashed_ribbon(st, world, half, dash_len, gap_len)
	if dashes > 0:
		var mi := MeshInstance3D.new()
		mi.name = "ProvinceLines"
		mi.mesh = st.commit()
		var mat := StandardMaterial3D.new()
		# 不参与光照：像 2D 图上“画”上去的省线，暗坡上也不会被晕渲吞掉
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = PROV_LINE_COL
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		province_root.add_child(mi)
	_build_province_labels()

## 视野太小（事件视野）或省名落点在视野外时，不硬塞省名；省线本身照常裁剪绘制。
func _build_province_labels() -> void:
	for item in _provinces_data:
		var prov: Dictionary = item
		var pname := str(prov.get("name", ""))
		var at: Array = PROV_LABEL_AT.get(pname, prov.get("label_at", [])) as Array
		if at.size() < 2:
			continue
		var uv: Vector2 = geo.call("project", float(at[0]), float(at[1]), bbox)
		if uv.x < 0.08 or uv.x > 0.92 or uv.y < 0.12 or uv.y > 0.88:
			continue
		var wp: Vector3 = field.local_pos(uv.x, uv.y)
		wp.y = field.surface_y(uv.x, uv.y) + 0.09
		var lab := Label3D.new()
		lab.name = "ProvLabel_" + pname
		lab.text = _spaced_name(pname)
		var serif: Font = Fonts.get_serif(700) if Fonts.get_serif(700) != null else Fonts.get_font()
		if serif != null:
			lab.font = serif
		lab.font_size = 32
		lab.pixel_size = 0.0011
		lab.fixed_size = true
		lab.no_depth_test = true
		lab.render_priority = 0
		lab.outline_size = 10
		lab.modulate = PROV_TEXT_COL
		lab.outline_modulate = PROV_HALO_COL
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.position = wp
		# 桌面端由屏幕图注层统一排版（与地名互相避让）；XR 里直接显示三维字
		lab.visible = _is_xr()
		province_root.add_child(lab)

func _spaced_name(s: String) -> String:
	var out := ""
	for i in s.length():
		if i > 0:
			out += "　"
		out += s.substr(i, 1)
	return out

## Liang–Barsky 线段裁剪：把经纬度折线裁进当前视野 bbox，返回若干连续折线（Array of Array of Vector2）
func _clip_polyline(points: Array, box: Array) -> Array:
	var runs: Array = []
	var cur: Array = []
	var eps := 0.000001
	for i in range(points.size() - 1):
		var a: Array = points[i] as Array
		var b: Array = points[i + 1] as Array
		if a.size() < 2 or b.size() < 2:
			if cur.size() >= 2:
				runs.append(cur)
			cur = []
			continue
		var seg: Array = _clip_segment(float(a[0]), float(a[1]), float(b[0]), float(b[1]),
			float(box[0]), float(box[1]), float(box[2]), float(box[3]))
		if seg.is_empty():
			if cur.size() >= 2:
				runs.append(cur)
			cur = []
			continue
		var p0: Vector2 = seg[0]
		var p1: Vector2 = seg[1]
		if cur.is_empty():
			cur.append(p0)
		elif ((cur[cur.size() - 1] as Vector2).distance_to(p0) > eps):
			if cur.size() >= 2:
				runs.append(cur)
			cur = [p0]
		cur.append(p1)
	if cur.size() >= 2:
		runs.append(cur)
	return runs

func _clip_segment(x0: float, y0: float, x1: float, y1: float, xmin: float, ymin: float, xmax: float, ymax: float) -> Array:
	var dx := x1 - x0
	var dy := y1 - y0
	var t0 := 0.0
	var t1 := 1.0
	for edge in [[-dx, x0 - xmin], [dx, xmax - x0], [-dy, y0 - ymin], [dy, ymax - y0]]:
		var p: float = edge[0]
		var q: float = edge[1]
		if absf(p) < 0.0000000001:
			if q < 0.0:
				return []
		else:
			var r := q / p
			if p < 0.0:
				if r > t1:
					return []
				if r > t0:
					t0 = r
			else:
				if r < t0:
					return []
				if r < t1:
					t1 = r
	if t0 >= t1:
		return []
	return [Vector2(x0 + t0 * dx, y0 + t0 * dy), Vector2(x0 + t1 * dx, y0 + t1 * dy)]

## 按经纬度细分后逐点采 DEM 高程贴地（抬 lift 防 z-fighting，与军事路线抬升量一致）
func _drape_polyline(line: Array, lift: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var span_lon := maxf(0.0001, float(bbox[2]) - float(bbox[0]))
	var span_lat := maxf(0.0001, float(bbox[3]) - float(bbox[1]))
	var first: Vector2 = line[0]
	out.append(field.draped_for_lonlat(first.x, first.y, lift))
	for i in range(1, line.size()):
		var a: Vector2 = line[i - 1]
		var b: Vector2 = line[i]
		var du := absf(b.x - a.x) / span_lon
		var dv := absf(b.y - a.y) / span_lat
		var steps := maxi(1, int(ceil(maxf(du, dv) / 0.006)))
		for k in range(1, steps + 1):
			var f := float(k) / float(steps)
			out.append(field.draped_for_lonlat(lerpf(a.x, b.x, f), lerpf(a.y, b.y, f), lift))
	return out

## 把贴地折线切成“虚线”带子（dash_len 实、gap_len 空），并入同一个 SurfaceTool
func _append_dashed_ribbon(st: SurfaceTool, pts: PackedVector3Array, half: float, dash_len: float, gap_len: float) -> int:
	var dashes := 0
	var period := dash_len + gap_len
	var phase := 0.0
	var cur: Array[Vector3] = []
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var seg_len := Vector2(b.x - a.x, b.z - a.z).length()
		if seg_len < 0.00001:
			continue
		var t := 0.0
		while t < seg_len - 0.000001:
			var in_dash := phase < dash_len
			var boundary := dash_len if in_dash else period
			var step := minf(seg_len - t, boundary - phase)
			if step <= 0.0000001:
				phase = 0.0
				continue
			var p0 := a.lerp(b, t / seg_len)
			var p1 := a.lerp(b, (t + step) / seg_len)
			if in_dash:
				if cur.is_empty():
					cur.append(p0)
				elif cur[cur.size() - 1].distance_to(p0) > 0.0001:
					dashes += _emit_ribbon(st, cur, half)
					cur = [p0]
				cur.append(p1)
			else:
				if cur.size() >= 2:
					dashes += _emit_ribbon(st, cur, half)
				cur = []
			t += step
			phase += step
			if phase >= period - 0.000001:
				phase = 0.0
	if cur.size() >= 2:
		dashes += _emit_ribbon(st, cur, half)
	return dashes

func _emit_ribbon(st: SurfaceTool, pts: Array, half: float) -> int:
	if pts.size() < 2:
		return 0
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var dir := Vector3(b.x - a.x, 0, b.z - a.z)
		if dir.length() < 0.0005:
			continue
		dir = dir.normalized()
		var perp := Vector3(dir.z, 0, -dir.x) * half
		var ext := dir * (half * 0.6)
		var q0 := a - perp - ext
		var q1 := a + perp - ext
		var q2 := b - perp + ext
		var q3 := b + perp + ext
		_tri_mil(st, q0, q1, q3)
		_tri_mil(st, q0, q3, q2)
	return 1

## 桌 B 军事图层：所有章节常显全部四渡路线（不按阶段隐藏），与桌 A 及网页一致；按当前视野裁剪贴地绘制
func _rebuild_military() -> void:
	if military_root == null or field == null:
		return
	for c in military_root.get_children():
		military_root.remove_child(c)
		c.queue_free()
	var t := float(_current_state.get("time_sort", 10.8))
	var layers: Array = _current_state.get("layers", DEFAULT_LAYERS) as Array
	# 所有章节常显全部红军四渡路线（C1–C4 所有分段），按当前视野裁剪后沿 DEM 贴地绘制
	for raw in GeoData.campaign_routes:
		var ev: Dictionary = raw
		for sraw in ev.get("segments", []):
			var seg: Dictionary = sraw
			_mil_route_clipped(seg.get("points", []) as Array, "red")
	# 敌军示意线（KMT）常显，与桌 A / 网页一致
	for r in GeoData.routes:
		var d: Dictionary = r
		if str(d.get("side", "")) != "kmt":
			continue
		_mil_route_clipped(d.get("points", []) as Array, "kmt")
	for a in GeoData.actions_at(t):
		var d: Dictionary = a
		var side := str(d.get("side", "red"))
		if side == "red" and not layers.has("red_ops"):
			continue
		if side == "kmt" and not layers.has("kmt_ops"):
			continue
		var l: Dictionary = GeoData.action_location(d)
		if l.is_empty():
			continue
		if not bool(geo.call("bbox_contains", bbox, float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), 0.02)):
			continue
		if not field.contains_lonlat(float(l.get("lon", 0.0)), float(l.get("lat", 0.0))):
			continue
		_mil_action(l, side)
	if layers.has("battle_sites") and str(_current_state.get("chapter_id", "")) != "N7_sidu":
		for bs in GeoData.battle_sites(t):
			var b: Dictionary = bs
			if str(b.get("location", "")) != "lubanchang":
				continue
			_mil_battle(str(b.get("label", "交战")), false)

func _mil_route_clipped(pts: Array, side: String) -> void:
	if pts.size() < 2:
		return
	var runs: Array = _clip_polyline(pts, bbox)
	if runs.is_empty():
		return
	var lift := 0.014 if side == "red" else 0.012
	var half := 0.012 if side == "red" else 0.0085
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var emitted := 0
	for run in runs:
		var world: PackedVector3Array = _drape_polyline(run as Array, lift)
		if world.size() < 2:
			continue
		if side == "kmt":
			emitted += _append_dashed_ribbon(st, world, half, 0.036, 0.024)
		else:
			emitted += _emit_ribbon(st, Array(world), half)
		# 末端箭头
		var tip: Vector3 = world[world.size() - 1]
		var prev: Vector3 = world[world.size() - 2]
		var adir := Vector3(tip.x - prev.x, 0, tip.z - prev.z)
		if adir.length() > 0.001:
			adir = adir.normalized()
			var aperp := Vector3(adir.z, 0, -adir.x) * (half * 1.65)
			_tri_mil(st, tip + adir * (half * 2.4), tip - adir * (half * 0.3) + aperp, tip - adir * (half * 0.3) - aperp)
	if emitted <= 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.17, 0.13) if side == "red" else Color(0.18, 0.36, 0.62)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.50
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	military_root.add_child(mi)

func _mil_route(r: Dictionary, side: String) -> void:
	var pts: Array = r.get("points", [])
	var local: Array[Vector3] = []
	for p in pts:
		if p is Array and (p as Array).size() >= 2:
			var arr: Array = p
			var lon := float(arr[0]); var lat := float(arr[1])
			# 以真实地形网格为裁剪边界，避免示意线落到桌沿外。
			if field.contains_lonlat(lon, lat):
				local.append(field.local_for_lonlat(lon, lat) + Vector3(0, 0.010, 0))
	if local.size() < 2:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := 0.013
	for i in range(local.size() - 1):
		var a: Vector3 = local[i]
		var b: Vector3 = local[i + 1]
		var dir := Vector3(b.x - a.x, 0, b.z - a.z)
		if dir.length() < 0.0005:
			continue
		dir = dir.normalized()
		var perp := Vector3(dir.z, 0, -dir.x) * half
		var q0 := a - perp
		var q1 := a + perp
		var q2 := b - perp
		var q3 := b + perp
		_tri_mil(st, q0, q1, q3)
		_tri_mil(st, q0, q3, q2)
	# 末端箭头，明确行动方向
	var tip: Vector3 = local[local.size() - 1]
	var prev: Vector3 = local[local.size() - 2]
	var adir := Vector3(tip.x - prev.x, 0, tip.z - prev.z)
	if adir.length() > 0.001:
		adir = adir.normalized()
		var aperp := Vector3(adir.z, 0, -adir.x) * 0.020
		_tri_mil(st, tip + adir * 0.030, tip - adir * 0.004 + aperp, tip - adir * 0.004 - aperp)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.16, 0.12) if side == "red" else Color(0.16, 0.30, 0.58)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.55
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	military_root.add_child(mi)

func _tri_mil(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_normal(Vector3.UP); st.add_vertex(a)
	st.set_normal(Vector3.UP); st.add_vertex(b)
	st.set_normal(Vector3.UP); st.add_vertex(c)

func _mil_action(l: Dictionary, side: String) -> void:
	var pos: Vector3 = field.local_for_lonlat(float(l.get("lon", 0.0)), float(l.get("lat", 0.0)))
	var mi := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.012
	cone.height = 0.045
	mi.mesh = cone
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.18, 0.13) if side == "red" else Color(0.18, 0.32, 0.60)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.5
	mi.material_override = mat
	mi.position = pos + Vector3(0, 0.026, 0)
	military_root.add_child(mi)

func _mil_battle(label: String, with_label := true) -> void:
	var pos: Vector3 = field.local_for_lonlat(106.3108, 27.7247)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color(0.80, 0.58, 0.16)
	gold.emission_enabled = true
	gold.emission = Color(0.55, 0.38, 0.10)
	gold.emission_energy_multiplier = 0.5
	for ang in [-0.7, 0.7]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.085, 0.006, 0.007)
		mi.mesh = bm
		mi.material_override = gold
		mi.position = pos + Vector3(0, 0.010, 0)
		mi.rotation.y = ang
		military_root.add_child(mi)
	if not with_label:
		return
	var lab := Label3D.new()
	lab.text = label
	if Fonts.get_font() != null:
		lab.font = Fonts.get_font()
	lab.font_size = 28
	lab.pixel_size = 0.0018
	lab.outline_size = 6
	lab.modulate = Color(0.96, 0.84, 0.55)
	lab.outline_modulate = Color(0.1, 0.07, 0.04, 0.9)
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position = pos + Vector3(0.07, 0.145, 0.02)
	military_root.add_child(lab)

func _apply_marker_state() -> void:
	for pid in markers:
		(markers[pid] as Node3D).scale = Vector3.ONE if is_interactive() else Vector3.ONE * 0.001

# ---------------------------------------------------------------- 展开流程

func can_unfold() -> bool:
	return state == State.FOLDED

func start_unfold(fast: bool = false) -> void:
	if state != State.FOLDED:
		return
	state = State.UNFOLDING
	paper_area.enabled = false
	_set_paper_hit(false)
	# 桌面纸图是缩小的；起飞瞬间恢复到 1:1，飞到桌 B 时正好铺满展示台
	paper_root.scale = Vector3.ONE
	LearningRecord.log_event("map_unfold_started", {"fast": fast})
	unfold_started.emit()
	unfold_phase.emit("paper_takeoff")
	var k := 0.18 if fast else 1.0
	_run_unfold_tween(k)

func _run_unfold_tween(k: float) -> void:
	_kill_tween()
	var tw := create_tween()
	_active_tween = tw
	# V19.1：纸图改为单张完整图面，起飞前不再绕折缝旋转；先短暂停顿，再抬升飞向桌 B
	tw.tween_interval(0.25 * k)
	unfold_phase.emit("paper_in_flight")
	var mid := _display_paper_transform().origin + Vector3(0, 0.38, 0)
	tw.tween_property(paper_root, "global_position", mid, 0.55 * k) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(paper_root, "global_transform", _display_paper_transform(), 0.65 * k) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_begin_reveal.bind(k))

func _begin_reveal(k: float) -> void:
	# 同一张纸（同一网格）落到展示台后开始隆起：顶点从纸面高度连续长到地形高度，
	# 纸纹/地图线条随生长渐隐；河流、地名、军事态势分层出现。
	state = State.REVEALING
	unfold_phase.emit("paper_landed")
	terrain_root.visible = true
	terrain_root.scale = Vector3.ONE
	# 交接：平面地形网格此刻就是那张纸（growth=0, paper_mix=1）
	terrain_mat.set_shader_parameter("growth", 0.0)
	terrain_mat.set_shader_parameter("paper_mix", 1.0)
	paper_root.visible = false
	paper_mat.albedo_color.a = 0.0
	water_mat.albedo_color.a = 0.0
	if military_root != null:
		military_root.visible = false
	if province_root != null:
		province_root.visible = false
	for pid in markers:
		(markers[pid] as Node3D).scale = Vector3(0.001, 0.001, 0.001)

	var grow_dur := 1.7 * k
	var tw := create_tween()
	_active_tween = tw
	tw.set_parallel(true)
	tw.tween_property(terrain_mat, "shader_parameter/growth", 1.0, grow_dur) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(terrain_mat, "shader_parameter/paper_mix", 0.0, grow_dur * 0.92) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 中段：山河初成后河流先显形
	tw.chain().tween_interval(grow_dur * 0.45)
	tw.tween_callback(func() -> void:
		unfold_phase.emit("rivers_appear")
		water_mat.albedo_color.a = 0.85)
	# 后段：地名与军事态势
	tw.chain().tween_interval(grow_dur * 0.32)
	tw.tween_callback(_pop_markers.bind(k))

func _pop_markers(k: float) -> void:
	unfold_phase.emit("labels_appear")
	if military_root != null:
		military_root.visible = true
	if province_root != null:
		province_root.visible = true
	var tw := create_tween()
	_active_tween = tw
	tw.set_parallel(true)
	for pid in markers:
		var m: Node3D = markers[pid]
		tw.tween_property(m, "scale", Vector3.ONE, 0.30 * k) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(_finish_unfold)

func _finish_unfold() -> void:
	state = State.INTERACTIVE
	paper_root.visible = false
	_set_paper_hit(false)
	_apply_final_state()
	LearningRecord.log_event("map_unfold_completed", {})
	unfold_phase.emit("terrain_complete")
	unfold_finished.emit()
	_apply_focus()

func _apply_final_state() -> void:
	panel_south.rotation.x = 0.0
	if _display_anchor != null:
		paper_root.global_transform = _display_paper_transform()
	terrain_root.visible = true
	terrain_root.scale = Vector3.ONE
	terrain_mat.set_shader_parameter("growth", 1.0)
	terrain_mat.set_shader_parameter("paper_mix", 0.0)
	paper_mat.albedo_color.a = 0.0
	water_mat.albedo_color.a = 0.85
	if military_root != null:
		military_root.visible = true
	if province_root != null:
		province_root.visible = true
	for pid in markers:
		markers[pid].scale = Vector3.ONE
	if note_label != null:
		note_label.visible = true

func finish_now() -> void:
	_kill_tween()
	if state == State.FOLDED:
		state = State.UNFOLDING
		paper_area.enabled = false
		LearningRecord.log_event("map_unfold_started", {"fast": true})
		unfold_started.emit()
	_finish_unfold()

func _kill_tween() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null

func _display_paper_transform() -> Transform3D:
	var t := _display_anchor.global_transform
	return Transform3D(t.basis, t.origin + Vector3(0, 0.012, 0))

# ---------------------------------------------------------------- 交互操作

func is_interactive() -> bool:
	return state == State.INTERACTIVE

func rotate_model(delta_yaw: float) -> void:
	if not is_interactive():
		return
	terrain_root.rotation.y = wrapf(terrain_root.rotation.y + delta_yaw, -PI, PI)

func scale_model(s: float) -> void:
	if not is_interactive():
		return
	var v := clampf(s, SCALE_MIN, SCALE_MAX)
	terrain_root.scale = Vector3(v, v, v)

func get_model_scale() -> float:
	return terrain_root.scale.x

func fold_back(fast: bool = true) -> void:
	if state == State.FOLDED:
		return
	_kill_tween()
	state = State.FOLDING
	clear_highlight()
	unfold_phase.emit("fold_back")
	terrain_root.visible = false
	terrain_root.scale = Vector3.ONE
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("growth", 0.0)
		terrain_mat.set_shader_parameter("paper_mix", 1.0)
	if water_mat != null:
		water_mat.albedo_color.a = 0.0
	if military_root != null:
		military_root.visible = false
	if province_root != null:
		province_root.visible = false
	paper_root.visible = true
	if _desk_anchor != null:
		paper_root.global_transform = _desk_anchor.global_transform
	paper_root.scale = Vector3(DESK_PAPER_SCALE, 1.0, DESK_PAPER_SCALE)
	# The complete single sheet returns flat; tilting around its centre sinks half through the desk.
	panel_south.rotation.x = 0.0
	paper_mat.albedo_color.a = 1.0
	for pid in markers:
		(markers[pid] as Node3D).scale = Vector3.ONE * 0.001
	if note_label != null:
		note_label.visible = false
	paper_area.enabled = true
	_set_paper_hit(true)
	state = State.FOLDED
	LearningRecord.log_event("map_fold_back", {"fast": fast})

## 地点定位：V09 地点；视野外返回空
func focus_place(place_id: String, observed: bool = true) -> Dictionary:
	var p: Dictionary = geo.call("location", place_id)
	if p.is_empty() or not is_interactive():
		return {}
	var lon := float(p.get("lon", 0.0))
	var lat := float(p.get("lat", 0.0))
	if not bool(geo.call("bbox_contains", bbox, lon, lat, 0.0)):
		return {}
	highlight_id = place_id
	var uv: Vector2 = geo.call("project", lon, lat, bbox)
	terrain_mat.set_shader_parameter("highlight_uv", uv)
	terrain_mat.set_shader_parameter("highlight_active", 1.0)
	for pid in beacons:
		beacons[pid].visible = (pid == place_id)
	for pid in labels:
		var lab := labels[pid] as Label3D
		lab.visible = _is_xr() and _label_allowed(pid)
		# 当前关注地点保留地名，改为朱砂色，避免“点进去反而看不到地名”
		if pid == place_id:
			lab.modulate = Color(1.0, 0.88, 0.72)
			lab.outline_modulate = Color(0.36, 0.055, 0.035, 0.98)
			lab.font_size = 34
		else:
			lab.modulate = Color(1.0, 0.965, 0.88)
			lab.outline_modulate = Color(0.06, 0.045, 0.03, 0.96)
			lab.font_size = 30
	if observed:
		LearningRecord.log_event("locate_place", {"place": place_id, "name": str(p.get("name", ""))})
		place_focused.emit(place_id)
	return p

func _apply_focus() -> void:
	if _pending_focus == "":
		return
	if not is_interactive():
		return
	var p: Dictionary = focus_place(_pending_focus, false)
	if p.is_empty():
		LearningRecord.log_event("v17_focus_out_of_view", {"focus": _pending_focus, "bbox": bbox})

## 对折纸图的碰撞体只在桌 A 可用；展开后若不移出物理层，会遮住桌 B 北侧地点
func _set_paper_hit(on: bool) -> void:
	if paper_area != null:
		paper_area.collision_layer = 2 if on else 0

func clear_highlight() -> void:
	highlight_id = ""
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("highlight_active", 0.0)
	for pid in beacons:
		beacons[pid].visible = false
	for pid in labels:
		var lab := labels[pid] as Label3D
		lab.visible = _is_xr() and _label_allowed(pid)
		lab.modulate = Color(1.0, 0.965, 0.88)
		lab.outline_modulate = Color(0.06, 0.045, 0.03, 0.96)
		lab.font_size = 30

func view_note() -> String:
	return field.note() if field != null else ""


