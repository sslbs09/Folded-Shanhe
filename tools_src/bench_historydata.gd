extends SceneTree
## Offline micro-benchmark for HistoryData load + audit.
## Run: godot --headless --path . --script res://tools_src/bench_historydata.gd

func _init() -> void:
	var script: Script = load("res://scripts/history/history_data.gd")
	var hd: Node = script.new()
	for i in 3:
		var t0 := Time.get_ticks_usec()
		hd.call("_load_all")
		var dt := Time.get_ticks_usec() - t0
		print("load_all[%d]=%.3f ms problems=%d" % [i, dt / 1000.0, hd.get("_audit_problems").size()])
	hd.free()
	quit(0)
