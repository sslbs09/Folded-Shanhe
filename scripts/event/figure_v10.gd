extends RefCounted
class_name FigureV10
## Rigged CC0 anatomy and original clothed teaching reconstructions.
## Build/source/licence: assets/figures/README.md, tools/figures/build_figures.py.
const PROC_STANDING_H := 1.72
const PROC_SEATED_H := 1.30
const ASSET_DIR := "res://assets/figures/generated/"
const PEOPLE := ["mao", "zhou_enlai", "zhang_wentian", "zhu_de", "wang_jiaxiang", "chen_yun"]
static var _scenes: Dictionary = {}
static var _vcol_surface_cache: Dictionary = {}
static var _vcol_material_cache: Dictionary = {}

## glTF 把肤色、裤装与八角帽的颜色写进 COLOR_0，材质的 baseColorFactor 留空（默认白）。
## Godot 4.7 导入后 albedo 仍是白色、vertex_color_use_as_albedo 为 false，这三类表面在成品里就泛白。
## 按 glTF 语义：COLOR_0 是线性值，与 baseColor 相乘。这里为带 COLOR_0 的表面补上开关。
static func _fix_vertex_color_materials(character: Node3D) -> void:
	for node in character.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		if mesh == null:
			continue
		var mesh_key := mesh.get_instance_id()
		var surfaces: Array = _vcol_surface_cache.get(mesh_key, [])
		if not _vcol_surface_cache.has(mesh_key):
			for s in mesh.get_surface_count():
				if (mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR) != 0:
					surfaces.append(s)
			_vcol_surface_cache[mesh_key] = surfaces
		for s in surfaces:
			var base := mesh.surface_get_material(int(s))
			if base == null or not (base is BaseMaterial3D):
				continue
			var base_mat := base as BaseMaterial3D
			if base_mat.vertex_color_use_as_albedo:
				continue
			var mat_key := base_mat.get_instance_id()
			var fixed: BaseMaterial3D = _vcol_material_cache.get(mat_key, null)
			if fixed == null:
				fixed = base_mat.duplicate() as BaseMaterial3D
				fixed.vertex_color_use_as_albedo = true
				fixed.vertex_color_is_srgb = false
				_vcol_material_cache[mat_key] = fixed
			mi.set_surface_override_material(int(s), fixed)

static func build(cfg: Dictionary) -> Node3D:
	var root := Node3D.new()
	var person := str(cfg.get("person_id", "mao"))
	if person not in PEOPLE:
		person = "mao"
	root.name = "Fig_" + person
	if not _scenes.has(person):
		_scenes[person] = load(ASSET_DIR + person + ".glb")
	var packed := _scenes[person] as PackedScene
	if packed == null:
		push_error("Figure asset could not load: " + person)
		return root
	var character := packed.instantiate() as Node3D
	character.name = "Character"
	root.add_child(character)
	_fix_vertex_color_materials(character)
	var skeleton: Skeleton3D = null
	for candidate in character.find_children("*", "Skeleton3D", true, false):
		skeleton = candidate as Skeleton3D
		break
	if skeleton != null:
		root.set_meta("figure_skeleton", skeleton)
		var rest_rotations: Dictionary = {}
		for key in ["head", "upperarm01.R", "lowerarm01.R"]:
			var bone := skeleton.find_bone(key)
			root.set_meta(key.replace(".", "_"), bone)
			if bone >= 0:
				rest_rotations[bone] = skeleton.get_bone_pose_rotation(bone)
		root.set_meta("figure_rest_rotations", rest_rotations)
	var head := Node3D.new()
	head.name = "HeadPivot"
	head.position.y = 1.47 if not bool(cfg.get("seated", false)) else 1.105
	root.add_child(head)
	var arm := Node3D.new()
	arm.name = "ArmR"
	root.add_child(arm)
	for node in character.find_children("RedStar*", "MeshInstance3D", true, false):
		node.name = "RedStar"
		break
	var ring := MeshInstance3D.new()
	ring.name = "SpeakRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.235
	torus.outer_radius = 0.265
	torus.rings = 32
	torus.ring_segments = 6
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.92, 0.76, 0.32)
	mat.emission_enabled = true
	mat.emission = Color(0.92, 0.76, 0.32)
	mat.emission_energy_multiplier = 0.35
	ring.material_override = mat
	ring.position.y = 0.018
	ring.visible = false
	root.add_child(ring)
	var label := Label3D.new()
	label.name = "FigureIdentity"
	label.text = str(cfg.get("display", "")) + "（教学艺术重建）"
	if Fonts.get_font() != null:
		label.font = Fonts.get_font()
	label.font_size = 22
	label.pixel_size = 0.0022
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = 1.95 if not bool(cfg.get("seated", false)) else 1.55
	label.modulate = Color(0.92, 0.87, 0.74)
	root.add_child(label)
	root.set_meta("figure_display", str(cfg.get("display", "")))
	root.set_meta("figure_seated", bool(cfg.get("seated", false)))
	root.set_meta("speak_amount", 0.0)
	return root

static func measured_aabb(root: Node3D) -> AABB:
	return _aabb_recurse(root, Transform3D.IDENTITY, true)

static func _aabb_recurse(node: Node, parent_xf: Transform3D, skip_root: bool = false) -> AABB:
	var xf := parent_xf
	if node is Node3D and not skip_root:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		if node.name == "SpeakRing":
			return AABB(Vector3.ZERO, Vector3(-1, -1, -1))
		return xf * (node as MeshInstance3D).get_aabb()
	var box := AABB(Vector3.ZERO, Vector3(-1, -1, -1))
	for child in node.get_children():
		var sub := _aabb_recurse(child, xf)
		if sub.size.x >= 0.0:
			box = sub if box.size.x < 0.0 else box.merge(sub)
	return box

static func set_speaking(root: Node3D, speaking: bool) -> void:
	var ring := root.get_node_or_null("SpeakRing") as MeshInstance3D
	if ring != null:
		ring.visible = speaking
	if root.has_meta("speak_tween"):
		var previous := root.get_meta("speak_tween") as Tween
		if previous != null and previous.is_valid():
			previous.kill()
	if not root.is_inside_tree():
		_apply_speaking(1.0 if speaking else 0.0, root)
		return
	var tween := root.create_tween()
	tween.tween_method(_apply_speaking.bind(root), float(root.get_meta("speak_amount", 0.0)), 1.0 if speaking else 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	root.set_meta("speak_tween", tween)

static func _apply_speaking(amount: float, root: Node3D) -> void:
	root.set_meta("speak_amount", amount)
	var skeleton := root.get_meta("figure_skeleton", null) as Skeleton3D
	if skeleton == null:
		return
	var seated := bool(root.get_meta("figure_seated", false))
	var resting: Dictionary = root.get_meta("figure_rest_rotations", {})
	for key in ["upperarm01.R", "lowerarm01.R"]:
		var bone := int(root.get_meta(key.replace(".", "_"), -1))
		if bone < 0:
			continue
		var axis := skeleton.get_bone_global_rest(bone).basis.inverse() * Vector3.RIGHT
		var angle := (-0.12 if seated else -0.20) if key == "upperarm01.R" else -0.40
		var baseline: Quaternion = resting.get(bone, Quaternion.IDENTITY)
		skeleton.set_bone_pose_rotation(bone, baseline * Quaternion(axis.normalized(), amount * angle))

static func gaze_at(root: Node3D, world_target: Vector3) -> void:
	var skeleton := root.get_meta("figure_skeleton", null) as Skeleton3D
	var bone := int(root.get_meta("head", -1))
	var handle := root.get_node_or_null("HeadPivot") as Node3D
	if skeleton == null or bone < 0 or handle == null or not root.is_inside_tree():
		return
	var direction := root.to_local(world_target) - handle.position
	if direction.length() < 0.05:
		return
	var yaw := clampf(atan2(direction.x, direction.z), -0.65, 0.65)
	var pitch := clampf(-atan2(direction.y, Vector2(direction.x, direction.z).length()), -0.22, 0.22)
	var basis := skeleton.get_bone_global_rest(bone).basis
	var y_axis := (basis.inverse() * Vector3.UP).normalized()
	var x_axis := (basis.inverse() * Vector3.RIGHT).normalized()
	var resting: Dictionary = root.get_meta("figure_rest_rotations", {})
	var baseline: Quaternion = resting.get(bone, Quaternion.IDENTITY)
	skeleton.set_bone_pose_rotation(bone, baseline * Quaternion(y_axis, yaw) * Quaternion(x_axis, pitch))
	handle.rotation = Vector3(pitch, yaw, 0)
