class_name TextureFactory
extends Object
## TextureFactory —— 程序化 UI 纹理渲染器
##
## 用 SubViewport 离屏渲染 Control 树，得到 ImageTexture。
## 用于：纸质地图、档案卡片、墙面展板等所有需要中文文本的贴图。
## 渲染完成后 SubViewport 即刻释放，不常驻。

## 在 host 所在场景树中临时挂载 SubViewport，调用 setup 向根 Control 添加内容，
## 渲染稳定后截取为 ImageTexture 并释放资源。
## 注意：host 的 _ready 期间 root 正在装填子节点，必须用 call_deferred 挂载。
static func render(host: Node, size: Vector2i, setup: Callable, wait_frames: int = 2) -> ImageTexture:
	if host == null or not host.is_inside_tree() or DisplayServer.get_name() == "headless":
		return null
	var vp := SubViewport.new()
	vp.size = Vector2i(size)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.disable_3d = true
	host.get_tree().root.add_child.call_deferred(vp)
	await host.get_tree().process_frame   # 等待延迟挂载完成

	var root_ctl := Control.new()
	root_ctl.name = "TexRoot"
	root_ctl.position = Vector2.ZERO
	root_ctl.size = Vector2(size)
	root_ctl.clip_contents = true
	vp.add_child(root_ctl)

	setup.call(root_ctl)

	for i in wait_frames:
		await host.get_tree().process_frame
	# 真实渲染器需等待一帧绘制完成；无头模式（dummy 渲染器）不会触发 frame_post_draw
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null:
		return null
	return ImageTexture.create_from_image(img)
