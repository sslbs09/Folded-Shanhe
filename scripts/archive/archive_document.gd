class_name ArchiveDocument
extends Node3D
## ArchiveDocument —— 工作台档案卡道具
##
## 纸片道具（盒体+顶面纹理），纹理由 SubViewport 程序渲染（含中文与来源行）。
## 点击/抓取后由 main 打开放大阅读面板；卡面与正文内容全部来自
## HistoryData.documents（可独立替换审查）。

signal interact_requested(doc: Dictionary)

var doc: Dictionary = {}
var doc_id := ""
var _area: CallbackInteractable
var _paper_size := Vector2(0.30, 0.42)
var _built := false

## doc_data 来自 HistoryData.documents；yaw 为纸片在桌面上的旋转
func setup(doc_data: Dictionary, yaw: float = 0.0, paper_size: Vector2 = Vector2(0.30, 0.42)) -> void:
	doc = doc_data
	doc_id = str(doc_data.get("id", ""))
	_paper_size = paper_size
	rotation.y = yaw
	name = "ArchiveDoc_" + doc_id

## 程序渲染卡面纹理（协程；主流程需 await）
func build(host: Node) -> void:
	if _built or doc.is_empty():
		return
	var tex := await _content_texture(host)
	_build_mesh(tex)
	_built = true

func _build_mesh(tex: ImageTexture) -> void:
	for c in get_children():
		c.queue_free()

	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(_paper_size.x, 0.006, _paper_size.y)
	var bm_mat := StandardMaterial3D.new()
	bm_mat.albedo_color = Color(0.90, 0.86, 0.76)
	bm_mat.roughness = 1.0
	body.mesh = bm
	body.material_override = bm_mat
	add_child(body)

	var top := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = _paper_size
	var pm_mat := StandardMaterial3D.new()
	pm_mat.albedo_texture = tex
	pm_mat.roughness = 0.95
	pm_mat.metallic = 0.0
	top.mesh = pm
	top.material_override = pm_mat
	top.position.y = 0.004
	add_child(top)

	_area = CallbackInteractable.new()
	_area.display_name = str(doc.get("title", "档案"))
	_area.prompt = "阅读"
	_area.grabbable = true
	_area.collision_layer = 2
	_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(_paper_size.x + 0.04, 0.06, _paper_size.y + 0.04)
	cs.shape = box
	cs.position = Vector3(0, 0.02, 0)
	_area.add_child(cs)
	_area.on_call = func(_actor: Node) -> void:
		interact_requested.emit(doc)
	add_child(_area)

func _content_texture(host: Node) -> ImageTexture:
	var w := 460
	var h := int(w * _paper_size.y / _paper_size.x)
	return await TextureFactory.render(host, Vector2i(w, h), func(root: Control) -> void:
		var bg := ColorRect.new()
		bg.color = Color(0.94, 0.91, 0.83)
		bg.size = Vector2(w, h)
		root.add_child(bg)
		# 顶部档案色带
		var band := ColorRect.new()
		band.color = Color(0.72, 0.30, 0.22, 0.16)
		band.size = Vector2(w, 64)
		root.add_child(band)
		var m := MarginContainer.new()
		m.set_anchors_preset(Control.PRESET_FULL_RECT)
		m.add_theme_constant_override("margin_left", 24)
		m.add_theme_constant_override("margin_right", 24)
		m.add_theme_constant_override("margin_top", 16)
		m.add_theme_constant_override("margin_bottom", 16)
		root.add_child(m)
		var vb := VBoxContainer.new()
		vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		m.add_child(vb)
		var title := Label.new()
		title.text = str(doc.get("title", "档案"))
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.custom_minimum_size = Vector2(0, 0)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_theme_font_size_override("font_size", 30)
		title.add_theme_color_override("font_color", Color(0.30, 0.16, 0.10))
		vb.add_child(title)
		var sub := Label.new()
		sub.text = str(doc.get("subtitle", ""))
		sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub.add_theme_font_size_override("font_size", 16)
		sub.add_theme_color_override("font_color", Color(0.45, 0.36, 0.26))
		vb.add_child(sub)
		var sep := HSeparator.new()
		vb.add_child(sep)
		var body := Label.new()
		body.text = str(doc.get("body", ""))
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_theme_font_size_override("font_size", 19)
		body.add_theme_color_override("font_color", Color(0.16, 0.14, 0.11))
		vb.add_child(body)
		var status := Label.new()
		status.text = "◈ " + str(doc.get("status_note", ""))
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		status.add_theme_font_size_override("font_size", 14)
		status.add_theme_color_override("font_color", Color(0.62, 0.26, 0.18))
		vb.add_child(status)
		var cite := Label.new()
		cite.text = HistoryData.sources_citation(doc.get("source_ids", []))
		cite.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cite.add_theme_font_size_override("font_size", 12)
		cite.add_theme_color_override("font_color", Color(0.4, 0.38, 0.33))
		vb.add_child(cite)
	)
