extends Node
## gouba_meeting_entry.gd —— 统一入口的「苟坝会议」直达场景（之前设计的会议推演 UI）。
##
## 直接实例化 scenes/prototype/gouba_dialogue.tscn：左栏六人肖像与集体条目、中央逐拍发言记录、
## 立场判断与理由、右栏四张态势快照、底部节拍条。上一轮入口的「VR 漫游·苟坝堂屋」只包了
## visit_only 的 3D 堂屋（没有会议面板、没有发言记录），这里恢复成会议记录页 + 堂屋漫游两层：
##   · 会议记录页底部「进入堂屋漫游 (3D)」→ gouba_vr.tscn（visit_only=true，Esc 回会议记录页）
##   · 会议记录页「返回 (Esc)」/ Esc → 回 hub.tscn
## 右上角「主菜单 · F10」同样回入口。

const DIALOGUE_SCENE := "res://scenes/prototype/gouba_dialogue.tscn"
const WALK_SCENE := "res://scenes/experience/gouba_vr.tscn"
const HUB_SCENE := "res://scenes/experience/hub.tscn"

var dialogue: Control
var walk: Node3D
var _layer: CanvasLayer


func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	LearningRecord.activate_session()
	var ed := get_node_or_null("/root/Edition")
	get_window().title = str(ed.call("window_title", "苟坝会议")) if (ed != null and ed.has_method("window_title")) else "折叠的山河 · 苟坝会议"
	var ps: PackedScene = load(DIALOGUE_SCENE)
	if ps == null:
		push_error("[GOUBA] 找不到 gouba_dialogue.tscn，返回入口")
		get_tree().change_scene_to_file.call_deferred(HUB_SCENE)
		return
	_layer = CanvasLayer.new()
	_layer.name = "GoubaDialogueLayer"
	_layer.layer = 10
	add_child(_layer)
	dialogue = ps.instantiate()
	dialogue.name = "GoubaDialogue"
	_layer.add_child(dialogue)
	dialogue.connect("exit_requested", _on_exit)
	dialogue.connect("walk_requested", _on_walk)
	var beat_count := 0
	if dialogue.get("beats") is Array:
		beat_count = (dialogue.get("beats") as Array).size()
	print("[GOUBA] entry dialogue=%s beats=%d" % [str(dialogue != null), beat_count])


func _on_walk() -> void:
	if walk != null:
		return
	var ps: PackedScene = load(WALK_SCENE)
	if ps == null:
		return
	walk = ps.instantiate()
	walk.name = "GoubaWalk"
	walk.set("visit_only", true)
	if _layer != null:
		_layer.visible = false
	add_child(walk)
	walk.connect("exit_requested", _on_walk_exit)
	print("[GOUBA] walk enter visit_only=true")


func _on_walk_exit() -> void:
	if walk != null:
		walk.queue_free()
		walk = null
	if _layer != null:
		_layer.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	print("[GOUBA] walk exit back=meeting")


func _on_exit() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	# 主动回入口：让入口页这一次不要被缓存的教师状态自动拉回场景。
	if AppNav != null:
		AppNav.hub_back_suppress = true
	# 延迟到帧尾再切场景：Esc 的处理函数在信号返回后还要收尾，不能当场把本场景拆掉。
	get_tree().change_scene_to_file.call_deferred(HUB_SCENE)