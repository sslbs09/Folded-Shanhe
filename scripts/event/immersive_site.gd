extends RefCounted
class_name ImmersiveSite
## V11 阶段三：真实尺度（1 unit = 1 米）苟坝会议场景构建器——复用 V10.1 建筑逻辑，
## 尺寸为**命名米制常量**（非魔法缩放）：站立人物 ≈1.72m、桌高 0.78m、凳高 0.44m、
## 门洞 2.1m、柱高 2.6m、檐口 2.3m、屋脊 3.6m——全部可被 xtest X6 实测断言。
##
## 与战略沙盘（unit=km，×3 竖向夸张）的关系由 SpatialContract 显式转换；
## 本场景地面 y=0 = 事件锚点真实高程（immersive 域原点）。
## 人物复用 FigureV10（同一程序化原型），按 目标身高/实测程序化身高 自校准缩放。
## 诚实边界同 V10.1：教学艺术重建；建筑/陈设/站位为示意（场内标牌注明）。

const DIMS := {
	"yard": Vector3(9.0, 0.5, 7.0),          # 台基（顶面 y=0 为地面/堂屋地板基准）
	"hall": Vector2(5.4, 3.2),               # 堂屋 面阔×进深（m）
	"hall_center_z": -1.3,
	"column_r": 0.09, "column_h": 2.6,
	"wall_low_h": 1.1, "wall_up_h": 0.7,     # 板壁 + 白灰 = 墙顶 1.8m
	"ridge_h": 3.6, "eave_h": 2.3,
	"door_w": 4.6, "door_h": 2.1,            # 教学观察开口（保留门洞框，避免窄门遮住围桌人物）
	"table": Vector3(1.8, 0.07, 1.0), "table_h": 0.78,
	"bench": Vector3(3.4, 0.06, 0.35), "bench_h": 0.44,
	"lamp_r": 0.09,
}

## 构建沉浸会议场：data = gouba_meeting.json（figures_v10 复用）；返回根节点（name=GoubaSiteImmersive）
static func build(data: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "GoubaSiteImmersive"
	root.set_meta("floor_y", 0.0)
	root.set_meta("mode", "immersive")
	var D := DIMS
	# 台基/地面（顶面 y=0）
	var yard := _box(D["yard"], Color(0.52, 0.50, 0.47))
	yard.name = "Yard"
	_texture_mesh(yard, "stone", Color(0.52, 0.50, 0.47))
	yard.position = Vector3(0, -D["yard"].y * 0.5, 0)
	root.add_child(yard)
	# 堂屋
	var hall := Node3D.new()
	hall.name = "Hall"
	var hcz: float = D["hall_center_z"]
	hall.position = Vector3(0, 0, hcz)
	root.add_child(hall)
	var hw: Vector2 = D["hall"]
	var floor := _box(Vector3(hw.x, 0.06, hw.y), Color(0.47, 0.36, 0.25))
	floor.name = "Floor"
	floor.position = Vector3(0, -0.03, 0)
	_texture_mesh(floor, "wood", Color(0.47, 0.36, 0.25))
	hall.add_child(floor)
	# 示意屋架采用四角承重柱与两侧门柱，观察口中央保持通透。
	for cx in [-hw.x * 0.5 + 0.1, hw.x * 0.5 - 0.1]:
		for cz in [-hw.y * 0.5 + 0.05, hw.y * 0.5 - 0.05]:
			var col := _cyl(D["column_r"], D["column_h"], Color(0.30, 0.23, 0.16))
			col.name = "CornerColumn_%s_%s" % ["L" if cx < 0.0 else "R", "Back" if cz < 0.0 else "Front"]
			col.position = Vector3(float(cx), D["column_h"] * 0.5, float(cz))
			hall.add_child(col)
	# 墙体：板壁 + 白灰（背面+两侧），正面敞开带门洞框
	var wl: float = D["wall_low_h"]
	var wu: float = D["wall_up_h"]
	var bw := _box(Vector3(hw.x, wl, 0.06), Color(0.52, 0.42, 0.30))
	bw.position = Vector3(0, wl * 0.5, -hw.y * 0.5)
	_texture_mesh(bw, "wood", Color(0.52, 0.42, 0.30))
	hall.add_child(bw)
	var bwu := _box(Vector3(hw.x, wu, 0.05), Color(0.68, 0.66, 0.60))
	bwu.position = Vector3(0, wl + wu * 0.5, -hw.y * 0.5)
	_texture_mesh(bwu, "plaster", Color(0.68, 0.66, 0.60))
	hall.add_child(bwu)
	for sx in [-hw.x * 0.5, hw.x * 0.5]:
		var sw := _box(Vector3(0.06, wl, hw.y), Color(0.52, 0.42, 0.30))
		sw.position = Vector3(float(sx), wl * 0.5, 0)
		_texture_mesh(sw, "wood", Color(0.52, 0.42, 0.30))
		hall.add_child(sw)
		print("[SITE] sidewall x=", sx, " pos=", sw.position, " hall=", hall.position, " size=", (sw.mesh as BoxMesh).size)
		var swu := _box(Vector3(0.05, wu, hw.y), Color(0.68, 0.66, 0.60))
		swu.position = Vector3(float(sx), wl + wu * 0.5, 0)
		_texture_mesh(swu, "plaster", Color(0.68, 0.66, 0.60))
		hall.add_child(swu)
	# 前檐墙：保留两侧窄板壁，中央开教学观察口。
	# 若按 1.2m 民居门洞建模，x=±1.35m 的两位端坐人物会被墙板挡住，
	# 学生只能看到门框而看不到“围桌讨论”。
	var front_panel_w: float = (hw.x - D["door_w"]) * 0.5
	for fx in [-1.0, 1.0]:
		var fp := _box(Vector3(front_panel_w, wl, 0.06), Color(0.52, 0.42, 0.30))
		fp.position = Vector3(fx * (D["door_w"] * 0.5 + front_panel_w * 0.5), wl * 0.5, hw.y * 0.5)
		_texture_mesh(fp, "wood", Color(0.52, 0.42, 0.30))
		hall.add_child(fp)
		var fpu := _box(Vector3(front_panel_w, wu, 0.05), Color(0.68, 0.66, 0.60))
		fpu.position = Vector3(fx * (D["door_w"] * 0.5 + front_panel_w * 0.5), wl + wu * 0.5, hw.y * 0.5)
		_texture_mesh(fpu, "plaster", Color(0.68, 0.66, 0.60))
		hall.add_child(fpu)
	# 门洞框（前廊两柱之间）：双柱 + 门楣（door_h 2.1m）
	var dw: float = D["door_w"]
	var dh: float = D["door_h"]
	for px in [-dw * 0.5, dw * 0.5]:
		var post := _box(Vector3(0.08, dh, 0.08), Color(0.34, 0.26, 0.18))
		post.position = Vector3(float(px), dh * 0.5, hw.y * 0.5 - 0.04)
		hall.add_child(post)
	var lintel := _box(Vector3(dw + 0.24, 0.1, 0.08), Color(0.34, 0.26, 0.18))
	lintel.position = Vector3(0, dh + 0.05, hw.y * 0.5 - 0.04)
	hall.add_child(lintel)
	# 双坡小青瓦屋顶（屋脊东西向）+ 白檐口望板
	var roof := Node3D.new()
	roof.name = "Roof"
	hall.add_child(roof)
	var ridge_h: float = D["ridge_h"]
	var eave_h: float = D["eave_h"]
	var half_run: float = hw.y * 0.5 + 0.15
	var rise: float = ridge_h - eave_h
	var slab_len: float = sqrt(half_run * half_run + rise * rise)
	var ang: float = rad_to_deg(atan(rise / half_run))
	var rn := _box(Vector3(hw.x + 0.4, 0.04, slab_len), Color(0.40, 0.41, 0.45))
	rn.position = Vector3(0, (ridge_h + eave_h) * 0.5, -half_run * 0.5)
	rn.rotation_degrees.x = -ang
	roof.add_child(rn)
	var rs := _box(Vector3(hw.x + 0.4, 0.04, slab_len), Color(0.40, 0.41, 0.45))
	rs.position = Vector3(0, (ridge_h + eave_h) * 0.5, half_run * 0.5)
	rs.rotation_degrees.x = ang
	roof.add_child(rs)
	var ridge := _box(Vector3(hw.x + 0.45, 0.12, 0.42), Color(0.30, 0.32, 0.38))
	ridge.name = "Ridge"
	ridge.position = Vector3(0, ridge_h + 0.01, 0)
	roof.add_child(ridge)
	for ez in [-half_run, half_run]:
		var eb := _box(Vector3(hw.x + 0.42, 0.03, 0.08), Color(0.82, 0.80, 0.74))
		eb.position = Vector3(0, eave_h + 0.02, float(ez))
		roof.add_child(eb)
	# 山墙三角（檐口 2.3m → 屋脊 3.6m 的三角形封闭），前后各一
	_gable_tri(hw.x, eave_h, ridge_h, -hw.y * 0.5, Color(0.84, 0.82, 0.76), hall)
	_gable_tri(hw.x, eave_h, ridge_h, hw.y * 0.5, Color(0.84, 0.82, 0.76), hall)
	# 两侧山墙三角（沿 Z 方向的斜顶下方）
	_gable_tri_z(hw.y, eave_h, ridge_h, -hw.x * 0.5, Color(0.82, 0.80, 0.74), hall)
	_gable_tri_z(hw.y, eave_h, ridge_h, hw.x * 0.5, Color(0.82, 0.80, 0.74), hall)
	# 室内望板（封闭屋顶内侧，避免抬头看到“黑色虚空”）
	for cz in [-1.0, 1.0]:
		var ceil := _box(Vector3(hw.x + 0.02, 0.02, slab_len - 0.05), Color(0.34, 0.27, 0.19))
		ceil.position = Vector3(0, (ridge_h + eave_h) * 0.5 - 0.06, float(cz) * half_run * 0.5)
		ceil.rotation_degrees.x = -ang * float(cz)
		hall.add_child(ceil)
	# 山墙上部（墙顶 1.8m → 檐口 2.3m），把房间围合起来
	var up_h: float = eave_h - (wl + wu)
	var back_up := _box(Vector3(hw.x, up_h, 0.06), Color(0.65, 0.63, 0.57))
	back_up.position = Vector3(0, wl + wu + up_h * 0.5, -hw.y * 0.5)
	_texture_mesh(back_up, "plaster", Color(0.65, 0.63, 0.57))
	hall.add_child(back_up)
	for sx2 in [-hw.x * 0.5, hw.x * 0.5]:
		var side_up := _box(Vector3(0.05, up_h, hw.y), Color(0.65, 0.63, 0.57))
		side_up.position = Vector3(float(sx2), wl + wu + up_h * 0.5, 0)
		_texture_mesh(side_up, "plaster", Color(0.65, 0.63, 0.57))
		hall.add_child(side_up)
	# 门楣上方墙板（前檐下）
	var front_up_h: float = maxf(0.02, eave_h - (dh + 0.10))
	var front_up := _box(Vector3(hw.x, front_up_h, 0.05), Color(0.65, 0.63, 0.57))
	front_up.name = "FrontAboveDoor"
	front_up.position = Vector3(0, dh + 0.10 + front_up_h * 0.5, hw.y * 0.5)
	_texture_mesh(front_up, "plaster", Color(0.65, 0.63, 0.57))
	hall.add_child(front_up)
	# 屋脊封板（望板中缝）
	var ridge_board := _box(Vector3(hw.x + 0.04, 0.02, 0.56), Color(0.32, 0.25, 0.18))
	ridge_board.position = Vector3(0, ridge_h - 0.07, 0)
	hall.add_child(ridge_board)
	# 会议桌 + 长凳（堂屋中央）
	var tbl := Node3D.new()
	tbl.name = "MeetingTable"
	hall.add_child(tbl)
	var ts: Vector3 = D["table"]
	var th: float = D["table_h"]
	var top := _box(ts, Color(0.42, 0.31, 0.21))
	top.name = "TableTop"
	top.position = Vector3(0, th - ts.y * 0.5, 0)
	_texture_mesh(top, "wood", Color(0.42, 0.31, 0.21))
	tbl.add_child(top)
	# 厚桌板下加一圈牙板（apron），桌腿加粗并落地拉档——历史会议桌的重量感
	var apron := _box(Vector3(ts.x - 0.10, 0.075, ts.z - 0.10), Color(0.30, 0.21, 0.14))
	apron.position = Vector3(0, th - ts.y - 0.037, 0)
	tbl.add_child(apron)
	for lx in [-ts.x * 0.5 + 0.10, ts.x * 0.5 - 0.10]:
		for lz in [-ts.z * 0.5 + 0.09, ts.z * 0.5 - 0.09]:
			var leg := _box(Vector3(0.085, th - ts.y - 0.02, 0.085), Color(0.31, 0.23, 0.15))
			leg.position = Vector3(float(lx), (th - ts.y - 0.02) * 0.5, float(lz))
			tbl.add_child(leg)
	# 四边落地拉档
	for lz2 in [-ts.z * 0.5 + 0.09, ts.z * 0.5 - 0.09]:
		var rail := _box(Vector3(ts.x - 0.24, 0.05, 0.045), Color(0.27, 0.20, 0.13))
		rail.position = Vector3(0, 0.11, float(lz2))
		tbl.add_child(rail)
	for lx2 in [-ts.x * 0.5 + 0.10, ts.x * 0.5 - 0.10]:
		var rail2 := _box(Vector3(0.045, 0.05, ts.z - 0.22), Color(0.27, 0.20, 0.13))
		rail2.position = Vector3(float(lx2), 0.11, 0)
		tbl.add_child(rail2)
	var bs: Vector3 = D["bench"]
	var bh: float = D["bench_h"]
	var bn := _box(bs, Color(0.47, 0.36, 0.25))
	bn.position = Vector3(0, bh - bs.y * 0.5, -hw.y * 0.5 + 0.18)
	hall.add_child(bn)
	# 马灯×2 + 暖光
	var lamp_m := StandardMaterial3D.new()
	lamp_m.albedo_color = Color(0.95, 0.75, 0.35)
	lamp_m.emission_enabled = true
	lamp_m.emission = Color(1.0, 0.78, 0.42)
	lamp_m.emission_energy_multiplier = 2.0
	var lr: float = D["lamp_r"]
	var lamp_y: float = eave_h + (ridge_h - eave_h) * 0.55
	var lamp2 := _sph(lr * 1.25, Color(0.95, 0.75, 0.35))
	lamp2.material_override = lamp_m
	lamp2.position = Vector3(0, lamp_y, 0)
	hall.add_child(lamp2)
	# 吊杆 + 灯罩，避免“悬浮球”
	var rod := _cyl(0.008, 0.34, Color(0.20, 0.16, 0.12))
	rod.position = Vector3(0, lamp_y + 0.30, 0)
	hall.add_child(rod)
	var shade := _cyl(0.070, 0.07, Color(0.30, 0.24, 0.17))
	shade.position = Vector3(0, lamp_y + 0.10, 0)
	hall.add_child(shade)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 0.50
	light.omni_range = 7.0
	light.shadow_enabled = false
	light.position = Vector3(0, 2.1, 0)
	hall.add_child(light)
	# 人物（复用 FigureV10 原型；自校准缩放至数据身高）
	# V19.1：围桌站位收紧到桌沿 0.3—0.5 m，避免旧版人物贴到侧墙、远离会议桌的“站岗”感
	var seats := [
		{"vp": "VP-M", "x": 1.35, "z": -0.35, "ry": -45.0},
		{"vp": "VP-E", "x": -1.28, "z": 0.05, "ry": 55.0},
		{"vp": "VP-Z", "x": -0.66, "z": -0.90, "ry": 5.0},
		{"vp": "VP-N1", "x": 0.10, "z": -0.98, "ry": -5.0},
		{"vp": "VP-N3", "x": 0.82, "z": -0.93, "ry": -25.0},
		{"vp": "VP-N2", "x": 1.45, "z": 0.48, "ry": -65.0},
	]
	var figs: Dictionary = data.get("figures_v10", {})
	var seat_i := 0
	for s in seats:
		var vp: String = s["vp"]
		var cfg: Dictionary = figs.get(vp, {})
		if cfg.is_empty():
			continue
		var fig := FigureV10.build(cfg)
		fig.name = "Fig_" + vp
		var proc_h: float = maxf(0.4, FigureV10.measured_aabb(fig).size.y)   # 实测程序化身高（自校准，无 magic 常数）
		var target_h: float = float(cfg.get("height_m", 1.7))
		if bool(cfg.get("seated", false)):
			target_h *= 0.78   # 坐姿头高约为站高 78%，修正旧版坐姿人物被拉到 1.7 m
		var k: float = target_h / proc_h
		fig.scale = fig.scale * k          # 保留 bulky 体型（同 V10.1 策略）；缩放后实测身高=目标身高（X6 断言）
		fig.position = Vector3(float(s["x"]), 0.0, float(s["z"]) + hcz)
		fig.rotation_degrees.y = float(s["ry"])
		root.add_child(fig)
		for c in fig.get_children():
			if c is Label3D:
				var tag := c as Label3D
				# 身份牌不能无深度测试地压在脸/帽上；发言者仍由 SpeakRing 与右臂动作强调。
				tag.no_depth_test = false
				tag.font_size = 18
				tag.pixel_size = 0.0018
				tag.outline_size = 6
				tag.position = Vector3(0, 1.92 + 0.06 * float(seat_i), 0.04)
		seat_i += 1
		var area := Area3D.new()
		area.collision_layer = 2
		area.collision_mask = 0
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.32
		cyl.height = 1.7
		cs.shape = cyl
		cs.position.y = 0.85
		area.add_child(cs)
		area.set_meta("viewpoint_id", vp)
		fig.add_child(area)
	# 林聂空位：凳 + 电报纸（人不在场——3/10 1 时电报自平正干溪）
	var chair := _box(Vector3(0.45, 0.5, 0.42), Color(0.50, 0.40, 0.30))
	chair.position = Vector3(1.8, 0.25, 1.9)
	root.add_child(chair)
	var paper := _box(Vector3(0.24, 0.02, 0.17), Color(0.85, 0.8, 0.68))
	paper.position = Vector3(1.8, 0.51, 1.9)
	root.add_child(paper)
	var elb := Label3D.new()
	elb.text = "空位：林彪·聂荣臻\n（3/10 1时建议电自平正干溪）"
	if Fonts.get_font() != null:
		elb.font = Fonts.get_font()
	elb.font_size = 22
	elb.pixel_size = 0.006
	elb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	elb.no_depth_test = true
	elb.position = Vector3(1.8, 1.05, 1.9)
	elb.modulate = Color(0.78, 0.73, 0.62)
	root.add_child(elb)
	# 教学重建标牌（院坝前缘）
	var board := _box(Vector3(0.9, 0.3, 0.04), Color(0.40, 0.31, 0.22))
	board.position = Vector3(-3.4, 0.6, 2.9)
	root.add_child(board)
	var sign := Label3D.new()
	sign.text = "苟坝会议会址（1:1 真实尺度）\n教学重建示意（建筑/陈设/站位无可靠依据）"
	if Fonts.get_font() != null:
		sign.font = Fonts.get_font()
	sign.font_size = 34
	sign.pixel_size = 0.004
	sign.position = Vector3(-3.4, 0.62, 2.93)
	sign.modulate = Color(0.93, 0.88, 0.76)
	root.add_child(sign)
	# 桌面预览相机（真人眼高 1.6m；XR 模式由 XRCamera3D 接管，此相机隐藏）。
	# 机位略后移、保持水平视线，让桌面、六人和后墙同时入镜。
	var cam := Camera3D.new()
	cam.name = "PreviewCamera"
	cam.position = Vector3(0, 1.65, 1.75)
	cam.fov = 62
	cam.basis = Basis.looking_at(Vector3(0, 1.06, -1.55) - cam.position, Vector3.UP)
	cam.environment = viewing_environment()
	root.add_child(cam)
	# 两盏柔和前补光解决单盏马灯造成的帽檐/脸部暗块；不改变暖色马灯叙事。
	for side in [-1.0, 1.0]:
		var fill := OmniLight3D.new()
		fill.name = "MeetingFill_%s" % ("L" if side < 0.0 else "R")
		fill.light_color = Color(0.68, 0.66, 0.60)
		fill.light_energy = 0.18
		fill.omni_range = 5.5
		fill.shadow_enabled = false
		fill.position = Vector3(2.0 * side, 1.72, 2.55)
		root.add_child(fill)
	return root

## Camera-owned environment keeps the meeting independent of the research-room sky.
static func viewing_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.065, 0.070, 0.075)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.66, 0.68, 0.70)
	env.ambient_light_energy = 0.24
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	env.glow_enabled = false
	return env

static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	return _mat(mi, color)

static func _cyl(r: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	mi.mesh = m
	return _mat(mi, color)

static func _sph(r: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	mi.mesh = m
	return _mat(mi, color)

## 程序化材质纹理（无外部贴图）：木纹/灰泥/毛石，消除纯色灰盒感
static var _tex_cache: Dictionary = {}

static func _tex(kind: String, base: Color) -> ImageTexture:
	var key := kind + "|" + str(base)
	if _tex_cache.has(key):
		return _tex_cache[key] as ImageTexture
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	for y in range(n):
		for x in range(n):
			var v := rng.randf_range(-0.035, 0.035)
			var c := Color(base.r + v, base.g + v * 0.95, base.b + v * 0.85)
			if kind == "wood":
				# 横向板缝 + 木纹条带
				if y % 16 < 2:
					c = c.darkened(0.20)
				elif (x + (y / 16) * 7) % 23 == 0:
					c = c.darkened(0.05)
			elif kind == "plaster":
				if rng.randf() < 0.02:
					c = c.darkened(0.05)
			elif kind == "stone":
				if rng.randf() < 0.03:
					c = c.darkened(0.10)
			img.set_pixel(x, y, c)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex

static func _texture_mesh(mi: MeshInstance3D, kind: String, base: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1)
	m.albedo_texture = _tex(kind, base)
	m.roughness = 0.95
	m.uv1_scale = Vector3(2.0, 2.0, 1.0)
	mi.material_override = m

## 三角形山墙（双面可见），宽 width、底边 base_y、顶点 apex_y、平面 z
static func _gable_tri(width: float, base_y: float, apex_y: float, z: float, color: Color, parent: Node3D) -> void:
	var verts := PackedVector3Array([
		Vector3(-width * 0.5, base_y, z),
		Vector3(width * 0.5, base_y, z),
		Vector3(0, apex_y, z),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	parent.add_child(mi)

## 侧山墙三角（YZ 平面）：沿 Z 宽 width、底边 base_y、顶点 apex_y、平面 x
static func _gable_tri_z(width: float, base_y: float, apex_y: float, x: float, color: Color, parent: Node3D) -> void:
	var verts := PackedVector3Array([
		Vector3(x, base_y, -width * 0.5),
		Vector3(x, base_y, width * 0.5),
		Vector3(x, apex_y, 0),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	parent.add_child(mi)

static func _mat(mi: MeshInstance3D, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	mi.material_override = m
	return mi
