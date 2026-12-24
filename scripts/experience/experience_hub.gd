extends Node3D
## V13：以历史会议室为主场景的完整体验总控。
##
## 职责重划：
##   Room（默认主场景，1:1 堂屋）——桌上是全局立体沙盘，桌边是时间轴与人物/史料面板。
##   Observe（战役观察模式，按需载入）——原 V09/V11 大型 3D 地形，用于局部战役观察。
##
## 流程：启动即进会议室 → 桌上沙盘点事件/地点 → 进入局部地形观察 → 返回会议室
##       → 继续当前 Beat → 提交判断 → 揭示 → 后续节点解锁 → 导出学习记录。
## 门禁：揭示前 3/14 之后节点锁定；世界地图时间轴同步显隐。
## 状态：会议室实例不重建；进入/退出观察模式不改变 Beat/判断/已查看史料。

const NODES_JSON := "res://data/experience/timeline_nodes.json"
const WORLD_MAP := "res://scenes/map/world_map.tscn"
const MEETING := "res://scenes/experience/gouba_vr.tscn"

var room: Node3D
var wm: Node3D
var ui: CanvasLayer
var nodes: Array = []
var node_buttons: Dictionary = {}
var info_title: Label
var info_body: RichTextLabel
var status_label: Label
var journal_label: Label
var mode := "room"            # room | observe
var active_node := "N4_gouba"
var judgment_done := false
var revealed := false
var journal: Array = []

func _ready() -> void:
	_load_nodes()
	_build_room()
	_build_ui()
	_refresh_ui()
	room.call("configure_nodes", nodes, revealed)
	LearningRecord.log_event("v13_room_started", {"nodes": nodes.size()})
	for a in OS.get_cmdline_user_args():
		if a == "--e2e":
			_run_e2e()
			return
		if a.begins_with("--hshots="):
			_run_hshots(a.get_slice("=", 1))
			return
		if a == "--hdemo":
			_setup_hdemo()
			return
		if a == "--pkgcheck":
			_run_pkgcheck()
			return
		if a.begins_with("--roomshots="):
			_run_roomshots(a.get_slice("=", 1))
			return
		if a.begins_with("--figshots="):
			_run_figshots(a.get_slice("=", 1))
			return
		if a == "--roomtour":
			_setup_roomtour()
			return
		if a == "--fgdemo":
			_setup_fgdemo()
			return

func _load_nodes() -> void:
	var path := Edition.nodes_path()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null and path != NODES_JSON:
		f = FileAccess.open(NODES_JSON, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	if v is Dictionary:
		nodes = (v as Dictionary).get("nodes", [])

# ---------------------------------------------------------------- 房间

func _build_room() -> void:
	var ps: PackedScene = load(MEETING)
	room = ps.instantiate()
	room.visible = true
	add_child(room)
	room.connect("judgment_submitted", Callable(self, "_on_judgment"))
	room.connect("reveal_requested", Callable(self, "_on_reveal"))
	room.connect("exit_requested", Callable(self, "_on_room_exit"))
	room.connect("location_requested", Callable(self, "_enter_observation"))
	room.connect("node_requested", Callable(self, "_on_node_requested"))
	room.connect("export_requested", Callable(self, "_export_record"))

func _on_room_exit() -> void:
	if mode == "observe":
		_return_to_room()
	else:
		room.call("set_status", "已在会议室。用桌边沙盘或时间轴继续。")

# ---------------------------------------------------------------- 战役观察模式

func _ensure_world() -> bool:
	if wm != null:
		return true
	var ps: PackedScene = load(WORLD_MAP)
	if ps == null:
		return false
	wm = ps.instantiate()
	wm.set("external_meeting_handler", true)
	wm.visible = false
	add_child(wm)
	wm.connect("meeting_request", Callable(self, "_return_to_room"))
	return true

## 战役观察模式的“展陈底座”：给大地形一个明确边界，避免漂浮在黑色虚空
func _ensure_display_base() -> void:
	if wm == null or wm.get_node_or_null("DisplayBase") != null:
		return
	var geo: GeoMap = wm.get("geo") as GeoMap
	if geo == null:
		return
	var holder := Node3D.new()
	holder.name = "DisplayBase"
	wm.add_child(holder)
	var w: float = geo.width_km
	var h: float = geo.height_km
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w + 10.0, 1.4, h + 10.0)
	base.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.16, 0.11)
	mat.roughness = 0.95
	base.material_override = mat
	base.position = Vector3(w * 0.5, -0.9, h * 0.5)
	holder.add_child(base)
	# 四边木框（观察模式的边界提示）
	var rim_col := Color(0.36, 0.26, 0.16)
	for spec in [[w + 12.0, 1.2, 0.8, w * 0.5, -0.2, -0.9],
			[w + 12.0, 1.2, 0.8, w * 0.5, -0.2, h + 0.9],
			[0.8, 1.2, h + 0.8, -0.9, -0.2, h * 0.5],
			[0.8, 1.2, h + 0.8, w + 0.9, -0.2, h * 0.5]]:
		var rim := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(float(spec[0]), float(spec[1]), float(spec[2]))
		rim.mesh = rm
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = rim_col
		rim.material_override = rmat
		rim.position = Vector3(float(spec[3]), float(spec[4]), float(spec[5]))
		holder.add_child(rim)

func _enter_observation(lid: String) -> void:
	if not _ensure_world():
		room.call("set_status", "战役观察模式加载失败（地形资源缺失）。")
		return
	_ensure_display_base()
	mode = "observe"
	wm.visible = true
	room.visible = false
	room.set_process_unhandled_input(false)
	if ui != null:
		ui.visible = true
	wm.set_process(true)
	wm.set_process_unhandled_input(true)
	var wm_ui := wm.get("ui_root") as CanvasLayer
	if wm_ui != null:
		wm_ui.visible = true
	var t := 10.0
	if revealed:
		t = 16.0
	wm.call("set_time", t)
	if lid != "":
		_focus_location(lid)
		_update_location_info(lid)
	var cam: Camera3D = wm.get("cam") as Camera3D
	if cam != null:
		cam.make_current()
	_refresh_ui()
	LearningRecord.log_event("v13_observe_enter", {"location": lid, "time": t})
	room.call("set_status", "已进入局部地形（%s）；返回会议室后继续当前进度。" % lid)

func _return_to_room() -> void:
	if mode != "observe":
		return
	mode = "room"
	if wm != null:
		wm.visible = false
		wm.set_process(false)
		wm.set_process_unhandled_input(false)
		var wm_ui := wm.get("ui_root") as CanvasLayer
		if wm_ui != null:
			wm_ui.visible = false
	room.visible = true
	room.set_process_unhandled_input(true)
	if ui != null:
		ui.visible = false
	var cam: Camera3D = room.get_node_or_null("PreviewCamera") as Camera3D
	if cam != null:
		cam.make_current()
	LearningRecord.log_event("v13_observe_exit", {"beat": str(room.get("current_beat"))})
	room.call("set_status", "已返回会议室；进度、判断与已查看史料保留。")

## 由沙盘点击进入观察时，右侧显示该地点的地理/史料状态（不只是节点信息）
func _update_location_info(lid: String) -> void:
	for n in nodes:
		if str((n as Dictionary).get("location_id", "")) == lid:
			_update_info(n as Dictionary, false)
			return
	if wm == null:
		return
	var name := lid
	var loc: Dictionary = wm.call("_location_by_id", lid)
	if not loc.is_empty():
		name = str(loc.get("historical_name", lid))
	info_title.text = "地点 · %s" % name
	var txt := "[color=#d8c9a8]从会议室沙盘进入的战役观察。[/color]  [color=#e06a50]■红军[/color] [color=#7fa0d0]■国民党军[/color] [color=#d8a05f]┄史料示意[/color] [color=#78c8e0]┄学生推演[/color]

"
	if not loc.is_empty():
		txt += "历史地名：%s
" % str(loc.get("historical_name", ""))
		txt += "坐标：%.4f°E %.4f°N ｜ 精度：%s
" % [
			float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)), str(loc.get("precision", ""))]
		txt += "来源：%s
" % str(loc.get("source_class", ""))
		txt += "不确定度：±%d m

" % int(loc.get("uncertainty_m", 1000))
		txt += "[color=#8f8468]该点仍为候选/推定坐标，未取得官方点位核准；沙盘地形为第三方 DEM 示意。[/color]

"
	txt += "[color=#9a8f6f]用左侧节点或“返回会议室”继续；返回后当前进度与判断保留。[/color]"
	info_body.text = txt

func _focus_location(lid: String) -> void:
	if wm == null or lid == "":
		return
	var loc: Dictionary = wm.call("_location_by_id", lid)
	if loc.is_empty():
		return
	var geo: GeoMap = wm.get("geo") as GeoMap
	var p: Vector3 = geo.lonlat_to_local(float(loc.get("longitude", 0.0)), float(loc.get("latitude", 0.0)),
		Callable(wm, "_height_km"))
	if wm.has_method("_goto_smooth"):
		wm.call("_goto_smooth", p, 190.0, 0.52, 2.3, 1.1)
	else:
		wm.call("_goto", p, 190.0, 0.52, 2.3)

# ---------------------------------------------------------------- 节点

func _node(nid: String) -> Dictionary:
	for n in nodes:
		if str((n as Dictionary).get("id", "")) == nid:
			return n as Dictionary
	return {}

func _locked(node: Dictionary) -> bool:
	return str(node.get("status", "")) == "gated" and not revealed

func _on_node_requested(nid: String) -> void:
	var node := _node(nid)
	if node.is_empty():
		return
	if _locked(node):
		room.call("set_status", "该节点锁定：完成苟坝判断并点「揭示历史后来」后解锁。")
		if mode == "observe":
			_update_info(node, true)
		return
	active_node = nid
	if str(node.get("mode", "")) == "meeting":
		if mode == "observe":
			_return_to_room()
		room.call("set_beat", 0, true)
		room.call("set_status", "当前为苟坝会议：桌边沙盘可直接点地点查看局部地形。")
		return
	# 背景/战役节点：进入观察模式并聚焦
	if mode != "observe":
		_enter_observation(str(node.get("location_id", "")))
	else:
		_focus_location(str(node.get("location_id", "")))
	var t := float(node.get("sandbox_time", 10.0))
	if str(node.get("status", "")) == "background":
		t = 8.0
	wm.call("set_time", t)
	_update_info(node, false)
	LearningRecord.log_event("v13_node_selected", {"node": nid, "time": t})

func _update_info(node: Dictionary, locked: bool) -> void:
	info_title.text = "%s ｜ %s%s" % [str(node.get("title", "")), str(node.get("date_label", "")),
		" ｜ 未解锁" if locked else ""]
	var txt := ""
	if locked:
		txt += "[color=#d07a5a]%s[/color]" % str(node.get("note", ""))
	elif str(node.get("status", "")) == "background":
		txt += "[color=#d07a5a]背景节点：本工程未接入该节点的独立史料与对话。[/color]\n\n%s\n\n" % str(node.get("summary", ""))
		txt += "[color=#8f8468]refs：%s[/color]" % "、".join(node.get("refs", []))
	else:
		txt += "%s\n\n" % str(node.get("summary", ""))
		if not (node.get("known", []) as Array).is_empty():
			txt += "[b][color=#7fb0d8]当时可知[/color][/b]\n"
			for x in node.get("known", []):
				txt += "· %s\n" % str(x)
			txt += "\n"
		if not (node.get("unknown", []) as Array).is_empty():
			txt += "[b][color=#d8a05f]尚未知[/color][/b]\n"
			for x in node.get("unknown", []):
				txt += "· %s\n" % str(x)
			txt += "\n"
		if not (node.get("later", []) as Array).is_empty():
			txt += "[b][color=#9a8f6f]后世确认（揭示后）[/color][/b]\n"
			for x in node.get("later", []):
				txt += ("· %s\n" % str(x)) if revealed else "· [color=#6f6a5c]（揭示后显示）[/color]\n"
		txt += "\n[color=#8f8468]refs：%s[/color]" % "、".join(node.get("refs", []))
	info_body.text = txt

# ---------------------------------------------------------------- 观察模式 2D UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.name = "ObserveUI"
	ui.visible = false
	add_child(ui)
	var left := PanelContainer.new()
	left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left.position = Vector2(16, 132)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_stylebox_override("panel", _style(Color(0.07, 0.068, 0.062, 0.94), Color(0.34, 0.29, 0.21), 1, 6, 10))
	ui.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	var t := Label.new()
	t.text = "战役观察模式"
	_style_label(t, 18, Color(0.88, 0.70, 0.34))
	lv.add_child(t)
	for n in nodes:
		var node := n as Dictionary
		var b := Button.new()
		b.text = "%d  %s" % [int(node.get("order", 0)), str(node.get("title", ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(272, 34)
		_style_label(b, 14, Color(0.90, 0.86, 0.76))
		var nid := str(node.get("id", ""))
		b.pressed.connect(func() -> void: _on_node_requested(nid))
		lv.add_child(b)
		node_buttons[nid] = b
	var back := Button.new()
	back.text = "返回会议室"
	back.custom_minimum_size = Vector2(272, 36)
	_style_label(back, 15, Color(0.95, 0.85, 0.60))
	back.pressed.connect(_return_to_room)
	lv.add_child(back)
	var exp := Button.new()
	exp.text = "结束并导出学习记录"
	exp.custom_minimum_size = Vector2(272, 32)
	_style_label(exp, 13, Color(0.90, 0.84, 0.66))
	exp.pressed.connect(_export_record)
	lv.add_child(exp)
	var right := PanelContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_LEFT)
	right.position = Vector2(16, 452)
	right.custom_minimum_size = Vector2(320, 392)
	right.add_theme_stylebox_override("panel", _style(Color(0.075, 0.072, 0.066, 0.95), Color(0.34, 0.29, 0.21), 1, 6, 10))
	ui.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right.add_child(rv)
	info_title = Label.new()
	_style_label(info_title, 19, Color(0.90, 0.86, 0.76))
	info_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(info_title)
	var iscroll := ScrollContainer.new()
	iscroll.custom_minimum_size = Vector2(300, 310)
	iscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(iscroll)
	info_body = RichTextLabel.new()
	info_body.bbcode_enabled = true
	info_body.fit_content = true
	info_body.custom_minimum_size = Vector2(296, 310)
	_style_label(info_body, 13, Color(0.85, 0.80, 0.69))
	iscroll.add_child(info_body)
	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	status_label.offset_left = -640
	status_label.offset_right = -24
	status_label.offset_top = -114
	_style_label(status_label, 13, Color(0.78, 0.74, 0.64))
	ui.add_child(status_label)
	journal_label = Label.new()
	journal_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	journal_label.offset_left = -640
	journal_label.offset_right = -24
	journal_label.offset_top = -92
	journal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(journal_label, 12, Color(0.70, 0.66, 0.56))
	ui.add_child(journal_label)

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
	if c is RichTextLabel:
		(c as RichTextLabel).add_theme_color_override("default_color", color)
		(c as RichTextLabel).add_theme_color_override("normal_font_color", color)

func _refresh_ui() -> void:
	for nid in node_buttons:
		var b := node_buttons[nid] as Button
		var node := _node(str(nid))
		var lock := _locked(node)
		b.disabled = lock
		b.text = "%d  %s%s" % [int(node.get("order", 0)), str(node.get("title", "")),
			"  [锁]" if lock else ("" if str(node.get("status", "")) != "background" else "  ·背景")]
	if status_label != null:
		status_label.text = "模式：%s ｜ 门禁：%s ｜ 判断 %d" % [
			"战役观察" if mode == "observe" else "会议室",
			"已揭示" if revealed else ("已判断待揭示" if judgment_done else "未判断（3/14 后锁定）"),
			journal.size()]
	if journal_label != null:
		journal_label.text = "当前进度：%s ｜ 观察时间轴：%s" % [
			str(int(room.get("current_beat")) + 1) if room != null else "—",
			("%.1f" % float(wm.get("time_sort"))) if (wm != null and mode == "observe") else "—"]

# ---------------------------------------------------------------- 判断 / 揭示 / 导出

func _on_judgment(rec: Dictionary) -> void:
	judgment_done = true
	journal.append(rec)
	room.call("configure_nodes", nodes, revealed)
	_refresh_ui()

func _on_reveal() -> void:
	revealed = true
	room.call("configure_nodes", nodes, revealed)
	_refresh_ui()
	LearningRecord.log_event("v13_reveal_unlocked", {"nodes": nodes.size()})

func _export_record() -> void:
	var path := LearningRecord.export_learning_result()
	room.call("set_status", "学习记录已导出：%s" % path)
	if status_label != null:
		status_label.text = "学习记录已导出：%s" % path
	LearningRecord.log_event("v13_experience_finished", {"nodes": nodes.size(), "revealed": revealed})
	print("[V13] export ", path)

# ---------------------------------------------------------------- XR 转发

func xr_pointer_select(from: Vector3, dir: Vector3) -> void:
	if mode == "room" and room != null and room.has_method("xr_pointer_select"):
		room.call("xr_pointer_select", from, dir)

func xr_pointer_hover(from: Vector3, dir: Vector3) -> void:
	if mode == "room" and room != null and room.has_method("xr_pointer_hover"):
		room.call("xr_pointer_hover", from, dir)

func xr_back() -> void:
	if mode == "observe":
		_return_to_room()

# ---------------------------------------------------------------- 房间多角度走查

func _run_roomshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	var cam: Camera3D = room.get_node("PreviewCamera") as Camera3D
	# 正面
	cam.position = Vector3(0, 1.55, -0.20)
	cam.look_at(Vector3(0, 1.05, -1.40), Vector3.UP)
	await _shot(dir + "/room_01_front.png")
	# 左转 90（堂屋中心看左墙）
	cam.position = Vector3(0, 1.50, -1.30)
	cam.look_at(Vector3(-2.70, 1.25, -1.30), Vector3.UP)
	await _shot(dir + "/room_02_left90.png")
	# 右转 90
	cam.position = Vector3(0, 1.50, -1.30)
	cam.look_at(Vector3(2.70, 1.25, -1.30), Vector3.UP)
	await _shot(dir + "/room_03_right90.png")
	# 后方 180（朝门/院坝）
	cam.position = Vector3(0, 1.50, -0.60)
	cam.look_at(Vector3(0, 1.30, 2.60), Vector3.UP)
	await _shot(dir + "/room_04_back.png")
	# 抬头看屋顶
	cam.position = Vector3(0, 1.50, -1.30)
	cam.look_at(Vector3(0, 3.10, -1.30), Vector3.UP)
	await _shot(dir + "/room_05_roof.png")
	# 低视角看墙脚/地板
	cam.position = Vector3(0, 0.85, 0.9)
	cam.look_at(Vector3(0, 1.2, -2.4), Vector3.UP)
	await _shot(dir + "/room_06_low.png")
	# 室外俯瞰（证明建筑体量）
	cam.position = Vector3(4.2, 5.2, 4.6)
	cam.look_at(Vector3(0, 1.4, -1.3), Vector3.UP)
	await _shot(dir + "/room_07_outside.png")
	# 靠近沙盘
	cam.position = Vector3(0.0, 1.30, -0.10)
	cam.look_at(Vector3(0.0, 1.02, -1.35), Vector3.UP)
	await _shot(dir + "/room_08_sandbox_close.png")
	get_tree().quit(0)

# ---------------------------------------------------------------- 房间空间走查录像

var _rt := false
var _rt_frame := 0
var _rt_cam: Camera3D
var _rt_target_pos := Vector3.ZERO
var _rt_target_look := Vector3.ZERO

func _setup_roomtour() -> void:
	await get_tree().process_frame
	_rt = true
	_rt_cam = room.get_node("PreviewCamera") as Camera3D
	_rt_target_pos = Vector3(0, 1.55, -0.20)
	_rt_target_look = Vector3(0, 1.05, -1.40)
	_rt_cam.position = _rt_target_pos
	_rt_cam.look_at(_rt_target_look, Vector3.UP)

func _process_roomtour() -> void:
	_rt_frame += 1
	var f := _rt_frame
	if f == 60:
		_rt_target_pos = Vector3(0, 1.50, -1.30); _rt_target_look = Vector3(-2.70, 1.25, -1.30)
	elif f == 220:
		_rt_target_pos = Vector3(0, 1.50, -1.30); _rt_target_look = Vector3(2.70, 1.25, -1.30)
	elif f == 380:
		_rt_target_pos = Vector3(0, 1.50, -0.60); _rt_target_look = Vector3(0, 1.30, 2.60)
	elif f == 540:
		_rt_target_pos = Vector3(0, 1.50, -1.30); _rt_target_look = Vector3(0, 3.10, -1.30)
	elif f == 660:
		_rt_target_pos = Vector3(0.0, 1.20, -0.05); _rt_target_look = Vector3(0.0, 1.02, -1.35)
	elif f == 780:
		_rt_target_pos = Vector3(-1.50, 1.15, -1.10); _rt_target_look = Vector3(-0.35, 0.95, -1.32)
	elif f == 900:
		_rt_target_pos = Vector3(0, 1.55, -0.20); _rt_target_look = Vector3(0, 1.05, -1.40)
	var t := 0.06
	_rt_cam.global_position = _rt_cam.global_position.lerp(_rt_target_pos, t)
	var look := _rt_cam.global_position + (-_rt_cam.global_transform.basis.z)
	look = look.lerp(_rt_target_look, t)
	_rt_cam.look_at(look, Vector3.UP)
	if f == 1020:
		get_tree().quit(0)

# ---------------------------------------------------------------- 人物截图/演示

func _run_figshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	var cam: Camera3D = room.get_node("PreviewCamera") as Camera3D
	var keep := cam.global_transform
	# 正面 3/4（毛泽东，桌右）
	cam.position = Vector3(1.30, 1.62, -0.85)
	cam.look_at(Vector3(2.30, 1.60, -1.30), Vector3.UP)
	await _shot(dir + "/fig_01_mao_three_quarter.png")
	# 帽徽特写
	cam.position = Vector3(2.02, 1.685, -1.08)
	cam.look_at(Vector3(2.30, 1.70, -1.30), Vector3.UP)
	await _shot(dir + "/fig_02_cap_star_closeup.png")
	# 侧面仍可识别（同一人）
	cam.position = Vector3(2.30, 1.60, -0.35)
	cam.look_at(Vector3(2.30, 1.55, -1.30), Vector3.UP)
	await _shot(dir + "/fig_03_mao_side.png")
	# 张闻天（无帽、眼镜、胸徽）
	cam.position = Vector3(-0.55, 1.62, -0.35)
	cam.look_at(Vector3(-1.50, 1.58, -2.25), Vector3.UP)
	await _shot(dir + "/fig_04_zhang_glasses.png")
	# 坐姿王稼祥
	cam.position = Vector3(0.55, 1.35, 0.10)
	cam.look_at(Vector3(-0.70, 1.05, -2.25), Vector3.UP)
	await _shot(dir + "/fig_05_wang_seated.png")
	cam.global_transform = keep
	room.call("set_beat", 3, true)
	await get_tree().quit(0)

var _fg_frame := 0
var _fg_cam: Camera3D
var _fg_keep: Transform3D

func _setup_fgdemo() -> void:
	await get_tree().process_frame
	_fg_cam = room.get_node("PreviewCamera") as Camera3D
	_fg_keep = _fg_cam.global_transform

func _process_fgdemo() -> void:
	if _fg_cam == null:
		return
	_fg_frame += 1
	var f := _fg_frame
	if f == 20:
		room.call("set_beat", 3, true)      # 毛泽东
		_fg_cam.position = Vector3(1.30, 1.62, -0.85)
		_fg_cam.look_at(Vector3(2.30, 1.60, -1.30), Vector3.UP)
	elif f == 20:
		pass
	if f > 60 and f < 150:
		# 缓慢环绕毛泽东（证明多角度可识别）
		var a := deg_to_rad(-30.0 + float(f - 60) * 0.45)
		_fg_cam.position = Vector3(2.30 + cos(a) * 1.05, 1.62, -1.30 + sin(a) * 1.05)
		_fg_cam.look_at(Vector3(2.30, 1.58, -1.30), Vector3.UP)
	if f == 155:
		room.call("set_beat", 4, true)      # 张闻天
		_fg_cam.position = Vector3(-0.55, 1.62, -0.35)
		_fg_cam.look_at(Vector3(-1.50, 1.58, -2.25), Vector3.UP)
	if f == 245:
		room.call("set_beat", 6, true)      # 周恩来
		_fg_cam.position = Vector3(-1.35, 1.62, -0.55)
		_fg_cam.look_at(Vector3(-2.30, 1.58, -1.30), Vector3.UP)
	if f == 330:
		room.call("set_beat", 3, true)
		_fg_cam.global_transform = _fg_keep
	if f == 400:
		get_tree().quit(0)

# ---------------------------------------------------------------- 自检

func _run_pkgcheck() -> void:
	await get_tree().process_frame
	var sb: TableSandbox = room.get("sandbox") as TableSandbox
	var ok := sb != null and sb.markers.size() >= 6 and nodes.size() == 7
	print("[PKGCHECK] mode=%s markers=%d nodes=%d ok=%s" % [mode, sb.markers.size() if sb else -1, nodes.size(), str(ok)])
	print("PKGCHECK_%s" % ("PASS" if ok else "FAIL"))
	await get_tree().process_frame
	get_tree().quit(0 if ok else 1)

func _run_e2e() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var checks := {}
	var fails: Array = []
	checks["default_room"] = mode == "room" and room != null and room.visible and (wm == null or not wm.visible)
	var sb: TableSandbox = room.get("sandbox") as TableSandbox
	checks["sandbox_markers"] = sb != null and sb.markers.size() >= 6
	room.call("set_beat", 3, true)
	var beat_before := int(room.get("current_beat"))
	room.call("_on_sandbox_location", "dagu_xinchang")
	await get_tree().process_frame
	checks["enter_observe"] = mode == "observe" and wm != null and wm.visible
	_return_to_room()
	await get_tree().process_frame
	checks["back_room"] = mode == "room" and room.visible and not wm.visible
	checks["beat_kept"] = int(room.get("current_beat")) == beat_before
	var nb: Button = room.get("node_buttons").get("N5_lubanchang") as Button
	checks["gate_locked"] = _locked(_node("N5_lubanchang")) and nb != null and nb.disabled
	room.call("set_beat", 4, true)
	room.set("pending_stance", "oppose")
	(room.get("ct_reason") as LineEdit).text = "反对进攻：滇军可能先到新场（GX-07），主力十二日才能集中（GX-10）。"
	(room.get("ct_missing") as LineEdit).text = "滇军到达时间"
	room.call("_submit_judgment")
	await get_tree().process_frame
	checks["judgment"] = judgment_done
	room.call("_reveal")
	await get_tree().process_frame
	checks["reveal_unlock"] = revealed and not _locked(_node("N5_lubanchang"))
	_on_node_requested("N6_sandu")
	await get_tree().process_frame
	checks["node_observe"] = mode == "observe" and active_node == "N6_sandu"
	_return_to_room()
	await get_tree().process_frame
	checks["back_after_node"] = mode == "room"
	_export_record()
	checks["export"] = true
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var res := "PASS" if fails.is_empty() else "FAIL"
	print("[E2E] ", checks)
	print("E2E_%s" % res)
	LearningRecord.log_event("v13_e2e", {"result": res, "checks": checks})
	await get_tree().process_frame
	get_tree().quit(0 if fails.is_empty() else 1)

# ---------------------------------------------------------------- 截图/演示

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(path)
	print("[V13SHOT] ", path)

func _run_hshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	await _shot(dir + "/v13_01_room_default.png")
	var cam: Camera3D = room.get_node("PreviewCamera") as Camera3D
	var keep := cam.global_transform
	# V15：45° 俯视
	cam.position = Vector3(1.05, 1.62, -0.05)
	cam.look_at(Vector3(0.0, 1.00, -1.35), Vector3.UP)
	await _shot(dir + "/v15_02_45deg.png")
	# V15：侧面近景（展示框体厚度、底座与桌面接触）
	cam.position = Vector3(-1.58, 1.02, -1.10)
	cam.look_at(Vector3(-0.35, 0.94, -1.32), Vector3.UP)
	await _shot(dir + "/v15_03_side_closeup.png")
	# V15：回到默认视角，桌上聚焦打鼓新场（不进入观察模式）
	cam.global_transform = keep
	var sb0: TableSandbox = room.get("sandbox") as TableSandbox
	if sb0 != null:
		sb0.focus_on("dagu_xinchang", 14.0)
	await _shot(dir + "/v15_04_focus_dagu_table.png")
	if sb0 != null:
		sb0.back_to_global()
	cam.position = Vector3(0.0, 1.26, -0.15)
	cam.look_at(Vector3(0.0, 0.82, -1.30), Vector3.UP)
	await _shot(dir + "/v13_02_sandbox_closeup.png")
	cam.global_transform = keep
	# 会议人物中景
	cam.position = Vector3(0.95, 1.50, 1.10)
	cam.look_at(Vector3(-0.20, 1.12, -1.42), Vector3.UP)
	await _shot(dir + "/v13_08_figures_mid.png")
	# 人物近景（帽徽特写：毛泽东座位在桌右，面朝桌心）
	cam.position = Vector3(1.12, 1.62, -0.70)
	cam.look_at(Vector3(2.30, 1.63, -1.30), Vector3.UP)
	await _shot(dir + "/v13_09_figure_mao_closeup.png")
	cam.position = Vector3(0.0, 1.30, -0.15)
	cam.look_at(Vector3(0.0, 0.82, -1.30), Vector3.UP)
	await _shot(dir + "/v13_10_sandbox_after_figures.png")
	cam.global_transform = keep
	room.call("set_beat", 3, true)
	await _shot(dir + "/v13_03_beat4_room.png")
	room.call("_show_evidence", "GX-04")
	await _shot(dir + "/v15_07_evidence_open.png")
	room.call("set_beat", 3, true)
	room.call("_on_sandbox_location", "dagu_xinchang")
	await get_tree().process_frame
	await _shot(dir + "/v13_04_observe_dagu.png")
	_return_to_room()
	await get_tree().process_frame
	await _shot(dir + "/v13_05_back_room.png")
	room.call("set_beat", 4, true)
	room.set("pending_stance", "oppose")
	(room.get("ct_reason") as LineEdit).text = "反对进攻：滇军可能先到新场（GX-07），主力十二日才能集中（GX-10）。"
	(room.get("ct_missing") as LineEdit).text = "滇军到达时间"
	room.call("_submit_judgment")
	await get_tree().process_frame
	await _shot(dir + "/v13_06_judgment_room.png")
	room.call("_reveal")
	await get_tree().process_frame
	await _shot(dir + "/v13_07_unlocked_room.png")
	# 历史路线 vs 学生推演 对照
	var sb2: TableSandbox = room.get("sandbox") as TableSandbox
	if sb2 != null:
		sb2.add_plan_point(sb2.global_position + Vector3(-0.28, 0.24, 0.10))
		sb2.add_plan_point(sb2.global_position + Vector3(0.10, 0.24, -0.12))
	await _shot(dir + "/v15_08_plan_vs_history.png")
	get_tree().quit(0)

var _demo := false
var _demo_frame := 0
var _demo_actions: Array = []
var _cursor: Control
var _cursor_pos := Vector2(800, 450)
var _cursor_target := Vector2(800, 450)

func _setup_hdemo() -> void:
	await get_tree().process_frame
	_demo = true
	_cursor = Control.new()
	_cursor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.draw.connect(func() -> void:
		_cursor.draw_circle(_cursor_pos, 8.0, Color(0.96, 0.80, 0.34, 0.95))
		_cursor.draw_arc(_cursor_pos, 13.0, 0, TAU, 24, Color(1, 0.92, 0.72, 0.8), 2.0))
	add_child(_cursor)
	_demo_actions = [
		{"frame": 40, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: room.call("set_beat", 3, true)},
		{"frame": 80, "pos": func() -> Vector2: return _panel_screen("PanelEvidence"),
			"act": func() -> void: room.call("_show_evidence", "GX-04")},
		{"frame": 140, "pos": func() -> Vector2: return _panel_screen("TableSandbox"),
			"act": func() -> void: room.call("_on_sandbox_location", "dagu_xinchang")},
		{"frame": 230, "pos": func() -> Vector2: return Vector2(120, 300),
			"act": func() -> void: _return_to_room()},
		{"frame": 320, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void:
				room.call("set_beat", 4, true)
				room.set("pending_stance", "oppose")
				(room.get("ct_reason") as LineEdit).text = "反对进攻：滇军可能先到新场（GX-07），主力十二日才能集中（GX-10）。"
				(room.get("ct_missing") as LineEdit).text = "滇军到达时间"},
		{"frame": 390, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: room.call("_submit_judgment")},
		{"frame": 460, "pos": func() -> Vector2: return _panel_screen("TableSandbox"),
			"act": func() -> void:
				var sb: TableSandbox = room.get("sandbox") as TableSandbox
				if sb != null:
					sb.add_plan_point(sb.global_position + Vector3(-0.25, 0.2, 0.12))
					sb.add_plan_point(sb.global_position + Vector3(0.22, 0.2, -0.10))},
		{"frame": 540, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: room.call("_reveal")},
		{"frame": 620, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: _on_node_requested("N6_sandu")},
		{"frame": 740, "pos": func() -> Vector2: return Vector2(120, 760),
			"act": func() -> void: _return_to_room()},
		{"frame": 820, "pos": func() -> Vector2: return _panel_screen("PanelControl"),
			"act": func() -> void: _export_record()},
	]
	_cursor_target = _panel_screen("PanelControl")

func _panel_screen(pname: String) -> Vector2:
	if room == null:
		return Vector2(800, 450)
	var p := room.get_node_or_null(pname) as Node3D
	if p == null:
		return Vector2(800, 450)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2(800, 450)
	return cam.unproject_position(p.global_position)

func _process(_delta: float) -> void:
	if _rt:
		_process_roomtour()
		return
	if _fg_cam != null:
		_process_fgdemo()
		return
	if not _demo:
		return
	_demo_frame += 1
	var next_pos := _cursor_target
	for a in _demo_actions:
		var act := a as Dictionary
		if int(act.get("frame", 0)) > _demo_frame:
			var pf: Callable = act.get("pos", Callable())
			if pf.is_valid():
				next_pos = pf.call()
			break
	_cursor_target = next_pos
	_cursor_pos = _cursor_pos.lerp(_cursor_target, 0.12)
	if _cursor != null:
		_cursor.queue_redraw()
	for a2 in _demo_actions:
		if int((a2 as Dictionary).get("frame", -1)) == _demo_frame:
			var af: Callable = a2.get("act", Callable())
			if af.is_valid():
				af.call()
	if _demo_frame == 900:
		get_tree().quit(0)