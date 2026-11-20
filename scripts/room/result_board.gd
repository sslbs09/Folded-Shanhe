class_name ResultBoard
extends WallBoard
## ResultBoard —— 学习结果区域
##
## 展示本会话学习记录摘要：任务完成度、操作计数、最近操作。
## 数据来自 LearningRecord autoload，可追溯、可导出。

var _host: Node

func _init() -> void:
	name = "ResultBoard"

func build(host: Node) -> void:
	_host = host
	build_frame(Vector2(2.1, 1.3))
	await refresh()

## 每次学习事件后调用（由 main 转发）
func refresh() -> ImageTexture:
	return await render_texture(_host)

func render_content(root: Control) -> void:
	var w := root.size.x
	var h := root.size.y
	var bg := ColorRect.new()
	bg.color = Color(0.16, 0.19, 0.20)
	bg.size = Vector2(w, h)
	root.add_child(bg)

	var x := 26.0
	var width := w - 52.0
	var y := 20.0
	var s := LearningRecord.get_summary()

	y = add_line(root, "学习结果区域（本会话）", x, y, width, 26, Color(0.90, 0.86, 0.74))
	y = add_line(root, "会话 %s ｜ 已记录操作 %d 项" % [s.get("session_id", "-"), s.get("event_count", 0)],
		x, y + 4, width, 15, Color(0.62, 0.64, 0.60))

	# 四项可检查学习成果（阶段4 学习评价）
	var tc: Dictionary = LearningRecord.build_teaching_checks()
	var checks: Dictionary = tc.get("checks", {})
	var labels: Array = HistoryData.teaching_flow.get("evaluation_checks", {}).get("checks", [])
	var tasks: Dictionary = s.get("tasks", {})
	var ev_total := int(tasks.get("evidence", {}).get("total", 0))
	var ev_correct := int(tasks.get("evidence", {}).get("correct", 0))
	var rv_total := int(tasks.get("review", {}).get("total", 0))
	var rv_correct := int(tasks.get("review", {}).get("correct", 0))
	var details: Dictionary = tc.get("details", {})
	var sub_line := {
		"plan_vs_execution": "任务A 判别+纠正 正确 %d/%d" % [rv_correct, rv_total],
		"cite_correct_source": "证据分类 %d/%d；任务B末次提交 %s" % [ev_correct, ev_total,
			"正确" if bool(checks.get("cite_correct_source", false)) else "待核"],
		"terrain_place_match": "任务B 提交 %d 次" % int(details.get("locate_submissions", 0)),
		"evidence_based_explanation": "任务C %d 字%s" % [int(details.get("essay_chars", 0)),
			"（含编号引用）" if bool(details.get("essay_cites_sources", false)) else ""],
	}
	y += 8
	y = add_line(root, "可检查学习成果（阶段4 · 供教师核查）", x, y, width, 17, Color(0.90, 0.86, 0.74))
	for c in labels:
		var cid := str(c.get("id", ""))
		var done: bool = bool(checks.get(cid, false))
		y = add_line(root, "◆ %s：%s ｜ %s" % [str(c.get("label", cid)),
			"已达成" if done else "未达成", str(sub_line.get(cid, ""))],
			x, y, width, 15, Color(0.75, 0.78, 0.55) if done else Color(0.62, 0.64, 0.60))

	var by_type: Dictionary = s.get("events_by_type", {})
	var step1: bool = int(by_type.get("read_archive", 0)) > 0
	var step2: bool = int(by_type.get("map_unfold_completed", 0)) > 0
	var step3: bool = int(by_type.get("locate_place", 0)) > 0
	y = add_line(root, "◆ 实践步骤：档案 %s ｜ 地形 %s ｜ 定位 %s ｜ 导入 %s" % [
		"✓" if step1 else "—", "✓" if step2 else "—", "✓" if step3 else "—",
		"✓" if int(by_type.get("teaching_intro_viewed", 0)) > 0 else "—"],
		x, y, width, 15, Color(0.62, 0.64, 0.60))

	# 最近操作
	y += 6
	y = add_line(root, "最近操作：", x, y, width, 15, Color(0.90, 0.86, 0.74))
	var events := LearningRecord.get_events()
	var n := 0
	for i in range(events.size() - 1, -1, -1):
		if n >= 4:
			break
		var e: Dictionary = events[i]
		var payload: Dictionary = e.get("payload", {})
		var brief := ""
		match str(e.get("type", "")):
			"read_archive": brief = "阅读档案 " + str(payload.get("title", ""))
			"map_unfold_started": brief = "开始展开地图"
			"map_unfold_completed": brief = "地图展开完成"
			"locate_place": brief = "定位地点 " + str(payload.get("name", ""))
			"evidence_answer": brief = "证据作答 %s（%s）" % [str(payload.get("item", "")), "正确" if payload.get("correct", false) else "需复核"]
			"review_answer": brief = "复盘作答 %s（%s）" % [str(payload.get("item", "")), "正确" if payload.get("correct", false) else "需复核"]
			"review_completed": brief = "任务A完成（判别+纠正）"
			"review_correction": brief = "任务A纠正 %s（%s）" % [str(payload.get("item", "")), "正确" if payload.get("correct", false) else "需复核"]
			"locate_submit": brief = "任务B提交 %s（%s）" % [str(payload.get("place_name", payload.get("error_type", "未定位"))), "依据成立" if payload.get("correct", false) else "记为错误类型"]
			"essay_submitted": brief = "任务C提交作答（%d 字）" % int(payload.get("chars", 0))
			"teaching_intro_viewed": brief = "查看教学导入"
			"teaching_result_exported": brief = "导出学习结果"
			"task_completed": brief = "任务完成 " + str(payload.get("task", ""))
			"session_start": brief = "进入档案研究室"
			_: brief = str(e.get("type", ""))
		y = add_line(root, "· %s" % brief, x + 14, y, width - 14, 13, Color(0.55, 0.58, 0.55))
		n += 1

	add_line(root, "按 O 导出教学结果包（teaching_result_latest.json）；原始记录见 latest.json",
		x, h - 34, width, 12, Color(0.42, 0.45, 0.42))
