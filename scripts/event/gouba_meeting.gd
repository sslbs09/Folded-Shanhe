extends Node3D
## gouba_meeting.gd —— V09 §五：苟坝会议可交互场景（教学重建）。
##
## 诚实边界：会址建筑尺寸/室内陈设/人物站位缺少可靠依据——整体标注"教学重建"；
## 人物为轻量 3D 占位 + 身份卡；观点卡一律"有出处的观点概述"，不虚构逐字对话；
## GX-11 转述引语以"党史文章转述引语"类型标识显示。
## 阶段：S1 会前形势 → S2 情报 → S3 观点 → S4 史料 → S5 学生判断 → S6 实际决策 → S7 返回地图。
## 记录：gouba_stage_viewed / gouba_viewpoint_viewed / gouba_source_viewed / gouba_judgment / gouba_review
##      （LearningRecord 追加式字段 gouba_walkthrough，不改 V05/V07 定义）

const GOUBA_JSON := "res://data/prototype/gouba_meeting.json"

var data: Dictionary = {}
var world_map: Node3D = null
var ui_root: CanvasLayer
var stage_panel: PanelContainer
var stage_text: RichTextLabel
var stage_label: Label
var judgment_edit: TextEdit
var submit_btn: Button
var back_btn: Button
var figures := {}          # viewpoint_id -> Node3D
var current_stage := "S1"
var judgment_texts := {}   # 去重

func _ready() -> void:
	var f := FileAccess.open(GOUBA_JSON, FileAccess.READ)
	if f != null:
		var v: Variant = JSON.parse_string(f.get_as_text())
		if v is Dictionary:
			data = v

func enter(wmap: Node3D) -> void:
	world_map = wmap
	visible = true
	if ui_root == null:
		_build_site()
		_build_ui()
	set_stage("S1")

func exit() -> void:
	visible = false

# ---------------------------------------------------------------- 3D 教学重建场景

func _build_site() -> void:
	if world_map == null:
		return
	var geo: GeoMap = world_map.get("geo")
	var hcb: Callable = Callable(world_map, "_height_km")
	var root := Node3D.new()
	root.name = "GoubaSite"
	add_child(root)
	# 会址示意建筑（无可靠尺寸依据→"教学重建"标牌）
	var base := geo.lonlat_to_local(106.5649, 27.6524, hcb)
	var house := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.9, 0.35, 0.6)   # 示意尺度（非实测）
	house.mesh = bm
	house.position = base + Vector3(0, 0.18, 0)
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.55, 0.42, 0.30)
	hm.roughness = 1.0
	house.material_override = hm
	root.add_child(house)
	var sign := Label3D.new()
	sign.text = "苟坝会议会址——教学重建（建筑/陈设/站位无可靠依据，示意）"
	if Fonts.get_font() != null:
		sign.font = Fonts.get_font()
	sign.font_size = 30
	sign.pixel_size = 0.0012
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.position = base + Vector3(0, 0.75, 0)
	sign.modulate = Color(0.92, 0.80, 0.55)
	root.add_child(sign)
	# 会议桌与占位人物（站位为教学示意）
	var seats := [
		{"vp": "VP-M", "person": "毛泽东", "dx": 0.0, "dz": 0.5},
		{"vp": "VP-E", "person": "周恩来", "dx": 0.45, "dz": 0.3},
		{"vp": "VP-Z", "person": "张闻天", "dx": 0.5, "dz": -0.15},
		{"vp": "VP-N1", "person": "朱德", "dx": 0.0, "dz": -0.5},
		{"vp": "VP-N2", "person": "王稼祥", "dx": -0.45, "dz": -0.3},
		{"vp": "VP-L", "person": "林彪·聂荣臻（建议电，在平正干溪）", "dx": -0.5, "dz": 0.15},
	]
	for s in seats:
		var p := base + Vector3(float(s["dx"]), 0.0, float(s["dz"]))
		var fig := Node3D.new()
		fig.name = "Fig_" + str(s["vp"])
		fig.position = p
		root.add_child(fig)
		var body := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.055
		cap.height = 0.34
		body.mesh = cap
		body.position.y = 0.17
		var fm := StandardMaterial3D.new()
		fm.albedo_color = Color(0.50, 0.44, 0.38)
		fm.roughness = 1.0
		body.material_override = fm
		fig.add_child(body)
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.05
		sm.height = 0.1
		head.mesh = sm
		head.position.y = 0.40
		head.material_override = fm
		fig.add_child(head)
		var area := Area3D.new()
		area.collision_layer = 2
		area.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.14
		cyl.height = 0.6
		cs.shape = cyl
		cs.position.y = 0.3
		area.add_child(cs)
		area.set_meta("viewpoint_id", str(s["vp"]))
		fig.add_child(area)
		var lb := Label3D.new()
		lb.text = str(s["person"])
		if Fonts.get_font() != null:
			lb.font = Fonts.get_font()
		lb.font_size = 22
		lb.pixel_size = 0.0009
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.no_depth_test = true
		lb.position.y = 0.58
		lb.modulate = Color(0.9, 0.85, 0.72)
		fig.add_child(lb)
		figures[str(s["vp"])] = fig

# ---------------------------------------------------------------- UI 与阶段

func _build_ui() -> void:
	ui_root = CanvasLayer.new()
	add_child(ui_root)
	stage_label = Label.new()
	stage_label.text = ""
	if Fonts.get_font() != null:
		stage_label.add_theme_font_override("font", Fonts.get_font())
	stage_label.add_theme_font_size_override("font_size", 20)
	stage_label.position = Vector2(24, 14)
	ui_root.add_child(stage_label)
	stage_panel = PanelContainer.new()
	stage_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	stage_panel.offset_left = -430
	stage_panel.offset_right = -16
	stage_panel.offset_top = 70
	stage_panel.offset_bottom = -130
	ui_root.add_child(stage_panel)
	var vb := VBoxContainer.new()
	stage_panel.add_child(vb)
	stage_text = RichTextLabel.new()
	if Fonts.get_font() != null:
		stage_text.add_theme_font_override("normal_font", Fonts.get_font())
		stage_text.add_theme_font_override("bold_font", Fonts.get_font())
	stage_text.bbcode_enabled = true
	stage_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(stage_text)
	var nav := HBoxContainer.new()
	vb.add_child(nav)
	for sid in ["S1", "S2", "S3", "S4", "S5", "S6", "S7"]:
		var b := Button.new()
		b.text = sid
		if Fonts.get_font() != null:
			b.add_theme_font_override("font", Fonts.get_font())
		var s: String = sid
		b.pressed.connect(func() -> void: set_stage(s))
		nav.add_child(b)
	# 判断输入区（S5）
	judgment_edit = TextEdit.new()
	judgment_edit.placeholder_text = "在此写出你的判断与理由，可引用史料编号（如 GX-07）…"
	if Fonts.get_font() != null:
		judgment_edit.add_theme_font_override("font", Fonts.get_font())
	judgment_edit.custom_minimum_size = Vector2(0, 90)
	vb.add_child(judgment_edit)
	var submit := Button.new()
	submit.text = "提交判断（不预判对错）"
	if Fonts.get_font() != null:
		submit.add_theme_font_override("font", Fonts.get_font())
	submit.pressed.connect(func() -> void: submit_judgment(judgment_edit.text))
	vb.add_child(submit)
	submit_btn = submit
	# 复盘提交区（S7 返回前）
	var review_edit := TextEdit.new()
	review_edit.placeholder_text = "复盘：根据当时可获得的证据，说明核心分歧，并分析为什么需要重新评估既定军事计划（引用 GX-xx）…"
	if Fonts.get_font() != null:
		review_edit.add_theme_font_override("font", Fonts.get_font())
	review_edit.custom_minimum_size = Vector2(0, 80)
	vb.add_child(review_edit)
	var rbtn := Button.new()
	rbtn.text = "提交复盘并入导出"
	if Fonts.get_font() != null:
		rbtn.add_theme_font_override("font", Fonts.get_font())
	rbtn.pressed.connect(func() -> void:
		var r: Dictionary = submit_review(review_edit.text)
		if bool(r.get("ok", false)):
			review_edit.editable = false
			rbtn.disabled = true)
	vb.add_child(rbtn)
	var back := Button.new()
	back.text = "返回战役地图（时间继续推进）"
	if Fonts.get_font() != null:
		back.add_theme_font_override("font", Fonts.get_font())
	back.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	back.position = Vector2(20, -60)
	back.pressed.connect(func() -> void:
		if world_map != null:
			world_map.call("exit_meeting"))
	ui_root.add_child(back)
	back_btn = back

var _stage_titles := {
	"S1": "一、会前军事形势（3月上旬）",
	"S2": "二、当时能够获得的情报",
	"S3": "三、人物观点（有出处的观点概述，非逐字对白）",
	"S4": "四、关键史料（点击人物/条目查看）",
	"S5": "五、你的判断（先于史实作答，系统不判对错）",
	"S6": "六、历史上实际形成的决策",
	"S7": "七、复盘与返回地图",
}

func set_stage(sid: String) -> void:
	current_stage = sid
	LearningRecord.log_event("gouba_stage_viewed", {"stage": sid})
	stage_label.text = str(_stage_titles.get(sid, sid))
	var txt := ""
	match sid:
		"S1":
			txt = "[b]遵义战役（2月底—3月初）[/b]后，红军重创中央军两个师、黔军8个团；蒋介石各纵队重新逼近。\n\n[color=#9ab8cc]国民党军（可追溯）[/color]：周浑元纵队进至仁怀鲁班场—坛厂一带构筑碉堡（GX-03）。\n\n[color=#cc9a9a]红军[/color]：3月4日中革军委在遵义城“特设前敌司令部，委托朱德同志为司令员，毛泽东同志为政治委员”（GX-02）。3月10日1时，红一军团在平正、干溪一线建议进攻打鼓新场（GX-04）。"
		"S2":
			txt = "当时军委已知的敌情（证据即指令文本）：\n\n“滇军鲁旅已到黔西，十二号可到新场，安龚两旅则跟进。”（3月11日军委指令原文，GX-07）\n\n打鼓新场驻有黔军（林聂建议电“歼灭驻扎在那里的黔军”，GX-04）。\n\n[color=#9a8f6f]说明：红军对国民党军部署的获知渠道（侦察/二局）为后世研究概括，条目内已标注。[/color]"
		"S3":
			txt = "点击场景中的占位人物查看观点卡。\n\n[color=#9a8f6f]类型标识：观点卡=有出处的观点概述；“党史文章转述引语”会显式标注。不制作人物逐字对白。[/color]"
		"S4":
			txt = "[b]GX-01[/b] 会议时间地点（3月10—12日，苟坝“新房子”，20多人）\n[b]GX-04[/b] 3月10日1时林聂建议电（引句）\n[b]GX-07[/b] 3月11日凌晨1时半《关于我军不进攻新场的指令》（引文，原件藏中央档案馆）\n[b]GX-08[/b] 3月12日三人军事小组\n[b]GX-09[/b] 毛泽东1959年回忆引语\n[b]GX-13[/b] 鲁班场战斗（后世战史概括）\n\n[color=#9a8f6f]完整出处见数据文件 gouba_meeting.json 与交接证据表。[/color]"
		"S5":
			txt = "问题：%s\n\n（先作答再看 S6；系统不判对错，只记录原文与引用。）" % str(data.get("review_task", {}).get("question", ""))
		"S6":
			txt = "[b]实际决策链[/b]\n\n1) 3月10日会议表决：进攻意见通过，毛泽东前敌政委职务被表决掉（GX-05）。\n\n2) 深夜马灯：毛泽东找周恩来力陈己见；次日周恩来提议续会，一致同意放弃进攻（GX-06）。\n\n3) [b]3月11日凌晨1时半[/b]，中革军委以朱德名义下达《关于我军不进攻新场的指令》（GX-07）——对既定计划的正式修正。\n\n4) [b]3月12日[/b]，张闻天主持政治局会议，一致通过毛泽东、周恩来、王稼祥三人小组（新“三人团”）全权指挥军事（GX-08）。\n\n[color=#9a8f6f]“当时可知”= 会议进程与指令文本；“后世确认”= 毛泽东判断被随后的战局发展证明正确（GX-14）。[/color]"
		"S7":
			txt = "在下方提交复盘（需引用 GX-xx），然后点击左下角“返回战役地图”——时间轴将继续推进到 3月15—17日（鲁班场→三渡赤水），观察该决策与后续行动的关系。"
	stage_text.text = txt
	if sid == "S5" and judgment_edit != null:
		judgment_edit.grab_focus()

func _viewpoint_by_id(vpid: String) -> Dictionary:
	var vp := vpid
	if vp == "VP-N1" or vp == "VP-N2":
		vp = "VP-N"   # 朱德/王稼祥归入"与会多数"集体观点卡
	for v in data.get("viewpoints", []):
		if str(v.get("id", "")) == vp:
			return v
	return {}

func show_viewpoint(vpid: String) -> void:
	var v := _viewpoint_by_id(vpid)
	if v.is_empty():
		return
	LearningRecord.log_event("gouba_viewpoint_viewed", {"viewpoint": str(v.get("id", ""))})
	var txt := "[b]%s[/b]（%s）\n[color=#c8b88a]身份：%s[/color]\n\n%s\n\n[color=#9a8f6f]依据：%s ｜ 确定性：%s[/color]" % [
		str(v.get("person", "")), str(v.get("stance", "")), str(v.get("identity", "")),
		str(v.get("summary", "")), str(v.get("refs", [])), str(v.get("certainty", ""))]
	stage_text.text = txt
	set_stage("S3")
	# set_stage 会重写文本，需在其后再次写入观点内容
	stage_text.text = txt

func show_evidence(eid: String) -> void:
	for e in data.get("evidence_items", []):
		if str(e.get("id", "")) == eid:
			LearningRecord.log_event("gouba_source_viewed", {"source": eid, "gx": str(e.get("gx", ""))})
			stage_text.text = "[b]%s[/b]（%s ｜ %s）\n\n%s\n\n[color=#9a8f6f]出处：%s ｜ %s[/color]" % [
				str(e.get("label", "")), str(e.get("grade", "")), str(e.get("gx", "")),
				str(e.get("text", "")), str(e.get("ref", "")), str(e.get("url", ""))]
			return

func _extract_cites(text: String) -> Array:
	var rg := RegEx.new()
	rg.compile("GX-\\d+")
	var out := []
	for m in rg.search_all(text):
		out.append(m.get_string())
	return out

# ---------------------------------------------------------------- 公共 API（测试与 UI 共用）

func submit_judgment(text: String) -> Dictionary:
	var t := str(text).strip_edges()
	if t.length() < 15:
		return {"ok": false, "error": "too_short"}
	if judgment_texts.has(t):
		return {"ok": false, "error": "duplicate"}
	judgment_texts[t] = true
	LearningRecord.log_event("gouba_judgment", {"text": t, "chars": t.length(), "refs_cited": _extract_cites(t)})
	return {"ok": true, "refs_cited": _extract_cites(t)}

func submit_review(text: String) -> Dictionary:
	var t := str(text).strip_edges()
	var need := int(data.get("review_task", {}).get("min_length", 30))
	if t.length() < need:
		return {"ok": false, "error": "too_short"}
	LearningRecord.log_event("gouba_review", {"text": t, "chars": t.length(), "refs_cited": _extract_cites(t)})
	return {"ok": true, "refs_cited": _extract_cites(t)}

func get_state() -> Dictionary:
	var vps: Array = data.get("viewpoints", [])
	var evs: Array = data.get("evidence_items", [])
	var ev_ok := 0
	for e in evs:
		if str(e.get("grade", "")) != "" and str(e.get("ref", "")) != "" and str(e.get("url", "")) != "":
			ev_ok += 1
	return {
		"viewpoint_count": vps.size(),
		"evidence_count": evs.size(),
		"evidence_ok": ev_ok,
		"current_stage": current_stage,
		"judgment_count": judgment_texts.size(),
	}

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and visible:
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		var from := cam.project_ray_origin(event.position)
		var dir := cam.project_ray_normal(event.position)
		var prm := PhysicsRayQueryParameters3D.create(from, from + dir * 60.0, 2)
		prm.collide_with_areas = true
		prm.collide_with_bodies = false
		prm.exclude = _map_area_rids()   # 排除沙盘标记（与人物同位时会挡住拾取）
		var h := get_world_3d().direct_space_state.intersect_ray(prm)
		if h.has("collider"):
			var n := h["collider"] as Node
			if n.has_meta("viewpoint_id"):
				show_viewpoint(str(n.get_meta("viewpoint_id")))

## 收集世界地图地点/行动标记 Area 的 RID 作为拾取排除表
func _map_area_rids() -> Array:
	var out := []
	if world_map == null:
		return out
	for src in [world_map.get("location_nodes"), world_map.get("action_nodes")]:
		if src == null:
			continue
		for k in src:
			var node := src.get(k) as Node3D
			if node == null:
				continue
			for c in node.get_children():
				if c is Area3D:
					out.append((c as Area3D).get_rid())
	return out