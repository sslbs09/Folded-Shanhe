extends SceneTree
## dem_audit_v091.gd —— V09.1 任务一：terrarium 负值/异常像素全量定位与邻域分析。
## 输出：data/terrain_real/cache9/v091_dem_anomaly_report.json
## 运行：Godot_console.exe --headless --path . --script res://tools_src/dem_audit_v091.gd

const ROOT := "res://data/terrain_real/"

func _init() -> void:
	var sets := [
		["zunyi_gouba", 12, 3257, 3266, 1717, 1724],
		["global_z10", 10, 809, 817, 425, 432],
	]
	var report := {"generated": "2026-11-21", "sets": []}
	for s in sets:
		var name: String = s[0]
		var z: int = s[1]
		var img := _stitch(name, s[2], s[3], s[4], s[5])
		var w := img.get_width()
		var h := img.get_height()
		var data := PackedByteArray(img.get_data())
		var stride := w * 3
		var negatives := []
		var spikes := []
		# 负值全量扫描
		for row in range(h):
			for col in range(w):
				var i3 := row * stride + col * 3
				var hh := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
				if hh < -0.5:
					var lonlat := _px_to_lonlat(s[2] * 256 + col, s[4] * 256 + row, z)
					var ring := _ring_stats(data, stride, col, row, w, h)
					var tile_tx: int = int(col / 256.0) + s[2]
					var tile_ty: int = int(row / 256.0) + s[4]
					var r8: int = int(data[i3])
					var g8: int = int(data[i3 + 1])
					var b8: int = int(data[i3 + 2])
					negatives.append({
						"tile": "tile_%d_%d" % [tile_tx, tile_ty],
						"px": [col, row],
						"lonlat": [snappedf(lonlat.x, 0.00001), snappedf(lonlat.y, 0.00001)],
						"rgb": [r8, g8, b8],
						"decoded_m": hh,
						"neighborhood": ring,
					})
		# 尖峰扫描（1/16 抽样，3x3 邻域中位差>500m 标记人工复核；山区陡坡可能误报）
		for row in range(0, h, 4):
			for col in range(0, w, 4):
				var i3 := row * stride + col * 3
				var hh := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
				if hh <= 0.5:
					continue
				var neigh := []
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						if dx == 0 and dy == 0:
							continue
						var i4: int = (row + dy) * stride + (col + dx) * 3
						var hv := (float(data[i4]) * 256.0 + float(data[i4 + 1]) + float(data[i4 + 2]) / 256.0) - 32768.0
						neigh.append(hv)
				neigh.sort()
				var med: float = float(neigh[3])
				if absf(hh - med) > 500.0:
					var lonlat2 := _px_to_lonlat(s[2] * 256 + col, s[4] * 256 + row, z)
					var tile_tx2: int = int(col / 256.0) + s[2]
					var tile_ty2: int = int(row / 256.0) + s[4]
					spikes.append({"tile": "tile_%d_%d" % [tile_tx2, tile_ty2],
						"px": [col, row],
						"lonlat": [snappedf(lonlat2.x, 0.00001), snappedf(lonlat2.y, 0.00001)],
						"value_m": hh, "median3_m": med})
		report["sets"].append({"name": name, "zoom": z, "tiles": (s[3] - s[2] + 1) * (s[5] - s[4] + 1),
			"negative_count": negatives.size(), "negatives": negatives,
			"spike_total": spikes.size(), "spikes_sampled": spikes.slice(0, 40)})
		print("[AUDIT] %s: 负值 %d 个，尖峰候选(抽样) %d 个" % [name, negatives.size(), spikes.size()])
		for a in negatives:
			print("  NEG %s px=%s lonlat=%s RGB=%s -> %.1f m | 邻域10px中位 %.0f m" % [
				a["tile"], str(a["px"]), str(a["lonlat"]), str(a["rgb"]), float(a["decoded_m"]),
				float(a["neighborhood"]["r10"]["median"])])
	var f := FileAccess.open("res://data/terrain_real/cache9/v091_dem_anomaly_report.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, " "))
	print("[AUDIT] 报告已写 cache9/v091_dem_anomaly_report.json")
	quit(0)

func _stitch(name: String, x0: int, x1: int, y0: int, y1: int) -> Image:
	var img := Image.create((x1 - x0 + 1) * 256, (y1 - y0 + 1) * 256, false, Image.FORMAT_RGB8)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var p := ROOT + name + "/tile_%d_%d.png" % [tx, ty]
			var tile := Image.new()
			if tile.load(ProjectSettings.globalize_path(p)) != OK:
				continue
			img.blit_rect(tile, Rect2i(0, 0, 256, 256), Vector2i((tx - x0) * 256, (ty - y0) * 256))
	return img

func _px_to_lonlat(gx: int, gy: int, z: int) -> Vector2:
	var n := float(1 << z)
	var lon := (float(gx) / (n * 256.0)) * 360.0 - 180.0
	var gy_n := float(gy) / (n * 256.0)
	var lat := rad_to_deg(atan(sinh(PI * (1.0 - 2.0 * gy_n))))
	return Vector2(lon, lat)

func _ring_stats(data: PackedByteArray, stride: int, col: int, row: int, w: int, h: int) -> Dictionary:
	var out := {}
	for r in [3, 5, 10]:
		var vals := []
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if dx == 0 and dy == 0:
					continue
				var iy := clampi(row + dy, 0, h - 1)
				var ix := clampi(col + dx, 0, w - 1)
				var i3 := iy * stride + ix * 3
				var hv := (float(data[i3]) * 256.0 + float(data[i3 + 1]) + float(data[i3 + 2]) / 256.0) - 32768.0
				if hv > 0.0:
					vals.append(hv)
		vals.sort()
		out["r%d" % r] = {"n_valid": vals.size(),
			"min": vals[0] if vals.size() > 0 else 0.0,
			"median": vals[vals.size() / 2] if vals.size() > 0 else 0.0}
	return out
