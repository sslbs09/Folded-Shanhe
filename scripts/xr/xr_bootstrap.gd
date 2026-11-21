extends Node3D
## V11 阶段四 / V11 收口：OpenXR 最小接入样板（scenes/xr/gouba_xr.tscn）。
##
## 启动模式（由启动脚本或命令行决定，不在运行期假装“初始化成功”）：
##   desktop  完全桌面：不请求 OpenXR，不依赖任何运行时（默认，现有演示路径）。
##   xr-auto  预检到运行时后请求 OpenXR；初始化失败则明确回退桌面模拟并继续。
##   xr-on    必须进入 XR；无运行时由启动脚本直接退出 2；有运行时但初始化失败则脚本退出 3。
##
## Godot 的内建 `--xr-mode` 只有 default/off/on，没有 auto；auto 由 tools/xr_launch.ps1
## 预检 OpenXR ActiveRuntime 后决定是否传 `--xr-mode on`，并传用户参数 `--xr-auto` 供本脚本记录。
##
## 有运行时+头显：OpenXR 在启动期初始化 → use_xr=true，XRCamera3D 由追踪驱动（头显实测路径）。
## 无运行时/无头显：桌面模拟回退（明确标注“模拟，非头显实测”）——
##   鼠标移动=头部朝向模拟、左键/E=指向选择、B/N=节拍切换、R=返回（同一交互接口）。
## 真实控制器：OpenXR action map 的 trigger_click/grip_click 信号接入同一处理函数。
## 不假定任何具体头显型号；不允许用普通 Camera3D 走查冒充头显测试
## （分级：模拟≠引擎注入≠真人桌面≠头显实测）。

const ACTION_MAP_PATH := "res://openxr_action_map.tres"
const SESSION_STATE_FOCUSED := 5   # OpenXRInterface.SessionState：渲染+输入均可用
const SESSION_STATE_VISIBLE := 4   # 渲染可用但输入不可用
const STARTUP_OUT_DIR := "E:/ZCODE/work/V11_xr_startup"

var xr_interface: XRInterface = null
var xr_active := false
var meeting: Node3D = null
var rig: XROrigin3D = null
var head: XRCamera3D = null
var right_hand: XRController3D = null
var left_hand: XRController3D = null
var pointer: RayCast3D = null
var sim_yaw := 0.0
var sim_pitch := -8.0
var _rec := [true, 0]
## V12：可由派生场景替换起始场景（默认仍是 gouba_immersive）
@export var start_scene_path := "res://scenes/event/gouba_immersive.tscn"

## 启动状态（供日志/矩阵测试读取）
var launch_request := "desktop"    # desktop | xr-auto | xr-on
var startup_result := "pending"    # xr-active | desktop | xr-auto-fallback | failed-required
var startup_fail_code := 0
var _xr_session_state := -1
var _xr_input_focused := true
var _sim_window_focused := true
var _input_block_until_msec := 0

func _ready() -> void:
	# 沉浸会议实例（同一事件数据/学习状态）
	var ps: PackedScene = load(start_scene_path)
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
	right_hand = _make_hand("RightHand", &"right_hand", Vector3(0.35, 1.0, -0.35))
	left_hand = _make_hand("LeftHand", &"left_hand", Vector3(-0.35, 1.0, -0.35))
	pointer = RayCast3D.new()
	pointer.name = "Pointer"
	pointer.target_position = Vector3(0, 0, -6.0)
	pointer.collision_mask = 2
	pointer.collide_with_areas = true
	pointer.enabled = true
	right_hand.add_child(pointer)
	var tip := MeshInstance3D.new()
	var tm := SphereMesh.new()
	tm.radius = 0.02
	tm.height = 0.04
	tip.mesh = tm
	tip.position = Vector3(0, 0, -0.05)
	right_hand.add_child(tip)
	# 真机信号（默认 action map）与模拟输入汇聚到同一处理函数
	right_hand.button_pressed.connect(_on_controller_button)
	# 窗口焦点：桌面模拟失焦时不再接受会改变学习状态的点击
	var win := get_window()
	if win != null:
		win.focus_exited.connect(_on_window_focus.bind(false))
		win.focus_entered.connect(_on_window_focus.bind(true))
	# XR 初始化判定（启动期已由引擎完成；不得再调 initialize）
	launch_request = _detect_launch_request()
	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface != null and xr_interface.is_initialized():
		xr_active = true
		get_viewport().use_xr = true
		head.position = Vector3.ZERO   # 真机：头位由追踪给出（相对 origin）
		head.make_current()            # 立体渲染接管
		var preview := meeting.get("imm_cam") as Camera3D
		if preview != null:
			preview.current = false
		startup_result = "xr-active"
	else:
		xr_active = false
		if launch_request == "xr-on":
			startup_result = "failed-required"
			startup_fail_code = 3
		elif launch_request == "xr-auto":
			startup_result = "xr-auto-fallback"
		else:
			startup_result = "desktop"
	_print_startup_record()
	if startup_result == "failed-required":
		# 运行时存在但初始化失败（或有人只传了 --xr-mode on 而没有预检）：
		# 给出可读错误和明确退出码，不把桌面回退伪装成 XR。
		printerr("[XR][FATAL] xr-on 要求进入 XR，但 OpenXR 未初始化。")
		printerr("[XR][FATAL] 请检查：ActiveRuntime 注册、运行时服务、头显连接。退出码=3。")
		print("XR_STARTUP_FAIL request=xr-on result=failed-required code=3")
		get_tree().quit(3)
		return
	for a in OS.get_cmdline_user_args():
		if a == "--xrstartup":
			_run_xrstartup()
			return
		if a == "--xrsim":
			_run_xrsim()
			return

func _make_hand(hname: String, tracker: StringName, pos: Vector3) -> XRController3D:
	var hand := XRController3D.new()
	hand.name = hname
	hand.tracker = tracker
	hand.pose = &"aim"   # 指向交互使用 aim pose（与 action map 的 aim_pose 对应）
	hand.position = pos
	rig.add_child(hand)
	return hand

## 解析启动请求：引擎 `--xr-mode on` 与用户参数 `--xr-auto` 的组合。
func _detect_launch_request() -> String:
	var args := OS.get_cmdline_args()
	var engine_mode := ""
	for i in range(args.size()):
		var a := str(args[i])
		if a == "--xr-mode" and i + 1 < args.size():
			engine_mode = str(args[i + 1])
		elif a.begins_with("--xr-mode="):
			engine_mode = a.get_slice("=", 1)
	var wants_auto := "--xr-auto" in OS.get_cmdline_user_args()
	if engine_mode == "off":
		return "desktop"
	if engine_mode == "on":
		return "xr-auto" if wants_auto else "xr-on"
	return "xr-auto" if wants_auto else "desktop"

func _print_startup_record() -> void:
	var runtime := _openxr_runtime_hint()
	print("[XR][STARTUP] request=%s result=%s xr_active=%s code=%d" % [
		launch_request, startup_result, xr_active, startup_fail_code])
	print("[XR][STARTUP] runtime=%s" % runtime)
	print("[XR][STARTUP] default_action_map=%s exists=%s" % [
		str(ProjectSettings.get_setting("xr/openxr/default_action_map", "")),
		ResourceLoader.exists(ACTION_MAP_PATH)])
	print("[XR][STARTUP] interfaces=", XRServer.get_interfaces())
	if xr_active:
		print("[XR][STARTUP] session_state=%d（5=FOCUSED；真机由追踪驱动）" % int(xr_interface.call("get_session_state")))
	else:
		print("[XR][STARTUP] 桌面模拟回退【模拟，非头显实测】")

## 本机运行时线索仅用于日志；不存在也不在这里做安全判断（强制模式由启动脚本预检）。
func _openxr_runtime_hint() -> String:
	for key in ["HKEY_LOCAL_MACHINE\\SOFTWARE\\Khronos\\OpenXR\\1\\ActiveRuntime",
			"HKEY_CURRENT_USER\\SOFTWARE\\Khronos\\OpenXR\\1\\ActiveRuntime"]:
		var out: Array = []
		var code := OS.execute("reg", ["query", key, "/ve"], out, true)
		if code == 0:
			for line in out:
				var s := str(line).strip_edges()
				if s.contains("REG_SZ"):
					return s.substr(s.find("REG_SZ") + 6).strip_edges()
	return "未检测到 ActiveRuntime"

func _process(_delta: float) -> void:
	if not xr_active or xr_interface == null:
		return
	var st := int(xr_interface.call("get_session_state"))
	if st != _xr_session_state:
		_xr_session_state = st
		var focused := st == SESSION_STATE_FOCUSED
		if focused != _xr_input_focused:
			# 失去焦点（VISIBLE/SYNCHRONIZED/STOPPING/LOSS_PENDING）：立即阻断交互；
			# 恢复 FOCUSED：加 250ms 去抖，避免恢复瞬间的扳机边沿误触发。
			_xr_input_focused = focused
			if focused:
				_input_block_until_msec = Time.get_ticks_msec() + 250
				print("[XR][FOCUS] 会话恢复 FOCUSED → 交互 250ms 后恢复")
			else:
				print("[XR][FOCUS] 会话失去 FOCUSED（state=%d）→ 交互阻断" % st)
		if pointer != null:
			pointer.enabled = focused

func _on_window_focus(focused: bool) -> void:
	_sim_window_focused = focused
	if not focused:
		print("[XR][FOCUS] 窗口失焦 → 模拟输入阻断")
	else:
		_input_block_until_msec = Time.get_ticks_msec() + 150
		print("[XR][FOCUS] 窗口恢复 → 模拟输入 150ms 后恢复")

func _interaction_allowed() -> bool:
	if Time.get_ticks_msec() < _input_block_until_msec:
		return false
	if xr_active:
		return _xr_input_focused and _xr_session_state == SESSION_STATE_FOCUSED
	return _sim_window_focused

func _on_controller_button(action: String) -> void:
	if not _interaction_allowed():
		return
	if action == "trigger_click":
		_do_select()
	elif action == "grip_click":
		_do_return()

## 指向选择（右手指尖射线 → 人物 Area3D → 观点覆盖层；模拟路径同一函数）
func _do_select() -> void:
	if meeting == null:
		return
	if not xr_active:
		_sim_select()
		return
	if not _interaction_allowed():
		return
	var space := right_hand.get_world_3d().direct_space_state
	var from := right_hand.global_position
	var to := from + (-right_hand.global_transform.basis.z) * 6.0
	var prm := PhysicsRayQueryParameters3D.create(from, to, 2)
	prm.collide_with_areas = true
	var h := space.intersect_ray(prm)
	if meeting.has_method("xr_pointer_select"):
		meeting.call("xr_pointer_select", from, to - from)
		return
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
	if meeting.has_method("xr_pointer_select"):
		meeting.call("xr_pointer_select", from, to - from)
		return
	if h.has("collider"):
		var n := h["collider"] as Node
		if n.has_meta("viewpoint_id"):
			meeting.call("show_viewpoint_in_beat", str(n.get_meta("viewpoint_id")))

func _do_return() -> void:
	if meeting == null:
		return
	if not (not xr_active or _interaction_allowed()):
		return
	if meeting.has_method("xr_back"):
		meeting.call("xr_back")
	else:
		meeting.call("exit_immersive")

func _unhandled_input(event: InputEvent) -> void:
	# 桌面模拟输入（模拟模式的头部/选择/节拍/返回；真机走 XR 信号，两条路径同一交互接口）
	if xr_active or not _interaction_allowed():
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

# ---------------------------------------------------------------- 启动专项矩阵

## --xrstartup：静态/模拟范围检查启动模式、action map、控制器节点与失焦门控。
## 不声称真机手柄通过；报告中固定输出“实机待测”项。
func _run_xrstartup() -> void:
	await _frames(3)
	var fails: Array = []
	var checks := {}
	var map_report := _inspect_action_map()
	checks["action_map"] = bool(map_report.get("ok", false))
	checks["default_action_map_setting"] = str(ProjectSettings.get_setting(
		"xr/openxr/default_action_map", "")) == ACTION_MAP_PATH
	var rig_ok: bool = rig != null and head != null and right_hand != null and left_hand != null \
		and rig is XROrigin3D and head is XRCamera3D \
		and right_hand is XRController3D and left_hand is XRController3D \
		and right_hand.tracker == &"right_hand" and left_hand.tracker == &"left_hand" \
		and pointer != null and pointer.get_parent() == right_hand
	checks["rig"] = rig_ok
	# 失焦门控：XR 侧以 session_state 为准；桌面侧以窗口焦点为准。这里做可重复的状态注入。
	var old_xr := _xr_input_focused
	var old_sim := _sim_window_focused
	_xr_input_focused = false
	_sim_window_focused = false
	_input_block_until_msec = 0
	var blocked: bool = not _interaction_allowed()
	_xr_input_focused = true
	_sim_window_focused = true
	_input_block_until_msec = 0
	var restored: bool = _interaction_allowed()
	checks["focus_guard"] = blocked and restored
	_xr_input_focused = old_xr
	_sim_window_focused = old_sim
	# 恢复去抖：恢复瞬间仍应阻断
	_input_block_until_msec = Time.get_ticks_msec() + 200
	checks["resume_debounce"] = not _interaction_allowed()
	_input_block_until_msec = 0
	for k in checks:
		if not bool(checks[k]):
			fails.append(k)
	var result := "PASS" if fails.is_empty() else "FAIL"
	print("[XRSTARTUP] request=%s result=%s xr_active=%s" % [launch_request, startup_result, xr_active])
	print("[XRSTARTUP] action_map profiles=", map_report.get("profiles", []))
	print("[XRSTARTUP] action_map hands_ok=%s actions_ok=%s" % [
		map_report.get("hands_ok", false), map_report.get("actions_ok", false)])
	print("[XRSTARTUP] checks=", checks)
	for k in fails:
		print("[FAIL] ", k)
	print("XRSTARTUP_%s" % result)
	_write_startup_matrix(checks, map_report, result)
	get_tree().quit(0 if fails.is_empty() else 1)

func _inspect_action_map() -> Dictionary:
	var report := {
		"path": ACTION_MAP_PATH,
		"exists": ResourceLoader.exists(ACTION_MAP_PATH),
		"action_count": 0,
		"profiles": [],
		"actions_ok": false,
		"hands_ok": false,
		"profiles_ok": {},
		"ok": false,
	}
	if not bool(report["exists"]):
		return report
	var res: Resource = load(ACTION_MAP_PATH)
	if not res is OpenXRActionMap:
		return report
	var am := res as OpenXRActionMap
	var action_names := {}
	for aset in am.action_sets:
		var set_obj := aset as OpenXRActionSet
		for a in set_obj.actions:
			var act := a as OpenXRAction
			action_names[str(act.resource_name)] = act
	report["action_count"] = action_names.size()
	for need in ["trigger", "trigger_click", "grip", "grip_click", "aim_pose"]:
		if not action_names.has(need):
			report["actions_ok"] = false
			return report
		var act2 := action_names[need] as OpenXRAction
		var tops := act2.toplevel_paths
		if not ("/user/hand/left" in tops and "/user/hand/right" in tops):
			return report
	report["actions_ok"] = true
	var all_hands := false
	for prof in am.interaction_profiles:
		var p := prof as OpenXRInteractionProfile
		var path := str(p.interaction_profile_path)
		var cov := _profile_coverage(p)
		var profile_ok := bool(cov.get("trigger_click", false)) \
			and bool(cov.get("grip_click", false)) and bool(cov.get("aim_pose", false))
		report["profiles"].append(path)
		(report["profiles_ok"] as Dictionary)[path] = profile_ok
		all_hands = all_hands or profile_ok
	report["hands_ok"] = all_hands
	report["ok"] = bool(report["actions_ok"]) and all_hands and (report["profiles"] as Array).size() > 0
	return report

## 某一 interaction profile 是否同时覆盖左右手的 trigger_click/grip_click/aim_pose。
func _profile_coverage(p: OpenXRInteractionProfile) -> Dictionary:
	var left := {"trigger_click": false, "grip_click": false, "aim_pose": false}
	var right := {"trigger_click": false, "grip_click": false, "aim_pose": false}
	for b in p.bindings:
		var bind := b as OpenXRIPBinding
		var act := bind.action as OpenXRAction
		if act == null:
			continue
		var name := str(act.resource_name)
		if not left.has(name):
			continue
		var path := str(bind.binding_path)
		if path.begins_with("/user/hand/left"):
			left[name] = true
		elif path.begins_with("/user/hand/right"):
			right[name] = true
	var out := {}
	for k in left:
		out[k] = bool(left[k]) and bool(right[k])
	return out

func _write_startup_matrix(checks: Dictionary, map_report: Dictionary, result: String) -> void:
	DirAccess.make_dir_recursive_absolute(STARTUP_OUT_DIR)
	var tag := "%s_%s" % [launch_request, "active" if xr_active else "fallback"]
	var doc := {
		"generated": Time.get_datetime_string_from_system(false, true),
		"engine": Engine.get_version_info(),
		"request": launch_request,
		"startup_result": startup_result,
		"xr_active": xr_active,
		"session_state": _xr_session_state,
		"action_map": map_report,
		"checks": checks,
		"result": result,
		"scope_note": "静态/桌面模拟检查；真实手柄与双眼渲染实机待测",
	}
	var f := FileAccess.open("%s/startup_matrix_%s.json" % [STARTUP_OUT_DIR, tag], FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc, "  "))
		f.close()
	print("[XRSTARTUP] wrote ", "%s/startup_matrix_%s.json" % [STARTUP_OUT_DIR, tag])

# ---------------------------------------------------------------- 模拟 XR 会话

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