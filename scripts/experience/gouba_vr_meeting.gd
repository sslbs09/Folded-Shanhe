class_name GoubaVRMeeting
extends Node3D
## V12：VR 历史会议室（1:1 米制堂屋）+ 空间面板 + 桌面立体战役沙盘。
##
## 结构：
##   Room（ImmersiveSite，1:1 米制，复用 V11）
##   TableSandbox（会议桌上，1.44×0.86 m，GeoMap 采样真 DEM）
##   PanelSpeaker（左，世界锁定）/ PanelEvidence（右）/ PanelControl（桌前上方）
##   PreviewCamera（桌面）/ XR 相机由 XRBootstrap 接管
##
## 数据：data/prototype/gouba_meeting.json（9 Beat / 6 观点 / 6 史料）、
##       portraits_gouba.json（六人肖像与授权）、gouba_snapshots.json（Beat→地点）、
##       locations_v09.json / ops_v09.json（沙盘地点与行动）。
## 诚实边界：人物为教学艺术原型；发言为 A/B/C 分型转述；沙盘为 DEM 示意，非审图。

signal judgment_submitted(rec: Dictionary)
signal reveal_requested()
signal exit_requested()
signal location_focused(lid: String)
signal location_requested(lid: String)
signal node_requested(nid: String)
signal export_requested()

const GOUBA_JSON := "res://data/prototype/gouba_meeting.json"
const PORTRAIT_JSON := "res://data/prototype/portraits_gouba.json"
const SNAP_JSON := "res://data/prototype/gouba_snapshots.json"
const LOC_JSON := "res://data/prototype/locations_v09.json"
const OPS_JSON := "res://data/prototype/ops_v09.json"
const GLOBAL_DEM := "res://data/terrain_real/cache9/v09_global_dem.png"
const ZG_DEM := "res://data/terrain_real/cache9/v09_zg_dem.png"
const RIVER_JSON := "res://data/terrain_real/chishui_river_layer.json"
const GLOBAL_META := {"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10}
const ZG_META := {"bbox_west": 106.3, "bbox_south": 27.35, "bbox_east": 107.1, "bbox_north": 27.9, "zoom": 12}
const TABLE_TOP := 0.78
const HALL_CENTER_Z := -1.3

# 主题
# V15：纸张卷宗配色（深墨字 + 米纸底 + 朱褐强调）
const C_INK := Color(0.16, 0.12, 0.09)
const C_MUTED := Color(0.36, 0.30, 0.23)
const C_GOLD := Color(0.55, 0.18, 0.12)
const C_BG := Color(0.905, 0.862, 0.760, 0.985)
const C_BORDER := Color(0.48, 0.39, 0.27)
const C_BLUE := Color(0.55, 0.75, 0.90)
const C_RED := Color(0.84, 0.34, 0.26)

var data: Dictionary = {}
var portraits: Dictionary = {}
var snapshots_data: Dictionary = {}
var locations: Array = []
var actions: Array = []
var routes: Array = []

var room: Node3D
var sandbox: TableSandbox
var panel_speaker: SpatialPanel
var panel_evidence: SpatialPanel
var panel_control: SpatialPanel
var speaker_light: OmniLight3D
var cam: Camera3D
var figures: Dictionary = {}

# 状态
var current_beat := 0
var pending_stance := ""
var judgments: Array = []
var viewed_viewpoints: Dictionary = {}
var viewed_evidence: Dictionary = {}
var focus_lid := ""
var revealed := false
var _suppress_beat_focus := false
var _last_panel: SpatialPanel = null
var _ui_theme: Theme

# 面板控件
var sp_portrait: TextureRect
var sp_name: Label
var sp_stance: Label
var sp_text: RichTextLabel
var sp_chips: HFlowContainer
var ev_title: Label
var ev_body: RichTextLabel
var ev_buttons: HFlowContainer
var ct_beat: Label
var ct_status: Label
var ct_reason: LineEdit
var ct_missing: LineEdit
var ct_stance_buttons: Dictionary = {}
var ct_reveal_btn: Button
var ct_clear_btn: Button
var ct_plan_btn: Button
var node_row: HFlowContainer
var node_buttons: Dictionary = {}
var _node_list: Array = []
var _nodes_revealed := false
var plan_mode := false
var ct_judge_btn: Button

# 桌面“会议手记”：只做可读布局与输入转接，业务仍调用上方同一组方法。
var desktop_layer: CanvasLayer
var desktop_drawer: PanelContainer
var desktop_toggle: Button
var desktop_question: Label
var desktop_person: Label
var desktop_speaker: RichTextLabel
var desktop_ev_title: Label
var desktop_ev_buttons: HFlowContainer
var desktop_ev_body: RichTextLabel
var desktop_beat: Label
var desktop_status: Label
var desktop_reason: LineEdit
var desktop_missing: LineEdit
var desktop_stance_buttons: Dictionary = {}
var desktop_reveal_btn: Button
var desktop_node_row: HFlowContainer
var desktop_node_buttons: Dictionary = {}

# 桌面课堂控制条：会议是固定座席场景，不把“怎么推进”藏进默认收起的抽屉。
var meeting_hud: CanvasLayer
var hud_beat: Label
var hud_hint: Label
var hud_next: Button
var hud_prev: Button
var hud_toast: Label
var _toast_tween: Tween
var _look_yaw := 0.0
var _look_pitch := 0.0
var _look_ready := false
var _look_dragging := false
var _walk_speed := 0.95
const VISIT_WALK_SPEED := 1.25

var visit_only := false
var _group_camera: Transform3D

func _ready() -> void:
	_load_data()
	_build_room()
	_build_sandbox()
	if visit_only:
		_build_camera()
		_focus_sandbox_for_beat(_beat(3))
		_build_visit_controls()
		return
	_build_panels()
	_build_camera()
	_attach_control_panel_to_camera()
	_suppress_beat_focus = true
	set_beat(0, false)
	_suppress_beat_focus = false
	call_deferred("_show_intro_hint")
	LearningRecord.log_event("v12_meeting_entered", {"beats": data.get("beats", []).size()})
	for a in OS.get_cmdline_user_args():
		if a == "--v12test":
			_run_v12test()
			return
		if a.begins_with("--v12shots="):
			_run_v12shots(a.get_slice("=", 1))
			return

func _process(delta: float) -> void:
	# CanvasLayer 不依赖桌面相机，但会议节点隐藏时也必须一起隐藏，避免返室残留。
	if desktop_layer != null:
		if not visible and desktop_drawer != null and desktop_drawer.visible:
			_set_desktop_notes_visible(false)
		desktop_layer.visible = visible and not _is_xr_view()
	if meeting_hud != null:
		meeting_hud.visible = visible and not _is_xr_view() and not visit_only
	# 固定座席不等于钉死镜头：允许在堂屋内小幅走动、右键拖动环视，
	# 但不把相机交给研究室的自由漫游控制器，避免回到研究室后相机错位。
	if not visible or _is_xr_view() or cam == null:
		return
	_update_look_from_camera()
	if visit_only:
		_update_visit_walk(delta)
		cam.rotation = Vector3(_look_pitch, _look_yaw, 0.0)
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		move.z += 1.0
	if Input.is_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		move.x += 1.0
	if move != Vector3.ZERO:
		var rot := Basis(Vector3.UP, _look_yaw)
		var p := cam.global_position + (rot * move.normalized()) * _walk_speed * delta
		p.x = clampf(p.x, -1.75, 1.75)
		p.z = clampf(p.z, -2.65, 1.55)
		p.y = cam.global_position.y
		cam.global_position = p
	cam.rotation = Vector3(_look_pitch, _look_yaw, 0.0)

## 堂屋自由漫游：沿视线方向行走，桌沿和堂屋边界做简单碰撞。
## 这里不做物理刚体，避免把 1:1 会址和 XR 相机绑定搞乱。
func _update_visit_walk(delta: float) -> void:
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		move.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		move.z += 1.0
	if Input.is_key_pressed(KEY_A):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		move.x += 1.0
	if move == Vector3.ZERO:
		return
	var rot := Basis(Vector3.UP, _look_yaw)
	var step := (rot * move.normalized()) * VISIT_WALK_SPEED * delta
	var next := cam.global_position + step
	next.y = cam.global_position.y
	if _visit_can_stand(next):
		cam.global_position = next
		return
	# 贴桌/贴墙时沿单轴滑动，避免完全卡住。
	var sx := cam.global_position + Vector3(step.x, 0.0, 0.0)
	if _visit_can_stand(sx):
		cam.global_position = sx
	else:
		var sz := cam.global_position + Vector3(0.0, 0.0, step.z)
		if _visit_can_stand(sz):
			cam.global_position = sz

func _visit_can_stand(p: Vector3) -> bool:
	# 堂屋内部：面阔 5.4m、进深 3.2m（中心 z=-1.3）；留 0.25m 人身余量。
	if p.x < -2.38 or p.x > 2.38:
		return false
	if p.z < -2.62 or p.z > 0.20:
		return false
	# 会议桌：1.8×1.0m，中心 z=-1.3；留 0.18m 桌沿余量。
	if absf(p.x) < 1.16 and p.z > -1.98 and p.z < -0.62:
		return false
	# 六个人不是背景板：给每人留 0.42m 身体半径，避免自由漫游从人物身上穿过去。
	for id in figures:
		var fig := figures[id] as Node3D
		if fig == null:
			continue
		var dx := p.x - fig.global_position.x
		var dz := p.z - fig.global_position.z
		if dx * dx + dz * dz < 0.42 * 0.42:
			return false
	return true

func _update_look_from_camera() -> void:
	if _look_ready or cam == null:
		return
	_sync_look_from_camera()

func _sync_look_from_camera() -> void:
	if cam == null:
		return
	_look_yaw = cam.rotation.y
	_look_pitch = cam.rotation.x
	_look_ready = true

# ---------------------------------------------------------------- 数据

func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var v: Variant = JSON.parse_string(f.get_as_text())
	return v if v is Dictionary else {}

func _build_visit_controls() -> void:
	_group_camera = cam.global_transform
	var layer := CanvasLayer.new()
	layer.layer = 55
	add_child(layer)
	# 漫游说明固定在左上角，避免学生进入 3D 后不知道可以走。
	var hint := PanelContainer.new()
	hint.position = Vector2(18, 18)
	hint.custom_minimum_size = Vector2(486, 0)
	hint.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	layer.add_child(hint)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 3)
	hint.add_child(hv)
	hv.add_child(_label("堂屋自由漫游 · 1:1 会址", 18, C_GOLD, true))
	hv.add_child(_label("WASD 走动 ｜ 按住右键拖动环视 ｜ Esc 返回\n走近人物或桌面沙盘可看细节；这是参观模式，不改学习记录。", 12, C_MUTED, true))
	var bar := CenterContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -84
	bar.offset_bottom = -18
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bar)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	bar.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	panel.add_child(row)
	row.add_child(UITheme.button("堂屋全景", _view_figure.bind(""), UITheme.ACCENT))
	for id in figures:
		var figure := figures[id] as Node3D
		var name_on_card := str(figure.get_meta("figure_display", id))
		row.add_child(UITheme.button(name_on_card, _view_figure.bind(str(id)), UITheme.INK_SOFT))
	row.add_child(UITheme.button("返回（Esc）", func(): exit_requested.emit(), UITheme.INK))

func _view_figure(id: String) -> void:
	if id.is_empty():
		cam.global_transform = _group_camera
		cam.fov = 66.0
		_sync_look_from_camera()
		return
	var figure := figures.get(id) as Node3D
	if figure == null:
		return
	var skull := figure.get_meta("figure_skeleton") as Skeleton3D
	var head_index := skull.find_bone("head")
	var target := (skull.to_global(skull.get_bone_global_pose(head_index).origin) if head_index >= 0 else figure.get_node("HeadPivot").global_position) as Vector3
	target.y += 0.03
	var toward_observer := _group_camera.origin - target
	toward_observer.y = 0
	var face := figure.global_basis.z.normalized()
	face.y = 0
	var direction := (toward_observer.normalized() + face * 0.6).normalized()
	cam.global_position = target + direction * 1.10 + Vector3.UP * 0.06
	cam.look_at(target, Vector3.UP)
	cam.fov = 35.0
	_sync_look_from_camera()

func _load_data() -> void:
	data = _load_json(GOUBA_JSON)
	portraits = _load_json(PORTRAIT_JSON)
	snapshots_data = _load_json(SNAP_JSON)
	locations = (_load_json(LOC_JSON).get("locations", []) as Array)
	var ops := _load_json(OPS_JSON)
	actions = ops.get("actions", [])
	routes = ops.get("schematic_routes", [])

func _beats() -> Array:
	return data.get("beats", [])

func _beat(i: int) -> Dictionary:
	var bs := _beats()
	if i < 0 or i >= bs.size():
		return {}
	var beat := bs[i] as Dictionary
	if not revealed and beat.has("before_student_judgment"):
		beat = beat.merged(beat["before_student_judgment"], true)
	return beat

func _viewpoint(vid: String) -> Dictionary:
	for v in data.get("viewpoints", []):
		if str((v as Dictionary).get("id", "")) == vid:
			return v as Dictionary
	return {}

func _evidence(tag: String) -> Dictionary:
	for e in data.get("evidence_items", []):
		var ev := e as Dictionary
		if str(ev.get("gx", "")) == tag or str(ev.get("id", "")) == tag:
			return ev
	return {}

func _person_for_viewpoint(vid: String) -> Dictionary:
	var map: Dictionary = portraits.get("viewpoint_person_map", {})
	var pid := str(map.get(vid, ""))
	for p in portraits.get("persons", []) + portraits.get("groups", []):
		if str((p as Dictionary).get("person_id", "")) == pid:
			return p as Dictionary
	return {}

func _speaker_person(b: Dictionary) -> String:
	var who: Array = b.get("who", [])
	if who.is_empty():
		return ""
	var names: Array[String] = []
	for vid in who:
		var rec := _person_for_viewpoint(str(vid))
		var name := str(rec.get("display", ""))
		if name == "":
			name = str(_viewpoint(str(vid)).get("person", ""))
		if name != "" and name not in names:
			names.append(name)
	return "、".join(names)

## 与史料数据保持同一来源层级标记：不把后来回忆或党史转述显示成现场原话。
func _material_badge(item: Dictionary, fallback_type: String = "B") -> String:
	var layer := str(item.get("source_layer", ""))
	var ref := str(item.get("ref", ""))
	if layer == "":
		if ref.find("教学改编") >= 0 or fallback_type == "C":
			layer = "teaching_adaptation"
		elif ref.find("GX-04") >= 0 or ref.find("GX-07") >= 0:
			layer = "contemporary_record"
		elif ref.find("GX-09") >= 0 or ref.find("GX-16") >= 0:
			layer = "later_recollection"
		else:
			layer = "later_historical_summary"
	match layer:
		"contemporary_record":
			return "当时材料引文"
		"later_recollection":
			return "后来回忆材料"
		"teaching_adaptation":
			return "教学改编·非史实原话"
		_:
			return "后世史料摘要"

func _pre_reveal_ref_allowed(ref: String) -> bool:
	# 只保留会议当时可用的记录/概述；后来回忆、三人团及战后结果在揭示后才出现。
	for token in ["GX-01", "GX-03", "GX-04", "GX-07", "GX-10", "教学改编"]:
		if ref.find(token) >= 0:
			return true
	return false

func _line_unlocked(line: Dictionary) -> bool:
	return revealed or _pre_reveal_ref_allowed(str(line.get("ref", "")))

func _claim_unlocked(claim: Dictionary) -> bool:
	return revealed or _pre_reveal_ref_allowed(str(claim.get("ref", "")))

# ---------------------------------------------------------------- 房间与人物

func _build_room() -> void:
	room = ImmersiveSite.build(data)
	room.name = "Room"
	add_child(room)
	for c in room.get_children():
		if c.name.begins_with("Fig_"):
			figures[str(c.name.trim_prefix("Fig_"))] = c
			for g in c.get_children():
				if g is Label3D:
					# 自由漫游时另建稳定的姓名牌；原姓名牌随姿态缩放，近景容易压到帽檐。
					(g as Label3D).visible = false
	for c in room.get_children():
		if c is Label3D:
			(c as Label3D).visible = false
	if visit_only:
		for id in figures:
			var fig := figures[id] as Node3D
			if fig == null:
				continue
			var display := str(fig.get_meta("figure_display", id))
			if display == "":
				continue
			var name_label := Label3D.new()
			name_label.name = "VisitName_" + str(id)
			name_label.text = display
			if Fonts.get_font() != null:
				name_label.font = Fonts.get_font()
			name_label.font_size = 22
			name_label.pixel_size = 0.0015
			name_label.fixed_size = true
			name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			name_label.no_depth_test = true
			name_label.outline_size = 5
			name_label.outline_modulate = Color(0.12, 0.08, 0.05, 0.92)
			name_label.modulate = Color(1.0, 0.91, 0.72)
			var fig_h := FigureV10.measured_aabb(fig).size.y * fig.scale.y
			name_label.position = Vector3(fig.position.x, fig_h + 0.03, fig.position.z)
			room.add_child(name_label)
	# 桌子上的马灯会挡住沙盘：移到桌角
	var tbl := room.find_child("MeetingTable", true, false)
	if tbl != null:
		for c in tbl.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh is SphereMesh:
				(c as Node3D).position = Vector3(0.82, 0.92, 0.42)
	# 会议室补光（原场景仅马灯，桌面预览过暗；XR 同样受益）
	var fill := OmniLight3D.new()
	fill.name = "RoomFill"
	fill.light_color = Color(1.0, 0.90, 0.74)
	fill.light_energy = 0.42
	fill.omni_range = 9.0
	fill.position = Vector3(0, 2.5, 1.6)
	fill.shadow_enabled = false
	add_child(fill)
	# Environment belongs to the active camera, not a competing WorldEnvironment.
	var key := SpotLight3D.new()
	key.name = "SandboxKey"
	key.light_color = Color(1.0, 0.94, 0.82)
	key.light_energy = 0.80
	key.spot_range = 4.0
	key.spot_angle = 42.0
	key.shadow_enabled = true
	key.position = Vector3(0.2, 2.4, 0.2)
	key.rotation_degrees = Vector3(-78, 8, 0)
	add_child(key)
	var table_light := OmniLight3D.new()
	table_light.name = "SandboxLight"
	table_light.light_color = Color(1.0, 0.96, 0.86)
	table_light.light_energy = 0.24
	table_light.omni_range = 2.2
	table_light.shadow_enabled = false
	table_light.position = Vector3(0, 1.18, HALL_CENTER_Z)
	add_child(table_light)
	var front_fill := OmniLight3D.new()
	front_fill.name = "FrontFill"
	front_fill.light_color = Color(1.0, 0.92, 0.80)
	front_fill.light_energy = 0.38
	front_fill.omni_range = 4.2
	front_fill.shadow_enabled = false
	front_fill.position = Vector3(0.0, 1.25, 1.05)
	add_child(front_fill)
	var fill2 := OmniLight3D.new()
	fill2.light_color = Color(0.85, 0.88, 1.0)
	fill2.light_energy = 0.18
	fill2.omni_range = 8.0
	fill2.position = Vector3(0, 2.2, -3.2)
	fill2.shadow_enabled = false
	add_child(fill2)
	# 发言者焦点灯：随当前发言者移动，帮助学生在空间中定位“谁在说话”
	speaker_light = OmniLight3D.new()
	speaker_light.name = "SpeakerFocus"
	speaker_light.light_color = Color(1.0, 0.88, 0.66)
	speaker_light.light_energy = 0.30
	speaker_light.omni_range = 1.8
	speaker_light.shadow_enabled = false
	speaker_light.visible = false
	add_child(speaker_light)

# ---------------------------------------------------------------- 沙盘

func _build_sandbox() -> void:
	var gg := GeoMap.new()
	gg.setup_from_meta(GLOBAL_META)
	var img: Image = ImageIO.load_image(GLOBAL_DEM)
	if img != null:
		gg.dem = img
		gg.dem_w = img.get_width()
		gg.dem_h = img.get_height()
	var gl := GeoMap.new()
	gl.setup_from_meta(ZG_META)
	var img2: Image = ImageIO.load_image(ZG_DEM)
	if img2 != null:
		gl.dem = img2
		gl.dem_w = img2.get_width()
		gl.dem_h = img2.get_height()
	sandbox = TableSandbox.new()
	sandbox.name = "TableSandbox"
	var river: Dictionary = _load_json(RIVER_JSON)
	sandbox.setup(gg, gl, locations, actions, routes, river.get("segments", []))
	sandbox.position = Vector3(0, TABLE_TOP + 0.035, HALL_CENTER_Z)
	sandbox.rotation_degrees.y = 0.0
	sandbox.location_pressed.connect(_on_sandbox_location)
	add_child(sandbox)

func _on_sandbox_location(lid: String, enter_obs: bool = true) -> void:
	var span := 10.0 if lid != "gouba" else 8.0
	sandbox.focus_on(lid, span)
	focus_lid = lid
	location_focused.emit(lid)
	if enter_obs:
		LearningRecord.log_event("v12_sandbox_focus", {"location": lid, "source": "sandbox_click"})
	# 沙盘点击与史料联动：面板 B 显示该地点的史料索引说明
	_show_location_evidence(lid)
	if enter_obs:
		location_requested.emit(lid)

func _observe_focus_location() -> void:
	if focus_lid == "":
		return
	# 先在会议内聚焦并更新地点史料；兼容 experience_hub 的调用方仍收到原信号。
	_on_sandbox_location(focus_lid, false)
	location_requested.emit(focus_lid)

func _show_location_evidence(lid: String) -> void:
	var loc := {}
	for l in locations:
		if str((l as Dictionary).get("location_id", "")) == lid:
			loc = l as Dictionary
	if loc.is_empty():
		return
	var sid := _snapshot_for(lid)
	var snap := _snapshot_by_id(sid)
	var txt := "[b]%s[/b] ｜ %s\n\n" % [str(loc.get("historical_name", lid)), str(loc.get("precision", ""))]
	txt += "[color=#6b563f]沙盘视角已聚焦此地（%s）。[/color]\n\n" % ("局部精细地形" if sandbox.source_tag == "local" else "整体地形（此地暂无精细地形）")
	if not snap.is_empty():
		txt += "%s\n\n" % str(snap.get("summary", ""))
		txt += "[b]当时可知[/b]\n"
		for x in snap.get("known", []):
			txt += "· %s\n" % str((x as Dictionary).get("text", ""))
		txt += "\n[b]尚未知[/b]\n"
		for x in snap.get("unknown", []):
			txt += "· %s\n" % str((x as Dictionary).get("text", ""))
	txt += "\n[color=#6b563f]定位：%s ｜ 不确定度 ±%d m ｜ 非官方审图[/color]" % [
		str(loc.get("source_class", "")), int(loc.get("uncertainty_m", 1000))]
	ev_title.text = "地点 · " + str(loc.get("historical_name", lid))
	ev_body.text = txt
	_sync_desktop_evidence()

func _snapshot_for(lid: String) -> String:
	for s in snapshots_data.get("snapshots", []):
		if str((s as Dictionary).get("location_id", "")) == lid:
			return str((s as Dictionary).get("id", ""))
	return ""

func _snapshot_by_id(sid: String) -> Dictionary:
	for s in snapshots_data.get("snapshots", []):
		if str((s as Dictionary).get("id", "")) == sid:
			return s as Dictionary
	return {}

# ---------------------------------------------------------------- 空间面板

func _theme() -> Theme:
	if _ui_theme != null:
		return _ui_theme
	_ui_theme = Theme.new()
	if Fonts.get_font() != null:
		_ui_theme.default_font = Fonts.get_font()
	_ui_theme.default_font_size = 26
	_ui_theme.set_color("font_color", "Label", C_INK)
	_ui_theme.set_color("font_color", "Button", C_INK)
	_ui_theme.set_color("font_hover_color", "Button", C_GOLD)
	_ui_theme.set_color("font_pressed_color", "Button", C_GOLD)
	_ui_theme.set_color("font_disabled_color", "Button", Color(0.55, 0.49, 0.40))
	_ui_theme.set_stylebox("normal", "Button", _style(Color(0.965, 0.932, 0.855), Color(0.60, 0.50, 0.36), 1, 4, 9))
	_ui_theme.set_stylebox("hover", "Button", _style(Color(1.0, 0.975, 0.905), C_GOLD, 1, 4, 9))
	_ui_theme.set_stylebox("pressed", "Button", _style(Color(0.90, 0.85, 0.74), C_GOLD, 1, 4, 9))
	_ui_theme.set_stylebox("focus", "Button", _style(Color(0.97, 0.94, 0.86), C_GOLD, 1, 4, 9))
	_ui_theme.set_stylebox("normal", "LineEdit", _style(Color(0.985, 0.962, 0.905), Color(0.62, 0.52, 0.38), 1, 4, 7))
	_ui_theme.set_stylebox("focus", "LineEdit", _style(Color(1.0, 0.98, 0.93), C_GOLD, 1, 4, 7))
	_ui_theme.set_color("font_color", "LineEdit", C_INK)
	_ui_theme.set_color("font_placeholder_color", "LineEdit", C_MUTED)
	_ui_theme.set_stylebox("panel", "PanelContainer", _style(C_BG, C_BORDER, 2, 5, 16))
	return _ui_theme

func _style(bg: Color, border: Color, bw: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb

func _label(t: String, size: int, color: Color, wrap: bool) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _rich(size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_active = true
	r.fit_content = false
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size + 2)
	r.add_theme_color_override("default_color", C_INK)
	r.meta_clicked.connect(_on_meta)
	return r

func _btn(text: String, size: int, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	return b

func _panel_root(p: SpatialPanel, resolution: Vector2i, size_m: Vector2, title: String) -> VBoxContainer:
	var vp: SubViewport = p.setup(title, size_m, resolution)
	var root := PanelContainer.new()
	root.theme = _theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp.add_child(root)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	root.add_child(v)
	if title != "":
		v.add_child(_label(title, 22, C_GOLD, true))
	return v

func _build_panels() -> void:
	# A：左，人物与当前发言
	panel_speaker = SpatialPanel.new()
	panel_speaker.name = "PanelSpeaker"
	# 回退到 5008f9c 之前：两块信息板在会议桌后方两侧，相机用 88° 广角整屋取景，
	# 人物在中央、面板在左右，避免当前版本窄视角把面板裁到屏幕外。
	panel_speaker.position = Vector3(-2.05, 1.42, -2.00)
	add_child(panel_speaker)
	var va := _panel_root(panel_speaker, Vector2i(760, 540), Vector2(0.86, 0.62), "与会人物 ｜ 当前发言")
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	va.add_child(top)
	sp_portrait = TextureRect.new()
	sp_portrait.custom_minimum_size = Vector2(140, 186)
	sp_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sp_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	top.add_child(sp_portrait)
	var meta := VBoxContainer.new()
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_theme_constant_override("separation", 4)
	top.add_child(meta)
	sp_name = _label("—", 34, C_INK, true)
	meta.add_child(sp_name)
	sp_stance = _label("", 20, C_GOLD, true)
	meta.add_child(sp_stance)
	meta.add_child(_label("公版肖像；非 1935 现场照", 13, C_MUTED, true))
	sp_text = _rich(20)
	sp_text.custom_minimum_size = Vector2(0, 132)
	sp_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	va.add_child(sp_text)
	sp_chips = HFlowContainer.new()
	sp_chips.add_theme_constant_override("h_separation", 6)
	sp_chips.add_theme_constant_override("v_separation", 4)
	va.add_child(sp_chips)
	# B：右，史料/观点/地点
	panel_evidence = SpatialPanel.new()
	panel_evidence.name = "PanelEvidence"
	panel_evidence.position = Vector3(2.05, 1.42, -2.00)
	add_child(panel_evidence)
	var vb := _panel_root(panel_evidence, Vector2i(720, 520), Vector2(0.78, 0.58), "史料与观点")
	ev_title = _label("史料依据", 24, C_GOLD, true)
	vb.add_child(ev_title)
	ev_buttons = HFlowContainer.new()
	ev_buttons.add_theme_constant_override("h_separation", 6)
	ev_buttons.add_theme_constant_override("v_separation", 4)
	vb.add_child(ev_buttons)
	ev_body = _rich(21)
	ev_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(ev_body)
	# C：桌前右侧，节拍与判断（V17 演示修正：整板进入 16:9 视野，按钮可点）
	panel_control = SpatialPanel.new()
	panel_control.name = "PanelControl"
	panel_control.position = Vector3(1.36, 1.00, -0.42)
	add_child(panel_control)
	var vc := _panel_root(panel_control, Vector2i(960, 420), Vector2(0.86, 0.36), "")
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	vc.add_child(head)
	ct_beat = _label("第 1 / 9 段", 21, C_GOLD, false)
	head.add_child(ct_beat)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_btn("← 上一段", 18, func() -> void: set_beat(current_beat - 1, true)))
	head.add_child(_btn("下一段 →", 18, func() -> void: set_beat(current_beat + 1, true)))
	var obs_btn := _btn("展开局部地形", 18, _observe_focus_location)
	head.add_child(obs_btn)
	head.add_child(_btn("结束并导出", 18, func() -> void: export_requested.emit()))
	# 桌边时间轴：7 个历史节点（锁定状态由总控下发）
	node_row = HFlowContainer.new()
	node_row.add_theme_constant_override("h_separation", 4)
	node_row.add_theme_constant_override("v_separation", 3)
	vc.add_child(node_row)
	var ops := HFlowContainer.new()
	ops.add_theme_constant_override("h_separation", 5)
	ops.add_theme_constant_override("v_separation", 3)
	vc.add_child(ops)
	var group := ButtonGroup.new()
	for pair in [["支持进攻", "support"], ["反对进攻", "oppose"], ["信息不足", "insufficient"]]:
		var b2 := Button.new()
		b2.text = str(pair[0])
		b2.toggle_mode = true
		b2.button_group = group
		b2.add_theme_font_size_override("font_size", 19)
		b2.custom_minimum_size = Vector2(112, 36)
		var key := str(pair[1])
		b2.pressed.connect(func() -> void: pending_stance = key)
		ops.add_child(b2)
		ct_stance_buttons[key] = b2
	ct_judge_btn = _btn("提交判断", 18, _submit_judgment)
	ct_judge_btn.custom_minimum_size = Vector2(110, 36)
	ct_judge_btn.add_theme_font_size_override("font_size", 19)
	ops.add_child(ct_judge_btn)
	ct_reveal_btn = _btn("揭示 3/11 之后", 18, _reveal)
	ct_reveal_btn.custom_minimum_size = Vector2(150, 36)
	ct_reveal_btn.add_theme_font_size_override("font_size", 19)
	ct_reveal_btn.visible = false
	ops.add_child(ct_reveal_btn)
	ct_plan_btn = _btn("画推演线", 18, _toggle_plan)
	ct_plan_btn.custom_minimum_size = Vector2(96, 30)
	ops.add_child(ct_plan_btn)
	ct_clear_btn = _btn("清除推演", 18, _clear_plan)
	ops.add_child(ct_clear_btn)
	var jrow := HBoxContainer.new()
	jrow.add_theme_constant_override("separation", 6)
	vc.add_child(jrow)
	ct_reason = LineEdit.new()
	ct_reason.placeholder_text = "判断理由（可写 GX 编号）"
	ct_reason.add_theme_font_size_override("font_size", 19)
	ct_reason.custom_minimum_size = Vector2(0, 34)
	ct_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow.add_child(ct_reason)
	ct_missing = LineEdit.new()
	ct_missing.placeholder_text = "还缺什么信息"
	ct_missing.add_theme_font_size_override("font_size", 19)
	ct_missing.custom_minimum_size = Vector2(0, 34)
	ct_missing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jrow.add_child(ct_missing)
	ct_status = _label("", 15, C_MUTED, true)
	vc.add_child(ct_status)
	# 面板朝向玩家（世界锁定，不随头部转动）
	_face_player(panel_speaker, Vector3(0.0, 1.5, 0.12))
	_face_player(panel_evidence, Vector3(0.0, 1.5, 0.12))
	_face_player(panel_control, Vector3(0.0, 1.5, 0.12))
	# 回退到 5008f9c 之前的桌面形态：保留三块空间面板，不再默认弹出三栏“会议手记”。
	# 会议推进放在常驻底部控制条里，避免学生找不到“下一步”。
	_build_meeting_hud()


func _build_meeting_hud() -> void:
	meeting_hud = CanvasLayer.new()
	meeting_hud.name = "MeetingHud"
	meeting_hud.layer = 72
	add_child(meeting_hud)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme()
	meeting_hud.add_child(root)
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 18
	bar.offset_right = -18
	bar.offset_top = -78
	bar.offset_bottom = -12
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.add_theme_stylebox_override("panel", _style(Color(0.06, 0.055, 0.045, 0.92), Color(0.48, 0.39, 0.27), 1, 6, 10))
	root.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	hud_beat = _label("会议 · 第 1 / 9 段", 18, Color(0.95, 0.88, 0.70), true)
	hud_beat.custom_minimum_size = Vector2(205, 0)
	row.add_child(hud_beat)
	hud_prev = _btn("← 上一段", 16, func() -> void: set_beat(current_beat - 1, true))
	hud_prev.custom_minimum_size = Vector2(96, 34)
	row.add_child(hud_prev)
	hud_next = _btn("下一段 →", 16, _next_beat)
	hud_next.custom_minimum_size = Vector2(104, 34)
	row.add_child(hud_next)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	hud_hint = _label("固定座席：WASD 走动 · 右键拖动环视 · ← → 翻段 · 提交判断后继续", 14,
		Color(0.78, 0.72, 0.60), true)
	hud_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_hint.custom_minimum_size = Vector2(360, 0)
	row.add_child(hud_hint)
	var exit_btn := _btn("返回研究室（Esc）", 16, func() -> void: exit_requested.emit())
	exit_btn.custom_minimum_size = Vector2(150, 34)
	row.add_child(exit_btn)
	hud_toast = _label("", 18, Color(1.0, 0.92, 0.74), true)
	hud_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hud_toast.offset_left = -330
	hud_toast.offset_right = 330
	hud_toast.offset_top = 18
	hud_toast.offset_bottom = 78
	hud_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hud_toast.add_theme_stylebox_override("normal", _style(Color(0.05, 0.045, 0.038, 0.90), Color(0.50, 0.38, 0.22), 1, 7, 9))
	hud_toast.visible = false
	root.add_child(hud_toast)


func _next_beat() -> void:
	var bs := _beats()
	if current_beat >= bs.size() - 1:
		_show_toast("已经是最后一段。按 Esc 返回研究室。")
		return
	# B5 是表决门禁：不提交判断时 set_beat 会原地 clamp 到 4，
	# 旧版只表现为“点了没反应”，学生以为卡死/等老师。这里明确说清下一步。
	if current_beat == 4 and not revealed and judgments.is_empty():
		_show_toast("先在右侧选立场、写理由并提交判断；提交后才能揭示 3/11 之后。")
		set_status("先提交判断，再进入 3/11 之后。")
		return
	set_beat(current_beat + 1, true)


func _show_toast(text: String) -> void:
	if hud_toast == null:
		return
	hud_toast.text = text
	hud_toast.visible = true
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(5.0)
	_toast_tween.tween_callback(func() -> void: hud_toast.visible = false)


func _show_intro_hint() -> void:
	if not is_visible_in_tree() or visit_only or _is_xr_view():
		return
	_show_toast("固定座席会议：WASD 走动，右键拖动环视；用底部「下一段 →」推进，不必等老师。")


func _refresh_meeting_hud() -> void:
	if hud_beat == null:
		return
	var total := _beats().size()
	hud_beat.text = "会议 · 第 %d / %d 段" % [current_beat + 1, total]
	if current_beat >= total - 1:
		hud_next.text = "已到最后一段"
		hud_next.disabled = true
	else:
		hud_next.disabled = false
		if current_beat == 4 and not revealed and judgments.is_empty():
			hud_next.text = "下一段（先提交）"
		else:
			hud_next.text = "下一段 →"
	hud_prev.disabled = current_beat <= 0

func _build_desktop_notes() -> void:
	desktop_layer = CanvasLayer.new()
	desktop_layer.name = "MeetingNotesLayer"
	desktop_layer.layer = 80
	add_child(desktop_layer)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.theme = _theme()
	desktop_layer.add_child(host)
	desktop_toggle = _btn("会议手记 ｜ J 打开", 19, _toggle_desktop_notes)
	desktop_toggle.position = Vector2(18, 18)
	desktop_toggle.custom_minimum_size = Vector2(560, 44)
	host.add_child(desktop_toggle)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.03, 0.025, 0.70)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	desktop_drawer = PanelContainer.new()
	desktop_drawer.theme = _theme()
	desktop_drawer.anchor_left = 0.025
	desktop_drawer.anchor_top = 0.055
	desktop_drawer.anchor_right = 0.975
	desktop_drawer.anchor_bottom = 0.955
	desktop_drawer.offset_left = 0
	desktop_drawer.offset_top = 0
	desktop_drawer.offset_right = 0
	desktop_drawer.offset_bottom = 0
	desktop_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(backdrop)
	host.add_child(desktop_drawer)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	desktop_drawer.add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	root.add_child(head)
	head.add_child(_label("会议手记", 28, C_GOLD, false))
	desktop_question = _label("当前问题：—", 19, C_INK, true)
	desktop_question.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(desktop_question)
	head.add_child(_btn("收起（J / Esc）", 17, _close_desktop_notes))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 0.95
	left.add_child(_label("与会人物", 21, C_GOLD, false))
	desktop_person = _label("—", 25, C_INK, true)
	left.add_child(desktop_person)
	desktop_speaker = _rich(19)
	desktop_speaker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(desktop_speaker)
	columns.add_child(left)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 1.15
	mid.add_child(_label("史料与观点", 21, C_GOLD, false))
	desktop_ev_title = _label("史料依据", 20, C_INK, true)
	mid.add_child(desktop_ev_title)
	desktop_ev_buttons = HFlowContainer.new()
	desktop_ev_buttons.add_theme_constant_override("h_separation", 6)
	desktop_ev_buttons.add_theme_constant_override("v_separation", 5)
	mid.add_child(desktop_ev_buttons)
	desktop_ev_body = _rich(17)
	desktop_ev_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_child(desktop_ev_body)
	columns.add_child(mid)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.10
	right.add_child(_label("讨论与判断", 21, C_GOLD, false))
	desktop_beat = _label("第 1 / 9 段", 19, C_INK, true)
	right.add_child(desktop_beat)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 5)
	nav.add_child(_btn("← 上一段", 16, func() -> void: set_beat(current_beat - 1, true)))
	nav.add_child(_btn("下一段 →", 16, func() -> void: set_beat(current_beat + 1, true)))
	nav.add_child(_btn("观察沙盘", 16, _observe_focus_location))
	right.add_child(nav)
	desktop_node_row = HFlowContainer.new()
	desktop_node_row.add_theme_constant_override("h_separation", 4)
	desktop_node_row.add_theme_constant_override("v_separation", 3)
	right.add_child(desktop_node_row)
	var stance := HBoxContainer.new()
	stance.add_theme_constant_override("separation", 5)
	var stance_group := ButtonGroup.new()
	for pair in [["支持进攻", "support"], ["反对进攻", "oppose"], ["信息不足", "insufficient"]]:
		var sb := Button.new()
		sb.text = str(pair[0])
		sb.toggle_mode = true
		sb.button_group = stance_group
		sb.add_theme_font_size_override("font_size", 16)
		sb.custom_minimum_size = Vector2(0, 34)
		var skey := str(pair[1])
		sb.pressed.connect(func() -> void: pending_stance = skey)
		stance.add_child(sb)
		desktop_stance_buttons[skey] = sb
	right.add_child(stance)
	var inputs := HBoxContainer.new()
	inputs.add_theme_constant_override("separation", 6)
	desktop_reason = LineEdit.new()
	desktop_reason.placeholder_text = "判断理由（≥8字，可写 GX 编号）"
	desktop_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desktop_reason.add_theme_font_size_override("font_size", 17)
	inputs.add_child(desktop_reason)
	desktop_missing = LineEdit.new()
	desktop_missing.placeholder_text = "还缺什么信息"
	desktop_missing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desktop_missing.add_theme_font_size_override("font_size", 17)
	inputs.add_child(desktop_missing)
	right.add_child(inputs)
	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 5)
	actions_row.add_child(_btn("提交判断", 16, _submit_judgment))
	desktop_reveal_btn = _btn("主动揭示 3/11 之后", 16, _reveal)
	actions_row.add_child(desktop_reveal_btn)
	actions_row.add_child(_btn("结束并返室", 16, func() -> void: exit_requested.emit()))
	right.add_child(actions_row)
	desktop_status = _label("先读史料，再选择立场。", 16, C_MUTED, true)
	right.add_child(desktop_status)
	columns.add_child(right)
	# 两套输入框只共享文本，不复制判断逻辑；桌面输入也能直接调用原提交函数。
	ct_reason.text_changed.connect(func(v: String) -> void:
		if desktop_reason != null and desktop_reason.text != v: desktop_reason.text = v)
	ct_missing.text_changed.connect(func(v: String) -> void:
		if desktop_missing != null and desktop_missing.text != v: desktop_missing.text = v)
	desktop_reason.text_changed.connect(func(v: String) -> void:
		if ct_reason != null and ct_reason.text != v: ct_reason.text = v)
	desktop_missing.text_changed.connect(func(v: String) -> void:
		if ct_missing != null and ct_missing.text != v: ct_missing.text = v)
	backdrop.visible = false
	desktop_drawer.visible = false
	desktop_layer.visible = not _is_xr_view()

func _toggle_desktop_notes() -> void:
	if desktop_drawer == null:
		return
	_set_desktop_notes_visible(not desktop_drawer.visible)

func _close_desktop_notes() -> void:
	_set_desktop_notes_visible(false)

func _set_desktop_notes_visible(open: bool) -> void:
	if desktop_drawer == null:
		return
	desktop_drawer.visible = open
	var host := desktop_drawer.get_parent()
	if host != null and host.get_child_count() > 0:
		var backdrop := host.get_child(1) as ColorRect
		if backdrop != null:
			backdrop.visible = open
	if desktop_toggle != null:
		desktop_toggle.text = "关闭会议手记 ｜ J" if open else "会议手记 ｜ J 打开"
	if open:
		_sync_desktop_notes()

func _sync_desktop_notes() -> void:
	if desktop_question != null and not _beats().is_empty():
		var b := _beat(current_beat)
		desktop_question.text = "当前问题：%s" % str(b.get("question", ""))
		if desktop_toggle != null and not desktop_drawer.visible:
			desktop_toggle.text = "会议手记 ｜ J 打开 · " + _ellipsis(str(b.get("question", "")), 30)
	if desktop_beat != null:
		desktop_beat.text = ct_beat.text if ct_beat != null else "第 %d / %d 段" % [current_beat + 1, _beats().size()]
	if desktop_status != null and ct_status != null:
		desktop_status.text = ct_status.text
	if desktop_reveal_btn != null and ct_reveal_btn != null:
		desktop_reveal_btn.visible = ct_reveal_btn.visible


func _face_player(p: Node3D, target: Vector3) -> void:
	var dir := target - p.global_position
	if dir.length() < 0.001:
		return
	# 四边形正面为 +Z：look_at 使 -Z 指向目标，因此再绕 Y 转 180°
	p.look_at(target, Vector3.UP)
	p.rotate_y(PI)
	# 轻微俯仰，避免面板过于竖直（文字仍正对玩家）
	p.rotate_x(deg_to_rad(-6.0))

# ---------------------------------------------------------------- 桌面控制面板
## 桌面（非 XR）把会议控制板固定在相机前：整板可见、不透视压缩、可直接点选。
## XR 保持世界锁定面板（转头可看），不改动其位置。
func _attach_control_panel_to_camera() -> void:
	if cam == null:
		return
	# 回退：桌面端重新显示旧版三维操作板。空间面板已经过 V17 视野校正，
	# 不再用默认收起的“会议手记”替代它。
	panel_control.visible = true

# ---------------------------------------------------------------- 相机

func _build_camera() -> void:
	cam = Camera3D.new()
	cam.name = "PreviewCamera"
	cam.fov = 88.0
	cam.position = Vector3(0.0, 1.80, 0.02)
	cam.environment = ImmersiveSite.viewing_environment()
	add_child(cam)
	cam.basis = Basis.looking_at(Vector3(0.0, 0.95, -1.35) - cam.position, Vector3.UP)
	# 真 XR 由 Study/XRRig 的 XRCamera3D 跟踪；PreviewCamera 只服务桌面回退。
	if not _is_xr_view():
		cam.make_current()

func _is_xr_view() -> bool:
	return get_viewport() != null and get_viewport().use_xr

func set_xr_mode(active: bool) -> void:
	# 研究室在会议期间保留 XROrigin3D/双手；这里只关闭会内的桌面抢镜相机。
	if cam == null:
		return
	cam.current = not active and not _is_xr_view()
	cam.visible = not active

# ---------------------------------------------------------------- Beat 状态

const BEAT_TIME := {"B1": 10.0, "B2": 10.05, "B3": 10.2, "B4": 10.2,
	"B5": 10.6, "B6": 10.9, "B7": 11.05, "B8": 11.2, "B9": 16.0}

func set_beat(i: int, log_view: bool) -> void:
	var bs := _beats()
	if i < 0 or i >= bs.size():
		return
	# B6-B9 是判断后的“当时之后/后来确认”材料；未完成 B5 判断并主动揭示前，
	# 无论是下一拍按钮、键盘还是外部直接调用，都不能跳过门禁。
	if not revealed and i >= 5:
		i = 4
	current_beat = i
	var b := _beat(i)
	if sandbox != null:
		var bid0 := str(b.get("id", ""))
		var t0: float = float(BEAT_TIME.get(bid0, 10.0))
		if bid0 == "B9" and not revealed:
			t0 = 11.2
		sandbox.set_time(t0)
	ct_beat.text = "第 %d / %d 段 ｜ %s" % [i + 1, bs.size(), str(b.get("time_label", ""))]
	_update_speaker(b)
	_update_evidence(b)
	if not _suppress_beat_focus:
		_focus_sandbox_for_beat(b)
	var is_j := str(b.get("id", "")) == "B5" or str(b.get("id", "")) == "B9"
	ct_judge_btn.visible = is_j
	ct_reason.editable = is_j
	ct_missing.editable = is_j
	for k in ct_stance_buttons:
		(ct_stance_buttons[k] as Button).disabled = not is_j
	node_row.visible = not is_j
	if ct_plan_btn != null:
		ct_plan_btn.visible = not is_j
	if ct_clear_btn != null:
		ct_clear_btn.visible = not is_j
	if not is_j:
		ct_status.text = "先读左右两块面板的材料，进入表决阶段后可提交判断。"
	elif not revealed and judgments.is_empty():
		ct_status.text = "选立场并写下理由，提交后可主动揭示。"

	if desktop_reason != null:
		desktop_reason.editable = is_j
	if desktop_missing != null:
		desktop_missing.editable = is_j
	for k in desktop_stance_buttons:
		(desktop_stance_buttons[k] as Button).disabled = not is_j
	if desktop_node_row != null:
		desktop_node_row.visible = not is_j
	_log_view(b)
	_sync_desktop_notes()
	_refresh_meeting_hud()

func _log_view(b: Dictionary) -> void:
	LearningRecord.log_event("gouba_beat_viewed", {
		"beat": str(b.get("id", "")), "order": current_beat + 1,
		"source": "v12_vr_meeting", "snapshot": focus_lid})

func _update_speaker(b: Dictionary) -> void:
	var who: Array = b.get("who", [])
	var display := "这一段没有单独发言"
	var stance := "会后复盘：由学生自行判断"
	var pid := ""
	if not who.is_empty():
		var rec := _person_for_viewpoint(str(who[0]))
		pid = str(rec.get("person_id", ""))
		display = _speaker_person(b)
		var vp := _viewpoint(str(who[0]))
		stance = "%s ｜ %s" % [str(vp.get("stance", "")), str(vp.get("identity", ""))]
	sp_name.text = display
	sp_stance.text = stance
	sp_portrait.texture = _portrait_tex(pid) if pid != "" else null
	sp_portrait.visible = sp_portrait.texture != null
	var line := ""
	for ln in b.get("lines", []):
		var l := ln as Dictionary
		if _line_unlocked(l) and str(l.get("person", "")) != "" and str(l.get("person", "")) != "教学改编（非史实原话）":
			line = str(l.get("text", ""))
			break
	if line == "" and not (b.get("lines", []) as Array).is_empty():
		for ln in b.get("lines", []):
			var l := ln as Dictionary
			if _line_unlocked(l):
				line = str(l.get("text", ""))
				break
	if line == "":
		line = str(b.get("student_instruction", "当前时点无可核实逐字发言，可查看观点卡与史料出处。"))
	var txt := "[b]%s[/b]\n" % str(b.get("title", ""))
	txt += "[color=#6b563f]%s[/color]\n\n" % str(b.get("question", ""))
	txt += "[font_size=18]%s[/font_size]" % _ellipsis(line, 110)
	sp_text.text = txt
	if desktop_person != null:
		desktop_person.text = display
	if desktop_speaker != null:
		desktop_speaker.text = txt
	# 地名 chips：从本拍文本抽取
	for c in sp_chips.get_children():
		c.queue_free()
	var aliases: Dictionary = snapshots_data.get("location_aliases", {})
	sp_chips.add_child(_label("地点：", 16, C_MUTED, false))
	for k in aliases:
		var name := str(k)
		if _beat_text(b).find(name) >= 0:
			var lid := str(aliases[k])
			var btn := _btn("◇ " + _display_name(lid, name), 17, func() -> void: _on_sandbox_location(lid, false))
			btn.custom_minimum_size = Vector2(0, 30)
			sp_chips.add_child(btn)
	_update_speaker_focus(pid)
	_sync_desktop_notes()

func _update_speaker_focus(pid: String) -> void:
	var alive := false
	for fid in figures:
		var fig := figures[fid] as Node3D
		if fig == null or not fig.visible:
			continue
		var is_on: bool = str(fid) == pid
		FigureV10.set_speaking(fig, is_on)
		if is_on:
			alive = true
			if cam != null:
				FigureV10.gaze_at(fig, cam.global_position)
			if speaker_light != null:
				speaker_light.global_position = fig.global_position + Vector3(0, 1.55, 0.18)
		else:
			FigureV10.gaze_at(fig, Vector3(0, 0.95, HALL_CENTER_Z))
	if speaker_light != null:
		speaker_light.visible = alive

func _beat_text(b: Dictionary) -> String:
	var t := str(b.get("title", "")) + " " + str(b.get("question", "")) + " " + str(b.get("note", ""))
	for ln in b.get("lines", []):
		t += " " + str((ln as Dictionary).get("text", ""))
	return t

func _display_name(lid: String, fallback: String) -> String:
	for s in snapshots_data.get("snapshots", []):
		if str((s as Dictionary).get("location_id", "")) == lid:
			return str((s as Dictionary).get("short", fallback))
	return fallback

func _portrait_tex(pid: String) -> Texture2D:
	for p in portraits.get("persons", []) + portraits.get("groups", []):
		var rec := p as Dictionary
		if str(rec.get("person_id", "")) == pid:
			var path := str(rec.get("asset", ""))
			if path != "" and ResourceLoader.exists(path):
				return load(path) as Texture2D
	return null

func _ellipsis(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n) + "…"

func _update_evidence(b: Dictionary) -> void:
	for c in ev_buttons.get_children():
		c.queue_free()
	if desktop_ev_buttons != null:
		for c in desktop_ev_buttons.get_children():
			c.queue_free()
	ev_title.text = "史料依据（%d）" % (b.get("evidence", []) as Array).size()
	if desktop_ev_title != null:
		desktop_ev_title.text = ev_title.text
	var vp := _viewpoint(str((b.get("who", []) as Array)[0])) if not (b.get("who", []) as Array).is_empty() else {}
	if not vp.is_empty():
		var vp_cb: Callable = func() -> void: _show_viewpoint(str(vp.get("id", "")))
		ev_buttons.add_child(_btn("观点卡：" + str(vp.get("person", "")), 17, vp_cb))
		if desktop_ev_buttons != null:
			desktop_ev_buttons.add_child(_btn("观点卡：" + str(vp.get("person", "")), 17, vp_cb))
	for e in b.get("evidence", []):
		var ev := _evidence(str(e))
		if ev.is_empty():
			continue
		var gx := str(ev.get("gx", e))
		if not _evidence_unlocked(gx):
			continue
		var ev_cb: Callable = func() -> void: _show_evidence(gx)
		ev_buttons.add_child(_btn(gx + " 史料卡", 17, ev_cb))
		if desktop_ev_buttons != null:
			desktop_ev_buttons.add_child(_btn(gx + " 史料卡", 17, ev_cb))
	ev_body.text = "[color=#5c4a38]点击上方编号查看史料原文或人物观点；点击对话中的地点（左侧面板◇按钮）或桌上地点标记，沙盘会聚焦到该地。[/color]

[color=#8c2f24]■[/color] 红军行动　[color=#2f4d8c]■[/color] 国民党军　[color=#b8641e]┄[/color] 史料示意路线　[color=#2f8fb0]┄[/color] 学生推演（非史实）　[color=#8c6a1e]✚[/color] 交战地点

[color=#6b563f]%s[/color]" % (sandbox.scale_note() if sandbox != null else "")
	_sync_desktop_evidence()

func _on_meta(url: Variant) -> void:
	var u := str(url)
	if u.begins_with("gx:"):
		_show_evidence(u.substr(3))
	elif u.begins_with("vp:"):
		_show_viewpoint(u.substr(3))

func _show_evidence(gx: String) -> void:
	if not _evidence_unlocked(gx):
		ev_title.text = "史料卡尚未解锁"
		ev_body.text = "先完成第 5 段（表决）的判断，再主动揭示 3/11 之后的材料。"
		_sync_desktop_evidence()
		return
	var ev := _evidence(gx)
	if ev.is_empty():
		ev_title.text = gx + " 出处注记"
		ev_body.text = "这里只收录可查的原文史料（GX-01/04/07/08/09/13/20）；该编号仅作出处注记，不代拟原文。"
		_sync_desktop_evidence()
		return
	viewed_evidence[gx] = true
	LearningRecord.log_event("gouba_source_viewed", {"gx": gx, "beat": str(_beat(current_beat).get("id", "")), "origin": "v12_vr_meeting"})
	ev_title.text = "%s ｜ %s" % [str(ev.get("label", "")), gx]
	ev_body.text = "%s\n\n[color=#6b563f]出处：%s\n%s[/color]\n\n[color=#5c4a38]材料层级：%s ｜ 证据等级：%s[/color]" % [
		str(ev.get("text", "")), str(ev.get("ref", "")), str(ev.get("url", "")),
		_material_badge(ev), str(ev.get("grade", ""))]
	_sync_desktop_evidence()

func _show_viewpoint(vid: String) -> void:
	var vp := _viewpoint(vid)
	if vp.is_empty():
		return
	viewed_viewpoints[vid] = true
	LearningRecord.log_event("gouba_viewpoint_viewed", {"viewpoint": vid, "beat": str(_beat(current_beat).get("id", "")), "source": "v12_vr_meeting"})
	var t := "[b]%s[/b] ｜ %s\n\n" % [str(vp.get("person", "")), str(vp.get("stance", ""))]
	if revealed:
		t += "%s\n\n" % str(vp.get("summary", ""))
	else:
		t += "[color=#6b563f]当时可用材料概述（非现场逐字记录）：[/color]\n\n"
	for c in vp.get("claims", []):
		var cl := c as Dictionary
		if not _claim_unlocked(cl):
			continue
		t += "· [%s] %s [color=#6b563f]（%s）[/color]\n" % [
			_material_badge(cl, str(cl.get("type", "B"))), str(cl.get("text", "")), str(cl.get("ref", ""))]
	if not revealed:
		t += "\n[color=#8c2f24]后来回忆与 3/11 之后结果待主动揭示。[/color]"
	ev_title.text = "观点卡 · " + str(vp.get("person", ""))
	ev_body.text = t
	_sync_desktop_evidence()

func _sync_desktop_evidence() -> void:
	if desktop_ev_title != null and ev_title != null:
		desktop_ev_title.text = ev_title.text
	if desktop_ev_body != null and ev_body != null:
		desktop_ev_body.text = ev_body.text

func _evidence_unlocked(gx: String) -> bool:
	if revealed:
		return true
	var first_idx := -1
	for idx in _beats().size():
		var row := _beats()[idx] as Dictionary
		for item in row.get("evidence", []):
			if str(item) == gx:
				first_idx = idx
				break
		if first_idx >= 0:
			break
	return first_idx < 0 or first_idx < 5

func _focus_sandbox_for_beat(b: Dictionary) -> void:
	var bid := str(b.get("id", ""))
	var sid := str((snapshots_data.get("beat_snapshot_map", {}) as Dictionary).get(bid, ""))
	var snap := _snapshot_by_id(sid)
	if snap.is_empty():
		return
	var lid := str(snap.get("location_id", ""))
	if lid == "":
		return
	var span := 10.0 if lid != "gouba" else 8.0
	if str(b.get("id", "")) == "B9":
		span = 46.0
	sandbox.focus_on(lid, span)
	focus_lid = lid

## 总控下发 7 个节点与解锁状态，重建桌边时间轴
func configure_nodes(list: Array, revealed_state: bool) -> void:
	_node_list = list
	_nodes_revealed = revealed_state
	revealed = revealed_state
	if node_row == null:
		return
	for c in node_row.get_children():
		c.queue_free()
	node_buttons.clear()
	if desktop_node_row != null:
		for c in desktop_node_row.get_children():
			c.queue_free()
	desktop_node_buttons.clear()
	for n in list:
		var node := n as Dictionary
		var nid := str(node.get("id", ""))
		var locked: bool = str(node.get("status", "")) == "gated" and not revealed_state
		var b := Button.new()
		b.text = "%d %s%s" % [int(node.get("order", 0)), _short(str(node.get("title", "")), 6),
			" [锁]" if locked else ""]
		b.disabled = locked
		b.add_theme_font_size_override("font_size", 16)
		b.custom_minimum_size = Vector2(0, 28)
		b.tooltip_text = str(node.get("date_label", ""))
		b.pressed.connect(func() -> void: node_requested.emit(nid))
		node_row.add_child(b)
		node_buttons[nid] = b
		if desktop_node_row != null:
			var db := Button.new()
			db.text = b.text
			db.disabled = locked
			db.add_theme_font_size_override("font_size", 15)
			db.custom_minimum_size = Vector2(0, 28)
			db.tooltip_text = b.tooltip_text
			db.pressed.connect(func() -> void: node_requested.emit(nid))
			desktop_node_row.add_child(db)
			desktop_node_buttons[nid] = db
	if ct_status != null and ct_status.text == "":
		ct_status.text = "桌边沙盘：点地点看局部地形；第 4 个节点是本次会议，其余要等揭示后才解锁。"

func set_status(text: String) -> void:
	if ct_status != null:
		ct_status.text = text
	if desktop_status != null:
		desktop_status.text = text

func _short(s: String, n: int) -> String:
	return s if s.length() <= n else s.substr(0, n - 1) + "…"

# ---------------------------------------------------------------- 判断

func _toggle_plan() -> void:
	plan_mode = not plan_mode
	if ct_plan_btn != null:
		ct_plan_btn.text = "推演线：点击沙盘两点" if plan_mode else "画推演线"
	if ct_status != null:
		ct_status.text = "推演模式：在沙盘上点两个点画线（青色虚线=非史实）；再点按钮退出。" if plan_mode else ""

func _clear_plan() -> void:
	if sandbox != null:
		sandbox.clear_plan()
		ct_status.text = "已清除学生推演线。"
		LearningRecord.log_event("v12_plan_cleared", {"beat": str(_beat(current_beat).get("id", ""))})

func _submit_judgment() -> void:
	var b := _beat(current_beat)
	var bid := str(b.get("id", ""))
	if bid != "B5" and bid != "B9":
		set_status("请在表决或复盘阶段提交判断。")
		return
	var using_notebook := desktop_drawer != null and desktop_drawer.is_visible_in_tree()
	var reason_field := desktop_reason if using_notebook else ct_reason
	var missing_field := desktop_missing if using_notebook else ct_missing
	var reason := reason_field.text.strip_edges()
	if pending_stance == "":
		set_status("请先选择一项立场。")
		return
	if reason.length() < 8:
		set_status("请用至少 8 个字写下理由。")
		return
	# 与对话版同一个提交门槛：两条理由、写到时间和援军、不接受只写能打／不能打
	var problem: String = preload("res://scripts/prototype/gouba_dialogue.gd")._judgment_problem(reason)
	if problem != "":
		set_status(problem)
		return
	var rec := {
		"beat_id": bid, "beat_order": current_beat + 1, "stance": pending_stance,
		"text": reason, "missing": missing_field.text.strip_edges(),
		"time_label": str(b.get("time_label", "")),
	}
	judgments.append(rec)
	LearningRecord.log_event("gouba_judgment", {
		"text": reason, "stance": pending_stance, "missing": rec["missing"],
		"beat": bid, "source": "v12_vr_meeting"})
	var stance_names := {"support": "支持进攻", "oppose": "反对进攻", "insufficient": "信息不足"}
	ct_status.text = "已记录判断（%s）。可点“揭示 3/11 之后”查看后续。" % str(stance_names.get(str(rec["stance"]), str(rec["stance"])))
	ct_reveal_btn.visible = true
	if desktop_reveal_btn != null:
		desktop_reveal_btn.visible = true
	if desktop_status != null:
		desktop_status.text = ct_status.text
	judgment_submitted.emit(rec)

func _reveal() -> void:
	if revealed:
		return
	if judgments.is_empty():
		ct_status.text = "请先在第 5 段（表决）提交立场与理由，再主动揭示 3/11 之后。"
		if desktop_status != null:
			desktop_status.text = ct_status.text
		return
	revealed = true
	for nid in node_buttons:
		(node_buttons[nid] as Button).disabled = false
	for nid in desktop_node_buttons:
		(desktop_node_buttons[nid] as Button).disabled = false
	if sandbox != null:
		sandbox.set_time(16.0)
	LearningRecord.log_event("gouba_reveal", {"beat": str(_beat(current_beat).get("id", "")), "source": "v12_vr_meeting"})
	ct_status.text = "已揭示：3/11 凌晨指令取消进攻；3/15 鲁班场战斗未克；3/16 三渡赤水。"
	if desktop_status != null:
		desktop_status.text = ct_status.text
	reveal_requested.emit()
	set_beat(8, true)

# ---------------------------------------------------------------- 输入（桌面 + XR）

func _unhandled_input(event: InputEvent) -> void:
	if visit_only:
		if event is InputEventKey and event.pressed and not (event as InputEventKey).echo:
			if (event as InputEventKey).keycode == KEY_ESCAPE:
				# 先标记已处理再发信号：监听方若同步切场景，本节点会立刻离树。
				get_viewport().set_input_as_handled()
				exit_requested.emit()
			return
		if event is InputEventMouseButton:
			var vmb := event as InputEventMouseButton
			if vmb.button_index == MOUSE_BUTTON_RIGHT:
				_look_dragging = vmb.pressed
				if vmb.pressed:
					_update_look_from_camera()
				get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseMotion and _look_dragging:
			var vmm := event as InputEventMouseMotion
			_look_yaw -= vmm.relative.x * 0.0032
			_look_pitch = clampf(_look_pitch - vmm.relative.y * 0.0028, deg_to_rad(-55.0), deg_to_rad(45.0))
			get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			if desktop_drawer != null and desktop_drawer.visible:
				_close_desktop_notes()
				get_viewport().set_input_as_handled()
				return
			exit_requested.emit()
			return
		if kc == KEY_J:
			if not _is_xr_view():
				_show_toast("固定座席会议：WASD 走动，按住右键拖动环视；用底部「下一段 →」推进，不必等老师。")
			get_viewport().set_input_as_handled()
			return
		# 键盘操作（桌面无障碍/演示）：左右切拍、F2/F3/F1 选立场、F4 写理由、F5 提交
		if kc == KEY_RIGHT:
			set_beat(current_beat + 1, true)
			return
		if kc == KEY_LEFT:
			set_beat(current_beat - 1, true)
			return
		if kc == KEY_F1:
			pending_stance = "support"
			ct_status.text = "已选立场：支持进攻。F4 写理由，F5 提交。"
			return
		if kc == KEY_F2:
			pending_stance = "oppose"
			ct_status.text = "已选立场：反对进攻。F4 写理由，F5 提交。"
			return
		if kc == KEY_F3:
			pending_stance = "insufficient"
			ct_status.text = "已选立场：信息不足。F4 写理由，F5 提交。"
			return
		if kc == KEY_F4:
			_last_panel = panel_control
			ct_reason.grab_focus()
			ct_status.text = "请输入判断理由（≥8 字）。F5 提交。"
			return
		if kc == KEY_F5:
			_submit_judgment()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_look_dragging = mb.pressed
			if mb.pressed:
				_update_look_from_camera()
			get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _mouse_ray(mb.position)
			if hit.has("panel"):
				_last_panel = hit["panel"] as SpatialPanel
				_last_panel.press_at(hit["point"] as Vector3)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _look_dragging and not _is_xr_view():
		var mm := event as InputEventMouseMotion
		_look_yaw -= mm.relative.x * 0.0032
		_look_pitch = clampf(_look_pitch - mm.relative.y * 0.0028, deg_to_rad(-55.0), deg_to_rad(45.0))
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and _last_panel != null:
		# 键盘转发给最后点击的面板（LineEdit 输入）
		_last_panel.key_input(event)
	elif event is InputEventMouseMotion and _last_panel != null:
		pass

func _mouse_ray(at: Vector2 = Vector2(-1, -1)) -> Dictionary:
	var mp := at if at.x >= 0.0 else get_viewport().get_mouse_position()
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	return _ray_pick(from, dir)

func _ray_pick(from: Vector3, dir: Vector3, allow_sandbox := true) -> Dictionary:
	var best: Dictionary = {}
	var panels := [panel_speaker, panel_evidence, panel_control]
	for p in panels:
		if p == null:
			continue
		var h: Dictionary = p.ray_hit(from, dir)
		if h.is_empty():
			continue
		if best.is_empty() or float(h["distance"]) < float(best["distance"]):
			best = h
			best["panel"] = p
	if not best.is_empty():
		return best
	# 沙盘：射线与桌面 y=TABLE_TOP 平面求交，再选最近地点标记
	var y := TABLE_TOP + 0.01
	if allow_sandbox and absf(dir.y) > 0.0001:
		var t := (y - from.y) / dir.y
		if t > 0.0:
			var hit := from + dir * t
			if (hit - sandbox.global_position).length() < 1.2:
				if plan_mode:
					var done: bool = sandbox.add_plan_point(hit)
					if done:
						ct_status.text = "已画一条学生推演线（青色=非史实，仅用于对照）。"
						LearningRecord.log_event("v12_plan_drawn", {"beat": str(_beat(current_beat).get("id", "")),
							"type": "student_plan", "truth": false})
					else:
						ct_status.text = "已记录起点，请再点第二个点。"
					return {"point": hit, "panel": null, "sandbox": true}
				var lid: String = sandbox.press_at(hit)
				if lid != "":
					return {"point": hit, "panel": null, "sandbox": true}
	return best

## XR 入口：XRBootstrap 调用（右手射线世界坐标）
func xr_pointer_select(from: Vector3, dir: Vector3) -> void:
	var h := _ray_pick(from, dir, true)
	if h.is_empty():
		return
	if h.get("panel", null) != null:
		_last_panel = h["panel"] as SpatialPanel
		_last_panel.press_at(h["point"] as Vector3)

func xr_pointer_hover(from: Vector3, dir: Vector3) -> void:
	# hover 只驱动面板视觉态；不能走沙盘 press_at/add_plan_point，避免悬停写入学习记录。
	var h := _ray_pick(from, dir, false)
	if not h.is_empty() and h.get("panel", null) != null:
		(h["panel"] as SpatialPanel).hover_at(h["point"] as Vector3)

## 视觉走查截图（窗口化运行；headless 跳过）
func _run_v12shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/v12_01_global_room.png")
	set_beat(3, true)
	await _shot(dir + "/v12_02_beat4_speaker.png")
	_on_sandbox_location("dagu_xinchang")
	await _shot(dir + "/v12_03_focus_dagu.png")
	var keep := cam.global_transform
	cam.position = Vector3(0.0, 1.30, -0.25)
	cam.look_at(Vector3(0.0, 0.80, -1.30), Vector3.UP)
	await _shot(dir + "/v12_03b_sandbox_closeup.png")
	cam.global_transform = keep
	_show_evidence("GX-04")
	await _shot(dir + "/v12_04_evidence.png")
	set_beat(4, true)
	pending_stance = "support"
	ct_reason.text = "支持进攻：新场驻黔军，似可乘遵义战役之余威；但要防滇军鲁旅先到（GX-04）。"
	ct_missing.text = "滇军到达时间"
	_submit_judgment()
	await _shot(dir + "/v12_05_judgment.png")
	_reveal()
	await _shot(dir + "/v12_06_reveal.png")
	get_tree().quit(0)

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[V12SHOT] ", path)

# ---------------------------------------------------------------- 自检

func _run_v12test() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["room_built"] = room != null and room.get_child_count() > 10
	var star_ok := true
	var humanoid_ok := true
	var fig_cfg: Dictionary = data.get("figures_v10", {})
	for fid in figures:
		var fig := figures[fid] as Node3D
		var capped: bool = bool((fig_cfg.get(fid, {}) as Dictionary).get("cap", false))
		if capped and fig.find_child("RedStar", true, false) == null:
			star_ok = false
		var mesh_n := fig.find_children("*", "MeshInstance3D", true, false).size()
		var h := FigureV10.measured_aabb(fig).size.y
		if mesh_n < 10 or h < 1.2:
			humanoid_ok = false
	checks["figures_red_star"] = star_ok and figures.size() >= 6
	checks["figures_humanoid"] = humanoid_ok
	checks["sandbox"] = sandbox != null and sandbox.markers.size() >= 6
	checks["panels"] = panel_speaker != null and panel_evidence != null and panel_control != null
	checks["portraits"] = _portrait_tex("mao") != null and _portrait_tex("zhou") != null
	set_beat(3, false)
	checks["beat4_mao"] = sp_name.text == "毛泽东"
	checks["beat4_evidence"] = ev_buttons.get_child_count() >= 2
	# 地点点击 → 沙盘聚焦
	_on_sandbox_location("dagu_xinchang")
	checks["sandbox_focus"] = sandbox.current_lid == "dagu_xinchang" and sandbox.source_tag == "global"
	_on_sandbox_location("gouba")
	checks["sandbox_local"] = sandbox.current_lid == "gouba" and sandbox.source_tag == "local"
	# 学生推演线（与史料示意线区分）
	sandbox.add_plan_point(sandbox.global_position + Vector3(-0.2, 0.2, 0.1))
	var plan_done: bool = sandbox.add_plan_point(sandbox.global_position + Vector3(0.2, 0.2, -0.1))
	checks["student_plan"] = plan_done and sandbox.plan_root.get_child_count() >= 2
	# 判断
	set_beat(4, false)
	pending_stance = "oppose"
	ct_reason.text = "反对进攻：滇军可能先到新场，主力十二日才能集中（GX-07）。"
	ct_missing.text = "滇军到达时间"
	_submit_judgment()
	checks["judgment"] = judgments.size() == 1 and ct_reveal_btn.visible
	# 揭示
	_reveal()
	checks["reveal"] = revealed and current_beat == 8
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[V12TEST] ", checks)
	print("V12TEST_%s" % res)
	LearningRecord.log_event("v12_selftest", {"result": res, "checks": checks})
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)
