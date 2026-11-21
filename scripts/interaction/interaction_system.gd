class_name InteractionSystem
extends Node
## InteractionSystem —— 射线交互中枢
##
## 从相机/控制器发射射线（只与 collision_layer=2 的可交互物 Area3D 相交），
## 维护当前悬停目标，路由 on_interact。

var hovered: Interactable = null
var _corridor := BoxShape3D.new()

## 每帧更新悬停目标；返回提示文本（无目标时为空串）
func update_hover(cam: Camera3D, max_dist := 3.4) -> String:
	hovered = null
	if cam == null:
		return ""
	var from := cam.global_position
	var forward := -cam.global_transform.basis.z
	var to := from + forward * max_dist
	var params := PhysicsRayQueryParameters3D.create(from, to, 2)
	params.collide_with_areas = true
	params.collide_with_bodies = false
	# 不排除相机：exclude 只接受物理对象 RID（CollisionObject3D.get_rid()），
	# Camera3D 不是碰撞体且 Godot 4.7.2 的 Camera3D 无 get_rid()（原调用致实机每帧报错、悬停/交互失效，P0 修复）。
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(params)
	var ray_hit: Interactable = null
	if hit.has("collider"):
		var col: Variant = hit["collider"]
		if col is Interactable and col.can_interact():
			ray_hit = col
	# v0.2.3 (B10)：投影重叠时"指向谁选谁"——intersect_ray 只取物理最近命中，
	# 但准星正指着的是屏幕距离最近的那个。沿射线取细长盒走廊内全部候选，
	# 仅在"同为渡口标记（Marker_* 兄弟节点）"时按屏幕距离重排——
	# 避免影响房间内其他交互物（H 系列 hovercheck 回归验证）。
	var best: Interactable = ray_hit
	var ray_marker := _marker_root(ray_hit)
	if ray_hit != null and ray_marker != null:
		var space := cam.get_world_3d().direct_space_state
		if _corridor.size.z != max_dist:
			_corridor.size = Vector3(0.04, 0.04, max_dist)
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = _corridor
		q.collision_mask = 2
		q.collide_with_areas = true
		q.collide_with_bodies = false
		q.transform = Transform3D(cam.global_transform.basis, from + forward * (max_dist * 0.5))
		var hits := space.intersect_shape(q, 16)
		var vcenter := cam.get_viewport().get_visible_rect().size * 0.5
		var best_d := _screen_dist(cam, ray_hit.global_position, vcenter)
		for h2 in hits:
			var c2: Variant = h2.get("collider")
			if c2 is Interactable and (c2 as Interactable).can_interact() and c2 != ray_hit:
				var m2 := _marker_root(c2 as Node)
				if m2 == null or m2 == ray_marker:
					continue   # 非标记物不参与重排；同一标记自身的子区域不互斥
				var o := c2 as Interactable
				var along := (o.global_position - from).dot(forward)
				if along <= 0.05 or along > max_dist:
					continue
				var d := _screen_dist(cam, o.global_position, vcenter)
				if d < best_d and not _body_occluded(cam.get_world_3d(), from, o.global_position, along):
					best_d = d
					best = o
	hovered = best
	if hovered == null:
		return ""
	return "[%s] %s" % [hovered.prompt, hovered.display_name]

## 候选所属的渡口标记根节点（terrain_viewer 的 Marker_<id>），非标记物返回 null
func _marker_root(n: Variant) -> Node:
	if not (n is Node):
		return null
	var cur := n as Node
	while cur != null:
		if cur.name.begins_with("Marker_"):
			return cur
		cur = cur.get_parent()
	return null

func _screen_dist(cam: Camera3D, p: Vector3, center: Vector2) -> float:
	return cam.unproject_position(p).distance_to(center)

## 候选到准星的连线被墙体/地形（collision_layer=1）挡住则不可选
func _body_occluded(w: World3D, from: Vector3, target: Vector3, dist: float) -> bool:
	var prm := PhysicsRayQueryParameters3D.create(from, target, 1)
	prm.collide_with_bodies = true
	prm.collide_with_areas = false
	var h := w.direct_space_state.intersect_ray(prm)
	if h.has("position"):
		return from.distance_to(h["position"]) < dist - 0.12
	return false

func try_interact(actor: Node) -> bool:
	if hovered != null and hovered.can_interact():
		hovered.on_interact(actor)
		return true
	return false

## XR 控制器射线（供 XRRig 调用）
func ray_from(origin: Vector3, dir: Vector3, max_dist := 8.0) -> Interactable:
	var to := origin + dir * max_dist
	var params := PhysicsRayQueryParameters3D.create(origin, to, 2)
	params.collide_with_areas = true
	params.collide_with_bodies = false
	var hit := get_tree().root.world_3d.direct_space_state.intersect_ray(params)
	if hit.has("collider"):
		var col: Variant = hit["collider"]
		if col is Interactable and col.can_interact():
			return col
	return null
