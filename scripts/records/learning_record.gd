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
var _has_previous := false
var _resumed := false

var _recording := false

func _ready() -> void:
	_load_previous()
	var main := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if main not in ["res://scenes/experience/research_room.tscn", "res://scenes/xr/research_room_xr.tscn"]:
		activate_session()

func activate_session() -> void:
	if _recording:
		return
	if _has_previous or not _events.is_empty():
		resume_session()
	else:
		start_session()

func suspend_session() -> void:
	_recording = false

func _load_previous() -> void:
	var path := RECORD_DIR + "latest.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (v is Dictionary):
		return
	var d := v as Dictionary
	var ev: Variant = d.get("events", [])
	if not (ev is Array) or (ev as Array).is_empty():
		return
	session_id = str(d.get("session_id", ""))
	if session_id == "":
		session_id = Time.get_datetime_string_from_system(true, true).replace(":", "-").replace(" ", "_")
	_events = (ev as Array).duplicate(true)
	var meaningful := false
	for e in _events:
		var t := str(e.get("type", ""))
		if t in ["course_stage_answered", "course_stage_revealed", "gouba_judgment",
				"task_progress", "teaching_result_exported"]:
			meaningful = true
			break
	if not meaningful:
		_events.clear()
		return
	var sm: Variant = d.get("summary", {})
	if sm is Dictionary:
		var tk: Variant = (sm as Dictionary).get("tasks", {})
		if tk is Dictionary:
			_task_state = (tk as Dictionary).duplicate(true)
	_has_previous = true

func has_previous_session() -> bool:
	return _has_previous

func is_resumed() -> bool:
	return _resumed

func previous_course_done() -> int:
	var done := {}
	for e in _events:
		var t := str(e.get("type", ""))
		if t == "course_stage_answered":
			done[str(e.get("payload", {}).get("stage", ""))] = true
		elif t == "gouba_judgment":
			done["N4_gouba"] = true
	return done.size()

func resume_session() -> void:
	_recording = true
	_resumed = true
	log_event("session_resumed", {"events": _events.size()})

func start_session() -> void:
	_recording = true
	session_id = Time.get_datetime_string_from_system(true, true).replace(":", "-").replace(" ", "_") \
		+ "_" + str(Time.get_ticks_msec() % 10000)
	_events.clear()
	_task_state.clear()
	_resumed = false
	_has_previous = false
	log_event("session_start", {"mode": "created"})

## 明确重新开始：先把当前记录留在自己的文件里，再开新会话。
func reset_session() -> void:
	if _recording and session_id != "" and not _events.is_empty():
		save()
	_has_previous = false
	start_session()
	log_event("session_start", {"mode": "restarted"})

func log_event(type: String, payload: Dictionary = {}) -> void:
	if not _recording:
		return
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

func stage_step_done(stage: String, step: String) -> bool:
	for e in _events:
		if str(e.get("type", "")) == "stage_step":
			var p: Dictionary = e.get("payload", {})
			if str(p.get("stage", "")) == stage and str(p.get("step", "")) == step:
				return true
	return false

func log_stage_step(stage: String, step: String) -> void:
	if stage == "" or step == "" or stage_step_done(stage, step):
		return
	log_event("stage_step", {"stage": stage, "step": step})

func stage_answer(stage: String) -> Dictionary:
	for i in range(_events.size() - 1, -1, -1):
		var e: Dictionary = _events[i]
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		if t == "stage_workspace_answer" and str(p.get("stage", "")) == stage:
			return p
		if stage == "N4_gouba" and t == "gouba_judgment":
			return {"stage": stage, "text": str(p.get("text", "")), "refs": [],
				"place": "dagu_xinchang", "source": "meeting"}
	return {}

func stage_revealed(stage: String) -> bool:
	for e in _events:
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		if t == "course_stage_revealed" and str(p.get("stage", "")) == stage:
			return true
		if stage == "N4_gouba" and t == "gouba_reveal":
			return true
	return false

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

## 取某类型最近一条事件（开放题回答、任务B提交等状态回显用）
func find_last(type: String) -> Dictionary:
	for i in range(_events.size() - 1, -1, -1):
		if str(_events[i].get("type", "")) == type:
			return _events[i]
	return {}

## ---------- 教学成果检查（阶段4 学习评价） ----------
## 四项可检查学习成果（对应 teaching_flow.evaluation_checks）：
##  1. plan_vs_execution        分清计划与实际行动（任务A 判别+纠正全对）
##  2. cite_correct_source      能引用正确史料（证据分类完成 且 任务B末次提交引用正确）
##  3. terrain_place_match      完成地形与资料对应（任务B 提交成功）
##  4. evidence_based_explanation 提交有依据的解释（任务C 书面作答；引用标记仅作教师参考）
func build_teaching_checks() -> Dictionary:
	var rv := get_task_progress("review")
	var ev := get_task_progress("evidence")
	var lo := get_task_progress("locate")
	var es := get_task_progress("essay")
	var last_locate: Dictionary = find_last("locate_submit")
	var last_essay: Dictionary = find_last("essay_submitted")
	var checks := {
		"plan_vs_execution": bool(rv.get("completed", false)) and int(rv.get("correct", 0)) == int(rv.get("total", 0)) and int(rv.get("total", 0)) > 0,
		"cite_correct_source": bool(ev.get("completed", false)) and bool(last_locate.get("payload", {}).get("correct", false)),
		"terrain_place_match": bool(lo.get("completed", false)),
		"evidence_based_explanation": bool(es.get("completed", false)),
	}
	var details := {
		"review": rv, "evidence": ev, "locate": lo, "essay": es,
		"essay_chars": int(last_essay.get("payload", {}).get("chars", 0)),
		"essay_cites_sources": bool(last_essay.get("payload", {}).get("cites", false)),
		"locate_submissions": _count_type("locate_submit"),
	}
	return {"checks": checks, "details": details}

func _count_type(type: String) -> int:
	var n := 0
	for e in _events:
		if str(e.get("type", "")) == type:
			n += 1
	return n

## 导出“可供教师查看的学习结果”包（含四项成果、作答原文、错误类型、研讨题、评分依据）。
## 诚实边界：开放题不自动判定思想认同；不虚构课堂规模与提升比例。
func export_learning_result() -> String:
	var tf: Dictionary = HistoryData.teaching_flow
	var meta: Dictionary = tf.get("meta", {})
	var tc: Dictionary = build_teaching_checks()
	var answer_types := ["review_answer", "review_correction", "review_completed",
		"evidence_answer", "locate_submit", "essay_submitted", "teaching_intro_viewed"]
	var answers: Array = []
	for e in _events:
		if str(e.get("type", "")) in answer_types:
			answers.append({"wallclock": e.get("wallclock", ""),
				"type": e.get("type", ""), "payload": e.get("payload", {})})
	var doc := {
		"generated": Time.get_datetime_string_from_system(false, true),
		"module": "《%s》%s" % [str(meta.get("work_title", "")), str(meta.get("module_title", ""))],
		"course_meta": {
			"target_course": str(meta.get("target_course", "")),
			"target_theme": str(meta.get("target_theme", "")),
			"chapter_note": str(meta.get("chapter_note", "")),
		},
		"session_id": session_id,
		"teaching_checks": tc,
		"evaluation_labels": tf.get("evaluation_checks", {}).get("checks", []),
		"tasks": _task_state.duplicate(true),
		"answers": answers,
		"discussion_questions": tf.get("stage3_discussion", {}).get("questions", []),
		"rubric": tf.get("rubric", {}).get("items", []),
"perspective_walkthrough": build_perspective_walkthrough(),
			"gouba_walkthrough": build_gouba_walkthrough(),
			"course_walkthrough": build_course_walkthrough(),
		"integrity_note": "开放题仅记录回答原文与引用标记，系统不采用大模型自动判定思想认同程度；" +
			"不虚构课堂使用规模与学习提升比例；未经正式课程部署证据不得作相关宣称。",
		"summary": get_summary(),
	}
	DirAccess.make_dir_recursive_absolute(RECORD_DIR)
	var path := "%steaching_result_%s.json" % [RECORD_DIR, session_id]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("[LearningRecord] 教学结果导出失败: %s" % path)
		return ""
	f.store_string(JSON.stringify(doc, "  "))
	f.close()
	var fl := FileAccess.open(RECORD_DIR + "teaching_result_latest.json", FileAccess.WRITE)
	if fl != null:
		fl.store_string(JSON.stringify(doc, "  "))
		fl.close()
	log_event("teaching_result_exported", {"path": path})
	return path

## ---------- V07 多视角推演走查（独立字段，不修改 V05 成果定义） ----------
## 聚合 perspective_* 事件：浏览过的事件、切换过的视角、查看过的史料、复盘作答。
func build_perspective_walkthrough() -> Dictionary:
	var ev_viewed := {}
	var views := {}
	var refs := {}
	var reflections: Array = []
	for e in _events:
		var p: Dictionary = e.get("payload", {})
		match str(e.get("type", "")):
			"perspective_event_viewed":
				ev_viewed[str(p.get("event", ""))] = true
			"perspective_view_switched":
				views[str(p.get("view", ""))] = true
			"perspective_source_viewed":
				for r in p.get("refs", []):
					refs[str(r)] = true
			"perspective_reflection":
				reflections.append({
					"question": str(p.get("question", "")),
					"text": str(p.get("text", "")),
					"chars": int(p.get("chars", 0)),
					"refs_cited": p.get("refs_cited", []),
				})
	return {
		"events_viewed": ev_viewed.keys(),
		"views_switched": views.keys(),
		"sources_viewed": refs.keys(),
		"reflections": reflections,
		"reflection_count": reflections.size(),
		"field_note": "V07 多视角推演独立字段；V05 四项成果定义保持不变",
	}

## V09 苟坝会议走查（追加式独立字段，不改 V05/V07 定义）：阶段浏览/观点查看/史料查看/判断提交/复盘。
func build_gouba_walkthrough() -> Dictionary:
	var stages := {}
	var viewpoints := {}
	var sources := {}
	var judgment := {}
	var review := {}
	var beats := {}
	var claims := {}
	var snapshots := {}
	var judgment_sequence: Array = []
	for e in _events:
		var p: Dictionary = e.get("payload", {})
		match str(e.get("type", "")):
			"gouba_stage_viewed":
				stages[str(p.get("stage", ""))] = true
			"gouba_viewpoint_viewed":
				viewpoints[str(p.get("viewpoint", ""))] = true
			"gouba_source_viewed":
				sources[str(p.get("source", ""))] = true
			"gouba_snapshot_viewed":
				snapshots[str(p.get("snapshot", ""))] = true
			"gouba_judgment":
				judgment = {"text": str(p.get("text", "")), "chars": int(p.get("chars", 0)),
					"refs_cited": p.get("refs_cited", [])}
				judgment_sequence.append({
					"beat": str(p.get("beat", "")), "stance": str(p.get("stance", "")),
					"text": str(p.get("text", "")), "missing": str(p.get("missing", "")),
					"refs_cited": p.get("refs_cited", []),
				})
			"gouba_review":
				review = {"text": str(p.get("text", "")), "chars": int(p.get("chars", 0)),
					"refs_cited": p.get("refs_cited", [])}
			"gouba_beat_viewed":
				beats[str(p.get("beat", ""))] = true
			"gouba_claim_viewed":
				claims[str(p.get("viewpoint", ""))] = true
	return {
		"stages_viewed": stages.keys(),
		"viewpoints_viewed": viewpoints.keys(),
		"sources_viewed": sources.keys(),
		"snapshots_viewed": snapshots.keys(),
		"judgment": judgment,
		"judgment_sequence": judgment_sequence,
		"review": review,
		"beats_viewed": beats.keys(),
		"claims_viewed": claims.keys(),
		"field_note": "V09/V10.1/V12 苟坝会议独立字段（追加式）；V05 四项成果定义与 V07 perspective_walkthrough 均保持不变",
	}

## ---------- 正式版课程主线走查（7 阶段） ----------
## 逐阶段记录回答原文、引用编号与是否揭示；不自动判定观点对错。
func build_course_walkthrough() -> Dictionary:
	var answers := {}
	var revealed := {}
	var visited := {}
	for e in _events:
		var t := str(e.get("type", ""))
		var p: Dictionary = e.get("payload", {})
		if t == "gouba_judgment":
			answers["N4_gouba"] = {
				"text": str(p.get("text", "")), "chars": str(p.get("text", "")).length(),
				"refs_cited": [], "source": "meeting"}
			visited["N4_gouba"] = true
		elif t == "gouba_reveal":
			revealed["N4_gouba"] = true
		elif t == "course_stage_answered":
			answers[str(p.get("stage", ""))] = {
				"text": str(p.get("text", "")), "chars": int(p.get("chars", 0)),
				"refs_cited": p.get("refs_cited", []), "source": "course_panel"}
		elif t == "course_stage_revealed":
			revealed[str(p.get("stage", ""))] = true
		elif t == "course_stage_visited":
			visited[str(p.get("stage", ""))] = true
	var stages: Array = []
	for sid in answers:
		stages.append({
			"stage": sid,
			"answer": answers[sid].get("text", ""),
			"chars": answers[sid].get("chars", 0),
			"refs_cited": answers[sid].get("refs_cited", []),
			"source": answers[sid].get("source", ""),
			"revealed": revealed.has(sid),
		})
	return {
		"answered_count": answers.size(),
		"revealed_count": revealed.size(),
		"visited_count": visited.size(),
		"total_stages": 7,
		"stages": stages,
		"field_note": "课程主线为 7 阶段；回答只记录原文与引用编号，系统不判定观点对错，供教师复核。",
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
