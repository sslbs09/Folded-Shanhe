class_name TimelineBoard
extends WallBoard
## TimelineBoard —— 时间轴墙板
##
## 依据 HistoryData.events 绘制四段事件；明确区分“部署（计划）”与“实施（执行）”，
## 并按基线要求把南渡乌江标为后续事件（本关不展开）。

var study_guide := false

func _init() -> void:
	name = "TimelineBoard"

func build(host: Node) -> void:
	build_frame(Vector2(2.3, 1.15))
	await render_texture(host)

func render_content(root: Control) -> void:
	var w := root.size.x
	var h := root.size.y
	var bg := ColorRect.new()
	bg.color = Color(0.93, 0.91, 0.85)
	bg.size = Vector2(w, h)
	root.add_child(bg)

	var x := 24.0
	var width := w - 48.0
	var y := 16.0
	if study_guide:
		var ink := Color(0.24, 0.21, 0.16)
		var accent := Color(0.47, 0.21, 0.13)
		y = add_line(root, "历史地理研究室", x, y, width, 36, ink)
		y = add_line(root, "读图笔记", x, y + 8.0, width, 26, accent)
		y = add_line(root, "看河流与渡口，沿指北针对照两岸。", x, y + 14.0, width, 21, ink)
		y = add_line(root, "看等高线与山脊，比较纸图和立体地形。", x, y + 10.0, width, 21, ink)
		add_line(root, "对照材料形成的时间，再写下自己的解释。", x, y + 10.0, width, 21, ink)
		return
	y = add_line(root, "时间轴 · 1935年3月（据历史内容基线）", x, y, width, 26, Color(0.28, 0.16, 0.10))
	y += 6

	var role_colors := {
		"background": Color(0.62, 0.58, 0.52),
		"plan": Color(0.72, 0.50, 0.18),
		"execution": Color(0.20, 0.45, 0.42),
		"aftermath": Color(0.55, 0.55, 0.58),
	}
	var role_names := {
		"background": "背景",
		"plan": "部署（计划）",
		"execution": "实施（执行）",
		"aftermath": "后续事件·本关不展开",
	}
	for e in HistoryData.events:
		var role := str(e.get("stage_role", ""))
		var rc: Color = role_colors.get(role, Color.GRAY)
		# 行底色块（左缘色条 + 浅底）
		var bar := ColorRect.new()
		bar.color = rc
		bar.position = Vector2(x - 6, y - 2)
		bar.size = Vector2(4, 44)
		root.add_child(bar)
		var rowbg := ColorRect.new()
		rowbg.color = Color(1, 1, 1, 0.28)
		rowbg.position = Vector2(x, y - 2)
		rowbg.size = Vector2(width, 44)
		root.add_child(rowbg)
		# 日期列 + 内容列
		var date := Label.new()
		date.text = str(e.get("date_label", ""))
		date.position = Vector2(x + 6, y + 2)
		date.size = Vector2(230, 24)
		date.add_theme_font_size_override("font_size", 17)
		date.add_theme_color_override("font_color", rc)
		root.add_child(date)
		var txt := Label.new()
		txt.text = "%s ｜ %s" % [str(e.get("title", "")), str(role_names.get(role, ""))]
		txt.position = Vector2(x + 246, y + 2)
		txt.size = Vector2(width - 252, 24)
		txt.add_theme_font_size_override("font_size", 18)
		txt.add_theme_color_override("font_color", Color(0.16, 0.14, 0.11))
		root.add_child(txt)
		y += 50

	y += 4
	add_line(root, "规则：3月20日“行动部署”与3月21～22日“实际渡河”是不同事件，不可在时间轴上合并。",
		x, y, width, 15, Color(0.50, 0.30, 0.16))
	add_line(root, "南渡乌江为后续事件（3月31日），第一关不展开。",
		x, y + 26, width, 13, Color(0.55, 0.55, 0.58))
