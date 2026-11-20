extends Node
## HistoryData —— 历史数据 autoload
##
## 唯一历史内容准入基线：《第一关_四渡赤水_历史内容基线 v0.1》。
## 本模块只负责加载与校验 data/history/ 下的 JSON 数据；
## 历史内容与引擎实现分离：替换/审查历史内容只需改 JSON，不改代码。

signal data_loaded(ok: bool)
signal audit_finished(problems: Array)

const DATA_DIR := "res://data/history/"

var sources: Dictionary = {}          # id -> source dict
var fact_cards: Array = []            # 事实卡数组（H-01..H-06）
var places: Array = []                # 地点数组（示意位置）
var events: Array = []                # 时间轴事件
var evidence_items: Array = []        # 证据分类任务条目
var evidence_categories: Array = []   # 四个分类定义
var review_task: Dictionary = {}      # 复盘任务定义（教学任务A）
var documents: Array = []             # 工作台档案卡
var important_distinctions: Array = []# 重要区分条款
var teaching_flow: Dictionary = {}    # 教学流程数据（导入/任务B/C/研讨/评价/评分依据/投屏）
var _audit_problems: Array = []

func _ready() -> void:
	print("[HISTORY] HistoryData autoload ready")
	_load_all()
	print("[HISTORY] 数据加载完成，审计问题数: ", _audit_problems.size())

func _load_all() -> void:
	_audit_problems.clear()
	sources = _read_json("sources.json")
	var cards := _read_json("fact_cards.json")
	var places_doc := _read_json("places.json")
	var events_doc := _read_json("events.json")
	var evidence_doc := _read_json("evidence_items.json")
	review_task = _read_json("review_task.json")
	var docs_doc := _read_json("documents.json")
	teaching_flow = _read_json("teaching_flow.json")

	fact_cards = cards.get("fact_cards", [])
	important_distinctions = cards.get("important_distinctions", [])
	places = places_doc.get("places", [])
	events = events_doc.get("events", [])
	evidence_items = evidence_doc.get("items", [])
	evidence_categories = evidence_doc.get("categories", [])
	documents = docs_doc.get("documents", [])

	# 事实卡分类字段可能引用 fact_cards.json 顶部的 categories 定义
	var ok := _audit()
	data_loaded.emit(ok)
	audit_finished.emit(_audit_problems)

func _read_json(file_name: String) -> Dictionary:
	var path := DATA_DIR + file_name
	if not FileAccess.file_exists(path):
		_audit_problems.append("缺少数据文件: %s" % path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_audit_problems.append("无法打开: %s (错误码 %d)" % [path, FileAccess.get_open_error()])
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null or not (parsed is Dictionary):
		_audit_problems.append("JSON 解析失败: %s" % path)
		return {}
	return parsed as Dictionary

## ---------- 查询接口 ----------

func get_source(id: String) -> Dictionary:
	if sources.is_empty():
		return {}
	var arr: Array = sources.get("sources", [])
	for s in arr:
		if s.get("id", "") == id:
			return s
	return {}

func get_fact_card(id: String) -> Dictionary:
	for c in fact_cards:
		if c.get("id", "") == id:
			return c
	return {}

func get_place(id: String) -> Dictionary:
	for p in places:
		if p.get("id", "") == id:
			return p
	return {}

func get_event(id: String) -> Dictionary:
	for e in events:
		if e.get("id", "") == id:
			return e
	return {}

func get_place_count() -> int:
	return places.size()

## 来源编号串 "S01、S03" -> 可读引用行
func sources_citation(source_ids: Array) -> String:
	if source_ids.is_empty():
		return "来源：本项目自制教学示意（无史料来源，仅作演示）"
	var parts: PackedStringArray = []
	for sid in source_ids:
		var s := get_source(str(sid))
		if s.is_empty():
			parts.append(str(sid) + "（未登记来源）")
		else:
			parts.append("%s %s" % [s.get("id", sid), s.get("name", "")])
	return "来源：" + "；".join(parts)

## ---------- 数据完整性审计（可审查性） ----------

## 校验：
##  1. 每张事实卡的 source_ids 必须在来源表登记；
##  2. 每个地点/事件的引用完整；
##  3. 证据条目 expected 必须是四个分类之一；
##  4. 复盘任务侧引用的事件存在。
func _audit() -> bool:
	var known_sources := {}
	if not sources.is_empty():
		for s in sources.get("sources", []):
			known_sources[s.get("id", "")] = true
	var cat_ids := {}
	for c in evidence_categories:
		cat_ids[c.get("id", "")] = true

	for card in fact_cards:
		for sid in card.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("事实卡 %s 引用未登记来源 %s" % [card.get("id", "?"), sid])
	for p in places:
		for sid in p.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("地点 %s 引用未登记来源 %s" % [p.get("id", "?"), sid])
	for e in events:
		for sid in e.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("事件 %s 引用未登记来源 %s" % [e.get("id", "?"), sid])
		for fid in e.get("fact_ids", []):
			if get_fact_card(str(fid)).is_empty():
				_audit_problems.append("事件 %s 引用不存在的事实卡 %s" % [e.get("id", "?"), fid])
	for it in evidence_items:
		if not cat_ids.has(str(it.get("expected", ""))):
			_audit_problems.append("证据条目 %s 的 expected 分类无效" % it.get("id", "?"))
	for d in documents:
		for sid in d.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("档案卡 %s 引用未登记来源 %s" % [d.get("id", "?"), sid])
		if not cat_ids.has(str(d.get("category_id", ""))):
			_audit_problems.append("档案卡 %s 的 category_id 无效" % d.get("id", "?"))
		for fid in d.get("fact_refs", []):
			if get_fact_card(str(fid)).is_empty():
				_audit_problems.append("档案卡 %s 引用不存在的事实卡 %s" % [d.get("id", "?"), fid])
	if not review_task.is_empty():
		var q: Dictionary = review_task.get("question", {})
		for st in q.get("statements", []):
			for sid in st.get("source_ids", []):
				if not known_sources.has(str(sid)):
					_audit_problems.append("复盘陈述 %s 引用未登记来源 %s" % [st.get("id", "?"), sid])
		# 任务A 错误陈述纠正：每题必须恰有一个正确纠正项，引用完整
		for it in review_task.get("corrections", {}).get("items", []):
			var n_correct := 0
			for op in it.get("options", []):
				if op.get("correct", false):
					n_correct += 1
			if n_correct != 1:
				_audit_problems.append("纠正题 %s 正确项数量=%d（应为1）" % [it.get("id", "?"), n_correct])
			for sid in it.get("source_ids", []):
				if not known_sources.has(str(sid)):
					_audit_problems.append("纠正题 %s 引用未登记来源 %s" % [it.get("id", "?"), sid])
			for fid in it.get("fact_ids", []):
				if get_fact_card(str(fid)).is_empty():
					_audit_problems.append("纠正题 %s 引用不存在的事实卡 %s" % [it.get("id", "?"), fid])

	# 教学流程数据：关键节点存在且引用链完整
	if not teaching_flow.is_empty():
		for key in ["meta", "stages", "stage1_intro", "task_b", "task_c", "stage3_discussion",
				"evaluation_checks", "rubric", "projection"]:
			if not teaching_flow.has(key):
				_audit_problems.append("教学流程缺少节点: %s" % key)
		var intro: Dictionary = teaching_flow.get("stage1_intro", {})
		for sid in intro.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("教学导入引用未登记来源 %s" % str(sid))
		for fid in intro.get("fact_ids", []):
			if get_fact_card(str(fid)).is_empty():
				_audit_problems.append("教学导入引用不存在的事实卡 %s" % str(fid))
		var disc: Dictionary = teaching_flow.get("stage3_discussion", {})
		for sid in disc.get("source_ids", []):
			if not known_sources.has(str(sid)):
				_audit_problems.append("研讨题引用未登记来源 %s" % str(sid))
		if teaching_flow.get("task_c", {}).get("questions", []).is_empty():
			_audit_problems.append("教学任务C缺少开放题")
		# 任务B 评分依据须与 places 登记来源一致（rubric 手工条目由教师审看；此处校验地点本身可枚举）
		if places.is_empty():
			_audit_problems.append("任务B无法执行：地点表为空")

	for p in _audit_problems:
		push_error("[HistoryData] 审计问题: " + str(p))
	return _audit_problems.is_empty()

func get_audit_problems() -> Array:
	return _audit_problems.duplicate()

## ---------- V07 多视角推演数据审计（通用，供审定候选数据预检） ----------
## 校验 data/prototype/perspectives_v07.json 形态的数据：
##  1. 事件必备字段与唯一 id；2. 视角存在；3. 每条信息三件套（grade/ref/certainty/review_status）；
##  4. 引用编号可定位（Sxx→基线来源表；U/T/D→数据自带索引）；5. 资料分级合法；
##  6. 时间泄漏：早于 E5 的事件不得引用 E5/南渡乌江内容；7. 资料缺失条目存在（不允许自动补全）。
func audit_perspectives_data(data: Dictionary) -> Array:
	var problems: Array = []
	if data.is_empty():
		return ["多视角数据为空"]
	var grades: Array = data.get("evidence_grades", {}).keys()
	var known_sids := {}
	if not sources.is_empty():
		for s in sources.get("sources", []):
			known_sids[str(s.get("id", ""))] = true
	var known_extra := {}
	for s in data.get("sources_index", []):
		known_extra[str(s.get("id", ""))] = true
	for k in data.get("teaching_assumption_refs", {}).keys():
		known_extra[str(k)] = true
	var valid_pids := {}
	for p in data.get("perspectives", []):
		valid_pids[str(p.get("id", ""))] = true
	var seen_info_ids := {}
	var has_missing := false
	for ev in data.get("events", []):
		var eid := str(ev.get("id", ""))
		for key in ["date_label", "title", "time_lock", "info"]:
			if not ev.has(key):
				problems.append("%s 缺少字段 %s" % [eid, key])
		var info_map: Dictionary = ev.get("info", {})
		var view_count := 0
		for pid in info_map:
			if not valid_pids.has(pid):
				problems.append("%s 存在未登记视角 %s" % [eid, pid])
			view_count += 1
			for it in info_map[pid]:
				var iid := str(it.get("id", ""))
				if iid == "":
					problems.append("%s/%s 存在无 id 条目" % [eid, pid])
				elif seen_info_ids.has(iid):
					problems.append("条目 id 重复: %s" % iid)
				seen_info_ids[iid] = true
				var grade := str(it.get("grade", ""))
				if grade == "" or not grades.has(grade):
					problems.append("%s 分级非法: %s" % [iid, grade])
				if str(it.get("certainty", "")) == "":
					problems.append("%s 缺少确定性说明" % iid)
				if str(it.get("review_status", "")) == "":
					problems.append("%s 缺少审定状态" % iid)
				for sid in str(it.get("ref", "")).split("/", false):
					var token := sid.strip_edges()
					if token == "":
						continue
					if token.begins_with("H-") or token.begins_with("ev_"):
						if get_fact_card(token).is_empty() and get_event(token).is_empty():
							problems.append("%s 引用不存在基线编号 %s" % [iid, token])
					elif known_sids.has(token) or known_extra.has(token):
						pass
					else:
						problems.append("%s 引用无法定位的来源 %s" % [iid, token])
				var blob := str(it.get("text", "")) + str(it.get("ref", "")) + str(it.get("certainty", ""))
				var is_late := eid != "E5"
				if is_late and (blob.find("南渡乌江") >= 0 or blob.find("E5") >= 0 or blob.find("3月31日") >= 0):
					problems.append("%s 泄漏后续事件（南渡乌江/E5）信息" % iid)
				if str(it.get("certainty", "")).find("资料缺失") >= 0:
					has_missing = true
		if view_count < data.get("perspectives", []).size():
			problems.append("%s 视角条目不全（%d/%d）" % [eid, view_count, data.get("perspectives", []).size()])
	if not has_missing:
		problems.append("未发现任何“资料缺失”显式条目——不允许用推断补满全部状态")
	return problems
