class_name InteractionSystem
extends Node
## InteractionSystem —— 射线交互中枢
##
## 从相机/控制器发射射线（只与 collision_layer=2 的可交互物 Area3D 相交），
## 维护当前悬停目标，路由 on_interact。

var hovered: Interactable = null

## 每帧更新悬停目标；返回提示文本（无目标时为空串）
func update_hover(cam: Camera3D, max_dist := 3.4) -> String:
	hovered = null
	if cam == null:
		return ""
	var from := cam.global_position
	var to := from + (-cam.global_transform.basis.z) * max_dist
	var params := PhysicsRayQueryParameters3D.create(from, to, 2)
	params.collide_with_areas = true
	params.collide_with_bodies = false
	# 不排除相机：exclude 只接受物理对象 RID（CollisionObject3D.get_rid()），
	# Camera3D 不是碰撞体且 Godot 4.7.2 的 Camera3D 无 get_rid()（原调用致实机每帧报错、悬停/交互失效，P0 修复）。
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(params)
	if hit.has("collider"):
		var col: Variant = hit["collider"]
		if col is Interactable and col.can_interact():
			hovered = col
	if hovered == null:
		return ""
	return "[%s] %s" % [hovered.prompt, hovered.display_name]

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
