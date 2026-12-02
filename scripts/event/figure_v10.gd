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

const C_SKIN := Color(0.76, 0.60, 0.47)
const C_SKIN_DARK := Color(0.62, 0.47, 0.36)
const C_HAIR := Color(0.10, 0.09, 0.08)
const C_BELT := Color(0.24, 0.19, 0.14)
const C_BOOT := Color(0.13, 0.11, 0.09)
const C_STAR := Color(0.78, 0.10, 0.08)
const C_COLLAR := Color(0.62, 0.16, 0.13)
const C_BRASS := Color(0.72, 0.58, 0.30)
const C_PUTTEE := Color(0.56, 0.53, 0.44)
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
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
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
	# 六人靠体型区分（非配件）：张闻天清瘦、陈云稍矮、周恩来瘦长、朱德宽厚、王稼祥病弱
	var w := 1.0
	match str(cfg.get("person_id", "")):
		"zhang_wentian": w = 0.90
		"chen_yun": w = 0.94
		"zhou_enlai": w = 0.97
		"zhu_de": w = 1.12
		"wang_jiaxiang": w = 0.95
		_: w = 1.0
	var scale := root.scale
	root.scale = Vector3(scale.x * w, scale.y, scale.z * w)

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
	# V19.1：统一提高径向细分（8→12、10→15），消除低模人物身上明显的多边形棱面
	var radial := maxi(12, int(round(float(segs) * 1.5)))
	for ring in profile:
		var y: float = ring[0]
		var rx: float = ring[1]
		var rz: float = ring[2]
		for i in range(radial):
			var a := TAU * float(i) / float(radial)
			verts.append(xform * Vector3(cos(a) * rx, y, sin(a) * rz))
	var n := profile.size()
	for j in range(n - 1):
		for i in range(radial):
			var a := j * radial + i
			var b := j * radial + (i + 1) % radial
			var c := (j + 1) * radial + (i + 1) % radial
			var d := (j + 1) * radial + i
			idx.append_array(PackedInt32Array([a, b, d, b, c, d]))
	# 封闭两端：否则袖口、裤脚会露出空心管口，近看就是一圈锯齿
	for ring_i in [0, n - 1]:
		if float(profile[ring_i][1]) <= 0.002:
			continue
		var center_i := verts.size()
		verts.append(xform * Vector3(0, float(profile[ring_i][0]), 0))
		for i in range(radial):
			var r0: int = int(ring_i) * radial + i
			var r1: int = int(ring_i) * radial + (i + 1) % radial
			idx.append_array(PackedInt32Array([center_i, r1, r0]))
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

## 五指手：掌 + 四根独立指（分节感）+ 侧拇指，合并为一个 Mesh
static func _hand_mi(color: Color) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	_append_box(verts, idx, Vector3(0, 0, 0), Vector3(0.058, 0.084, 0.024))          # 掌
	for i in range(4):
		var fx := -0.021 + float(i) * 0.014
		var fl := 0.038
		if i == 0 or i == 3:
			fl = 0.032                                  # 食指/小指略短
		_append_box(verts, idx, Vector3(fx, -0.062, 0.0), Vector3(0.011, fl, 0.017))  # 四指
	_append_box(verts, idx, Vector3(0.041, -0.012, 0.004), Vector3(0.020, 0.034, 0.017)) # 拇指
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

## 布鞋：鞋帮 + 鞋面 + 圆弧鞋头 + 薄鞋底，避免一块长方体的“木鞋”感
static func _build_boot(root: Node3D, at: Vector3) -> void:
	var shaft := _lathe_mi([
		[0.055, 0.048, 0.052],
		[0.11, 0.050, 0.055],
		[0.145, 0.046, 0.050],
	], 10, Transform3D(Basis(), at), C_BOOT)
	shaft.name = "Boot"
	root.add_child(shaft)
	var foot := _box(Vector3(0.096, 0.062, 0.185), C_BOOT)
	foot.position = at + Vector3(0, 0.036, 0.055)
	root.add_child(foot)
	var toe := _sph(0.050, C_BOOT, 10)
	toe.position = at + Vector3(0, 0.034, 0.142)
	toe.scale = Vector3(0.96, 0.62, 0.72)
	root.add_child(toe)
	var sole := _box(Vector3(0.100, 0.012, 0.205), C_BOOT.darkened(0.35))
	sole.position = at + Vector3(0, 0.006, 0.066)
	root.add_child(sole)

## 任意两点之间的锥形肢体段：从 a 到 b，两端半径 r1/r2，避免圆柱直插的断裂感
static func _limb(parent: Node3D, a: Vector3, b: Vector3, r1: float, r2: float, color: Color, segs: int = 10) -> MeshInstance3D:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return null
	var dir := d / length
	var axis := Vector3.UP.cross(dir)
	if axis.length() < 0.0001:
		axis = Vector3.RIGHT
	var basis := Basis(axis.normalized(), Vector3.UP.angle_to(dir))
	var profile := [
		[0.0, r1, r1],
		[length * 0.5, lerpf(r1, r2, 0.45), lerpf(r1, r2, 0.45)],
		[length, r2, r2],
	]
	var mi := _lathe_mi(profile, segs, Transform3D(basis, a), color)
	parent.add_child(mi)
	return mi

## 上臂袖管：顶端收小、袖山处鼓出、肘部收细——一个连续形体，肩头不再是“球”也不是“衣架”
static func _sleeve_upper(parent: Node3D, a: Vector3, b: Vector3, color: Color) -> MeshInstance3D:
	var d := b - a
	var length := d.length()
	var dir := d / maxf(length, 0.001)
	var axis := Vector3.UP.cross(dir)
	if axis.length() < 0.0001:
		axis = Vector3.RIGHT
	var basis := Basis(axis.normalized(), Vector3.UP.angle_to(dir))
	var mi := _lathe_mi([
		[0.0, 0.030, 0.029],
		[0.045, 0.058, 0.056],
		[0.13, 0.060, 0.057],
		[length * 0.85, 0.053, 0.050],
		[length, 0.049, 0.047],
	], 12, Transform3D(basis, a), color)
	parent.add_child(mi)
	return mi

## 轴向盒体拼接到 verts/idx（局部原点为盒心）
static func _append_box(verts: PackedVector3Array, idx: PackedInt32Array, c: Vector3, s: Vector3) -> void:
	var base := verts.size()
	for dx in [-0.5, 0.5]:
		for dy in [-0.5, 0.5]:
			for dz in [-0.5, 0.5]:
				verts.append(c + Vector3(dx * s.x, dy * s.y, dz * s.z))
	var faces := [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]
	for f in faces:
		idx.append(base + f)

# ---------------------------------------------------------------- 站姿

static func _build_standing(root: Node3D, cfg: Dictionary, coat: Color, trouser: Color) -> void:
	# ---- 腿（裤腿 + 绑腿 + 布鞋）：大腿到膝，小腿垂直，鞋头有圆弧转折
	for side in [-1.0, 1.0]:
		var thigh := _lathe_mi([
			[0.44, 0.070, 0.068],
			[0.56, 0.084, 0.080],
			[0.88, 0.098, 0.092],
		], 10, Transform3D(Basis(), Vector3(side * 0.095, 0.0, 0.0)), trouser)
		thigh.name = "Thigh"
		root.add_child(thigh)
		var shin := _lathe_mi([
			[0.070, 0.048, 0.048],
			[0.22, 0.055, 0.054],
			[0.36, 0.064, 0.062],
			[0.46, 0.070, 0.068],
		], 10, Transform3D(Basis(), Vector3(side * 0.095, 0.0, 0.0)), C_PUTTEE)
		shin.name = "Shin"
		root.add_child(shin)
		_build_boot(root, Vector3(side * 0.095, 0.0, 0.02))

	# 胯部连接体：填住两腿之间的空隙，避免“两根裤管插在衣摆下”
	var pelvis := _lathe_mi([
		[0.78, 0.130, 0.104],
		[0.86, 0.158, 0.112],
		[0.94, 0.150, 0.108],
	], 12, Transform3D(), trouser)
	pelvis.name = "Pelvis"
	root.add_child(pelvis)

	# ---- 军装躯干（连续车削：衣摆→腰收→胸张→肩斜→颈收）
	var tunic := _lathe_mi([
		[0.84, 0.192, 0.140],
		[0.90, 0.194, 0.140],
		[1.00, 0.168, 0.122],
		[1.10, 0.176, 0.130],
		[1.24, 0.192, 0.138],
		[1.34, 0.201, 0.138],
		[1.405, 0.190, 0.128],
		[1.445, 0.120, 0.094],
		[1.47, 0.086, 0.076],
	], 12, Transform3D(), coat)
	tunic.name = "Tunic"
	root.add_child(tunic)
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
	# 立领（军装轮廓）
	var collar := _lathe_mi([
		[1.445, 0.092, 0.082],
		[1.495, 0.086, 0.078],
	], 10, Transform3D(), coat.darkened(0.10))
	root.add_child(collar)
	# 前襟闭合线 + 铜扣（正中线）
	var placket := _box(Vector3(0.022, 0.42, 0.010), coat.darkened(0.08))
	placket.position = Vector3(0, 1.24, 0.132)
	root.add_child(placket)
	for by in [1.36, 1.24, 1.12]:
		var btn := _box(Vector3(0.016, 0.016, 0.010), C_BRASS)
		btn.position = Vector3(0, by, 0.140)
		root.add_child(btn)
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
	# 木椅（有靠背、四条腿、两道横档）：让人一眼读出“坐着”，不是浮在箱子上
	var wood := Color(0.34, 0.25, 0.17)
	var seat := _box(Vector3(0.50, 0.048, 0.44), wood)
	seat.name = "ChairSeat"
	seat.position = Vector3(0, 0.442, -0.02)
	root.add_child(seat)
	for lx in [-1.0, 1.0]:
		for lz in [-1.0, 1.0]:
			var leg := _box(Vector3(0.044, 0.42, 0.044), wood.darkened(0.12))
			leg.position = Vector3(lx * 0.205, 0.21, -0.02 + lz * 0.185)
			root.add_child(leg)
	for bx in [-1.0, 1.0]:
		var post := _box(Vector3(0.040, 0.58, 0.040), wood.darkened(0.06))
		post.position = Vector3(bx * 0.215, 0.73, -0.225)
		root.add_child(post)
	for by in [0.66, 0.88]:
		var slat := _box(Vector3(0.44, 0.055, 0.030), wood.lightened(0.04))
		slat.position = Vector3(0, by, -0.228)
		root.add_child(slat)

	# 大腿水平（髋 z=0 → 膝 z=0.40），小腿垂直落地，脚平放
	for side in [-1.0, 1.0]:
		_limb(root, Vector3(side * 0.098, 0.505, 0.0), Vector3(side * 0.106, 0.505, 0.405),
			0.094, 0.074, trouser, 12)
		_limb(root, Vector3(side * 0.106, 0.505, 0.405), Vector3(side * 0.106, 0.075, 0.405),
			0.064, 0.050, C_PUTTEE, 12)
		_build_boot(root, Vector3(side * 0.106, 0.0, 0.405))

	# 胯部连接体：坐姿臀部落座，裤裆不悬空
	var pelvis := MeshInstance3D.new()
	pelvis.name = "Pelvis"
	pelvis.position = Vector3(0, 0.505, 0.02)
	var pm := SphereMesh.new()
	pm.radius = 0.15
	pm.height = 0.24
	pm.radial_segments = 14
	pm.rings = 7
	pelvis.mesh = pm
	pelvis.scale = Vector3(1.05, 0.55, 0.75)
	pelvis.material_override = _mat(trouser)
	root.add_child(pelvis)

	# 军装躯干（坐姿，肩在 0.97；腰略前倾）
	var tunic := _lathe_mi([
		[0.46, 0.190, 0.142],
		[0.52, 0.172, 0.128],
		[0.62, 0.178, 0.132],
		[0.78, 0.196, 0.142],
		[0.92, 0.202, 0.138],
		[0.975, 0.176, 0.122],
		[1.005, 0.090, 0.080],
	], 12, Transform3D(), coat)
	tunic.name = "Tunic"
	root.add_child(tunic)
	var belt := _lathe_mi([
		[0.565, 0.176, 0.130],
		[0.610, 0.176, 0.130],
	], 12, Transform3D(), C_BELT)
	belt.name = "Belt"
	root.add_child(belt)
	for side in [-1.0, 1.0]:
		var tab := _box(Vector3(0.036, 0.05, 0.012), C_COLLAR)
		tab.position = Vector3(side * 0.046, 0.995, 0.083)
		tab.rotation_degrees.z = side * -8.0
		root.add_child(tab)
	var collar := _lathe_mi([
		[0.985, 0.088, 0.078],
		[1.025, 0.082, 0.074],
	], 10, Transform3D(), coat.darkened(0.10))
	root.add_child(collar)

	# 坐姿手臂：上臂垂落、肘前弯、前臂搭向膝上，手掌落膝
	for side in [-1.0, 1.0]:
		var shoulder := Vector3(side * 0.192, 0.968, 0.02)
		var elbow := Vector3(side * 0.218, 0.792, 0.095)
		var wrist := Vector3(side * 0.118, 0.625, 0.355)
		_sleeve_upper(root, shoulder, elbow, coat)
		_limb(root, elbow, wrist, 0.048, 0.038, coat.darkened(0.06))
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = wrist + Vector3(0, -0.018, 0.020)
		hand.rotation_degrees = Vector3(-90.0, side * 6.0, 0.0)
		root.add_child(hand)

	_build_head(root, cfg, 1.030, coat)

# ---------------------------------------------------------------- 手臂（站姿）

static func _build_arm(root: Node3D, side: float, pivoted: bool, coat: Color, coat_dark: Color) -> void:
	var shoulder := Vector3(side * 0.192, 1.395, 0.0)
	var elbow := Vector3(side * 0.226, 1.125, 0.012)
	var wrist := Vector3(side * 0.214, 0.882, 0.040)
	if pivoted:
		var arm := Node3D.new()
		arm.name = "ArmR"
		arm.position = shoulder
		root.add_child(arm)
		_sleeve_upper(arm, Vector3.ZERO, elbow - shoulder, coat)
		var elbow_node := Node3D.new()
		elbow_node.name = "Elbow"
		elbow_node.position = elbow - shoulder
		arm.add_child(elbow_node)
		_limb(elbow_node, Vector3.ZERO, wrist - elbow, 0.050, 0.040, coat_dark)
		# 袖口收紧（一道深色袖头，让手不是从袖管里“长出来”）
		var cuff_xf := Transform3D(Basis(), wrist - elbow - Vector3(0, 0.020, 0))
		var cuff := _lathe_mi([
			[0.0, 0.043, 0.043],
			[0.040, 0.045, 0.045],
		], 10, cuff_xf, coat.darkened(0.12))
		elbow_node.add_child(cuff)
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = wrist - elbow + Vector3(0, -0.015, 0.006)
		hand.rotation_degrees = Vector3(8.0, side * 88.0, 0.0)
		elbow_node.add_child(hand)
	else:
		_sleeve_upper(root, shoulder, elbow, coat)
		_limb(root, elbow, wrist, 0.050, 0.040, coat_dark)
		var cuff_xf := Transform3D(Basis(), Vector3(side * 0.214, 0.905, 0.037))
		var cuff := _lathe_mi([
			[0.0, 0.043, 0.043],
			[0.038, 0.045, 0.045],
		], 10, cuff_xf, coat.darkened(0.12))
		root.add_child(cuff)
		var hand := _hand_mi(C_SKIN)
		hand.name = "Hand"
		hand.position = Vector3(side * 0.214, 0.858, 0.045)
		hand.rotation_degrees = Vector3(8.0, side * 88.0, 0.0)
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

	# 颅骨（额→颞→颊→下颌→下巴分层收窄，非球）
	var skull := _lathe_mi([
		[-0.040, 0.030, 0.034],
		[-0.014, 0.045, 0.045],
		[0.022, 0.060, 0.056],
		[0.060, 0.078, 0.070],
		[0.108, 0.089, 0.082],
		[0.165, 0.086, 0.080],
		[0.215, 0.070, 0.066],
		[0.245, 0.040, 0.038],
	], 12, Transform3D(), C_SKIN)
	skull.name = "Skull"
	pivot.add_child(skull)
	# 下巴（一个扁球，替代方块下巴）
	var chin := _sph(0.027, C_SKIN, 10)
	chin.position = Vector3(0.0, -0.022, 0.053)
	chin.scale = Vector3(1.0, 0.72, 0.58)
	pivot.add_child(chin)

	# 眉弓、眼窝、眼球、眼睑：先把“眼睛”做成有深度的结构，而不是两块黑方块
	for side in [-1.0, 1.0]:
		var brow := _box(Vector3(0.043, 0.0072, 0.012), C_HAIR)
		brow.position = Vector3(side * 0.034, 0.143, 0.082)
		brow.rotation_degrees.z = side * 7.0
		pivot.add_child(brow)
		var socket := _sph(0.0195, C_SKIN_DARK, 10)
		socket.position = Vector3(side * 0.034, 0.111, 0.080)
		socket.scale = Vector3(1.2, 0.66, 0.38)
		pivot.add_child(socket)
		var sclera := _sph(0.0102, Color(0.73, 0.68, 0.59), 10)
		sclera.position = Vector3(side * 0.034, 0.111, 0.086)
		sclera.scale = Vector3(1.25, 0.56, 0.42)
		pivot.add_child(sclera)
		var iris := _sph(0.0058, Color(0.20, 0.13, 0.08), 8)
		iris.position = Vector3(side * 0.034, 0.111, 0.0905)
		iris.scale = Vector3(1.0, 1.0, 0.5)
		pivot.add_child(iris)
		var pupil := _sph(0.0030, Color(0.035, 0.03, 0.025), 6)
		pupil.position = Vector3(side * 0.034, 0.111, 0.0932)
		pupil.scale = Vector3(1.0, 1.0, 0.35)
		pivot.add_child(pupil)
		var lid := _box(Vector3(0.026, 0.0060, 0.008), C_SKIN)
		lid.position = Vector3(side * 0.034, 0.118, 0.091)
		lid.rotation_degrees.z = side * -4.0
		pivot.add_child(lid)
		var lower_lid := _box(Vector3(0.024, 0.0028, 0.005), C_SKIN_DARK)
		lower_lid.position = Vector3(side * 0.034, 0.102, 0.089)
		pivot.add_child(lower_lid)
		var ear := _lathe_mi([
			[0.0, 0.018, 0.016],
			[0.040, 0.015, 0.013],
		], 8, Transform3D(Basis(), Vector3(side * 0.089, 0.100, -0.002)), C_SKIN)
		pivot.add_child(ear)
		var inner := _sph(0.0065, Color(0.54, 0.38, 0.30), 6)
		inner.position = Vector3(side * 0.089, 0.100, 0.003)
		inner.scale = Vector3(0.7, 1.25, 0.5)
		pivot.add_child(inner)

	# 鼻梁用一段斜向锥体，从眉间落到鼻头；不再是一根竖方块
	_limb(pivot, Vector3(0, 0.136, 0.073), Vector3(0, 0.089, 0.094), 0.0075, 0.0115, C_SKIN, 8)
	var nose_tip := _sph(0.0128, C_SKIN, 10)
	nose_tip.position = Vector3(0, 0.080, 0.098)
	nose_tip.scale = Vector3(0.95, 0.80, 0.82)
	pivot.add_child(nose_tip)
	for side in [-1.0, 1.0]:
		var wing := _sph(0.0058, C_SKIN_DARK, 6)
		wing.position = Vector3(side * 0.010, 0.073, 0.092)
		wing.scale = Vector3(1.0, 0.72, 0.8)
		pivot.add_child(wing)
	# 人中 / 上下唇：加宽、压低，避免远看只剩一个小方点
	var philtrum := _box(Vector3(0.007, 0.014, 0.005), C_SKIN_DARK)
	philtrum.position = Vector3(0, 0.065, 0.089)
	pivot.add_child(philtrum)
	var lip_upper := _box(Vector3(0.040, 0.0055, 0.009), Color(0.44, 0.24, 0.21))
	lip_upper.position = Vector3(0, 0.055, 0.088)
	pivot.add_child(lip_upper)
	var lip_lower := _box(Vector3(0.036, 0.0075, 0.010), Color(0.50, 0.28, 0.24))
	lip_lower.position = Vector3(0, 0.045, 0.086)
	pivot.add_child(lip_lower)
	var chin_light := _box(Vector3(0.024, 0.008, 0.006), C_SKIN_DARK)
	chin_light.position = Vector3(0, 0.026, 0.080)
	pivot.add_child(chin_light)
	# 鬓角：戴帽也留一小截，但不像两撇黑胶布
	if not bool(cfg.get("long_hair", false)):
		for side in [-1.0, 1.0]:
			var sideburn := _box(Vector3(0.008, 0.040, 0.022), C_HAIR)
			sideburn.position = Vector3(side * 0.084, 0.108, 0.020)
			pivot.add_child(sideburn)

	# 个体差异：发型 / 眼镜 / 胡须
	if bool(cfg.get("long_hair", false)):
		# 毛泽东：长发只覆盖头顶与后脑，脸前留空（旧版整圈车削会把脸包进“黑头盔”）
		var hair := _lathe_mi([
			[0.160, 0.093, 0.088],
			[0.205, 0.087, 0.083],
			[0.248, 0.052, 0.051],
		], 10, Transform3D(Basis(), Vector3(0, 0, -0.010)), C_HAIR)
		pivot.add_child(hair)
		var back_mass := _sph(0.086, C_HAIR, 10)
		back_mass.position = Vector3(0, -0.010, -0.076)
		back_mass.scale = Vector3(0.95, 1.05, 0.55)
		pivot.add_child(back_mass)
		var nape := _lathe_mi([
			[-0.120, 0.064, 0.054],
			[0.000, 0.080, 0.068],
			[0.130, 0.088, 0.076],
		], 10, Transform3D(Basis(), Vector3(0, -0.018, -0.052)), C_HAIR)
		pivot.add_child(nape)
		for side in [-1.0, 1.0]:
			var side_hair := _box(Vector3(0.009, 0.060, 0.026), C_HAIR)
			side_hair.position = Vector3(side * 0.086, 0.060, -0.032)
			pivot.add_child(side_hair)
	elif not bool(cfg.get("cap", false)):
		# 无帽短发（张闻天/陈云）：发际线抬到眉上，只盖顶，露额
		var hair := _lathe_mi([
			[0.168, 0.093, 0.088],
			[0.212, 0.086, 0.082],
			[0.248, 0.054, 0.053],
		], 10, Transform3D(Basis(), Vector3(0, 0, -0.008)), C_HAIR)
		pivot.add_child(hair)
		for side in [-1.0, 1.0]:
			var sideburn := _box(Vector3(0.012, 0.050, 0.038), C_HAIR)
			sideburn.position = Vector3(side * 0.084, 0.095, 0.004)
			pivot.add_child(sideburn)

	if bool(cfg.get("glasses", false)):
		for side in [-1.0, 1.0]:
			var lens := _torus(0.0245, 0.0038, Color(0.12, 0.12, 0.14))
			lens.position = Vector3(side * 0.033, 0.111, 0.094)
			lens.rotation_degrees.x = 90.0
			lens.scale = Vector3(1.08, 1.0, 0.9)
			pivot.add_child(lens)
			var temple := _box(Vector3(0.005, 0.005, 0.052), Color(0.12, 0.12, 0.14))
			temple.position = Vector3(side * 0.061, 0.111, 0.062)
			pivot.add_child(temple)
		var glass_bridge := _box(Vector3(0.021, 0.0045, 0.005), Color(0.12, 0.12, 0.14))
		glass_bridge.position = Vector3(0, 0.113, 0.095)
		pivot.add_child(glass_bridge)

	if bool(cfg.get("beard", false)):
		# 周恩来：长征期“大胡子”——上唇髭 + 一整块下颌连鬓短须，不是几根竖黑条
		var mustache := _box(Vector3(0.044, 0.010, 0.011), C_HAIR)
		mustache.position = Vector3(0, 0.051, 0.092)
		mustache.rotation_degrees.z = 0.0
		pivot.add_child(mustache)
		var beard_mass := _sph(0.048, C_HAIR, 12)
		beard_mass.position = Vector3(0, -0.014, 0.050)
		beard_mass.scale = Vector3(1.12, 0.98, 0.62)
		pivot.add_child(beard_mass)
		for side in [-1.0, 1.0]:
			var cheek_beard := _sph(0.020, C_HAIR, 8)
			cheek_beard.position = Vector3(side * 0.052, 0.021, 0.054)
			cheek_beard.scale = Vector3(0.78, 1.35, 0.62)
			pivot.add_child(cheek_beard)

	if bool(cfg.get("cap", false)):
		_build_cap(pivot, coat)

## 八角帽：8 边帽墙 + 帽檐 + 前遮阳 + 红五角星（节点名 RedStar 自检要求）
static func _build_cap(pivot: Node3D, coat: Color) -> void:
	var cap_color := coat.darkened(0.12)
	var crown := _lathe_mi([
		[0.182, 0.099, 0.094],
		[0.232, 0.098, 0.094],
		[0.275, 0.074, 0.071],
		[0.298, 0.046, 0.044],
		[0.308, 0.018, 0.018],
	], 8, Transform3D(), cap_color)
	pivot.add_child(crown)
	var band := _lathe_mi([
		[0.176, 0.101, 0.096],
		[0.202, 0.101, 0.096],
	], 10, Transform3D(), cap_color.darkened(0.25))
	pivot.add_child(band)
	var visor_mi := MeshInstance3D.new()
	visor_mi.mesh = _visor_mesh(0.086, 0.132, 0.012)
	visor_mi.material_override = _mat(cap_color.darkened(0.32))
	visor_mi.position = Vector3(0, 0.186, 0.008)
	pivot.add_child(visor_mi)
	# 红五星（挤出式，双面可见）
	var star_holder := Node3D.new()
	star_holder.name = "RedStar"
	star_holder.position = Vector3(0, 0.252, 0.099)
	var star := MeshInstance3D.new()
	star.mesh = _star_mesh(0.032, 0.0125, 0.009)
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
	if root.has_meta("speak_tween"):
		var tw := root.get_meta("speak_tween") as Tween
		if tw != null and tw.is_valid():
			tw.kill()
	var elbow := arm.get_node_or_null("Elbow") as Node3D
	var t := root.create_tween()
	t.set_parallel(true)
	if speaking:
		# 明显发言手势：右臂前抬、肘屈至胸前，手近嘴/桌
		t.tween_property(arm, "rotation", Vector3(0.85, 0.0, -0.25), 0.45).set_ease(Tween.EASE_OUT)
		if elbow != null:
			t.tween_property(elbow, "rotation", Vector3(-1.7, 0.0, 0.0), 0.45).set_ease(Tween.EASE_OUT)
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

## 帽檐：前 150° 的弧形薄片，贴着帽墙，不再是左右戳出的方块
static func _visor_mesh(r_in: float, r_out: float, thick: float) -> ArrayMesh:
	var seg := 12
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in range(seg + 1):
		var a := deg_to_rad(-75.0 + 150.0 * float(i) / float(seg))
		var si := sin(a)
		var co := cos(a)
		verts.append(Vector3(si * r_in, thick * 0.5, co * r_in))
		verts.append(Vector3(si * r_out, thick * 0.5, co * r_out))
		verts.append(Vector3(si * r_in, -thick * 0.5, co * r_in))
		verts.append(Vector3(si * r_out, -thick * 0.5, co * r_out))
	for i in range(seg):
		var b := i * 4
		var n := (i + 1) * 4
		# 上表面、下表面
		idx.append_array(PackedInt32Array([b, b + 1, n + 1, b, n + 1, n]))
		idx.append_array(PackedInt32Array([b + 2, n + 3, b + 3, b + 2, n + 2, n + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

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
