extends CanvasLayer
## StartPanel —— 首次进入 / 继续上次 / 重新开始
##
## 启动时先说明“你是谁、要做什么、怎么操作”，再由学习者选择：
##   · 继续上次学习（若存在历史记录）
##   · 重新开始（清除本次学习状态，旧记录仍留在自己的文件里）
## 选择后才进入研究室并打开课程主线。

signal started(resumed: bool)
signal atlas_requested
signal visit_requested

var _root: Control
var _continue_btn: Button
var _restart_btn: Button
var _fresh_btn: Button
var _note: Label


func _ready() -> void:
	layer = 40
	_build()
	visible = false


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	UITheme.fill_canvaslayer_rect(_root)

	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.015, 0.02, 0.88)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var paper := PanelContainer.new()
	paper.custom_minimum_size = Vector2(920, 620)
	paper.add_theme_stylebox_override("panel", UITheme.paper_stylebox())
	center.add_child(paper)
	UITheme.apply_frame(paper)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 46)
	margin.add_theme_constant_override("margin_right", 46)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 30)
	paper.add_child(margin)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)

	var is_mx := UITheme.is_maoxuan()
	var kick := UITheme.section_label("朱 批 书 斋 · 毛 选 讲 读" if is_mx else "档 案 室 · 正 常 讲 座 版", 12, UITheme.INK_SOFT)
	kick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(kick)
	var t := UITheme.title_label("折叠的山河", 46, UITheme.INK)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub := UITheme.body_label("毛选讲课版 · 七讲原文讲读与四渡赤水史实对照" if is_mx else "正常讲座版 · 中央红军长征 · 四渡赤水", 20, UITheme.ACCENT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var line := HSeparator.new()
	line.custom_minimum_size.y = 10
	v.add_child(line)

	var role := UITheme.body_label(
		"本版围绕七讲经典原文节选展开：先读《毛选》文本与读思题，再对照四渡赤水地图与史料写下批注或判断，最后对照讲读要点与历史后来。" if is_mx else (
		"你是当代历史资料研究者。任务不是重演历史人物，而是用档案、年表与地图，"
		+ "分清“计划与行动、记载与示意”，并在关键决策处写下自己的判断与理由。"),
		17, UITheme.INK, true)
	role.custom_minimum_size = Vector2(820, 0)
	v.add_child(role)

	var steps := [
		["1", "读原文与读思题", "按 K（或走到桌 A）打开本讲讲读卡，阅读今日读本节选、读思题与对照史料。"],
		["2", "在桌 B 展开山河", "按 M 把二维省界图展开为三维白模地形；走近桌 B，点击指定地点对照形势。"],
		["3", "写批注、揭示要点", "在第四讲进入苟坝会议作判断；提交批注或回答后，揭示本讲要点与历史后来。"],
	] if is_mx else [
		["1", "在桌 A 读图", "走到桌 A 的“阶段任务卡”，按 E（或 K）读本阶段史料与问题。"],
		["2", "在桌 B 展开山河", "按 M 把二维纸图展开为三维地形；走近桌 B，点击指定地点观察河谷与道路。"],
		["3", "走进历史现场", "在苟坝会议读不同立场的史料。写下你的依据，再对照会后的记载。"],
	]
	for s in steps:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		v.add_child(row)
		var num := UITheme.title_label(str(s[0]), 26, UITheme.ACCENT)
		num.custom_minimum_size = Vector2(34, 0)
		num.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		row.add_child(num)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var h := UITheme.body_label(str(s[1]), 18, UITheme.INK)
		col.add_child(h)
		var d := UITheme.body_label(str(s[2]), 14, UITheme.INK_SOFT, true)
		d.custom_minimum_size = Vector2(740, 0)
		col.add_child(d)

	var ctrl := UITheme.body_label(
		"操作：WASD 移动 · 鼠标环视 ｜ E / 左键 交互 · 右键拖动旋转 · 滚轮缩放 ｜ "
		+ "G 查阅阶段地图 · K 阶段任务 · Tab 课程目录 · M 展开或折回山河",
		13, UITheme.INK_SOFT, true)
	ctrl.custom_minimum_size = Vector2(820, 0)
	v.add_child(ctrl)

	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(grow)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 14)
	v.add_child(btns)
	_continue_btn = UITheme.button("", _on_continue, UITheme.OK)
	_continue_btn.custom_minimum_size = Vector2(280, 48)
	btns.add_child(_continue_btn)
	_restart_btn = UITheme.button("重新开始（清除本次进度）", _on_restart, UITheme.INK_SOFT)
	_restart_btn.custom_minimum_size = Vector2(246, 48)
	btns.add_child(_restart_btn)
	_fresh_btn = UITheme.button("进入讲读室" if is_mx else "开始学习", _on_restart, UITheme.ACCENT)
	_fresh_btn.custom_minimum_size = Vector2(220, 48)
	btns.add_child(_fresh_btn)
	var atlas_button := UITheme.button("自由查阅 · 四渡全图", func() -> void: atlas_requested.emit(), Color(0.32, 0.40, 0.36))
	atlas_button.custom_minimum_size = Vector2(225, 48)
	var browse := HBoxContainer.new()
	browse.alignment = BoxContainer.ALIGNMENT_CENTER
	browse.add_theme_constant_override("separation", 14)
	v.add_child(browse)
	browse.add_child(atlas_button)
	var visit_button := UITheme.button("苟坝会议 · 发言记录", func() -> void: visit_requested.emit(), Color(0.34, 0.35, 0.29))
	visit_button.custom_minimum_size = Vector2(225, 48)
	browse.add_child(visit_button)

	_note = UITheme.body_label("", 12, UITheme.INK_SOFT, true)
	_note.custom_minimum_size = Vector2(820, 0)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_note)


func show_panel(has_previous: bool, done: int) -> void:
	if has_previous:
		_continue_btn.visible = true
		_continue_btn.text = "继续上次学习（已完成 %d/7）" % done
		_restart_btn.visible = true
		_fresh_btn.visible = false
	else:
		_continue_btn.visible = false
		_restart_btn.visible = false
		_fresh_btn.visible = true
	_note.text = "课程按阶段展示史料：读图、看地形、读史料、写判断，再揭示历史后来。“自由查阅 · 四渡全图”可随时返回研究室；“苟坝会议 · 发言记录”退出后回到作品入口，学习记录保留。"
	visible = true
	_root.visible = true


func _on_continue() -> void:
	LearningRecord.resume_session()
	_finish(true)


func _on_restart() -> void:
	LearningRecord.reset_session()
	_finish(false)


func _finish(resumed: bool) -> void:
	visible = false
	_root.visible = false
	started.emit(resumed)