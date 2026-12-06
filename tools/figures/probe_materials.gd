extends SceneTree
## 诊断：GLB 人物在 Godot 中的表面材质与顶点色使用情况。

func _init() -> void:
	var packed := load("res://assets/figures/generated/zhou_enlai.glb") as PackedScene
	if packed == null:
		print("PACKED NULL")
		quit(1)
		return
	var root := packed.instantiate()
	print("ROOT ", root.name, " children=", root.get_child_count())
	_walk(root, 0)
	quit(0)

func _walk(node: Node, depth: int) -> void:
	var pad := "  ".repeat(depth)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		print(pad, "MESH ", mi.name, " surfaces=", mesh.get_surface_count() if mesh else -1, " override=", mi.material_override)
		if mesh != null:
			for s in mesh.get_surface_count():
				var fmt: int = mesh.surface_get_format(s)
				var arrays := mesh.surface_get_arrays(s)
				var has_color: bool = arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] != null
				var sample := ""
				if has_color:
					var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
					if cols.size() > 0:
						sample = str(cols[0]) + " / mid " + str(cols[cols.size() / 2])
				var mat := mesh.surface_get_material(s)
				var desc := "null"
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					desc = "alb=%s vcol_albedo=%s vcol_srgb=%s emit=%s trans=%s" % [sm.albedo_color, sm.vertex_color_use_as_albedo, sm.vertex_color_is_srgb, sm.emission_enabled, sm.transparency]
				elif mat != null:
					desc = mat.get_class() + " " + str(mat.resource_path)
				print(pad, "  surf", s, " fmt=", fmt, " color=", has_color, " [", sample, "] mat=", mat.get_class() if mat != null else "null", " ", desc)
	for c in node.get_children():
		_walk(c, depth + 1)
