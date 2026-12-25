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
const MEETING_PANEL_W := 360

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
var figures := {}          # viewpoint_id -> Node3D（战略沙盘人物）
var imm_figures := {}      # viewpoint_id -> Node3D（V11 沉浸人物；与战略侧分离注册）
var current_stage := "S1"
var judgment_texts := {}   # 去重
var current_beat := -1     # V10 Beat 播放器（-1=未进入叙事）
var _resumed := false      # 地图往返后恢复 Beat 进度（§六）
var spatial_mode := "strategic"   # V11：strategic(km 沙盘) | immersive(1:1 米)——同一实例双空间表现
var imm_site: Node3D = null       # 沉浸场景根（GoubaSiteImmersive，米制）
var imm_cam: Camera3D = null      # 沉浸预览相机（眼高 1.6m；XR 模式由 XRCamera3D 接管）
var _imm_btn: Button = null

func _ready() -> void:
	var f := FileAccess.open(GOUBA_JSON, FileAccess.READ)
	if f != null:
		var v: Variant = JSON.parse_string(f.get_as_text())
		if v is Dictionary:
			data = v
	if spatial_mode == "immersive":
		# V11：独立可运行的真实尺度场景（scenes/event/gouba_immersive.tscn）
		_enter_immersive_standalone()
		for a in OS.get_cmdline_user_args():
			if a == "--xtest":
				_run_xtest()
				return
			if a == "--xperf":
				_run_xperf()
				return
	elif get_tree().current_scene == self:
		# V19 修复：strategic 主场景（gouba_meeting.tscn）被独立启动时，无 world_map 会让
		# _build_site 直接 return、arg 循环又只在 immersive 分支，导致空转挂起。
		# 此处构建沉浸场并接自检/出图参数；研究室实例化本节点时 current_scene≠self，不受影响。
		_enter_immersive_standalone()
		for a in OS.get_cmdline_user_args():
			if a == "--v12test":
				_run_v12test()
				return
			if a.begins_with("--v12shots="):
				_run_v12shots(a.get_slice("=", 1))
				return
		get_tree().quit(0)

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

# ---------------------------------------------------------------- V11 双尺度切换（同一实例，状态连续）

## 进入真实尺度历史现场（1 unit = 1 m；复用同一 gouba_meeting 实例——Beat/判断/学习状态不重建）
func enter_immersive() -> void:
	if spatial_mode == "immersive":
		return
	spatial_mode = "immersive"
	if imm_site == null:
		imm_site = ImmersiveSite.build(data)
		add_child(imm_site)
		imm_cam = imm_site.get_node("PreviewCamera") as Camera3D
		for c in imm_site.get_children():
			if c.name.begins_with("Fig_"):
				imm_figures[str(c.name.trim_prefix("Fig_"))] = c   # 沉浸人物注册（与战略侧 figures 分离）
	var strategic_site := get_node_or_null("GoubaSite")
	if strategic_site != null:
		strategic_site.visible = false
	imm_site.visible = true
	if imm_cam != null:
		imm_cam.make_current()
	_update_imm_btn()
	LearningRecord.log_event("gouba_spatial_mode", {"mode": "immersive"})

## 返回战略沙盘视角（学习状态/节拍/判断全部保留——同一实例未重建）
func exit_immersive() -> void:
	if spatial_mode != "immersive":
		return
	spatial_mode = "strategic"
	imm_site.visible = false
	var strategic_site := get_node_or_null("GoubaSite")
	if strategic_site != null:
		strategic_site.visible = true
	if world_map != null and world_map.get("cam") != null:
		(world_map.get("cam") as Camera3D).make_current()
	elif imm_cam != null:
		imm_cam.make_current()   # 独立模式无沙盘：回到预览相机
	_update_imm_btn()
	LearningRecord.log_event("gouba_spatial_mode", {"mode": "strategic"})

## 独立运行入口（scenes/event/gouba_immersive.tscn）：无 world_map，直接以沉浸模式启动
func _enter_immersive_standalone() -> void:
	world_map = null
	visible = true
	spatial_mode = "strategic"   # tscn 声明的目标模式已在 var 初始值；enter_immersive 内部置位并构建
	enter_immersive()
	_build_ui()                  # 独立运行同样需要 UI（无沙盘面板，判断/复盘/Beat 导航齐备）
	set_stage("S1")

func _update_imm_btn() -> void:
	if _imm_btn != null:
		_imm_btn.text = "返回沙盘视角（学习进度保留）" if spatial_mode == "immersive" else "进入历史现场（1:1 真实尺度）"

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
	ridge.name = "Ridge"   # V11：命名供 V8 战略侧尺寸断言读取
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
		# 按程序化身高自校准到战略沙盘 0.48 单位（V14 人物重建后仍保持 km 尺度站高）
		# V19.1：坐姿人物按站高 0.78 折算，避免“坐着和站着一样高”的比例错误
		var target_h := 0.48
		if bool(cfg.get("seated", false)):
			target_h *= 0.78
		var proc_h: float = maxf(0.4, FigureV10.measured_aabb(fig).size.y)
		var k: float = target_h / proc_h
		fig.scale = fig.scale * k   # 保留 bulky 的非均匀体型（V10 §四）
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
		cyl.radius = 0.18 * (0.55 / k)   # 补偿缩放：交互柱保持原世界尺寸
		cyl.height = 0.85 * (0.55 / k)
		cs.shape = cyl
		cs.position.y = 0.42 * (0.55 / k)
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
	stage_panel.offset_left = -MEETING_PANEL_W
	stage_panel.offset_right = -16
	stage_panel.offset_top = 70
	stage_panel.offset_bottom = -150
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
	overlay_panel.offset_left = -MEETING_PANEL_W
	overlay_panel.offset_right = -16
	overlay_panel.offset_top = 70
	overlay_panel.offset_bottom = -150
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
	overlay_close_btn.text = "返回会议 ▶"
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
	# V11：双尺度切换按钮（同一实例——学习状态/节拍/判断连续）
	var imb := Button.new()
	if Fonts.get_font() != null:
		imb.add_theme_font_override("font", Fonts.get_font())
	imb.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	imb.position = Vector2(-360, -60)
	imb.pressed.connect(func() -> void:
		if spatial_mode == "immersive":
			exit_immersive()
		else:
			enter_immersive())
	ui_root.add_child(imb)
	_imm_btn = imb
	_update_imm_btn()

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
			txt = "[b][url=E-GX01]GX-01[/url][/b] 会议时间地点（3月10—12日，苟坝“新房子”，20多人）〔后世史料摘要〕\n[b][url=E-GX04]GX-04[/url][/b] 3月10日1时林聂建议电（当时电报原文引述）\n[b][url=E-GX07]GX-07[/url][/b] 3月11日凌晨1时半《关于我军不进攻新场的指令》（当时电令原文引述，原件藏中央档案馆）\n[b][url=E-GX08]GX-08[/url][/b] 3月12日三人军事小组（后世史料摘要，含日记/回忆考证）\n[b][url=E-GX09]GX-09[/url][/b] 毛泽东1959年回忆引语（后来回忆材料）\n[b][url=E-GX13]GX-13[/url][/b] 鲁班场战斗（战史概括；伤亡数字另见 GX-20）\n[b][url=E-GX20]GX-20[/url][/b] 鲁班场战斗伤亡 489 人（林彪、聂荣臻 3月17日报告，档案报告）\n\n[color=#9a8f6f]点击编号打开史料卡；引语不等于1935年现场逐字记录。完整出处见 gouba_meeting.json。[/color]"
		"S5":
			txt = "问题：%s\n\n（先作答再看 S6；系统不判对错，只记录原文与引用。）" % str(data.get("review_task", {}).get("question", ""))
		"S6":
			txt = "[b]实际决策链[/b]\n\n1) 3月10日会议表决：进攻意见通过，毛泽东前敌司令部政委职务被表决掉（GX-05）。\n\n2) 深夜马灯与急令：3月10日深夜毛泽东找周恩来力陈己见、暂缓下令；[b]3月11日凌晨1时半[/b]，中革军委以朱德名义下达《关于我军不进攻新场的指令》（GX-07）——对既定计划的正式修正。\n\n3) 3月11日复会确认：周恩来提议续会（据周恩来回忆记为一早复会），大家重新核对敌情，一致同意放弃进攻（GX-06；档案标时与当事人回忆并列存记）。\n\n4) [b]3月12日[/b]，张闻天主持政治局会议，一致通过毛泽东、周恩来、王稼祥三人小组（新“三人团”）全权指挥军事（GX-08）。\n\n[color=#9a8f6f]“当时可知”= 会议进程与指令文本；“后世确认”= 毛泽东判断被随后的战局发展证明正确（GX-14）。[/color]"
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
		var badge := _material_badge(c, t)
		txt += "\n%s %s\n[color=#8f8468]依据：%s[/color]" % [badge, str(c.get("text", "")), str(c.get("ref", ""))]
	return txt

## 史料层级：把当时材料、后来回忆、后世摘要和教学改编分开显示，
## 避免把转述误标成现场原话。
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
			return "[color=#7fb0d8]〔当时材料引文〕[/color]"
		"later_recollection":
			return "[color=#d5a76f]〔后来回忆材料〕[/color]"
		"teaching_adaptation":
			return "[color=#d87f5f]〔教学改编·非史实原话〕[/color]"
		_:
			return "[color=#c8b88a]〔后世史料摘要〕[/color]"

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
				overlay_text.text = "[b]%s[/b] %s（%s ｜ %s）\n\n%s\n\n[color=#9a8f6f]出处：%s ｜ %s[/color]" % [
					_material_badge(e3), str(e3.get("label", "")), str(e3.get("grade", "")), str(e3.get("gx", "")),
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
			stage_text.text = "[b]%s[/b] %s（%s ｜ %s）\n\n%s\n\n[color=#9a8f6f]出处：%s ｜ %s[/color]" % [
				_material_badge(e), str(e.get("label", "")), str(e.get("grade", "")), str(e.get("gx", "")),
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
	stage_label.text = "第 %d / %d 段 ｜ %s ｜ %s" % [i + 1, beats.size(), str(b.get("time_label", "")), str(b.get("title", ""))]
	var txt := "[b]%s[/b]
[color=#c8b88a]%s[/color]

" % [str(b.get("title", "")), str(b.get("question", ""))]
	for ln in b.get("lines", []):
		var t := str(ln.get("type", "B"))
		var badge := _material_badge(ln, t)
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
	txt += "[color=#8f8468]人物：" + _who_names(b) + " ｜ 证据：" + "、".join(ev_parts) + "（点击编号查原文）\n材料标记：当时材料引文／后来回忆材料／后世史料摘要／教学改编[/color]"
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
[color=#9ab8cc]→ 这一段可以点击场景中的人物，查看其观点卡与出处（不打断会议进度）。[/color]"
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
	# 发言光环 + 众人注视 + 镜头聚焦（§九 镜头语言）；V11：按空间模式取人物集
	var who: Array = b.get("who", [])
	var focus_pos := Vector3.ZERO
	var has_focus := false
	var figs_active := _active_figures()
	for vid in figs_active:
		var speaking: bool = vid in who and who.size() > 0 and str(who[0]) == vid
		FigureV10.set_speaking(figs_active[vid] as Node3D, speaking)
	if who.size() > 0 and figs_active.has(str(who[0])):
		var sp := figs_active[str(who[0])] as Node3D
		focus_pos = sp.global_position
		has_focus = true
	elif figs_active.size() > 0:
		var first: String = str(figs_active.keys()[0])
		focus_pos = (figs_active[first] as Node3D).global_position
		has_focus = true
	if has_focus:
		for vid in figs_active:
			FigureV10.gaze_at(figs_active[vid] as Node3D, focus_pos)
		# V11：聚焦按空间模式分派——immersive 用米制预览相机；strategic 走世界地图轨道相机
		if spatial_mode == "immersive":
			_focus_immersive(focus_pos)
		elif world_map != null:
			# V10.1 §5：镜头距离真实单位——世界单位=km，人物沙盘高≈0.48 单位。
			# 聚焦 1.0（≈2×人物高）；俯角 0.18≈10°近水平视线，从敞开的前廊看向堂屋内
			# （俯角过高会被南坡屋面挡住人物）；屏幕向左偏移避开右侧史料面板。
			var cam_yaw := 2.1
			var side_off := Vector3(-sin(cam_yaw), 0.0, -cos(cam_yaw)) * 0.22
			world_map.call("_goto_smooth", focus_pos + Vector3(0, 0.26, 0) + side_off, 1.0, 0.18, cam_yaw, 0.6)

## 当前空间模式的人物集（V11：战略/沉浸两套注册表按模式分派）
func _active_figures() -> Dictionary:
	return imm_figures if spatial_mode == "immersive" else figures

## 沉浸模式发言者聚焦：保持围桌总览，只将视线轻微偏向发言者。
## 不把相机移到墙外/门洞侧面，避免侧墙再次遮住其余人物。
func _focus_immersive(speaker_pos: Vector3) -> void:
	if imm_cam == null:
		return
	var auto: bool = bool(world_map.get("_automation")) if world_map != null else true
	# 机位固定在前廊中轴；镜头只在全桌中心与发言者之间做小幅插值。
	var target := Vector3(0.0, 1.62, 4.8)
	var group_center := Vector3(0.0, 1.0, -1.30)
	var look_target := group_center.lerp(speaker_pos + Vector3(0, 1.05, 0), 0.22)
	var from := imm_cam.global_position
	var apply := func(p: Vector3) -> void:
		imm_cam.global_position = p
		imm_cam.look_at(look_target, Vector3.UP)
	if auto:
		apply.call(target)
		return
	var tw := create_tween()
	tw.tween_method(apply, from, target, 0.5)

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
		"imm_figures": imm_figures.size(),
		"spatial_mode": spatial_mode,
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

# ---------------------------------------------------------------- V11 阶段五/六：防回归与性能自动化

## 全局参照系 GeoMap（契约转换测试用；与 world_map.geo 同参）
func _contract_geo() -> GeoMap:
	var g := GeoMap.new()
	var img: Image = ImageIO.load_image("res://data/terrain_real/cache9/v09_global_dem.png")
	g.setup_from_meta({"bbox_west": 104.6, "bbox_south": 26.8, "bbox_east": 107.3, "bbox_north": 29.0, "zoom": 10, "tile_px": 256})
	g.dem = img
	g.dem_w = img.get_width()
	g.dem_h = img.get_height()
	return g

## V11 阶段五：xtest——X0 空间契约 / X1 脚底-地面 / X2 地面一致无穿透 / X3 相机不在实体内 /
## X4 关键视线通畅 / X5 切换状态保持 / X6 尺寸-模式匹配。几何/物理判定，不依赖截图。
func _run_xtest() -> void:
	var fails: Array = []
	var D := ImmersiveSite.DIMS
	# ---- X0 空间契约：三域转换回环 + 锚点一致性 + 数据域独立性
	var geo := _contract_geo()
	var anchor := SpatialContract.event_anchor(SpatialContract.GOUBA_EVENT_ID)
	var x0 := not anchor.is_empty()
	var d_geo := true
	var d_strat := true
	var d_anchor := true
	var rng := [Vector2(106.60, 27.70), Vector2(106.53, 27.62), Vector2(106.70, 27.80)]
	for ll in rng:
		var elev: float = geo.elev_at(ll.x, ll.y)   # strategic 域 y 由 DEM 决定——往返必须取 DEM 真值高程
		var p := SpatialContract.geographic_to_immersive(ll, elev)
		var back := SpatialContract.immersive_to_geographic(p)
		var bl: Vector2 = back["lonlat"]
		if absf(bl.x - ll.x) > 1.0e-6 or absf(bl.y - ll.y) > 1.0e-6:
			d_geo = false
		if absf(float(back["elev_m"]) - elev) > 0.01:
			d_geo = false
		# strategic 经由 geographic 往返
		var s := SpatialContract.immersive_to_strategic(p, geo)
		var p2 := SpatialContract.strategic_to_immersive(s, geo)
		if p.distance_to(p2) > 2.0:   # 米（DEM 像素量化容差）
			d_strat = false
	if not d_geo:
		x0 = false
	if not d_strat:
		x0 = false
	# 锚点一致性：contract 锚点 strategic 坐标 == 会议场景锚点（world_map._gouba_world_pos 同参）
	var anchor_km := geo.lonlat_to_local(SpatialContract.GOUBA_ANCHOR_LON, SpatialContract.GOUBA_ANCHOR_LAT, Callable())
	if absf(anchor_km.x - 193.3084) > 0.01 or absf(anchor_km.z - 149.3393) > 0.01:
		d_anchor = false
		x0 = false
	if not SpatialContract.data_is_scale_independent(data):
		x0 = false
	print("[X0] geo回环=%s strategic往返=%s 锚点=(%.4f,%.4f)应为(193.3084,149.3393)=%s 数据独立=%s" % [
		d_geo, d_strat, anchor_km.x, anchor_km.z, d_anchor, SpatialContract.data_is_scale_independent(data)])
	if x0:
		print("[PASS] X0 空间契约：geo↔immersive 回环<1e-6°，strategic 经由 geographic 往返<2m，锚点与会议场址一致，事件数据无缩放字段")
	else:
		fails.append("X0 契约回环异常")
	# ---- X1 人物脚底与地面高度差（脚=fig.position.y，地板=0）
	var x1 := true
	var heights := {}
	for vid in imm_figures:
		var fig := imm_figures[vid] as Node3D
		var foot_y := fig.position.y
		if absf(foot_y - float(imm_site.get_meta("floor_y", 0.0))) > 0.02:
			x1 = false
		var ab := FigureV10.measured_aabb(fig)
		heights[vid] = ab.size.y
		if ab.position.y < -0.05:   # 悬空判定：模型最低点不得低于地面 5cm
			x1 = false
	if x1:
		print("[PASS] X1 人物脚底与地面高差≤2cm 且无悬空（实测身高 %s）" % str(heights))
	else:
		fails.append("X1 脚底-地面异常")
	# ---- X2 地面与站位一致（无台基双重高程/地形穿透）：地面唯一基准 y=0；场景无地形网格
	var x2 := true
	var terrain_count := 0
	for mi in _all_meshes(imm_site):
		if mi.name.begins_with("Terrain") or mi.get_parent().name.begins_with("Terrain"):
			terrain_count += 1
	var furniture := ["Yard", "Hall", "Hall/MeetingTable", "Hall/Roof", "Hall/Roof/Ridge", "Hall/LanternLight"]
	for fname in furniture:
		var n := imm_site.get_node_or_null(NodePath(fname))
		if n == null:
			x2 = false
			print("[X2] 缺少节点 ", fname)
	if terrain_count > 0:
		x2 = false
	if x2:
		print("[PASS] X2 地面基准唯一（y=0）、家具齐备、沉浸场景无地形网格（无穿透源）")
	else:
		fails.append("X2 地面/家具异常")
	# ---- X3 相机不在实体模型内部
	var cam := imm_cam
	var x3 := cam != null
	if x3:
		var cam_pos := cam.global_position
		for mi in _all_meshes(imm_site):
			var ab: AABB = mi.global_transform * mi.get_aabb()
			if ab.has_point(cam_pos):
				x3 = false
				print("[X3] 相机位于 ", mi.name, " 内部 ", ab)
	if x3:
		print("[PASS] X3 预览相机不在任何实体模型内部")
	else:
		fails.append("X3 相机入体")
	# ---- X4 关键镜头视线通畅（相机→桌面中心、相机→各人物头部；对轴对齐墙体做解析遮挡）
	var x4 := cam != null
	if x4:
		var targets := [Vector3(0, 0.78, D["hall_center_z"])]
		for vid in imm_figures:
			targets.append((imm_figures[vid] as Node3D).global_position + Vector3(0, 1.45, 0))
		var walls: Array[AABB] = []
		for mi in _all_meshes(imm_site):
			var pname: String = str(mi.name)
			if pname.begins_with("Wall") or pname.begins_with("bw") or pname.begins_with("sw") or pname.begins_with("post") or pname.begins_with("lintel"):
				walls.append(mi.global_transform * mi.get_aabb())
		for t in targets:
			if _segment_blocked_by(cam.global_position, t, walls):
				x4 = false
		if cam.global_position.y > float(D["eave_h"]) - 0.2:
			x4 = false   # 相机高于檐口会被屋顶遮挡（几何约束而非截图判断）
	if x4:
		print("[PASS] X4 相机→桌面/各人物头部视线无墙体遮挡，且相机低于檐口")
	else:
		fails.append("X4 视线遮挡")
	# ---- X5 场景切换后坐标与学习状态（同一实例往返）
	var j_before := judgment_texts.size()
	set_beat(4)
	set_beat(2)
	var beat_pre := current_beat
	exit_immersive()
	enter_immersive()
	var x5: bool = current_beat == beat_pre and judgment_texts.size() == j_before \
		and absf(imm_site.position.length()) < 0.001 and absf((imm_figures["VP-M"] as Node3D).position.y) <= 0.02
	if x5:
		print("[PASS] X5 沉浸↔沙盘切换：Beat 进度(%d)/判断数(%d)保持，沉浸场景坐标零漂移" % [current_beat, judgment_texts.size()])
	else:
		fails.append("X5 切换状态异常")
	# ---- X6 尺寸-模式匹配（米制实测断言）
	var x6 := true
	var fig_m: float = FigureV10.measured_aabb(imm_figures["VP-M"] as Node3D).size.y * (imm_figures["VP-M"] as Node3D).scale.y
	if fig_m < 1.66 or fig_m > 1.80:
		x6 = false
	var ridge := imm_site.get_node("Hall/Roof/Ridge") as MeshInstance3D
	var ridge_top: float = (ridge.global_transform * ridge.get_aabb()).position.y + (ridge.global_transform.basis * Vector3(0, 0.025, 0)).y
	if absf(ridge_top - float(D["ridge_h"])) > 0.06:
		x6 = false
	var lintel_y: float = float(D["door_h"])
	if lintel_y < 1.9 or lintel_y > 2.3:
		x6 = false
	var table_top: float = float(D["table_h"])
	if table_top < 0.70 or table_top > 0.85:
		x6 = false
	if x6:
		print("[PASS] X6 尺寸-模式匹配：站立人物 %.2fm（目标1.72）、屋脊 %.2fm（目标3.6）、门楣 %.1fm、桌面 %.2fm（1单位=1米）" % [fig_m, ridge_top, lintel_y, table_top])
	else:
		fails.append("X6 尺寸异常 fig=%.2f ridge=%.2f" % [fig_m, ridge_top])
	# ---- 汇总
	print("=== XTEST %s ===" % ("全部通过" if fails.is_empty() else "失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("XTEST_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

func _all_meshes(root: Node3D) -> Array:
	var out := []
	var stack := [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			out.append(n)
	return out

## 线段是否被任一 AABB 遮挡（slab 法；用于 X4 视线判定）
func _segment_blocked_by(from: Vector3, to: Vector3, boxes: Array[AABB]) -> bool:
	var d := to - from
	for ab in boxes:
		var tmin := 0.0
		var tmax := 1.0
		var hit := true
		for axis in 3:
			var o: float = from[axis]
			var dd: float = d[axis]
			var lo: float = ab.position[axis]
			var hi: float = ab.position[axis] + ab.size[axis]
			if absf(dd) < 1.0e-9:
				if o < lo or o > hi:
					hit = false
					break
			else:
				var t1 := (lo - o) / dd
				var t2 := (hi - o) / dd
				if t1 > t2:
					var tmp := t1
					t1 = t2
					t2 = tmp
				tmin = maxf(tmin, t1)
				tmax = minf(tmax, t2)
				if tmin > tmax:
					hit = false
					break
		if hit and tmax > 0.02 and tmin < 0.98:
			return true
	return false

## V11 阶段六：沉浸场景桌面性能（900 帧单一 dt 序列；口径与 wperf 一致）
func _run_xperf() -> void:
	var dts := []
	var last_us := Time.get_ticks_usec()
	# 采样期间做与真实使用一致的动作：Beat 切换×3 + 沉浸聚焦 + 模式往返
	for i in range(900):
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		dts.append(float(now - last_us) / 1000.0)
		last_us = now
		if i == 200:
			set_beat(1)
		if i == 400:
			set_beat(3)
		if i == 600:
			exit_immersive()
		if i == 700:
			enter_immersive()
	dts.sort()
	var dsum := 0.0
	var hitches := 0
	for d in dts:
		dsum += d
		if d > 100.0:
			hitches += 1
	var n := dts.size()
	var report := {
		"mode": "immersive_desktop", "sample_frames": n,
		"frame_ms_mean": dsum / maxf(1.0, float(n)),
		"fps_avg": 1000.0 / (dsum / maxf(1.0, float(n))),
		"frame_ms_p95": dts[mini(n - 1, int(n * 0.95))],
		"frame_ms_p99": dts[mini(n - 1, int(n * 0.99))],
		"fps_1pct_low": 1000.0 / dts[mini(n - 1, int(n * 0.99))],
		"frame_ms_max": dts[n - 1],
		"hitch_gt100ms_count": hitches,
		"mem_end_mb": OS.get_static_memory_usage() / 1048576.0,
	}
	var f := FileAccess.open("res://data/terrain_real/cache9/v11_immersive_perf_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[XPERF] ", JSON.stringify(report))
	get_tree().quit(0)

# ---------------------------------------------------------------- V19 独立主场景自检/出图

## V12 自检（独立启动 gouba_meeting.tscn）：沉浸场已建、六人可辨、帽者有红五星、身高正常
func _run_v12test() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var fails: Array = []
	if imm_site == null:
		fails.append("imm_site 未构建")
	if imm_figures.size() < 6:
		fails.append("沉浸人物不足 6：%d" % imm_figures.size())
	var fig_cfg: Dictionary = data.get("figures_v10", {})
	for fid in imm_figures:
		var fig := imm_figures[fid] as Node3D
		if bool((fig_cfg.get(fid, {}) as Dictionary).get("cap", false)) and fig.find_child("RedStar", true, false) == null:
			fails.append("人物 %s 缺红五星" % fid)
		var h := FigureV10.measured_aabb(fig).size.y
		if h < 1.2:
			fails.append("人物 %s 身高异常 %.2f" % [fid, h])
	print("[V12TEST] imm_site=%s figures=%d fails=%s" % [(imm_site != null), imm_figures.size(), fails])
	print("V12TEST_PASS" if fails.is_empty() else "V12TEST_FAIL")
	get_tree().quit(0 if fails.is_empty() else 1)

## V12 出图：毛泽东发言态单人近景 1600x900（右臂前抬）
func _run_v12shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().process_frame
	await get_tree().process_frame
	var mao := imm_figures.get("VP-M") as Node3D
	if mao != null:
		FigureV10.set_speaking(mao, true)
		var head := mao.global_position + Vector3(0, 1.45, 0)
		for fid in imm_figures:
			if fid != "VP-M":
				FigureV10.gaze_at(imm_figures[fid] as Node3D, head)
	await get_tree().create_timer(0.8).timeout
	if imm_cam != null:
		imm_cam.position = Vector3(1.15, 1.55, 0.05)
		imm_cam.fov = 38.0
		imm_cam.near = 0.05
		imm_cam.look_at(Vector3(2.52, 1.25, -1.3), Vector3.UP)
	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/figure_closeup_1600x900.png")
	print("[V12SHOTS] saved " + dir + "/figure_closeup_1600x900.png")
	get_tree().quit(0)
