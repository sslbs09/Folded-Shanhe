extends Node
## Fonts —— 字体提供 autoload
##
## 中文界面字体方案：
## 1) 优先使用随项目打包的开源字体（思源黑体 CN Regular，SIL OFL 1.1 许可）；
## 2) 若未随包分发，则回退到 Windows 系统字体（SystemFont: 微软雅黑/黑体）；
## 3) 全部失败则使用引擎默认字体（会显示豆腐块，控制台告警）。

const BUNDLED_FONT_PATH := "res://assets/fonts/SourceHanSansCN-Regular.otf"

var main_font: Font = null
var _used_fallback := false

func _ready() -> void:
	main_font = _load_bundled_font()
	if main_font == null:
		main_font = _load_system_font()
	if main_font != null:
		# 设为全局回退字体：所有未显式指定字体的 UI 文本都可用中文渲染
		ThemeDB.fallback_font = main_font
	else:
		_used_fallback = true
		push_warning("[Fonts] 未找到可用中文字体，中文文本可能无法显示。")

func _load_bundled_font() -> Font:
	if ResourceLoader.exists(BUNDLED_FONT_PATH):
		var f := load(BUNDLED_FONT_PATH)
		if f is Font:
			return f
	return null

func _load_system_font() -> Font:
	# SystemFont 在运行时按名称解析系统字体（Windows: 微软雅黑/黑体）
	if ClassDB.class_exists("SystemFont"):
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Microsoft YaHei", "微软雅黑", "SimHei", "黑体", "Noto Sans CJK SC"])
		return sf
	return null

func get_font() -> Font:
	return main_font

func is_fallback_only() -> bool:
	return _used_fallback
