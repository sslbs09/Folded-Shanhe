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
var stage_nav_root: HBoxContainer
var beat_nav_root: HBoxContainer
var _situation_btn: Button
var _beat_prev: Button
var _beat_next: Button
var figures := {}          # viewpoint_id -> Node3D
var current_stage := "S1"
var judgment_texts := {}   # 去重
var current_beat := -1     # V10 Beat 播放器（-1=未进入叙事）
var _resumed := false      # 地图往返后恢复 Beat 进度（§六）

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
	if _resumed:
		_resumed = false
		# §六：返回会议保留原互动进度（Beat/阶段不重置）
		if current_beat >= 0:
			set_beat(current_beat)
		else:
			set_stage(current_stage)
	else:
		set_stage("S1")

func exit() -> void:
	visible = false
	_resumed = true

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
	# V10 §四：可辨识人物（figures_v10 数据驱动，程序化教学重建）
	var seats := [
		{"vp": "VP-M", "dx": 0.0, "dz": 0.52},
		{"vp": "VP-E", "dx": 0.46, "dz": 0.30},
		{"vp": "VP-Z", "dx": 0.50, "dz": -0.16},
		{"vp": "VP-N1", "dx": 0.0, "dz": -0.52},
		{"vp": "VP-N2", "dx": -0.46, "dz": -0.30},
		{"vp": "VP-N3", "dx": -0.50, "dz": 0.16},
	]
	var figs: Dictionary = data.get("figures_v10", {})
	for s2 in seats:
		var vp: String = s2["vp"]
		var cfg: Dictionary = figs.get(vp, {})
		if cfg.is_empty():
			continue
		var p := base + Vector3(float(s2["dx"]), 0.0, float(s2["dz"]))
		var fig := FigureV10.build(cfg)
		fig.name = "Fig_" + vp
		fig.position = p
		root.add_child(fig)
		var area := Area3D.new()
		area.collision_layer = 2
		area.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.18
		cyl.height = 0.85
		cs.shape = cyl
		cs.position.y = 0.42
		area.add_child(cs)
		area.set_meta("viewpoint_id", vp)
		fig.add_child(area)
		figures[vp] = fig
	# 林聂空位：椅子+电报纸道具（人不在场——3/10 1时电报自平正干溪）
	var empty := base + Vector3(-0.5, 0.0, 0.15)
	var chair := MeshInstance3D.new()
	var cb := BoxMesh.new()
	cb.size = Vector3(0.26, 0.34, 0.24)
	chair.mesh = cb
	chair.position = empty + Vector3(0, 0.17, 0)
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.5, 0.4, 0.3)
	chair.material_override = cm
	root.add_child(chair)
	var paper := MeshInstance3D.new()
	var pb := BoxMesh.new()
	pb.size = Vector3(0.14, 0.012, 0.1)
	paper.mesh = pb
	paper.position = empty + Vector3(0, 0.36, 0)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.85, 0.8, 0.68)
	paper.material_override = pm
	root.add_child(paper)
	var elb := Label3D.new()
	elb.text = "空位：林彪·聂荣臻（3/10 1时建议电自平正干溪）"
	if Fonts.get_font() != null:
		elb.font = Fonts.get_font()
	elb.font_size = 18
	elb.pixel_size = 0.0009
	elb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	elb.no_depth_test = true
	elb.position = empty + Vector3(0, 0.55, 0)
	elb.modulate = Color(0.75, 0.7, 0.6)
	root.add_child(elb)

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
	stage_nav_root = nav
	for sid in ["S1", "S2", "S3", "S4", "S5", "S6", "S7"]:
		var b := Button.new()
		b.text = sid
		if Fonts.get_font() != null:
			b.add_theme_font_override("font", Fonts.get_font())
		var s: String = sid
		b.pressed.connect(func() -> void: set_stage(s))
		nav.add_child(b)
	# V10 Beat 导航（默认隐藏；set_beat 时显示）
	beat_nav_root = HBoxContainer.new()
	beat_nav_root.visible = false
	vb.add_child(beat_nav_root)
	var bprev := Button.new()
	bprev.text = "◀ 上一步"
	if Fonts.get_font() != null:
		bprev.add_theme_font_override("font", Fonts.get_font())
	bprev.pressed.connect(func() -> void: set_beat(maxi(0, current_beat - 1)))
	beat_nav_root.add_child(bprev)
	_beat_prev = bprev
	var bnext := Button.new()
	bnext.text = "下一步 ▶"
	if Fonts.get_font() != null:
		bnext.add_theme_font_override("font", Fonts.get_font())
	bnext.pressed.connect(func() -> void: set_beat(mini(current_beat + 1, data.get("beats", []).size() - 1)))
	beat_nav_root.add_child(bnext)
	_beat_next = bnext
	var bsit := Button.new()
	bsit.text = "查看当时战役态势（保留进度）"
	if Fonts.get_font() != null:
		bsit.add_theme_font_override("font", Fonts.get_font())
	bsit.pressed.connect(_open_situation)
	beat_nav_root.add_child(bsit)
	_situation_btn = bsit
	_situation_btn.visible = false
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
	if beat_nav_root != null:
		beat_nav_root.visible = false
	if stage_nav_root != null:
		stage_nav_root.visible = true
	if _situation_btn != null:
		_situation_btn.visible = false
	LearningRecord.log_event("gouba_stage_viewed", {"stage": sid})
	stage_label.text = str(_stage_titles.get(sid, sid))
	var txt := ""
	match sid:
		"S1":
			txt = "[b]遵义战役（2月底—3月初）[/b]后，红军重创中央军两个师、黔军8个团；蒋介石各纵队重新逼近。\n\n[color=#9ab8cc]国民党军（可追溯）[/color]：周浑元纵队进至仁怀鲁班场—坛厂一带构筑碉堡（GX-03）。\n\n[color=#cc9a9a]红军[/color]：3月4日中革军委在遵义城“特设前敌司令部，委托朱德同志为司令员，毛泽东同志为政治委员”（GX-02）。3月10日1时，红一军团在平正、干溪一线建议进攻打鼓新场（GX-04）。"
		"S2":
			txt = "[b]当时可获得的情报[/b]\n“滇军鲁旅已到黔西，十二号可到新场，安龚两旅则跟进。”（3/11 军委指令原文，GX-07）；打鼓新场驻有黔军（GX-04）。\n\n[b]尚未取得的信息[/b]\n国民党军各纵队的完整部署与准确位置（获知渠道为后世概括，未逐字核实）；敌方对红军动向的实时判断。\n\n[b]后世才确认的事实[/b]\n毛泽东判断随后被战局证明正确（GX-14）；周浑元、吴奇伟、孙渡的全部部署（GX-19，后世考证）。\n\n[color=#9a8f6f]本面板按“当时可知/尚未取得/后世确认”三层显式区分——不用完整战役图替代历史人物的有限视野（§六）。[/color]"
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

## V10 §五：Beat 播放器（数据驱动；话语类型徽标 A直接引语/B概述/C教学改编）
func set_beat(i: int) -> void:
	var beats: Array = data.get("beats", [])
	if i < 0 or i >= beats.size():
		return
	current_beat = i
	current_stage = "BEATS"
	var b: Dictionary = beats[i]
	LearningRecord.log_event("gouba_beat_viewed", {"beat": str(b.get("id", "")), "order": i + 1})
	stage_label.text = "节拍 %d/%d ｜ %s ｜ %s" % [i + 1, beats.size(), str(b.get("time_label", "")), str(b.get("title", ""))]
	var txt := "[b]%s[/b]
[color=#c8b88a]%s[/color]

" % [str(b.get("title", "")), str(b.get("question", ""))]
	for ln in b.get("lines", []):
		var t := str(ln.get("type", "B"))
		var badge := ""
		match t:
			"A": badge = "[color=#7fb0d8]〔直接历史引语〕[/color]"
			"B": badge = "[color=#c8b88a]〔史料概述〕[/color]"
			"C": badge = "[color=#d87f5f]〔教学改编·非史实原话〕[/color]"
		var who := str(ln.get("person", ""))
		txt += "%s %s
%s
[color=#8f8468]依据：%s[/color]

" % [badge, who, str(ln.get("text", "")), str(ln.get("ref", ""))]
	if str(b.get("note", "")) != "":
		txt += "[color=#b06a4a]%s[/color]
" % str(b.get("note", ""))
	txt += "[color=#8f8468]人物：" + _who_names(b) + " ｜ 证据：" + _evidence_names(b) + "[/color]"
	stage_text.text = txt
	_ensure_beat_nav()
	_focus_speaker(b)
	if str(b.get("interaction", "")) == "view_map_situation":
		_situation_btn.visible = true
	else:
		_situation_btn.visible = false
	for vid in b.get("who", []):
		LearningRecord.log_event("gouba_claim_viewed", {"viewpoint": str(vid), "beat": str(b.get("id", ""))})

func _who_names(b: Dictionary) -> String:
	var names := []
	for v in data.get("viewpoints", []):
		if str(v.get("id", "")) in (b.get("who", []) as Array):
			names.append(str(v.get("person", "")))
	return "、".join(names)

func _evidence_names(b: Dictionary) -> String:
	var names := []
	for e in b.get("evidence", []):
		names.append(str(e))
	return "、".join(names)

func _focus_speaker(b: Dictionary) -> void:
	# 发言光环 + 众人注视 + 镜头聚焦（§九 镜头语言）
	var who: Array = b.get("who", [])
	var focus_pos := Vector3.ZERO
	var has_focus := false
	for vid in figures:
		var speaking: bool = vid in who and who.size() > 0 and str(who[0]) == vid
		FigureV10.set_speaking(figures[vid] as Node3D, speaking)
	if who.size() > 0 and figures.has(str(who[0])):
		var sp := figures[str(who[0])] as Node3D
		focus_pos = sp.global_position
		has_focus = true
	elif figures.size() > 0:
		var first: String = str(figures.keys()[0])
		focus_pos = (figures[first] as Node3D).global_position
		has_focus = true
	if has_focus:
		for vid in figures:
			FigureV10.gaze_at(figures[vid] as Node3D, focus_pos)
		if world_map != null:
			world_map.call("_goto", focus_pos + Vector3(0, 0.3, 0), 2.6, 0.5, 2.4)

func _ensure_beat_nav() -> void:
	if beat_nav_root != null:
		beat_nav_root.visible = true
	if stage_nav_root != null:
		stage_nav_root.visible = false   # Beat 模式隐藏 S1-S7 导航，避免双系统混淆

## §六：切换到战役沙盘（保留 Beat 进度——exit/enter 走 _resumed 恢复）
func _open_situation() -> void:
	if world_map != null:
		world_map.call("exit_meeting")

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
		"beat_count": data.get("beats", []).size(),
		"current_beat": current_beat,
		"claim_total": _claim_total(),
		"figures": figures.size(),
		"resumed": _resumed,
	}

func _claim_total() -> int:
	var n := 0
	for v in data.get("viewpoints", []):
		n += (v.get("claims", []) as Array).size()
	return n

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