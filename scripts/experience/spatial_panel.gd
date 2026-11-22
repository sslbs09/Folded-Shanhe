class_name SpatialPanel
extends Node3D
## V12：世界锁定空间面板（SubViewport + 四边形），不追随头部。
##
## 为什么不用 godot-xr-tools：本仓库未 vendored 该插件；XR Tools 4.x 主要针对
## Godot 4.2–4.4 验证，4.7 未验证，且其 Viewport2Din3D 依赖插件单例/场景树约定。
## 本面板只做三件事：SubViewport 渲染、四边形显示、射线→视口坐标换算，
## 桌面鼠标与 XR 手柄共用同一条输入路径（GeoAudit/V12 文档记录该取舍）。
##
## 输入：press_at()/hover_at() 把世界坐标换算成视口像素并 push_input；
##       key_input() 转发键盘（仅桌面）。

var viewport: SubViewport
var quad: MeshInstance3D
var size_m := Vector2(1.2, 0.8)
var res := Vector2i(768, 512)
var panel_name := ""

func setup(panel_id: String, size_meters: Vector2, resolution: Vector2i) -> SubViewport:
	panel_name = panel_id
	size_m = size_meters
	res = resolution
	viewport = SubViewport.new()
	viewport.name = "VP_" + panel_id
	viewport.size = res
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.gui_disable_input = false
	viewport.handle_input_locally = true
	add_child(viewport)
	quad = MeshInstance3D.new()
	quad.name = "Quad_" + panel_id
	var qm := QuadMesh.new()
	qm.size = size_m
	quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = viewport.get_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material_override = mat
	quad.position = Vector3(0, 0, 0)
	add_child(quad)
	# 边框：略大的深色背板（避免白边/透视穿帮）
	var back := MeshInstance3D.new()
	var bm := QuadMesh.new()
	bm.size = size_m + Vector2(0.035, 0.035)
	back.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(0.17, 0.13, 0.09)   # 深木框（纸面卷宗外沿）
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	back.material_override = bmat
	back.position = Vector3(0, 0, -0.004)
	add_child(back)
	# 面板立柱/支脚（世界锚定视觉提示）
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.012
	pm.bottom_radius = 0.012
	pm.height = 0.9
	post.mesh = pm
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.24, 0.20, 0.14)
	post.material_override = pmat
	post.position = Vector3(0, -size_m.y * 0.5 - 0.45, -0.01)
	add_child(post)
	return viewport

## 世界坐标 → 视口像素（未命中返回 false）
func world_to_px(world: Vector3) -> Array:
	var local := to_local(world)
	if absf(local.z) > 0.05:
		return [false, Vector2.ZERO]
	var u := local.x / size_m.x + 0.5
	var v := 0.5 - local.y / size_m.y
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return [false, Vector2.ZERO]
	return [true, Vector2(u * float(res.x), v * float(res.y))]

## 射线与面板平面求交（XR 指向 / 桌面鼠标共用）
func ray_hit(origin: Vector3, dir: Vector3) -> Dictionary:
	var n := global_transform.basis.z.normalized()
	var denom := n.dot(dir)
	if absf(denom) < 0.0001:
		return {}
	var t := n.dot(global_position - origin) / denom
	if t <= 0.0:
		return {}
	var hit := origin + dir * t
	var r := world_to_px(hit)
	if not bool(r[0]):
		return {}
	return {"point": hit, "distance": t, "px": r[1]}

func press_at(world: Vector3) -> bool:
	var r := world_to_px(world)
	if not bool(r[0]):
		return false
	_push_mouse(r[1], true)
	_push_mouse(r[1], false)
	return true

func hover_at(world: Vector3) -> void:
	var r := world_to_px(world)
	if not bool(r[0]):
		return
	var ev := InputEventMouseMotion.new()
	ev.position = r[1]
	ev.global_position = r[1]
	viewport.push_input(ev)

func key_input(ev: InputEvent) -> void:
	if viewport != null:
		viewport.push_input(ev)

func _push_mouse(px: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.position = px
	ev.global_position = px
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	viewport.push_input(ev)