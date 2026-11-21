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
	"door_w": 1.2, "door_h": 2.1,            # 前廊门洞（框）
	"table": Vector3(1.8, 0.05, 1.0), "table_h": 0.78,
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
	floor.position = Vector3(0, -0.03, 0)
	hall.add_child(floor)
	# 穿斗式木柱（前后两排×3）
	for cx in [-hw.x * 0.5 + 0.1, 0.0, hw.x * 0.5 - 0.1]:
		for cz in [-hw.y * 0.5 + 0.05, hw.y * 0.5 - 0.05]:
			var col := _cyl(D["column_r"], D["column_h"], Color(0.30, 0.23, 0.16))
			col.position = Vector3(float(cx), D["column_h"] * 0.5, float(cz))
			hall.add_child(col)
	# 墙体：板壁 + 白灰（背面+两侧），正面敞开带门洞框
	var wl: float = D["wall_low_h"]
	var wu: float = D["wall_up_h"]
	var bw := _box(Vector3(hw.x, wl, 0.06), Color(0.52, 0.42, 0.30))
	bw.position = Vector3(0, wl * 0.5, -hw.y * 0.5)
	hall.add_child(bw)
	var bwu := _box(Vector3(hw.x, wu, 0.05), Color(0.86, 0.84, 0.78))
	bwu.position = Vector3(0, wl + wu * 0.5, -hw.y * 0.5)
	hall.add_child(bwu)
	for sx in [-hw.x * 0.5, hw.x * 0.5]:
		var sw := _box(Vector3(0.06, wl, hw.y), Color(0.52, 0.42, 0.30))
		sw.position = Vector3(float(sx), wl * 0.5, 0)
		hall.add_child(sw)
		var swu := _box(Vector3(0.05, wu, hw.y), Color(0.86, 0.84, 0.78))
		swu.position = Vector3(float(sx), wl + wu * 0.5, 0)
		hall.add_child(swu)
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
	var rn := _box(Vector3(hw.x + 0.4, 0.04, slab_len), Color(0.34, 0.36, 0.42))
	rn.position = Vector3(0, (ridge_h + eave_h) * 0.5, -half_run * 0.5)
	rn.rotation_degrees.x = -ang
	roof.add_child(rn)
	var rs := _box(Vector3(hw.x + 0.4, 0.04, slab_len), Color(0.34, 0.36, 0.42))
	rs.position = Vector3(0, (ridge_h + eave_h) * 0.5, half_run * 0.5)
	rs.rotation_degrees.x = ang
	roof.add_child(rs)
	var ridge := _box(Vector3(hw.x + 0.45, 0.05, 0.09), Color(0.30, 0.32, 0.38))
	ridge.name = "Ridge"
	ridge.position = Vector3(0, ridge_h, 0)
	roof.add_child(ridge)
	for ez in [-half_run, half_run]:
		var eb := _box(Vector3(hw.x + 0.42, 0.03, 0.08), Color(0.82, 0.80, 0.74))
		eb.position = Vector3(0, eave_h + 0.02, float(ez))
		roof.add_child(eb)
	# 会议桌 + 长凳（堂屋中央）
	var tbl := Node3D.new()
	tbl.name = "MeetingTable"
	hall.add_child(tbl)
	var ts: Vector3 = D["table"]
	var th: float = D["table_h"]
	var top := _box(ts, Color(0.42, 0.31, 0.21))
	top.position = Vector3(0, th - ts.y * 0.5, 0)
	tbl.add_child(top)
	for lx in [-ts.x * 0.5 + 0.08, ts.x * 0.5 - 0.08]:
		for lz in [-ts.z * 0.5 + 0.06, ts.z * 0.5 - 0.06]:
			var leg := _box(Vector3(0.06, th - ts.y, 0.06), Color(0.33, 0.25, 0.17))
			leg.position = Vector3(float(lx), (th - ts.y) * 0.5, float(lz))
			tbl.add_child(leg)
	var bs: Vector3 = D["bench"]
	var bh: float = D["bench_h"]
	for bz in [-hw.y * 0.5 + 0.35, -0.85]:
		var bn := _box(bs, Color(0.47, 0.36, 0.25))
		bn.position = Vector3(0, bh - bs.y * 0.5, float(bz))
		hall.add_child(bn)
	# 马灯×2 + 暖光
	var lamp_m := StandardMaterial3D.new()
	lamp_m.albedo_color = Color(0.95, 0.75, 0.35)
	lamp_m.emission_enabled = true
	lamp_m.emission = Color(1.0, 0.78, 0.42)
	lamp_m.emission_energy_multiplier = 2.0
	var lr: float = D["lamp_r"]
	var lamp1 := _sph(lr, Color(0.95, 0.75, 0.35))
	lamp1.material_override = lamp_m
	lamp1.position = Vector3(0.7, th + lr * 0.6, 0.2)
	tbl.add_child(lamp1)
	var lamp2 := _sph(lr * 1.3, Color(0.95, 0.75, 0.35))
	lamp2.material_override = lamp_m
	lamp2.position = Vector3(0, eave_h + (ridge_h - eave_h) * 0.55, 0)
	hall.add_child(lamp2)
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.light_color = Color(1.0, 0.78, 0.5)
	light.light_energy = 1.6
	light.omni_range = 7.0
	light.shadow_enabled = false
	light.position = Vector3(0, 2.1, 0)
	hall.add_child(light)
	# 人物（复用 FigureV10 原型；自校准缩放至数据身高）
	var seats := [
		{"vp": "VP-M", "x": 2.3, "z": 0.0, "ry": -90.0},
		{"vp": "VP-E", "x": -2.3, "z": 0.0, "ry": 90.0},
		{"vp": "VP-Z", "x": -1.5, "z": -0.95, "ry": 0.0},
		{"vp": "VP-N1", "x": 0.2, "z": -0.95, "ry": 0.0},
		{"vp": "VP-N2", "x": -0.7, "z": -0.95, "ry": 0.0},
		{"vp": "VP-N3", "x": 1.1, "z": -0.95, "ry": 0.0},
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
		var k: float = target_h / proc_h
		fig.scale = fig.scale * k          # 保留 bulky 体型（同 V10.1 策略）；缩放后实测身高=目标身高（X6 断言）
		fig.position = Vector3(float(s["x"]), 0.0, float(s["z"]) + hcz)
		fig.rotation_degrees.y = float(s["ry"])
		root.add_child(fig)
		for c in fig.get_children():
			if c is Label3D:
				(c as Label3D).position.y += 0.07 * float(seat_i)   # 身份牌逐席错位（米制）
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
	# 桌面预览相机（真人眼高 1.6m；XR 模式由 XRCamera3D 接管，此相机隐藏）
	var cam := Camera3D.new()
	cam.name = "PreviewCamera"
	cam.position = Vector3(0, 1.6, 4.0)
	cam.rotation_degrees.x = -12.0
	cam.fov = 70
	root.add_child(cam)
	return root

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

static func _mat(mi: MeshInstance3D, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	mi.material_override = m
	return mi
