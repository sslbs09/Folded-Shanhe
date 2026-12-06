extends SceneTree
## history_guard.gd —— 史实台账回归校验（离线，不改运行时逻辑）。
##
## 运行：
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##     --script res://tools_src/history_guard.gd
##
## 校验：
##   G1 canonical_facts.json 结构完整、事实 ID 唯一
##   G2 每条事实至少有一条 check，且 check 引用的文件存在
##   G3 check 的 contains 必须出现，not_contains 不得出现
##   G4 事实引用的 S 编号在 sources.json 中存在
##   G5 关键证据卡 E-GX20 存在
##   G6 运行时文件不得含全局禁用旧说
##
## 退出码：0 = PASS，1 = FAIL。导出脚本在打包前调用本脚本。

const FACTS_PATH := "res://data/history/canonical_facts.json"
const SOURCES_PATH := "res://data/history/sources.json"
const MEETING_PATH := "res://data/prototype/gouba_meeting.json"
const OUT_DIR := "res://docs/evidence/HISTORYGUARD"
const OUT_JSON := OUT_DIR + "/history_guard_report.json"

var failures: Array = []
var check_results: Array = []

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var data := _json(FACTS_PATH)
	if data.is_empty():
		_fail("无法读取或解析 %s" % FACTS_PATH)
		_finish()
		return
	_validate(data)
	_run_checks(data)
	_scan_forbidden(data)
	_finish()

func _validate(data: Dictionary) -> void:
	var facts: Array = data.get("facts", [])
	if facts.is_empty():
		_fail("canonical_facts.json 没有 facts")
		return
	var fact_ids := {}
	for f in facts:
		var fid := str(f.get("id", ""))
		if fid == "":
			_fail("存在缺少 id 的事实")
			continue
		if fact_ids.has(fid):
			_fail("事实 ID 重复: %s" % fid)
		fact_ids[fid] = true
		if str(f.get("statement", "")) == "":
			_fail("%s 缺少 statement" % fid)
		var source_ids: Array = f.get("source_ids", [])
		if source_ids.is_empty():
			_fail("%s 缺少 source_ids" % fid)

	var checks: Array = data.get("checks", [])
	if checks.is_empty():
		_fail("canonical_facts.json 没有 checks")
		return
	var check_ids := {}
	var covered := {}
	for c in checks:
		var cid := str(c.get("id", ""))
		if cid == "":
			_fail("存在缺少 id 的 check")
			continue
		if check_ids.has(cid):
			_fail("check ID 重复: %s" % cid)
		check_ids[cid] = true
		var path := str(c.get("file", ""))
		if path == "":
			_fail("%s 缺少 file" % cid)
		elif not FileAccess.file_exists("res://" + path):
			_fail("%s 文件不存在: %s" % [cid, path])
		var contains: Array = c.get("contains", [])
		if contains.is_empty():
			_fail("%s 的 contains 为空" % cid)
		for fid2 in fact_ids:
			if cid.begins_with(str(fid2) + "."):
				covered[fid2] = true
	for fid3 in fact_ids:
		if not covered.has(fid3):
			_fail("%s 没有任何 check" % str(fid3))

	var sources := _json(SOURCES_PATH)
	var registered := {}
	for s in sources.get("sources", []):
		registered[str(s.get("id", ""))] = true
	for f4 in facts:
		for sid in f4.get("source_ids", []):
			if not registered.has(str(sid)):
				_fail("%s 引用了未登记的来源 %s" % [str(f4.get("id", "?")), str(sid)])

	var meeting := _json(MEETING_PATH)
	var evidence := {}
	for e in meeting.get("evidence_items", []):
		evidence[str(e.get("id", ""))] = true
	if not evidence.has("E-GX20"):
		_fail("gouba_meeting.json 缺少证据卡 E-GX20")

	var scan_files: Array = data.get("scan_files", [])
	if scan_files.is_empty():
		_fail("canonical_facts.json 没有 scan_files")

func _run_checks(data: Dictionary) -> void:
	for c in data.get("checks", []):
		var cid := str(c.get("id", ""))
		var path := str(c.get("file", ""))
		var text := _read("res://" + path)
		var ok := true
		if text == "":
			_fail("%s 文件为空或不可读: %s" % [cid, path])
			ok = false
		else:
			for needle in c.get("contains", []):
				if text.find(str(needle)) < 0:
					_fail("%s 缺少表述: %s" % [cid, str(needle)])
					ok = false
			for needle2 in c.get("not_contains", []):
				if text.find(str(needle2)) >= 0:
					_fail("%s 仍含旧表述: %s" % [cid, str(needle2)])
					ok = false
		check_results.append({"id": cid, "file": path, "ok": ok})

func _scan_forbidden(data: Dictionary) -> void:
	for path in data.get("scan_files", []):
		var text := _read("res://" + str(path))
		if text == "":
			_fail("扫描文件不可读: %s" % str(path))
			continue
		for item in data.get("global_forbidden", []):
			var phrase := str(item.get("phrase", ""))
			if phrase != "" and text.find(phrase) >= 0:
				_fail("%s 含禁用旧说“%s”（%s）" % [str(path), phrase, str(item.get("reason", ""))])

func _finish() -> void:
	var result := "PASS" if failures.is_empty() else "FAIL"
	var report := {
		"generated": Time.get_datetime_string_from_system(false, true),
		"result": result,
		"checks": check_results.size(),
		"failure_count": failures.size(),
		"failures": failures,
		"details": check_results,
	}
	var f := FileAccess.open(OUT_JSON, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "  "))
		f.close()
	print("[HISTORYGUARD] checks=%d failures=%d" % [check_results.size(), failures.size()])
	for msg in failures:
		printerr("[HISTORYGUARD] " + str(msg))
	print("HISTORYGUARD_%s" % result)
	quit(0 if failures.is_empty() else 1)

func _fail(msg: String) -> void:
	failures.append(msg)

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text

func _json(path: String) -> Dictionary:
	var text := _read(path)
	if text == "":
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed
