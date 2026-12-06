extends SceneTree
## Offline micro-benchmark for procedural room textures.
## Run: godot --headless --path . --script res://tools_src/bench_artstyle.gd

func _init() -> void:
	var calls := [
		["wood", func(): ArtStyle.make_wood(Color(0.24, 0.155, 0.085), 11)],
		["plaster", func(): ArtStyle.make_plaster(Color(0.155, 0.185, 0.165), 12)],
		["paper", func(): ArtStyle.make_paper(Color(0.85, 0.78, 0.62), 13)],
		["brass", func(): ArtStyle.make_brass(Color(0.40, 0.31, 0.15), 14)],
		["rug", func(): ArtStyle.make_rug(Color(0.20, 0.07, 0.055), Color(0.10, 0.06, 0.045), 15)],
	]
	var total := 0
	for item in calls:
		var t0 := Time.get_ticks_usec()
		var tex: Texture2D = item[1].call()
		var dt := Time.get_ticks_usec() - t0
		total += dt
		print("%-8s %8.3f ms  %s" % [item[0], dt / 1000.0, tex.get_size() if tex != null else "null"])
	print("TOTAL_ARTSTYLE_MS=%.3f" % (total / 1000.0))
	quit(0)
