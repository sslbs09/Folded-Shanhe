extends Node
## Edition —— 双版本判定与界面文案
##
## 同一套工程内支持两个发行版本：
##   - lecture  ：正常讲座版（战役进程 / 空间推演 / 历史现场）
##   - maoxuan  ：毛选讲课版（原文讲读 / 思想方法 / 朱批书斋）
##
## 判定顺序：命令行 --edition=... > 环境变量 SHANHE_EDITION > 导出特性
## （custom feature: maoxuan / lecture）> 默认 lecture。
## 这样同一份开发工程不重导也能用 `-- --edition=maoxuan` 预览另一版。

const LECTURE := "lecture"
const MAOXUAN := "maoxuan"

var _id := LECTURE


func _ready() -> void:
	_id = _detect()
	# UITheme 的静态调色板在首次引用前按版本写入，保证旧脚本的 UITheme.XXX 写法无需改动。
	UITheme.apply_edition(_id)
	print("[EDITION] id=%s maoxuan=%s" % [_id, str(is_maoxuan())])


func _detect() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--edition="):
			var v := a.substr(10).strip_edges().to_lower()
			if v == MAOXUAN or v == LECTURE:
				return v
	var env := OS.get_environment("SHANHE_EDITION").strip_edges().to_lower()
	if env == MAOXUAN or env == LECTURE:
		return env
	if OS.has_feature("maoxuan"):
		return MAOXUAN
	if OS.has_feature("lecture"):
		return LECTURE
	return LECTURE


func id() -> String:
	return _id


func is_maoxuan() -> bool:
	return _id == MAOXUAN


func is_lecture() -> bool:
	return _id != MAOXUAN


## 版本标识（界面角标 / 入口页 / 教师端页头）
func edition_label() -> String:
	return "毛选讲课版" if is_maoxuan() else "正常讲座版"


## 研究室左上角标题栏后缀
func room_brand_suffix() -> String:
	return "毛选讲读" if is_maoxuan() else "历史研究室"


## 后续两版独立文案的目录名（数据分离先在路径约定上留口子）
func data_subdir() -> String:
	return "maoxuan" if is_maoxuan() else "lecture"