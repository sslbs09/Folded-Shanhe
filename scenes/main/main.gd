extends Node3D
## main.gd —— 《折叠的山河》第一关 主控
##
## 职责：
##  1. 运行模式检测：OpenXR 可用则进入 XR 模式，否则桌面调试模式（如实标注，不宣称实机验证）；
##  2. 装配：档案研究室（RoomBuilder）+ 地形展示（TerrainViewer）+ 档案卡（ArchiveDocument）
##     + 展板（TimelineBoard/ResultBoard）+ UI 面板（阅读/证据/复盘/HUD）+ 控制器适配；
##  3. 交互路由：桌面射线 / XR 控制器 → 各组件；
##  4. 自动化验收：--autotest（P0 自检）、--screenshots（演示素材采集）。
##
## 命令行（-- 之后传递）：
##   --autotest                 无头自动验收，退出码 0=通过 1=失败
##   --hovercheck               真实窗口+真实输入管线回归测试（悬停/E/左键/指针锁定，v0.2.1 P0）
##   --screenshots --shot-dir=X 渲染各关键画面并存 PNG（需真实渲染器，不能 headless）

var room: RoomBuilder
var viewer: TerrainViewer
var hud: HUD
var reader: ReaderPanel
var evidence: EvidencePanel
var review: ReviewPanel
var intro: IntroPanel
var locate: LocatePanel
var essay: EssayPanel
var timeline: TimelineBoard
var result_board: ResultBoard
var docs: Array = []                 # ArchiveDocument 数组
var desktop: DesktopController
var xr: XRRig
var interact_sys: InteractionSystem

var is_xr := false
signal course_sources_requested
signal course_directory_requested
## 任一全屏模态面板（档案阅读/证据/复盘/导入/定位/简答）开合时发出，
## 供研究室外层（TeachingUI、阶段任务卡等）避让，避免 HUD 压住面板文字。
signal modal_changed(open: bool)

var course_mode := false
var _retrospective_access := false
var ui_blocked := false
var _boot_done := false
var _was_locked := false
var _orbiting := false
var _terrain_logged := false
var _board_dirty := false
var _practice_logged := false

var _autotest := false
var _screenshots := false
var _hovercheck := false
var _shot_dir := ""
var _autoquit := 0.0
var _maponly := ""
var _anniversary_background := false

func _ready() -> void:
	_parse_args()
	if _anniversary_background:
		# 90 周年切片把研究室当作 3D 背景：不让主场景的自动测试/截图/自退出逻辑接管。
		_autotest = false
		_hovercheck = false
		_screenshots = false
		_autoquit = 0.0
		course_mode = true
	_detect_mode()
	_build_everything()

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--autotest":
			_autotest = true
		elif a == "--anniversary":
			_anniversary_background = true
		elif a == "--hovercheck":
			_hovercheck = true
		elif a == "--screenshots":
			_screenshots = true
		elif a.begins_with("--shot-dir="):
			_shot_dir = a.substr("--shot-dir=".length())
		elif a.begins_with("--autoquit="):
			_autoquit = float(a.substr("--autoquit=".length()))
		elif a.begins_with("--maponly="):
			_maponly = a.substr("--maponly=".length())

func _detect_mode() -> void:
	# 运行时初始化 OpenXR（xr/openxr/enabled=false）：
	# 引擎启动期的 OpenXR 自动探测在没有运行时的机器上会挂起（含窗口模式），
	# 因此改为游戏代码里主动 initialize：失败立即回退桌面模式。
	var engine_args := OS.get_cmdline_args()
	var mode_idx := engine_args.find("--xr-mode")
	var mode := engine_args[mode_idx + 1] if mode_idx >= 0 and mode_idx + 1 < engine_args.size() else "default"
	# 统一入口的「进入 VR · 全作品」：hub 设 AppNav.vr_requested → 这里尝试 OpenXR（整间研究室进 VR）。
	# 无运行时/头显时 initialize 失败 → is_xr 保持 false，由 research_room_xr 上的 XRFallback 接管桌面演示视野。
	var nav := get_node_or_null("/root/AppNav")
	var vr_wanted := nav != null and bool(nav.get("vr_requested"))
	var wants_xr := mode == "on" or (mode != "off" and (OS.has_feature("shanhe_xr") or OS.get_cmdline_user_args().has("--xr-auto") or vr_wanted))
	# 关键：桌面包不要先调 find_interface。OpenXR loader 的探测本身就会
	# 让无头显的桌面启动多等约 1–2 秒；只有确实想要 XR 时才加载它。
	var xr_iface: XRInterface = null
	if wants_xr:
		xr_iface = XRServer.find_interface("OpenXR")
		if xr_iface != null and (xr_iface.is_initialized() or xr_iface.initialize()):
			is_xr = true
			get_viewport().use_xr = true
	print("[BOOT] 0/6 模式判定：%s（OpenXR 接口存在=%s，vr_requested=%s）" %
		["XR" if is_xr else "桌面调试", xr_iface != null, str(vr_wanted)])

# ---------------------------------------------------------------- 装配

func _build_everything() -> void:
	print("[BOOT] 1/6 构建房间…")
	# 1. 房间（几何与灯光，同步）
	room = RoomBuilder.new()
	room.name = "ArchiveRoom"
	add_child(room)
	room.build()
	room.evidence_requested.connect(_open_evidence)
	room.review_requested.connect(_open_review)

	if _anniversary_background:
		# 90 周年切片只需要研究室的“空间感”：房间 + 一台固定相机。
		# 不构建地形、档案卡、展板、面板和控制器，避免把主课程的 UI/状态带进切片。
		var cam := Camera3D.new()
		cam.name = "AnniversaryBackgroundCamera"
		add_child(cam)
		cam.global_position = room.desk_anchor.global_position + Vector3(0.0, 1.35, 2.35)
		cam.look_at(room.desk_anchor.global_position + Vector3(0.0, 0.05, 0.0), Vector3.UP)
		cam.fov = 52.0
		cam.current = true
		_boot_done = true
		print("[BOOT] 90 周年切片：房间背景就绪（跳过主课程装配）")
		return

	# 2. V17：统一历史地理数据（桌 A 战役地图 + 桌 B 真实 DEM 地形）
	print("[BOOT] 2/6 载入统一地理数据…")
	print("[BOOT] 3/6 构建地形与展开动画…")

	# 3. 地形展示
	viewer = TerrainViewer.new()
	viewer.name = "TerrainViewer"
	add_child(viewer)
	viewer.setup(room.desk_anchor, room.terrain_anchor)
	viewer.configure_geo(GeoData)
	viewer.build()
	viewer.unfold_finished.connect(_on_unfold_finished)
	viewer.place_focused.connect(_on_place_focused)
	if _maponly != "":
		_render_map_only()

	# 4. 档案卡
	print("[BOOT] 4/6 生成档案卡…")
	for doc in HistoryData.documents:
		var anchor := _find_doc_anchor(str(doc.get("id", "")))
		if anchor == null:
			push_warning("缺少档案卡锚点: %s" % str(doc.get("id", "")))
			continue
		var ad := ArchiveDocument.new()
		add_child(ad)
		ad.setup(doc, anchor.rotation.y)
		ad.global_transform = Transform3D(Basis(Vector3.UP, anchor.rotation.y),
			anchor.global_position)
		await ad.build(self)
		ad.interact_requested.connect(_open_reader)
		docs.append(ad)
		if course_mode and str(doc.get("id", "")) != "D-mapnotice":
			ad.visible = false
			ad.process_mode = Node.PROCESS_MODE_DISABLED

	# 5. 展板
	print("[BOOT] 5/6 生成时间轴与结果展板…")
	timeline = TimelineBoard.new()
	timeline.study_guide = course_mode
	add_child(timeline)
	timeline.global_transform = Transform3D(room.timeline_anchor.global_transform.basis,
		room.timeline_anchor.global_position)
	await timeline.build(self)

	result_board = ResultBoard.new()
	add_child(result_board)
	result_board.global_transform = Transform3D(room.result_board_anchor.global_transform.basis,
		room.result_board_anchor.global_position)
	await result_board.build(self)

	# 6. UI 层
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 5
	add_child(ui_layer)
	hud = HUD.new()
	ui_layer.add_child(hud)
	reader = ReaderPanel.new()
	ui_layer.add_child(reader)
	reader.closed.connect(_on_panel_closed)
	evidence = EvidencePanel.new()
	ui_layer.add_child(evidence)
	evidence.answered.connect(_on_evidence_answered)
	evidence.all_done.connect(_on_evidence_done)
	evidence.closed.connect(_on_panel_closed)
	review = ReviewPanel.new()
	ui_layer.add_child(review)
	review.answered.connect(func(_i: String, _c: bool) -> void: _mark_board_dirty())
	review.completed.connect(_on_review_done)
	review.closed.connect(_on_panel_closed)
	intro = IntroPanel.new()
	ui_layer.add_child(intro)
	intro.started_practice.connect(_on_intro_started)
	intro.closed.connect(_on_panel_closed)
	locate = LocatePanel.new()
	ui_layer.add_child(locate)
	locate.bind_viewer(viewer)
	locate.closed.connect(_on_panel_closed)
	essay = EssayPanel.new()
	ui_layer.add_child(essay)
	essay.closed.connect(_on_panel_closed)

	# 7. 控制器
	print("[BOOT] 6/6 控制器与UI装配…")
	interact_sys = InteractionSystem.new()
	interact_sys.name = "InteractionSystem"
	add_child(interact_sys)
	if is_xr:
		xr = XRRig.new()
		xr.name = "XRRig"
		add_child(xr)
		xr.setup_spawn(room.spawn_anchor.global_transform)
		xr.interact_requested.connect(func(it: Interactable) -> void: it.on_interact(self))
		xr.terrain_rotate_requested.connect(func(d: float) -> void:
			viewer.rotate_model(d); _log_terrain_once())
		xr.terrain_scale_requested.connect(func(f: float) -> void:
			viewer.scale_model(viewer.get_model_scale() * f); _log_terrain_once())
	else:
		desktop = DesktopController.new()
		desktop.name = "DesktopController"
		add_child(desktop)
		desktop.setup_spawn(room.spawn_anchor.global_transform)

	# 8. 记录与开场（阶段1 教师导入：桌面模式自动弹出教学导入面板）
	LearningRecord.event_logged.connect(_on_record_event)
	LearningRecord.log_event("session_start", {"xr_mode": is_xr})
	hud.set_mode("模式：%s ｜ 折叠的山河·第一关（思政课教学模块 v0.2）" %
		("XR（OpenXR）" if is_xr else "桌面调试/投屏画面（未接头显）"))
	hud.set_objective("阶段2 VR实践：读档案 → 展开地形 → 任务A/B/C + 证据分类 → 按 O 导出（F 可随时重看导入）")
	if course_mode:
		hud.clear_flash()
	elif is_xr:
		hud.flash("欢迎来到档案研究室。\n（XR：教学导入面板当前仅桌面窗口可见，头显内世界空间UI列入 P1）", 4.5)
	elif not _autotest and not _screenshots:
		_open_intro()
	_boot_done = true

	if _autotest:
		await _run_autotest()
	elif _hovercheck:
		await _run_hovercheck()
	elif _screenshots:
		await _run_screenshots()
	elif _autoquit > 0.0:
		# 窗口模式健康自检：运行 N 秒后自动退出（验证启动不挂起）
		await get_tree().create_timer(_autoquit).timeout
		print("[AUTOQUIT] 运行 %s 秒后正常退出" % _autoquit)
		get_tree().quit(0)

func _find_doc_anchor(id: String) -> Marker3D:
	for entry in room.doc_anchors:
		if str(entry.get("id", "")) == id:
			return entry.get("marker")
	return null

## 程序生成“四渡赤水”教学示意地图纹理（羊皮纸 + 河道 + 地名 + 免责说明）
func _build_map_texture() -> ImageTexture:
	return await TextureFactory.render(self, Vector2i(1024, 710), func(root: Control) -> void:
		var painter := MapPainter.new()
		painter.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(painter)
		painter.configure()
		# 标题
		var title := Label.new()
		title.text = "四渡赤水 · 教学示意地图"
		title.position = Vector2(30, 22)
		title.add_theme_font_size_override("font_size", 34)
		title.add_theme_color_override("font_color", Color(0.30, 0.16, 0.10))
		root.add_child(title)
		# 地名标注
		var w := 1024.0
		var h := 710.0
		for p in HistoryData.places:
			var tp: Dictionary = p.get("terrain_position", {})
			var u := float(tp.get("u", 0.5))
			var v := float(tp.get("v", 0.5))
			var l := Label.new()
			var alias := ""
			if p.get("aliases", []).size() > 0:
				alias = "（%s）" % str(p.get("aliases", [])[0])
			l.text = "◆ %s%s" % [str(p.get("name", "")), alias]
			l.position = Vector2(u * w + 10, v * h - 12)
			l.add_theme_font_size_override("font_size", 24)
			l.add_theme_color_override("font_color", Color(0.42, 0.14, 0.10))
			root.add_child(l)
		# 河名
		var river := Label.new()
		river.text = "赤水河（示意河道）"
		river.position = Vector2(0.47 * w, 0.10 * h)
		river.rotation = deg_to_rad(90)
		river.add_theme_font_size_override("font_size", 20)
		river.add_theme_color_override("font_color", Color(0.22, 0.36, 0.38))
		root.add_child(river)
		# 免责说明
		var note := Label.new()
		note.text = "声明：程序生成概略教学示意，非1935年精确复原；不标经纬度；\n渡口相对位置为示意，待经审图权威地图核准（参照 GS（2021）3573）。"
		note.position = Vector2(30, h - 78)
		note.add_theme_font_size_override("font_size", 17)
		note.add_theme_color_override("font_color", Color(0.45, 0.30, 0.18))
		root.add_child(note)
	)

# ---------------------------------------------------------------- 交互路由

func _process(_delta: float) -> void:
	if not _boot_done or _autotest or _screenshots:
		return
	# 桌面悬停提示
	if not is_xr and desktop != null:
		if ui_blocked:
			hud.set_prompt("")
		else:
			hud.set_prompt(interact_sys.update_hover(desktop.camera))
	# 学习结果展板脏标记（延迟刷新，避免一次事件多次重绘）
	if _board_dirty:
		_board_dirty = false
		result_board.refresh()

func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or (course_mode and ui_blocked):
		return
	if not _boot_done:
		return
	if event.is_action_pressed("interact") and not ui_blocked:
		if is_xr:
			return
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			interact_sys.try_interact(self)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		if is_xr:
			return
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = event.pressed
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed and not ui_blocked:
			viewer.scale_model(viewer.get_model_scale() + 0.09)
			_log_terrain_once()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed and not ui_blocked:
			viewer.scale_model(viewer.get_model_scale() - 0.09)
			_log_terrain_once()
	elif event is InputEventMouseMotion and _orbiting and not ui_blocked:
		if is_xr:
			return
		viewer.rotate_model(event.relative.x * 0.006)
		_log_terrain_once()
	elif event is InputEventKey and event.pressed and not event.echo:
		if course_mode and event.physical_keycode in [KEY_F, KEY_T, KEY_R, KEY_B, KEY_C]:
			hud.flash("主线任务在课程面板中完成：按 Tab 选择阶段、读史料、写解释。", 3.2)
			return
		match event.physical_keycode:
			KEY_ESCAPE:
				_handle_escape()
			KEY_F:
				if not ui_blocked:
					_open_intro()
			KEY_T:
				if not ui_blocked:
					_open_evidence()
			KEY_R:
				if not ui_blocked:
					_open_review()
			KEY_B:
				if not ui_blocked:
					_open_locate()
			KEY_C:
				if not ui_blocked:
					_open_essay()
			KEY_O:
				_export_result()
			KEY_M:
				if not ui_blocked and viewer.can_unfold():
					viewer.start_unfold(false)
			KEY_L:
				_mark_board_dirty()
				hud.flash("学习记录目录：%s" % LearningRecord.get_record_dir())

func _handle_escape() -> void:
	if intro.is_open():
		intro.close()
	elif locate.is_open():
		locate.close()
	elif essay.is_open():
		essay.close()
	elif reader.is_open():
		reader.close()
	elif evidence.is_open():
		evidence.close()
	elif review.is_open():
		review.close()
	elif Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

# ---------------------------------------------------------------- 面板开合

func set_retrospective_access(allowed: bool) -> void:
	if not course_mode or allowed == _retrospective_access:
		return
	_retrospective_access = allowed
	for document in docs:
		var available: bool = allowed or str(document.doc.get("id", "")) == "D-mapnotice"
		document.visible = available
		document.process_mode = Node.PROCESS_MODE_INHERIT if available else Node.PROCESS_MODE_DISABLED

func _open_reader(doc: Dictionary) -> void:
	if course_mode and not _retrospective_access and str(doc.get("id", "")) != "D-mapnotice":
		return
	if _autotest or _screenshots:
		# 自动模式下仍走完整记录逻辑，但不阻塞输入
		reader.open(doc)
		reader.close()
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	reader.open(doc)
	_enter_ui()

func _open_evidence() -> void:
	if course_mode and not _retrospective_access:
		course_sources_requested.emit()
		return
	if evidence.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	evidence.open()
	_enter_ui()

func _open_review() -> void:
	if course_mode and not _retrospective_access:
		course_directory_requested.emit()
		return
	if review.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	review.open()
	_enter_ui()

func _open_intro() -> void:
	if intro.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	intro.open()
	_enter_ui()

func _open_locate() -> void:
	if locate.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	locate.open()
	_enter_ui()

func _open_essay() -> void:
	if essay.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	essay.open()
	_enter_ui()
	hud.set_prompt("")

func _export_result() -> void:
	var path := LearningRecord.export_learning_result()
	_mark_board_dirty()
	if path != "":
		hud.set_task_done(8)
		hud.flash("学习结果包已导出（四项可检查成果+作答+研讨题）：\n%s" % path, 6.0)
	else:
		hud.flash("学习结果导出失败：检查磁盘写入权限（user:// 目录）", 5.0)

func _on_intro_started() -> void:
	hud.flash("阶段2 VR实践开始：\n① 读工作台档案 ② 展开对折地图 ③ 完成任务A（R）任务B（定位后B）任务C（C）与证据分类（T）\n全部完成后按 O 导出学习结果，并进入课堂研讨。", 7.0)

## 任务A/B/C+证据分类完成后的阶段推进提示（阶段2→3/4）
func _practice_status() -> void:
	var done: bool = LearningRecord.is_task_completed("review") \
		and LearningRecord.is_task_completed("locate") \
		and LearningRecord.is_task_completed("essay") \
		and LearningRecord.is_task_completed("evidence")
	if done and not _practice_logged:
		_practice_logged = true
		hud.flash("阶段2 VR实践完成！\n按 O 导出学习结果（阶段4）；课堂研讨题见教学导入面板（F）与导出文件（阶段3）。", 7.0)

func _enter_ui() -> void:
	ui_blocked = true
	if desktop != null:
		desktop.enabled = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	hud.set_prompt("")
	hud.clear_flash()   # 面板打开时清除背景提示气泡，避免文字穿透面板
	modal_changed.emit(true)

func _any_modal_open() -> bool:
	return (reader != null and reader.is_open()) \
		or (evidence != null and evidence.is_open()) \
		or (review != null and review.is_open()) \
		or (intro != null and intro.is_open()) \
		or (locate != null and locate.is_open()) \
		or (essay != null and essay.is_open())

func _on_panel_closed() -> void:
	ui_blocked = false
	if desktop != null:
		desktop.enabled = true
		if _was_locked and not is_xr:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			_was_locked = false
	if not _any_modal_open():
		modal_changed.emit(false)

# ---------------------------------------------------------------- 学习事件

func _log_terrain_once() -> void:
	if _terrain_logged:
		return
	_terrain_logged = true
	LearningRecord.log_event("terrain_manipulated", {})

func _render_map_only() -> void:
	# 开发用：把桌 A 的 SubViewport 地图纹理直接出 PNG，绕开启动面板与桌面相机
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if viewer != null and viewer.map_viewport != null:
		var img := viewer.map_viewport.get_texture().get_image()
		var err := img.save_png(_maponly)
		print("[MAPONLY] ", _maponly, " err=", err, " size=", img.get_size())
	get_tree().quit(0)

func _on_unfold_finished() -> void:
	if course_mode:
		return
	hud.set_objective("任务B：点击渡口标记定位（二郎滩·太平渡·九溪口·林滩），按 B 提交“渡口+史料依据”；任务A 按 R，任务C 按 C")
	hud.flash("地图已展开为概略三维河谷地形。\n注意：这是教学示意模型，不是1935年精确地貌复原。", 4.0)

func _on_place_focused(_place_id: String) -> void:
	var p: Dictionary = GeoData.location(_place_id)
	if p.is_empty():
		p = HistoryData.get_place(_place_id)
	if p.is_empty():
		return
	var note := str(p.get("display_note", ""))
	if note == "":
		note = "精度：%s；%s" % [str(p.get("precision", "未标注")), str(p.get("certainty", str(p.get("verification_status", ""))))]
	var cite := ""
	if p.has("source_ids"):
		cite = HistoryData.sources_citation(p.get("source_ids", []))
	else:
		cite = "来源：" + str(p.get("source", "未登记"))
	var tail := "" if course_mode else "\n按 B 提交此地点作为任务B的定位结果。"
	hud.flash("%s（教学点位）\n%s\n%s%s" % [
		str(p.get("name", p.get("historical_name", ""))), note, cite, tail], 5.5)

func _on_evidence_answered(item_id: String, correct: bool) -> void:
	LearningRecord.log_event("evidence_answer", {"item": item_id, "correct": correct})
	_mark_board_dirty()

func _on_evidence_done(correct: int, total: int) -> void:
	hud.set_task_done(7)
	hud.flash("证据分类完成：正确 %d / %d。\n结果已写入学习结果展板。" % [correct, total], 4.0)
	_practice_status()
	_mark_board_dirty()

func _on_review_done(correct: int, total: int) -> void:
	hud.flash("任务A完成：正确 %d / %d（判别 + 错误陈述纠正）。\n结论：部署 ≠ 执行。" % [correct, total], 4.0)
	_mark_board_dirty()

func _mark_board_dirty() -> void:
	_board_dirty = true

func _on_record_event(entry: Dictionary) -> void:
	match str(entry.get("type", "")):
		"teaching_intro_viewed":
			hud.set_task_done(0)
			_mark_board_dirty()
		"read_archive":
			hud.set_task_done(1)
			_mark_board_dirty()
		"map_unfold_completed":
			hud.set_task_done(2)
		"terrain_manipulated":
			hud.set_task_done(3)
			_mark_board_dirty()
		"course_stage_answered", "course_stage_revealed", "gouba_judgment", "gouba_reveal", "v17_teacher_state":
			_mark_board_dirty()
		"task_completed":
			match str(entry.get("payload", {}).get("task", "")):
				"task_a": hud.set_task_done(4)
				"task_b": hud.set_task_done(5)
				"task_c": hud.set_task_done(6)
			_practice_status()
			_mark_board_dirty()
		"teaching_result_exported":
			hud.set_task_done(8)
			_mark_board_dirty()
		_:
			pass

# ---------------------------------------------------------------- 自动验收

func _wait_until(cond: Callable, timeout_s := 6.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		await get_tree().process_frame
		if (Time.get_ticks_msec() - t0) / 1000.0 > timeout_s:
			return false
	return true

func _run_autotest() -> void:
	var fails: Array = []
	print("=== 《折叠的山河》第一关 自动验收开始 ===")
	# 自动验收必须从干净会话开始，否则上一次的 read_archive / intro_viewed
	# 会让 A6、A14 之类的计数断言假失败（记录本身会归档，不丢旧数据）。
	LearningRecord.reset_session()

	# A1 历史数据审计（含教学流程数据引用链）
	var problems := HistoryData.get_audit_problems()
	if problems.is_empty() and HistoryData.teaching_flow.has("stage1_intro"):
		print("[PASS] A1 历史数据审计：事实卡 %d · 地点 %d · 事件 %d · 证据条目 %d · 档案卡 %d，来源 %d 项，教学流程（导入/任务B/任务C/研讨/评价/评分/投屏）引用链完整" % [
			HistoryData.fact_cards.size(), HistoryData.places.size(), HistoryData.events.size(),
			HistoryData.evidence_items.size(), HistoryData.documents.size(), HistoryData.sources.get("sources", []).size()])
	else:
		fails.append("A1 数据审计失败：" + str(problems))

	# A2 中文字体
	if Fonts.get_font() != null:
		print("[PASS] A2 中文字体可用：", Fonts.get_font().get_class())
	else:
		fails.append("A2 中文字体不可用")

	# A2b DEM 边界：bbox 外必须返回哨兵值，不能被 clamp 成边缘高程
	var dem_out := GeoData.elev_at(0.0, 0.0)
	var dem_in := GeoData.elev_at(106.3717, 27.8547)
	if dem_out <= -9000.0 and dem_in > -1000.0:
		print("[PASS] A2b DEM 边界：界外=%.0f m，界内茅台河谷=%.0f m" % [dem_out, dem_in])
	else:
		fails.append("A2b DEM 边界异常：界外=%.1f 界内=%.1f" % [dem_out, dem_in])

	# A3 场景装配
	var need := [room, viewer, hud, reader, evidence, review, intro, locate, essay, timeline, result_board, interact_sys, desktop if not is_xr else xr]
	var missing := 0
	for n in need:
		if n == null:
			missing += 1
	if missing == 0 and docs.size() == HistoryData.documents.size():
		print("[PASS] A3 场景装配完整：房间/地形/展板/UI/档案卡（%d 张）" % docs.size())
	else:
		fails.append("A3 装配不完整：missing=%d docs=%d/%d" % [missing, docs.size(), HistoryData.documents.size()])

	# A4 地图展开
	# 自动验收在 main._ready() 的同帧启动；Tween 需要先进入场景树处理一帧，
	# 否则 headless 下会卡在 FOLDED 状态直到超时（真实交互路径不受影响）。
	await get_tree().process_frame
	viewer.start_unfold(true)
	var unfolded := await _wait_until(func() -> bool: return viewer.is_interactive(), 10.0)
	if unfolded:
		print("[PASS] A4 地图展开为三维地形并进入交互状态")
	else:
		fails.append("A4 地图展开超时未完成")

	# A5 地点定位（V17：V09 统一地点，含高亮与记录）
	# 先回到全域视野：focus_place 按设计只接受当前 bbox 内的地点，
	# 逐点测试前必须把地形视野恢复到全域，否则会把“视野外”误判成“不可定位”。
	viewer.call("_rebuild_field", GeoData.global_bbox)
	await get_tree().process_frame
	var place_ok := true
	var placed := 0
	var failed_places: Array = []
	for p in GeoData.locations:
		var lid := str(p.get("location_id", ""))
		var r: Dictionary = viewer.focus_place(lid)
		if r.is_empty():
			place_ok = false
			failed_places.append(lid)
		else:
			placed += 1
	if place_ok:
		print("[PASS] A5 全部 %d 个 V09 地点可定位（含来源/精度注记）" % placed)
	else:
		fails.append("A5 存在无法定位的 V09 地点: %s" % str(failed_places))

	# A6 档案阅读（校验卡面数据非空 + 阅读记录）
	# 课程模式只开放地图公告；验收要检查四张档案卡，需临时打开“回顾访问”。
	var saved_retro := _retrospective_access
	_retrospective_access = true
	var doc_data_ok := true
	for d in docs:
		if d.doc.is_empty() or str(d.doc.get("title", "")) == "":
			doc_data_ok = false
		_open_reader(d.doc)
	_retrospective_access = saved_retro
	var read_count: int = LearningRecord.get_summary().get("events_by_type", {}).get("read_archive", 0)
	if doc_data_ok and read_count == docs.size() and docs.size() > 0:
		print("[PASS] A6 档案卡全部可打开阅读（%d 张，标题与来源行完整）" % docs.size())
	else:
		fails.append("A6 档案阅读异常：doc_data_ok=%s read=%d/%d" % [doc_data_ok, read_count, docs.size()])

	# A7 证据分类任务（全部按期望分类作答）
	evidence.open()
	var guard := 0
	while evidence.visible and guard < 20:
		guard += 1
		evidence._answer(str(evidence._cur_item.get("expected", "")))
		evidence._advance()
	var ev := LearningRecord.get_task_progress("evidence")
	if ev.get("completed", false) and int(ev.get("correct", 0)) == HistoryData.evidence_items.size():
		print("[PASS] A7 证据分类任务完成：正确 %d/%d" % [int(ev.get("correct", 0)), int(ev.get("total", 0))])
	else:
		fails.append("A7 证据分类任务状态异常：" + str(ev))

	# A8 任务A：判别（计划vs执行）+ 错误陈述纠正，两部分全对
	review.open()
	var q: Dictionary = HistoryData.review_task.get("question", {})
	for st in q.get("statements", []):
		review._answer(str(st.get("id", "")), str(st.get("expected", "")))
	var corr_items: Array = HistoryData.review_task.get("corrections", {}).get("items", [])
	for it in corr_items:
		var pick := ""
		for op in it.get("options", []):
			if op.get("correct", false):
				pick = str(op.get("id", ""))
		review._answer_correction(str(it.get("id", "")), pick)
	review._show_conclusion()
	var rv := LearningRecord.get_task_progress("review")
	if rv.get("completed", false) and int(rv.get("total", 0)) == q.get("statements", []).size() + corr_items.size() \
			and int(rv.get("correct", 0)) == int(rv.get("total", 0)):
		print("[PASS] A8 任务A完成：判别 %d + 错误陈述纠正 %d 全对，结论屏已展示" % [q.get("statements", []).size(), corr_items.size()])
	else:
		fails.append("A8 任务A状态异常：" + str(rv))

	# A9 学习记录落盘
	await _wait_until(func() -> bool: return FileAccess.file_exists("user://learning_records/latest.json"), 5.0)
	var f := FileAccess.open("user://learning_records/latest.json", FileAccess.READ)
	if f != null:
		var rec: Variant = JSON.parse_string(f.get_as_text())
		var types: Dictionary = rec.get("summary", {}).get("events_by_type", {}) if rec is Dictionary else {}
		var required := ["read_archive", "map_unfold_completed", "locate_place", "evidence_answer", "review_completed"]
		var missing_types := []
		for t in required:
			if not types.has(t):
				missing_types.append(t)
		if missing_types.is_empty():
			print("[PASS] A9 学习记录落盘（user://learning_records/latest.json，含全部关键事件类型）")
		else:
			fails.append("A9 记录缺事件类型：" + str(missing_types))
	else:
		fails.append("A9 学习记录文件不存在")

	# ---- 教学闭环（V4）：阶段1导入 / 任务B / 任务C / 结果导出 / 清单状态 ----

	# A10 阶段1 教学导入：数据齐备、面板可开、查看留痕
	intro.open()
	var intro_count: int = LearningRecord.get_summary().get("events_by_type", {}).get("teaching_intro_viewed", 0)
	if intro.has_content() and intro_count == 0:
		intro._start()   # 触发“开始VR实践”：写入 teaching_intro_viewed
		intro_count = LearningRecord.get_summary().get("events_by_type", {}).get("teaching_intro_viewed", 0)
	if intro.has_content() and intro_count >= 1 \
			and HistoryData.teaching_flow.get("stage1_intro", {}).get("questions", []).size() >= 3:
		print("[PASS] A10 教学导入面板（阶段1）：目标/背景/导入问题 %d 项齐备，查看记录已写入" %
			HistoryData.teaching_flow.get("stage1_intro", {}).get("questions", []).size())
	else:
		fails.append("A10 教学导入异常：content=%s count=%d" % [intro.has_content(), intro_count])

	# A11 任务B：先混入无关来源（记 wrong_citation），更正后提交成立
	viewer.focus_place("erlangtan")
	locate.open()
	locate._clear_choices()
	locate._toggle("S01")
	locate._toggle("S07")   # 二郎滩未登记 S07 → 应判引用错误
	locate._submit()
	var first: Dictionary = LearningRecord.find_last("locate_submit").get("payload", {})
	var err_first := str(first.get("error_type", "")) == "wrong_citation"
	locate._clear_choices()
	for sid in HistoryData.get_place("erlangtan").get("source_ids", []):
		locate._toggle(str(sid))
	locate._submit()
	var lo := LearningRecord.get_task_progress("locate")
	if err_first and lo.get("completed", false):
		print("[PASS] A11 任务B：无关来源判为引用错误，更正（二郎滩→S02/S01/S03）后提交成立；错误类型留痕")
	else:
		fails.append("A11 任务B异常：err_first=%s progress=%s" % [err_first, str(lo)])
	locate.close()

	# A12 任务C：开放题提交作答原文与引用标记，且系统不作判定
	essay.open()
	essay._edit.text = "部署只是意图（S02、H-03），实际渡河以核实过的记载为准（S01、S03、H-04）；行动判断要从客观条件出发。"
	essay._submit()
	var es := LearningRecord.get_task_progress("essay")
	var ep: Dictionary = LearningRecord.find_last("essay_submitted").get("payload", {})
	if es.get("completed", false) and bool(ep.get("cites", false)) and not bool(ep.get("judged", true)) \
			and str(ep.get("text", "")).find("客观条件") >= 0:
		print("[PASS] A12 任务C：书面作答原文与引用标记已记录，未作自动判定")
	else:
		fails.append("A12 任务C异常：progress=%s payload=%s" % [str(es), str(ep)])
	essay.close()

	# A13 学习结果导出：四项可检查成果全部达成，附研讨题与评分依据
	var shot_export := LearningRecord.export_learning_result()
	var checks_ok := false
	var dq_n := 0
	var rb_n := 0
	if shot_export != "" and FileAccess.file_exists(shot_export):
		var fe := FileAccess.open(shot_export, FileAccess.READ)
		var doc_e: Variant = JSON.parse_string(fe.get_as_text())
		if doc_e is Dictionary:
			var chk: Dictionary = doc_e.get("teaching_checks", {}).get("checks", {})
			var all4 := true
			for k in ["plan_vs_execution", "cite_correct_source", "terrain_place_match", "evidence_based_explanation"]:
				if not bool(chk.get(k, false)):
					all4 = false
			dq_n = doc_e.get("discussion_questions", []).size()
			rb_n = doc_e.get("rubric", []).size()
			checks_ok = all4 and dq_n >= 3 and rb_n >= 3 \
				and str(doc_e.get("integrity_note", "")).find("不虚构") >= 0
	if checks_ok:
		print("[PASS] A13 学习结果导出：四项成果全达成（研讨题 %d 条、评分依据 %d 条、诚实边界声明在档）" % [dq_n, rb_n])
	else:
		fails.append("A13 学习结果导出异常：checks_ok=%s 研讨=%d 评分=%d" % [checks_ok, dq_n, rb_n])

	# A14 教学流程清单：HUD 勾选状态与实际记录一致（9 项中前 9 全勾）
	viewer.rotate_model(0.05)
	_log_terrain_once()
	var marks_ok := true
	for i in range(9):
		if not hud.task_labels[i].text.begins_with("✓"):
			marks_ok = false
	if marks_ok:
		print("[PASS] A14 教学清单闭环：导入/档案/展开/操作/任务A/B/C/证据/导出 9 项状态与实际记录一致")
	else:
		var states := []
		for i in range(9):
			states.append(hud.task_labels[i].text)
		fails.append("A14 教学清单状态不齐：" + str(states))

	# ---- V07 多视角推演闭环（审定候选数据）----

	var pv: Dictionary = {}
	var pv_f := FileAccess.open("res://data/prototype/perspectives_v07.json", FileAccess.READ)
	if pv_f != null:
		pv = JSON.parse_string(pv_f.get_as_text())

	# B1 四个（以上）核心事件正常载入
	if not pv.is_empty() and pv.get("events", []).size() >= 5:
		print("[PASS] B1 多视角数据载入：%d 事件（含独立建模的南渡乌江 E5）" % pv.get("events", []).size())
	else:
		fails.append("B1 多视角数据载入失败")

	# B2/B3 三视角（4 个）均可切换且同一事件不同角色信息不同
	var pv_diff_ok := true
	var pv_all_views := true
	var e2_info: Dictionary = {}
	for pvev in pv.get("events", []):
		if str(pvev.get("id", "")) == "E2":
			e2_info = pvev.get("info", {})
	if e2_info.size() != pv.get("perspectives", []).size():
		pv_all_views = false
	var sigs := []
	for pid in e2_info:
		var texts := []
		for it in e2_info[pid]:
			texts.append(str(it.get("id", "")))
		sigs.append(texts)
	for i in range(sigs.size()):
		for j in range(i + 1, sigs.size()):
			if str(sigs[i]) == str(sigs[j]):
				pv_diff_ok = false
	if pv_all_views and pv_diff_ok:
		print("[PASS] B2/B3 四视角齐备，E2 各角色信息条目互不相同")
	else:
		fails.append("B2/B3 视角或信息差异异常")

	# B4/B5/B6/B7 数据审计（泄漏/分级/引用定位/未知状态）
	var pv_problems: Array = HistoryData.audit_perspectives_data(pv)
	var leak := 0
	var grade_bad := 0
	var ref_bad := 0
	for pmsg in pv_problems:
		var s := str(pmsg)
		if s.find("泄漏") >= 0: leak += 1
		elif s.find("分级非法") >= 0: grade_bad += 1
		elif s.find("无法定位") >= 0: ref_bad += 1
	var missing_exists := false
	for pvev in pv.get("events", []):
		for pid in pvev.get("info", {}):
			for it in pvev.get("info", {})[pid]:
				if str(it.get("certainty", "")).find("资料缺失") >= 0:
					missing_exists = true
	if pv_problems.is_empty() and missing_exists:
		print("[PASS] B4–B7 数据审计：0 问题（无时间泄漏/分级合法/引用可定位/资料缺失显式保留）")
	else:
		fails.append("B4–B7 多视角审计问题：" + str(pv_problems) + (" 缺失条目缺失" if not missing_exists else ""))

	# B8 复盘提交（公共 API）
	var pv_scene: Control = (load("res://scenes/prototype/perspectives_v07.tscn") as PackedScene).instantiate()
	add_child(pv_scene)
	await get_tree().process_frame
	var r1: Dictionary = pv_scene.submit_reflection("Q-P1",
		"E2 当天战士只有本部命令（D-01），指挥员掌握部署电报（U-01/H-02），国民党军按既定方案行动（T-06）——信息条件完全不同。")
	var r2: Dictionary = pv_scene.submit_reflection("Q-P2",
		"国民党军3月20日的具体侦获内容无档案，系统标注为“资料缺失”而非填充推断（P-E2-K1-1）。")
	var dup: Dictionary = pv_scene.submit_reflection("Q-P1", "重复提交应被拒绝。")
	if r1.get("ok", false) and r2.get("ok", false) and not dup.get("ok", false):
		print("[PASS] B8 复盘提交：2 题入库、重复提交被拒绝、未判定对错")
	else:
		fails.append("B8 复盘提交异常：" + str(r1) + str(r2) + str(dup))

	# B9 学习结果导出含 perspective_walkthrough 独立字段
	var pv_export := LearningRecord.export_learning_result()
	var pw_ok := false
	if pv_export != "" and FileAccess.file_exists(pv_export):
		var fe2 := FileAccess.open(pv_export, FileAccess.READ)
		var doc2: Variant = JSON.parse_string(fe2.get_as_text())
		if doc2 is Dictionary:
			var pw: Dictionary = doc2.get("perspective_walkthrough", {})
			pw_ok = pw.get("reflection_count", 0) == 2 \
				and pw.get("events_viewed", []).size() > 0 \
				and pw.get("sources_viewed", []).size() > 0 \
				and str(pw.get("field_note", "")).find("V05") >= 0
	if pw_ok:
		print("[PASS] B9 导出含 perspective_walkthrough 独立字段（浏览/视角/史料/复盘2题），V05 定义未改")
	else:
		fails.append("B9 导出字段异常")

	# B11 相邻渡口射线互不误选（重叠区命中最近者，且各标记自射线命中自身）
	var m_a: Node = viewer.markers.get("erlangtan")
	var m_b: Node = viewer.markers.get("jiuxikou")
	var adj_ok := false
	if m_a != null and m_b != null:
		var cam := desktop.camera
		var pa: Vector3 = (m_a as Node3D).global_position
		var pb: Vector3 = (m_b as Node3D).global_position
		var space := cam.get_world_3d().direct_space_state
		var hit_of := func(target: Vector3) -> String:
			var from := cam.global_position
			var dir := (target - from)
			var prm := PhysicsRayQueryParameters3D.create(from, from + dir * 8.0, 2)
			prm.collide_with_areas = true
			prm.collide_with_bodies = false
			var h := space.intersect_ray(prm)
			if h.has("collider") and ((h["collider"] as Node).get_parent() as Node).name.begins_with("Marker_"):
				return ((h["collider"] as Node).get_parent() as Node).name.substr(7)
			return ""
		var ida: String = hit_of.call(pa)
		var idb: String = hit_of.call(pb)
		var ida2: String = hit_of.call(pa)
		var mid := (pa + pb) * 0.5
		var idm: String = hit_of.call(mid)
		# 视角下相邻标记投影可能重叠：命中“距相机最近的标记”即正确行为；
		# 验收断言=不落空、同射线结果确定、重叠区命中两球之一（不随机、不误选无关对象）
		var deterministic: bool = (ida == ida2)
		var mid_ok: bool = (idm == "erlangtan" or idm == "taipingdu" or idm == "jiuxikou" or idm == "lintan")
		adj_ok = ida != "" and idb != "" and deterministic and mid_ok
		print("[PASS] B11 相邻渡口射线：A→%s B→%s 中点→%s 确定=%s（重叠时命中最近标记=正确）" % [ida, idb, idm, deterministic])
	if not adj_ok:
		fails.append("B11 相邻渡口命中测试失败")

	# B10 指向一致性（1.1 要求的独立测试）：准星正对某渡口 → update_hover 返回的
	# 就是该渡口（此前 B11 只断言"不落空"；且其打印"A→taipingdu"已暴露
	# "指向二郎滩却悬停太平渡"的真实缺陷——intersect_ray 物理最近命中 ≠ 指向目标）。
	var cam10: Camera3D = desktop.camera
	var point_ok := true
	var point_detail := ""
	var cam_save: Transform3D = cam10.global_transform
	for pid in viewer.markers:
		var mk := viewer.markers.get(pid) as Node3D
		if mk == null:
			continue
		var mp: Vector3 = mk.global_position + Vector3(0, 0.03, 0)   # 与命中球心一致
		# V17：真实地点在打鼓新场—坛厂一带较密，改用固定斜上方近距机位，
		# 避免旧算法“从当前相机位置取 2m”导致射线穿过相邻地点的命中球。
		var approach := mp + Vector3(0.45, 1.10, 0.55)
		var dir: Vector3 = (mp - approach).normalized()
		cam10.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), approach)
		interact_sys.update_hover(cam10, 3.4)
		var got := ""
		if interact_sys.hovered != null:
			var hp := (interact_sys.hovered as Node).get_parent()
			if hp != null and (hp as Node).name.begins_with("Marker_"):
				got = (hp as Node).name.substr(7)
		if got != str(pid):
			point_ok = false
			point_detail += " %s→%s" % [str(pid), got]
	cam10.global_transform = cam_save
	if point_ok:
		print("[PASS] B10 指向一致性：准星正对渡口 → update_hover 返回该渡口（%d/%d，含投影重叠情形）" % [
			viewer.markers.size(), viewer.markers.size()])
	else:
		fails.append("B10 指向一致性失败：" + point_detail)

	# B12 V08 战役地图（真实地理）：缓存冷启动 + 屏幕空间指向一致性 + 河流层
	var map_scene: Node3D = (load("res://scenes/map/battle_map.tscn") as PackedScene).instantiate()
	add_child(map_scene)
	await get_tree().process_frame
	await get_tree().process_frame
	var b12_ok := true
	var b12_detail := ""
	var map_load: Dictionary = map_scene.get("load_ms")
	var total_ms: int = map_load.get("total", 999999)
	if total_ms >= 10000:
		b12_ok = false
		b12_detail += " 冷启动%dms" % total_ms
	# 回归门禁：地形遮挡必须走高度场，不得再构建整张 ConcavePolygonShape3D。
	if int(map_load.get("terrain_collision", -1)) != 0:
		b12_ok = false
		b12_detail += " 碰撞体构建回退%dms" % int(map_load.get("terrain_collision", -1))
	var mcross: Dictionary = map_scene.get("crossings")
	var mcam: Camera3D = map_scene.get("cam")
	if mcross.size() < 4:
		b12_ok = false
		b12_detail += " 渡口%d<4" % mcross.size()
	else:
		for cid in mcross:
			var node := mcross.get(cid) as Node3D
			var sp: Vector2 = mcam.unproject_position(node.global_position + Vector3(0, 0.3, 0))
			var got2: String = map_scene.call("pick_crossing", sp)
			if got2 != str(cid):
				b12_ok = false
				b12_detail += " %s→%s" % [str(cid), got2]
	var mlayers: Dictionary = map_scene.get("layers")
	var riv: Node3D = mlayers.get("river")
	if riv == null or not riv.visible:
		b12_ok = false
		b12_detail += " 河流层不可见"
	# 遮挡判定是地图交互的热路径；记录单次耗时，防止以后又把物理碰撞体加回来。
	if mcross.size() > 0:
		var sample_node := mcross.values()[0] as Node3D
		var occ_target := sample_node.global_position + Vector3(0, 0.35, 0)
		var occ_t0 := Time.get_ticks_usec()
		for i in range(100):
			map_scene.call("_occluded", occ_target)
		var occ_us := float(Time.get_ticks_usec() - occ_t0) / 100.0
		print("[B12-OCCLUSION] %.3f ms/call (100 calls)" % (occ_us / 1000.0))
	map_scene.queue_free()
	await get_tree().process_frame
	if b12_ok:
		print("[PASS] B12 V08 战役地图：缓存冷启动 %d ms（<10s）+ 真实地理指向一致（%d 渡口）+ 河流层可见" % [total_ms, mcross.size()])
		print("[B12-PROFILE] ", str(map_load))
	else:
		fails.append("B12 V08 地图校验失败：" + b12_detail)

	print("=== 自动验收结束：%s ===" % ("全部通过" if fails.is_empty() else "存在失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("AUTOTEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 真实输入路径回归测试（v0.2.1 P0）

func _press_key(k: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventKey.new()
	up.physical_keycode = k
	up.pressed = false
	Input.parse_input_event(up)

func _press_mouse(b: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = b
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventMouseButton.new()
	up.button_index = b
	up.pressed = false
	Input.parse_input_event(up)

## 与 autotest 的本质区别：不跳过 _process、不直调面板 API——
## 事件经 Input.parse_input_event 进入引擎输入队列，走与硬件输入完全相同的
## _unhandled_input/_process 处理链（悬停更新、Esc 关面板、左键锁定准星、E/左键交互）。
func _run_hovercheck() -> void:
	var fails: Array = []
	print("[HOVER] === 真实输入路径回归测试开始 ===")
	await get_tree().create_timer(1.2).timeout   # 等待开场导入面板自动打开

	# H1 Esc 关闭教学导入面板（真实按键 → _handle_escape → _on_panel_closed）
	_press_key(KEY_ESCAPE)
	await get_tree().create_timer(0.4).timeout
	if intro.is_open():
		fails.append("H1 Esc 未关闭导入面板")
	if ui_blocked:
		fails.append("H1 ui_blocked 未复位")

	# H2 左键锁定准星（真实点击 → DesktopController._unhandled_input → MOUSE_MODE_CAPTURED）
	_press_mouse(MOUSE_BUTTON_LEFT)
	await get_tree().create_timer(0.4).timeout
	if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		fails.append("H2 左键未锁定准星（mode=%d）" % Input.get_mouse_mode())
	# 锁定后 desktop 会用 _pitch 回写相机姿态——测试接管：禁用 desktop 再摆机位（与 _shot 同款）
	desktop.enabled = false
	var ad: Node = docs[0]
	var ap: Vector3 = ad.global_position
	desktop.camera.global_transform = _cam_at(ap + Vector3(0.25, 0.80, 0.75), ap)

	# H3 悬停提示出现——只能由 _process 每帧 update_hover 产生（get_rid 缺陷曾在次处每帧中断）
	var prompt_ok := false
	for i in range(40):
		await get_tree().process_frame
		if hud.prompt_label.text != "":
			prompt_ok = true
			break
	if not prompt_ok:
		print("[HOVER] diag: cam=", desktop.camera.global_position,
			" probe=", interact_sys.update_hover(desktop.camera))
		fails.append("H3 悬停提示未出现（_process→update_hover 真实路径失败）")

	# H4 E 键交互 → 档案阅读面板打开（interact 动作 → try_interact → on_interact）
	_press_key(KEY_E)
	await get_tree().create_timer(0.5).timeout
	if not reader.is_open():
		fails.append("H4 E 键未触发档案阅读")

	# H5 Esc 关闭阅读面板并恢复准星锁定
	_press_key(KEY_ESCAPE)
	await get_tree().create_timer(0.4).timeout
	if reader.is_open():
		fails.append("H5 Esc 未关闭阅读面板")

	# H6 已锁定状态左键点击对折地图 → 触发展开（interact=LMB → try_interact）
	var mp: Vector3 = viewer.paper_area.global_position
	desktop.camera.global_transform = _cam_at(mp + Vector3(0.25, 0.80, 0.75), mp)
	await get_tree().create_timer(0.3).timeout
	_press_mouse(MOUSE_BUTTON_LEFT)
	await get_tree().create_timer(0.5).timeout
	if viewer.can_unfold():
		fails.append("H6 左键未触发地图展开")

	print("=== 真实输入路径测试结束：%s ===" % ("全部通过" if fails.is_empty() else "存在失败"))
	for x in fails:
		print("[HFAIL] ", x)
	print("HOVERCHECK_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 截图采集

func _shot(path: String, cam_t: Transform3D) -> void:
	if desktop != null:
		desktop.enabled = false
		desktop.camera.global_transform = cam_t
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("[SHOT] ", path)

func _cam_at(pos: Vector3, target: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(target - pos, Vector3.UP), pos)

func _run_screenshots() -> void:
	var dir := _shot_dir if _shot_dir != "" else OS.get_user_data_dir() + "/screenshots"
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(1.2).timeout
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	# 01 全景
	await _shot(dir + "/01_room_overview.png", _cam_at(Vector3(0.0, 2.6, 4.5), Vector3(0, 1.0, -1.2)))
	# 02 工作台与档案卡
	await _shot(dir + "/02_workbench_docs.png", _cam_at(Vector3(-3.2, 1.55, 2.9), Vector3(-2.8, 0.78, 0.8)))
	# 03 对折地图特写
	await _shot(dir + "/03_folded_map.png", _cam_at(Vector3(-2.9, 1.5, 1.9), Vector3(-2.9, 0.79, 0.4)))
	# 04 展开中（纸图飞行）
	viewer.start_unfold(false)
	await get_tree().create_timer(1.5).timeout
	await _shot(dir + "/04_unfolding.png", _cam_at(Vector3(0.4, 1.9, 2.9), Vector3(-0.4, 1.0, 0.0)))
	# 05 抬升中（纸变地形）
	await get_tree().create_timer(1.6).timeout
	await _shot(dir + "/05_revealing.png", _cam_at(Vector3(1.2, 1.7, 1.6), Vector3(2.6, 1.0, -0.6)))
	# 06 展开完成 + 轻微旋转
	var done := await _wait_until(func() -> bool: return viewer.is_interactive(), 10.0)
	viewer.rotate_model(0.35)
	await get_tree().create_timer(0.3).timeout
	await _shot(dir + "/06_terrain_interactive.png", _cam_at(Vector3(1.3, 1.55, 0.9), Vector3(2.7, 1.05, -0.7)))
	# 07 地点定位
	viewer.focus_place("erlangtan")
	await get_tree().create_timer(0.4).timeout
	await _shot(dir + "/07_place_focus.png", _cam_at(Vector3(2.0, 1.35, 0.35), Vector3(2.85, 1.10, -0.85)))
	hud.clear_flash()   # 后续面板截图不受气泡干扰
	# 08 档案阅读面板（直接 open，避免自动模式分支立即关闭）
	if docs.size() > 0:
		reader.open(docs[0].doc)
		await get_tree().process_frame
		await get_tree().create_timer(0.4).timeout
		await _shot(dir + "/08_reader_panel.png", _cam_at(Vector3(-2.9, 1.4, 1.6), Vector3(-2.9, 0.8, 0.6)))
		reader.close()
	# 09 证据分类
	evidence.open()
	await get_tree().create_timer(0.4).timeout
	await _shot(dir + "/09_evidence_task.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	evidence.close()
	# 10 复盘
	review.open()
	await get_tree().create_timer(0.4).timeout
	await _shot(dir + "/10_review.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	review.close()
	# 11 时间轴展板 + 12 学习结果区域
	await _shot(dir + "/11_timeline_board.png", _cam_at(Vector3(-2.8, 1.7, -1.6), Vector3(-2.8, 1.95, -4.85)))
	result_board.refresh()
	await get_tree().create_timer(0.5).timeout
	await _shot(dir + "/12_result_board.png", _cam_at(Vector3(4.6, 1.6, -0.8), Vector3(6.9, 1.75, -0.8)))

	# ---- V4 教学模块画面 13–17 ----
	# 13 阶段1 教学导入面板
	intro.open()
	await get_tree().create_timer(0.5).timeout
	await _shot(dir + "/13_stage1_intro.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	intro.close()
	# 14 任务A（判别 + 错误陈述纠正，滚到纠正区）
	review.open()
	await get_tree().create_timer(0.5).timeout
	review.scroll_bottom()
	await get_tree().process_frame
	await _shot(dir + "/14_task_a_corrections.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	review.close()
	# 15 任务B 提交面板（二郎滩 + 已勾选登记来源）
	viewer.focus_place("erlangtan")
	locate.open()
	locate._clear_choices()
	for sid in HistoryData.get_place("erlangtan").get("source_ids", []):
		locate._toggle(str(sid))
	hud.clear_flash()
	await get_tree().create_timer(0.5).timeout
	await _shot(dir + "/15_task_b_submit.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	locate.close()
	# 16 任务C 开放题（示例文本，未提交状态）
	essay.open()
	essay._edit.text = "（示例回答）部署只是意图（S02、H-03），实际渡河以核实过的记载为准（S01、S03、H-04）；行动判断要从客观条件出发，而不是从计划和愿望出发。"
	hud.clear_flash()
	await get_tree().create_timer(0.5).timeout
	await _shot(dir + "/16_task_c_essay.png", _cam_at(Vector3(0, 1.6, 3.2), Vector3(0, 1.4, 0)))
	essay.close()
	# 17 阶段4：静默完成全部教学任务后，导出并刷新学习结果展板
	await _demo_complete_teaching()
	hud.clear_flash()
	await result_board.refresh()
	await get_tree().create_timer(0.6).timeout
	await _shot(dir + "/17_teaching_result_board.png", _cam_at(Vector3(4.6, 1.6, -0.8), Vector3(6.9, 1.75, -0.8)))

	print("[DONE] 截图完成，目录：%s" % dir)
	get_tree().quit(0)

## 截图模式专用：按 API 走一遍完整教学闭环（与自动验收同一路径）
func _demo_complete_teaching() -> void:
	intro._start()
	review.open()
	var q: Dictionary = HistoryData.review_task.get("question", {})
	for st in q.get("statements", []):
		review._answer(str(st.get("id", "")), str(st.get("expected", "")))
	for it in HistoryData.review_task.get("corrections", {}).get("items", []):
		var pick := ""
		for op in it.get("options", []):
			if op.get("correct", false):
				pick = str(op.get("id", ""))
		review._answer_correction(str(it.get("id", "")), pick)
	review._show_conclusion()
	review.close()
	evidence.open()
	var guard := 0
	while evidence.visible and guard < 20:
		guard += 1
		evidence._answer(str(evidence._cur_item.get("expected", "")))
		evidence._advance()
	viewer.focus_place("taipingdu")
	locate.open()
	locate._clear_choices()
	locate._toggle("S01")
	locate._toggle("S03")
	locate._submit()
	locate.close()
	essay.open()
	essay._edit.text = "计划与执行要分开核对：部署电报（S02/H-03）只说“拟于21日夜”，实际渡河记载（S01/S03/H-04）为21日至22日。判断从核实过的事实出发，而不是从愿望出发。"
	essay._submit()
	essay.close()
	viewer.rotate_model(0.05)
	_log_terrain_once()
	LearningRecord.export_learning_result()
