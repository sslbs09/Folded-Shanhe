class_name WallBoard
extends Node3D
## WallBoard —— 墙面展板基类
##
## 板框（程序化盒体）+ 正面贴图（SubViewport 程序渲染）。
## 子类通过 render_content(root: Control) 填充内容。

var board_size := Vector2(2.2, 1.3)
var _front: MeshInstance3D
var _tex: ImageTexture

func build_frame(p_size: Vector2) -> void:
	board_size = p_size
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.20, 0.16, 0.12)
	frame_mat.roughness = 0.6
	var screen_mat := StandardMaterial3D.new()
	screen_mat.albedo_color = Color(0.92, 0.90, 0.85)
	screen_mat.roughness = 0.9

	var frame := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(board_size.x + 0.10, board_size.y + 0.10, 0.05)
	frame.mesh = fb
	frame.material_override = frame_mat
	frame.position = Vector3(0, 0, -0.03)
	add_child(frame)

	_front = MeshInstance3D.new()
	var qm := QuadMesh.new()   # QuadMesh 默认朝向 FACE_Z，正面朝 +Z（本地）
	qm.size = board_size
	_front.mesh = qm
	_front.material_override = screen_mat
	_front.position = Vector3(0, 0, 0.005)
	add_child(_front)

func apply_texture(tex: ImageTexture) -> void:
	_tex = tex
	if _front != null and tex != null:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.roughness = 0.85
		_front.material_override = m

func get_texture() -> ImageTexture:
	return _tex

## 子类实现：在给定 Control 根上填充内容（异步调用 TextureFactory）
func render_texture(host: Node) -> ImageTexture:
	var tex := await TextureFactory.render(host,
		Vector2i(int(board_size.x * 480), int(board_size.y * 480)),
		func(root: Control) -> void:
			render_content(root)
	)
	apply_texture(tex)
	return tex

## 子类覆盖
func render_content(_root: Control) -> void:
	pass

## 手动布局助手：在 root 上放一行文本，返回下一行的 y。
## 手动绝对定位，避免容器收缩导致的竖排/窄列问题。
func add_line(root: Control, text: String, x: float, y: float, width: float,
		font_size: int, color: Color, wrap := false) -> float:
	var l := Label.new()
	l.text = text
	l.position = Vector2(x, y)
	l.size = Vector2(width, font_size * 1.6)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(l)
	return y + font_size * 1.6
