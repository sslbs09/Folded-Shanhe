extends Node3D
## V16/V17：虚拟历史研究室（主空间）= 原有研究室 + 教师教学会话桥。
##
## 空间职责：
##   桌 A：V09 数据驱动的二维战役地图（可对折）
##   桌 B：同一视野的真实 DEM 地形；可折回平面
##   苟坝会议堂屋：仅在 scene_mode=meeting 时切入，退出回研究室
##
## 教师端同步教学语义状态（章节/时间/地点/二维三维/场景/视野范围），不改相机；
## 学生端回传当前场景与学习进度摘要（不含作答全文）。

const MAIN_SCENE := "res://scenes/main/main.tscn"
const MEETING_SCENE := "res://scenes/experience/gouba_vr.tscn"
const MEETING_2D_SCENE := "res://scenes/prototype/gouba_dialogue.tscn"
const NODES_JSON := "res://data/experience/timeline_nodes.json"
const DEFAULT_LAYERS := ["terrain", "red_ops", "kmt_ops", "battle_sites"]

var study: Node3D
var meeting: Node
var ui: CanvasLayer
var course: CanvasLayer
var course_panel: Node
var stage_layer: CanvasLayer
var stage_task: Node
var start: CanvasLayer
var xr_board: Node3D
var started := false
var browsing_atlas := false
var visiting_meeting: Node3D
var start_panel: CanvasLayer
var course_nodes: Array = []
var banner: Label
var conn_label: Label
var note_label: Label
var course_btn: Button
var task_btn: Button
var meeting_active := false
var meeting_2d_layer: CanvasLayer
var current_state: Dictionary = {}
var pending_focus := ""
var _saved_cam: Camera3D
var _viewer: Node
var _lock_cam := false
var _record_cam := false
var _record_look := Vector3.ZERO
var _walk_hud_was_visible := false
var _status_timer := 0.0
var _last_status := ""
var _last_observed_place := ""
var _focus_place := ""
var _focus_started := 0.0
var _focus_accum: Dictionary = {}
var audio_bus: AudioBus
var audio_label: Label
# 主场景全屏模态面板（档案阅读等）打开期间：隐藏 TeachingUI 与主 HUD，并屏蔽 G/M/Tab/K
var _modal_open := false
var _pre_modal_ui_visible := true
var _pre_modal_hud_visible := true

# XR 专用临时状态：会议切入时不隐藏 XROrigin3D，地图查阅也不走桌面 CanvasLayer。
var xr_map_reader: Node3D
var xr_map_panel: SpatialPanel
var xr_map_image: TextureRect
var xr_map_zoom := 1.0
var _xr_study_visibility: Dictionary = {}
var _xr_meeting_camera: Camera3D
var _xr_meeting_saved_environment: Environment
var _xr_meeting_saved_origin := Transform3D.IDENTITY
var _xr_meeting_origin_saved := false

func _ready() -> void:
	get_window().title = Edition.window_title(Edition.room_brand_suffix())
	process_priority = 1000
	var nav := get_node_or_null("/root/AppNav")
	if nav != null and bool(nav.get("vr_requested")):
		print("[VRWHOLE] route=research_room_xr scene=%s" % name)
	_build_ui()
	var ps: PackedScene = load(MAIN_SCENE)
	if ps == null:
		push_error("[V17] 主场景加载失败: %s" % MAIN_SCENE)
		get_tree().quit(1)
		return
	study = ps.instantiate()
	study.name = "Study"
	study.set("course_mode", true)
	study.connect("course_sources_requested", _open_stage_task)
	study.connect("course_directory_requested", _open_course)
	if study.has_signal("modal_changed"):
		study.connect("modal_changed", _on_study_modal)
	add_child(study)
	# main.gd 的构建是异步的（地图/档案卡），等待 viewer/desktop 就绪
	var guard := 0
	while not bool(study.get("_boot_done")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	_viewer = study.get("viewer")
	if _viewer != null:
		if _viewer.has_signal("place_focused"):
			_viewer.place_focused.connect(_on_place_focused)
		if _viewer.has_signal("map_inspect_opened"):
			_viewer.map_inspect_opened.connect(_on_reader_opened)
		if _viewer.has_signal("map_inspect_closed"):
			_viewer.map_inspect_closed.connect(_on_reader_closed)
	else:
		push_error("[V17] TerrainViewer 未就绪，地图查阅/定位功能不可用")
		_show_boot_failure("历史研究室初始化超时：地形查看器未就绪。\n请重启；若仍失败，查看日志中的 [BOOT] 阶段。")
		return
	print("[V17] viewport=", get_viewport().get_visible_rect().size, " window=", DisplayServer.window_get_size())
	if study.get("desktop") != null:
		var cam: Camera3D = study.get("desktop").camera
		cam.fov = 76.0
		study.get("desktop").focus_at(Vector3(-0.35, 0.0, 3.85), Vector3(-0.4, 0.82, -0.1), 0.01)
	var intro = study.get("intro")
	if intro != null and intro.has_method("close") and bool(intro.call("is_open")):
		intro.call("close")
		study.set("ui_blocked", false)
	_load_nodes()
	_build_course()
	_build_stage_task()
	_build_obs_billboard()
	_build_xr()
	_build_start()
	LearningRecord.event_logged.connect(_on_learning_event)
	_audio_setup()
	var hud0 = study.get("hud")
	if hud0 != null:
		if Edition.is_maoxuan():
			hud0.call("set_course_mode",
				"WASD 移动 · 鼠标环视 ｜ E/左键 交互 ｜ K 本讲讲读卡 ｜ Tab 七讲目录 ｜ M 展开/折回山河 ｜ Esc 释放鼠标")
			hud0.call("set_objective", "按 Tab 打开七讲目录，从第一讲开始")
		else:
			hud0.call("set_course_mode",
				"WASD 移动 · 鼠标环视 ｜ E/左键 交互 ｜ K 阶段任务 ｜ Tab 课程目录 ｜ M 展开/折回山河 ｜ Esc 释放鼠标")
			hud0.call("set_objective", "按 Tab 打开课程主线，从第一阶段开始")
	TeachingSession.state_changed.connect(_on_state)
	TeachingSession.connection_changed.connect(_on_conn)
	if not TeachingSession.state.is_empty():
		_on_state(TeachingSession.state)
	else:
		_apply_state(_default_state(), false)
	_on_conn(TeachingSession.is_connected_to_teacher())
	_update_objective()
	LearningRecord.log_event("v17_research_room_enter", {})
	if OS.get_cmdline_user_args().has("--visit-gouba"):
		_visit_meeting()
	for a in OS.get_cmdline_user_args():
		if a == "--teachtest":
			_run_teachtest()
			return
		if a.begins_with("--flowtour="):
			_run_flowtour(a.get_slice("=", 1))
			return
		if a.begins_with("--meetingprobe="):
			_run_meetingprobe(a.get_slice("=", 1))
			return
		if a.begins_with("--walkshot="):
			_run_walkshot(a.get_slice("=", 1))
			return
		if a.begins_with("--walkroundtrip="):
			_run_walkroundtrip(a.get_slice("=", 1))
			return
		if a == "--studycheck":
			print("STUDYCHECK_PASS study=true viewer=%s desktop=%s geo=%s" % [
				str(_viewer != null), str(study.get("desktop") != null), str(GeoData.locations.size())])
			get_tree().quit(0)
			return
		if a == "--coursecheck":
			_run_coursecheck()
			return
		if a == "--xrboardcheck":
			_run_xrboardcheck()
			return
		if a == "--spacecheck":
			_run_spacecheck()
			return
		if a == "--historycheck":
			_run_historycheck()
			return
		if a == "--routetest":
			_run_routetest()
			return
		if a == "--timelinetest":
			_run_timelinetest()
			return
		if a.begins_with("--audioexport="):
			var out_path := a.get_slice("=", 1)
			var d := out_path.get_base_dir()
			if not DirAccess.dir_exists_absolute(d):
				DirAccess.make_dir_recursive_absolute(d)
			SynthBank.export_sample_wav(out_path)
			print("AUDIO_SAMPLE_WRITTEN ", out_path)
			get_tree().quit(0)
			return
		if a.begins_with("--audioshot="):
			_run_audioshot(a.get_slice("=", 1))
			return
		if a.begins_with("--xrboardshot="):
			_run_xrboardshot(a.get_slice("=", 1))
			return
		if a.begins_with("--courseshot="):
			_run_courseshot(a.get_slice("=", 1))
			return
		if a.begins_with("--stageshot="):
			_run_stageshot(a.get_slice("=", 1))
			return
		if a.begins_with("--mapshot="):
			_run_mapshot(a.get_slice("=", 1))
			return
		if a.begins_with("--enemyshot="):
			_run_enemyshot(a.get_slice("=", 1))
			return
		if a.begins_with("--startshot="):
			_run_startshot(a.get_slice("=", 1))
			return
		if a.begins_with("--sandshot="):
			_run_sandshot(a.get_slice("=", 1))
			return
		if a == "--v17check":
			_run_v17check()
			return
		if a == "--v17flow":
			_run_v17flow()
			return
		if a == "--v17delivery":
			_run_v17delivery()
			return
		if a == "--v17hover":
			_run_v17hover()
			return
		if a.begins_with("--v17shots="):
			_run_v17shots(a.get_slice("=", 1))
			return
		if a == "--teachdemo":
			_setup_teachdemo()
			return
		if a == "--teachcam":
			_lock_cam = true
			if study.get("desktop") != null:
				study.get("desktop").enabled = false
		if a == "--recordcam":
			_record_cam = true
			if study.get("desktop") != null:
				study.get("desktop").enabled = false
		if a == "--teachhold":
			_run_teachhold()
			return
		if a == "--teachlive":
			_run_teachlive()
			return
		if a.begins_with("--rshots="):
			_run_rshots(a.get_slice("=", 1))
			return
		if a == "--rstour":
			_setup_rstour()
			return
		if a == "--runfolddemo":
			_setup_unfolddemo()
			return
		if a.begins_with("--room2shots="):
			_run_room2shots(a.get_slice("=", 1))
			return
		if a.begins_with("--paperlook="):
			_run_paperlook(a.get_slice("=", 1))
			return
		if a.begins_with("--taskshot="):
			_run_taskshot(a.get_slice("=", 1))
			return
		if a.begins_with("--taskshot-stage="):
			var parts := a.get_slice("=", 1).split(":", false, 1)
			_run_stage_shot(parts[0], parts[1])
			return

func _default_state() -> Dictionary:
	return {
		"chapter_id": "N1_zunyi", "time_key": "1935-01", "time_sort": 8.0,
		"focus_location": "zunyi_site", "map_scope": "event",
		"map_mode": "paper_2d", "scene_mode": "research_room",
		"layers": ["terrain"], "revision": 0,
	}

func _node_by_id(sid: String) -> Dictionary:
	for n in course_nodes:
		if str((n as Dictionary).get("id", "")) == sid:
			return n as Dictionary
	return {}

func _load_nodes() -> void:
	var path := Edition.nodes_path()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null and path != NODES_JSON:
		f = FileAccess.open(NODES_JSON, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		course_nodes = (v as Dictionary).get("nodes", [])

func _build_course() -> void:
	course = CanvasLayer.new()
	course.name = "CoursePanel"
	course.layer = 30
	add_child(course)
	var panel = load("res://scripts/experience/course_panel.gd").new()
	course.add_child(panel)
	course_panel = panel
	panel.setup(course_nodes)
	panel.closed.connect(_on_course_closed)
	panel.stage_selected.connect(_on_course_stage)
	panel.map_requested.connect(_on_course_map)
	panel.meeting_requested.connect(_on_course_meeting)
	panel.reveal_changed.connect(_on_course_reveal)

func _build_start() -> void:
	if _visual_test_mode() or bool(study.get("is_xr")):
		LearningRecord.activate_session()
		started = true
		return
	start = CanvasLayer.new()
	start.name = "StartPanel"
	start.layer = 40
	add_child(start)
	var sp = load("res://scripts/experience/start_panel.gd").new()
	start.add_child(sp)
	start_panel = sp
	sp.started.connect(_on_started)
	sp.atlas_requested.connect(_browse_campaign)
	sp.visit_requested.connect(_visit_meeting)
	sp.show_panel(LearningRecord.has_previous_session(), LearningRecord.previous_course_done())
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	study.set("ui_blocked", true)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _build_stage_task() -> void:
	stage_layer = CanvasLayer.new()
	stage_layer.name = "StageTaskLayer"
	stage_layer.layer = 28
	add_child(stage_layer)
	var panel = load("res://scripts/experience/stage_task_panel.gd").new()
	stage_layer.add_child(panel)
	stage_task = panel
	panel.setup(course_nodes)
	panel.closed.connect(_on_stage_task_closed)
	panel.progress_changed.connect(_update_objective)
	panel.map_requested.connect(_on_stage_task_map)
	panel.meeting_requested.connect(_on_stage_task_meeting)
	_build_task_card()

func _build_task_card() -> void:
	var card := Node3D.new()
	card.name = "StageTaskCard"
	card.position = Vector3(-1.65, 0.795, 1.00)
	study.add_child(card)
	var paper := _box_at(card, Vector3(0.55, 0.012, 0.38), Vector3.ZERO,
		_flat_mat(Color(0.91, 0.88, 0.79), 0.9))
	var clip := _box_at(card, Vector3(0.14, 0.02, 0.05), Vector3(0, 0.018, -0.16),
		_flat_mat(Color(0.55, 0.44, 0.24), 0.35, 0.6))
	var back := _box_at(card, Vector3(0.52, 0.30, 0.012), Vector3(0, 0.15, -0.12),
		_flat_mat(Color(0.91, 0.88, 0.79), 0.9))
	back.rotation.x = deg_to_rad(-18.0)
	# 卡面文字：SubViewport 烘成贴图，贴在立板正面。
	# 原先用 Label3D + billboard，字面与斜插纸板相交，右侧总被裁掉半行。
	var sign_vp := SubViewport.new()
	sign_vp.size = Vector2i(512, 256)
	sign_vp.transparent_bg = true
	sign_vp.disable_3d = true
	sign_vp.gui_disable_input = true
	sign_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var sign_label := Label.new()
	sign_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	sign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sign_label.text = "阶段任务卡\n按 K / E"
	if Fonts.get_serif(700) != null:
		sign_label.add_theme_font_override("font", Fonts.get_serif(700))
	sign_label.add_theme_font_size_override("font_size", 64)
	sign_label.add_theme_constant_override("line_spacing", 8)
	sign_label.add_theme_color_override("font_color", Color(0.11, 0.085, 0.065))
	sign_vp.add_child(sign_label)
	card.add_child(sign_vp)
	var sign_quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.46, 0.23)
	sign_quad.mesh = qm
	var qmat := StandardMaterial3D.new()
	qmat.albedo_texture = sign_vp.get_texture()
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qmat.no_depth_test = true
	qmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sign_quad.material_override = qmat
	sign_quad.position = Vector3(0, 0.15, -0.108)
	sign_quad.rotation.x = deg_to_rad(-18.0)
	card.add_child(sign_quad)
	var area := CallbackInteractable.new()
	area.display_name = "阶段任务卡"
	area.prompt = "打开本阶段任务"
	area.collision_layer = 2
	area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.58, 0.34, 0.34)
	cs.shape = shape
	cs.position = Vector3(0, 0.16, -0.02)
	area.add_child(cs)
	area.on_call = func(_a: Node) -> void: _toggle_stage_task()
	card.add_child(area)

## P5：桌 B 上方浮动观察反馈——空间承担教学：卡片关闭时，地点与停留秒数写在空间里
var _obs_billboard: Label3D

func _build_obs_billboard() -> void:
	var holder := Node3D.new()
	holder.name = "ObservationBillboard"
	holder.position = Vector3(1.35, 1.18, -0.50)
	study.add_child(holder)
	var lb := Label3D.new()
	lb.text = "桌 B：○ 待观察"
	lb.font_size = 36
	lb.pixel_size = 0.0011
	lb.modulate = Color(0.95, 0.88, 0.62)
	lb.outline_size = 12
	lb.outline_modulate = Color(0.08, 0.07, 0.05, 0.9)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = false
	holder.add_child(lb)
	_obs_billboard = lb
	_obs_billboard.visible = false


func _update_obs_billboard() -> void:
	if _obs_billboard == null:
		return
	if stage_task == null or bool(stage_task.get("visible")) or meeting_active or _viewer == null or not _viewer.is_interactive() \
			or str(current_state.get("map_mode", "")) != "terrain_3d":
		_obs_billboard.visible = false
		return
	var sid := str(course_panel.get("current_id")) if course_panel != null else ""
	# 已提交后，任务卡里已经有“已在桌 B 观察”的记录；空间浮标不再重复，
	# 也避免它在近距离镜头里被视口左边缘裁掉。
	if sid != "" and not LearningRecord.stage_answer(sid).is_empty():
		_obs_billboard.visible = false
		return
	var n := {}
	for nd in course_nodes:
		if str((nd as Dictionary).get("id", "")) == sid:
			n = nd as Dictionary
			break
	if n.is_empty():
		_obs_billboard.visible = false
		return
	var task: Dictionary = n.get("space_task", {})
	var target := str(task.get("target_place", n.get("location_id", "")))
	var target_name := GeoData.focus_name(target)
	if target_name == "":
		target_name = target
	var place := ""
	var opt: OptionButton = stage_task.get("_place")
	if opt != null and opt.selected >= 0:
		place = str(opt.get_item_metadata(opt.selected))
	var secs := 0.0
	if place != "":
		var fd := stage_task.get("_focus_seconds") as Dictionary
		secs = float(fd.get(place, 0.0))
	var observed := (place == target) and secs > 0.0
	if observed:
		_obs_billboard.text = "桌 B：✓ 已观察 %s · %.1f 秒" % [target_name, secs]
		_obs_billboard.modulate = Color(0.72, 0.88, 0.55)
	else:
		_obs_billboard.text = "桌 B：○ 待观察 %s（到桌 B 点击该地）" % target_name
		_obs_billboard.modulate = Color(0.95, 0.88, 0.62)
	_obs_billboard.visible = true

func _box_at(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _flat_mat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

func _build_xr() -> void:
	if not bool(study.get("is_xr")):
		return
	var rig = study.get("xr")
	if rig == null:
		return
	var cam = rig.get("camera")
	if cam == null:
		return
	xr_board = load("res://scripts/experience/xr_course_board.gd").new()
	cam.add_child(xr_board)
	xr_board.position = Vector3(0, -0.14, -1.18)
	xr_board.scale = Vector3(0.80, 0.80, 0.80)
	xr_board.call("setup", course_nodes)
	xr_board.visible = false
	xr_board.connect("map_requested", Callable(self, "_on_xr_map"))
	xr_board.connect("meeting_requested", Callable(self, "_on_xr_meeting"))
	rig.connect("ray_trigger", Callable(self, "_on_xr_ray"))
	rig.connect("ray_hover", Callable(self, "_on_xr_hover"))
	if not rig.is_connected("ui_back", Callable(self, "_on_xr_back")):
		rig.connect("ui_back", Callable(self, "_on_xr_back"))
	if not rig.is_connected("ui_confirm", Callable(self, "_on_xr_confirm")):
		rig.connect("ui_confirm", Callable(self, "_on_xr_confirm"))
	if not rig.is_connected("ui_menu", Callable(self, "_on_xr_menu")):
		rig.connect("ui_menu", Callable(self, "_on_xr_menu"))
	# 桌 A 的旧回调会打开桌面 CanvasLayer；XR 下改为同一张实时地图的空间阅读板。
	var paper: CallbackInteractable = (_viewer.get("paper_area") as CallbackInteractable) if _viewer != null else null
	if paper != null:
		paper.on_call = func(_actor: Node) -> void: _open_xr_map_reader()
	_build_xr_map_reader(cam)
	_build_xr_lectern()

func _build_xr_map_reader(cam: Node) -> void:
	xr_map_reader = Node3D.new()
	xr_map_reader.name = "XRMapReader"
	cam.add_child(xr_map_reader)
	xr_map_reader.position = Vector3(0, -0.10, -1.16)
	xr_map_reader.scale = Vector3(0.82, 0.82, 0.82)
	xr_map_panel = SpatialPanel.new()
	xr_map_reader.add_child(xr_map_panel)
	var vp := xr_map_panel.setup("XRMapReader", Vector2(1.42, 0.98), Vector2i(1120, 780))
	var root := Control.new()
	vp.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	root.add_child(bg)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	bg.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	margin.add_child(v)
	var title := UITheme.title_label("桌 A · 地图查阅", 24, UITheme.INK)
	v.add_child(title)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(0, 625)
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.clip_contents = true
	v.add_child(holder)
	xr_map_image = TextureRect.new()
	xr_map_image.name = "MapTexture"
	xr_map_image.texture = _viewer.get("map_texture") if _viewer != null else null
	xr_map_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	xr_map_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	xr_map_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	xr_map_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(xr_map_image)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	row.add_child(UITheme.button("－ 缩小", func() -> void: _set_xr_map_zoom(xr_map_zoom / 1.25), UITheme.INK_SOFT))
	row.add_child(UITheme.button("＋ 放大", func() -> void: _set_xr_map_zoom(xr_map_zoom * 1.25), UITheme.ACCENT))
	row.add_child(UITheme.button("全图", func() -> void: _set_xr_map_zoom(1.0), UITheme.INK_SOFT))
	row.add_child(UITheme.button("关闭", _close_xr_map_reader, UITheme.INK_SOFT))
	xr_map_reader.visible = false

func _set_xr_map_zoom(z: float) -> void:
	xr_map_zoom = clampf(z, 1.0, 3.5)
	if xr_map_image != null:
		xr_map_image.scale = Vector2.ONE * xr_map_zoom
		xr_map_image.pivot_offset = xr_map_image.size * 0.5

func _open_xr_map_reader() -> void:
	if xr_map_reader == null or xr_map_panel == null:
		return
	if xr_board != null and bool(xr_board.get("visible")):
		xr_board.call("close")
	if _viewer != null and xr_map_image != null:
		xr_map_image.texture = _viewer.get("map_texture")
	xr_map_zoom = 1.0
	_set_xr_map_zoom(1.0)
	xr_map_reader.visible = true
	var rig = study.get("xr") if study != null else null
	if rig != null and rig.has_method("set_room_interaction_blocked"):
		rig.call("set_room_interaction_blocked", true)

func _close_xr_map_reader() -> void:
	if xr_map_reader != null:
		xr_map_reader.visible = false
	var rig = study.get("xr") if study != null else null
	if rig != null and rig.has_method("set_room_interaction_blocked"):
		rig.call("set_room_interaction_blocked", meeting_active)

func _xr_map_press(from: Vector3, dir: Vector3) -> bool:
	if xr_map_reader == null or not xr_map_reader.visible or xr_map_panel == null:
		return false
	var h := xr_map_panel.ray_hit(from, dir)
	if h.is_empty():
		return false
	xr_map_panel.press_at(h["point"] as Vector3)
	return true

func _xr_map_hover(from: Vector3, dir: Vector3) -> bool:
	if xr_map_reader == null or not xr_map_reader.visible or xr_map_panel == null:
		return false
	var h := xr_map_panel.ray_hit(from, dir)
	if h.is_empty():
		return false
	xr_map_panel.hover_at(h["point"] as Vector3)
	return true

func _build_xr_lectern() -> void:
	var stand := Node3D.new()
	stand.name = "CourseLectern"
	stand.position = Vector3(1.25, 0, 2.15)
	stand.rotation.y = deg_to_rad(-24)
	add_child(stand)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.20, 0.15, 0.11)
	wood.roughness = 0.65
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.62, 0.04, 0.44)
	base.mesh = bm
	base.material_override = wood
	base.position.y = 0.02
	stand.add_child(base)
	var post := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 0.95, 0.14)
	post.mesh = pm
	post.material_override = wood
	post.position.y = 0.50
	stand.add_child(post)
	var top := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.56, 0.04, 0.40)
	top.mesh = tm
	top.material_override = wood
	top.position = Vector3(0, 1.00, 0)
	top.rotation.x = deg_to_rad(-18)
	stand.add_child(top)
	var label := Label3D.new()
	label.text = "课程主线"
	if Fonts.get_font() != null:
		label.font = Fonts.get_font()
	label.font_size = 64
	label.pixel_size = 0.0020
	label.modulate = Color(0.95, 0.86, 0.66)
	label.position = Vector3(0, 1.06, 0.02)
	label.rotation.x = deg_to_rad(-18)
	stand.add_child(label)
	var sub := Label3D.new()
	sub.text = "扳机指向此处"
	if Fonts.get_font() != null:
		sub.font = Fonts.get_font()
	sub.font_size = 34
	sub.pixel_size = 0.0018
	sub.modulate = Color(0.78, 0.72, 0.58)
	sub.position = Vector3(0, 0.94, 0.02)
	stand.add_child(sub)
	var area := CallbackInteractable.new()
	area.display_name = "课程主线"
	area.prompt = "打开课程"
	area.collision_layer = 2
	area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.64, 0.34, 0.20)
	cs.shape = shape
	cs.position = Vector3(0, 1.00, 0)
	area.add_child(cs)
	area.on_call = func(_a: Node) -> void: _toggle_xr_board()
	stand.add_child(area)

func _toggle_xr_board() -> void:
	if xr_board == null:
		return
	if xr_map_reader != null and bool(xr_map_reader.visible):
		_close_xr_map_reader()
	if bool(xr_board.get("visible")):
		xr_board.call("close")
	else:
		var prev_sid := str(xr_board.get("current_id"))
		if prev_sid == "" and course_panel != null:
			prev_sid = str(course_panel.get("current_id"))
		if prev_sid != "":
			xr_board.call("set_current", prev_sid)
		xr_board.call("open")

func _on_xr_map(sid: String, mode: String) -> void:
	if xr_board != null:
		xr_board.call("close")
	_apply_course_state(sid, mode)
	if mode == "paper_2d":
		_open_xr_map_reader()

func _on_xr_meeting(sid: String) -> void:
	if xr_board != null:
		xr_board.call("close")
	_on_course_meeting(sid)

func _on_xr_ray(from: Vector3, dir: Vector3) -> void:
	if _xr_map_press(from, dir):
		return
	if xr_board != null and bool(xr_board.get("visible")):
		if bool(xr_board.call("try_press", from, dir)):
			return
	if meeting_active and meeting != null and meeting.has_method("xr_pointer_select"):
		meeting.call("xr_pointer_select", from, dir)

func _on_xr_hover(from: Vector3, dir: Vector3) -> void:
	if _xr_map_hover(from, dir):
		return
	if xr_board != null and bool(xr_board.get("visible")):
		xr_board.call("try_hover", from, dir)
	elif meeting_active and meeting != null and meeting.has_method("xr_pointer_hover"):
		meeting.call("xr_pointer_hover", from, dir)

func _on_xr_back() -> void:
	if xr_map_reader != null and bool(xr_map_reader.visible):
		_close_xr_map_reader()
	elif xr_board != null and bool(xr_board.get("visible")):
		xr_board.call("close")
	elif meeting_active:
		_exit_meeting()

func _on_xr_confirm() -> void:
	# A/X 的确认与 trigger 同帧到达；按钮事件统一由 _on_xr_ray 处理，避免重复点击。
	return

func _on_xr_menu() -> void:
	if meeting_active:
		return
	_toggle_xr_board()

func _visual_test_mode() -> bool:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a == "--edition" or a == "--host-name":
			i += 2
			continue
		if a.begins_with("--teacher-") or a.begins_with("--edition=") or a.begins_with("--host-name=") \
				or a.begins_with("--shot-dir") or a.begins_with("--startshot") \
				or a in ["--xr-auto", "--visit-gouba"] or a.begins_with("--art=") or a.begins_with("--walkshot="):
			i += 1
			continue
		if a.begins_with("--"):
			return true
		i += 1
	return false

func _on_started(resumed: bool) -> void:
	started = true
	if not resumed:
		_last_observed_place = ""
		_focus_place = ""
		_focus_accum.clear()
		if stage_task != null:
			stage_task._focus_seconds.clear()
			stage_task._sources_read.clear()
		if meeting != null:
			meeting.queue_free()
			meeting = null
	if course_panel != null:
		course_panel.call("_refresh_progress")
	if TeachingSession.is_connected_to_teacher() and not TeachingSession.state.is_empty():
		_apply_state(TeachingSession.state)
	elif not resumed and course_panel != null:
		course_panel.call("set_current", "N1_zunyi")
		_apply_course_state("N1_zunyi", "paper_2d")
	elif resumed and course_panel != null:
		var pick := ""
		for n in course_nodes:
			var sid := str((n as Dictionary).get("id", ""))
			if bool(course_panel.call("unlocked", n)) and not bool(course_panel.call("is_revealed", sid)):
				pick = sid
				break
		if pick == "" and not course_nodes.is_empty():
			pick = str((course_nodes[course_nodes.size() - 1] as Dictionary).get("id", ""))
		if pick != "":
			course_panel.call("set_current", pick)
			_apply_course_state(pick, "paper_2d")
	if start != null:
		start.visible = false
	study.set("ui_blocked", meeting_active)
	if study.get("desktop") != null:
		study.get("desktop").enabled = not meeting_active
	if not meeting_active:
		_nudge_attention(str(current_state.get("map_mode", "paper_2d")))
	_update_objective()

func _visit_meeting() -> void:
	if started or visiting_meeting != null or start_panel == null or browsing_atlas:
		return
	# 之前设计的会议推演 UI（逐拍发言记录 + 立场判断 + 态势快照）在独立入口场景里；
	# 堂屋 3D 漫游是那页底部的「进入堂屋漫游 (3D)」按钮，入口不再直达光秃秃的堂屋。
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene_to_file.call_deferred("res://scenes/experience/gouba_meeting_entry.tscn")

## 从课堂会议或入口进入 1:1 堂屋漫游。漫游是独立的 3D 参观层，
## 不改变课程节拍、判断和学习记录；退出后回到原入口或会议记录页。
func _open_gouba_walk(from_meeting: bool) -> void:
	if visiting_meeting != null:
		return
	if from_meeting and not meeting_active:
		return
	if not from_meeting and (started or start_panel == null or browsing_atlas):
		return
	if study.get("hud") != null:
		_walk_hud_was_visible = bool(study.get("hud").visible)
	var ps: PackedScene = load(MEETING_SCENE)
	if ps == null:
		return
	visiting_meeting = ps.instantiate()
	visiting_meeting.name = "GoubaWalk"
	visiting_meeting.set("visit_only", true)
	if from_meeting:
		if meeting != null:
			meeting.set("visible", false)
		if meeting_2d_layer != null:
			meeting_2d_layer.visible = false
	else:
		start_panel.visible = false
		start.visible = false
		ui.visible = false
		_set_study_visible(false)
	add_child(visiting_meeting)
	visiting_meeting.connect("exit_requested", Callable(self, "_finish_gouba_walk").bind(from_meeting))
	if study.get("hud") != null:
		study.get("hud").visible = false
	LearningRecord.log_event("gouba_walk_enter", {"from_meeting": from_meeting})
	_report_status(true)

func _finish_gouba_walk(from_meeting: bool) -> void:
	if visiting_meeting == null:
		return
	visiting_meeting.queue_free()
	visiting_meeting = null
	if from_meeting:
		if meeting != null:
			meeting.set("visible", true)
		if meeting_2d_layer != null:
			meeting_2d_layer.visible = true
		if study.get("hud") != null:
			study.get("hud").visible = false
		LearningRecord.log_event("gouba_walk_exit", {"to": "meeting"})
		_report_status(true)
		return
	_set_study_visible(true)
	ui.visible = true
	if study.get("hud") != null:
		study.get("hud").visible = _walk_hud_was_visible
	if study.get("desktop") != null:
		(study.get("desktop").camera as Camera3D).make_current()
	start.visible = true
	start_panel.show_panel(LearningRecord.has_previous_session(), LearningRecord.previous_course_done())
	LearningRecord.log_event("gouba_walk_exit", {"to": "entrance"})
	_report_status(true)

func _on_meeting_walk_requested() -> void:
	_open_gouba_walk(true)

func _run_walkshot(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if visiting_meeting == null:
		_open_gouba_walk(false)
	await get_tree().create_timer(1.5).timeout
	await get_tree().process_frame
	await _flow_shot(dir.path_join("01_walk_entry.png"))
	var walk := visiting_meeting
	if walk != null:
		var cam := walk.get("cam") as Camera3D
		if cam != null:
			cam.global_position = Vector3(-1.92, 1.80, -0.22)
			cam.rotation = Vector3(0.0, deg_to_rad(-62.0), 0.0)
			walk.set("_look_yaw", deg_to_rad(-62.0))
			walk.set("_look_pitch", 0.0)
			walk.set("_look_ready", true)
			await get_tree().create_timer(0.4).timeout
			await _flow_shot(dir.path_join("02_walk_side.png"))
			cam.global_position = Vector3(1.88, 1.80, -2.15)
			cam.rotation = Vector3(0.0, deg_to_rad(114.0), 0.0)
			walk.set("_look_yaw", deg_to_rad(114.0))
			walk.set("_look_pitch", 0.0)
			walk.set("_look_ready", true)
			await get_tree().create_timer(0.4).timeout
			await _flow_shot(dir.path_join("03_walk_back.png"))
	if visiting_meeting != null:
		visiting_meeting.emit_signal("exit_requested")
		await get_tree().create_timer(0.7).timeout
		await _flow_shot(dir.path_join("04_entrance_after_walk.png"))
	print("[WALKPROBE] done dir=%s" % dir)
	get_tree().quit(0)

func _run_walkroundtrip(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	LearningRecord.reset_session()
	if course_panel != null:
		(course_panel.get("revealed") as Dictionary).clear()
		(course_panel.get("answered") as Dictionary).clear()
		(course_panel.get("visited") as Dictionary).clear()
	await get_tree().process_frame
	started = true
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting",
		"layers": DEFAULT_LAYERS, "fast": true})
	var guard := 0
	while not meeting_active and guard < 240:
		await get_tree().process_frame
		guard += 1
	await get_tree().create_timer(1.0).timeout
	await _flow_shot(dir.path_join("01_meeting_before_walk.png"))
	if meeting != null and meeting.has_signal("walk_requested"):
		meeting.emit_signal("walk_requested")
	guard = 0
	while visiting_meeting == null and guard < 240:
		await get_tree().process_frame
		guard += 1
	await get_tree().create_timer(1.0).timeout
	await _flow_shot(dir.path_join("02_walk_from_meeting.png"))
	if visiting_meeting != null:
		visiting_meeting.emit_signal("exit_requested")
	await get_tree().create_timer(0.8).timeout
	await _flow_shot(dir.path_join("03_meeting_after_walk.png"))
	print("[WALKRT] meeting_active=%s meeting_visible=%s layer_visible=%s visit_null=%s hud_visible=%s" % [
		str(meeting_active), str(meeting.get("visible") if meeting != null else false),
		str(meeting_2d_layer.visible if meeting_2d_layer != null else false),
		str(visiting_meeting == null), str(study.get("hud").visible)])
	get_tree().quit(0)

func _browse_campaign() -> void:
	if _viewer == null or started or browsing_atlas:
		return
	var atlas_state := current_state.duplicate(true)
	atlas_state.merge({"learning_mode": "free_browse", "map_scope": "global", "map_mode": "paper_2d", "focus_location": ""}, true)
	browsing_atlas = true
	_viewer.apply_teaching_state(atlas_state)
	_viewer.open_map_inspect()

func _on_reader_opened() -> void:
	study.set("ui_blocked", true)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false

func _on_reader_closed() -> void:
	if browsing_atlas:
		browsing_atlas = false
		if TeachingSession.is_connected_to_teacher() and not TeachingSession.state.is_empty():
			_apply_state(TeachingSession.state)
		else:
			_viewer.apply_teaching_state(current_state)
	var in_room := started and not meeting_active
	study.set("ui_blocked", not in_room)
	if study.get("desktop") != null:
		study.get("desktop").enabled = in_room

func _on_study_modal(open: bool) -> void:
	# 主场景的全屏模态面板（档案阅读等）在 UILayer(5) 上；TeachingUI 在 layer 20、
	# 若照常显示会压住面板左侧标题与正文，还把 A+/“合上档案”挡在视觉之外。
	if open == _modal_open:
		return
	_modal_open = open
	var hud0 = study.get("hud") if study != null else null
	if open:
		_pre_modal_ui_visible = ui != null and ui.visible
		_pre_modal_hud_visible = hud0 != null and bool(hud0.visible)
		if ui != null:
			ui.visible = false
		if hud0 != null:
			hud0.visible = false
	else:
		if ui != null and not meeting_active:
			ui.visible = _pre_modal_ui_visible
		if hud0 != null and not meeting_active:
			hud0.visible = _pre_modal_hud_visible

func _open_stage_map() -> void:
	if not started or meeting_active or _modal_open or _viewer == null or study.get("ui_blocked"):
		return
	_viewer.open_map_inspect()

func _return_to_entrance() -> void:
	if not started or meeting_active or start_panel == null or study.get("ui_blocked"):
		return
	_tick_focus_seconds()
	started = false
	LearningRecord.suspend_session()
	_on_reader_opened()
	start.visible = true
	start_panel.show_panel(LearningRecord.session_id != "", LearningRecord.previous_course_done())
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _input(event: InputEvent) -> void:
	if not started or meeting_active or _modal_open or _viewer == null or study.get("ui_blocked"):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_G:
			_open_stage_map()
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_M:
			_toggle_desk()
			get_viewport().set_input_as_handled()

func _toggle_desk() -> void:
	if not started or meeting_active or study.get("ui_blocked"):
		return
	var next_mode := "paper_2d" if str(current_state.get("map_mode", "")) == "terrain_3d" else "terrain_3d"
	var changed := current_state.duplicate(true)
	changed["map_mode"] = next_mode
	_apply_state(changed, false)

func _unhandled_input(event: InputEvent) -> void:
	if not started or meeting_active or _modal_open or (_viewer != null and _viewer.is_map_inspecting()):
		return
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo:
		var kk := (event as InputEventKey).keycode
		if kk == KEY_TAB and not meeting_active:
			_toggle_course()
			get_viewport().set_input_as_handled()
		elif kk == KEY_K and not meeting_active:
			_toggle_stage_task()
			get_viewport().set_input_as_handled()
		elif kk == KEY_N and not meeting_active:
			if audio_bus != null:
				audio_bus.toggle()
			get_viewport().set_input_as_handled()

func _show_boot_failure(msg: String) -> void:
	var layer := CanvasLayer.new()
	layer.name = "BootFailure"
	layer.layer = 100
	var label := Label.new()
	label.text = msg
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.72))
	layer.add_child(label)
	add_child(layer)

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "TeachingUI"
	ui.layer = 20
	add_child(ui)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(16, 16)
	panel.add_theme_stylebox_override("panel", UITheme.hud_panel_style())
	ui.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	panel.add_child(v)
	var t := Label.new()
	var suffix := "历史研究室"
	var ed := get_node_or_null("/root/Edition")
	if ed != null:
		suffix = str(ed.call("room_brand_suffix"))
	t.text = "《折叠的山河》 ｜ %s" % suffix
	_style_label(t, 18, UITheme.hud_title_color())
	if Fonts.get_serif(700) != null:
		t.add_theme_font_override("font", Fonts.get_serif(700))
	v.add_child(t)
	var rule := ColorRect.new()
	rule.color = UITheme.hud_rule_color()
	rule.custom_minimum_size = Vector2(250, 1)
	v.add_child(rule)
	banner = Label.new()
	banner.text = "正在载入课程…"
	banner.custom_minimum_size = Vector2(250, 0)
	banner.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_style_label(banner, 12, UITheme.hud_text_color())
	v.add_child(banner)
	note_label = Label.new()
	note_label.text = "步骤：按 K 打开本讲讲读卡，对照原著与史料作答，再揭示历史后来" if Edition.is_maoxuan() else "步骤：到桌 A 打开阶段任务卡，读史料、写判断，再揭示历史后来"
	note_label.custom_minimum_size = Vector2(250, 0)
	note_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_style_label(note_label, 11, UITheme.hud_muted_color())
	v.add_child(note_label)
	conn_label = Label.new()
	conn_label.text = "本地运行"
	_style_label(conn_label, 10, UITheme.hud_muted_color())
	v.add_child(conn_label)
	audio_label = Label.new()
	audio_label.text = "音频：初始化…"
	_style_label(audio_label, 10, UITheme.hud_muted_color())
	v.add_child(audio_label)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 3)
	v.add_child(gap)
	var map_button := UITheme.hud_button("查阅阶段地图（G）", _open_stage_map, false)
	v.add_child(map_button)
	var desk_button := UITheme.hud_button("展开 / 折回桌 B（M）", _toggle_desk, false)
	v.add_child(desk_button)
	task_btn = UITheme.hud_button("本讲讲读卡（K）" if Edition.is_maoxuan() else "阶段任务卡（K）", _toggle_stage_task, true)
	v.add_child(task_btn)
	course_btn = UITheme.hud_button("七讲目录（Tab）" if Edition.is_maoxuan() else "课程目录（Tab）", _toggle_course, false)
	v.add_child(course_btn)
	var back_btn := UITheme.hud_button("返回作品入口", _return_to_entrance, false)
	back_btn.add_theme_font_size_override("font_size", 12)
	back_btn.custom_minimum_size = Vector2(250, 26)
	v.add_child(back_btn)

func _style(bg: Color, border: Color, bw: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	return sb

func _style_label(c: Control, size: int, color: Color) -> void:
	if Fonts.get_font() != null:
		c.add_theme_font_override("font", Fonts.get_font())
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", color)

func _on_conn(ok: bool) -> void:
	if conn_label == null:
		return
	conn_label.text = "教学服务：%s" % ("已连接" if ok else "本地运行（无教师服务）")
	conn_label.add_theme_color_override("font_color",
		Color(0.55, 0.78, 0.52) if ok else Color(0.66, 0.62, 0.54))

func _on_state(s: Dictionary) -> void:
	if not browsing_atlas:
		_apply_state(s)

func _apply_state(s: Dictionary, from_teacher := true) -> void:
	if _viewer != null and _viewer.is_map_inspecting():
		_viewer.close_map_inspect()
	s = s.duplicate(true)
	var chapter := str(s.get("chapter_id", "N1_zunyi"))
	var tkey := str(s.get("time_key", GeoData.time_key(float(s.get("time_sort", 10.2)))))
	var focus := str(s.get("focus_location", ""))
	var map_mode := str(s.get("map_mode", "paper_2d"))
	var scene_mode := str(s.get("scene_mode", "research_room"))
	var scope := str(s.get("map_scope", "global" if focus == "" else "event"))
	# 教学门禁：学生未完成苟坝判断并揭示前，教师的后续章节不进入学生端
	var gated_blocked := false
	if from_teacher and course_panel != null 			and not bool(course_panel.call("is_revealed", "N4_gouba")):
		for n in course_nodes:
			var nd := n as Dictionary
			if str(nd.get("id", "")) == chapter and str(nd.get("status", "")) == "gated":
				gated_blocked = true
				break
	if gated_blocked:
		chapter = "N4_gouba"
		tkey = "1935-03-10"
		focus = "dagu_xinchang"
		scope = "event"
		s = s.duplicate(true)
		s["chapter_id"] = chapter
		s["time_key"] = tkey
		s["time_sort"] = 10.2
		s["focus_location"] = focus
		s["map_scope"] = scope
	if scene_mode == "meeting" and chapter != "N4_gouba":
		scene_mode = "research_room"
		s["scene_mode"] = scene_mode
	s["learning_mode"] = "course"
	s["stage_revealed"] = LearningRecord.stage_revealed(chapter)
	s["course_completed"] = _course_complete()
	s["campaign_review"] = chapter == "N7_sidu" and s["course_completed"]
	s = GeoData.map_access(s)
	if str(current_state.get("chapter_id", "")) != chapter:
		_tick_focus_seconds()
		_last_observed_place = ""
		if stage_task != null:
			stage_task._focus_seconds.clear()
	elif map_mode != "terrain_3d":
		_tick_focus_seconds()
	current_state = s.duplicate(true)
	study.call("set_retrospective_access", bool(s.get("campaign_review", false)))
	pending_focus = focus
	if banner != null:
		# P0-B：横幅只显示“当前教学历史日期”（节点 date_label）；
		# tkey 是沙盘/DEM 内部数据基线，绝不当作当前历史日期。
		var teach_date := GeoData.node_date_label(chapter)
		if teach_date == "":
			teach_date = tkey
		banner.text = "阶段 ｜ %s（%s）｜ %s" % [
			GeoData.node_title(chapter), teach_date,
			"桌 B 三维地形" if map_mode == "terrain_3d" else "桌 A 二维地图"]
	print("[TEACH] state chapter=", chapter, " time=", tkey, " focus=", focus,
		" scope=", scope, " map=", map_mode, " scene=", scene_mode, " teacher=", from_teacher)
	LearningRecord.log_event("v17_teacher_state" if from_teacher else "v17_course_stage_applied", {
		"chapter": chapter, "time": tkey, "focus": focus, "scope": scope,
		"map_mode": map_mode, "scene_mode": scene_mode,
		"layers": s.get("layers", []), "revision": int(s.get("revision", -1))})
	# 先更新桌 A/B，再决定是否进入会议：返回研究室时地形已就位
	if _viewer != null and _viewer.has_method("apply_teaching_state"):
		_viewer.call("apply_teaching_state", s)
		_nudge_attention(map_mode)
	if from_teacher and course_panel != null:
		course_panel.call("set_current", chapter)
		_update_objective()
	if scene_mode == "meeting" and started:
		_enter_meeting(s)
	elif meeting_active:
		_exit_meeting()
	_update_objective()
	_report_status(true)

func _enter_meeting(s: Dictionary) -> void:
	if meeting_active:
		return
	if xr_map_reader != null and bool(xr_map_reader.visible):
		_close_xr_map_reader()
	# P0：进入会议场景前，把桌 B 最后一段停留秒数结算进任务卡
	_tick_focus_seconds()
	if stage_task != null and bool(stage_task.get("visible")):
		stage_task.call("close")
	if course_panel != null and bool(course_panel.get("visible")):
		course_panel.call("close")
	# 先保存研究室相机，再实例化会议（会议 _ready 会把自己的相机设为 current）
	_saved_cam = get_viewport().get_camera_3d()
	var xr_mode := get_viewport().use_xr and study.get("xr") != null
	var use_2d := not xr_mode
	print("[MEETING] mode=%s xr=%s" % ["2d" if use_2d else "3d", str(xr_mode)])
	if meeting == null:
		var scene_path := MEETING_2D_SCENE if use_2d else MEETING_SCENE
		var ps: PackedScene = load(scene_path)
		meeting = ps.instantiate()
		meeting.name = "GoubaMeeting"
		if use_2d:
			if meeting_2d_layer == null:
				meeting_2d_layer = CanvasLayer.new()
				meeting_2d_layer.name = "GoubaMeeting2D"
				meeting_2d_layer.layer = 80
				add_child(meeting_2d_layer)
			meeting_2d_layer.add_child(meeting)
			(meeting as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			meeting_2d_layer.visible = true
		else:
			add_child(meeting)
		meeting.connect("exit_requested", Callable(self, "_exit_meeting"))
		meeting.connect("judgment_submitted", Callable(self, "_on_meeting_judgment"))
		meeting.connect("reveal_requested", Callable(self, "_on_meeting_reveal"))
		meeting.connect("export_requested", Callable(self, "_export_record"))
		meeting.connect("node_requested", Callable(self, "_on_meeting_node"))
		if meeting.has_signal("walk_requested"):
			meeting.connect("walk_requested", Callable(self, "_on_meeting_walk_requested"))
	var rev := false
	if course_panel != null:
		rev = bool(course_panel.call("is_revealed", "N4_gouba"))
	meeting.call("configure_nodes", course_nodes, rev)
	meeting_active = true
	_update_obs_billboard()
	ui.visible = false
	study.set("ui_blocked", true)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	if xr_mode:
		_set_xr_study_visible(false)
		var rig = study.get("xr")
		if rig.has_method("set_room_interaction_blocked"):
			rig.call("set_room_interaction_blocked", true)
		_set_xr_meeting_environment(true)
		if meeting.has_method("set_xr_mode"):
			meeting.call("set_xr_mode", true)
	else:
		_set_study_visible(false)
	if study.get("hud") != null:
		study.get("hud").call("clear_flash")
		study.get("hud").visible = false
	if xr_mode:
		call_deferred("_set_xr_study_visible", false)
	else:
		call_deferred("_set_study_visible", false)
	meeting.set("visible", true)
	var cam := meeting.get_node_or_null("PreviewCamera") as Camera3D
	if cam != null and not xr_mode:
		cam.make_current()
	var focus := str(s.get("focus_location", "dagu_xinchang"))
	meeting.call("set_beat", 3, true)
	if meeting.get("sandbox") != null and focus != "":
		meeting.call("_on_sandbox_location", focus, false)
	if banner != null:
		# P0-B：会议时间用当前教学节点的 date_label（教学历史日期），
		# 不用 DEM 内部基线 time_key。
		var mchapter := str(s.get("chapter_id", "N4_gouba"))
		var mdate := GeoData.node_date_label(mchapter)
		if mdate == "":
			mdate = str(s.get("time_key", ""))
		banner.text = "会议：苟坝会议堂屋 ｜ 时间：%s ｜ 关注：%s" % [
			mdate, GeoData.focus_name(focus)]
	if course_btn != null:
		course_btn.visible = false
	if task_btn != null:
		task_btn.visible = false
	LearningRecord.log_event("v17_enter_meeting_from_study", {"focus": focus, "chapter": str(s.get("chapter_id", ""))})
	_report_status(true)

func _on_meeting_node(nid: String) -> void:
	if nid == "" or nid == "N4_gouba":
		return
	_exit_meeting()
	if course_panel != null:
		course_panel.call("set_current", nid)
	_apply_course_state(nid, "paper_2d")

func _on_meeting_judgment(rec: Dictionary) -> void:
	if course != null:
		course_panel.call("mark_meeting_judgment", str(rec.get("text", "")))
	LearningRecord.log_stage_step("N4_gouba", "answer")
	_update_objective_safe()
	_report_status(true)

func _on_meeting_reveal() -> void:
	if course != null:
		course_panel.call("mark_meeting_reveal")
	LearningRecord.log_stage_step("N4_gouba", "reveal")
	_on_course_reveal("N4_gouba")
	_update_objective_safe()
	_report_status(true)

func _update_objective_safe() -> void:
	if course_panel != null:
		_update_objective()

func _export_record() -> void:
	var path := LearningRecord.export_learning_result()
	if path == "":
		return
	LearningRecord.log_event("v17_export_from_meeting", {"path": path})
	if meeting != null and meeting.has_method("set_status"):
		meeting.call("set_status", "学习记录已导出：%s" % path)

func _set_study_visible(v: bool) -> void:
	study.visible = v
	for c in study.get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).visible = v

func _set_xr_study_visible(v: bool) -> void:
	# 真 XR 不可隐藏 Study 根节点：XRRig、XRCamera3D 与两手柄必须继续被追踪。
	# 只隐藏研究室的世界物件/UI，并记住每个子节点原状态，返室逐项恢复。
	if study == null:
		return
	var rig = study.get("xr")
	if not v:
		for c in study.get_children():
			if c == rig:
				continue
			if c is CanvasLayer:
				var layer := c as CanvasLayer
				if not _xr_study_visibility.has(c):
					_xr_study_visibility[c] = layer.visible
				layer.visible = false
			elif c is Node3D:
				var node := c as Node3D
				if not _xr_study_visibility.has(c):
					_xr_study_visibility[c] = node.visible
				node.visible = false
		study.visible = true
		return
	for c in _xr_study_visibility:
		if not is_instance_valid(c):
			continue
		if c is CanvasLayer:
			(c as CanvasLayer).visible = bool(_xr_study_visibility[c])
		elif c is Node3D:
			(c as Node3D).visible = bool(_xr_study_visibility[c])
	_xr_study_visibility.clear()
	study.visible = true

func _exit_meeting() -> void:
	if not meeting_active:
		return
	meeting_active = false
	ui.visible = true
	study.set("ui_blocked", not started)
	if study.get("desktop") != null:
		study.get("desktop").enabled = started
	current_state["scene_mode"] = "research_room"
	if meeting != null:
		meeting.set("visible", false)
	if meeting_2d_layer != null:
		meeting_2d_layer.visible = false
	var xr_mode := get_viewport().use_xr and study.get("xr") != null
	if xr_mode:
		_set_xr_study_visible(true)
		_set_xr_meeting_environment(false)
		var rig = study.get("xr")
		if rig.has_method("set_room_interaction_blocked"):
			rig.call("set_room_interaction_blocked", false)
		if meeting != null and meeting.has_method("set_xr_mode"):
			meeting.call("set_xr_mode", false)
	else:
		_set_study_visible(true)
	if study.get("hud") != null:
		study.get("hud").visible = true
	if course_btn != null:
		course_btn.visible = true
	if task_btn != null:
		task_btn.visible = true
	if _saved_cam != null:
		_saved_cam.make_current()
	elif study.get("desktop") != null:
		(study.get("desktop").camera as Camera3D).make_current()
	if banner != null:
		banner.text = "阶段 ｜ %s（%s）｜ %s" % [
			GeoData.node_title(str(current_state.get("chapter_id", "N4_gouba"))), GeoData.node_date_label(str(current_state.get("chapter_id", "N4_gouba"))),
			"桌 B 三维地形" if str(current_state.get("map_mode", "paper_2d")) == "terrain_3d" else "桌 A 二维地图"]
	LearningRecord.log_event("v17_return_to_study", {"focus": pending_focus})
	_report_status(true)

func _set_xr_meeting_environment(active: bool) -> void:
	if study == null:
		return
	var rig = study.get("xr")
	var tracked_cam: Camera3D = (rig.get("camera") as Camera3D) if rig != null else null
	if active:
		if tracked_cam == null:
			return
		_xr_meeting_camera = tracked_cam
		_xr_meeting_saved_environment = tracked_cam.environment
		tracked_cam.environment = ImmersiveSite.viewing_environment()
		return
	if _xr_meeting_camera != null and is_instance_valid(_xr_meeting_camera):
		_xr_meeting_camera.environment = _xr_meeting_saved_environment
	_xr_meeting_camera = null
	_xr_meeting_saved_environment = null

# ---------------------------------------------------------------- 课程主线

func _toggle_stage_task() -> void:
	if stage_task == null or meeting_active or _modal_open:
		return
	if bool(stage_task.get("visible")):
		stage_task.call("close")
	else:
		_open_stage_task()

func _open_stage_task() -> void:
	if stage_task == null or meeting_active or _modal_open:
		return
	if course_panel != null and bool(course_panel.get("visible")):
		course_panel.call("close")
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	study.set("ui_blocked", true)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_tick_focus_seconds()
	stage_task.call("open", str(course_panel.get("current_id")))
	if _last_observed_place != "":
		stage_task.call("note_terrain_focus", _last_observed_place)
	_update_obs_billboard()

func _on_stage_task_closed() -> void:
	study.set("ui_blocked", false)
	if study.get("desktop") != null:
		study.get("desktop").enabled = true
	_update_objective()
	_update_obs_billboard()

func _on_stage_task_map(sid: String, mode: String) -> void:
	stage_task.call("close")
	_apply_course_state(sid, mode)
	if mode == "paper_2d":
		_open_stage_map()
	if audio_bus != null:
		audio_bus.play_chime()

func _on_stage_task_meeting(sid: String) -> void:
	stage_task.call("close")
	_on_course_meeting(sid)

func _toggle_course() -> void:
	if course_panel == null or not started or _modal_open:
		return
	if bool(course_panel.get("visible")):
		course_panel.call("close")
	else:
		_open_course()

func _open_course() -> void:
	if meeting_active or not started or _modal_open:
		return
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	study.set("ui_blocked", true)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	course_panel.call("open")

func _on_course_closed() -> void:
	study.set("ui_blocked", false)
	if study.get("desktop") != null:
		study.get("desktop").enabled = true
	_update_objective()

func _on_course_stage(sid: String) -> void:
	if xr_board != null and bool(xr_board.get("visible")):
		xr_board.call("set_current", sid)
	_apply_course_state(sid, str(current_state.get("map_mode", "paper_2d")))

func _on_course_map(sid: String, mode: String) -> void:
	course_panel.call("close")
	_apply_course_state(sid, mode)
	if mode == "paper_2d":
		_open_stage_map()

func _on_course_meeting(sid: String) -> void:
	if sid != "N4_gouba":
		return
	course_panel.call("close")
	_on_course_stage(sid)
	var s := current_state.duplicate(true)
	s["scene_mode"] = "meeting"
	s["map_mode"] = "terrain_3d"
	_apply_state(s, false)

func _on_course_reveal(_sid: String) -> void:
	if not meeting_active and _viewer != null:
		var updated := current_state.duplicate(true)
		updated["stage_revealed"] = LearningRecord.stage_revealed(str(updated.get("chapter_id", "")))
		updated["course_completed"] = _course_complete()
		updated["campaign_review"] = updated.get("chapter_id", "") == "N7_sidu" and updated["course_completed"]
		current_state = GeoData.map_access(updated)
		_viewer.apply_teaching_state(current_state)
	if meeting != null:
		var rev := bool(course_panel.call("is_revealed", "N4_gouba"))
		meeting.call("configure_nodes", course_nodes, rev)
	_update_objective()

func _apply_course_state(sid: String, mode: String) -> void:
	if sid == "":
		return
	var node := {}
	for n in course_nodes:
		if str((n as Dictionary).get("id", "")) == sid:
			node = n as Dictionary
			break
	if node.is_empty():
		return
	var s := current_state.duplicate(true)
	s.erase("historical_cutoff")
	s["chapter_id"] = sid
	s["time_sort"] = float(node.get("sandbox_time", 8.0))
	if int(node.get("order", 0)) <= 3:
		s["time_key"] = str(node.get("date_label", ""))
	else:
		s["time_key"] = GeoData.time_key(float(node.get("sandbox_time", 8.0)))
	s["focus_location"] = str(node.get("location_id", ""))
	s["map_scope"] = "event"
	s["map_mode"] = mode
	s["scene_mode"] = "research_room"
	s["layers"] = DEFAULT_LAYERS.duplicate() if bool(node.get("show_military", true)) else ["terrain"]
	if mode == "terrain_3d" and str(current_state.get("map_mode", "paper_2d")) != "terrain_3d":
		var hud0 = study.get("hud")
		if hud0 != null:
			hud0.call("flash", "桌 A 的纸图正在飞向桌 B——展开山河。", 3.2)
	_apply_state(s, false)

func _nudge_attention(map_mode: String) -> void:
	if meeting_active or study == null:
		return
	var desk = study.get("desktop")
	if desk == null or not bool(desk.get("enabled")):
		return
	var room = study.get("room")
	if room == null:
		return
	var anchor = room.get("terrain_anchor") if map_mode == "terrain_3d" else room.get("desk_anchor")
	if anchor == null:
		return
	if map_mode == "terrain_3d":
		desk.call("focus_at", anchor.global_position + Vector3(0, -anchor.global_position.y, 1.95),
			anchor.global_position + Vector3(0, 0.04, 0), 1.15)
	else:
		desk.call("focus_at", anchor.global_position + Vector3(0.02, -anchor.global_position.y, 1.46), anchor.global_position, 0.9)

func _on_learning_event(entry: Dictionary) -> void:
	var t := str(entry.get("type", ""))
	if audio_bus != null:
		if t == "map_unfold_completed":
			audio_bus.play_map_grow()
		elif t in ["course_stage_revealed", "stage_workspace_answer", "gouba_judgment", "gouba_reveal"]:
			audio_bus.play_task_done()
	if t == "map_unfold_completed" and not meeting_active:
		_log_stage_step("unfold")
	elif t == "locate_place" and not meeting_active and course_panel != null:
		var p: Dictionary = entry.get("payload", {})
		var sid := str(course_panel.get("current_id"))
		var node := {}
		for n in course_nodes:
			if str((n as Dictionary).get("id", "")) == sid:
				node = n as Dictionary
				break
		var task: Dictionary = node.get("space_task", {})
		if str(p.get("place", "")) == str(task.get("target_place", "")):
			_log_stage_step("place")
	elif t in ["stage_workspace_answer", "course_stage_revealed", "gouba_judgment", "gouba_reveal"]:
		if t == "gouba_judgment":
			LearningRecord.log_stage_step("N4_gouba", "answer")
			_report_status(true)
		elif t == "gouba_reveal":
			LearningRecord.log_stage_step("N4_gouba", "reveal")
			if not meeting_active:
				_on_course_reveal("N4_gouba")
			_report_status(true)
		elif t == "course_stage_revealed" and not meeting_active:
			_on_course_reveal(str(entry.get("payload", {}).get("stage", "")))
			_report_status(true)
		_update_objective()
		if stage_task != null and bool(stage_task.get("visible")):
			stage_task.call("refresh_steps")

func _audio_setup() -> void:
	audio_bus = AudioBus.new()
	audio_bus.name = "AudioBus"
	add_child(audio_bus)
	audio_bus.toggled.connect(_on_audio_toggled)
	_refresh_audio_label()

func _refresh_audio_label() -> void:
	if audio_label == null:
		return
	audio_label.text = "音频：%s（N 切换）" % ["开" if (audio_bus != null and audio_bus.enabled) else "关"]

func _on_audio_toggled(on: bool) -> void:
	_refresh_audio_label()
	var hud0 = study.get("hud") if study != null else null
	if hud0 != null:
		hud0.call("flash", "声音已%s" % ["开" if on else "关"], 1.4)


func _run_audioshot(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(2.5).timeout
	if audio_bus != null:
		audio_bus.set_enabled(true)
	_refresh_audio_label()
	await get_tree().create_timer(0.3).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("before.png"))
	print("AUDIO_SHOT_BEFORE ", dir.path_join("before.png"))
	if audio_bus != null:
		audio_bus.set_enabled(false)
	_refresh_audio_label()
	await get_tree().create_timer(0.4).timeout
	var img2 := get_viewport().get_texture().get_image()
	img2.save_png(dir.path_join("after.png"))
	print("AUDIO_SHOT_AFTER ", dir.path_join("after.png"))
	get_tree().quit(0)

func _log_stage_step(step: String) -> void:
	if course_panel == null:
		return
	var sid := str(course_panel.get("current_id"))
	if sid == "":
		return
	LearningRecord.log_stage_step(sid, step)
	_update_objective()
	if stage_task != null and bool(stage_task.get("visible")):
		stage_task.call("refresh_steps")


## 桌 B 真实点击/聚焦：累计停留秒数，并通知阶段任务卡（terrain_click 来源）
func _on_place_focused(pid: String) -> void:
	if not started or meeting_active:
		return
	_tick_focus_seconds()
	_last_observed_place = pid
	_focus_place = pid
	_focus_started = Time.get_ticks_msec() / 1000.0
	if stage_task != null and bool(stage_task.get("visible")):
		stage_task.call("note_terrain_focus", pid)
	_update_obs_billboard()


func _tick_focus_seconds() -> void:
	if _focus_place == "":
		return
	var elapsed := Time.get_ticks_msec() / 1000.0 - _focus_started
	_focus_accum[_focus_place] = float(_focus_accum.get(_focus_place, 0.0)) + elapsed
	if stage_task != null and stage_task.has_method("note_focus_seconds"):
		stage_task.call("note_focus_seconds", _focus_place, elapsed)
	_focus_place = ""

func _update_objective() -> void:
	var hud0 = study.get("hud")
	if hud0 == null or course_panel == null:
		return
	var sid := str(course_panel.get("current_id"))
	var node := {}
	for n in course_nodes:
		if str((n as Dictionary).get("id", "")) == sid:
			node = n as Dictionary
			break
	if node.is_empty():
		return
	var task: Dictionary = node.get("space_task", {})
	var target := str(task.get("target_place", node.get("location_id", "")))
	var target_name := GeoData.focus_name(target)
	if target_name == "":
		target_name = target
	var is_meeting := bool(task.get("meeting", false))
	var last_stage := int(node.get("order", 0)) >= course_nodes.size()
	var steps := [
		["read", "到桌 A 打开阶段任务卡（K），读本阶段史料"],
		["unfold", "按 M 把桌 A 纸图展开到桌 B"],
		["place", "关掉任务卡，到桌 B 点击 %s 观察地形" % target_name],
		["answer", "进入苟坝会议，听完观点后提交判断" if is_meeting else "按 K 选依据、选地点、写判断"],
		["reveal", "按 K 揭示历史后来"],
	]
	var done := 0
	var next_txt := ""
	var next_step := ""
	for pair in steps:
		var step := str(pair[0])
		var ok := LearningRecord.stage_step_done(sid, step)
		if step == "answer" and not LearningRecord.stage_answer(sid).is_empty():
			ok = true
		if step == "reveal":
			ok = LearningRecord.stage_revealed(sid)
		if ok:
			done += 1
		elif next_txt == "":
			next_txt = str(pair[1])
			next_step = step
	if next_txt == "":
		next_txt = "已完成，按 Tab 回顾课程" if last_stage else "已完成，按 Tab 进入下一阶段"
	# 任务卡打开时鼠标探索被锁，HUD 不能让人误以为现在就能按 M/点桌 B。
	var task_open := stage_task != null and bool(stage_task.get("visible"))
	if task_open and not meeting_active:
		if next_step == "unfold":
			next_txt = "点本卡「展开桌 B」"
		elif next_step == "place":
			next_txt = "收起本卡，到桌 B 点%s" % target_name
		elif next_step == "answer":
			next_txt = "在本卡选依据、选地点、写判断"
		elif next_step == "reveal":
			next_txt = "在本卡揭示历史后来"
		elif next_step == "":
			next_txt = "已完成；收起本卡，或按 Tab 回顾课程" if last_stage else "已完成；收起本卡，或按 Tab 继续"
	if meeting_active:
		hud0.call("set_objective", "苟坝会议 ｜ 听完观点与史料，到第 5 段（表决）提交判断")
		if note_label != null:
			note_label.text = "会议中：Esc 返回研究室；判断与史料保留"
	else:
		var disp_title := GeoData.display_title(sid)
		if Edition.is_maoxuan():
			hud0.call("set_objective", "%s（%s）｜ 下一步：%s" % [
				disp_title, str(node.get("date_label", "")), next_txt])
			if note_label != null:
				note_label.text = "下一步：%s\n步骤 %d/5 ｜ K 本讲讲读卡 · Tab 七讲目录" % [next_txt, done]
		else:
			hud0.call("set_objective", "第%d阶段 %s（%s）｜ 下一步：%s" % [
				int(node.get("order", 0)), str(node.get("title", "")),
				str(node.get("date_label", "")), next_txt])
			if note_label != null:
				var note_txt := "下一步：%s\n步骤 %d/5 ｜ K 阶段任务卡 · Tab 课程目录" % [next_txt, done]
				note_label.text = note_txt
	if banner != null and not meeting_active:
		if Edition.is_maoxuan():
			banner.text = "%s ｜ %s" % [GeoData.display_title(sid), str(node.get("date_label", ""))]
		else:
			banner.text = "阶段 %d/%d ｜ %s ｜ %s" % [int(node.get("order", 0)), course_nodes.size(),
				str(node.get("title", "")), str(node.get("date_label", ""))]

# ---------------------------------------------------------------- 学生状态回传

func _process(delta: float) -> void:
	if _record_cam and not meeting_active and study.get("desktop") != null:
		var rc: Camera3D = study.get("desktop").camera
		var target_pos := Vector3(-2.80, 1.62, 1.95)
		var target_look := Vector3(-2.80, 0.79, 0.76)
		if str(current_state.get("map_mode", "paper_2d")) == "terrain_3d":
			target_pos = Vector3(1.65, 1.78, 1.90)
			target_look = Vector3(2.55, 1.02, -0.55)
		rc.global_position = rc.global_position.lerp(target_pos, 0.07)
		var look := rc.global_position + (-rc.global_transform.basis.z)
		look = look.lerp(target_look, 0.09)
		rc.look_at(look, Vector3.UP)
	if _lock_cam and study != null and study.get("desktop") != null:
		var lc: Camera3D = study.get("desktop").camera
		if lc != null:
			lc.global_position = Vector3(0.2, 1.70, 4.4)
			lc.look_at(Vector3(0.0, 0.95, -0.8), Vector3.UP)
	_status_timer += delta
	if _status_timer >= 2.0:
		_status_timer = 0.0
		_report_status(false)
	if _td:
		_process_teachdemo()
		return
	if _rt2:
		_process_rstour()
	elif _unfold_demo:
		_process_unfolddemo()

func _report_status(force: bool) -> void:
	if not TeachingSession.is_connected_to_teacher():
		return
	var status := _build_status()
	var sig := JSON.stringify(status)
	if not force and sig == _last_status:
		return
	_last_status = sig
	TeachingSession.report_status(status)

func _course_complete() -> bool:
	if course_nodes.is_empty():
		return false
	for node in course_nodes:
		if not LearningRecord.stage_revealed(str(node.get("id", ""))):
			return false
	return true

func _build_status() -> Dictionary:
	if not started:
		var place := "meeting_visit" if visiting_meeting != null else ("atlas" if browsing_atlas else "entrance")
		return {"student_id": "local", "scene": place, "learning_mode": "free_browse", "gouba_revealed": false, "ts": int(Time.get_unix_time_from_system())}
	var tasks := {}
	for k in ["review", "locate", "essay", "evidence"]:
		tasks[k] = LearningRecord.is_task_completed(k)
	var ev := LearningRecord.get_task_progress("evidence")
	var summary := LearningRecord.get_summary()
	var types: Dictionary = summary.get("events_by_type", {})
	var plan := 0
	if meeting != null and meeting.get("sandbox") != null:
		plan = int(meeting.get("sandbox").call("plan_point_count"))
	return {
		"student_id": "local",
		"stage_revealed": LearningRecord.stage_revealed(str(current_state.get("chapter_id", ""))),
		"gouba_revealed": LearningRecord.stage_revealed("N4_gouba"),
		"course_completed": _course_complete(),
		"scene": "meeting" if meeting_active else "research_room",
		"chapter_id": str(current_state.get("chapter_id", "")),
		"teaching_date": GeoData.node_date_label(str(current_state.get("chapter_id", ""))),
		"dem_baseline_key": str(current_state.get("time_key", "")),
		"focus_location": str(current_state.get("focus_location", "")),
		"map_mode": str(current_state.get("map_mode", "paper_2d")),
		"course_stage": str(course_panel.get("current_id")) if course_panel != null else "",
		"course_done": int(course_panel.call("completed_count")) if course_panel != null else 0,
		"course_total": course_nodes.size(),
		"tasks": tasks,
		"evidence_correct": int(ev.get("correct", 0)),
		"evidence_total": int(ev.get("total", 0)),
		"judgement_done": (bool(tasks.get("review", false)) and bool(tasks.get("essay", false))) \
			or int(types.get("gouba_judgment", 0)) > 0 \
			or (course_panel != null and bool(course_panel.call("is_answered", "N4_gouba"))),
		"plan_points": plan,
		"exported": int(types.get("teaching_result_exported", 0)) > 0,
		"ts": int(Time.get_unix_time_from_system()),
	}

# ---------------------------------------------------------------- 联机冒烟

func _run_teachlive() -> void:
	var waited := 0.0
	while current_state.is_empty() and waited < 15.0:
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
	if current_state.is_empty():
		print("TEACHLIVE_FAIL no_state connected=%s" % str(TeachingSession.is_connected_to_teacher()))
		get_tree().quit(2)
		return
	print("TEACHLIVE_OK chapter=%s time=%s focus=%s scope=%s map=%s scene=%s" % [
		str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
		str(current_state.get("focus_location", "")), str(current_state.get("map_scope", "")),
		str(current_state.get("map_mode", "")), str(current_state.get("scene_mode", ""))])
	get_tree().quit(0)

func _run_teachhold() -> void:
	var t := 0.0
	var last_rev := -1
	while t < 14.0:
		await get_tree().create_timer(0.2).timeout
		t += 0.2
		var rev := int(current_state.get("revision", -1))
		if rev != last_rev and not current_state.is_empty():
			last_rev = rev
			print("TEACHHOLD rev=%d chapter=%s time=%s focus=%s scope=%s map=%s scene=%s" % [
				rev, str(current_state.get("chapter_id", "")), str(current_state.get("time_key", "")),
				str(current_state.get("focus_location", "")), str(current_state.get("map_scope", "")),
				str(current_state.get("map_mode", "")), str(current_state.get("scene_mode", ""))])
	print("TEACHHOLD_DONE")
	get_tree().quit(0)

# ---------------------------------------------------------------- V17 数据闭环自检

func _run_v17flow() -> void:
	await get_tree().process_frame
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	var ok := meeting_active and meeting != null
	if ok:
		meeting.call("set_beat", 4, true)
		meeting.set("pending_stance", "against")
		var reason = meeting.get("ct_reason")
		if reason != null:
			reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
		meeting.call("_submit_judgment")
	await get_tree().process_frame
	var summary := LearningRecord.get_summary()
	var types: Dictionary = summary.get("events_by_type", {})
	var before := int(types.get("gouba_judgment", 0))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 11.1, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	var after := int(LearningRecord.get_summary().get("events_by_type", {}).get("gouba_judgment", 0))
	if before < 1 or after < before:
		ok = false
	if meeting_active or not study.visible:
		ok = false
	print("V17FLOW_%s judgments=%d->%d meeting_active=%s study_visible=%s events=%d" % [
		"PASS" if ok else "FAIL", before, after, str(meeting_active), str(study.visible), LearningRecord.get_event_count()])
	get_tree().quit(0 if ok else 1)

## 交付验收：教师服务实际下发状态 → 双桌 → 地形 → 会议判断 → 返回 → 导出学习记录
func _run_v17delivery() -> void:
	print("DELIVERYFLOW_WAIT 等待教师端下发状态…")
	var waited := 0.0
	var submitted := false
	var saw_terrain := false
	var saw_meeting := false
	while waited < 120.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
		if current_state.is_empty():
			continue
		var scene := str(current_state.get("scene_mode", "research_room"))
		var mode := str(current_state.get("map_mode", "paper_2d"))
		if mode == "terrain_3d" and scene == "research_room":
			saw_terrain = true
		if scene == "meeting":
			saw_meeting = true
			if not submitted:
				await get_tree().create_timer(1.2).timeout
				if meeting != null and meeting_active:
					meeting.call("set_beat", 4, true)
					meeting.set("pending_stance", "against")
					var reason = meeting.get("ct_reason")
					if reason != null:
						reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
					meeting.call("_submit_judgment")
					submitted = true
					print("DELIVERYFLOW_JUDGMENT 已提交")
		if submitted and scene == "research_room" and mode == "paper_2d" \
				and float(current_state.get("time_sort", 0.0)) >= 15.0:
			var path := LearningRecord.export_learning_result()
			var exists := path != "" and FileAccess.file_exists(path)
			print("DELIVERYFLOW_%s terrain=%s meeting=%s export=%s file=%s" % [
				"PASS" if (saw_terrain and saw_meeting and exists) else "FAIL",
				str(saw_terrain), str(saw_meeting), str(exists), path])
			await get_tree().process_frame
			get_tree().quit(0 if (saw_terrain and saw_meeting and exists) else 1)
			return
	print("DELIVERYFLOW_FAIL timeout terrain=%s meeting=%s submitted=%s state=%s" % [
		str(saw_terrain), str(saw_meeting), str(submitted), str(current_state)])
	get_tree().quit(2)

func _run_v17hover() -> void:
	await get_tree().process_frame
	_viewer.call("fold_back", true)
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "global", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	var cam: Camera3D = study.get("desktop").camera
	var isys = study.get("interact_sys")
	var marks: Dictionary = _viewer.get("markers")
	for pid in marks:
		var mk: Node3D = marks[pid]
		var mp: Vector3 = mk.global_position + Vector3(0, 0.03, 0)
		print("[HOVERDBG] ", pid, " pos=", mk.global_position, " scale=", mk.scale)
		var dir := (mp - cam.global_position).normalized()
		cam.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), mp - dir * 2.0)
		var got: String = str(isys.call("update_hover", cam, 3.4))
		print("[HOVERDBG]   hover=", got, " hovered=", str(isys.get("hovered")))
		if pid == "tucheng":
			for ch in mk.get_children():
				if ch is Area3D:
					print("[HOVERDBG] area layer=", ch.collision_layer, " mask=", ch.collision_mask, " monitoring=", ch.monitoring, " monitorable=", ch.monitorable)
					for cc in ch.get_children():
						if cc is CollisionShape3D:
							print("[HOVERDBG] shape disabled=", cc.disabled, " shape=", cc.shape)
			var space := get_viewport().get_world_3d().direct_space_state
			var from := mp + Vector3(0, 1.2, 0)
			var to := mp - Vector3(0, 1.2, 0)
			var q := PhysicsRayQueryParameters3D.create(from, to, 2)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			print("[HOVERDBG] down ray=", str(space.intersect_ray(q)))
	get_tree().quit(0)

func _run_v17check() -> void:
	await get_tree().process_frame
	var ok := true
	if not GeoData.verify_control_points():
		ok = false
	# 2) 时间门禁
	if not GeoData.verify_time_gates():
		ok = false
	# 3) 桌 A/B 同一视图
	var st := {"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room",
		"layers": DEFAULT_LAYERS}
	_apply_state(st)
	await get_tree().process_frame
	var event_bbox: Array = GeoData.bbox_for_state(st)
	var field_bbox: Array = _viewer.get("bbox")
	if str(field_bbox) != str(event_bbox):
		ok = false
		print("[V17CHECK] bbox mismatch viewer=%s geo=%s" % [str(field_bbox), str(event_bbox)])
	print("[V17CHECK] N4 event bbox=%s span=%.1fkm aspect=%.2f note=%s" % [
		str(event_bbox), GeoData.bbox_span_km(event_bbox), GeoData.bbox_aspect(event_bbox), str(_viewer.call("view_note"))])
	# 4) 展开 + 聚焦
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	var focused: Dictionary = _viewer.call("focus_place", "dagu_xinchang")
	if focused.is_empty():
		ok = false
		print("[V17CHECK] dagu_xinchang 未能在桌 B 聚焦")
	print("[V17CHECK] focused=%s highlight=%s" % [str(focused.get("name", "")), str(_viewer.get("highlight_id"))])
	# 5) 返回桌 A
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	var folded := bool(_viewer.call("can_unfold"))
	if not folded:
		ok = false
	print("V17CHECK_%s bbox=%s folded=%s" % ["PASS" if ok else "FAIL", str(event_bbox), str(folded)])
	get_tree().quit(0 if ok else 1)

# ---------------------------------------------------------------- 课程闭环自检

func _run_coursecheck() -> void:
	LearningRecord.reset_session()
	await get_tree().process_frame
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	var cp = course_panel
	checks["nodes7"] = course_nodes.size() == 7
	cp.call("open")
	await get_tree().process_frame
	checks["panel_open"] = bool(cp.get("visible"))
	cp.call("set_current", "N1_zunyi")
	await get_tree().process_frame
	checks["start_n1"] = str(cp.get("current_id")) == "N1_zunyi"
	for sid in ["N1_zunyi", "N2_tucheng", "N3_zhaxi"]:
		cp.call("_select", sid)
		await get_tree().process_frame
		(cp.get("_answer") as TextEdit).text = "依据 S01：这一阶段的时间、地点与行动可以从史料核对。"
		cp.call("_on_submit")
		await get_tree().process_frame
		cp.call("_on_reveal")
		await get_tree().process_frame
		if not bool(cp.call("is_answered", sid)):
			fails.append("answer_" + sid)
		if not bool(cp.call("is_revealed", sid)):
			fails.append("reveal_" + sid)
	# 苟坝判断前 N5 锁定
	cp.call("_select", "N5_lubanchang")
	await get_tree().process_frame
	checks["n5_locked"] = str(cp.get("current_id")) != "N5_lubanchang"
	# 会议内判断 + 揭示后解锁
	cp.call("mark_meeting_judgment", "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中。")
	cp.call("mark_meeting_reveal")
	await get_tree().process_frame
	checks["n4_answered"] = bool(cp.call("is_answered", "N4_gouba"))
	cp.call("_select", "N5_lubanchang")
	await get_tree().process_frame
	checks["n5_unlocked"] = str(cp.get("current_id")) == "N5_lubanchang"
	cp.call("_select", "N6_sandu")
	await get_tree().process_frame
	checks["state_follows"] = str(current_state.get("chapter_id", "")) == "N6_sandu"
	cp.call("close")
	await get_tree().process_frame
	checks["panel_closed"] = not bool(cp.get("visible"))
	var path := LearningRecord.export_learning_result()
	checks["export"] = path != "" and FileAccess.file_exists(path)
	checks["record"] = LearningRecord.get_event_count() > 10
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	print("[COURSECHECK] ", checks, " fails=", fails)
	print("COURSECHECK_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 历史门禁自检

func _run_historycheck() -> void:
	var checks := {}
	var fails: Array = []
	var hpath := Edition.nodes_path()
	var f := FileAccess.open(hpath, FileAccess.READ)
	if f == null and hpath != NODES_JSON:
		f = FileAccess.open(NODES_JSON, FileAccess.READ)
	var doc: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
	var by := {}
	if doc is Dictionary:
		for n in (doc as Dictionary).get("nodes", []):
			by[str((n as Dictionary).get("id", ""))] = n
	var forbid := {
		"N1_zunyi": ["四渡", "南渡乌江"],
		"N2_tucheng": ["1月29日", "一渡赤水"],
		"N3_zhaxi": ["2月11日", "2月18日", "二渡赤水"],
		"N4_gouba": ["3月11日", "3月12日", "三人团", "取消进攻"],
		"N5_lubanchang": ["3月16日", "茅台", "三渡赤水"],
		"N6_sandu": ["3月21日", "四渡赤水"],
	}
	for sid in forbid:
		var n: Dictionary = by.get(sid, {})
		var pre := JSON.stringify({
			"known": n.get("known", []),
			"quotes": n.get("source_quotes", []),
			"background": n.get("background", []),
		})
		var hit := []
		for word in forbid[sid]:
			if pre.find(str(word)) >= 0:
				hit.append(word)
		checks["gate_" + sid] = hit.is_empty()
		if not hit.is_empty():
			fails.append(sid + ":" + ",".join(hit))
	checks["early_military_off"] = (not bool(by["N1_zunyi"].get("show_military", true))) 		and (not bool(by["N2_tucheng"].get("show_military", true))) 		and (not bool(by["N3_zhaxi"].get("show_military", true)))
	checks["late_military_on"] = bool(by["N4_gouba"].get("show_military", false)) 		and bool(by["N5_lubanchang"].get("show_military", false))
	checks["later_quotes_present"] = (by["N2_tucheng"].get("later_quotes", []) as Array).size() > 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	print("[HISTORYCHECK] ", checks, " fails=", fails)
	print("HISTORYCHECK_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 时间线自检

func _run_timelinetest() -> void:
	var fails: Array = []
	var note := str(GeoData.map_view.get("course_time_note", ""))
	if note.find("3/18") < 0 and note.find("03-18") < 0:
		fails.append("map_view course_time_note")
	var n7: Dictionary = {}
	for n in course_nodes:
		if str((n as Dictionary).get("id", "")) == "N7_sidu":
			n7 = n as Dictionary
			break
	var stage_note := str(n7.get("time_axis_note", ""))
	var route_note := str(n7.get("route_note", ""))
	if stage_note.find("3/18") < 0:
		fails.append("N7 time_axis_note")
	if route_note.find("太平渡") < 0:
		fails.append("N7 route_note")
	print("[TIMELINETEST] note=", note, " stage=", stage_note, " route=", route_note)
	print("TIMELINETEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	for f in fails:
		print("[TIMELINETEST] FAIL ", f)
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 路线数据自检

func _run_routetest() -> void:
	var fails: Array = []
	var base_layers := ["terrain", "red_ops", "kmt_ops", "battle_sites"]
	var cases := [
		{"chapter": "N2_tucheng", "revealed": false, "events": 0, "segments": 0},
		{"chapter": "N2_tucheng", "revealed": true, "events": 1, "segments": 1},
		{"chapter": "N3_zhaxi", "revealed": true, "events": 2, "segments": 2},
		{"chapter": "N5_lubanchang", "revealed": true, "events": 2, "segments": 3},
		{"chapter": "N6_sandu", "revealed": true, "events": 3, "segments": 4},
		{"chapter": "N7_sidu", "revealed": true, "events": 4, "segments": 5},
	]
	for c in cases:
		var state := {
			"chapter_id": str(c.get("chapter", "N2_tucheng")),
			"time_sort": 99.0,
			"layers": base_layers,
			"stage_revealed": bool(c.get("revealed", true)),
		}
		var events := GeoData.campaign_visible(state)
		var segments := GeoData.campaign_route_segments(state)
		var ok_events := events.size() == int(c.get("events", 0))
		var ok_segments := segments.size() == int(c.get("segments", 0))
		print("[ROUTETEST] %s revealed=%s events=%d/%d segments=%d/%d" % [
			state["chapter_id"], str(state["stage_revealed"]),
			events.size(), int(c.get("events", 0)), segments.size(), int(c.get("segments", 0))])
		if not ok_events:
			fails.append("%s events" % state["chapter_id"])
		if not ok_segments:
			fails.append("%s segments" % state["chapter_id"])

	var counts := {}
	var total_points := 0
	for route in GeoData.campaign_routes:
		var event: Dictionary = route
		var rid := str(event.get("id", ""))
		var segs: Array = event.get("segments", [])
		var primary := str(event.get("primary_crossing", ""))
		var crossings: Array = event.get("crossings", [])
		if primary == "" or not crossings.has(primary):
			fails.append("%s primary_crossing" % rid)
		elif GeoData.location(primary).is_empty():
			fails.append("%s primary location" % rid)
		var expected := {"C1": 1, "C2": 2, "C3": 1, "C4": 1}
		var npoints := 0
		for raw in segs:
			var seg: Dictionary = raw
			for key in ["unit", "source_date", "date_note", "source_feature"]:
				if not seg.has(key):
					fails.append("%s missing %s" % [rid, key])
			var pts: Array = seg.get("points", [])
			npoints += pts.size()
			for p in pts:
				if not (p is Array and (p as Array).size() >= 2):
					fails.append("%s bad point" % rid)
					continue
				if not GeoData.bbox_contains(GeoData.global_bbox, float(p[0]), float(p[1]), 0.001):
					fails.append("%s out of bbox" % rid)
		counts[rid] = npoints
		total_points += npoints
		if segs.size() != int(expected.get(rid, 0)):
			fails.append("%s segment count" % rid)
		if rid in ["C1", "C3", "C4"] and (event.get("points", []) as Array).is_empty():
			fails.append("%s points empty" % rid)
	print("[ROUTETEST] point_counts=", counts, " total=", total_points)
	if int(counts.get("C1", 0)) != 22: fails.append("C1 points")
	if int(counts.get("C2", 0)) != 42: fails.append("C2 points")
	if int(counts.get("C3", 0)) != 11: fails.append("C3 points")
	if int(counts.get("C4", 0)) != 9: fails.append("C4 points")
	if total_points != 84: fails.append("total points")
	print("ROUTETEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	for f in fails:
		print("[ROUTETEST] FAIL ", f)
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 空间学习路径自检

func _run_spacecheck() -> void:
	LearningRecord.reset_session()
	await get_tree().process_frame
	started = true
	course_panel.call("set_current", "N1_zunyi")
	stage_task.call("open", "N1_zunyi")
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["panel_open"] = bool(stage_task.get("visible"))
	checks["steps5"] = (stage_task.get("_steps_box") as VBoxContainer).get_child_count() == 5
	checks["evidence1"] = (stage_task.get("_checks") as Array).size() == 1
	# P0-C：place_options 仅 1 个时，自动补邻近干扰项 + 中性首项，选项数 >= 3
	var place_opt: OptionButton = stage_task.get("_place")
	checks["place_expanded"] = place_opt.get_item_count() >= 3
	# 中性首项（占位）元数据为空，且默认选中它
	checks["place_placeholder"] = str(place_opt.get_item_metadata(0)) == "" and place_opt.selected == 0
	# 空间动作事件 → 步骤
	LearningRecord.log_event("map_unfold_completed", {})
	await get_tree().process_frame
	checks["unfold_step"] = LearningRecord.stage_step_done("N1_zunyi", "unfold")
	# 依据 + 理由先填好
	var chk: CheckBox = (stage_task.get("_checks") as Array)[0]["check"]
	chk.button_pressed = true
	(stage_task.get("_reason") as TextEdit).text = "会议集中解决军事和组织问题，改变了此后的行军领导与原则。"
	# P0-C：默认占位（未真实观察）→ 提交应被拦下，place_ok 必须为 false
	stage_task.call("_on_submit")
	await get_tree().process_frame
	var ans0 := LearningRecord.stage_answer("N1_zunyi")
	checks["blocked_without_observation"] = ans0.is_empty()
	# 桌 B 真实点击（terrain_click）→ 再提交应通过，place_ok 为 true
	stage_task.call("note_terrain_focus", "zunyi_site")
	stage_task.call("note_focus_seconds", "zunyi_site", 2.5)
	await get_tree().process_frame
	stage_task.call("_on_submit")
	await get_tree().process_frame
	var ans := LearningRecord.stage_answer("N1_zunyi")
	checks["answer"] = not ans.is_empty()
	checks["refs_ok"] = bool(ans.get("refs_ok", false))
	checks["place_ok"] = bool(ans.get("place_ok", false))
	checks["place_origin"] = str(ans.get("place_origin", "")) == "terrain_click"
	checks["focus_seconds_recorded"] = float(ans.get("place_focus_seconds", 0.0)) >= 2.0
	LearningRecord.log_event("locate_place", {"place": "zunyi_site", "name": "遵义"})
	await get_tree().process_frame
	checks["place_step"] = LearningRecord.stage_step_done("N1_zunyi", "place")
	stage_task.call("_on_reveal")
	await get_tree().process_frame
	checks["revealed"] = LearningRecord.stage_revealed("N1_zunyi")
	checks["later_visible"] = bool((stage_task.get("_later_box") as VBoxContainer).visible)
	stage_task.call("close")
	checks["closed"] = not bool(stage_task.get("visible"))
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	print("[SPACECHECK] ", checks, " fails=", fails)
	print("SPACECHECK_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- XR 课程板自检（桌面模拟，非头显实测）

func _run_xrboardcheck() -> void:
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	var board = load("res://scripts/experience/xr_course_board.gd").new()
	add_child(board)
	board.call("setup", course_nodes)
	board.call("open")
	await get_tree().process_frame
	checks["board_visible"] = bool(board.get("visible"))
	checks["board_stage"] = str(board.get("current_id")) == "N1_zunyi"
	board.call("set_current", "N2_tucheng")
	await get_tree().process_frame
	checks["board_nav"] = str(board.get("current_id")) == "N2_tucheng"
	# 从板面前方 1m 射向板中心：应命中并按下
	var hit: bool = bool(board.call("try_press", Vector3(0, 0, 1.0), Vector3(0, 0, -1)))
	checks["board_ray"] = hit
	var hit2: bool = bool(board.call("try_hover", Vector3(0, 0, 1.0), Vector3(0, 0, -1)))
	checks["board_hover"] = hit2
	checks["board_text"] = str((board.get("_title") as Label).text).find("土城") >= 0
	board.call("close")
	await get_tree().process_frame
	checks["board_closed"] = not bool(board.get("visible"))
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	print("[XRBOARDCHECK] ", checks, " fails=", fails)
	print("XRBOARDCHECK_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

func _run_stageshot(dir: String) -> void:
	## 任务卡版式核对：折叠/展开/长状态三态，按当前窗口尺寸出图
	DirAccess.make_dir_recursive_absolute(dir)
	started = true
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	stage_task.call("open", "N4_gouba")
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/stage_01_collapsed.png")
	stage_task.call("_set_expanded", true)
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/stage_02_expanded.png")
	stage_task.call("_set_expanded", false)
	await get_tree().process_frame
	stage_task.call("_set_status", "还没有真实观察地点：先到桌 B 点击地名，或在上方下拉里主动选择一项，再提交。", UITheme.DANGER)
	for i in 3:
		await get_tree().process_frame
	await _shot(dir + "/stage_03_status.png")
	get_tree().quit(0)


func _run_startshot(dir: String) -> void:
	## 开场面板版式核对：保留 StartPanel，按当前窗口尺寸出图
	DirAccess.make_dir_recursive_absolute(dir)
	for i in 10:
		await get_tree().process_frame
	print("[UI] win=", DisplayServer.window_get_size(),
		" vp=", get_viewport().get_visible_rect().size,
		" content_scale=", get_window().content_scale_factor,
		" final_scale=", get_viewport().get_final_transform().get_scale(),
		" screen_scale=", DisplayServer.screen_get_scale())
	await _shot(dir + "/start_01.png")
	get_tree().quit(0)


func _run_mapshot(path: String) -> void:
	## 直接导出桌 A 纸图的绘制结果（SubViewport 纹理），用于核对山体阴影是否铺满
	started = true
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	for i in 20:
		await get_tree().process_frame
	var viewer := get_tree().root.find_child("TerrainViewer", true, false)
	if viewer != null:
		var vp: SubViewport = viewer.get("map_viewport")
		if vp != null:
			var img := vp.get_texture().get_image()
			img.save_png(path)
			print("[MAPSHOT] ", path, " ", img.get_size())
			viewer.call("open_map_inspect")
			await get_tree().create_timer(0.6).timeout
			await _shot(path.get_basename() + "_inspect.png")
	get_tree().quit(0)

func _run_enemyshot(dir: String) -> void:
	## 自由查阅全图 + 双方兵线预演四拍；不是“画完就算”，每拍都导出解释面板。
	DirAccess.make_dir_recursive_absolute(dir)
	started = false
	for i in 12:
		await get_tree().process_frame
	_browse_campaign()
	await get_tree().create_timer(0.9).timeout
	var reader = _viewer.get("_inspect_panel") if _viewer != null else null
	if reader == null:
		print("ENEMYSHOT_FAIL reader=null")
		get_tree().quit(1)
		return
	await _shot(dir + "/01_enemy_overview.png")
	reader.call("_toggle_rehearsal")
	await get_tree().create_timer(0.6).timeout
	await _shot(dir + "/02_beat_gouba.png")
	for i in [1, 2, 3]:
		reader.call("_set_beat", i)
		await get_tree().create_timer(0.5).timeout
		await _shot(dir + "/0%d_beat_%s.png" % [i + 2, ["gouba", "lubanchang", "sandu", "sidu"][i]])
	var painter = reader.get("painter")
	print("ENEMYSHOT_DONE beats=%d enemy_allowed=%s" % [
		int(painter.call("rehearsal_count")) if painter != null else -1,
		str(painter.get("enemy_allowed")) if painter != null else "null"])
	get_tree().quit(0)


func _run_sandshot(dir: String) -> void:
	## 桌 B 三维地形（展开态）核对：看地名标签、山体、河道是否齐全
	DirAccess.make_dir_recursive_absolute(dir)
	started = true
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var viewer := get_tree().root.find_child("TerrainViewer", true, false)
	if viewer != null:
		viewer.call("start_unfold", true)
	_nudge_attention("terrain_3d")
	for i in 40:
		await get_tree().process_frame
	await get_tree().create_timer(3.0).timeout
	if viewer != null:
		print("[SAND] bbox=", viewer.get("bbox"), " labels=", (viewer.get("labels") as Dictionary).keys(), " markers=", (viewer.get("markers") as Dictionary).keys())
	await _shot(dir + "/sand_01.png")
	var desk = study.get("desktop")
	if desk != null and desk.get("camera") != null:
		var cam: Camera3D = desk.get("camera")
		cam.global_position = Vector3(0.9, 1.35, 1.2)
		cam.look_at(Vector3(2.6, 0.95, -0.6), Vector3.UP)
		await get_tree().create_timer(1.2).timeout
		await _shot(dir + "/sand_02_close.png")
	# 全域视野（N7 复盘口径，跳过教学门禁）：核对白模上的贴地省界线与省名大字
	_apply_state({"chapter_id": "N7_sidu", "time_sort": 18.0, "focus_location": "",
		"map_scope": "global", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS}, false)
	var wide: Array = []
	if viewer != null:
		wide = viewer.call("province_debug") as Array
	var room = study.get("room")
	if desk != null and desk.get("camera") != null and room != null and room.get("terrain_anchor") != null:
		var anchor: Vector3 = (room.get("terrain_anchor") as Node3D).global_position
		var wcam: Camera3D = desk.get("camera")
		wcam.global_position = anchor + Vector3(0.0, 1.28, 2.15)
		wcam.look_at(anchor + Vector3(0.0, 0.02, 0.0), Vector3.UP)
	await get_tree().create_timer(1.2).timeout
	if viewer != null:
		print("[SAND] wide bbox=", viewer.get("bbox"), " provinces=", wide)
	await _shot(dir + "/sand_03_wide.png")
	get_tree().quit(0)


func _run_courseshot(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	started = true
	_open_course()
	await get_tree().process_frame
	course_panel.call("set_current", "N1_zunyi")
	await get_tree().process_frame
	await _shot(dir + "/course_01_n1.png")
	course_panel.call("set_current", "N4_gouba")
	await get_tree().process_frame
	await _shot(dir + "/course_02_n4.png")
	course_panel.call("set_current", "N5_lubanchang")
	await get_tree().process_frame
	await _shot(dir + "/course_03_n5_locked.png")
	course_panel.call("close")
	await get_tree().process_frame
	await _shot(dir + "/course_04_room.png")
	get_tree().quit(0)

func _run_xrboardshot(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	var board = load("res://scripts/experience/xr_course_board.gd").new()
	add_child(board)
	board.call("setup", course_nodes)
	board.global_position = Vector3(0, 1.5, 0)
	board.call("open")
	if study.get("hud") != null:
		study.get("hud").visible = false
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.5, 1.55)
	cam.look_at(Vector3(0, 1.5, 0), Vector3.UP)
	cam.fov = 62.0
	cam.make_current()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var vp = board.get("_vp")
	if vp != null:
		(vp as SubViewport).get_texture().get_image().save_png(dir + "/xr_board_ui.png")
	get_viewport().get_texture().get_image().save_png(dir + "/xr_course_board.png")
	print("[XRBOARDSHOT] ", dir + "/xr_course_board.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- 双桌截图

func _run_rshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	_apply_state(_default_state())
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	await _shot(dir + "/r01_default_folded.png")
	cam.global_position = Vector3(-1.7, 1.35, 2.0)
	cam.look_at(Vector3(-2.8, 0.82, 0.6), Vector3.UP)
	await _shot(dir + "/r02_deskA_map.png")
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	cam.global_position = Vector3(1.1, 1.38, 2.35)
	cam.look_at(Vector3(2.35, 0.98, -0.55), Vector3.UP)
	await _shot(dir + "/r03_deskB_3d.png")
	cam.global_transform = keep
	await _shot(dir + "/r04_wide_after_unfold.png")
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	await _shot(dir + "/r05_folded_again.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- V17 交付截图

func _run_v17shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	_apply_state(_default_state())
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	cam.global_position = Vector3(-0.30, 1.95, 3.80)
	cam.look_at(Vector3(-0.20, 0.95, -0.30), Vector3.UP)
	keep = cam.global_transform
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await _shot(dir + "/student_01_room_dual_desk.png")
	cam.global_position = Vector3(-2.80, 2.05, 2.28)
	cam.look_at(Vector3(-2.80, 0.79, 0.78), Vector3.UP)
	await _shot(dir + "/student_02_deskA_real_map.png")
	# 放大桌 A 局部（事件视野）
	cam.global_position = Vector3(-2.80, 2.15, 1.12)
	cam.look_at(Vector3(-2.80, 0.79, 0.74), Vector3.UP)
	await _shot(dir + "/student_03_deskA_close.png")
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 900:
		await get_tree().process_frame
		guard += 1
	cam.global_position = Vector3(1.55, 1.95, 1.75)
	cam.look_at(Vector3(2.55, 1.00, -0.55), Vector3.UP)
	await _shot(dir + "/student_04_deskB_real_dem.png")
	cam.global_position = Vector3(2.40, 1.55, 0.45)
	cam.look_at(Vector3(2.72, 1.05, -0.62), Vector3.UP)
	await _shot(dir + "/student_05_deskB_close.png")
	# 会议
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/student_06_meeting.png")
	# 返回研究室（恢复双桌）
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	cam.global_transform = keep
	await _shot(dir + "/student_07_back_to_room.png")
	# 时间推进后的桌 A：同一条路线的门控变化
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 15.5, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	cam.global_position = Vector3(-2.80, 2.05, 2.28)
	cam.look_at(Vector3(-2.80, 0.79, 0.78), Vector3.UP)
	await _shot(dir + "/student_08_deskA_time_155.png")
	# 时间推进后的桌 B：军事图层随 time_sort 变化
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 15.5, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room",
		"fast": true, "layers": DEFAULT_LAYERS})
	var g2 := 0
	while not bool(_viewer.call("is_interactive")) and g2 < 900:
		await get_tree().process_frame
		g2 += 1
	cam.global_position = Vector3(1.55, 1.95, 1.75)
	cam.look_at(Vector3(2.55, 1.00, -0.55), Vector3.UP)
	await _shot(dir + "/student_09_deskB_time_155.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- 教师联动演示（按帧）

var _td := false
var _td_frame := 0

func _setup_teachdemo() -> void:
	await get_tree().process_frame
	_td = true

func _process_teachdemo() -> void:
	_td_frame += 1
	var f := _td_frame
	if f == 60:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "terrain_3d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	elif f == 360:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	elif f == 570:
		_apply_state({"chapter_id": "N4_gouba", "time_key": "1935-03-10", "time_sort": 10.2,
			"focus_location": "dagu_xinchang", "map_scope": "event",
			"map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	elif f == 700:
		get_tree().quit(0)

# ---------------------------------------------------------------- 走查/展开录像

var _rt2 := false
var _rt2_frame := 0
var _rt2_cam: Camera3D
var _rt2_pos := Vector3.ZERO
var _rt2_look := Vector3.ZERO

func _setup_rstour() -> void:
	await get_tree().process_frame
	_rt2 = true
	_rt2_cam = study.get("desktop").camera
	_rt2_pos = Vector3(-1.9, 1.45, 2.4)
	_rt2_look = Vector3(-2.6, 0.9, 0.7)
	_rt2_cam.global_position = _rt2_pos
	_rt2_cam.look_at(_rt2_look, Vector3.UP)

func _process_rstour() -> void:
	_rt2_frame += 1
	var f := _rt2_frame
	if f == 60:
		_rt2_pos = Vector3(-2.0, 1.30, 2.0); _rt2_look = Vector3(-2.8, 0.82, 0.6)
	elif f == 200:
		_rt2_pos = Vector3(1.0, 1.35, 2.2); _rt2_look = Vector3(0.5, 0.9, -0.7)
	elif f == 340:
		_rt2_pos = Vector3(2.2, 1.55, 2.6); _rt2_look = Vector3(-1.2, 1.0, -0.6)
	elif f == 480:
		_rt2_pos = Vector3(1.2, 1.50, -2.8); _rt2_look = Vector3(-1.0, 1.0, 1.2)
	elif f == 620:
		_rt2_pos = Vector3(-1.9, 1.45, 2.4); _rt2_look = Vector3(-2.6, 0.9, 0.7)
	var t := 0.06
	_rt2_cam.global_position = _rt2_cam.global_position.lerp(_rt2_pos, t)
	var look := _rt2_cam.global_position + (-_rt2_cam.global_transform.basis.z)
	look = look.lerp(_rt2_look, t)
	_rt2_cam.look_at(look, Vector3.UP)
	if f == 760:
		get_tree().quit(0)

var _unfold_demo := false
var _ud_frame := 0

func _setup_unfolddemo() -> void:
	await get_tree().process_frame
	_unfold_demo = true
	_ud_frame = 0

func _process_unfolddemo() -> void:
	_ud_frame += 1
	if _ud_frame == 60:
		_viewer.call("start_unfold", false)
	elif _ud_frame == 520:
		_viewer.call("fold_back", true)
	elif _ud_frame == 700:
		get_tree().quit(0)

# ---------------------------------------------------------------- 多角度截图

func _run_taskshot(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	LearningRecord.reset_session()
	await get_tree().process_frame
	started = true
	course_panel.call("set_current", "N1_zunyi")
	stage_task.call("open", "N1_zunyi")
	await get_tree().process_frame
	await get_tree().process_frame
	# 1) 折叠态侧栏（默认，≤屏高 1/3）
	await _shot(dir + "/task_01_collapsed.png")
	# 2) 展开全文态
	stage_task.call("_toggle_expanded")
	await get_tree().process_frame
	await _shot(dir + "/task_02_expanded.png")
	stage_task.call("_set_expanded", false)
	# 3) 关卡后：桌 B 上方空间观察反馈（先模拟真实观察与停留秒数）
	stage_task.call("note_focus_seconds", "zunyi_site", 12.0)
	stage_task.call("note_terrain_focus", "zunyi_site")
	await get_tree().process_frame
	stage_task.call("close")
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/task_03_spatial.png")
	get_tree().quit(0)

func _run_stage_shot(sid: String, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	LearningRecord.reset_session()
	await get_tree().process_frame
	started = true
	course_panel.call("set_current", sid)
	stage_task.call("open", sid)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/placeholder_" + sid + ".png")
	get_tree().quit(0)

func _run_paperlook(path: String) -> void:
	# 独立相机俯视桌 A 纸图：排查图面朝向/文字方向，不受桌面控制器回正影响
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	var card := get_node_or_null("StageTaskCard")
	if card != null:
		card.visible = false
	await get_tree().process_frame
	var cam := Camera3D.new()
	cam.fov = 75.0
	add_child(cam)
	cam.global_position = Vector3(-2.90, 2.10, 0.50)
	cam.look_at(Vector3(-2.90, 0.78, 0.50), Vector3(0, 0, -1))
	cam.current = true
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[PAPERLOOK] ", path)
	get_tree().quit(0)

func _run_room2shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	if study.get("desktop") != null:
		study.get("desktop").enabled = false
	await get_tree().process_frame
	var cam: Camera3D = study.get("desktop").camera
	var keep := cam.global_transform
	await _shot(dir + "/study_01_default.png")
	cam.global_position = Vector3(-2.9, 1.52, 1.85)
	cam.look_at(Vector3(-2.9, 0.78, 0.42), Vector3.UP)
	await _shot(dir + "/study_02_deskA.png")
	cam.global_position = Vector3(0.9, 1.3, 2.2)
	cam.look_at(Vector3(0.6, 0.9, -0.6), Vector3.UP)
	await _shot(dir + "/study_03_deskB.png")
	# 俯视桌 A 纸图：核对图面朝向与文字方向
	cam.global_position = Vector3(-3.85, 1.58, 1.78)
	cam.look_at(Vector3(-2.72, 0.78, 0.42), Vector3.UP)
	await _shot(dir + "/study_04_deskA_top.png")
	cam.global_transform = keep
	get_tree().quit(0)

func _shot(path: String) -> void:
	await get_tree().process_frame
	_clear_hud()
	await get_tree().process_frame
	_clear_hud()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[V17SHOT] ", path)

func _clear_hud() -> void:
	if study != null and study.get("hud") != null:
		study.get("hud").call("clear_flash")
	if meeting != null and meeting.has_method("set_status"):
		meeting.call("set_status", " ")

# ---------------------------------------------------------------- 自检

func _run_meetingprobe(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	LearningRecord.reset_session()
	if course_panel != null:
		(course_panel.get("revealed") as Dictionary).clear()
		(course_panel.get("answered") as Dictionary).clear()
		(course_panel.get("visited") as Dictionary).clear()
	await get_tree().process_frame
	started = true
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting",
		"layers": DEFAULT_LAYERS, "fast": true})
	var guard := 0
	while not meeting_active and guard < 240:
		await get_tree().process_frame
		guard += 1
	await get_tree().create_timer(1.2).timeout
	if meeting != null and meeting.has_method("_toggle_desktop_notes"):
		meeting.call("_toggle_desktop_notes")
		await get_tree().process_frame
	await _flow_shot(dir.path_join("meeting_open.png"))
	if meeting != null:
		meeting.call("set_beat", 4, true)
		meeting.set("pending_stance", "against")
		var reason = meeting.get("ct_reason")
		if reason != null:
			reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
		var dreason = meeting.get("desktop_reason")
		if dreason != null:
			dreason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
		meeting.call("_submit_judgment")
		await get_tree().process_frame
		await _flow_shot(dir.path_join("meeting_submitted.png"))
		print("[MEETPROBE] before_reveal judgments=%s revealed=%s beat=%s stage=%s" % [
			str(meeting.get("judgments")), str(meeting.get("revealed")),
			str(meeting.get("current_beat")), str(LearningRecord.stage_revealed("N4_gouba"))])
		var btn: Button = meeting.get("ct_reveal_btn")
		if btn != null:
			btn.emit_signal("pressed")
		else:
			meeting.call("_reveal")
		await get_tree().process_frame
		await get_tree().create_timer(0.3).timeout
		await _flow_shot(dir.path_join("meeting_revealed.png"))
		print("[MEETPROBE] after_reveal judgments=%s revealed=%s beat=%s stage=%s" % [
			str(meeting.get("judgments")), str(meeting.get("revealed")),
			str(meeting.get("current_beat")), str(LearningRecord.stage_revealed("N4_gouba"))])
	get_tree().quit(0)


func _run_flowtour(dir: String) -> void:
	## 全流程视觉巡检：七阶段任务卡 → 提交 → 揭示 → 二维读图 → 三维地形。
	## 该入口只用于开发验收，不改变正常课堂入口。
	DirAccess.make_dir_recursive_absolute(dir)
	LearningRecord.reset_session()
	if course_panel != null:
		(course_panel.get("revealed") as Dictionary).clear()
		(course_panel.get("answered") as Dictionary).clear()
		(course_panel.get("visited") as Dictionary).clear()
	await get_tree().process_frame
	started = true
	var report := {"stages": [], "shots": []}
	for n in course_nodes:
		var node: Dictionary = n
		var sid := str(node.get("id", ""))
		if sid == "":
			continue
		var target := str((node.get("space_task", {}) as Dictionary).get("target_place", node.get("location_id", "")))
		var is_meeting := str(node.get("mode", "")) == "meeting"
		course_panel.call("set_current", sid)
		_viewer.call("fold_back", true)
		_apply_course_state(sid, "paper_2d")
		await get_tree().process_frame
		stage_task.call("open", sid)
		stage_task.call("_set_expanded", true)
		await get_tree().process_frame
		await get_tree().process_frame
		await _flow_shot(dir.path_join("%02d_%s_task.png" % [int(node.get("order", 0)), sid]))
		report["shots"].append("%02d_%s_task.png" % [int(node.get("order", 0)), sid])
		if not is_meeting:
			# 按真实教学顺序：先点任务卡里的「展开桌 B」，再重开任务卡提交。
			# 这样 flowtour 的 submitted 截图不会出现“已提交但 unfold 尚未发生”
			# 的非真实状态，也顺带覆盖按钮路径。
			_on_stage_task_map(sid, "terrain_3d")
			var ug0 := 0
			while not bool(_viewer.call("is_interactive")) and ug0 < 240:
				await get_tree().process_frame
				ug0 += 1
			stage_task.call("open", sid)
			stage_task.call("_set_expanded", true)
			await get_tree().process_frame
			await get_tree().process_frame
			stage_task.call("note_terrain_focus", target)
			stage_task.call("note_focus_seconds", target, 12.0)
			var checks: Array = stage_task.get("_checks")
			for c in checks:
				var d: Dictionary = c
				(d.get("check") as CheckBox).button_pressed = true
			var reason := _flow_reason(sid, target)
			(stage_task.get("_reason") as TextEdit).text = reason
			await get_tree().process_frame
			stage_task.call("_on_submit")
			await get_tree().process_frame
			await _flow_shot(dir.path_join("%02d_%s_submitted.png" % [int(node.get("order", 0)), sid]))
			report["shots"].append("%02d_%s_submitted.png" % [int(node.get("order", 0)), sid])
			stage_task.call("_on_reveal")
			await get_tree().process_frame
			await _flow_shot(dir.path_join("%02d_%s_revealed.png" % [int(node.get("order", 0)), sid]))
			report["shots"].append("%02d_%s_revealed.png" % [int(node.get("order", 0)), sid])
			stage_task.call("close")
		else:
			stage_task.call("close")
			_apply_state({"chapter_id": sid, "time_sort": float(node.get("sandbox_time", 10.0)),
				"focus_location": target, "map_scope": "event", "map_mode": "terrain_3d",
				"scene_mode": "meeting", "layers": DEFAULT_LAYERS, "fast": true})
			var guard := 0
			while not meeting_active and guard < 180:
				await get_tree().process_frame
				guard += 1
			await get_tree().create_timer(1.2).timeout
			if meeting != null and meeting.has_method("_toggle_desktop_notes"):
				meeting.call("_toggle_desktop_notes")
				await get_tree().process_frame
			await _flow_shot(dir.path_join("%02d_%s_meeting.png" % [int(node.get("order", 0)), sid]))
			report["shots"].append("%02d_%s_meeting.png" % [int(node.get("order", 0)), sid])
			if meeting != null:
				meeting.call("set_beat", 4, true)
				meeting.set("pending_stance", "against")
				var reason = meeting.get("ct_reason")
				if reason != null:
					reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
				var desktop_reason: LineEdit = meeting.get("desktop_reason")
				if desktop_reason != null:
					desktop_reason.text = "反对进攻：滇军鲁旅十二号可到新场，红军主力尚未集中，敌情不明。"
				meeting.call("_submit_judgment")
				await get_tree().process_frame
				await _flow_shot(dir.path_join("%02d_%s_meeting_submitted.png" % [int(node.get("order", 0)), sid]))
				report["shots"].append("%02d_%s_meeting_submitted.png" % [int(node.get("order", 0)), sid])
				var reveal_btn: Button = meeting.get("ct_reveal_btn")
				print("[FLOWTOUR] meeting before_reveal judgments=%s revealed=%s beat=%s btn=%s" % [
					str(meeting.get("judgments")), str(meeting.get("revealed")),
					str(meeting.get("current_beat")), str(reveal_btn != null and reveal_btn.visible)])
				if reveal_btn != null:
					reveal_btn.emit_signal("pressed")
				else:
					meeting.call("_reveal")
				await get_tree().process_frame
				print("[FLOWTOUR] meeting after_reveal revealed=%s stage_revealed=%s" % [
					str(meeting.get("revealed")), str(LearningRecord.stage_revealed(sid))])
				await _flow_shot(dir.path_join("%02d_%s_meeting_revealed.png" % [int(node.get("order", 0)), sid]))
				report["shots"].append("%02d_%s_meeting_revealed.png" % [int(node.get("order", 0)), sid])
			_exit_meeting()
			await get_tree().process_frame
		# 二维读图：保留任务卡已揭示状态，查看当前历史截止线下的地图。
		_viewer.call("fold_back", true)
		_apply_course_state(sid, "paper_2d")
		await get_tree().process_frame
		_viewer.call("open_map_inspect")
		await get_tree().create_timer(0.5).timeout
		await _flow_shot(dir.path_join("%02d_%s_map2d.png" % [int(node.get("order", 0)), sid]))
		report["shots"].append("%02d_%s_map2d.png" % [int(node.get("order", 0)), sid])
		_viewer.call("close_map_inspect")
		await get_tree().process_frame
		# 三维地形：每阶段都从折回状态重新展开，记录实际可见标注与路线。
		_apply_course_state(sid, "terrain_3d")
		if bool(_viewer.call("can_unfold")):
			_viewer.call("start_unfold", true)
		var ug := 0
		while not bool(_viewer.call("is_interactive")) and ug < 240:
			await get_tree().process_frame
			ug += 1
		_nudge_attention("terrain_3d")
		await get_tree().create_timer(3.4).timeout
		_nudge_attention("terrain_3d")
		await get_tree().create_timer(1.2).timeout
		await _flow_shot(dir.path_join("%02d_%s_terrain.png" % [int(node.get("order", 0)), sid]))
		report["shots"].append("%02d_%s_terrain.png" % [int(node.get("order", 0)), sid])
		var state := {
			"id": sid, "order": int(node.get("order", 0)), "title": str(node.get("title", "")),
			"date_label": str(node.get("date_label", "")), "target": target,
			"time_sort": float(current_state.get("time_sort", 0.0)),
			"historical_cutoff": str(current_state.get("historical_cutoff", "")),
			"map_mode": str(current_state.get("map_mode", "")),
			"layers": current_state.get("layers", []),
			"stage_revealed": LearningRecord.stage_revealed(sid),
			"answer": LearningRecord.stage_answer(sid),
			"markers": (_viewer.get("markers") as Dictionary).keys(),
			"labels": (_viewer.get("labels") as Dictionary).keys(),
		}
		report["stages"].append(state)
		print("[FLOWTOUR] ", JSON.stringify(state))
	var path := LearningRecord.export_learning_result()
	report["export_path"] = path
	var f := FileAccess.open(dir.path_join("flow_report.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("[FLOWTOUR] export=", path)
	print("FLOWTOUR_DONE stages=%d shots=%d" % [report["stages"].size(), report["shots"].size()])
	get_tree().quit(0)


func _flow_reason(sid: String, target: String) -> String:
	match sid:
		"N1_zunyi":
			return "S01 指出遵义会议集中解决军事和组织问题，领导和原则改变，后面的行军更机动。"
		"N2_tucheng":
			return "S09 记载土城战斗后改变北渡长江计划，从战场实际出发转向扎西。"
		"N3_zhaxi":
			return "S08 记载扎西会议后回师东进，经太平渡、二郎滩二渡赤水。"
		"N5_lubanchang":
			return "GX-13 记载鲁班场进攻未克，红军随后转向茅台三渡赤水。"
		"N6_sandu":
			return "S01 记载三渡赤水发生在鲁班场未克之后，是连续的主动机动。"
		"N7_sidu":
			return "S02 部署拟21日夜渡河，S01/S03 记21—22日实际渡河，部署不等于完成。"
		_:
			return "依据本阶段史料与地形观察，目标地点是 %s。" % target


func _flow_shot(path: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[FLOWSHOT] ", path)


func _run_teachtest() -> void:
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["study_ready"] = study != null and _viewer != null and study.get("desktop") != null
	checks["geo_ready"] = GeoData.locations.size() >= 10
	_viewer.call("fold_back", true)
	await get_tree().process_frame
	checks["folded_init"] = bool(_viewer.call("can_unfold"))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room", "fast": true,
		"layers": DEFAULT_LAYERS})
	var guard := 0
	while not bool(_viewer.call("is_interactive")) and guard < 600:
		await get_tree().process_frame
		guard += 1
	checks["unfolded"] = bool(_viewer.call("is_interactive"))
	# 关键：事件视野内聚焦打鼓新场
	var p: Dictionary = _viewer.call("focus_place", "dagu_xinchang")
	checks["focus_dagu"] = not p.is_empty()
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "paper_2d", "scene_mode": "research_room", "layers": DEFAULT_LAYERS})
	checks["fold_back"] = bool(_viewer.call("can_unfold"))
	_apply_state({"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
		"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "meeting", "layers": DEFAULT_LAYERS})
	await get_tree().process_frame
	checks["meeting_enter"] = meeting_active and meeting != null and bool(meeting.get("visible")) and not study.visible
	_exit_meeting()
	await get_tree().process_frame
	checks["return_study"] = (not meeting_active) and study.visible
	checks["record"] = LearningRecord.get_event_count() > 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[TEACHTEST] ", checks)
	print("TEACHTEST_%s" % res)
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)
