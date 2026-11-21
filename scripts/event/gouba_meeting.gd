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
var review_edit: TextEdit
var review_btn: Button
var stage_nav_root: HBoxContainer
var beat_nav_root: HBoxContainer
var overlay_panel: PanelContainer
var overlay_text: RichTextLabel
var overlay_close_btn: Button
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
	if ui_root != null:
		ui_root.visible = true   # V10.1：CanvasLayer 不随 Node3D.visible 隐藏，进出会议需显式控制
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
	if ui_root != null:
		ui_root.visible = false   # V10.1：返回地图不残留会议面板（CanvasLayer 独立于 Node3D 可见性）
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
	var base: Vector3 = geo.lonlat_to_local(106.5649, 27.6524, hcb)
	# V10.1 §三：会址台基——足迹覆盖堂屋范围（±0.6×-0.65）采样限幅，台面不超过会址点+0.75；
	# 台面须高于北侧坡地（谷壁在此快速抬升），否则地形从堂屋后部穿透地板。
	# 四周石砌堡坎裙墙嵌入坡体（谷侧呈石基、坡侧没入山体），随黔北山地坡地民居做法。
	var pt := -1.0e9
	for fp in [Vector2(-0.6, -0.65), Vector2(0.6, -0.65), Vector2(-0.6, 0.0), Vector2(0.6, 0.0), Vector2(-0.3, 0.5), Vector2(0.3, 0.5), Vector2(0.0, 0.0)]:
		var ll: Vector2 = geo.local_to_lonlat(base + Vector3(fp.x, 0.0, fp.y))
		var hh: float = float(hcb.call(ll.x, ll.y))
		if hh > pt:
			pt = hh
	pt = minf(pt + 0.012, base.y + 0.75)
	var slab_t := 0.85
	print("[SITE] 会址台基：台面 pt=%.2f（site_base y=%.2f，厚 %.2f）" % [pt, base.y, slab_t])
	var slab := _mbox(Vector3(1.7, slab_t, 1.4), Color(0.52, 0.50, 0.47))
	slab.name = "Yard"
	slab.position = Vector3(base.x, pt - slab_t * 0.5, base.z - 0.05)
	root.add_child(slab)
	root.set_meta("yard_top", pt)
	# 石砌堡坎裙墙（四面，顶与台面平，向下 0.9——坡侧没入地形，谷侧呈石基）
	for sk in [Vector2(0.0, -0.775), Vector2(0.0, 0.675), Vector2(-0.875, -0.05), Vector2(0.875, -0.05)]:
		var along_x: bool = sk.y == -0.05
		var skirt := _mbox(Vector3(0.06 if along_x else 1.8, 0.9, 1.5 if along_x else 0.06), Color(0.46, 0.44, 0.41))
		skirt.position = Vector3(base.x + sk.x, pt - 0.45, base.z + sk.y)
		root.add_child(skirt)
	# 黔北民居堂屋（教学重建）：穿斗式木构+半高板壁+白灰墙+双坡小青瓦+敞前廊（剖切式教学视面）
	var hall := Node3D.new()
	hall.name = "Hall"
	hall.position = Vector3(base.x, pt, base.z)
	root.add_child(hall)
	var floor := _mbox(Vector3(1.2, 0.03, 0.68), Color(0.47, 0.36, 0.25))
	floor.position = Vector3(0, 0.015, -0.30)
	hall.add_child(floor)
	for cx in [-0.54, 0.0, 0.54]:
		for cz in [-0.58, -0.02]:
			var col := _mcyl(0.022, 0.50, Color(0.30, 0.23, 0.16))
			col.position = Vector3(float(cx), 0.25, float(cz))
			hall.add_child(col)
	# 墙体：下段木板壁（木色）+ 上段白灰墙（黔北民居特征），背面+两侧；正面敞开供教学观察。
	# 竖向以站立人物 0.48 单位为参照：墙顶 0.40、檐口 0.44、屋脊 0.72（人物不穿屋面）
	var wall_low := Color(0.52, 0.42, 0.30)
	var wall_white := Color(0.86, 0.84, 0.78)
	var bw := _mbox(Vector3(1.2, 0.24, 0.035), wall_low)
	bw.position = Vector3(0, 0.12, -0.60)
	hall.add_child(bw)
	var bwu := _mbox(Vector3(1.2, 0.16, 0.03), wall_white)
	bwu.position = Vector3(0, 0.32, -0.60)
	hall.add_child(bwu)
	for sx in [-0.585, 0.585]:
		var sw := _mbox(Vector3(0.035, 0.24, 0.60), wall_low)
		sw.position = Vector3(float(sx), 0.12, -0.31)
		hall.add_child(sw)
		var swu := _mbox(Vector3(0.03, 0.16, 0.60), wall_white)
		swu.position = Vector3(float(sx), 0.32, -0.31)
		hall.add_child(swu)
	# 双坡小青瓦屋顶（青灰偏蓝，与棕褐地形色系分离——高角度建立镜头可辨识）
	var roof := Node3D.new()
	roof.name = "Roof"
	hall.add_child(roof)
	var rn := _mbox(Vector3(1.34, 0.02, 0.46), Color(0.34, 0.36, 0.42))
	rn.position = Vector3(0, 0.58, -0.50)
	rn.rotation_degrees.x = -37.9
	roof.add_child(rn)
	var rs := _mbox(Vector3(1.34, 0.02, 0.46), Color(0.34, 0.36, 0.42))
	rs.position = Vector3(0, 0.58, -0.14)
	rs.rotation_degrees.x = 37.9
	roof.add_child(rs)
	var ridge := _mbox(Vector3(1.4, 0.03, 0.07), Color(0.30, 0.32, 0.38))
	ridge.position = Vector3(0, 0.72, -0.32)
	roof.add_child(ridge)
	# 白色檐口望板条（前后檐各一条——从上方分离屋面与地形）
	var eb_n := _mbox(Vector3(1.36, 0.02, 0.06), Color(0.82, 0.80, 0.74))
	eb_n.position = Vector3(0, 0.455, -0.70)
	roof.add_child(eb_n)
	var eb_s := _mbox(Vector3(1.36, 0.02, 0.06), Color(0.82, 0.80, 0.74))
	eb_s.position = Vector3(0, 0.455, 0.04)
	roof.add_child(eb_s)
	# 会议桌+长凳（堂屋中央）
	var tbl := Node3D.new()
	tbl.name = "MeetingTable"
	hall.add_child(tbl)
	var top := _mbox(Vector3(0.60, 0.024, 0.32), Color(0.42, 0.31, 0.21))
	top.position = Vector3(0, 0.16, -0.30)
	tbl.add_child(top)
	for lx in [-0.27, 0.27]:
		for lz in [-0.43, -0.17]:
			var leg := _mbox(Vector3(0.02, 0.15, 0.02), Color(0.33, 0.25, 0.17))
			leg.position = Vector3(float(lx), 0.075, float(lz))
			tbl.add_child(leg)
	var bn := _mbox(Vector3(0.52, 0.03, 0.09), Color(0.47, 0.36, 0.25))
	bn.position = Vector3(0, 0.10, -0.52)
	hall.add_child(bn)
	var bs := _mbox(Vector3(0.52, 0.03, 0.09), Color(0.47, 0.36, 0.25))
	bs.position = Vector3(0, 0.10, -0.10)
	hall.add_child(bs)
	# 马灯×2（桌面+檐下）+ 局部暖光照明（§三：马灯和局部照明）
	var lamp_m := StandardMaterial3D.new()
	lamp_m.albedo_color = Color(0.95, 0.75, 0.35)
	lamp_m.emission_enabled = true
	lamp_m.emission = Color(1.0, 0.78, 0.42)
	lamp_m.emission_energy_multiplier = 2.0
	var lamp1 := MeshInstance3D.new()
	var lm1 := SphereMesh.new()
	lm1.radius = 0.022
	lm1.height = 0.044
	lamp1.mesh = lm1
	lamp1.material_override = lamp_m
	lamp1.position = Vector3(0.18, 0.20, -0.28)
	tbl.add_child(lamp1)
	var lamp2 := MeshInstance3D.new()
	var lm2 := SphereMesh.new()
	lm2.radius = 0.026
	lm2.height = 0.052
	lamp2.mesh = lm2
	lamp2.material_override = lamp_m
	lamp2.position = Vector3(base.x, pt + 0.58, base.z - 0.32)
	root.add_child(lamp2)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 1.3
	light.omni_range = 1.0
	light.shadow_enabled = false
	light.position = Vector3(base.x, pt + 0.44, base.z - 0.30)
	root.add_child(light)
	# 教学重建标牌（小木板立于院坝前缘——不再使用巨型悬浮字）
	var board := _mbox(Vector3(0.56, 0.17, 0.02), Color(0.40, 0.31, 0.22))
	board.position = Vector3(base.x - 0.55, pt + 0.11, base.z + 0.50)
	root.add_child(board)
	var sign := Label3D.new()
	sign.text = "苟坝会议会址\n教学重建示意（建筑/陈设/站位无可靠依据）"
	if Fonts.get_font() != null:
		sign.font = Fonts.get_font()
	sign.font_size = 22
	sign.pixel_size = 0.0011
	sign.position = Vector3(base.x - 0.55, pt + 0.115, base.z + 0.515)
	sign.modulate = Color(0.93, 0.88, 0.76)
	root.add_child(sign)
	# V10 §四：可辨识人物（figures_v10 数据驱动）。V10.1：统一沙盘比例 0.55（站立≈0.48 单位），
	# 站位随堂屋重排：毛泽东东端立/周恩来西端立/其余堂屋北侧列坐向 南(镜头侧)；身份牌逐席错位防叠。
	var seats := [
		{"vp": "VP-M", "dx": 0.48, "dz": -0.30, "ry": -90.0},
		{"vp": "VP-E", "dx": -0.48, "dz": -0.30, "ry": 90.0},
		{"vp": "VP-Z", "dx": -0.32, "dz": -0.52, "ry": 0.0},
		{"vp": "VP-N1", "dx": 0.06, "dz": -0.52, "ry": 0.0},
		{"vp": "VP-N2", "dx": -0.13, "dz": -0.52, "ry": 0.0},
		{"vp": "VP-N3", "dx": 0.25, "dz": -0.52, "ry": 0.0},
	]
	var figs: Dictionary = data.get("figures_v10", {})
	var seat_i := 0
	for s2 in seats:
		var vp: String = s2["vp"]
		var cfg: Dictionary = figs.get(vp, {})
		if cfg.is_empty():
			continue
		var fig := FigureV10.build(cfg)
		fig.name = "Fig_" + vp
		fig.position = Vector3(base.x + float(s2["dx"]), pt + 0.03, base.z + float(s2["dz"]))
		fig.rotation_degrees.y = float(s2["ry"])
		fig.scale = fig.scale * 0.55   # 保留 bulky 的非均匀体型（V10 §四）
		root.add_child(fig)
		for c in fig.get_children():
			if c is Label3D:
				(c as Label3D).position.y += 0.16 * float(seat_i)   # 缩放后世界≈0.09 逐席错位
		seat_i += 1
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
	var empty := Vector3(base.x + 0.30, pt + 0.03, base.z + 0.30)
	var chair := _mbox(Vector3(0.14, 0.19, 0.13), Color(0.50, 0.40, 0.30))
	chair.position = empty + Vector3(0, 0.095, 0)
	root.add_child(chair)
	var paper := _mbox(Vector3(0.08, 0.008, 0.055), Color(0.85, 0.8, 0.68))
	paper.position = empty + Vector3(0, 0.20, 0)
	root.add_child(paper)
	var elb := Label3D.new()
	elb.text = "空位：林彪·聂荣臻\n（3/10 1时建议电自平正干溪）"
	if Fonts.get_font() != null:
		elb.font = Fonts.get_font()
	elb.font_size = 18
	elb.pixel_size = 0.0011
	elb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	elb.no_depth_test = true
	elb.position = empty + Vector3(0, 0.34, 0)
	elb.modulate = Color(0.78, 0.73, 0.62)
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
	stage_text.meta_clicked.connect(_on_meta)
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
	# 判断输入区（S5；V10.1 §1：Beat/其他阶段默认隐藏，按需门控显示）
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
	# 复盘提交区（S7 返回前；同样门控）
	review_edit = TextEdit.new()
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
	review_btn = rbtn
	_set_task_ui(false, false)
	# V10.1 §4：节拍内观点/史料覆盖层（不打断 Beat 进度；显示在主面板之上，不透明底防透字）
	overlay_panel = PanelContainer.new()
	var osb := StyleBoxFlat.new()
	osb.bg_color = Color(0.06, 0.08, 0.10, 0.97)
	osb.set_corner_radius_all(4)
	osb.set_content_margin_all(10)
	overlay_panel.add_theme_stylebox_override("panel", osb)
	overlay_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	overlay_panel.offset_left = -430
	overlay_panel.offset_right = -16
	overlay_panel.offset_top = 70
	overlay_panel.offset_bottom = -130
	overlay_panel.visible = false
	ui_root.add_child(overlay_panel)
	var ovb := VBoxContainer.new()
	overlay_panel.add_child(ovb)
	overlay_text = RichTextLabel.new()
	if Fonts.get_font() != null:
		overlay_text.add_theme_font_override("normal_font", Fonts.get_font())
		overlay_text.add_theme_font_override("bold_font", Fonts.get_font())
	overlay_text.bbcode_enabled = true
	overlay_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	overlay_text.meta_clicked.connect(_on_meta)
	ovb.add_child(overlay_text)
	overlay_close_btn = Button.new()
	overlay_close_btn.text = "返回节拍 ▶"
	if Fonts.get_font() != null:
		overlay_close_btn.add_theme_font_override("font", Fonts.get_font())
	overlay_close_btn.pressed.connect(func() -> void: overlay_panel.visible = false)
	ovb.add_child(overlay_close_btn)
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
	if overlay_panel != null:
		overlay_panel.visible = false
	_set_task_ui(sid == "S5", sid == "S7")
	stage_label.text = str(_stage_titles.get(sid, sid))
	var txt := ""
	match sid:
		"S1":
			txt = "[b]遵义战役（2月底—3月初）[/b]后，红军重创中央军两个师、黔军8个团；蒋介石各纵队重新逼近。\n\n[color=#9ab8cc]国民党军（可追溯）[/color]：周浑元纵队进至仁怀鲁班场—坛厂一带构筑碉堡（GX-03）。\n\n[color=#cc9a9a]红军[/color]：3月4日中革军委在遵义城“特设前敌司令部，委托朱德同志为司令员，毛泽东同志为政治委员”（GX-02）。3月10日1时，红一军团在平正、干溪一线建议进攻打鼓新场（GX-04）。"
		"S2":
			txt = "[b]当时可获得的情报[/b]\n“滇军鲁旅已到黔西，十二号可到新场，安龚两旅则跟进。”（3/11 军委指令原文，GX-07）；打鼓新场驻有黔军（GX-04）。\n\n[b]尚未取得的信息[/b]\n国民党军各纵队的完整部署与准确位置（获知渠道为后世概括，未逐字核实）；敌方对红军动向的实时判断。\n\n[b]后世才确认的事实[/b]\n毛泽东判断随后被战局证明正确（GX-14）；周浑元、吴奇伟、孙渡的全部部署（GX-19，后世考证）。\n\n[color=#9a8f6f]本面板按“当时可知/尚未取得/后世确认”三层显式区分——不用完整战役图替代历史人物的有限视野（§六）。[/color]"
		"S3":
			txt = "点击场景中的人物（可辨识·教学艺术重建）查看观点卡。\n\n[color=#9a8f6f]类型标识：观点卡=有出处的观点概述；“党史文章转述引语”会显式标注。不制作人物逐字对白。人物为代表性呈现（史料仅载 20 余人参会），不冒称完整复原实际座次。[/color]"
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

func _viewpoint_bbcode(v: Dictionary) -> String:
	var txt := "[b]%s[/b]（%s）\n[color=#c8b88a]身份：%s[/color]\n\n%s\n\n[color=#9a8f6f]依据：%s ｜ 确定性：%s[/color]" % [
		str(v.get("person", "")), str(v.get("stance", "")), str(v.get("identity", "")),
		str(v.get("summary", "")), str(v.get("refs", [])), str(v.get("certainty", ""))]
	for c in v.get("claims", []):
		var t := str(c.get("type", "B"))
		var badge := ""
		match t:
			"A": badge = "[color=#7fb0d8]〔直接历史引语〕[/color]"
			"B": badge = "[color=#c8b88a]〔史料概述〕[/color]"
			"C": badge = "[color=#d87f5f]〔教学改编·非史实原话〕[/color]"
		txt += "\n%s %s\n[color=#8f8468]依据：%s[/color]" % [badge, str(c.get("text", "")), str(c.get("ref", ""))]
	return txt

func show_viewpoint(vpid: String) -> void:
	var v := _viewpoint_by_id(vpid)
	if v.is_empty():
		return
	LearningRecord.log_event("gouba_viewpoint_viewed", {"viewpoint": str(v.get("id", ""))})
	var txt := _viewpoint_bbcode(v)
	set_stage("S3")
	# set_stage 会重写文本，需在其后再次写入观点内容
	stage_text.text = txt

## V10.1 §4：Beat 模式内查看观点卡——覆盖层呈现，不切换阶段、不丢失节拍进度
func show_viewpoint_in_beat(vpid: String) -> void:
	var v := _viewpoint_by_id(vpid)
	if v.is_empty() or overlay_panel == null:
		return
	LearningRecord.log_event("gouba_viewpoint_viewed", {"viewpoint": str(v.get("id", "")), "beat": current_beat})
	overlay_text.text = _viewpoint_bbcode(v)
	overlay_panel.visible = true

## V10.1 §4：史料编号→证据条目 id（支持 "GX-07" 与 "GX-17/GX-18" 复合写法）
func _evidence_id_for(tag: String) -> String:
	for e in data.get("evidence_items", []):
		var eid := str(e.get("id", ""))
		if eid == tag:
			return eid
	for e2 in data.get("evidence_items", []):
		var gx := str(e2.get("gx", ""))
		if gx == tag or tag.find(gx) >= 0 or gx.find(tag) >= 0:
			return str(e2.get("id", ""))
	return ""

## 统一 meta 路由：Beat 模式→覆盖层（不打断进度）；阶段模式→主面板
func _on_meta(url: Variant) -> void:
	var eid := _evidence_id_for(str(url))
	if eid == "":
		return
	if current_beat >= 0 and overlay_panel != null:
		for e3 in data.get("evidence_items", []):
			if str(e3.get("id", "")) == eid:
				LearningRecord.log_event("gouba_source_viewed", {"source": eid, "gx": str(e3.get("gx", "")), "beat": current_beat})
				overlay_text.text = "[b]%s[/b]（%s ｜ %s）\n\n%s\n\n[color=#9a8f6f]出处：%s ｜ %s[/color]" % [
					str(e3.get("label", "")), str(e3.get("grade", "")), str(e3.get("gx", "")),
					str(e3.get("text", "")), str(e3.get("ref", "")), str(e3.get("url", ""))]
				overlay_panel.visible = true
				return
	else:
		show_evidence(eid)

## V10.1 §1：判断/复盘输入按阶段与节拍交互门控显示，避免常驻遮挡与信息过载
func _set_task_ui(judgment_on: bool, review_on: bool) -> void:
	if judgment_edit != null:
		judgment_edit.visible = judgment_on
	if submit_btn != null:
		submit_btn.visible = judgment_on
	if review_edit != null:
		review_edit.visible = review_on
	if review_btn != null:
		review_btn.visible = review_on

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
		# V10.1 §1：JSON null 字段（person/text 为无归属叙述行）不得串化为 "<null>" 渲染
		var who := ""
		if ln.get("person") != null:
			who = str(ln.get("person"))
		var body := ""
		if ln.get("text") != null:
			body = str(ln.get("text"))
		var ref := ""
		if ln.get("ref") != null:
			ref = str(ln.get("ref"))
		txt += "%s %s
%s
" % [badge, who, body]
		if ref != "":
			txt += "[color=#8f8468]依据：[url=%s]%s[/url]（点击可查）[/color]

" % [ref, ref]
		else:
			txt += "
"
	if str(b.get("note", "")) != "":
		txt += "[color=#b06a4a]%s[/color]
" % str(b.get("note", ""))
	var ev_parts := []
	for e in b.get("evidence", []):
		var etag := str(e)
		ev_parts.append("[url=%s]%s[/url]" % [etag, etag])
	txt += "[color=#8f8468]人物：" + _who_names(b) + " ｜ 证据：" + "、".join(ev_parts) + "（点击编号查原文）[/color]"
	stage_text.text = txt
	_ensure_beat_nav()
	_focus_speaker(b)
	if overlay_panel != null:
		overlay_panel.visible = false
	var inter := str(b.get("interaction", ""))
	_situation_btn.visible = inter == "view_map_situation"
	_set_task_ui(inter == "submit_judgment_hint", false)
	if inter == "view_viewpoints":
		txt += "
[color=#9ab8cc]→ 本节拍可点击场景中的人物查看其观点卡与出处（不打断节拍进度）。[/color]"
		stage_text.text = txt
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
			# V10.1 §5：镜头距离真实单位——世界单位=km，人物沙盘高≈0.48 单位。
			# 聚焦 1.0（≈2×人物高）；俯角 0.18≈10°近水平视线，从敞开的前廊看向堂屋内
			# （俯角过高会被南坡屋面挡住人物）；屏幕向左偏移避开右侧史料面板。
			var cam_yaw := 2.1
			var side_off := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw)) * 0.22
			world_map.call("_goto_smooth", focus_pos + Vector3(0, 0.26, 0) + side_off, 1.0, 0.18, cam_yaw, 0.6)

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
				# V10.1 §4：Beat 模式内点击人物→覆盖层（进度不丢）；阶段模式→原 S3 行为
				if current_beat >= 0:
					show_viewpoint_in_beat(str(n.get_meta("viewpoint_id")))
				else:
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

# ---------------------------------------------------------------- V10.1 场景构建辅助

func _mats(mi: MeshInstance3D, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	mi.material_override = m
	return mi

func _mbox(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	return _mats(mi, color)

func _mcyl(r: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	mi.mesh = m
	return _mats(mi, color)