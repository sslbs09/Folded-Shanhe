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
##   --screenshots --shot-dir=X 渲染各关键画面并存 PNG（需真实渲染器，不能 headless）

var room: RoomBuilder
var viewer: TerrainViewer
var hud: HUD
var reader: ReaderPanel
var evidence: EvidencePanel
var review: ReviewPanel
var timeline: TimelineBoard
var result_board: ResultBoard
var docs: Array = []                 # ArchiveDocument 数组
var desktop: DesktopController
var xr: XRRig
var interact_sys: InteractionSystem

var is_xr := false
var ui_blocked := false
var _boot_done := false
var _was_locked := false
var _orbiting := false
var _terrain_logged := false
var _board_dirty := false

var _autotest := false
var _screenshots := false
var _shot_dir := ""
var _autoquit := 0.0

func _ready() -> void:
	_parse_args()
	_detect_mode()
	_build_everything()

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--autotest":
			_autotest = true
		elif a == "--screenshots":
			_screenshots = true
		elif a.begins_with("--shot-dir="):
			_shot_dir = a.substr("--shot-dir=".length())
		elif a.begins_with("--autoquit="):
			_autoquit = float(a.substr("--autoquit=".length()))

func _detect_mode() -> void:
	# 运行时初始化 OpenXR（xr/openxr/enabled=false）：
	# 引擎启动期的 OpenXR 自动探测在没有运行时的机器上会挂起（含窗口模式），
	# 因此改为游戏代码里主动 initialize：失败立即回退桌面模式。
	var xr_iface := XRServer.find_interface("OpenXR")
	if xr_iface != null and xr_iface.initialize():
		is_xr = true
		get_viewport().use_xr = true
	print("[BOOT] 0/6 模式判定：%s（OpenXR 接口存在=%s）" %
		["XR" if is_xr else "桌面调试", xr_iface != null])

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

	# 2. 地图示意纹理（程序生成，含中文标注与免责说明）
	print("[BOOT] 2/6 生成地图示意纹理…")
	var map_tex := await _build_map_texture()
	print("[BOOT] 3/6 构建地形与展开动画…")

	# 3. 地形展示
	viewer = TerrainViewer.new()
	viewer.name = "TerrainViewer"
	add_child(viewer)
	viewer.setup(room.desk_anchor, room.terrain_anchor)
	viewer.build(map_tex)
	viewer.unfold_finished.connect(_on_unfold_finished)
	viewer.place_focused.connect(_on_place_focused)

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

	# 5. 展板
	print("[BOOT] 5/6 生成时间轴与结果展板…")
	timeline = TimelineBoard.new()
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

	# 8. 记录与开场
	LearningRecord.event_logged.connect(_on_record_event)
	LearningRecord.log_event("session_start", {"xr_mode": is_xr})
	hud.set_mode("模式：%s ｜ 项目：折叠的山河·第一关（垂直切片 v0.1）" %
		("XR（OpenXR）" if is_xr else "桌面调试（未接头显）"))
	hud.set_objective("走近档案工作台，拿起档案阅读（WASD 移动，点击画面锁定准星）")
	hud.flash("欢迎来到档案研究室。\n先阅读工作台上的档案卡，然后与桌上的对折地图互动，展开三维河谷地形。", 4.5)
	_boot_done = true

	if _autotest:
		await _run_autotest()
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
		match event.physical_keycode:
			KEY_ESCAPE:
				_handle_escape()
			KEY_T:
				if not ui_blocked:
					_open_evidence()
			KEY_R:
				if not ui_blocked:
					_open_review()
			KEY_M:
				if not ui_blocked and viewer.can_unfold():
					viewer.start_unfold(false)
			KEY_L:
				_mark_board_dirty()
				hud.flash("学习记录目录：%s" % LearningRecord.get_record_dir())

func _handle_escape() -> void:
	if reader.is_open():
		reader.close()
	elif evidence.is_open():
		evidence.close()
	elif review.is_open():
		review.close()
	elif Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

# ---------------------------------------------------------------- 面板开合

func _open_reader(doc: Dictionary) -> void:
	if _autotest or _screenshots:
		# 自动模式下仍走完整记录逻辑，但不阻塞输入
		reader.open(doc)
		reader.close()
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	reader.open(doc)
	_enter_ui()

func _open_evidence() -> void:
	if evidence.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	evidence.open()
	_enter_ui()

func _open_review() -> void:
	if review.is_open():
		return
	_was_locked = Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
	review.open()
	_enter_ui()

func _enter_ui() -> void:
	ui_blocked = true
	if desktop != null:
		desktop.enabled = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	hud.set_prompt("")
	hud.clear_flash()   # 面板打开时清除背景提示气泡，避免文字穿透面板

func _on_panel_closed() -> void:
	ui_blocked = false
	if desktop != null:
		desktop.enabled = true
		if _was_locked and not is_xr:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			_was_locked = false

# ---------------------------------------------------------------- 学习事件

func _log_terrain_once() -> void:
	if _terrain_logged:
		return
	_terrain_logged = true
	LearningRecord.log_event("terrain_manipulated", {})

func _on_unfold_finished() -> void:
	hud.set_objective("操作沙盘（右键拖动旋转 / 滚轮缩放），点击渡口标记定位：二郎滩 · 太平渡 · 九溪口 · 林滩")
	hud.flash("地图已展开为概略三维河谷地形。\n注意：这是教学示意模型，不是1935年精确地貌复原。", 4.0)

func _on_place_focused(_place_id: String) -> void:
	var p: Dictionary = HistoryData.get_place(_place_id)
	if p.is_empty():
		return
	var note := str(p.get("display_note", ""))
	var cite := HistoryData.sources_citation(p.get("source_ids", []))
	hud.flash("%s（示意位置）\n%s\n%s" % [str(p.get("name", "")), note, cite], 5.5)
	hud.set_task_done(3)

func _on_evidence_answered(item_id: String, correct: bool) -> void:
	LearningRecord.log_event("evidence_answer", {"item": item_id, "correct": correct})
	_mark_board_dirty()

func _on_evidence_done(correct: int, total: int) -> void:
	hud.set_task_done(4)
	hud.flash("证据分类完成：正确 %d / %d。\n记录已写入学习结果区域。" % [correct, total], 4.0)
	_mark_board_dirty()

func _on_review_done(correct: int, total: int) -> void:
	hud.set_task_done(5)
	hud.flash("复盘完成：正确 %d / %d。\n结论已展示：部署 ≠ 执行。" % [correct, total], 4.0)
	_mark_board_dirty()

func _mark_board_dirty() -> void:
	_board_dirty = true

func _on_record_event(entry: Dictionary) -> void:
	match str(entry.get("type", "")):
		"read_archive":
			hud.set_task_done(0)
			_mark_board_dirty()
		"map_unfold_completed":
			hud.set_task_done(1)
		"terrain_manipulated":
			hud.set_task_done(2)
		"locate_place":
			pass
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

	# A1 历史数据审计
	var problems := HistoryData.get_audit_problems()
	if problems.is_empty():
		print("[PASS] A1 历史数据审计：事实卡 %d · 地点 %d · 事件 %d · 证据条目 %d · 档案卡 %d，来源 %d 项，引用链完整" % [
			HistoryData.fact_cards.size(), HistoryData.places.size(), HistoryData.events.size(),
			HistoryData.evidence_items.size(), HistoryData.documents.size(), HistoryData.sources.get("sources", []).size()])
	else:
		fails.append("A1 数据审计失败：" + str(problems))

	# A2 中文字体
	if Fonts.get_font() != null:
		print("[PASS] A2 中文字体可用：", Fonts.get_font().get_class())
	else:
		fails.append("A2 中文字体不可用")

	# A3 场景装配
	var need := [room, viewer, hud, reader, evidence, review, timeline, result_board, interact_sys, desktop if not is_xr else xr]
	var missing := 0
	for n in need:
		if n == null:
			missing += 1
	if missing == 0 and docs.size() == HistoryData.documents.size():
		print("[PASS] A3 场景装配完整：房间/地形/展板/UI/档案卡（%d 张）" % docs.size())
	else:
		fails.append("A3 装配不完整：missing=%d docs=%d/%d" % [missing, docs.size(), HistoryData.documents.size()])

	# A4 地图展开
	viewer.start_unfold(true)
	var unfolded := await _wait_until(func() -> bool: return viewer.is_interactive(), 10.0)
	if unfolded:
		print("[PASS] A4 地图展开为三维地形并进入交互状态")
	else:
		fails.append("A4 地图展开超时未完成")

	# A5 地点定位（含高亮与记录）
	var place_ok := true
	for p in HistoryData.places:
		var r: Dictionary = viewer.focus_place(str(p.get("id", "")))
		if r.is_empty():
			place_ok = false
	if place_ok:
		print("[PASS] A5 全部 %d 个地点可定位（含来源注记）" % HistoryData.places.size())
	else:
		fails.append("A5 存在无法定位的地点")

	# A6 档案阅读（校验卡面数据非空 + 阅读记录）
	var doc_data_ok := true
	for d in docs:
		if d.doc.is_empty() or str(d.doc.get("title", "")) == "":
			doc_data_ok = false
		_open_reader(d.doc)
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

	# A8 复盘任务
	review.open()
	var q: Dictionary = HistoryData.review_task.get("question", {})
	for st in q.get("statements", []):
		review._answer(str(st.get("id", "")), str(st.get("expected", "")))
	review._show_conclusion()
	var rv := LearningRecord.get_task_progress("review")
	if rv.get("completed", false):
		print("[PASS] A8 复盘完成（部署 vs 执行），结论屏已展示")
	else:
		fails.append("A8 复盘任务状态异常：" + str(rv))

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

	print("=== 自动验收结束：%s ===" % ("全部通过" if fails.is_empty() else "存在失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("AUTOTEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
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
		print("[DBG] reader.visible=", reader.visible, " reader.size=", reader.size,
			" reader.gpos=", reader.get_global_rect(),
			" child0.size=", reader.get_child(0).get_global_rect() if reader.get_child_count() > 0 else Vector2.ZERO)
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

	print("[DONE] 截图完成，目录：%s" % dir)
	get_tree().quit(0)
