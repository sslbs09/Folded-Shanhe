extends Node
## Edition —— 双版本判定、独立内容路径与界面文案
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
const FALLBACK_NODES_PATH := "res://data/experience/timeline_nodes.json"

var _id := LECTURE
var _lectures_loaded := false
var _lectures: Array = []
var _lecture_by_node: Dictionary = {}


func _ready() -> void:
	_id = _detect()
	# UITheme 的静态调色板在首次引用前按版本写入，保证旧脚本的 UITheme.XXX 写法无需改动。
	UITheme.apply_edition(_id)
	_load_lectures()
	print("[EDITION] id=%s maoxuan=%s data_dir=%s nodes=%s lectures=%d" % [
		_id, str(is_maoxuan()), data_subdir(), nodes_path(), _lectures.size()])


func _detect() -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		var a := str(args[i])
		if a.begins_with("--edition="):
			var v := a.substr(10).strip_edges().to_lower()
			if v == MAOXUAN or v == LECTURE:
				return v
		elif a == "--edition" and i + 1 < args.size():
			var v2 := str(args[i + 1]).strip_edges().to_lower()
			if v2 == MAOXUAN or v2 == LECTURE:
				return v2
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
	return "毛选讲读室" if is_maoxuan() else "历史研究室"


## 窗口标题：含版本标识，双版本启动可一眼区分
func window_title(section: String = "") -> String:
	if section == "":
		return "折叠的山河 · %s" % edition_label()
	return "折叠的山河 · %s（%s）" % [section, edition_label()]


## 两版独立文案目录名（实际用于加载 data/editions/<subdir>/...）
func data_subdir() -> String:
	return "maoxuan" if is_maoxuan() else "lecture"


func data_path(filename: String) -> String:
	return "res://data/editions/%s/%s" % [data_subdir(), filename]


## 当前版本的历史阶段节点文件路径：优先读版本目录，缺失时回退公共基线（绝不跨读另一版本目录）
func nodes_path() -> String:
	var ed_path := data_path("timeline_nodes.json")
	if FileAccess.file_exists(ed_path):
		return ed_path
	return FALLBACK_NODES_PATH


## 毛选讲课版七讲原文讲读数据路径（讲座版返回空串，确保不串版）
func lectures_path() -> String:
	if not is_maoxuan():
		return ""
	var p := data_path("lectures.json")
	return p if FileAccess.file_exists(p) else ""


func _load_lectures() -> void:
	if _lectures_loaded:
		return
	_lectures_loaded = true
	_lectures.clear()
	_lecture_by_node.clear()
	if not is_maoxuan():
		return
	var p := lectures_path()
	if p == "":
		return
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if v is Dictionary:
		var arr: Variant = (v as Dictionary).get("lectures", [])
		if arr is Array:
			_lectures = (arr as Array).duplicate(true)
			for item in _lectures:
				if item is Dictionary:
					var d := item as Dictionary
					var nid := str(d.get("node_id", ""))
					if nid != "":
						_lecture_by_node[nid] = d


func load_lectures() -> Array:
	_load_lectures()
	return _lectures


func lecture_for_node(node_id: String) -> Dictionary:
	_load_lectures()
	if not is_maoxuan():
		return {}
	return _lecture_by_node.get(node_id, {}) as Dictionary
