extends RefCounted
class_name MapLayers
## V08-M §4/§5：河流线、路线、标记、地名的几何构建（全部经 GeoMap 转换，不硬编码坐标）。

## 河流带状网格：OSM 河道中线 → 贴地 ribbon（宽 0.12km，抬高 0.02km 防穿插）
static func build_river(root: Node3D, segs: Array, geo: GeoMap, height_cb: Callable, color: Color) -> Node3D:
	var holder := Node3D.new()
	holder.name = "RiverLayer"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 0.14
	var lift := 0.03
	for seg_d in segs:
		var pts: Array = seg_d.get("pts", [])
		if pts.size() < 2:
			continue
		var world: Array[Vector3] = []
		for p in pts:
			var lon: float = p[0]
			var lat: float = p[1]
			var base := geo.lonlat_to_local(lon, lat, height_cb)
			world.append(Vector3(base.x, base.y + lift, base.z))
		for i in range(world.size() - 1):
			var a: Vector3 = world[i]
			var b: Vector3 = world[i + 1]
			var dir := Vector3(b.x - a.x, 0, b.z - a.z)
			if dir.length() < 0.0005:
				continue
			dir = dir.normalized()
			var perp := Vector3(dir.z, 0, -dir.x) * half_w
			var ca: Vector3 = a + perp
			var cb: Vector3 = a - perp
			var cc: Vector3 = b + perp
			var cd: Vector3 = b - perp
			# 顺时针（Godot 正面=从上看顺时针，法线 cross(c-a,b-a) 朝上）
			_v(st, ca); _v(st, cd); _v(st, cb)
			_v(st, ca); _v(st, cc); _v(st, cd)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "RiverMesh"
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.2
	mat.roughness = 0.2
	mi.material_override = mat
	holder.add_child(mi)
	root.add_child(holder)
	return holder

static func _v(st: SurfaceTool, p: Vector3) -> void:
	st.set_normal(Vector3.UP)
	st.add_vertex(p)

## 路线 ribbon（示意/确认同一构建；dashed=true 时跳段形成虚线）
static func build_route(root: Node3D, pts_ll: Array, geo: GeoMap, height_cb: Callable,
		color: Color, dashed: bool) -> Node3D:
	var holder := Node3D.new()
	holder.name = "RouteLine"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := 0.09
	var lift := 0.045
	var world: Array[Vector3] = []
	for p in pts_ll:
		var lon: float = p[0]
		var lat: float = p[1]
		var base := geo.lonlat_to_local(lon, lat, height_cb)
		world.append(Vector3(base.x, base.y + lift, base.z))
	var seg_idx := 0
	for i in range(world.size() - 1):
		seg_idx += 1
		if dashed and (seg_idx % 3 == 0 or seg_idx % 3 == 2):
			continue   # 1 亮 2 隐 的虚线节奏
		var a: Vector3 = world[i]
		var b: Vector3 = world[i + 1]
		var dir := Vector3(b.x - a.x, 0, b.z - a.z)
		if dir.length() < 0.0005:
			continue
		dir = dir.normalized()
		var perp := Vector3(dir.z, 0, -dir.x) * half_w
		var ca: Vector3 = a + perp
		var cb: Vector3 = a - perp
		var cc: Vector3 = b + perp
		var cd: Vector3 = b - perp
		_v(st, ca); _v(st, cd); _v(st, cb)
		_v(st, ca); _v(st, cc); _v(st, cd)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.0
	mi.material_override = mat
	holder.add_child(mi)
	root.add_child(holder)
	return holder

## 渡口/地名标记：锥形立柱 + 交互 Area3D + 竖牌 Label3D
static func build_marker(root: Node3D, pos3: Vector3, id: String, display: String,
		color: Color, sub: String) -> Node3D:
	var holder := Node3D.new()
	holder.name = "X_" + id
	holder.position = pos3
	root.add_child(holder)
	var pin := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.03
	cone.bottom_radius = 0.09
	cone.height = 1.1
	pin.mesh = cone
	pin.position = Vector3(0, 0.55, 0)
	var pm := StandardMaterial3D.new()
	pm.albedo_color = color
	pm.emission_enabled = true
	pm.emission = color
	pm.emission_energy_multiplier = 0.8
	pin.material_override = pm
	holder.add_child(pin)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.42
	tor.outer_radius = 0.55
	ring.mesh = tor
	ring.position = Vector3(0, 0.03, 0)
	var rm := StandardMaterial3D.new()
	rm.albedo_color = color
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color.a = 0.85
	rm.emission_enabled = true
	rm.emission = color
	rm.emission_energy_multiplier = 0.35
	ring.material_override = rm
	holder.add_child(ring)
	var area := Area3D.new()
	area.collision_layer = 2
	area.collision_mask = 0
	var acs := CollisionShape3D.new()
	var acyl := CylinderShape3D.new()
	acyl.radius = 0.5
	acyl.height = 1.6
	acs.shape = acyl
	acs.position.y = 0.5
	area.add_child(acs)
	area.set_meta("crossing_id", id)
	holder.add_child(area)
	var lb := Label3D.new()
	lb.text = display
	if Fonts.get_font() != null:
		lb.font = Fonts.get_font()
	lb.font_size = 60
	lb.pixel_size = 0.012
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position.y = 1.45
	lb.modulate = Color(0.96, 0.92, 0.82)
	holder.add_child(lb)
	if sub != "":
		var sb := Label3D.new()
		sb.text = sub
		if Fonts.get_font() != null:
			sb.font = Fonts.get_font()
		sb.font_size = 24
		sb.pixel_size = 0.012
		sb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sb.no_depth_test = true
		sb.position.y = 1.18
		sb.modulate = Color(0.78, 0.74, 0.64)
		holder.add_child(sb)
	return holder
