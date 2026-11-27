extends Node
## Fonts —— 字体提供 autoload
##
## 历史档案风格字体方案（2026-11 版）：
## 1) 正文/标题：思源宋体（Noto Serif SC，SIL OFL 1.1，随项目分发）
##    —— 宋体横细竖粗、起收有顿笔，比黑体更接近档案、拓片与旧书的气质；
## 2) 引文/史料：楷体（系统 STKaiti / KaiTi，不随包分发，缺失时回退宋体）
##    —— 楷体只用于“引别人的话”，与正文宋体分层，读者一眼分得开叙述与证据；
## 3) 操作提示/数字：思源黑体（保留原有随包字体，小字号更清晰）。
## ThemeDB.fallback_font 设为宋体：未显式指定字体的文本自动带上旧书气。

const SERIF_PATH := "res://assets/fonts/NotoSerifSC-VF.ttf"
const SANS_PATH := "res://assets/fonts/SourceHanSansCN-Regular.otf"

var serif_regular: Font = null
var serif_mid: Font = null
var serif_bold: Font = null
var kai: Font = null
var sans: Font = null
var main_font: Font = null
var _used_fallback := false


func _ready() -> void:
	var base := _load_serif_base()
	if base != null:
		serif_regular = _weighted(base, 400.0)
		serif_mid = _weighted(base, 550.0)
		serif_bold = _weighted(base, 700.0)
	else:
		var sys := _system_serif()
		serif_regular = sys
		serif_mid = sys
		serif_bold = sys
	sans = _load_sans()
	kai = _system_kai()
	main_font = serif_regular
	if main_font != null:
		ThemeDB.fallback_font = main_font
	else:
		_used_fallback = true
		push_warning("[Fonts] 未找到可用中文字体，中文文本可能无法显示。")


func _load_serif_base() -> FontFile:
	if ResourceLoader.exists(SERIF_PATH):
		var f := load(SERIF_PATH)
		if f is FontFile:
			return f
	return null


func _weighted(base: Font, w: float) -> Font:
	# Noto Serif SC 是可变字体：用 FontVariation 取不同字重，不必再分发三份文件
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {"wght": w}
	return fv


func _load_sans() -> Font:
	if ResourceLoader.exists(SANS_PATH):
		var f := load(SANS_PATH)
		if f is Font:
			return f
	return null


func _system_kai() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["KaiTi", "楷体", "STKaiti", "华文楷体", "SimKai", "Noto Serif SC"])
	sf.font_weight = 400
	return sf


func _system_serif() -> Font:
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "SimSun", "宋体", "STSong"])
	return sf


func get_font() -> Font:
	return serif_regular


func get_serif(weight := 400) -> Font:
	if weight >= 650:
		return serif_bold
	if weight >= 500:
		return serif_mid
	return serif_regular


func get_kai() -> Font:
	return kai


func get_sans() -> Font:
	return sans


func is_fallback_only() -> bool:
	return _used_fallback
