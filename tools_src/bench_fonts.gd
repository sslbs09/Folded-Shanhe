extends SceneTree
## Offline micro-benchmark for font resource loading.
## Run: godot --headless --path . --script res://tools_src/bench_fonts.gd

func _init() -> void:
	var paths := [
		"res://assets/fonts/NotoSerifSC-VF.ttf",
		"res://assets/fonts/SourceHanSansCN-Regular.otf",
	]
	for p in paths:
		var t0 := Time.get_ticks_usec()
		var res: Resource = load(p)
		var dt := Time.get_ticks_usec() - t0
		print("%-52s %8.3f ms  type=%s" % [p, dt / 1000.0, res.get_class() if res != null else "null"])
	quit(0)
