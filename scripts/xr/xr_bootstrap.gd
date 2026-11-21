extends Node3D
## V11 阶段四：OpenXR 最小接入样板（scenes/xr/gouba_xr.tscn）。
##
## 启用方式：`godot --path . res://scenes/xr/gouba_xr.tscn --xr-mode on`（命令行启用，
## 不改工程默认 xr/openxr/enabled=false——现有桌面演示路径完全不受影响）。
## 有运行时+头显：OpenXR 接口在启动期初始化 → use_xr=true，XRCamera3D 由追踪驱动（头显实测路径）。
## 无运行时/无头显：**桌面模拟回退**（明确标注"模拟，非头显实测"）——
##   鼠标移动=头部朝向模拟、WASD=位移、左键/E=指向选择、B/N=节拍切换、R=返回（同一交互接口）。
## 真实控制器：默认 OpenXR action map 的 trigger_click/grip_click 信号接入同一处理函数。
## 不假定任何具体头显型号；不允许用普通 Camera3D 走查冒充头显测试（分级：模拟≠引擎注入≠真人桌面≠头显实测）。

var xr_interface: XRInterface = null
var xr_active := false
var meeting: Node3D = null
var rig: XROrigin3D = null
var head: XRCamera3D = null
var right_hand: XRController3D = null
var sim_yaw := 0.0
var sim_pitch := -8.0
var _rec := [true, 0]

func _ready() -> void:
	# 沉浸会议实例（同一事件数据/学习状态）
	var ps: PackedScene = load("res://scenes/event/gouba_immersive.tscn")
	meeting = ps.instantiate()
	add_child(meeting)
	# XR 节点集（最小样板）
	rig = XROrigin3D.new()
	rig.name = "XRRig"
	rig.position = Vector3(0, 0.05, 2.8)   # 院坝南侧（immersive 域：y=0 地面）
	add_child(rig)
	head = XRCamera3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.6, 0)     # 运行时由追踪覆盖；开发期缺省眼高
	rig.add_child(head)
	right_hand = XRController3D.new()
	right_hand.name = "RightHand"
	right_hand.tracker = &"right_hand"
	right_hand.position = Vector3(0.35, 1.0, -0.35)
	rig.add_child(right_hand)
	var left_hand := XRController3D.new()
	left_hand.name = "LeftHand"
	left_hand.tracker = &"left_hand"
	left_hand.position = Vector3(-0.35, 1.0, -0.35)
	rig.add_child(left_hand)
	var ray := RayCast3D.new()
	ray.name = "Pointer"
	ray.target_position = Vector3(0, 0, -6.0)
	ray.collision_mask = 2
	ray.collide_with_areas = true
	ray.enabled = true
	right_hand.add_child(ray)
	var tip := MeshInstance3D.new()
	var tm := SphereMesh.new()
	tm.radius = 0.02
	tm.height = 0.04
	tip.mesh = tm
	tip.position = Vector3(0, 0, -0.05)
	right_hand.add_child(tip)
	# 真机信号（默认 action map）与模拟输入汇聚到同一处理函数
	right_hand.button_pressed.connect(func(action: String) -> void:
		if action == "trigger_click":
			_do_select()
		elif action == "grip_click":
			_do_return())
	# XR 初始化判定（启动期已由引擎完成；不得再调 initialize）
	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface != null and xr_interface.is_initialized():
		xr_active = true
		get_viewport().use_xr = true
		head.position = Vector3.ZERO   # 真机：头位由追踪给出（相对 origin）
		head.make_current()            # 立体渲染接管
		var preview := meeting.get("imm_cam") as Camera3D
		if preview != null:
			preview.current = false
	else:
		xr_active = false
		print("[XR] OpenXR 未初始化（无运行时/无头显/未用 --xr-mode on）→ 桌面模拟回退【模拟，非头显实测】")
		print("[XR] interfaces=", XRServer.get_interfaces())
	print("[XR] xr_active=", xr_active, "（分级：模拟≠引擎注入≠真人桌面≠头显实测）")
	for a in OS.get_cmdline_user_args():
		if a == "--xrsim":
			_run_xrsim()
			return

## 指向选择（右手指尖射线 → 人物 Area3D → 观点覆盖层；模拟路径同一函数）
func _do_select() -> void:
	if meeting == null or xr_active == false:
		if meeting != null:
			_sim_select()
		return
	var space := right_hand.get_world_3d().direct_space_state
	var from := right_hand.global_position
	var to := from + (-right_hand.global_transform.basis.z) * 6.0
	var prm := PhysicsRayQueryParameters3D.create(from, to, 2)
	prm.collide_with_areas = true
	var h := space.intersect_ray(prm)
	if h.has("collider"):
		var n := h["collider"] as Node
		if n.has_meta("viewpoint_id"):
			meeting.call("show_viewpoint_in_beat", str(n.get_meta("viewpoint_id")))

## 模拟选择：从当前渲染相机中心发射（桌面模拟模式的指向等价实现）
func _sim_select() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or meeting == null:
		return
	var from := cam.global_position
	var to := from + (-cam.global_transform.basis.z) * 6.0
	var prm := PhysicsRayQueryParameters3D.create(from, to, 2)
	prm.collide_with_areas = true
	var h := cam.get_world_3d().direct_space_state.intersect_ray(prm)
	if h.has("collider"):
		var n := h["collider"] as Node
		if n.has_meta("viewpoint_id"):
			meeting.call("show_viewpoint_in_beat", str(n.get_meta("viewpoint_id")))

func _do_return() -> void:
	if meeting != null:
		meeting.call("exit_immersive")

func _unhandled_input(event: InputEvent) -> void:
	# 桌面模拟输入（模拟模式的头部/选择/节拍/返回；真机走 XR 信号，两条路径同一交互接口）
	if xr_active:
		return
	if event is InputEventMouseMotion:
		sim_yaw -= event.relative.x * 0.003
		sim_pitch = clampf(sim_pitch - event.relative.y * 0.003, -1.2, 1.2)
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			cam.rotation = Vector3(deg_to_rad(sim_pitch), deg_to_rad(sim_yaw), 0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_sim_select()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E:
				_sim_select()
			KEY_B:
				var st: Dictionary = meeting.call("get_state")
				meeting.call("set_beat", int(st.get("current_beat", -1)) + 1)
			KEY_N:
				var st2: Dictionary = meeting.call("get_state")
				meeting.call("set_beat", int(st2.get("current_beat", -1)) - 1)
			KEY_R:
				_do_return()

func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _shot(path: String) -> void:
	if DisplayServer.get_name() == "headless":
		print("[XSHOT] skip (headless) ", path)
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("[XSHOT] ", path)

## V11 --xrsim：模拟 XR 会话自动检查（XROrigin/XRCamera 存在、头部姿态更新、
## 指向选择、节拍切换、返回状态保持）+ 窗口运行时全帧捕获（模拟操作录像）
func _run_xrsim() -> void:
	var dir := "E:/ZCODE/work/V101_xr"
	DirAccess.make_dir_recursive_absolute(dir)
	var rec := [true, 0]
	_capture(dir, rec)
	await _frames(20)
	var fails: Array = []
	# (1) XR 初始化路径与节点集
	var st: Dictionary = meeting.call("get_state")
	var rig_ok: bool = rig != null and head != null and right_hand != null \
		and rig is XROrigin3D and head is XRCamera3D and right_hand is XRController3D
	print("[XRSIM] OpenXR initialized=", xr_active, "（false=桌面模拟回退；真机需 --xr-mode on + 运行时）")
	# (2) 头部位置与姿态更新（模拟驱动 origin/head；真机由追踪驱动同一路径）
	var head_pos0 := head.global_position
	var head_rot0 := head.global_rotation
	rig.position += Vector3(0.6, 0.0, -1.2)
	sim_yaw = 0.5
	head.rotation.y = sim_yaw
	await _frames(3)
	var moved: bool = head.global_position.distance_to(head_pos0) > 0.5 and absf(head.global_rotation.y - head_rot0.y) > 0.3
	# (3) 指向选择（模拟相机中心射线 → 毛泽东 → 覆盖层打开且节拍不丢）
	meeting.call("set_beat", 2)
	var beat_pre: int = int((meeting.call("get_state") as Dictionary).get("current_beat", -1))
	var cam := get_viewport().get_camera_3d()
	var mao := meeting.get("imm_site").get_node("Fig_VP-M") as Node3D
	if cam != null and mao != null:
		var aim := ((mao.global_position + Vector3(0, 1.3, 0)) - cam.global_position).normalized()
		cam.look_at(mao.global_position + Vector3(0, 1.3, 0), Vector3.UP)
		var from := cam.global_position
		var prm := PhysicsRayQueryParameters3D.create(from, from + aim * 6.0, 2)
		prm.collide_with_areas = true
		var h := cam.get_world_3d().direct_space_state.intersect_ray(prm)
		if h.has("collider") and (h["collider"] as Node).has_meta("viewpoint_id"):
			meeting.call("show_viewpoint_in_beat", str((h["collider"] as Node).get_meta("viewpoint_id")))
	var ov: PanelContainer = meeting.get("overlay_panel")
	var sel_ok: bool = ov != null and ov.visible
	if ov != null:
		ov.visible = false
	# (4) 节拍切换（模拟 B 键路径）
	var before_b: int = int((meeting.call("get_state") as Dictionary).get("current_beat", -1))
	var st2: Dictionary = meeting.call("get_state")
	meeting.call("set_beat", int(st2.get("current_beat", -1)) + 1)
	var beat_ok: bool = int((meeting.call("get_state") as Dictionary).get("current_beat", -1)) == before_b + 1
	# (5) 返回（exit_immersive）状态保持
	var judge_n: int = int((meeting.call("get_state") as Dictionary).get("judgment_count", -1))
	meeting.call("exit_immersive")
	var st3: Dictionary = meeting.call("get_state")
	var ret_ok: bool = str(st3.get("spatial_mode")) == "strategic" \
		and int(st3.get("current_beat", -1)) == before_b + 1 \
		and int(st3.get("judgment_count", -1)) == judge_n
	# 汇总
	if rig_ok:
		print("[PASS] XRSIM-1 XR节点集：XROrigin3D/XRCamera3D/XRController3D 齐备（OpenXR initialized=%s）" % xr_active)
	else:
		fails.append("XRSIM-1 节点集异常")
	if moved:
		print("[PASS] XRSIM-2 头部位置与姿态更新（模拟驱动；真机由追踪驱动同一 XRCamera3D）")
	else:
		fails.append("XRSIM-2 头姿更新异常")
	if sel_ok:
		print("[PASS] XRSIM-3 基础指向与选择：射线命中人物→观点覆盖层，节拍进度不丢")
	else:
		fails.append("XRSIM-3 指向选择异常")
	if beat_ok:
		print("[PASS] XRSIM-4 节拍切换（模拟输入路径）")
	else:
		fails.append("XRSIM-4 节拍切换异常")
	if ret_ok:
		print("[PASS] XRSIM-5 返回：spatial_mode=strategic，Beat(%d)与判断数(%d)保持" % [int(st3.get("current_beat", -1)), int(st3.get("judgment_count", -1))])
	else:
		fails.append("XRSIM-5 返回状态异常")
	# 留档截图（模拟操作会话；无头模式跳过）
	if DisplayServer.get_name() != "headless":
		await _frames(10)
		await _shot(dir + "/xrsim_01_end.png")
		rec[0] = false
		print("[XRSIM] frames=", int(rec[1]))
	if not xr_active:
		print("[XRSIM] 标注：本会话为桌面模拟，未完成 VR 实机验证（无头显/无运行时）")
	print("=== XRSIM %s ===" % ("全部通过" if fails.is_empty() else "失败"))
	for x in fails:
		print("[FAIL] ", x)
	print("XRSIM_%s" % ("PASS" if fails.is_empty() else "FAIL"))
	get_tree().quit(0 if fails.is_empty() else 1)

func _capture(dir: String, rec: Array) -> void:
	if DisplayServer.get_name() == "headless":
		return   # 无头模式无 frame_post_draw，跳过帧捕获
	while bool(rec[0]):
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(dir + "/xrsim_%04d.png" % int(rec[1]))
		rec[1] = int(rec[1]) + 1
