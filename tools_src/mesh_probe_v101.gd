extends SceneTree
## V10.1：验证渲染网格（ArrayMesh 顶点插值）在会址处的表面高度——
## DEM 纹理探针读不到网格化后的"架桥"效应；本探针直接读 .res 网格顶点。

const SITE := Vector3(193.3084, 0.0, 149.3393)

func _init() -> void:
	for path in ["res://data/terrain_real/cache9/v09_global_terrain.res", "res://data/terrain_real/cache9/v09_zg_terrain.res"]:
		var mesh: ArrayMesh = load(path)
		if mesh == null:
			print("[MESH] 缺失 ", path)
			continue
		var arrays := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var best := 1.0e9
		var bmax := -1.0e9
		var n_near := 0
		var min_flat := 1.0e9
		var max_flat := -1.0e9
		for v in verts:
			var d := Vector2(v.x - SITE.x, v.z - SITE.z).length()
			if d < 0.35:
				n_near += 1
				if v.y < best:
					best = v.y
				if v.y > bmax:
					bmax = v.y
			if d < 0.15:
				if v.y < min_flat:
					min_flat = v.y
				if v.y > max_flat:
					max_flat = v.y
		print("[MESH] %s：近 0.35km 顶点 %d 个，y %.2f–%.2f；近 0.15km y %.2f–%.2f" % [
			path.get_file(), n_near, best, bmax, min_flat, max_flat])
	quit(0)
