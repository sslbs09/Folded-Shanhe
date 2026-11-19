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

	# 任务完成度
	var tasks: Dictionary = s.get("tasks", {})
	var ev_total := int(tasks.get("evidence", {}).get("total", 0))
	var ev_correct := int(tasks.get("evidence", {}).get("correct", 0))
	var ev_done: bool = tasks.get("evidence", {}).get("completed", false)
	var rv_done: bool = tasks.get("review", {}).get("completed", false)

	y += 8
	var ev_state := "已完成" if ev_done else ("进行中" if ev_total > 0 else "未开始")
	y = add_line(root, "◆ 证据分类：%s（正确 %d / %d）" % [ev_state, ev_correct, ev_total],
		x, y, width, 18, Color(0.75, 0.78, 0.55) if ev_done else Color(0.62, 0.64, 0.60))
	y = add_line(root, "◆ 历史复盘（部署 vs 执行）：%s" % ("已完成" if rv_done else "未完成"),
		x, y, width, 18, Color(0.75, 0.78, 0.55) if rv_done else Color(0.62, 0.64, 0.60))

	var by_type: Dictionary = s.get("events_by_type", {})
	var step1: bool = int(by_type.get("read_archive", 0)) > 0
	var step2: bool = int(by_type.get("map_unfold_completed", 0)) > 0
	var step3: bool = int(by_type.get("locate_place", 0)) > 0
	y = add_line(root, "◆ 步骤：拿起档案 %s ｜ 展开地图 %s ｜ 地点定位 %s" % [
		"✓" if step1 else "—", "✓" if step2 else "—", "✓" if step3 else "—"],
		x, y, width, 16, Color(0.62, 0.64, 0.60))

	# 最近操作
	y += 8
	y = add_line(root, "最近操作：", x, y, width, 16, Color(0.90, 0.86, 0.74))
	var events := LearningRecord.get_events()
	var n := 0
	for i in range(events.size() - 1, -1, -1):
		if n >= 5:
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
			"review_completed": brief = "复盘完成"
			"task_completed": brief = "任务完成 " + str(payload.get("task", ""))
			"session_start": brief = "进入档案研究室"
			_: brief = str(e.get("type", ""))
		y = add_line(root, "· %s" % brief, x + 14, y, width - 14, 14, Color(0.55, 0.58, 0.55))
		n += 1

	add_line(root, "记录文件：user://learning_records/latest.json（可导出供教师核查）",
		x, h - 34, width, 12, Color(0.42, 0.45, 0.42))
