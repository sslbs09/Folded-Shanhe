extends Node3D
## anniversary_slice.gd —— 长征胜利 90 周年 20–25 分钟实机教学切片
##
## 设计边界：
##  - 独立场景，不覆盖 research_room 的 7 阶段课程；
##  - 复用 main.tscn 的研究室作为 3D 背景，但关闭其 UI、桌面控制器与自动测试；
##  - 上屏文字必须带 S/H 编号；数据在 anniversary_slice.json，运行期做一次准入校验；
##  - 教师端通过 TeachingSession 的 anniversary 场景模式翻章；本地键盘同样可讲。
##
## 命令行（-- 之后）：
##   --anniversary        让 main.tscn 只做背景，不执行主场景自动测试
##   --anniv-autotest     数据/交互自检后退出，0=通过 1=失败
##   --anniv-layoutcheck  8 章布局自检后退出（窗口分辨率由 --resolution 决定）
##   --anniv-recordtest   写一条学习记录并导出，验证记录链路
##   --chapter=A05        直接打开某一章（调试/试教）

const DATA_PATH := "res://data/history/anniversary_slice.json"
const MAIN_SCENE := preload("res://scenes/main/main.tscn")
const BODY_FONT := preload("res://assets/fonts/SourceHanSansCN-Regular.otf")
const TITLE_FONT := preload("res://assets/fonts/NotoSerifSC-VF.ttf")

const C_BG := Color("#080d10")
const C_INK := Color("#ece5d8")
const C_MUTED := Color("#9e9484")
const C_GOLD := Color("#d2aa63")
const C_RED := Color("#c45b4d")
const C_GREEN := Color("#6aa886")
const C_CARD := Color("#121a1f")
const C_CARD_2 := Color("#172127")
const C_LINE := Color("#2c3b42")

var _data: Dictionary = {}
var _chapters: Array = []
var _map_nodes: Array = []
var _canonical_ids := {}
var _data_ok := false
var _index := 0
var _choice: Dictionary = {}
var _answered := false
var _option_ids: Array[String] = []
var _option_buttons: Array[Button] = []
var _autotest := false
var _layoutcheck := false
var _recordtest := false
var _logging := true
var _verbose := true
var _start_ms := 0
var _toast_timer := 0.0
var _main_bg: Node3D

# UI 引用
var _layer: CanvasLayer
var _page: VBoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _footer: HBoxContainer
var _chapter_label: Label
var _kicker_label: Label
var _title_label: Label
var _meta_label: Label
var _body_box: VBoxContainer
var _evidence_title: Label
var _evidence_text: Label
var _evidence_source: Label
var _map_panel: SliceMap
var _source_text: Label
var _choice_box: PanelContainer
var _choice_content: VBoxContainer
var _reveal_label: Label
var _progress_box: HBoxContainer
var _progress_labels: Array[Label] = []
var _progress_summary: Label
var _prev_button: Button
var _next_button: Button
var _teacher_label: Label
var _toast_label: Label
var _fatal_label: Label
var _compact := false
var _intro_layer: CanvasLayer
var _intro_root: Control
var _intro_title: Label
var _intro_button: Button
var _intro_active := false
var _introtest := false
var _skip_intro := false


class SliceMap extends Control:
	var nodes: Dictionary = {}
	var chapter: Dictionary = {}
	var _font: Font
	var _anim := 0.0

	func setup(node_array: Array, font: Font) -> void:
		_font = font
		for n in node_array:
			if n is Dictionary and n.has("id"):
				nodes[str(n.get("id", ""))] = n
		set_process(true)

	func set_chapter(ch: Dictionary) -> void:
		chapter = ch.duplicate(true)
		_anim = 0.0
		set_process(true)
		queue_redraw()

	func _process(delta: float) -> void:
		if not visible:
			return
		if _anim < 0.9:
			_anim = minf(_anim + delta, 0.9)
			queue_redraw()
		else:
			# 路线展开完成后停止逐帧重绘，避免静态地图长期占用 CPU。
			set_process(false)

	func _node_pos(id: String, inner: Rect2) -> Vector2:
		var n: Dictionary = nodes.get(id, {})
		if n.is_empty():
			return inner.get_center()
		return inner.position + Vector2(float(n.get("x", 0.5)) * inner.size.x,
			(1.0 - float(n.get("y", 0.5))) * inner.size.y)

	func _draw() -> void:
		var frame := Rect2(Vector2(6, 6), size - Vector2(12, 12))
		draw_rect(frame, Color("#0b1216"), true)
		draw_rect(frame, Color("#314147"), false, 1.0)
		var inner := frame.grow(-24)
		if inner.size.x <= 20 or inner.size.y <= 20:
			return

		# 网格：只作空间感，不是经纬网
		for i in range(1, 6):
			var gx := inner.position.x + inner.size.x * float(i) / 6.0
			var gy := inner.position.y + inner.size.y * float(i) / 6.0
			draw_line(Vector2(gx, inner.position.y), Vector2(gx, inner.position.y + inner.size.y),
				Color(0.8, 0.9, 0.9, 0.045), 1.0)
			draw_line(Vector2(inner.position.x, gy), Vector2(inner.position.x + inner.size.x, gy),
				Color(0.8, 0.9, 0.9, 0.045), 1.0)

		if _font != null:
			draw_string(_font, frame.position + Vector2(16, 23), "战役态势 · 教学示意",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#8fa3a8"))
			draw_string(_font, frame.position + Vector2(frame.size.x - 112, 23), "非逐日 GPS",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#6d8087"))

		var m: Dictionary = chapter.get("map", {})
		var mode := str(m.get("mode", "route"))
		var color := Color.from_string(str(m.get("route_color", "#b03a2e")), C_RED)

		if mode == "region":
			var rr: Dictionary = m.get("region", {})
			if not rr.is_empty():
				var left := inner.position.x + float(rr.get("x", 0.6)) * inner.size.x
				var top := inner.position.y + (1.0 - float(rr.get("y", 0.42)) - float(rr.get("h", 0.3))) * inner.size.y
				var r2 := Rect2(Vector2(left, top),
					Vector2(float(rr.get("w", 0.3)) * inner.size.x, float(rr.get("h", 0.3)) * inner.size.y))
				draw_rect(r2, Color(color.r, color.g, color.b, 0.12), true)
				draw_rect(r2, Color(color.r, color.g, color.b, 0.55), false, 1.5)
				if _font != null:
					draw_string(_font, r2.position + Vector2(10, 22), str(rr.get("label", "中央苏区")),
						HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(color.r, color.g, color.b, 0.95))

		# 敌军调动：先画，避免压住红军主线
		for e in m.get("enemy", []):
			if not (e is Dictionary):
				continue
			var a := _node_pos(str(e.get("from", "")), inner)
			var b := _node_pos(str(e.get("to", "")), inner)
			_dashed_line(a, b, Color(0.84, 0.34, 0.29, 0.8))
			_arrow(a, b, Color(0.84, 0.34, 0.29, 0.8))
			if _font != null:
				var mid := (a + b) * 0.5
				draw_string(_font, mid + Vector2(6, -6), str(e.get("label", "敌军")),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.9, 0.55, 0.5, 0.95))

		# 红军路线
		var route: Array = m.get("route", [])
		var pts: Array[Vector2] = []
		var ids: Array[String] = []
		for id in route:
			var sid := str(id)
			if nodes.has(sid):
				pts.append(_node_pos(sid, inner))
				ids.append(sid)
		if pts.size() >= 2:
			var seg_total := pts.size() - 1
			var progress := clampf(_anim / 0.9, 0.0, 1.0)
			for i in range(seg_total):
				var seg_a := clampf(progress * float(seg_total) - float(i), 0.0, 1.0)
				if seg_a <= 0.001:
					continue
				var a := pts[i]
				var b := pts[i] + (pts[i + 1] - pts[i]) * seg_a
				draw_line(a, b, Color(color.r, color.g, color.b, 0.9), 5.2, true)
				if seg_a >= 0.55:
					_arrow(a, b, Color(color.r, color.g, color.b, 0.95))

		# 节点与地名
		var show_ids: Array[String] = []
		for id in ids:
			if not show_ids.has(id):
				show_ids.append(id)
		var focus := str(m.get("focus", ""))
		if focus != "" and nodes.has(focus) and not show_ids.has(focus):
			show_ids.append(focus)
		for id in show_ids:
			var p := _node_pos(id, inner)
			var is_focus := id == focus
			draw_circle(p, 6.0 if is_focus else 4.2, Color("#f0d9a7") if is_focus else Color(color.r, color.g, color.b, 0.95))
			draw_circle(p, 2.0, Color("#101619"))
			if _font != null:
				var label := str(nodes[id].get("label", id))
				var off := Vector2(9, -8)
				if id in ["zunyi", "gouba", "maotai"]:
					off = Vector2(9, 17)
				draw_string(_font, p + off, label, HORIZONTAL_ALIGNMENT_LEFT, -1,
					14 if is_focus else 12, Color("#f2ead9") if is_focus else Color("#c7d1cd"))

		# 渡口/关键动作
		var cr: Dictionary = m.get("crossing", {})
		if not cr.is_empty():
			var cp := _node_pos(str(cr.get("node", "")), inner)
			if str(cr.get("node", "")) == "":
				cp = inner.position + Vector2(float(cr.get("x", 0.5)) * inner.size.x,
					(1.0 - float(cr.get("y", 0.5))) * inner.size.y)
			draw_circle(cp, 11.0, Color(color.r, color.g, color.b, 0.20))
			draw_arc(cp, 11.0, 0.0, TAU, 32, Color(color.r, color.g, color.b, 0.9), 2.0, true)
			if _font != null:
				draw_string(_font, cp + Vector2(14, 5), str(cr.get("label", "")),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#f0d9a7"))

		# 图例
		if _font != null:
			var ly := frame.position.y + frame.size.y - 16
			var lx := frame.position.x + 16
			draw_line(Vector2(lx, ly), Vector2(lx + 24, ly), Color(color.r, color.g, color.b, 0.95), 4.0)
			draw_string(_font, Vector2(lx + 30, ly + 5), "红军路线",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#b9c5c1"))
			draw_line(Vector2(lx + 98, ly), Vector2(lx + 118, ly), Color(0.84, 0.34, 0.29, 0.85), 2.0)
			draw_string(_font, Vector2(lx + 124, ly + 5), "敌军调动",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#b9c5c1"))
			if bool(m.get("finale", false)):
				draw_string(_font, Vector2(frame.position.x + frame.size.x - 142, ly + 5),
					"1934—1936", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_GOLD)

	func _arrow(a: Vector2, b: Vector2, color: Color) -> void:
		var d := b - a
		if d.length() < 1.0:
			return
		var dir := d.normalized()
		var n := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([
			b, b - dir * 12.0 + n * 5.0, b - dir * 12.0 - n * 5.0
		]), color)

	func _dashed_line(a: Vector2, b: Vector2, color: Color) -> void:
		var d := b - a
		var length := d.length()
		if length < 1.0:
			return
		var dir := d / length
		var pos := 0.0
		while pos < length:
			var p1 := a + dir * pos
			var p2 := a + dir * minf(pos + 9.0, length)
			draw_line(p1, p2, color, 2.0, true)
			pos += 16.0


func _ready() -> void:
	_start_ms = Time.get_ticks_msec()
	_parse_args()
	if _autotest or _layoutcheck or _introtest:
		_logging = false
	if _autotest or _introtest:
		_verbose = false
	_load_data()
	await _build_background()
	_build_ui()
	if _data_ok:
		if _logging:
			LearningRecord.start_session()
			LearningRecord.log_event("anniversary_slice_started", {"chapters": _chapters.size()})
		var start := 0
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--chapter="):
				var cid := a.get_slice("=", 1)
				for i in range(_chapters.size()):
					if str(_chapters[i].get("id", "")) == cid:
						start = i
		_show_chapter(start)
		if _should_show_intro():
			_show_intro()
			if _introtest:
				await get_tree().create_timer(0.9).timeout
				var title_ok := _intro_title != null and _intro_title.visible_ratio > 0.05
				var button_ok := _intro_button != null and _intro_button.visible
				_dismiss_intro()
				await get_tree().create_timer(0.7).timeout
				var closed_ok := not _intro_active and _intro_layer == null
				var ok := title_ok and button_ok and closed_ok
				print("[ANNIV-INTRO] %s：标题渐显=%s / 进入按钮=%s / 关闭回到 A01=%s" % [
					"PASS" if ok else "FAIL", str(title_ok), str(button_ok), str(closed_ok)])
				get_tree().quit(0 if ok else 1)
				return
		TeachingSession.state_changed.connect(_on_teacher_state)
		TeachingSession.connection_changed.connect(_on_teacher_connection)
		# 老师可能先发布、学生后打开：TeachingSession 已缓存最后一帧状态，
		# 先补应用一次，避免晚加入的学生停在 A01。
		if not TeachingSession.state.is_empty():
			_on_teacher_state(TeachingSession.state)
		_on_teacher_connection(TeachingSession.is_connected_to_teacher())
		if _recordtest:
			_log("anniversary_recordtest", {"chapters": _chapters.size()})
			var path := _export_record()
			print("[ANNIV] recordtest exported=%s path=%s exists=%s global=%s userdir=%s" % [
				str(not path.is_empty()), path, str(FileAccess.file_exists(path)),
				ProjectSettings.globalize_path("user://"), OS.get_user_data_dir()])
			await get_tree().process_frame
			get_tree().quit(0 if not path.is_empty() else 1)
			return
	else:
		_show_fatal("切片数据未通过准入校验。请查看控制台 [ANNIV] 错误。")
		if _recordtest:
			print("[ANNIV] recordtest FAIL：数据准入失败")
			get_tree().quit(1)
			return
	if _autotest and not _data_ok:
		print("[ANNIV-AUTOTEST] FAIL：数据准入失败")
		get_tree().quit(1)
		return
	if _layoutcheck:
		if not _data_ok:
			print("[ANNIV-LAYOUT] FAIL：数据准入失败")
			get_tree().quit(1)
			return
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		await _run_layoutcheck()
		return
	if _autotest:
		await get_tree().process_frame
		await _run_autotest()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--anniv-autotest":
			_autotest = true
		elif a == "--anniv-layoutcheck":
			_layoutcheck = true
		elif a == "--anniv-recordtest":
			_recordtest = true
		elif a == "--anniv-introtest":
			_introtest = true
		elif a == "--skip-intro":
			_skip_intro = true


func _should_show_intro() -> bool:
	if _skip_intro or _autotest or _layoutcheck or _recordtest:
		return false
	if _introtest:
		return true
	# 直接指定章节是调试/试教路径，不挡开场；正常启动才放片头。
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chapter="):
			return false
	return true


func _show_intro() -> void:
	_intro_active = true
	_intro_layer = CanvasLayer.new()
	_intro_layer.name = "AnniversaryIntro"
	_intro_layer.layer = 50
	add_child(_intro_layer)

	var root := Control.new()
	root.name = "IntroRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_intro_layer.add_child(root)
	_intro_root = root

	var bg := ColorRect.new()
	bg.color = Color(0.012, 0.02, 0.025, 0.94)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(900 if not _compact else 760, 0)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14 if not _compact else 10)
	center.add_child(box)

	var kicker := _label("长征胜利九十周年  ·  纪念切片", 15, C_GOLD)
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(kicker)

	var title := _label("折叠的山河", 82 if not _compact else 64, C_INK, TITLE_FONT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.visible_ratio = 0.0
	_intro_title = title
	box.add_child(title)

	var subtitle := _label("一封电报与一条河", 30 if not _compact else 25, C_GOLD, TITLE_FONT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)

	var meta := _label("1934.10 — 1936.10   ·   约 25 分钟   ·   可独立观看", 13, C_MUTED)
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(meta)

	var body := _label("从湘江到皎平渡，一条路在绝境里被重新走出来。\n不需要老师在场，按 1–8 跳章，按 ← → 翻页，自己走完这段路。",
		17 if not _compact else 15, C_INK)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.custom_minimum_size = Vector2(760 if not _compact else 680, 0)
	box.add_child(body)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	actions.modulate.a = 0.0
	box.add_child(actions)
	var enter := _button("进入  ·  开始")
	enter.custom_minimum_size = Vector2(220, 46)
	enter.add_theme_font_size_override("font_size", 16)
	enter.focus_mode = Control.FOCUS_ALL
	enter.pressed.connect(_dismiss_intro)
	actions.add_child(enter)
	_intro_button = enter
	var skip := _button("跳过开场")
	skip.custom_minimum_size = Vector2(110, 46)
	skip.pressed.connect(_dismiss_intro)
	actions.add_child(skip)

	var hint := _label("自主观看：1–8 跳章  ·  ← → 翻章  ·  F11 全屏  ·  空格继续", 12, C_MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	root.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(root, "modulate:a", 1.0, 0.55)
	tw.tween_property(title, "visible_ratio", 1.0, 1.25).set_delay(0.25)
	tw.tween_property(actions, "modulate:a", 1.0, 0.4).set_delay(1.05)
	enter.grab_focus()


func _dismiss_intro() -> void:
	if not _intro_active:
		return
	_intro_active = false
	if _intro_root == null:
		return
	var tw := create_tween()
	tw.tween_property(_intro_root, "modulate:a", 0.0, 0.3)
	tw.tween_callback(_finish_intro)


func _finish_intro() -> void:
	if _intro_layer != null:
		_intro_layer.queue_free()
		_intro_layer = null
	_intro_root = null
	_intro_title = null
	_intro_button = null


# ---------------------------------------------------------------- 数据准入

func _load_data() -> void:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("[ANNIV] 无法打开数据：%s" % DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[ANNIV] 数据不是 JSON 对象")
		return
	_data = parsed as Dictionary
	var errors: Array[String] = []
	var chapters_v: Variant = _data.get("chapters", [])
	if chapters_v is Array:
		_chapters = chapters_v
	else:
		_chapters = []
		errors.append("chapters 必须是数组")
	var nodes_v: Variant = _data.get("map_nodes", [])
	if nodes_v is Array:
		_map_nodes = nodes_v
	else:
		_map_nodes = []
		errors.append("map_nodes 必须是数组")
	_load_canonical_ids()
	if _chapters.size() != 8:
		errors.append("章节数应为 8，实际 %d" % _chapters.size())
	var seen := {}
	var node_seen := {}
	if _map_nodes.size() != 17:
		errors.append("地图节点应为 17，实际 %d" % _map_nodes.size())
	for n in _map_nodes:
		if not (n is Dictionary):
			errors.append("地图节点不是对象")
			continue
		var nd := n as Dictionary
		var nid := str(nd.get("id", ""))
		if nid == "":
			errors.append("地图节点缺 id")
			continue
		if node_seen.has(nid):
			errors.append("地图节点 id 重复：%s" % nid)
		node_seen[nid] = true
		if str(nd.get("label", "")).strip_edges() == "":
			errors.append("地图节点 %s 缺 label" % nid)
		for axis in ["x", "y"]:
			var av: Variant = nd.get(axis, null)
			if typeof(av) != TYPE_INT and typeof(av) != TYPE_FLOAT:
				errors.append("地图节点 %s 的 %s 不是数字" % [nid, axis])
			elif not is_finite(float(av)) or float(av) < 0.0 or float(av) > 1.0:
				errors.append("地图节点 %s 的 %s 越界" % [nid, axis])
	var decision_count := 0
	var check_count := 0
	for i in range(_chapters.size()):
		var ch: Variant = _chapters[i]
		if not (ch is Dictionary):
			errors.append("第 %d 章不是对象" % (i + 1))
			continue
		var cd := ch as Dictionary
		var cid := str(cd.get("id", ""))
		if cid == "":
			errors.append("第 %d 章缺 id" % (i + 1))
		var expect_id := "A%02d" % (i + 1)
		if cid != expect_id:
			errors.append("第 %d 章 id 应为 %s，实际 %s" % [i + 1, expect_id, cid])
		if seen.has(cid):
			errors.append("章节 id 重复：%s" % cid)
		seen[cid] = true
		for key in ["title", "kicker", "date_label", "place_label"]:
			if str(cd.get(key, "")).strip_edges() == "":
				errors.append("%s 缺 %s" % [cid, key])
		var body: Variant = cd.get("body", [])
		if not (body is Array) or (body as Array).is_empty():
			errors.append("%s 缺正文" % cid)
		var sids: Variant = cd.get("source_ids", [])
		if not (sids is Array) or (sids as Array).is_empty():
			errors.append("%s 缺来源编号" % cid)
		else:
			for sid in sids:
				if typeof(sid) != TYPE_STRING:
					errors.append("%s 的来源编号不是字符串" % cid)
				elif HistoryData.get_source(str(sid)).is_empty():
					errors.append("%s 引用了未登记来源 %s" % [cid, str(sid)])
		var fids: Variant = cd.get("fact_ids", null)
		if fids == null:
			if cid != "A08":
				errors.append("%s 缺事实卡编号" % cid)
		elif not (fids is Array):
			errors.append("%s 的 fact_ids 不是数组" % cid)
		elif (fids as Array).is_empty():
			if cid != "A08":
				errors.append("%s 缺事实卡编号" % cid)
		else:
			for fid in fids:
				if typeof(fid) != TYPE_STRING:
					errors.append("%s 的事实卡编号不是字符串" % cid)
				elif not _canonical_ids.has(str(fid)):
					errors.append("%s 引用了未登记事实卡 %s" % [cid, str(fid)])
		# 证据栏是上屏文字，evidence 里的 S/F 编号也必须可回溯；不能只校验章节级编号。
		var evv: Variant = cd.get("evidence", {})
		if evv != null and not (evv is Dictionary):
			errors.append("%s 的 evidence 不是对象" % cid)
		elif evv is Dictionary:
			var evd := evv as Dictionary
			for key in ["source_ids", "fact_ids"]:
				var ids: Variant = evd.get(key, null)
				if ids == null:
					continue
				if not (ids is Array):
					errors.append("%s 的 evidence.%s 不是数组" % [cid, key])
					continue
				for xid in ids:
					if typeof(xid) != TYPE_STRING:
						errors.append("%s 的 evidence.%s 含非字符串编号" % [cid, key])
					elif key == "source_ids" and HistoryData.get_source(str(xid)).is_empty():
						errors.append("%s 的 evidence 引用了未登记来源 %s" % [cid, str(xid)])
					elif key == "fact_ids" and not _canonical_ids.has(str(xid)):
						errors.append("%s 的 evidence 引用了未登记事实卡 %s" % [cid, str(xid)])
		var m: Variant = cd.get("map", {})
		if not (m is Dictionary):
			errors.append("%s 的 map 不是对象" % cid)
		else:
			var md := m as Dictionary
			var mode := str(md.get("mode", "route"))
			if not (mode in ["route", "region"]):
				errors.append("%s 的 map.mode 非法：%s" % [cid, mode])
			var route_v: Variant = md.get("route", [])
			if not (route_v is Array):
				errors.append("%s 的 map.route 不是数组" % cid)
			else:
				var valid_route := 0
				for nid in route_v:
					if not _has_map_node(str(nid)):
						errors.append("%s 路线引用了未登记节点 %s" % [cid, str(nid)])
					else:
						valid_route += 1
				if mode == "route" and valid_route < 2:
					errors.append("%s 的路线少于 2 个有效节点" % cid)
			var focus := str(md.get("focus", ""))
			if focus != "" and not _has_map_node(focus):
				errors.append("%s focus 引用了未登记节点 %s" % [cid, focus])
			var cr: Variant = md.get("crossing", null)
			if cr != null:
				if not (cr is Dictionary):
					errors.append("%s 的 map.crossing 不是对象" % cid)
				else:
					var crd := cr as Dictionary
					var cr_node := str(crd.get("node", ""))
					if cr_node != "" and not _has_map_node(cr_node):
						errors.append("%s crossing 引用了未登记节点 %s" % [cid, cr_node])
					if cr_node == "" and (not crd.has("x") or not crd.has("y")):
						errors.append("%s 的 crossing 缺 node 或 x/y" % cid)
					if cr_node == "":
						for key in ["x", "y"]:
							var cv: Variant = crd.get(key, null)
							if typeof(cv) != TYPE_INT and typeof(cv) != TYPE_FLOAT:
								errors.append("%s 的 crossing.%s 不是数字" % [cid, key])
							elif not is_finite(float(cv)) or float(cv) < 0.0 or float(cv) > 1.0:
								errors.append("%s 的 crossing.%s 越界" % [cid, key])
			var region_v: Variant = md.get("region", null)
			if region_v != null and not (region_v is Dictionary):
				errors.append("%s 的 map.region 不是对象" % cid)
			elif mode == "region" and not (region_v is Dictionary):
				errors.append("%s 的 region 模式缺 region" % cid)
			elif region_v is Dictionary:
				var rd := region_v as Dictionary
				for key in ["x", "y", "w", "h"]:
					var rv: Variant = rd.get(key, null)
					if typeof(rv) != TYPE_INT and typeof(rv) != TYPE_FLOAT:
						errors.append("%s 的 region.%s 不是数字" % [cid, key])
					elif not is_finite(float(rv)) or float(rv) < 0.0 or float(rv) > 1.0:
						errors.append("%s 的 region.%s 越界" % [cid, key])
			var enemy_v: Variant = md.get("enemy", [])
			if not (enemy_v is Array):
				errors.append("%s 的 map.enemy 不是数组" % cid)
			else:
				for en in enemy_v:
					if not (en is Dictionary):
						errors.append("%s 的 enemy 条目不是对象" % cid)
						continue
					var ed := en as Dictionary
					for key in ["from", "to"]:
						var eid := str(ed.get(key, ""))
						if not _has_map_node(eid):
							errors.append("%s 的 enemy.%s 引用了未登记节点 %s" % [cid, key, eid])
		var choice: Variant = cd.get("choice", null)
		if choice != null:
			if not (choice is Dictionary):
				errors.append("%s 的 choice 不是对象" % cid)
			else:
				var co := choice as Dictionary
				var kind := str(co.get("kind", ""))
				if kind == "decision":
					decision_count += 1
				elif kind == "check":
					check_count += 1
				else:
					errors.append("%s 的 choice.kind 必须是 decision 或 check，实际 %s" % [cid, kind])
				var opts: Variant = co.get("options", [])
				var correct := str(co.get("correct", ""))
				var found := false
				var opt_seen := {}
				if not (opts is Array) or (opts as Array).size() < 2:
					errors.append("%s 选项少于 2 个" % cid)
				else:
					for opt in opts:
						if not (opt is Dictionary):
							errors.append("%s 的选项不是对象" % cid)
							continue
						var od := opt as Dictionary
						var oid := str(od.get("id", ""))
						if oid == "":
							errors.append("%s 的选项缺 id" % cid)
						if opt_seen.has(oid):
							errors.append("%s 的选项 id 重复：%s" % [cid, oid])
						opt_seen[oid] = true
						if str(od.get("text", "")).strip_edges() == "":
							errors.append("%s 的选项 %s 缺文字" % [cid, oid])
						if oid == correct:
							found = true
				if not found:
					errors.append("%s 的 correct=%s 不在选项中" % [cid, correct])
	if decision_count != 3:
		errors.append("主判断点应为 3 个，实际 %d" % decision_count)
	if check_count != 4:
		errors.append("理解检查应为 4 个，实际 %d" % check_count)
	if errors.is_empty():
		_data_ok = true
		print("[ANNIV] 数据准入 PASS：%d 章 / %d 个地图节点 / 来源 S01–S25 / 主判断 %d + 检查 %d" %
			[_chapters.size(), _map_nodes.size(), decision_count, check_count])
	else:
		for e in errors:
			push_error("[ANNIV] " + e)
		print("[ANNIV] 数据准入 FAIL：%d 项" % errors.size())


func _load_canonical_ids() -> void:
	var f := FileAccess.open("res://data/history/canonical_facts.json", FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var facts_v: Variant = (parsed as Dictionary).get("facts", [])
	if not (facts_v is Array):
		return
	for item in facts_v:
		if item is Dictionary:
			_canonical_ids[str((item as Dictionary).get("id", ""))] = true


func _has_map_node(id: String) -> bool:
	for n in _map_nodes:
		if n is Dictionary and str(n.get("id", "")) == id:
			return true
	return false


# ---------------------------------------------------------------- 3D 背景

func _build_background() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_main_bg = MAIN_SCENE.instantiate() as Node3D
	if _main_bg == null:
		push_warning("[ANNIV] main.tscn 实例化失败，使用纯色背景")
		return
	_main_bg.name = "StudyBackground"
	_main_bg.set("_anniversary_background", true)
	_main_bg.set("course_mode", true)
	add_child(_main_bg)
	var guard := 0
	while not bool(_main_bg.get("_boot_done")) and guard < 240:
		await get_tree().process_frame
		guard += 1
	if guard >= 240:
		push_warning("[ANNIV] main.tscn 构建超时，继续使用当前背景")
	var ui := _main_bg.get_node_or_null("UILayer")
	if ui != null:
		ui.visible = false
		ui.process_mode = Node.PROCESS_MODE_DISABLED
	var desktop: Variant = _main_bg.get("desktop")
	if desktop != null and desktop is Node:
		desktop.set("enabled", false)
	var xr: Variant = _main_bg.get("xr")
	if xr != null and xr is Node:
		xr.set("enabled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# 背景只负责“看起来还在研究室里”，不再接受输入或推进动画。
	_main_bg.process_mode = Node.PROCESS_MODE_DISABLED


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "AnniversaryUI"
	_layer.layer = 20
	add_child(_layer)
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(root)

	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.035, 0.82)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var vp := get_viewport().get_visible_rect().size
	_compact = vp.y < 820.0 or vp.x < 1500.0
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad := 30 if _compact else 48
	margin.add_theme_constant_override("margin_left", pad)
	margin.add_theme_constant_override("margin_right", pad)
	margin.add_theme_constant_override("margin_top", 22 if _compact else 30)
	margin.add_theme_constant_override("margin_bottom", 18 if _compact else 26)
	root.add_child(margin)

	var page := VBoxContainer.new()
	_page = page
	page.add_theme_constant_override("separation", 10 if _compact else 14)
	margin.add_child(page)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	page.add_child(header)
	var brand := _label("折叠山河  /  长征胜利九十周年纪念切片", 14, C_GOLD)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(brand)
	_chapter_label = _label("", 12, C_MUTED)
	header.add_child(_chapter_label)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 22 if _compact else 30)
	page.add_child(body)

	var left := VBoxContainer.new()
	_left = left
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.35
	left.add_theme_constant_override("separation", 8 if _compact else 11)
	body.add_child(left)

	_kicker_label = _label("", 13, C_GOLD)
	left.add_child(_kicker_label)
	_title_label = _label("", 32 if _compact else 40, C_INK, TITLE_FONT)
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_title_label)
	_meta_label = _label("", 13, C_MUTED)
	left.add_child(_meta_label)

	_body_box = VBoxContainer.new()
	_body_box.add_theme_constant_override("separation", 8 if _compact else 10)
	_body_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_body_box)

	var evidence_panel := PanelContainer.new()
	evidence_panel.add_theme_stylebox_override("panel", _panel_style(Color("#10181c"), Color("#3a4a4f")))
	left.add_child(evidence_panel)
	var ev_box := VBoxContainer.new()
	ev_box.add_theme_constant_override("separation", 3)
	evidence_panel.add_child(ev_box)
	_evidence_title = _label("", 11, C_GOLD)
	ev_box.add_child(_evidence_title)
	_evidence_text = _label("", 15 if _compact else 16, C_INK)
	ev_box.add_child(_evidence_text)
	_evidence_source = _label("", 11, C_MUTED)
	ev_box.add_child(_evidence_source)

	_choice_box = PanelContainer.new()
	_choice_box.add_theme_stylebox_override("panel", _panel_style(Color("#10181c"), Color("#4b4030")))
	_choice_box.custom_minimum_size = Vector2(0, 160 if _compact else 180)
	left.add_child(_choice_box)
	_choice_content = VBoxContainer.new()
	_choice_content.add_theme_constant_override("separation", 5 if _compact else 7)
	_choice_box.add_child(_choice_content)

	var right := VBoxContainer.new()
	_right = right
	right.custom_minimum_size = Vector2(450 if _compact else 520, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 9)
	body.add_child(right)

	_map_panel = SliceMap.new()
	_map_panel.custom_minimum_size = Vector2(0, 350 if _compact else 440)
	_map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(_map_panel)

	var source_panel := PanelContainer.new()
	source_panel.add_theme_stylebox_override("panel", _panel_style(C_CARD, C_LINE))
	right.add_child(source_panel)
	var src_box := VBoxContainer.new()
	src_box.add_theme_constant_override("separation", 3)
	source_panel.add_child(src_box)
	var src_title := _label("史料出处 / 可在教师端复核", 11, C_GOLD)
	src_box.add_child(src_title)
	_source_text = _label("", 11 if _compact else 12, C_MUTED)
	_source_text.max_lines_visible = 5
	_source_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	src_box.add_child(_source_text)

	_teacher_label = _label("", 11, C_MUTED)
	right.add_child(_teacher_label)

	var footer := HBoxContainer.new()
	_footer = footer
	footer.add_theme_constant_override("separation", 8)
	page.add_child(footer)
	_progress_box = HBoxContainer.new()
	_progress_box.add_theme_constant_override("separation", 5)
	_progress_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_progress_box)
	if _chapters.size() <= 12:
		for i in range(_chapters.size()):
			var pl := _label("%02d" % (i + 1), 11, C_MUTED)
			pl.custom_minimum_size = Vector2(25, 0)
			pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_progress_box.add_child(pl)
			_progress_labels.append(pl)
	else:
		# 长课程不为每章建一个页脚标签，避免 100× 章节量把页脚撑爆。
		_progress_summary = _label("", 12, C_MUTED)
		_progress_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_progress_box.add_child(_progress_summary)
	_prev_button = _button("← 上一章")
	_prev_button.pressed.connect(_prev)
	footer.add_child(_prev_button)
	_next_button = _button("下一章 →")
	_next_button.pressed.connect(_next)
	footer.add_child(_next_button)
	var export_btn := _button("导出记录")
	export_btn.pressed.connect(_export_record)
	footer.add_child(export_btn)
	var reset_btn := _button("重开")
	reset_btn.pressed.connect(_reset)
	footer.add_child(reset_btn)
	var full_btn := _button("全屏")
	full_btn.pressed.connect(_toggle_fullscreen)
	footer.add_child(full_btn)

	_toast_label = _label("", 12, C_GREEN)
	_toast_label.visible = false
	page.add_child(_toast_label)
	var hint := _label("空格 / → 下一章   ·   ← 上一章   ·   1–8 跳章   ·   R 重开   ·   F11 全屏",
		11, C_MUTED)
	page.add_child(hint)

	_fatal_label = _label("", 18, C_RED)
	_fatal_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_fatal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fatal_label.visible = false
	root.add_child(_fatal_label)

	_map_panel.setup(_map_nodes, BODY_FONT)


func _label(text: String, size: int, color: Color, font: Font = BODY_FONT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _panel_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(9)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(82 if _compact else 96, 34)
	b.add_theme_font_override("font", BODY_FONT)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", C_INK)
	b.add_theme_color_override("font_hover_color", C_GOLD)
	b.add_theme_color_override("font_pressed_color", C_GOLD)
	b.add_theme_stylebox_override("normal", _button_style(C_CARD, C_LINE))
	b.add_theme_stylebox_override("hover", _button_style(C_CARD_2, C_GOLD))
	b.add_theme_stylebox_override("pressed", _button_style(Color("#233039"), C_GOLD))
	b.add_theme_stylebox_override("disabled", _button_style(Color("#10161a"), Color("#26343a")))
	b.focus_mode = Control.FOCUS_NONE
	return b


func _button_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(7)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s


func _show_chapter(i: int) -> void:
	if not _data_ok or _chapters.is_empty():
		return
	_index = clampi(i, 0, _chapters.size() - 1)
	var ch: Dictionary = _chapters[_index]
	_chapter_label.text = "第 %02d / %02d 章" % [_index + 1, _chapters.size()]
	_kicker_label.text = str(ch.get("kicker", ""))
	_title_label.text = str(ch.get("title", ""))
	_meta_label.text = "%s   ·   %s" % [str(ch.get("date_label", "")), str(ch.get("place_label", ""))]
	for c in _body_box.get_children():
		_body_box.remove_child(c)
		c.queue_free()
	for p in ch.get("body", []):
		var l := _label(str(p), 17 if _compact else 18, C_INK)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_body_box.add_child(l)
	var ev: Dictionary = ch.get("evidence", {})
	_evidence_title.text = "史料 · " + str(ev.get("label", "证据"))
	_evidence_text.text = str(ev.get("text", ""))
	var ev_sids: Variant = ev.get("source_ids", null)
	if not (ev_sids is Array) or (ev_sids as Array).is_empty():
		ev_sids = ch.get("source_ids", [])
	var ev_fids: Variant = ev.get("fact_ids", null)
	if not (ev_fids is Array) or (ev_fids as Array).is_empty():
		ev_fids = ch.get("fact_ids", [])
	_evidence_source.text = "来源：%s   ·   事实卡：%s" % [
		_cite(ev_sids), _fact_cite(ev_fids)]
	_map_panel.set_chapter(ch)
	_source_text.text = _source_lines(ch.get("source_ids", []))
	_choice = ch.get("choice", {}) if ch.get("choice", null) is Dictionary else {}
	_build_choice()
	_update_progress()
	_update_buttons()
	_log("anniversary_chapter_viewed", {"chapter": str(ch.get("id", "")), "index": _index + 1})
	_report_status()
	if _verbose:
		print("[ANNIV] chapter %s · %s (%d/%d)" % [str(ch.get("id", "")), str(ch.get("title", "")),
			_index + 1, _chapters.size()])
	if _index == 0 and _start_ms > 0 and _verbose:
		print("[ANNIV] cold start %d ms（含 HistoryData/字体/UI 初始化）" % (Time.get_ticks_msec() - _start_ms))
		_start_ms = 0


func _build_choice() -> void:
	for c in _choice_content.get_children():
		_choice_content.remove_child(c)
		c.queue_free()
	_option_buttons.clear()
	_option_ids.clear()
	_reveal_label = null
	_answered = false
	if _choice.is_empty():
		_choice_box.visible = false
		return
	_choice_box.visible = true
	var kind := str(_choice.get("kind", "check"))
	var prefix := "判断点｜" if kind == "decision" else "理解检查｜"
	var prompt := _label(prefix + str(_choice.get("prompt", "")), 16 if _compact else 17, C_INK)
	_choice_content.add_child(prompt)
	for opt in _choice.get("options", []):
		if not (opt is Dictionary):
			continue
		var oid := str(opt.get("id", ""))
		var b := _button("%s   %s" % [oid.to_upper(), str(opt.get("text", ""))])
		b.custom_minimum_size = Vector2(0, 34 if _compact else 38)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_on_option.bind(oid))
		_choice_content.add_child(b)
		_option_buttons.append(b)
		_option_ids.append(oid)
	_reveal_label = _label("", 14 if _compact else 15, C_GOLD)
	_reveal_label.visible = false
	_choice_content.add_child(_reveal_label)


func _on_option(id: String) -> void:
	if _choice.is_empty() or _answered:
		return
	var opt_index := _option_ids.find(id)
	if opt_index >= 0 and _option_buttons[opt_index].disabled:
		return
	var correct := str(_choice.get("correct", ""))
	var ok := id == correct
	_log("anniversary_choice", {"chapter": str(_chapters[_index].get("id", "")),
		"choice": id, "correct": ok})
	if ok:
		_answered = true
		for i in range(_option_buttons.size()):
			_option_buttons[i].visible = false
			_option_buttons[i].disabled = true
		_reveal_label.text = ("判断成立｜" if str(_choice.get("kind", "check")) == "decision" else "回答正确｜") + str(_choice.get("reveal", ""))
		_reveal_label.add_theme_color_override("font_color", C_GOLD)
		_reveal_label.visible = true
		_update_progress()
		_report_status()
	else:
		for i in range(_option_buttons.size()):
			if _option_ids[i] == id:
				_option_buttons[i].disabled = true
				_option_buttons[i].text = "✗  " + _option_buttons[i].text + "（再想一层）"
				_option_buttons[i].add_theme_stylebox_override("disabled",
					_button_style(Color(0.77, 0.36, 0.30, 0.16), C_RED))
				_option_buttons[i].add_theme_color_override("font_disabled_color", C_RED)
		_reveal_label.visible = false


func _update_progress() -> void:
	if _progress_summary != null:
		var c := C_GREEN if _answered else C_GOLD
		_progress_summary.text = "章节 %02d / %02d" % [_index + 1, _chapters.size()]
		_progress_summary.add_theme_color_override("font_color", c)
		return
	for i in range(_progress_labels.size()):
		var col := C_MUTED
		if i == _index:
			col = C_GREEN if _answered else C_GOLD
		elif i < _index:
			col = C_GREEN
		_progress_labels[i].add_theme_color_override("font_color", col)


func _update_buttons() -> void:
	_prev_button.disabled = _index <= 0
	if _index >= _chapters.size() - 1:
		_next_button.text = "重新开始"
	else:
		_next_button.text = "下一章 →"


func _prev() -> void:
	_show_chapter(_index - 1)


func _next() -> void:
	if _index >= _chapters.size() - 1:
		_reset()
	else:
		_show_chapter(_index + 1)


func _reset() -> void:
	if _logging:
		# 重开前先把上一轮记录留在自己的 record_*.json，不能只覆盖 latest.json。
		LearningRecord.save()
		LearningRecord.start_session()
		LearningRecord.log_event("anniversary_slice_started", {"chapters": _chapters.size(), "mode": "restarted"})
	_show_chapter(0)


func _cite(ids: Variant) -> String:
	if not (ids is Array):
		return "—"
	var parts: Array[String] = []
	for sid in ids:
		parts.append(str(sid))
	return " / ".join(parts) if not parts.is_empty() else "—"


func _fact_cite(ids: Variant) -> String:
	if not (ids is Array) or (ids as Array).is_empty():
		return "综合收束（不新增史实）"
	var parts: Array[String] = []
	for fid in ids:
		parts.append(str(fid))
	return " / ".join(parts)


func _source_lines(ids: Variant) -> String:
	if not (ids is Array):
		return "来源未登记"
	var lines: Array[String] = []
	for sid in ids:
		var s := HistoryData.get_source(str(sid))
		if s.is_empty():
			lines.append("%s · 未登记" % str(sid))
		else:
			lines.append("%s · %s" % [str(sid), str(s.get("name", ""))])
	return "\n".join(lines)


func _show_fatal(msg: String) -> void:
	if _fatal_label != null:
		_fatal_label.text = msg
		_fatal_label.visible = true


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 3.0


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).keycode
	if _intro_active:
		if k == KEY_ENTER or k == KEY_SPACE or k == KEY_ESCAPE:
			_dismiss_intro()
			get_viewport().set_input_as_handled()
		return
	match k:
		KEY_RIGHT, KEY_SPACE, KEY_ENTER:
			_next()
		KEY_LEFT:
			_prev()
		KEY_R:
			_reset()
		KEY_F11, KEY_F:
			_toggle_fullscreen()
		_:
			if k >= KEY_1 and k <= KEY_8:
				_show_chapter(k - KEY_1)


# ---------------------------------------------------------------- 教师端 / 学习记录

func _on_teacher_state(state: Dictionary) -> void:
	if not _data_ok or _chapters.is_empty():
		return
	if str(state.get("scene_mode", "")) != "anniversary":
		return
	var cid := str(state.get("chapter_id", ""))
	if cid.length() < 2 or not cid.begins_with("A"):
		return
	var n := int(cid.substr(1)) - 1
	if n >= 0 and n < _chapters.size():
		# 教师重发同一章（含“重置”到 A01）时，清掉旧作答，保证重置真的生效。
		if n != _index or _answered:
			_show_chapter(n)


func _on_teacher_connection(connected: bool) -> void:
	if _teacher_label == null:
		return
	if connected:
		_teacher_label.text = "教师端：已连接 " + TeachingSession.endpoint_label()
		_teacher_label.add_theme_color_override("font_color", C_GREEN)
		# 连接建立后主动回传一次当前进度，教师页不必等学生翻章才看到状态。
		if _data_ok and not _chapters.is_empty():
			_report_status()
	else:
		_teacher_label.text = "教师端：本地模式（键盘 1–8 翻章）"
		_teacher_label.add_theme_color_override("font_color", C_MUTED)


func _report_status() -> void:
	if not _data_ok or _chapters.is_empty():
		return
	var ch: Dictionary = _chapters[_index]
	TeachingSession.report_status({
		"scene_mode": "anniversary",
		"chapter_id": str(ch.get("id", "")),
		"chapter_index": _index + 1,
		"chapter_title": str(ch.get("title", "")),
		"answered": _answered,
		"total_chapters": _chapters.size(),
	})


func _log(type: String, payload: Dictionary) -> void:
	if _logging:
		LearningRecord.log_event(type, payload)


func _export_record() -> String:
	if not _data_ok or _chapters.is_empty():
		_toast("导出失败：切片数据未通过准入校验")
		return ""
	var path := "%sanniversary_result_%s.json" % [LearningRecord.get_record_dir(), LearningRecord.session_id]
	DirAccess.make_dir_recursive_absolute(LearningRecord.get_record_dir())
	var doc := {
		"generated": Time.get_datetime_string_from_system(false, true),
		"module": "长征胜利九十周年纪念切片（1936—2026）",
		"boundary": "课堂过程记录；不作学习成效宣称，不自动判定思想认同。",
		"session_id": LearningRecord.session_id,
		"chapters_total": _chapters.size(),
		"current_chapter": str(_chapters[_index].get("id", "")),
		"summary": LearningRecord.get_summary(),
		"events": LearningRecord.get_events(),
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_toast("导出失败：无法写入 " + path)
		return ""
	f.store_string(JSON.stringify(doc, "  "))
	f.close()
	_log("anniversary_result_exported", {"path": path})
	_toast("学习记录已导出：" + path)
	return path


# ---------------------------------------------------------------- 自检

func _run_layoutcheck() -> void:
	var failures := 0
	for i in range(_chapters.size()):
		_show_chapter(i)
		await get_tree().process_frame
		await get_tree().process_frame
		var label := str(_chapters[i].get("id", ""))
		failures += _layout_probe(label + " 初始")
		if not _choice.is_empty():
			_on_option(str(_choice.get("correct", "")))
			await get_tree().process_frame
			await get_tree().process_frame
			failures += _layout_probe(label + " 揭示后")
	get_tree().quit(0 if failures == 0 else 1)


func _layout_probe(label: String) -> int:
	var vp := get_viewport().get_visible_rect().size
	var win := get_window().size
	var left_min := _left.get_combined_minimum_size()
	var left_size := _left.size
	var body_min := _body_box.get_combined_minimum_size()
	var choice_h := _choice_box.size.y if _choice_box.visible else 0.0
	var footer_y := _footer.get_global_rect().position.y
	var footer_bottom := _footer.get_global_rect().end.y
	var choice_bottom := _choice_box.get_global_rect().end.y if _choice_box.visible else 0.0
	var overflow := left_min.y > left_size.y + 1.0 or left_min.x > left_size.x + 1.0
	var overlap_footer := choice_bottom > footer_y + 1.0
	var footer_offscreen := footer_bottom > vp.y + 1.0
	print("[ANNIV-LAYOUT:%s] window=%.0fx%.0f viewport=%.0fx%.0f compact=%s left=%.0fx%.0f left_min=%.0fx%.0f body_min_h=%.0f choice_h=%.0f footer_y=%.0f footer_bottom=%.0f choice_bottom=%.0f overflow=%s overlap_footer=%s footer_offscreen=%s" %
		[label, win.x, win.y, vp.x, vp.y, str(_compact), left_size.x, left_size.y, left_min.x, left_min.y,
		body_min.y, choice_h, footer_y, footer_bottom, choice_bottom, str(overflow), str(overlap_footer), str(footer_offscreen)])
	if overflow or overlap_footer or footer_offscreen:
		print("[ANNIV-LAYOUT:%s] WARN：内容超出左栏、压到页脚或页脚出屏；需要压缩正文或改滚动。" % label)
		return 1
	return 0


func _run_autotest() -> void:
	if not _data_ok or _chapters.size() != 8:
		print("[ANNIV-AUTOTEST] FAIL：数据准入失败")
		get_tree().quit(1)
		return
	var errors: Array[String] = []
	if not _data_ok:
		errors.append("数据准入失败")
	if _chapters.size() != 8:
		errors.append("章节数不是 8")
	for i in range(_chapters.size()):
		_show_chapter(i)
		await get_tree().process_frame
		var ch: Dictionary = _chapters[i]
		if _title_label.text != str(ch.get("title", "")):
			errors.append("%s 标题未上屏" % str(ch.get("id", "")))
		if _body_box.get_child_count() != (ch.get("body", []) as Array).size():
			errors.append("%s 正文段数不符" % str(ch.get("id", "")))
		var choice: Variant = ch.get("choice", null)
		if choice is Dictionary:
			var correct := str((choice as Dictionary).get("correct", ""))
			_on_option(correct)
			if not _answered:
				errors.append("%s 正确选项未触发揭示" % str(ch.get("id", "")))
	# 判断点边界：错误选项不得直接揭示；正确选项只生效一次；无选项章节不得崩。
	_show_chapter(4)
	var c5: Dictionary = _chapters[4]
	var ch5: Dictionary = c5.get("choice", {})
	var wrong := ""
	for opt in ch5.get("options", []):
		if opt is Dictionary and str((opt as Dictionary).get("id", "")) != str(ch5.get("correct", "")):
			wrong = str((opt as Dictionary).get("id", ""))
			break
	_on_option(wrong)
	if _answered:
		errors.append("A05 错误选项被当成正确")
	if _reveal_label != null and _reveal_label.visible:
		errors.append("A05 错误选项直接揭示答案")
	var wrong_index := _option_ids.find(wrong)
	var wrong_text := _option_buttons[wrong_index].text if wrong_index >= 0 else ""
	_on_option(wrong)
	if wrong_index >= 0 and _option_buttons[wrong_index].text != wrong_text:
		errors.append("A05 重复点错误选项被重复标记")
	_on_option(str(ch5.get("correct", "")))
	if not _answered:
		errors.append("A05 正确选项未触发揭示")
	_on_option(str(ch5.get("correct", "")))
	if not _answered:
		errors.append("A05 正确答案重复提交后状态丢失")
	# 教师重发同一章必须清掉旧作答（“重置”到当前章的场景）。
	_on_teacher_state({"scene_mode": "anniversary", "chapter_id": "A05"})
	if _answered:
		errors.append("教师重置当前章后旧作答未清")
	if _index != 4:
		errors.append("教师重置当前章后章节位置漂移")
	var keep := _index
	_on_teacher_state({"scene_mode": "anniversary", "chapter_id": "A99"})
	_on_teacher_state({"scene_mode": "research_room", "chapter_id": "A07"})
	if _index != keep:
		errors.append("非法教师状态改变了章节")
	_show_chapter(_chapters.size() - 1)
	if _choice_box.visible:
		errors.append("A08 无判断点却显示判断卡")
	_on_option("a")
	# 越界与快速翻章
	_show_chapter(-5)
	if _index != 0:
		errors.append("负索引未夹到第一章")
	_show_chapter(999)
	if _index != _chapters.size() - 1:
		errors.append("超界索引未夹到末章")
	for i in range(20):
		_next()
		if _index < 0 or _index >= _chapters.size():
			errors.append("快速下一章越界")
			break
	for i in range(20):
		_prev()
		if _index < 0 or _index >= _chapters.size():
			errors.append("快速上一章越界")
			break
	# 再走一遍键盘跳章边界
	_show_chapter(0)
	_prev()
	if _index != 0:
		errors.append("第一章按上一章越界")
	_show_chapter(_chapters.size() - 1)
	_next()
	if _index != 0:
		errors.append("末章按下一章未回到开头")
	# 坏数据时导出按钮不得访问 _chapters[_index] 崩溃。
	var was_ok := _data_ok
	_data_ok = false
	if not _export_record().is_empty():
		errors.append("坏数据下导出未拒绝")
	_data_ok = was_ok
	if errors.is_empty():
		print("[ANNIV-AUTOTEST] PASS：8 章数据、来源/事实卡、3 个主判断 + 4 个理解检查、首尾边界")
		get_tree().quit(0)
	else:
		for e in errors:
			push_error("[ANNIV-AUTOTEST] " + e)
		print("[ANNIV-AUTOTEST] FAIL：%d 项" % errors.size())
		get_tree().quit(1)
