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

const PREF_SIZE := Vector2(880, 620)
const VIEW_MARGIN := Vector2(64, 48)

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
	_root_box.custom_minimum_size = PREF_SIZE
	_build_content()

func _build_content() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_root_box.add_child(vb)

	var head := HBoxContainer.new()
	vb.add_child(head)
	_title = UITheme.title_label("", 28)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 长标题裁切省略，不把 A-/A+ 按钮挤出面板右缘
	_title.clip_text = true
	head.add_child(_title)
	var zoom_out := UITheme.button("A-", func(): _set_body_size(_body_size - 2), UITheme.ACCENT)
	head.add_child(zoom_out)
	var zoom_in := UITheme.button("A+", func(): _set_body_size(_body_size + 2), UITheme.ACCENT)
	head.add_child(zoom_in)

	_badge = UITheme.body_label("", 15, UITheme.ACCENT, true)
	vb.add_child(_badge)

	var sep := HSeparator.new()
	vb.add_child(sep)

	var scroll := ScrollContainer.new()
	# 只给一个可收缩的下限高度：窗口矮时正文区让位，别把底部按钮顶出屏幕
	scroll.custom_minimum_size = Vector2(0, 160)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)
	_body = UITheme.body_label("", _body_size, UITheme.INK, true)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	# 正文宽随面板收缩：长段落真正换行，不把面板最小宽度顶出视口
	UITheme.fix_scroll_width(scroll, _body, 18.0)

	_status = UITheme.body_label("", 15, UITheme.DANGER, true)
	vb.add_child(_status)
	# 来源行必须换行：D-mapnotice 等档案的来源行很长，不换行会把整块面板撑到视口外
	_cite = UITheme.body_label("", 14, UITheme.INK_SOFT, true)
	vb.add_child(_cite)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	vb.add_child(foot)
	var close := UITheme.button("合上档案（Esc）", func(): close())
	foot.add_child(close)

func _set_body_size(v: int) -> void:
	_body_size = clampi(v, 14, 42)
	_body.add_theme_font_size_override("font_size", _body_size)

## 面板宽高按视口收敛：始终完整落在屏幕内并居中（原先由不换行的来源行撑到 1645 宽，
## 窄于 1600 的窗口会被右缘裁掉 A+ 与“合上档案”）。
func _layout() -> void:
	if _root_box == null:
		return
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var w: float = clampf(vp.x - VIEW_MARGIN.x, 520.0, PREF_SIZE.x)
	var h: float = clampf(vp.y - VIEW_MARGIN.y, 320.0, PREF_SIZE.y)
	_root_box.custom_minimum_size = Vector2(w, h)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_inside_tree() and visible:
		_layout()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()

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
	_layout()
	LearningRecord.log_event("read_archive", {
		"doc": doc.get("id", ""), "title": doc.get("title", ""),
		"source_ids": doc.get("source_ids", []),
	})

func is_open() -> bool:
	return visible

func close() -> void:
	visible = false
	closed.emit()
