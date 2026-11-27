class_name HUD
extends CanvasLayer
## HUD —— 桌面调试平视界面
##
## 左上：运行模式与当前目标；右上：任务步骤清单；
## 底部中央：交互提示；底部左：操作说明；中央：一次性提示气泡。
## XR 模式下仍保留（供教师用显示器观察），头显内另有 3D 提示。

var mode_label: Label
var objective_label: Label
var prompt_label: Label
var help_label: Label
var task_labels: Array = []
var task_panel: PanelContainer
var flash_label: Label
var _flash_tween: Tween

const TASK_NAMES := [
	"阶段1 查看教学导入（F）",
	"拿起档案并放大阅读",
	"展开地图为三维地形",
	"操作地形（旋转/缩放/观察河谷）",
	"任务A 时间与事件（R）",
	"任务B 史料与地形提交（B）",
	"任务C 理论联系作答（C）",
	"证据分类（T）",
	"阶段4 导出学习结果（O）",
]

func _ready() -> void:
	layer = 10
	_build()

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	UITheme.fill_canvaslayer_rect(root)   # CanvasLayer 锚定兜底

	# 左上：模式 + 目标
	var tl := VBoxContainer.new()
	tl.position = Vector2(16, 12)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tl)
	mode_label = UITheme.body_label("模式：检测中…", 16, Color(0.95, 0.93, 0.86))
	mode_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(mode_label)
	objective_label = UITheme.body_label("", 18, Color(0.98, 0.90, 0.60))
	objective_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(objective_label)

	# 右上：任务清单
	task_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.55)
	sb.set_content_margin_all(10)
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	task_panel.add_theme_stylebox_override("panel", sb)
	task_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	task_panel.custom_minimum_size = Vector2(340, 0)
	task_panel.position = Vector2(-356, 12)
	task_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(task_panel)
	var tv := VBoxContainer.new()
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	task_panel.add_child(tv)
	var tt := UITheme.body_label("学习任务", 16, Color(0.90, 0.86, 0.74))
	tv.add_child(tt)
	for tname in TASK_NAMES:
		var l := UITheme.body_label("○ " + tname, 14, Color(0.75, 0.76, 0.72))
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tv.add_child(l)
		task_labels.append(l)

	# 底部中央：交互提示
	prompt_label = UITheme.body_label("", 20, Color(0.98, 0.94, 0.80))
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_label.position.y -= 86
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prompt_label)

	# 底部左：操作说明
	help_label = UITheme.body_label(
		"点击画面锁定准星 ｜ WASD 移动 · 鼠标环视 ｜ E/左键 交互 · 右键拖动 旋转 · 滚轮 缩放\nF 教学导入 ｜ R 任务A ｜ B 任务B ｜ C 任务C ｜ T 证据分类 ｜ M 展开地图 ｜ O 导出 ｜ L 记录目录 ｜ Esc 释放/关面板", 13, Color(0.80, 0.80, 0.76))
	help_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help_label.position = Vector2(14, -56)
	help_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(help_label)

	# 中央气泡提示（全屏区域居中，长文本自动换行）
	flash_label = UITheme.body_label("", 24, Color(0.98, 0.92, 0.66), true)
	flash_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_label.offset_top = 120.0
	flash_label.offset_bottom = -320.0
	flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flash_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	flash_label.modulate.a = 0.0
	flash_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(flash_label)

func set_mode(text: String) -> void:
	mode_label.text = text

func set_objective(text: String) -> void:
	objective_label.text = "目标：" + text

func set_prompt(text: String) -> void:
	prompt_label.text = text

func set_task_done(index: int) -> void:
	if index >= 0 and index < task_labels.size():
		task_labels[index].text = "✓ " + HUD.TASK_NAMES[index]
		task_labels[index].add_theme_color_override("font_color", Color(0.72, 0.85, 0.55))

func flash(text: String, dur := 2.6) -> void:
	flash_label.text = text
	flash_label.modulate.a = 1.0
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_interval(dur)
	_flash_tween.tween_property(flash_label, "modulate:a", 0.0, 0.6)

func clear_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	flash_label.modulate.a = 0.0

## 正式演示：隐藏模式/性能文字、任务清单与底部快捷键提示，保留目标与交互提示
func set_presentation(on: bool) -> void:
	if mode_label != null:
		mode_label.visible = not on
	if objective_label != null:
		objective_label.visible = not on
	if task_panel != null:
		task_panel.visible = not on
	if help_label != null:
		help_label.visible = not on

## 正式课程：隐藏运行模式与“第一关任务清单”，保留阶段目标与一行操作提示
func set_course_mode(help_text: String) -> void:
	if mode_label != null:
		mode_label.visible = false
	# 目标行让位给研究室左上信息板：两者同处左上，叠在一起只会露出半句尾巴。
	# 下一步文案由 research_room 写进信息板的 note 行。
	if objective_label != null:
		objective_label.visible = false
	if task_panel != null:
		task_panel.visible = false
	if help_label != null:
		help_label.visible = true
		help_label.text = help_text
