class_name XRRig
extends XROrigin3D
## XRRig —— OpenXR 装具适配（待头显实机验证）
##
## 结构：XROrigin3D
##  ├─ XRCamera3D（头显）
##  ├─ LeftHand（XRController3D，左手柄）：摇杆移动
##  └─ RightHand（XRController3D，右手柄）：摇杆转向/缩放地形，扳机交互
##
## 抓取：握持键（grip）抓取 grabbable 交互物（地图/档案卡），
##      松开即放下（保持世界位姿）。交互：扳机（trigger）射线。
## 状态：本模块代码完整，但当前环境无 OpenXR 运行时，未经过实机验证，
##      交付文档中如实标注为 P1 待验证项。

signal terrain_rotate_requested(delta_yaw: float)
signal terrain_scale_requested(factor: float)
signal interact_requested(interactable: Interactable)
signal ray_trigger(origin: Vector3, dir: Vector3)
signal ray_hover(origin: Vector3, dir: Vector3)
## 控制器 → 桌面键位对应（V19 补齐，此前缺返回/菜单/确认）：
##   trigger_click = E / 左键（选择·确认）
##   by_button(B/Y) = Esc / R（返回·取消·关面板）
##   ax_button(A/X) = E 确认的第二按键（右手柄确认，降低换手负担）
##   menu_button = Tab / K（开合课程主线板）
##   grip_click = 抓取/放下档案卡
##   左摇杆 = 行走（WASD）；右摇杆左右 = 45° 快转（Esc 无关，防晕）
signal ui_back()
signal ui_confirm()
signal ui_menu()

var camera: XRCamera3D
var left_hand: XRController3D
var right_hand: XRController3D
var enabled := true
var room_interaction_blocked := false
var move_speed := 1.7
var bounds := Rect2(Vector2(-6.6, -4.6), Vector2(13.2, 9.2))

var _held: Dictionary = {}   # controller -> Node3D
var _snap_cooldown := 0.0
var _laser: MeshInstance3D
var _hover_cd := 0.0
## 舒适度（V19）：快转淡入淡出、移动晕影、地平线锁定
var _fade_mat: ShaderMaterial
var _vignette_mat: ShaderMaterial
var _fade_level := 0.0          # 0=全透 1=全黑
var _fade_dir := 0              # -1 收 / 0 静 / +1 放
var _vignette_base := 0.0
const FADE_TIME := 0.09         # 快转前后各 ~90ms 黑场，打断视网膜流（最小可行）

func _ready() -> void:
	camera = XRCamera3D.new()
	add_child(camera)
	left_hand = _make_hand("LeftHand", XRPositionalTracker.TRACKER_HAND_LEFT)
	right_hand = _make_hand("RightHand", XRPositionalTracker.TRACKER_HAND_RIGHT)
	_build_laser()
	_build_comfort()

func _make_hand(hname: String, hand: int) -> XRController3D:
	var h := XRController3D.new()
	h.name = hname
	h.tracker = &"left_hand" if hand == XRPositionalTracker.TRACKER_HAND_LEFT else &"right_hand"
	h.pose = &"aim"
	h.button_pressed.connect(_on_button_pressed.bind(h))
	h.button_released.connect(_on_button_released.bind(h))
	add_child(h)
	return h

func _build_laser() -> void:
	# 右手柄指示线（细长四棱柱），世界空间交互提示
	_laser = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.004, 0.004, 2.5)
	_laser.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.80, 0.35, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_laser.material_override = m
	_laser.position.z = -1.25
	right_hand.add_child(_laser)

## 舒适度三件套（世界空间、贴在相机近平面，双眼均渲染；桌面镜像亦可看到）：
##  1) 快转黑场：_fade_mat，快转瞬间闪黑打断视网膜流；
##  2) 移动晕影：_vignette_mat，行走时四周压暗，周边视觉静止可防晕；
##  3) 地平线锁定：setup_spawn/快转只绕 Y 轴（见 _snap_turn），不引入横滚。
func _build_comfort() -> void:
	_fade_mat = ShaderMaterial.new()
	_fade_mat.shader = _make_fade_shader()
	_fade_mat.set_shader_parameter("alpha", 0.0)
	var fade := MeshInstance3D.new()
	fade.mesh = _near_quad(0.30, 0.30)
	fade.material_override = _fade_mat
	fade.position.z = -0.12
	fade.name = "ComfortFade"
	camera.add_child(fade)

	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = _make_vignette_shader()
	_vignette_mat.set_shader_parameter("strength", 0.0)
	var vig := MeshInstance3D.new()
	vig.mesh = _near_quad(0.34, 0.34)
	vig.material_override = _vignette_mat
	vig.position.z = -0.10
	vig.name = "ComfortVignette"
	camera.add_child(vig)

func _near_quad(w: float, h: float) -> QuadMesh:
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	return qm

func _make_fade_shader() -> Shader:
	var s := Shader.new()
	s.code = (
		"shader_type spatial;\n"
		+ "render_mode unshaded, transparent, cull_disabled, depth_draw_never;\n"
		+ "uniform float alpha : hint_range(0,1) = 0.0;\n"
		+ "void fragment() { ALBEDO = vec3(0.0); ALPHA = alpha; }\n")
	return s

func _make_vignette_shader() -> Shader:
	var s := Shader.new()
	s.code = (
		"shader_type spatial;\n"
		+ "render_mode unshaded, transparent, cull_disabled, depth_draw_never;\n"
		+ "uniform float strength : hint_range(0,1) = 0.0;\n"
		+ "void fragment() {\n"
		+ "  vec2 uv = UV - 0.5;\n"
		+ "  float d = length(uv) * 1.4142;\n"
		+ "  float edge = smoothstep(0.30, 0.95, d);\n"
		+ "  ALBEDO = vec3(0.0);\n"
		+ "  ALPHA = edge * strength;\n"
		+ "}\n")
	return s

## 外部触发：瞬移/切场景时调用，由调用方在落地后再 release。
func fade_to_black() -> void:
	_fade_dir = 1

func release_fade() -> void:
	_fade_dir = -1

func _process_comfort(delta: float) -> void:
	# 黑场：先升后降（一次快转 = 黑约 2*FADE_TIME）
	if _fade_dir != 0:
		_fade_level += float(_fade_dir) * delta / FADE_TIME
		if _fade_dir > 0.0 and _fade_level >= 1.0:
			_fade_level = 1.0
			_fade_dir = -1   # 到顶即开始回落
		elif _fade_dir < 0.0 and _fade_level <= 0.0:
			_fade_level = 0.0
			_fade_dir = 0
		_fade_mat.set_shader_parameter("alpha", _fade_level)
	# 晕影：行走时四周压暗到 ~0.45，静止时松开
	var v := _vignette_base
	if _locomotion_speed() > 0.3:
		v = minf(0.45, v + delta * 2.0)
	else:
		v = maxf(0.0, v - delta * 1.5)
	_vignette_mat.set_shader_parameter("strength", v)

func _locomotion_speed() -> float:
	var v2: Vector2 = left_hand.get_vector()
	return v2.length()

func setup_spawn(t: Transform3D) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin)

## 保留头显/手柄追踪与射线输出，只屏蔽旧研究室的 Interactable 直连。
## 会议/空间阅读板由上层 ray_trigger 路由，避免隐藏研究室物件被误触。
func set_room_interaction_blocked(blocked: bool) -> void:
	room_interaction_blocked = blocked

func _process(delta: float) -> void:
	if not enabled:
		return
	_snap_cooldown = maxf(0.0, _snap_cooldown - delta)
	_hover_cd = maxf(0.0, _hover_cd - delta)
	if _hover_cd <= 0.0:
		_hover_cd = 0.06
		ray_hover.emit(right_hand.global_position, -right_hand.global_transform.basis.z)
	_locomotion(delta)
	_snap_turn()
	_thumbstick_terrain()
	_process_comfort(delta)

func _locomotion(delta: float) -> void:
	var v2: Vector2 = left_hand.get_vector()
	if v2.length() < 0.15:
		return
	var yaw_basis := Basis(Vector3.UP, camera.global_transform.basis.get_euler().y)
	var dir := yaw_basis * Vector3(v2.x, 0, v2.y)
	dir.y = 0.0
	var np := position + dir.normalized() * move_speed * delta * minf(v2.length(), 1.0)
	np.x = clampf(np.x, bounds.position.x, bounds.end.x)
	np.z = clampf(np.z, bounds.position.y, bounds.end.y)
	position = np

func _snap_turn() -> void:
	var rx: float = right_hand.get_vector().x
	if absf(rx) >= 0.7 and _snap_cooldown <= 0.0:
		var yaw := deg_to_rad(-45.0 if rx > 0 else 45.0)
		# 绕头显位置旋转（避免原地平移眩晕）
		var cam_pos := camera.global_position
		var pivot := Transform3D(Basis(Vector3.UP, yaw), cam_pos - Basis(Vector3.UP, yaw) * (cam_pos - global_position))
		global_transform = pivot * global_transform
		_snap_cooldown = 0.3
		_fade_dir = 1   # 快转：黑场打断视网膜流（_process_comfort 自动回落到 0）

func _thumbstick_terrain() -> void:
	if room_interaction_blocked:
		return
	var ry: float = right_hand.get_vector().y
	if absf(ry) > 0.25:
		terrain_rotate_requested.emit(-ry * 0.045)
	var lx: float = left_hand.get_vector().x
	if absf(lx) > 0.5:
		terrain_scale_requested.emit(1.0 + lx * 0.02)

func _on_button_pressed(btn: String, hand: XRController3D) -> void:
	if not enabled:
		return
	match btn:
		"grip_click":
			_grab(hand)
		"trigger_click":
			_trigger_interact(hand)
		"by_button":
			# B/Y = 桌面 Esc / R（返回·取消·关面板）
			ui_back.emit()
		"ax_button":
			# A/X = 右手柄确认（与 trigger 等价，降低换手负担）
			ui_confirm.emit()
			_trigger_interact(hand)
		"menu_button":
			# 菜单键 = 桌面 Tab / K（开合课程主线板）
			ui_menu.emit()

func _on_button_released(btn: String, hand: XRController3D) -> void:
	if btn == "grip_click":
		_release(hand)

func _grab(hand: XRController3D) -> void:
	if _held.has(hand.name):
		return
	# 在手柄附近 0.22m 球内找 grabbable 交互物
	var space := get_world_3d().direct_space_state
	var params := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.22
	params.shape = sphere
	params.transform = Transform3D(Basis(), hand.global_position)
	params.collision_mask = 2
	params.collide_with_areas = true
	params.collide_with_bodies = false
	var hits := space.intersect_shape(params, 8)
	var best: Interactable = null
	var best_d := INF
	for hit in hits:
		var col: Variant = hit.get("collider")
		if col is Interactable and col.grabbable and col.can_interact():
			var d: float = hand.global_position.distance_to((col as Area3D).global_position)
			if d < best_d:
				best_d = d
				best = col
	if best != null:
		_held[hand.name] = best
		best.reparent(hand)

func _release(hand: XRController3D) -> void:
	var key: String = hand.name
	if not _held.has(key):
		return
	var obj: Node3D = _held[key]
	_held.erase(key)
	obj.reparent(get_parent())

func _trigger_interact(hand: XRController3D) -> void:
	var origin := hand.global_position
	var dir := -hand.global_transform.basis.z
	ray_trigger.emit(origin, dir)
	var it := _laser_raycast(origin, dir)
	if it != null:
		interact_requested.emit(it)

func _laser_raycast(origin: Vector3, dir: Vector3) -> Interactable:
	if room_interaction_blocked:
		return null
	var to := origin + dir * 8.0
	var params := PhysicsRayQueryParameters3D.create(origin, to, 2)
	params.collide_with_areas = true
	params.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(params)
	if hit.has("collider"):
		var col: Variant = hit["collider"]
		if col is Interactable and col.can_interact():
			return col
	return null
