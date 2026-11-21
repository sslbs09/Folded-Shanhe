extends RefCounted
class_name FigureV10
## V10 §四：可辨识历史人物的程序化教学重建样板（无外部模型资源）。
##
## 诚实边界：全部为**教学艺术重建**——特征参数（身形/眼镜/胡须/帽/坐姿）取自存世照片的
## 通识特征或党史通行记载，服装与姿态细节无可靠史料；每人物在 identity 卡标注 source_basis。
## 不做面部拟真、不做语音。发言=足下光环脉冲；注视=头部朝向发言者；性能：7人×~8个低模网格，可忽略。

## cfg: {display, person_id, height_m, seated, coat:[r,g,b], cap, long_hair, glasses, beard, bulky, source_basis}

## 程序化几何的固有身高（单位内建）：站立 ≈0.87、坐姿 ≈0.55（build() 不做整体缩放）。
## 沉浸模式按 目标身高_m / 本常量 自校准缩放（V11 阶段三），X6 测试实测 AABB 断言。
const PROC_STANDING_H := 0.87
const PROC_SEATED_H := 0.55

## 合并 root 下全部 MeshInstance3D 的 AABB（root 本地坐标系，不含 root 自身 scale）——实测几何尺寸
## （size.x<0 表示无网格；返回 y 尺寸即身高）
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
	var h: float = float(cfg.get("height_m", 1.7))
	var seated: bool = bool(cfg.get("seated", false))
	var coat := _c(cfg.get("coat", [0.42, 0.45, 0.5]))
	var coat_dark := coat * 0.8
	var skin := Color(0.82, 0.68, 0.58)
	var scale_h := 1.0
	if bool(cfg.get("bulky", false)):
		root.scale = Vector3(1.12, 1.0, 1.12)
	if seated:
		scale_h = 0.62
		# 长凳（担架/坐具示意）
		var bench := _box(Vector3(0.42, 0.06, 0.3), Color(0.5, 0.4, 0.3))
		bench.position.y = 0.24
		root.add_child(bench)
	var base_y := 0.0
	# 躯干（立领军装色块）
	var torso_h := 0.52 * scale_h
	var torso := _cyl(0.115 * (1.15 if bool(cfg.get("bulky", false)) else 1.0), 0.13, torso_h, coat)
	torso.position.y = base_y + 0.30 * scale_h + torso_h * 0.45
	root.add_child(torso)
	# 双臂（贴身下垂，微前伸）
	for side in [-1.0, 1.0]:
		var arm := _cap(0.035, 0.34 * scale_h, coat_dark)
		arm.position = Vector3(side * 0.145, base_y + 0.42 * scale_h, 0.02)
		arm.rotation_degrees.x = 6.0
		root.add_child(arm)
	# 腿（站姿；坐姿短缩）
	if not seated:
		for side in [-1.0, 1.0]:
			var leg := _cyl(0.05, 0.055, 0.56, coat_dark)
			leg.position = Vector3(side * 0.07, 0.28, 0)
			root.add_child(leg)
	# 头部枢轴（注视=旋转此节点）
	var head_pivot := Node3D.new()
	head_pivot.name = "HeadPivot"
	head_pivot.position.y = base_y + 0.30 * scale_h + torso_h * 0.92
	root.add_child(head_pivot)
	var head := _sph(0.085, skin)
	head_pivot.add_child(head)
	# 特征：长发/胡须/眼镜/帽
	if bool(cfg.get("long_hair", false)):
		var hair := _sph(0.088, Color(0.12, 0.1, 0.09))
		hair.scale = Vector3(1.05, 0.9, 1.05)
		hair.position.y = 0.02
		head_pivot.add_child(hair)
	if bool(cfg.get("beard", false)):
		var beard := _cyl(0.05, 0.02, 0.14, Color(0.15, 0.13, 0.11))
		beard.position = Vector3(0, -0.06, 0.045)
		beard.rotation_degrees.x = 8.0
		head_pivot.add_child(beard)
	if bool(cfg.get("glasses", false)):
		for side in [-1.0, 1.0]:
			var lens := _torus(0.032, 0.007, Color(0.2, 0.2, 0.22))
			lens.position = Vector3(side * 0.038, 0.012, 0.07)
			head_pivot.add_child(lens)
	if bool(cfg.get("cap", false)):
		var cap := _cyl(0.092, 0.095, 0.05, Color(0.28, 0.32, 0.38))
		cap.position.y = 0.075
		head_pivot.add_child(cap)
		var star := _sph(0.012, Color(0.75, 0.2, 0.15))
		star.position = Vector3(0, 0.07, 0.093)
		head_pivot.add_child(star)
	# 足下发言光环（默认隐藏）
	var ring := _torus(0.2, 0.035, Color(0.9, 0.75, 0.3))
	ring.name = "SpeakRing"
	ring.position.y = 0.02
	ring.visible = false
	root.add_child(ring)
	# 身份牌（教学艺术重建注明）
	var lb := Label3D.new()
	lb.text = str(cfg.get("display", "")) + "（教学艺术重建）"
	if Fonts.get_font() != null:
		lb.font = Fonts.get_font()
	lb.font_size = 22
	lb.pixel_size = 0.0035
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position.y = (1.05 if not seated else 0.8) * scale_h + 0.12
	lb.modulate = Color(0.92, 0.87, 0.74)
	root.add_child(lb)
	root.set_meta("figure_display", str(cfg.get("display", "")))
	return root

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
	mi.mesh = m
	return _mat(mi, color)

static func _cap(r: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = r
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

static func _torus(ring_r: float, tube: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := TorusMesh.new()
	m.inner_radius = ring_r - tube   # V11 勘误：原实现 inner>outer 为退化网格（眼镜/发言光环渲染异常）
	m.outer_radius = ring_r
	mi.mesh = m
	return _mat(mi, color)

static func _mat(mi: MeshInstance3D, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	mi.material_override = m
	return mi
