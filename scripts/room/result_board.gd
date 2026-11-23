class_name ResultBoard
extends WallBoard
## ResultBoard —— 学习记录墙板（正式版课程主线）
##
## 展示 7 阶段进度、苟坝判断、最近操作与导出提示。
## 数据全部来自 LearningRecord，不另存进度；可追溯、可导出。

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
	bg.color = Color(0.13, 0.15, 0.155)
	bg.size = Vector2(w, h)
	root.add_child(bg)

	var x := 24.0
	var width := w - 48.0
	var y := 16.0
	var s := LearningRecord.get_summary()
	var cw: Dictionary = LearningRecord.build_course_walkthrough()
	y = add_line(root, "学习记录 · 四渡赤水课程主线", x, y, width, 24, Color(0.93, 0.88, 0.74))
	y = add_line(root, "会话 %s ｜ 已记录 %d 项操作 ｜ 本机记录，不含个人信息" % [
		str(s.get("session_id", "-")), int(s.get("event_count", 0))],
		x, y + 2, width, 13, Color(0.62, 0.64, 0.60))

	var answered := int(cw.get("answered_count", 0))
	var revealed := int(cw.get("revealed_count", 0))
	y += 8
	y = add_line(root, "主线进度：已回答 %d / 7 ｜ 已揭示 %d / 7" % [answered, revealed],
		x, y, width, 18, Color(0.85, 0.78, 0.56))
	var stages: Array = cw.get("stages", [])
	var by_stage := {}
	for st in stages:
		by_stage[str((st as Dictionary).get("stage", ""))] = st as Dictionary
	var names := [
		["N1_zunyi", "1 遵义会议"], ["N2_tucheng", "2 土城/一渡"], ["N3_zhaxi", "3 扎西/二渡"],
		["N4_gouba", "4 苟坝会议"], ["N5_lubanchang", "5 鲁班场"], ["N6_sandu", "6 三渡"],
		["N7_sidu", "7 四渡/复盘"],
	]
	var line := ""
	for pair in names:
		var sid := str(pair[0])
		var st: Dictionary = by_stage.get(sid, {})
		var mark := "○"
		if not st.is_empty():
			mark = "✓" if bool(st.get("revealed", false)) else "●"
		line += "%s %s   " % [mark, str(pair[1])]
	y = add_line(root, line, x, y + 2, width, 13, Color(0.70, 0.74, 0.66))

	var judgment := ""
	var jseq: Array = LearningRecord.build_gouba_walkthrough().get("judgment_sequence", [])
	if not jseq.is_empty():
		var last: Dictionary = jseq[jseq.size() - 1]
		var stance := str(last.get("stance", ""))
		var sn: String = str({"support": "支持进攻", "oppose": "反对进攻", "insufficient": "信息不足"}.get(stance, stance))
		judgment = "已记录（%s）：%s" % [sn, str(last.get("text", "")).substr(0, 34)]
	else:
		judgment = "尚未提交；进入苟坝会议完成判断"
	y += 4
	y = add_line(root, "苟坝判断：" + judgment, x, y, width, 13,
		Color(0.78, 0.82, 0.58) if not jseq.is_empty() else Color(0.66, 0.66, 0.58))

	y += 4
	y = add_line(root, "最近操作：", x, y, width, 14, Color(0.90, 0.86, 0.74))
	var events := LearningRecord.get_events()
	var n := 0
	for i in range(events.size() - 1, -1, -1):
		if n >= 4:
			break
		var e: Dictionary = events[i]
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		var brief := ""
		match t:
			"course_stage_visited": brief = "查看阶段 " + str(p.get("stage", ""))
			"course_stage_answered": brief = "回答阶段 %s（%d 字）" % [str(p.get("stage", "")), int(p.get("chars", 0))]
			"course_stage_revealed": brief = "揭示阶段 " + str(p.get("stage", ""))
			"gouba_judgment": brief = "提交苟坝判断（%s）" % str(p.get("stance", ""))
			"gouba_reveal": brief = "揭示 3/11 之后"
			"map_unfold_completed": brief = "山河展开完成"
			"terrain_manipulated": brief = "旋转/缩放地形"
			"v17_teacher_state": brief = "教师发布：" + str(p.get("chapter", ""))
			"teaching_result_exported": brief = "导出学习记录"
			"session_start": brief = "进入历史研究室"
			_: brief = t
		y = add_line(root, "· " + brief, x + 12, y, width - 12, 12, Color(0.56, 0.60, 0.55))
		n += 1

	add_line(root, "按 Tab 打开课程面板可继续与导出；原始记录见 learning_records/latest.json",
		x, h - 30, width, 11, Color(0.44, 0.47, 0.43))