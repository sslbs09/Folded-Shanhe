extends SceneTree
## Offline micro-benchmark for HistoryData JSON I/O.
## Run: godot --headless --path . --script res://tools_src/bench_history.gd

const FILES := [
	"sources.json", "fact_cards.json", "places.json", "events.json",
	"evidence_items.json", "review_task.json", "documents.json",
	"teaching_flow.json", "canonical_facts.json",
]

func _init() -> void:
	var base := "res://data/history/"
	var total_us := 0
	for name in FILES:
		var t0 := Time.get_ticks_usec()
		var f := FileAccess.open(base + name, FileAccess.READ)
		if f == null:
			print("MISS ", name)
			continue
		var text := f.get_as_text()
		f.close()
		var parsed: Variant = JSON.parse_string(text)
		var dt := Time.get_ticks_usec() - t0
		total_us += dt
		print("%-24s %8.3f ms  bytes=%d type=%s" % [
			name, dt / 1000.0, text.length(),
			"dict" if parsed is Dictionary else str(typeof(parsed))])
	print("TOTAL_JSON_MS=%.3f" % (total_us / 1000.0))
	quit(0)
