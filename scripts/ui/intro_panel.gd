class_name IntroPanel
extends Control
## IntroPanel —— 教学导入面板（阶段1 教师导入）
##
## 提供课程主题（拟应用表述）、历史背景、导入问题与教学任务说明，
## 供教师投屏讲解或学生课前预览。内容来自 HistoryData.teaching_flow（可独立替换审查）。
## 课程章节对应与思政表述一律标注“拟应用，待思政教师确认”。

signal started_practice()
signal closed()

var _main_vb: VBoxContainer

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	var parts := UITheme.overlay(0.62)
	add_child(parts[0])
	var panel: PanelContainer = parts[1]
	panel.custom_minimum_size = Vector2(1010, 700)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	_main_vb = VBoxContainer.new()
	_main_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_vb.add_theme_constant_override("separation", 10)
	scroll.add_child(_main_vb)
	UITheme.fix_scroll_width(scroll, _main_vb)
	_build_content()

func has_content() -> bool:
	return not HistoryData.teaching_flow.get("stage1_intro", {}).is_empty()

func _build_content() -> void:
	var tf: Dictionary = HistoryData.teaching_flow
	var intro: Dictionary = tf.get("stage1_intro", {})
	var meta: Dictionary = tf.get("meta", {})

	var head := UITheme.title_label("阶段1 · " + str(intro.get("title", "教学导入")), 26)
	_main_vb.add_child(head)
	var work := UITheme.body_label("《%s》%s ｜ 教学活动约 %d 分钟" % [
		str(meta.get("work_title", "")), str(meta.get("module_title", "")),
		int(meta.get("activity_minutes", 20))], 16, UITheme.ACCENT, true)
	_main_vb.add_child(work)
	var course := UITheme.body_label("拟应用课程：%s\n拟应用主题：%s\n%s" % [
		str(meta.get("target_course", "")), str(meta.get("target_theme", "")),
		str(meta.get("chapter_note", ""))], 15, UITheme.INK_SOFT, true)
	_main_vb.add_child(course)

	var role := UITheme.body_label("◆ " + str(intro.get("role_text", "")), 17, UITheme.DANGER, true)
	_main_vb.add_child(role)

	_section("教学目标")
	for o in intro.get("objectives", []):
		_main_vb.add_child(UITheme.body_label("· " + str(o), 16, UITheme.INK, true))

	_section("历史背景（全部取自基线来源）")
	for b in intro.get("background", []):
		_main_vb.add_child(UITheme.body_label("· " + str(b), 16, UITheme.INK, true))
	var cite := UITheme.body_label(HistoryData.sources_citation(intro.get("source_ids", [])), 13, UITheme.INK_SOFT, true)
	_main_vb.add_child(cite)

	_section("导入问题（教师讲解 / 学生先想一想）")
	var idx := 1
	for qs in intro.get("questions", []):
		_main_vb.add_child(UITheme.body_label("%d. %s" % [idx, str(qs)], 16, UITheme.ACCENT, true))
		idx += 1

	_section("四个阶段与按键")
	var stages: Array = tf.get("stages", [])
	for stg in stages:
		_main_vb.add_child(UITheme.body_label("· %s ｜ %s" % [
			str(stg.get("name", "")), str(stg.get("how", ""))], 14, UITheme.INK_SOFT, true))

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	_main_vb.add_child(foot)
	foot.add_child(UITheme.button("先随便看看", func(): close(), UITheme.DANGER))
	foot.add_child(UITheme.button("开始 VR 实践 →", _start))

func _section(caption: String) -> void:
	_main_vb.add_child(UITheme.title_label(caption, 18, UITheme.INK))

func _start() -> void:
	LearningRecord.log_event("teaching_intro_viewed", {
		"questions": HistoryData.teaching_flow.get("stage1_intro", {}).get("questions", []).size()})
	started_practice.emit()
	close()

func open() -> void:
	UITheme.fill_canvaslayer_rect(self)
	visible = true

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()
