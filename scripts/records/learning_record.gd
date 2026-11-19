extends Node
## LearningRecord —— 学习记录 autoload
##
## 记录学习者的操作与作答结果，写入 user://learning_records/，
## 可导出 JSON，供教师端核查。不记录任何个人信息。

signal event_logged(entry: Dictionary)

const RECORD_DIR := "user://learning_records/"

var session_id: String = ""
var _events: Array = []
var _task_state: Dictionary = {}   # task_id -> {"completed": bool, "correct": int, "total": int}

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(RECORD_DIR)
	start_session()

func start_session() -> void:
	session_id = Time.get_datetime_string_from_system(true, true).replace(":", "-").replace(" ", "_") \
		+ "_" + str(Time.get_ticks_msec() % 10000)
	_events.clear()
	_task_state.clear()
	log_event("session_start", {"mode": "created"})

func log_event(type: String, payload: Dictionary = {}) -> void:
	var entry := {
		"t": Time.get_ticks_msec() / 1000.0,
		"wallclock": Time.get_datetime_string_from_system(false, true),
		"type": type,
		"payload": payload,
	}
	_events.append(entry)
	event_logged.emit(entry)
	# 每次记录即落盘，保证崩溃也不丢记录
	save()

## 任务进度登记：total/correct 用于证据分类与复盘
func set_task_progress(task_id: String, total: int, correct: int, completed: bool) -> void:
	_task_state[task_id] = {"total": total, "correct": correct, "completed": completed}
	log_event("task_progress", {"task": task_id, "total": total, "correct": correct, "completed": completed})

func get_task_progress(task_id: String) -> Dictionary:
	return _task_state.get(task_id, {})

func is_task_completed(task_id: String) -> bool:
	return _task_state.get(task_id, {}).get("completed", false)

func get_events() -> Array:
	return _events.duplicate()

func get_event_count() -> int:
	return _events.size()

func get_summary() -> Dictionary:
	var by_type := {}
	for e in _events:
		var k := str(e.get("type", "unknown"))
		by_type[k] = by_type.get(k, 0) + 1
	var tasks := {}
	for tid in _task_state:
		tasks[tid] = _task_state[tid]
	return {
		"session_id": session_id,
		"event_count": _events.size(),
		"events_by_type": by_type,
		"tasks": tasks,
	}

## 落盘为 JSON 文件；同时维护 latest.json 便于教师端直接读取
func save() -> bool:
	DirAccess.make_dir_recursive_absolute(RECORD_DIR)
	var path := "%srecord_%s.json" % [RECORD_DIR, session_id]
	var doc := {
		"session_id": session_id,
		"summary": get_summary(),
		"events": _events,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("[LearningRecord] 写入失败: %s" % path)
		return false
	f.store_string(JSON.stringify(doc, "  "))
	f.close()
	var fl := FileAccess.open(RECORD_DIR + "latest.json", FileAccess.WRITE)
	if fl != null:
		fl.store_string(JSON.stringify(doc, "  "))
		fl.close()
	return true

func get_record_dir() -> String:
	return RECORD_DIR
