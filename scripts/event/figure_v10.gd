extends RefCounted
class_name FigureV10
## V14：低模红军会议人物重建（教学用，非高精历史复原）。
##
## 识别优先级：① 一眼是红军（八角帽 + 红五角星 + 灰蓝军装 + 红领章 + 绑腿）
##            ② 一眼是人（头/颈/躯干/四肢/坐姿比例正常）
##            ③ 一眼看出当前发言者（足下光环 + 头部注视）
##            ④ 最小个体差异（发型/眼镜/胡须/体型/坐姿）
##
## 诚实边界：程序化低模，不拟真面部；服装与姿态为教学艺术重建，无逐件史料依据。
## 几何在“米”尺度构建（站立≈1.72 m，坐姿≈1.20 m），调用方按目标身高/实测 AABB 自校准。
## 保持 API：build(cfg) / measured_aabb(root) / set_speaking(root,bool) / gaze_at(root,target)。
## 保留节点名：HeadPivot（注视）、SpeakRing（发言光环）。

const PROC_STANDING_H := 1.72
const PROC_SEATED_H := 1.20

const C_SKIN := Color(0.80, 0.65, 0.54)
const C_SKIN_DARK := Color(0.68, 0.54, 0.44)
const C_HAIR := Color(0.10, 0.09, 0.08)
const C_BELT := Color(0.24, 0.19, 0.14)
const C_BOOT := Color(0.18, 0.16, 0.14)
const C_STAR := Color(0.78, 0.10, 0.08)
const C_COLLAR := Color(0.62, 0.16, 0.13)
const C_BRASS := Color(0.72, 0.58, 0.30)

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
	var puttee := Color(0.60, 0.57, 0.48)
	var bulky: bool = bool(cfg.get("bulky", false))
	if bulky:
		root.scale = Vector3(1.10, 1.0, 1.10)

	if seated:
		_build_seated(root, cfg, coat, trouser, puttee)
	else:
		_build_standing(root, cfg, coat, trouser, puttee)

	# 足下发言光环（默认隐藏）
	var ring := _torus(0.24, 0.03, Color(0.92, 0.76, 0.32))
	ring.name = "SpeakRing"
	ring.position.y = 0.015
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
	lb.position.y = 1.95 if not seated else 1.42
	lb.modulate = Color(0.92, 0.87, 0.74)
	root.add_child(lb)
	root.set_meta("figure_display", str(cfg.get("display", "")))
	return root

# ---------------------------------------------------------------- 站姿

static func _build_standing(root: Node3D, cfg: Dictionary, coat: Color, trouser: Color, puttee: Color) -> void:
	for side in [-1.0, 1.0]:
		var shoe := _box(Vector3(0.115, 0.07, 0.25), C_BOOT)
		shoe.position = Vector3(side * 0.095, 0.035, 0.035)
		root.add_child(shoe)
	for side in [-1.0, 1.0]:
		var shin := _cyl(0.058, 0.064, 0.44, puttee)
		shin.position = Vector3(side * 0.095, 0.29, 0.0)
		root.add_child(shin)
		for k in range(3):
			var wrap := _cyl(0.067, 0.067, 0.016, puttee.darkened(0.18))
			wrap.position = Vector3(side * 0.095, 0.16 + float(k) * 0.09, 0.0)
			root.add_child(wrap)
	for side in [-1.0, 1.0]:
		var thigh := _cyl(0.072, 0.082, 0.40, trouser)
		thigh.position = Vector3(side * 0.09, 0.72, 0.0)
		root.add_child(thigh)
	var pelvis := _box(Vector3(0.30, 0.16, 0.19), trouser)
	pelvis.position.y = 0.96
	root.add_child(pelvis)
	var skirt := _taper(0.185, 0.200, 0.18, coat)
	skirt.position.y = 0.99
	skirt.scale = Vector3(1.0, 1.0, 0.58)
	root.add_child(skirt)
	var torso := _taper(0.190, 0.158, 0.46, coat)
	torso.position.y = 1.30
	torso.scale = Vector3(1.0, 1.0, 0.58)
	root.add_child(torso)
	var belt := _box(Vector3(0.362, 0.052, 0.232), C_BELT)
	belt.position.y = 1.058
	root.add_child(belt)
	var buckle := _box(Vector3(0.045, 0.04, 0.012), C_BRASS)
	buckle.position = Vector3(0, 1.058, 0.120)
	root.add_child(buckle)
	var bag := _box(Vector3(0.15, 0.13, 0.06), Color(0.45, 0.40, 0.30))
	bag.position = Vector3(-0.215, 0.98, 0.05)
	root.add_child(bag)
	var strap := _box(Vector3(0.035, 0.46, 0.012), Color(0.50, 0.44, 0.32))
	strap.position = Vector3(-0.08, 1.25, 0.105)
	strap.rotation_degrees.z = 22.0
	root.add_child(strap)
	var collar := _cyl(0.078, 0.084, 0.075, coat.darkened(0.06))
	collar.position.y = 1.545
	root.add_child(collar)
	for side in [-1.0, 1.0]:
		var tab := _box(Vector3(0.032, 0.046, 0.008), C_COLLAR)
		tab.position = Vector3(side * 0.042, 1.545, 0.090)
		tab.rotation_degrees.z = side * -8.0
		root.add_child(tab)
	for side in [-1.0, 1.0]:
		var shoulder := _sph(0.070, coat)
		shoulder.scale = Vector3(1.0, 0.85, 0.95)
		shoulder.position = Vector3(side * 0.185, 1.455, 0.0)
		root.add_child(shoulder)
		var upper := _cyl(0.050, 0.046, 0.30, coat)
		upper.position = Vector3(side * 0.212, 1.34, 0.0)
		upper.rotation_degrees.z = -side * 4.0
		root.add_child(upper)
		if side < 0.0:
			var armband := _cyl(0.054, 0.054, 0.036, C_COLLAR)
			armband.position = Vector3(side * 0.212, 1.255, 0.0)
			root.add_child(armband)
		var fore := _cyl(0.045, 0.040, 0.28, coat.darkened(0.06))
		fore.position = Vector3(side * 0.232, 1.09, 0.040)
		fore.rotation_degrees.x = -8.0
		root.add_child(fore)
		var hand := _sph(0.043, C_SKIN)
		hand.scale = Vector3(0.85, 1.0, 0.7)
		hand.position = Vector3(side * 0.232, 0.94, 0.055)
		root.add_child(hand)
	_build_chest_badge(root, 1.38, 0.112)
	_build_head(root, cfg, 1.62)
	_build_cap(root, cfg, 1.70, coat)

# ---------------------------------------------------------------- 坐姿（王稼祥）

static func _build_seated(root: Node3D, cfg: Dictionary, coat: Color, trouser: Color, puttee: Color) -> void:
	var bench := _box(Vector3(0.46, 0.06, 0.34), Color(0.46, 0.36, 0.26))
	bench.position.y = 0.41
	root.add_child(bench)
	for side in [-1.0, 1.0]:
		var leg := _box(Vector3(0.06, 0.38, 0.28), Color(0.30, 0.24, 0.17))
		leg.position = Vector3(side * 0.18, 0.20, 0)
		root.add_child(leg)
	var pelvis := _box(Vector3(0.32, 0.16, 0.24), trouser)
	pelvis.position.y = 0.52
	root.add_child(pelvis)
	for side in [-1.0, 1.0]:
		var thigh := _cyl(0.070, 0.072, 0.36, trouser)
		thigh.rotation_degrees.x = 90.0
		thigh.position = Vector3(side * 0.09, 0.50, 0.18)
		root.add_child(thigh)
	for side in [-1.0, 1.0]:
		var shin := _cyl(0.052, 0.058, 0.42, puttee)
		shin.position = Vector3(side * 0.09, 0.30, 0.35)
		root.add_child(shin)
		var shoe := _box(Vector3(0.115, 0.07, 0.25), C_BOOT)
		shoe.position = Vector3(side * 0.09, 0.035, 0.40)
		root.add_child(shoe)
	var skirt := _taper(0.185, 0.205, 0.16, coat)
	skirt.position.y = 0.68
	skirt.scale = Vector3(1.0, 1.0, 0.62)
	root.add_child(skirt)
	var torso := _taper(0.225, 0.170, 0.44, coat)
	torso.position.y = 0.94
	torso.scale = Vector3(1.0, 1.0, 0.62)
	root.add_child(torso)
	var belt := _box(Vector3(0.335, 0.05, 0.215), C_BELT)
	belt.position.y = 0.72
	root.add_child(belt)
	for side in [-1.0, 1.0]:
		var tab := _box(Vector3(0.034, 0.048, 0.008), C_COLLAR)
		tab.position = Vector3(side * 0.048, 1.115, 0.098)
		root.add_child(tab)
	for side in [-1.0, 1.0]:
		var upper := _cyl(0.055, 0.050, 0.30, coat)
		upper.position = Vector3(side * 0.235, 1.02, 0.02)
		upper.rotation_degrees.z = -side * 6.0
		root.add_child(upper)
		var fore := _cyl(0.046, 0.042, 0.30, coat.darkened(0.06))
		fore.position = Vector3(side * 0.255, 0.78, 0.20)
		fore.rotation_degrees.x = -62.0
		root.add_child(fore)
		var hand := _sph(0.042, C_SKIN)
		hand.position = Vector3(side * 0.255, 0.64, 0.31)
		root.add_child(hand)
	_build_chest_badge(root, 1.02, 0.112)
	_build_head(root, cfg, 1.26)
	_build_cap(root, cfg, 1.34, coat)

# ---------------------------------------------------------------- 头与帽

static func _build_head(root: Node3D, cfg: Dictionary, head_y: float) -> void:
	var neck := _cyl(0.055, 0.060, 0.08, C_SKIN_DARK)
	neck.position.y = head_y - 0.11
	root.add_child(neck)
	var pivot := Node3D.new()
	pivot.name = "HeadPivot"
	pivot.position.y = head_y
	root.add_child(pivot)
	var head := _sph(0.103, C_SKIN)
	head.scale = Vector3(0.92, 1.06, 0.96)
	pivot.add_child(head)
	for side in [-1.0, 1.0]:
		var ear := _sph(0.022, C_SKIN_DARK)
		ear.scale = Vector3(0.6, 1.0, 0.8)
		ear.position = Vector3(side * 0.092, 0.0, 0.0)
		pivot.add_child(ear)
	for side in [-1.0, 1.0]:
		var eye := _box(Vector3(0.016, 0.008, 0.006), Color(0.10, 0.09, 0.08))
		eye.position = Vector3(side * 0.036, 0.020, 0.091)
		pivot.add_child(eye)
	var nose := _box(Vector3(0.015, 0.026, 0.018), C_SKIN_DARK)
	nose.position = Vector3(0, -0.006, 0.098)
	pivot.add_child(nose)
	var mouth := _box(Vector3(0.034, 0.006, 0.006), Color(0.45, 0.26, 0.22))
	mouth.position = Vector3(0, -0.047, 0.090)
	pivot.add_child(mouth)
	if bool(cfg.get("long_hair", false)):
		var hair := _sph(0.10, C_HAIR)
		hair.scale = Vector3(0.98, 0.85, 0.95)
		hair.position = Vector3(0, -0.004, -0.024)
		pivot.add_child(hair)
	if bool(cfg.get("glasses", false)):
		for side in [-1.0, 1.0]:
			var lens := _torus(0.030, 0.005, Color(0.18, 0.18, 0.20))
			lens.position = Vector3(side * 0.036, 0.020, 0.098)
			lens.rotation_degrees.x = 90.0
			pivot.add_child(lens)
		var bridge := _box(Vector3(0.022, 0.005, 0.005), Color(0.18, 0.18, 0.20))
		bridge.position = Vector3(0, 0.022, 0.104)
		pivot.add_child(bridge)
	if bool(cfg.get("beard", false)):
		var beard := _box(Vector3(0.085, 0.048, 0.030), C_HAIR)
		beard.position = Vector3(0, -0.070, 0.074)
		beard.rotation_degrees.x = 12.0
		pivot.add_child(beard)

static func _build_cap(root: Node3D, cfg: Dictionary, cap_y: float, coat: Color) -> void:
	if not bool(cfg.get("cap", false)):
		_build_bare_hair(root, cap_y)
		return
	var cap_color := Color(0.30, 0.34, 0.40)
	var crown := _cyl8(0.112, 0.100, 0.070, cap_color)
	crown.position.y = cap_y + 0.005
	root.add_child(crown)
	var brim := _cyl8(0.121, 0.121, 0.012, cap_color.darkened(0.15))
	brim.position.y = cap_y - 0.037
	root.add_child(brim)
	var visor := _box(Vector3(0.15, 0.010, 0.055), cap_color.darkened(0.22))
	visor.position = Vector3(0, cap_y - 0.041, 0.082)
	visor.rotation_degrees.x = 6.0
	root.add_child(visor)
	var star := MeshInstance3D.new()
	star.name = "RedStar"
	star.mesh = _star_mesh(0.034, 0.015, 0.008)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = C_STAR
	sm.emission_enabled = true
	sm.emission = C_STAR
	sm.emission_energy_multiplier = 0.25
	sm.roughness = 0.55
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	star.material_override = sm
	star.position = Vector3(0, cap_y + 0.004, 0.104)
	root.add_child(star)
	var button := _sph(0.012, cap_color.darkened(0.2))
	button.position.y = cap_y + 0.043
	root.add_child(button)
	var band := _cyl8(0.103, 0.103, 0.012, cap_color.darkened(0.25))
	band.position.y = cap_y - 0.030
	root.add_child(band)

## 左胸五角星徽（无帽人物同样具备明确红军标识）
static func _build_chest_badge(root: Node3D, y: float, z: float) -> void:
	var badge := MeshInstance3D.new()
	badge.name = "RedStarBadge"
	badge.mesh = _star_mesh(0.017, 0.0075, 0.005)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = C_STAR
	bm.emission_enabled = true
	bm.emission = C_STAR
	bm.emission_energy_multiplier = 0.2
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	badge.material_override = bm
	badge.position = Vector3(-0.085, y, z + 0.004)
	root.add_child(badge)

static func _build_bare_hair(root: Node3D, cap_y: float) -> void:
	var hair := _sph(0.101, C_HAIR)
	hair.scale = Vector3(0.96, 0.72, 0.96)
	hair.position.y = cap_y - 0.045
	root.add_child(hair)
	var part := _box(Vector3(0.10, 0.012, 0.03), C_HAIR.darkened(0.2))
	part.position = Vector3(0, cap_y + 0.015, 0.02)
	root.add_child(part)

# ---------------------------------------------------------------- API

static func set_speaking(root: Node3D, speaking: bool) -> void:
	var ring := root.get_node_or_null("SpeakRing")
	if ring != null:
		(ring as MeshInstance3D).visible = speaking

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

# ---------------------------------------------------------------- 几何

static func _c(a) -> Color:
	var arr: Array = a
	return Color(float(arr[0]), float(arr[1]), float(arr[2]))

static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	return _mat(mi, color)

static func _cyl(top: float, bottom: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	mi.mesh = m
	return _mat(mi, color)

static func _cyl8(top: float, bottom: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 8
	m.rings = 1
	mi.mesh = m
	return _mat(mi, color)

## 四方锥台（躯干/衣摆）：4 边柱体旋转 45°，得到肩宽腰窄的低模轮廓
static func _taper(top_half: float, bottom_half: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = top_half * 1.4142
	m.bottom_radius = bottom_half * 1.4142
	m.height = h
	m.radial_segments = 4
	m.rings = 1
	mi.mesh = m
	mi.rotation_degrees.y = 45.0
	return _mat(mi, color)

static func _sph(r: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	mi.mesh = m
	return _mat(mi, color)

static func _torus(ring_r: float, tube: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := TorusMesh.new()
	m.inner_radius = ring_r - tube
	m.outer_radius = ring_r
	m.rings = 16
	m.ring_segments = 6
	mi.mesh = m
	return _mat(mi, color)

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
		verts.append(Vector3(a3.x, a3.y, zb))
		verts.append(Vector3(a3.x, a3.y, zf))
		verts.append(Vector3(b3.x, b3.y, zb))
		verts.append(Vector3(b3.x, b3.y, zb))
		verts.append(Vector3(a3.x, a3.y, zf))
		verts.append(Vector3(b3.x, b3.y, zf))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

static func _mat(mi: MeshInstance3D, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	mi.material_override = m
	return mi