class_name TerrainViewer
extends Node3D
## TerrainViewer —— 地形展示与操作
##
## 核心演出“地图展开”：
##   1. 工作台上的对折纸质地图（程序生成示意图）；
##   2. 展开动作（对折打开）；
##   3. 纸图飞至地形展示台；
##   4. 纸面过渡为三维概略河谷地形（纸图淡出、地形抬升、等高线浮现）；
##   5. 渡口标记依次弹出，进入可交互状态。
##
## 交互：旋转/缩放作用于地形模型本身（展台沙盘式交互），
## 桌面模式：右键拖动旋转、滚轮缩放；XR 模式：右手柄摇杆。
## 所有地点为教学示意位置（见 HistoryData.places 注记）。

signal unfold_started()
signal unfold_finished()
signal place_focused(place_id: String)

enum State { FOLDED, UNFOLDING, REVEALING, INTERACTIVE, FOLDING }

const SIZE_U := TerrainGenerator.SIZE_U
const SIZE_V := TerrainGenerator.SIZE_V
const SCALE_MIN := 0.85
const SCALE_MAX := 1.45

var state: int = State.FOLDED
var gen := TerrainGenerator.new()

var terrain_root: Node3D
var terrain_mesh: MeshInstance3D
var water_mesh: MeshInstance3D
var terrain_mat: ShaderMaterial
var water_mat: StandardMaterial3D
var paper_root: Node3D
var panel_north: MeshInstance3D
var panel_south: MeshInstance3D
var paper_mat: StandardMaterial3D
var paper_area: CallbackInteractable
var markers_root: Node3D
var markers: Dictionary = {}          # place_id -> Node3D
var beacons: Dictionary = {}          # place_id -> MeshInstance3D
var highlight_id := ""

var _desk_anchor: Node3D
var _display_anchor: Node3D
var _active_tween: Tween

func setup(desk_anchor: Node3D, display_anchor: Node3D) -> void:
	_desk_anchor = desk_anchor
	_display_anchor = display_anchor

## 需要先 setup()；map_tex 为程序生成的地图示意纹理
func build(map_tex: ImageTexture) -> void:
	_build_paper(map_tex)
	_build_terrain(map_tex)
	_build_markers()
	if _desk_anchor != null:
		paper_root.global_transform = _desk_anchor.global_transform
	paper_root.visible = true
	terrain_root.visible = false
	terrain_root.scale = Vector3(1, 0.02, 1)

# ---------------------------------------------------------------- 纸质地图

func _paper_half_mesh(u_min: float, u_max: float, v_min: float, v_max: float) -> ArrayMesh:
	# 生成带子区域 UV 的平面片（米制，中心为铰链/中线）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x0 := (u_min - 0.5) * SIZE_U
	var x1 := (u_max - 0.5) * SIZE_U
	var z0 := (v_min - 0.5) * SIZE_V
	var z1 := (v_max - 0.5) * SIZE_V
	var up := Vector3.UP
	# 两三角形（两个三角形，法线朝上；y=0 平面）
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

func _build_paper(map_tex: ImageTexture) -> void:
	paper_root = Node3D.new()
	paper_root.name = "PaperMap"
	add_child(paper_root)

	paper_mat = StandardMaterial3D.new()
	paper_mat.albedo_texture = map_tex
	paper_mat.albedo_color = Color(1, 1, 1, 1)
	paper_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paper_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	paper_mat.roughness = 1.0
	paper_mat.metallic = 0.0

	# 北半张：v∈[0,0.5]；南半张：v∈[0.5,1]（沿中线 z=0 对折）
	panel_north = MeshInstance3D.new()
	panel_north.name = "PanelNorth"
	panel_north.mesh = _paper_half_mesh(0.0, 1.0, 0.0, 0.5)
	panel_north.material_override = paper_mat
	panel_north.position.y = 0.0
	paper_root.add_child(panel_north)

	panel_south = MeshInstance3D.new()
	panel_south.name = "PanelSouth"
	panel_south.mesh = _paper_half_mesh(0.0, 1.0, 0.5, 1.0)
	panel_south.material_override = paper_mat
	panel_south.position.y = 0.002
	panel_south.rotation.x = PI   # 对折状态：南半张翻扣在北半张上
	paper_root.add_child(panel_south)

	# 抓取/交互区（对折态才可用）
	paper_area = CallbackInteractable.new()
	paper_area.name = "PaperMapArea"
	paper_area.display_name = "对折的历史地图"
	paper_area.prompt = "展开地图"
	paper_area.grabbable = true
	paper_area.collision_layer = 2
	paper_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE_U + 0.1, 0.12, SIZE_V * 0.5 + 0.08)
	cs.shape = box
	cs.position = Vector3(0, 0.05, -SIZE_V * 0.25)
	paper_area.add_child(cs)
	paper_area.on_call = func(_actor: Node) -> void:
		start_unfold(false)
	paper_root.add_child(paper_area)

# ---------------------------------------------------------------- 三维地形

func _build_terrain(map_tex: ImageTexture) -> void:
	terrain_root = Node3D.new()
	terrain_root.name = "TerrainModel"
	add_child(terrain_root)
	if _display_anchor != null:
		terrain_root.global_transform = _display_anchor.global_transform

	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = _terrain_shader()
	terrain_mat.set_shader_parameter("map_tex", map_tex)
	terrain_mat.set_shader_parameter("paper_mix", 1.0)
	terrain_mat.set_shader_parameter("highlight_uv", Vector2(-10, -10))
	terrain_mat.set_shader_parameter("highlight_active", 0.0)

	terrain_mesh = MeshInstance3D.new()
	terrain_mesh.name = "TerrainMesh"
	terrain_mesh.mesh = gen.build_mesh()
	terrain_mesh.material_override = terrain_mat
	terrain_root.add_child(terrain_mesh)

	water_mat = StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.30, 0.52, 0.52, 0.0)
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	water_mat.roughness = 0.15
	water_mat.metallic = 0.1

	water_mesh = MeshInstance3D.new()
	water_mesh.name = "WaterMesh"
	water_mesh.mesh = gen.build_water_mesh()
	water_mesh.material_override = water_mat
	terrain_root.add_child(water_mesh)

func _terrain_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform sampler2D map_tex : source_color, filter_linear_mipmap;
uniform float paper_mix : hint_range(0.0, 1.0) = 1.0;
uniform vec2 highlight_uv = vec2(-10.0, -10.0);
uniform float highlight_active = 0.0;
uniform vec3 bed_color : source_color = vec3(0.46, 0.42, 0.32);
uniform vec3 bank_color : source_color = vec3(0.60, 0.54, 0.40);
uniform vec3 upland_color : source_color = vec3(0.44, 0.47, 0.34);
uniform vec3 peak_color : source_color = vec3(0.55, 0.55, 0.48);

void fragment() {
	float hn = COLOR.r;
	vec3 terr = mix(bed_color, bank_color, smoothstep(0.15, 0.40, hn));
	terr = mix(terr, upland_color, smoothstep(0.40, 0.70, hn));
	terr = mix(terr, peak_color, smoothstep(0.70, 0.95, hn));
	// 示意等高线（按高度分层，非真实等高距）
	float c = fract(hn * 36.0);
	float line = 1.0 - smoothstep(0.0, 0.10, min(c, 1.0 - c) * 2.0);
	terr = mix(terr, terr * 0.60, line * 0.85 * step(0.10, hn));
	// 经纬示意网格
	vec2 g = abs(fract(UV * vec2(10.0, 8.0)) - 0.5);
	float grid = 1.0 - smoothstep(0.0, 0.035, min(g.x, g.y));
	terr = mix(terr, terr * 0.82, grid * 0.45);
	// 地点高亮环（脉动）
	if (highlight_active > 0.5) {
		float d = distance(UV, highlight_uv);
		float ring = exp(-pow((d - 0.045) / 0.008, 2.0));
		float pulse = 0.7 + 0.3 * sin(TIME * 4.0);
		terr += vec3(0.95, 0.78, 0.30) * ring * pulse;
	}
	vec4 paper = texture(map_tex, UV);
	vec3 col = mix(terr, paper.rgb * 1.02, paper_mix);
	ALBEDO = col;
	ROUGHNESS = mix(0.88, 1.0, paper_mix);
	METALLIC = 0.0;
	SPECULAR = 0.3;
}
"""
	return sh

# ---------------------------------------------------------------- 地点标记

func _build_markers() -> void:
	markers_root = Node3D.new()
	markers_root.name = "PlaceMarkers"
	terrain_root.add_child(markers_root)
	for p in HistoryData.places:
		var pid := str(p.get("id", ""))
		var tp: Dictionary = p.get("terrain_position", {})
		if pid.is_empty() or tp.is_empty():
			continue
		var u := float(tp.get("u", 0.5))
		var v := float(tp.get("v", 0.5))
		var base := gen.local_pos(u, v)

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
		pin.position.y = 0.022
		holder.add_child(pin)

		var beacon := MeshInstance3D.new()
		var bc_mesh := CylinderMesh.new()
		bc_mesh.top_radius = 0.006
		bc_mesh.bottom_radius = 0.006
		bc_mesh.height = 0.55
		var bc_mat := StandardMaterial3D.new()
		bc_mat.albedo_color = Color(0.95, 0.78, 0.30, 0.30)
		bc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bc_mat.emission_enabled = true
		bc_mat.emission = Color(0.75, 0.58, 0.20)
		bc_mat.emission_energy_multiplier = 0.8
		bc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		beacon.material_override = bc_mat
		beacon.position.y = 0.30
		beacon.visible = false
		holder.add_child(beacon)
		beacons[pid] = beacon

		var label := Label3D.new()
		label.text = str(p.get("name", pid))
		if Fonts.get_font() != null:
			label.font = Fonts.get_font()
		label.font_size = 34
		label.pixel_size = 0.0026
		label.outline_size = 10
		label.modulate = Color(1.0, 0.96, 0.88)
		label.outline_modulate = Color(0.1, 0.08, 0.05, 0.9)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position.y = 0.082
		holder.add_child(label)

		# 点击定位（Area3D）
		var area := CallbackInteractable.new()
		area.display_name = str(p.get("name", pid))
		area.prompt = "定位地点"
		area.collision_layer = 2
		area.collision_mask = 0
		var cs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		# v0.2.2 (P1)：命中球 0.06→0.14m。0.06m 在 200% DPI 窗口仅约 20px，真人鼠标极难命中。
		# 只扩大交互碰撞，不改变针柱/光柱/标签视觉与地形；相邻标记最近间距约 0.23m，
		# 0.28m 直径轻微重叠时 intersect_ray 命中最近者，定位结果仍正确。
		sph.radius = 0.14
		cs.shape = sph
		cs.position = Vector3(0, 0.03, 0)
		area.add_child(cs)
		area.on_call = func(_actor: Node) -> void:
			focus_place(pid)
		holder.add_child(area)

		holder.scale = Vector3.ONE * 0.001
		markers[pid] = holder

# ---------------------------------------------------------------- 展开流程

func can_unfold() -> bool:
	return state == State.FOLDED

func start_unfold(fast: bool = false) -> void:
	if state != State.FOLDED:
		return
	state = State.UNFOLDING
	paper_area.enabled = false
	LearningRecord.log_event("map_unfold_started", {"fast": fast})
	unfold_started.emit()
	var k := 0.18 if fast else 1.0
	_run_unfold_tween(k)

func _run_unfold_tween(k: float) -> void:
	_kill_tween()
	var tw := create_tween()
	_active_tween = tw
	# 1) 对折打开
	tw.tween_property(panel_south, "rotation:x", 0.0, 0.9 * k) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.15 * k)
	# 2) 纸图飞行至展示台（先抬升再落定，避免穿模的弧线感）
	var mid := _display_paper_transform().origin + Vector3(0, 0.38, 0)
	tw.tween_property(paper_root, "global_position", mid, 0.55 * k) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(paper_root, "global_transform", _display_paper_transform(), 0.65 * k) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# 3) 纸面 -> 三维地形 过渡
	tw.tween_callback(_begin_reveal.bind(k))

func _begin_reveal(k: float) -> void:
	state = State.REVEALING
	terrain_root.visible = true
	var tw := create_tween()
	_active_tween = tw
	tw.set_parallel(true)
	tw.tween_property(terrain_root, "scale:y", 1.0, 1.7 * k) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(terrain_mat, "shader_parameter/paper_mix", 0.0, 1.7 * k) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(paper_mat, "albedo_color:a", 0.0, 0.9 * k)
	tw.chain().tween_property(water_mat, "albedo_color:a", 0.62, 0.6 * k)
	tw.chain().tween_callback(_pop_markers.bind(k))

func _pop_markers(k: float) -> void:
	var tw := create_tween()
	_active_tween = tw
	for pid in markers:
		var m: Node3D = markers[pid]
		tw.tween_property(m, "scale", Vector3.ONE, 0.28 * k) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_finish_unfold)

func _finish_unfold() -> void:
	state = State.INTERACTIVE
	paper_root.visible = false
	_apply_final_state()
	LearningRecord.log_event("map_unfold_completed", {})
	unfold_finished.emit()

func _apply_final_state() -> void:
	panel_south.rotation.x = 0.0
	if _display_anchor != null:
		paper_root.global_transform = _display_paper_transform()
	terrain_root.visible = true
	terrain_root.scale = Vector3.ONE
	terrain_mat.set_shader_parameter("paper_mix", 0.0)
	paper_mat.albedo_color.a = 0.0
	water_mat.albedo_color.a = 0.62
	for pid in markers:
		markers[pid].scale = Vector3.ONE

## 测试/演示用：直接跳到展开完成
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

## 模型旋转（沙盘式）：delta_yaw 弧度
func rotate_model(delta_yaw: float) -> void:
	if not is_interactive():
		return
	terrain_root.rotation.y = wrapf(terrain_root.rotation.y + delta_yaw, -PI, PI)

## 模型缩放（沙盘式）：0.85..1.45
func scale_model(s: float) -> void:
	if not is_interactive():
		return
	var v := clampf(s, SCALE_MIN, SCALE_MAX)
	terrain_root.scale = Vector3(v, v, v)

func get_model_scale() -> float:
	return terrain_root.scale.x

## 地点定位：高亮 + 光柱 + 记录
## 折回平面（教师切换回二维地图）：收起地形与标记，纸图回到桌 A
func fold_back(fast: bool = true) -> void:
	if state == State.FOLDED:
		return
	_kill_tween()
	state = State.FOLDING
	clear_highlight()
	terrain_root.visible = false
	terrain_root.scale = Vector3(1, 0.02, 1)
	if terrain_mat != null:
		terrain_mat.set_shader_parameter("paper_mix", 1.0)
	paper_root.visible = true
	if _desk_anchor != null:
		paper_root.global_transform = _desk_anchor.global_transform
	panel_south.rotation.x = PI
	paper_mat.albedo_color.a = 1.0
	for pid in markers:
		(markers[pid] as Node3D).scale = Vector3.ZERO
	paper_area.enabled = true
	state = State.FOLDED
	LearningRecord.log_event("map_fold_back", {"fast": fast})

func focus_place(place_id: String) -> Dictionary:
	var p: Dictionary = HistoryData.get_place(place_id)
	if p.is_empty() or not is_interactive():
		return {}
	highlight_id = place_id
	var tp: Dictionary = p.get("terrain_position", {})
	terrain_mat.set_shader_parameter("highlight_uv", Vector2(float(tp.get("u", 0.5)), float(tp.get("v", 0.5))))
	terrain_mat.set_shader_parameter("highlight_active", 1.0)
	for pid in beacons:
		beacons[pid].visible = (pid == place_id)
	LearningRecord.log_event("locate_place", {"place": place_id, "name": str(p.get("name", ""))})
	place_focused.emit(place_id)
	return p

func clear_highlight() -> void:
	highlight_id = ""
	terrain_mat.set_shader_parameter("highlight_active", 0.0)
	for pid in beacons:
		beacons[pid].visible = false
