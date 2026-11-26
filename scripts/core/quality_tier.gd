extends Node
## QualityTier —— V19 P9 性能与画质档位 autoload。
##
## 命令行：
##   --perf-tier=low|medium|high|off     覆盖 ProjectSettings
##   --bench=room|table_a|table_b|all    跑基准（research_room 场景）
##   --bench-out=E:/path/bench.csv
##   --bench-seconds=5.0
##   --bench-runs=3                      每机位重复次数
##   --shot-dir=E:/path/after

const CAMERAS := {
	"room": {"pos": Vector3(0.0, 2.6, 4.5), "target": Vector3(0.0, 1.0, -1.2), "unfold": false},
	"table_a": {"pos": Vector3(-3.2, 1.55, 2.9), "target": Vector3(-2.8, 0.78, 0.8), "unfold": false},
	"table_b": {"pos": Vector3(1.3, 1.55, 0.9), "target": Vector3(2.7, 1.05, -0.7), "unfold": true},
}

var tier := ""
var _tier_from_cli := false
var bench_mode := false
var bench_cam := "all"
var bench_out := ""
var bench_seconds := 5.0
var bench_runs := 3
var shot_dir := ""
var _study: Node = null
var _desktop: Node = null
var _viewer: Node = null
var _last_delta := 0.0


func _ready() -> void:
	process_priority = -1000
	_parse_args()
	_apply_tier()
	if bench_mode:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0  # 解除 project.godot 的 120fps 上限
		_run_bench_deferred()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-tier="):
			tier = a.substr("--perf-tier=".length()); _tier_from_cli = true
		elif a.begins_with("--bench="):
			bench_mode = true; bench_cam = a.substr("--bench=".length())
		elif a.begins_with("--bench-out="):
			bench_out = a.substr("--bench-out=".length())
		elif a.begins_with("--bench-seconds="):
			bench_seconds = float(a.substr("--bench-seconds=".length()))
		elif a.begins_with("--bench-runs="):
			bench_runs = int(a.substr("--bench-runs=".length()))
		elif a.begins_with("--shot-dir="):
			shot_dir = a.substr("--shot-dir=".length())
	if not _tier_from_cli and ProjectSettings.has_setting("shanhe/perf/tier"):
		var t := str(ProjectSettings.get_setting("shanhe/perf/tier", "high"))
		if t != "": tier = t
	if tier == "": tier = "high"
	print("[QualityTier] tier=%s bench=%s" % [tier, bench_cam if bench_mode else "-"])


func _apply_tier() -> void:
	if tier == "off":
		# 不施加，但读回基线值
		var vp := get_viewport()
		print("[QualityTier] 施加(off=基线) msaa=%s scale=%.2f ssao=%s shadow=%s" % [
			vp.msaa_3d, vp.scaling_3d_scale,
			ProjectSettings.get_setting("rendering/anti_aliasing/quality/ssao_enabled"),
			ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size")])
		return

	var presets := {
		"low": {
			"msaa": Viewport.MSAA_DISABLED,
			"fxaa": Viewport.SCREEN_SPACE_AA_DISABLED,
			"shadow_size": 1024,
			"aniso": 1,
			"scale3d": 0.6,
			"ssao": false,
		},
		"medium": {
			"msaa": Viewport.MSAA_2X,
			"fxaa": Viewport.SCREEN_SPACE_AA_DISABLED,
			"shadow_size": 2048,
			"aniso": 4,
			"scale3d": 1.0,
			"ssao": false,
		},
		"high": {
			"msaa": Viewport.MSAA_4X,
			"fxaa": Viewport.SCREEN_SPACE_AA_DISABLED,
			"shadow_size": 4096,
			"aniso": 8,
			"scale3d": 1.0,
			"ssao": true,
		},
	}
	var p: Dictionary = presets[tier]

	var vp := get_viewport()
	vp.msaa_3d = p["msaa"]
	vp.screen_space_aa = p["fxaa"]
	vp.scaling_3d_scale = p["scale3d"]
	ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/size", p["shadow_size"])
	ProjectSettings.set_setting("rendering/textures/default_filters/anisotropic_filtering_level", p["aniso"])
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/ssao_enabled", p["ssao"])
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/ssil_enabled", false)

	# 读回实际生效值
	print("[QualityTier] 施加: msaa=%s scale=%.2f shadow=%s ssao=%s" % [
		p["msaa"], p["scale3d"], p["shadow_size"], p["ssao"]])
	print("[QualityTier] 读回: msaa=%s scale=%.3f shadow=%s ssao=%s ssil=%s" % [
		vp.msaa_3d, vp.scaling_3d_scale,
		ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"),
		ProjectSettings.get_setting("rendering/anti_aliasing/quality/ssao_enabled"),
		ProjectSettings.get_setting("rendering/anti_aliasing/quality/ssil_enabled")])


# ---------------------------------------------------------------- 基准

func _run_bench_deferred() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await _collect_study()
	if _study == null or _desktop == null:
		push_error("[QualityTier] bench 找不到 study/desktop")
		get_tree().quit(2); return

	var cams: Array = []
	if bench_cam == "all": cams = ["room", "table_a", "table_b"]
	else: cams = [bench_cam]

	_ensure_csv_header()
	for cam_name in cams:
		for run in range(1, bench_runs + 1):
			await _bench_one(cam_name, run)

	# 最后截一张图（只在第1次run时截）
	print("[QualityTier] bench 完成 -> %s" % bench_out)
	get_tree().quit(0)


func _collect_study() -> void:
	var root := get_tree().root
	var guard := 0
	while guard < 1800:
		await get_tree().process_frame
		guard += 1
		var found := _search_desktop(root)
		if found != null:
			_study = found; _desktop = found.get("desktop"); _viewer = found.get("viewer")
			print("[QualityTier] 找到 study=%s" % found.name)
			return


func _search_desktop(node: Node) -> Node:
	if node.get("desktop") != null and node.get("viewer") != null:
		return node
	for c in node.get_children():
		var r := _search_desktop(c)
		if r != null: return r
	return null


func _bench_one(cam_name: String, run: int) -> void:
	var spec: Dictionary = CAMERAS[cam_name]
	_desktop.set("enabled", false)
	var cam: Camera3D = _desktop.get("camera")

	if spec.get("unfold", false) and _viewer != null and _viewer.has_method("start_unfold"):
		_viewer.call("start_unfold", false)
		var guard := 0
		while guard < 600:
			await get_tree().process_frame; guard += 1
			if _viewer.has_method("is_interactive") and bool(_viewer.call("is_interactive")): break

	var pos: Vector3 = spec["pos"]; var tgt: Vector3 = spec["target"]
	cam.global_transform = Transform3D(Basis.looking_at(tgt - pos, Vector3.UP), pos)
	cam.fov = 76.0
	cam.make_current()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout

	# 采集每帧 delta
	var deltas: Array = []
	var t := 0.0
	while t < bench_seconds:
		await get_tree().process_frame
		t += _last_delta
		deltas.append(_last_delta)

	# 计算统计量
	deltas.sort()
	var n := deltas.size()
	var total_ms := 0.0
	for d in deltas: total_ms += d
	var avg_ms := total_ms / n * 1000.0
	var fps := 1000.0 / avg_ms if avg_ms > 0 else 0.0
	var median_ms: float = deltas[n / 2] * 1000.0
	# 1% low = 第99百分位帧时间（最慢的1%那一档），不是最快
	var p1_idx: int = mini(n - 1, int(n * 0.99))
	var p1_ms: float = deltas[p1_idx] * 1000.0
	var min_ms: float = deltas[0] * 1000.0
	var max_ms: float = deltas[n - 1] * 1000.0

	# 读回档位值（采样结束后）
	var vp := get_viewport()
	var msaa_rb := vp.msaa_3d
	var scale_rb: float = vp.scaling_3d_scale
	var ssao_val: Variant = ProjectSettings.get_setting("rendering/anti_aliasing/quality/ssao_enabled")
	var ssao_rb: bool = bool(ssao_val) if ssao_val != null else false
	var shadow_rb: int = ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size")
	var engine_fps := Engine.get_frames_per_second()
	var monitor_fps: float = Performance.get_monitor(Performance.TIME_FPS)
	var monitor_proc: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var drawcalls: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var objects: float = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)

	# 截图：只在第1次run、每档截一次
	var shot_path := ""
	if run == 1 and shot_dir != "":
		DirAccess.make_dir_recursive_absolute(shot_dir)
		shot_path = "%s/%s_%s.png" % [shot_dir, tier, cam_name]
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)

	var row := "%s,%s,%d,%.1f,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%.2f,%s,%s,%.0f,%.0f,%.1f,%.1f" % [
		tier, cam_name, run, fps, avg_ms, median_ms, p1_ms, min_ms, max_ms,
		msaa_rb, scale_rb, str(ssao_rb), shadow_rb,
		drawcalls, objects, engine_fps, monitor_proc]
	_append_line(row)
	print("[QualityTier] %s/%s run%d fps=%.1f avg=%.2f med=%.2f p1low=%.2f min=%.2f max=%.2f | rb:msaa=%d scale=%.2f ssao=%s shadow=%s | engfps=%.1f mon_fps=%.1f mon_proc=%.1fms" % [
		tier, cam_name, run, fps, avg_ms, median_ms, p1_ms, min_ms, max_ms,
		msaa_rb, scale_rb, str(ssao_rb), shadow_rb, engine_fps, monitor_fps, monitor_proc])


func _process(delta: float) -> void:
	_last_delta = delta


func _ensure_csv_header() -> void:
	if bench_out == "": return
	if not FileAccess.file_exists(bench_out):
		var f := FileAccess.open(bench_out, FileAccess.WRITE)
		if f == null: return
		f.store_line("tier,camera,run,fps,avg_frame_ms,median_ms,p1_low_ms,min_ms,max_ms,msaa_rb,scale_rb,ssao_rb,shadow_rb,drawcalls,objects,engine_fps,monitor_proc_ms")
		f.close()


func _append_line(line: String) -> void:
	if bench_out == "": return
	var f := FileAccess.open(bench_out, FileAccess.READ_WRITE)
	if f == null: return
	f.seek_end(); f.store_line(line); f.close()
