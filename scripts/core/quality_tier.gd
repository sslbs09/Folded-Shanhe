extends Node
## QualityTier —— V19 P9 性能与画质档位 autoload。
##
## 职责：
##   1. 启动时按 ProjectSettings 键 shanhe/perf/tier（low|medium|high|off）统一施加
##      渲染档位（MSAA / FXAA / 阴影图集 / 各向异性 / 3D 渲染缩放 / SSAO）。
##   2. 不修改任何几何行为、时序、交互语义；只改渲染成本。
##   3. --bench 模式：在固定机位采样帧率，写 CSV + 截图，退出。
##
## 命令行：
##   --perf-tier=low|medium|high|off     覆盖 ProjectSettings
##   --bench=room|table_a|table_b|all    跑基准（research_room 场景）
##   --bench-out=E:/path/bench.csv       CSV 追加路径
##   --bench-seconds=5.0                 每机位采样秒数
##   --shot-dir=E:/path/after            截图输出目录（可选）
##
## 接线（外部集成时）：
##   - project.godot [autoload] 已注册 QualityTier="*res://scripts/core/quality_tier.gd"
##   - 默认档位：project.godot [shanhe] perf/tier="high"
##   - 切换档位：改 shanhe/perf/tier 或命令行 --perf-tier=，无需改业务代码。

# 固定机位（与 main.gd _run_screenshots 同坐标，保证前后可比）
const CAMERAS := {
	"room": {
		"pos": Vector3(0.0, 2.6, 4.5),
		"target": Vector3(0.0, 1.0, -1.2),
		"unfold": false,
	},
	"table_a": {
		"pos": Vector3(-3.2, 1.55, 2.9),
		"target": Vector3(-2.8, 0.78, 0.8),
		"unfold": false,
	},
	"table_b": {
		"pos": Vector3(1.3, 1.55, 0.9),
		"target": Vector3(2.7, 1.05, -0.7),
		"unfold": true,
	},
}

var tier := ""
var _tier_from_cli := false
var bench_mode := false
var bench_cam := "all"
var bench_out := ""
var bench_seconds := 5.0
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
		_run_bench_deferred()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf-tier="):
			tier = a.substr("--perf-tier=".length())
			_tier_from_cli = true
		elif a.begins_with("--bench="):
			bench_mode = true
			bench_cam = a.substr("--bench=".length())
		elif a.begins_with("--bench-out="):
			bench_out = a.substr("--bench-out=".length())
		elif a.begins_with("--bench-seconds="):
			bench_seconds = float(a.substr("--bench-seconds=".length()))
		elif a.begins_with("--shot-dir="):
			shot_dir = a.substr("--shot-dir=".length())
	if not _tier_from_cli:
		if ProjectSettings.has_setting("shanhe/perf/tier"):
			var t := str(ProjectSettings.get_setting("shanhe/perf/tier", "high"))
			if t != "":
				tier = t
	if tier == "":
		tier = "high"
	print("[QualityTier] tier=%s bench=%s" % [tier, bench_cam if bench_mode else "-"])


func _apply_tier() -> void:
	if tier == "off":
		return

	# 档位表
	var presets := {
		"low": {
			"msaa": Viewport.MSAA_DISABLED,
			"fxaa": Viewport.SCREEN_SPACE_AA_DISABLED,
			"shadow_size": 1024,
			"aniso": 1,
			"scale3d": 0.75,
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
	if not presets.has(tier):
		push_warning("[QualityTier] 未知档位 %s，按 off 处理" % tier)
		return
	var p: Dictionary = presets[tier]

	# 运行时 Viewport 属性（立即生效）
	var vp := get_viewport()
	vp.msaa_3d = p["msaa"]
	vp.screen_space_aa = p["fxaa"]
	vp.scaling_3d_scale = p["scale3d"]

	# 项目设置（autoload 先于业务场景构建，材质/图集在我们之后建，本轮生效）
	ProjectSettings.set_setting("rendering/lights_and_shadows/directional_shadow/size", p["shadow_size"])
	ProjectSettings.set_setting("rendering/textures/default_filters/anisotropic_filtering_level", p["aniso"])
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/ssao_enabled", p["ssao"])
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/ssil_enabled", false)

	print("[QualityTier] 施加: msaa=%s fxaa=%s shadow=%s aniso=%s scale=%s ssao=%s" % [
		p["msaa"], p["fxaa"], p["shadow_size"], p["aniso"], p["scale3d"], p["ssao"]])


# ---------------------------------------------------------------- 基准

func _run_bench_deferred() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await _collect_study()
	if _study == null or _desktop == null:
		push_error("[QualityTier] bench 模式找不到 study/desktop，退出")
		get_tree().quit(2)
		return

	var cams: Array = []
	if bench_cam == "all":
		cams = ["room", "table_a", "table_b"]
	else:
		cams = [bench_cam]

	_ensure_csv_header()

	for cam_name in cams:
		await _bench_one(cam_name)

	print("[QualityTier] bench 完成 -> %s" % bench_out)
	get_tree().quit(0)


func _collect_study() -> void:
	var root := get_tree().root
	var guard := 0
	while guard < 1800:
		await get_tree().process_frame
		guard += 1
		# 递归查找任何带 desktop 属性的节点（main.gd 或 research_room 下的 Study）
		var found := _search_desktop(root)
		if found != null:
			_study = found
			_desktop = found.get("desktop")
			_viewer = found.get("viewer")
			print("[QualityTier] 找到 study=%s desktop=%s viewer=%s" % [found.name, _desktop != null, _viewer != null])
			return
	print("[QualityTier] 轮询超时。root 子节点:")
	for c in root.get_children():
		print("  - ", c.name, " (", c.get_class(), ")")

func _search_desktop(node: Node) -> Node:
	if node.get("desktop") != null and node.get("viewer") != null:
		return node
	for c in node.get_children():
		var r := _search_desktop(c)
		if r != null:
			return r
	return null


func _bench_one(cam_name: String) -> void:
	var spec: Dictionary = CAMERAS[cam_name]

	_desktop.set("enabled", false)
	var cam: Camera3D = _desktop.get("camera")
	if cam == null:
		push_error("[QualityTier] 无 camera 节点")
		return

	if spec.get("unfold", false) and _viewer != null and _viewer.has_method("start_unfold"):
		_viewer.call("start_unfold", false)
		var guard := 0
		while guard < 600:
			await get_tree().process_frame
			guard += 1
			if _viewer.has_method("is_interactive") and bool(_viewer.call("is_interactive")):
				break

	var pos: Vector3 = spec["pos"]
	var tgt: Vector3 = spec["target"]
	cam.global_transform = Transform3D(Basis.looking_at(tgt - pos, Vector3.UP), pos)
	cam.fov = 76.0
	cam.make_current()

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout

	# 采样
	var frames := 0
	var total_delta := 0.0
	var min_d := 999.0
	var max_d := 0.0
	var sum_process := 0.0
	var sum_draw_calls := 0
	var sum_objects := 0
	var sum_prims := 0
	var t := 0.0
	while t < bench_seconds:
		await get_tree().process_frame
		t += _last_delta
		frames += 1
		total_delta += _last_delta
		if _last_delta < min_d:
			min_d = _last_delta
		if _last_delta > max_d:
			max_d = _last_delta
		sum_process += Performance.get_monitor(Performance.TIME_PROCESS)
		sum_draw_calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		sum_objects += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		sum_prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)

	var fps: float = frames / total_delta if total_delta > 0 else 0.0
	var avg_frame: float = total_delta / frames * 1000.0 if frames > 0 else 0.0
	var avg_process: float = sum_process / frames * 1000.0 if frames > 0 else 0.0
	var avg_draw_calls: float = sum_draw_calls / frames if frames > 0 else 0.0
	var avg_objects: float = sum_objects / frames if frames > 0 else 0.0
	var avg_prims: float = sum_prims / frames if frames > 0 else 0.0

	var shot_path := ""
	if shot_dir != "":
		DirAccess.make_dir_recursive_absolute(shot_dir)
		shot_path = "%s/%s_%s.png" % [shot_dir, tier, cam_name]
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shot_path)
		print("[QualityTier] shot -> %s" % shot_path)

	var row := "%s,%s,%d,%.2f,%.2f,%.2f,%.2f,%.2f,%.0f,%.0f,%.0f,%s" % [
		tier, cam_name, frames, fps, avg_frame, min_d * 1000.0, max_d * 1000.0,
		avg_process, avg_draw_calls, avg_objects, avg_prims, shot_path]
	_append_line(row)
	print("[QualityTier] %s/%s fps=%.1f frame=%.2fms proc=%.2fms drawcalls=%.0f objs=%.0f" % [
		tier, cam_name, fps, avg_frame, avg_process, avg_draw_calls, avg_objects])


func _process(delta: float) -> void:
	_last_delta = delta


func _ensure_csv_header() -> void:
	if bench_out == "":
		return
	if not FileAccess.file_exists(bench_out):
		var f := FileAccess.open(bench_out, FileAccess.WRITE)
		if f == null:
			push_error("[QualityTier] 无法创建 %s" % bench_out)
			return
		f.store_line("tier,camera,frames,fps,avg_frame_ms,min_frame_ms,max_frame_ms,avg_process_ms,avg_drawcalls,avg_objects,avg_prims,shot")
		f.close()


func _append_line(line: String) -> void:
	if bench_out == "":
		return
	var f := FileAccess.open(bench_out, FileAccess.READ_WRITE)
	if f == null:
		push_error("[QualityTier] 无法打开 %s" % bench_out)
		return
	f.seek_end()
	f.store_line(line)
	f.close()
