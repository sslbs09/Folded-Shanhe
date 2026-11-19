class_name ReaderPanel
extends Control
## ReaderPanel —— 档案放大阅读面板
##
## 打开档案卡全文，支持 A-/A+ 字号放大缩小（“拿起档案并放大阅读”）。
## 内容与来源行来自 HistoryData.documents，逐字可追溯。

signal closed()

var _root_box: PanelContainer
var _title: Label
var _badge: Label
var _body: Label
var _status: Label
var _cite: Label
var _doc: Dictionary = {}
var _body_size := 20

const CATEGORY_BADGES := {
	"document_record": "历史文献直接记载",
	"party_history_compilation": "后世权威党史编纂",
	"map_schematic": "地图示意",
	"teaching_assumption": "教学假设（示意）",
}

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UITheme.fill_canvaslayer_rect(self)
	visible = false
	var parts := UITheme.overlay(0.55)
	add_child(parts[0])
	_root_box = parts[1]
	_root_box.custom_minimum_size = Vector2(880, 620)
	_build_content()

func _build_content() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_root_box.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	_title = UITheme.title_label("", 28)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var zoom_out := UITheme.button("A-", func(): _set_body_size(_body_size - 2), UITheme.ACCENT)
	head.add_child(zoom_out)
	var zoom_in := UITheme.button("A+", func(): _set_body_size(_body_size + 2), UITheme.ACCENT)
	head.add_child(zoom_in)

	_badge = UITheme.body_label("", 15, UITheme.ACCENT)
	vb.add_child(_badge)

	var sep := HSeparator.new()
	vb.add_child(sep)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(840, 380)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	_body = UITheme.body_label("", _body_size, UITheme.INK, true)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)

	_status = UITheme.body_label("", 15, UITheme.DANGER)
	vb.add_child(_status)
	_cite = UITheme.body_label("", 14, UITheme.INK_SOFT)
	_cite.custom_minimum_size = Vector2(0, 42)
	vb.add_child(_cite)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	var close := UITheme.button("合上档案（Esc）", func(): close())
	foot.add_child(close)

func _set_body_size(v: int) -> void:
	_body_size = clampi(v, 14, 42)
	_body.add_theme_font_size_override("font_size", _body_size)

func open(doc: Dictionary) -> void:
	_doc = doc
	UITheme.fill_canvaslayer_rect(self)   # 防窗口尺寸变化
	_title.text = str(doc.get("title", "档案"))
	var cat := str(doc.get("category_id", ""))
	_badge.text = "◈ 分类：%s%s" % [
		CATEGORY_BADGES.get(cat, "未分类"),
		"（依据其来源性质判定）" if doc.get("source_ids", []).size() > 0 else "（本项目自制，无史料来源）"]
	_body.text = str(doc.get("body", ""))
	_set_body_size(20)
	_status.text = "◈ " + str(doc.get("status_note", ""))
	_cite.text = HistoryData.sources_citation(doc.get("source_ids", []))
	visible = true
	LearningRecord.log_event("read_archive", {
		"doc": doc.get("id", ""), "title": doc.get("title", ""),
		"source_ids": doc.get("source_ids", []),
	})

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()
