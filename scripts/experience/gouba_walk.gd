extends Node
## gouba_walk.gd —— 统一入口的「VR 堂屋」直达场景。
##
## 以 visit_only 方式实例化 gouba_vr.tscn（苟坝会议 1:1 堂屋 3D 漫游）：
## 只保留堂屋本体、自由漫游控制与人物/沙盘查看，不带会议面板与学习记录。
## Esc 或底部「返回（Esc）」回到 hub.tscn；右上角「主菜单 · F10」同样可回入口。

const MEETING_SCENE := "res://scenes/experience/gouba_vr.tscn"
const HUB_SCENE := "res://scenes/experience/hub.tscn"

var walk: Node3D


func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var ps: PackedScene = load(MEETING_SCENE)
	if ps == null:
		push_error("[VRWALK] 找不到 gouba_vr.tscn，返回入口")
		get_tree().change_scene_to_file(HUB_SCENE)
		return
	walk = ps.instantiate()
	walk.name = "GoubaWalk"
	walk.set("visit_only", true)
	add_child(walk)
	walk.connect("exit_requested", _on_exit)
	print("[VRWALK] enter visit_only=%s" % str(bool(walk.get("visit_only"))))


func _on_exit() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	# 主动回入口：让入口页这一次不要被缓存的教师状态自动拉回场景。
	if AppNav != null:
		AppNav.hub_back_suppress = true
	# 延迟到帧尾再切场景：Esc 的处理函数在信号返回后还要收尾，不能当场把本场景拆掉。
	get_tree().change_scene_to_file.call_deferred(HUB_SCENE)