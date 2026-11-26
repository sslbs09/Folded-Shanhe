extends RefCounted
class_name FigureV10
## V19 人物重制：连续形体的低模红军会议人物（教学用，非高精历史复原）。
##
## 识别优先级：① 一眼是红军（灰蓝军装 + 红领章 + 八角帽红五星 + 绑腿）
##            ② 一眼是人（头/颈/肩/胸/腰/胯/大腿/小腿/手比例正确，肩颈连续）
##            ③ 一眼看出当前发言者（足下光环 + 右手发言手势 + 头部注视）
##            ④ 最小个体差异（体型/年龄感/眼镜/胡须/帽/坐姿/姿态）
##
## 与 V10/V14 的区别：不再用方块+圆柱拼装；躯干为车削连续体（腰收→胸张→肩斜→颈收），
## 四肢为锥形回转体在关节处相接，手掌有掌+指结构，坐姿大腿水平、小腿垂直、手落膝上。
## 技术路线调查结论见 docs/V19_苟坝人物与场景来源说明.md（外部 CC0 资产 vs 程序化：取程序化）。
##
## 诚实边界：程序化低模，不拟真面部；服装与姿态为教学艺术重建，无逐件史料依据。
## 几何在“米”尺度构建（站立≈1.72 m，坐姿≈1.30 m），调用方按目标身高/实测 AABB 自校准。
## 保持 API：build(cfg) / measured_aabb(root) / set_speaking(root,bool) / gaze_at(root,target)。
## 保留节点名：HeadPivot（注视）、ArmR（发言手势）、SpeakRing（发言光环）、RedStar（帽徽）。

const PROC_STANDING_H := 1.72
const PROC_SEATED_H := 1.30

const C_SKIN := Color(0.80, 0.65, 0.54)
const C_SKIN_DARK := Color(0.66, 0.52, 0.42)
const C_HAIR := Color(0.10, 0.09, 0.08)
const C_BELT := Color(0.24, 0.19, 0.14)
const C_BOOT := Color(0.16, 0.14, 0.12)
const C_STAR := Color(0.78, 0.10, 0.08)
const C_COLLAR := Color(0.62, 0.16, 0.13)
const C_BRASS := Color(0.72, 0.58, 0.30)
const C_PUTTEE := Color(0.60, 0.57, 0.48)
const C_EYE := Color(0.12, 0.10, 0.09)

# 共享材质缓存（同色一份材质 = 一次状态切换；draw call 仍按网格数）
static var _mat_cache: Dictionary = {}

static func _mat(color: Color, emissive: Color = Color(0, 0, 0)) -> StandardMaterial3D:
	var key := color.to_html() + "|" + emissive.to_html()
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.92
	if emissive != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = emissive
		m.emission_energy_multiplier = 0.35
	_mat_cache[key] = m
	return m

static func measured_aabb(root: Node3D) -> AABB:
	var merged := AABB()
	var first := true
	for c in root.get_children():
		var sub := _aabb_recurse(c, Transform3D.IDENTITY)
		if sub.size.x >= 0.0:
			if first:
				merged = sub
				first = false
			else:
				merged = merged.merge(sub)
	return merged

static func _aabb_recurse(n: Node, xf: Transform3D) -> AABB:
	var local_xf := xf
	if n is Node3D:
		local_xf = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		return local_xf * (n as MeshInstance3D).get_aabb()
	var merged := AABB()
	var first := true
	for c in n.get_children():
		var sub := _aabb_recurse(c, local_xf)
		if sub.size.x >= 0.0:
			if first:
				merged = sub
				first = false
			else:
				merged = merged.merge(sub)
	if first:
		return AABB(Vector3.ZERO, Vector3(-1, -1, -1))
	return merged

static func build(cfg: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Fig_" + str(cfg.get("person_id", "?"))
	var seated: bool = bool(cfg.get("seated", false))
	var coat := _c(cfg.get("coat", [0.42, 0.45, 0.50]))
	var trouser := coat.darkened(0.18)
	var bulky: bool = bool(cfg.get("bulky", false))

	if seated:
		_build_seated(root, cfg, coat, trouser)
	else:
		_build_standing(root, cfg, coat, trouser)
	if bulky:
		# 朱德：宽肩厚实（存世照片通识）——横向加宽，纵向不变
		var scale := root.scale
		root.scale = Vector3(scale.x * 1.12, scale.y, scale.z * 1.10)

	# 足下发言光环（默认隐藏）
	var ring := _torus(0.26, 0.035, Color(0.92, 0.76, 0.32))
	ring.name = "SpeakRing"
	ring.position.y = 0.018
	ring.visible = false
	root.add_child(ring)

	# 身份牌（教学艺术重建注明；房间内由会议脚本统一隐藏）
	var lb := Label3D.new()
	lb.text = str(cfg.get("display", "")) + "（教学艺术重建）"
	if Fonts.get_font() != null:
		lb.font = Fonts.get_font()
	lb.font_size = 22
	lb.pixel_size = 0.0022
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position.y = 1.95 if not seated else 1.55
	lb.modulate = Color(0.92, 0.87, 0.74)
	root.add_child(lb)
	root.set_meta("figure_display", str(cfg.get("display", "")))
	return root

# ---------------------------------------------------------------- 车削体几何核心

## profile: 数组，每项 [y, rx, rz]；segs=径向段数；xform=局部变换。
## 生成椭圆截面回转体——腰收/胸张/肩斜/颈收一次成型，无方块圆柱拼装感。
static func _lathe_mi(profile: Array, segs: int, xform: Transform3D, color: Color) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for ring in profile:
		var y: float = ring[0]
		var rx: float = ring[1]
		var rz: float = ring[2]
		for i in range(segs):
			var a := TAU * float(i) / float(segs)
			verts.append(xform * Vector3(cos(a) * rx, y, sin(a) * rz))
	var n := profile.size()
	for j in range(n - 1):
		for i in range(segs):
			var a := j * segs + i
			var b := j * segs + (i + 1) % segs
			var c := (j + 1) * segs + (i + 1) % segs
			var d := (j + 1) * segs + i
			idx.append_array(PackedInt32Array([a, b, d, b, c, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	return mi

static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = _mat(color)
	return mi

static func _sph(r: float, color: Color, seg: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = seg
	m.rings = seg / 2
	mi.mesh = m
	mi.material_override = _mat(color)
	return mi

static func _torus(ring_r: float, tube: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := TorusMesh.new()
	m.inner_radius = ring_r - tube
	m.outer_radius = ring_r
	m.rings = 20
	m.ring_segments = 6
	mi.mesh = m
	mi.material_override = _mat(color)
	return mi

## 手掌（掌 + 四指块 + 拇指），低模可辨识的手
static func _hand_mi(color: Color) -> MeshInstance3D:
	# 用一个合并 ArrayMesh：掌(0.055,0.085,0.034) + 指块 + 拇指
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	# 掌
	var palm := PackedVector3Array([
		Vector3(-0.028, -0.042, -0.020), Vector3(0.028, -0.042, -0.020), Vector3(0.028, -0.042, 0.020), Vector3(-0.028, -0.042, 0.020),
		Vector3(-0.028, 0.042, -0.020), Vector3(0.028, 0.042, -0.020), Vector3(0.028, 0.042, 0.020), Vector3(-0.028, 0.042, 0.020)])
	# 指尖指节（合并成两块：并拢四指）
	var fingers := PackedVector3Array([
		Vector3(-0.026, -0.078, -0.018), Vector3(0.026, -0.078, -0.018), Vector3(0.026, -0.078, 0.018), Vector3(-0.026, -0.078, 0.018),
		Vector3(-0.026, -0.042, -0.020), Vector3(0.026, -0.042, -0.020), Vector3(0.026, -0.042, 0.020), Vector3(-0.026, -0.042, 0.020)])
	var thumb := PackedVector3Array([
		Vector3(0.026, -0.030, 0.012), Vector3(0.048, -0.022, 0.020), Vector3(0.048, -0.022, 0.042), Vector3(0.026, -0.030, 0.040),
		Vector3(0.026, 0.010, 0.012), Vector3(0.048, 0.018, 0.020), Vector3(0.048, 0.018, 0.042), Vector3(0.026, 0.010, 0.040)])
	var base := 0
	for block in [palm, fingers, thumb]:
		verts.append_array(block)
		# 8 顶点盒体面
		var faces := [0, 1, 2, 0, 2, 3, 4, 6, 5, 4, 7, 6, 0, 4, 5, 0, 5, 1, 1, 5, 6, 1, 6, 2, 2, 6, 7, 2, 7, 3, 3, 7, 4, 3, 4, 0]
		for f in faces:
			idx.append(base + f)
		base += 8
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	return mi

# ---------------------------------------------------------------- 站姿

static func _build_standing(root: Node3D, cfg: Dictionary, coat: Color, trouser: Color) -> void:
	# ---- 腿（裤腿 + 绑腿 + 布鞋）：大腿 lathe 到膝，小腿垂直
	for side in [-1.0, 1.0]:
		var thigh := _lathe_mi([
			[0.46, 0.074, 0.072],
			[0.56, 0.082, 0.078],
			[0.88, 0.092, 0.088],
		], 8, Transform3D(Basis(), Vector3(side * 0.095, 0.0, 0.0)), trouser)
		thigh.name = "Thigh"
		root.add_child(thigh)
		var shin := _lathe_mi([
			[0.075, 0.052, 0.052],
			[0.26, 0.056, 0.055],
			[0.46, 0.062, 0.060],
		], 8, Transform3D(Basis(), Vector3(side * 0.095, 0.0, 0.0)), C_PUTTEE)
		shin.name = "Shin"
		root.add_child(shin)
		var boot := _box(Vector3(0.115, 0.085, 0.27), C_BOOT)
		boot.name = "Boot"
		boot.position = Vector3(side * 0.095, 0.042, 0.03)
		root.add_child(boot)

	# ---- 军装躯干（连续车削：衣摆→腰收→胸张→肩斜→颈收）
	var tunic := _lathe_mi([
		[0.84, 0.190, 0.138],
		[0.90, 0.192, 0.138],
		[1.00, 0.170, 0.124],
		[1.10, 0.174, 0.130],
		[1.24, 0.196, 0.140],
		[1.36, 0.205, 0.138],
		[1.43, 0.175, 0.120],
		[1.47, 0.088, 0.078],
	], 10, Transform3D(), coat)
	tunic.name = "Tunic"
	root.add_child(tunic)
	# 三角肌块面（肩→臂过渡，消除“直筒插棍”）
	for side in [-1.0, 1.0]:
		var delt := _sph(0.074, coat, 8)
		delt.name = "Deltoid"
		delt.position = Vector3(side * 0.192, 1.365, 0.0)
		delt.scale = Vector3(1.05, 0.85, 0.95)
		root.add_child(delt)
	# 腰带 + 铜扣
	var belt := _lathe_mi([
		[1.005, 0.176, 0.128],
		[1.055, 0.176, 0.128],
	], 10, Transform3D(), C_BELT)
	belt.name = "Belt"
	root.add_child(belt)
	var buckle := _box(Vector3(0.05, 0.045, 0.014), C_BRASS)
	buckle.position = Vector3(0, 1.03, 0.128)
	root.add_child(buckle)
	# 红领章（立领两侧）
	for side in [-1.0, 1.0]:
		var tab := _box(Vector3(0.036, 0.05, 0.012), C_COLLAR)
		tab.position = Vector3(side * 0.048, 1.445, 0.085)
		tab.rotation_degrees.z = side * -8.0
		root.add_child(tab)
	# 胸袋（中山装式两贴袋，正面）
	for side in [-1.0, 1.0]:
		var pocket := _box(Vector3(0.075, 0.055, 0.012), coat.darkened(0.05))
		pocket.position = Vector3(side * 0.085, 1.22, 0.128)
		root.add_child(pocket)

	# ---- 左臂（静态自然垂落）
	_build_arm(root, -1.0, false, coat, coat.darkened(0.06))
	# ---- 右臂（ArmR 枢轴：发言手势用）
	_build_arm(root, 1.0, true, coat, coat.darkened(0.06))

	# ---- 头
	_build_head(root, cfg, 1.50, coat)

# ---------------------------------------------------------------- 坐姿（王稼祥：长凳 + 手落膝上）

static func _build_seated(root: Node3D, cfg: Dictionary, coat: Color, trouser: Color) -> void:
	# 长凳（坐姿人物自带；坐得进凳面：臀高=凳面 0.44）
	var bench := _box(Vector3(0.50, 0.06, 0.38), Color(0.40, 0.31, 0.22))
	bench.name = "Bench"
	bench.position.y = 0.44
	root.add_child(bench)
	for side in [-1.0, 1.0]:
		var leg := _box(Vector3(0.06, 0.41, 0.32), Color(0.28, 0.21, 0.14))
		leg.position = Vector3(side * 0.19, 0.205, 0)
		root.add_child(leg)

	# 大腿水平（髋 z=0 → 膝 z=0.42），小腿垂直落地，脚平放
	for side in [-1.0, 1.0]:
		var thigh := _lathe_mi([
			[0.0, 0.090, 0.086],
			[0.20, 0.086, 0.082],
			[0.42, 0.078, 0.075],
		], 8, Transform3D(Basis.from_euler(Vector3(deg_to_rad(90), 0, 0)), Vector3(side * 0.095, 0.52, 0.0)), trouser)
		thigh.name = "Thigh"
		root.add_child(thigh)
		var shin := _lathe_mi([
			[0.06, 0.060, 0.060],
			[0.30, 0.064, 0.063],
			[0.50, 0.066, 0.064],
		], 8, Transform3D(Basis(), Vector3(side * 0.095, 0.0, 0.42)), C_PUTTEE)
		shin.name = "Shin"
		root.add_child(shin)
		var boot := _box(Vector3(0.115, 0.09, 0.26), C_BOOT)
		boot.position = Vector3(side * 0.095, 0.045, 0.44)
		root.add_child(boot)

	# 军装躯干（坐姿缩短版，肩在 0.97）
	var tunic := _lathe_mi([
		[0.48, 0.190, 0.138],
		[0.56, 0.172, 0.126],
		[0.66, 0.176, 0.132],
		[0.80, 0.198, 0.142],
		[0.92, 0.205, 0.138],
		[0.99, 0.175, 0.120],
		[1.03, 0.088, 0.078],
	], 10, Transform3D(), coat)
	tunic.name = "Tunic"
	root.add_child(tunic)
	for side in [-1.0, 1.0]:
		var delt := _sph(0.068, coat, 8)
		delt.name = "Deltoid"
		delt.position = Vector3(side * 0.19, 0.925, 0.0)
		delt.scale = Vector3(1.05, 0.85, 0.95)
		root.add_child(delt)
	var belt := _lathe_mi([
		[0.575, 0.176, 0.128],
		[0.625, 0.176, 0.128],
	], 10, Transform3D(), C_BELT)
	belt.name = "Belt"
	root.add_child(belt)
	for side in [-1.0, 1.0]:
		var tab := _box(Vector3(0.036, 0.05, 0.012), C_COLLAR)
		tab.position = Vector3(side * 0.048, 1.005, 0.085)
		tab.rotation_degrees.z = side * -8.0
		root.add_child(tab)

	# 坐姿手臂：上臂下垂、肘前弯、手落膝上（手与膝接触，不悬空）
	for side in [-1.0, 1.0]:
		var upper := _lathe_mi([
			[0.0, 0.068, 0.066],
			[-0.12, 0.061, 0.059],
			[-0.22, 0.054, 0.052],
		], 8, Transform3D(Basis(), Vector3(side * 0.205, 0.97, 0.04)), coat)
		upper.name = "UpperArm"
		root.add_child(upper)
		# 前臂前斜（肘 0.75 → 手 0.56）
		var fore_xform := Transform3D(Basis.from_euler(Vector3(deg_to_rad(58), 0, 0)), Vector3(side * 0.205, 0.75, 0.06))
		var fore := _lathe_mi([
			[0.0, 0.052, 0.050],
			[-0.10, 0.048, 0.046],
			[-0.20, 0.044, 0.042],
		], 8, fore_xform, coat.darkened(0.06))
		fore.name = "Forearm"
		root.add_child(fore)
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = Vector3(side * 0.175, 0.57, 0.24)
		hand.rotation_degrees.x = -70.0
		root.add_child(hand)

	_build_head(root, cfg, 1.06, coat)

# ---------------------------------------------------------------- 手臂（站姿）

static func _build_arm(root: Node3D, side: float, pivoted: bool, coat: Color, coat_dark: Color) -> void:
	if pivoted:
		var arm := Node3D.new()
		arm.name = "ArmR"
		arm.position = Vector3(side * 0.205, 1.40, 0.0)
		root.add_child(arm)
		var upper := _lathe_mi([
			[0.02, 0.068, 0.066],
			[-0.12, 0.061, 0.059],
			[-0.28, 0.052, 0.050],
		], 8, Transform3D(), coat)
		upper.name = "UpperArm"
		arm.add_child(upper)
		var elbow := Node3D.new()
		elbow.name = "Elbow"
		elbow.position = Vector3(0, -0.28, 0.0)
		arm.add_child(elbow)
		var fore := _lathe_mi([
			[0.0, 0.052, 0.050],
			[-0.12, 0.047, 0.045],
			[-0.24, 0.043, 0.041],
		], 8, Transform3D(), coat_dark)
		fore.name = "Forearm"
		elbow.add_child(fore)
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = Vector3(0, -0.26, 0.02)
		elbow.add_child(hand)
	else:
		var upper := _lathe_mi([
			[1.42, 0.068, 0.066],
			[1.28, 0.061, 0.059],
			[1.12, 0.052, 0.050],
		], 8, Transform3D(Basis(), Vector3(side * 0.205, 0.0, 0.0)), coat)
		upper.name = "UpperArm"
		root.add_child(upper)
		var fore := _lathe_mi([
			[1.12, 0.052, 0.050],
			[0.98, 0.047, 0.045],
			[0.86, 0.043, 0.041],
		], 8, Transform3D(Basis(), Vector3(side * 0.205, 0.0, 0.02)), coat_dark)
		fore.name = "Forearm"
		root.add_child(fore)
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = Vector3(side * 0.205, 0.83, 0.03)
		root.add_child(hand)

# ---------------------------------------------------------------- 头与帽

static func _build_head(root: Node3D, cfg: Dictionary, head_y: float, coat: Color) -> void:
	var pivot := Node3D.new()
	pivot.name = "HeadPivot"
	pivot.position.y = head_y
	root.add_child(pivot)

	# 颈（与肩胸连续过渡）
	var neck := _lathe_mi([
		[-0.09, 0.050, 0.048],
		[0.0, 0.055, 0.052],
	], 8, Transform3D(), C_SKIN_DARK)
	pivot.add_child(neck)

	# 颅骨（车削蛋形：下巴→颊→颅顶；头高≈肩宽的一半，避免“球头”）
	var skull := _lathe_mi([
		[-0.02, 0.058, 0.054],
		[0.03, 0.076, 0.072],
		[0.09, 0.088, 0.083],
		[0.15, 0.089, 0.084],
		[0.20, 0.080, 0.077],
		[0.245, 0.048, 0.046],
	], 10, Transform3D(), C_SKIN)
	skull.name = "Skull"
	pivot.add_child(skull)

	# 五官（低模表达；随颅骨收口）
	for side in [-1.0, 1.0]:
		var eye := _box(Vector3(0.016, 0.009, 0.008), C_EYE)
		eye.position = Vector3(side * 0.033, 0.115, 0.082)
		pivot.add_child(eye)
		var ear := _lathe_mi([
			[0.0, 0.019, 0.019],
			[0.040, 0.017, 0.017],
		], 6, Transform3D(Basis(), Vector3(side * 0.083, 0.105, 0.0)), C_SKIN_DARK)
		pivot.add_child(ear)
	var nose := _box(Vector3(0.014, 0.028, 0.020), C_SKIN_DARK)
	nose.position = Vector3(0, 0.092, 0.086)
	pivot.add_child(nose)
	var mouth := _box(Vector3(0.034, 0.007, 0.008), Color(0.42, 0.24, 0.20))
	mouth.position = Vector3(0, 0.058, 0.078)
	pivot.add_child(mouth)

	# 个体差异：发型 / 眼镜 / 胡须
	if bool(cfg.get("long_hair", false)):
		# 毛泽东：长发披脑后（长征期影像通识）
		var hair := _lathe_mi([
			[0.06, 0.093, 0.088],
			[0.16, 0.091, 0.086],
			[0.22, 0.076, 0.073],
			[0.25, 0.048, 0.046],
		], 10, Transform3D(), C_HAIR)
		pivot.add_child(hair)
		var nape := _lathe_mi([
			[-0.10, 0.084, 0.080],
			[-0.02, 0.091, 0.086],
			[0.06, 0.093, 0.088],
		], 10, Transform3D(), C_HAIR)
		nape.position = Vector3(0, -0.02, -0.02)
		pivot.add_child(nape)
	elif not bool(cfg.get("cap", false)):
		# 无帽短发（张闻天/陈云）
		var hair := _lathe_mi([
			[0.12, 0.092, 0.087],
			[0.20, 0.085, 0.081],
			[0.24, 0.058, 0.056],
		], 10, Transform3D(), C_HAIR)
		pivot.add_child(hair)

	if bool(cfg.get("glasses", false)):
		for side in [-1.0, 1.0]:
			var lens := _torus(0.028, 0.005, Color(0.16, 0.16, 0.18))
			lens.position = Vector3(side * 0.033, 0.115, 0.086)
			lens.rotation_degrees.x = 90.0
			pivot.add_child(lens)
		var bridge := _box(Vector3(0.022, 0.005, 0.005), Color(0.16, 0.16, 0.18))
		bridge.position = Vector3(0, 0.117, 0.092)
		pivot.add_child(bridge)

	if bool(cfg.get("beard", false)):
		# 周恩来：下颌短须（长征期通识；程度无精确记载，教学重建）
		var beard := _lathe_mi([
			[0.0, 0.064, 0.060],
			[0.06, 0.074, 0.070],
		], 8, Transform3D(Basis(), Vector3(0, 0.0, 0.012)), C_HAIR)
		pivot.add_child(beard)

	if bool(cfg.get("cap", false)):
		_build_cap(pivot, coat)

## 八角帽：8 边帽墙 + 帽檐 + 前遮阳 + 红五角星（节点名 RedStar 自检要求）
static func _build_cap(pivot: Node3D, coat: Color) -> void:
	var cap_color := coat.darkened(0.12)
	var crown := _lathe_mi([
		[0.19, 0.083, 0.080],
		[0.25, 0.080, 0.078],
		[0.29, 0.056, 0.054],
	], 8, Transform3D(), cap_color)
	pivot.add_child(crown)
	var band := _lathe_mi([
		[0.185, 0.085, 0.082],
		[0.205, 0.085, 0.082],
	], 8, Transform3D(), cap_color.darkened(0.25))
	pivot.add_child(band)
	var visor := _box(Vector3(0.15, 0.012, 0.070), cap_color.darkened(0.30))
	visor.position = Vector3(0, 0.195, 0.098)
	visor.rotation_degrees.x = 8.0
	pivot.add_child(visor)
	# 红五星（挤出式，双面可见）
	var star_holder := Node3D.new()
	star_holder.name = "RedStar"
	star_holder.position = Vector3(0, 0.232, 0.082)
	var star := MeshInstance3D.new()
	star.mesh = _star_mesh(0.032, 0.014, 0.008)
	star.material_override = _mat(C_STAR, C_STAR)
	star_holder.add_child(star)
	pivot.add_child(star_holder)

# ---------------------------------------------------------------- API

static func set_speaking(root: Node3D, speaking: bool) -> void:
	var ring := root.get_node_or_null("SpeakRing")
	if ring != null:
		(ring as MeshInstance3D).visible = speaking
	# 发言手势：右手抬起前指（肘屈），不机械摆动；停止时缓回
	var arm := root.get_node_or_null("ArmR") as Node3D
	if arm == null:
		return
	var tw: Tween = root.get_meta("speak_tween", null) as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	var elbow := arm.get_node_or_null("Elbow") as Node3D
	var t := root.create_tween()
	t.set_parallel(true)
	if speaking:
		t.tween_property(arm, "rotation", Vector3(0.45, 0.0, -0.30), 0.45).set_ease(Tween.EASE_OUT)
		if elbow != null:
			t.tween_property(elbow, "rotation", Vector3(-1.1, 0.0, 0.0), 0.45).set_ease(Tween.EASE_OUT)
	else:
		t.tween_property(arm, "rotation", Vector3.ZERO, 0.35)
		if elbow != null:
			t.tween_property(elbow, "rotation", Vector3.ZERO, 0.35)
	root.set_meta("speak_tween", t)

static func gaze_at(root: Node3D, world_target: Vector3) -> void:
	var hp := root.get_node_or_null("HeadPivot") as Node3D
	if hp == null:
		return
	var dir := world_target - hp.global_position
	if dir.length() < 0.05:
		return
	var yaw := rad_to_deg(atan2(dir.x, dir.z)) - root.rotation.y
	hp.rotation.y = clampf(wrapf(yaw, -180, 180), -60, 60) * 0.6
	hp.rotation.x = clampf(-rad_to_deg(asin(dir.y / dir.length())) * 0.4, -20, 20)

# ---------------------------------------------------------------- 几何工具

static func _c(a) -> Color:
	var arr: Array = a
	return Color(float(arr[0]), float(arr[1]), float(arr[2]))

## 五角星（挤出 0.008 m），正面朝 +Z
static func _star_mesh(r_out: float, r_in: float, depth: float) -> ArrayMesh:
	var pts: Array[Vector2] = []
	for i in range(10):
		var ang := -PI * 0.5 + float(i) * PI / 5.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(Vector2(cos(ang) * r, sin(ang) * r))
	var verts: Array[Vector3] = []
	var zf := depth * 0.5
	var zb := -depth * 0.5
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		verts.append(Vector3(0, 0, zf))
		verts.append(Vector3(a.x, a.y, zf))
		verts.append(Vector3(b.x, b.y, zf))
	for i in range(pts.size()):
		var a2 := pts[i]
		var b2 := pts[(i + 1) % pts.size()]
		verts.append(Vector3(0, 0, zb))
		verts.append(Vector3(b2.x, b2.y, zb))
		verts.append(Vector3(a2.x, a2.y, zb))
	for i in range(pts.size()):
		var a3 := pts[i]
		var b3 := pts[(i + 1) % pts.size()]
		var c3 := pts[(i + 2) % pts.size()]
		verts.append(Vector3(a3.x, a3.y, zb))
		verts.append(Vector3(b3.x, b3.y, zb))
		verts.append(Vector3(c3.x, c3.y, zb))
		verts.append(Vector3(a3.x, a3.y, zf))
		verts.append(Vector3(b3.x, b3.y, zf))
		verts.append(Vector3(c3.x, c3.y, zf))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
