class_name RoomBuilder
extends Node3D
## RoomBuilder —— 虚拟档案研究室（程序化生成）
##
## 安静、克制的历史资料研究氛围：深木色、米纸色、暗青灰，
## 不使用党建展厅式的红色模板。
##
## 区域：档案工作台 / 历史地图与资料卡 / 地形展示台 / 证据托盘 /
##       时间轴墙板锚点 / 学习结果区域锚点 / 复盘屏。
## 全部几何为程序化盒体拼装，不依赖外部美术资源。

signal evidence_requested()
signal review_requested()

const ROOM_X := 14.0
const ROOM_Z := 10.0
const WALL_H := 3.4

var desk_anchor: Marker3D          # 对折地图位置（工作台面）
var terrain_anchor: Marker3D       # 展示台面（地形落点）
var spawn_anchor: Marker3D         # 玩家出生
var doc_anchors: Array = []        # [{id, marker}]
var result_board_anchor: Marker3D  # 学习结果区域
var timeline_anchor: Marker3D      # 时间轴墙板
var review_anchor: Marker3D        # 复盘屏

func build() -> void:
	_build_shell()
	_build_lights()
	_build_workbench()
	_build_display_table()
	_build_evidence_tray()
	_build_review_kiosk()
	_build_shelves()
	_build_title_plaque()
	_build_anchors()

# ---------------------------------------------------------------- 基础工具

func _mat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, bname := "Box") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = bname
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

# ---------------------------------------------------------------- 房间壳体

func _build_shell() -> void:
	var floor_mat := _mat(Color(0.17, 0.14, 0.11), 0.75)
	var wall_mat := _mat(Color(0.30, 0.32, 0.30), 0.95)
	var ceil_mat := _mat(Color(0.22, 0.22, 0.21), 1.0)
	# 地板（拼缝色差，用两色交错营造木地板感）
	var tile_w := 1.75
	var nx := int(ROOM_X / tile_w)
	var nz := int(ROOM_Z / tile_w)
	for i in nx:
		for j in nz:
			var shade := 0.17 + (0.012 if (i + j) % 2 == 0 else -0.012)
			_box(self, Vector3(tile_w - 0.02, 0.02, tile_w - 0.02),
				Vector3(-ROOM_X / 2 + tile_w * (i + 0.5), -0.01, -ROOM_Z / 2 + tile_w * (j + 0.5)),
				_mat(Color(shade, shade * 0.82, shade * 0.65), 0.7))
	# 四面墙
	var t := 0.12
	_box(self, Vector3(ROOM_X, WALL_H, t), Vector3(0, WALL_H / 2, -ROOM_Z / 2), wall_mat, "WallN")
	_box(self, Vector3(ROOM_X, WALL_H, t), Vector3(0, WALL_H / 2, ROOM_Z / 2), wall_mat, "WallS")
	_box(self, Vector3(t, WALL_H, ROOM_Z), Vector3(-ROOM_X / 2, WALL_H / 2, 0), wall_mat, "WallW")
	_box(self, Vector3(t, WALL_H, ROOM_Z), Vector3(ROOM_X / 2, WALL_H / 2, 0), wall_mat, "WallE")
	# 踢脚线（深色收边，增强档案室质感）
	var skirt := _mat(Color(0.12, 0.10, 0.08), 0.8)
	_box(self, Vector3(ROOM_X, 0.12, 0.04), Vector3(0, 0.06, -ROOM_Z / 2 + 0.02), skirt)
	_box(self, Vector3(ROOM_X, 0.12, 0.04), Vector3(0, 0.06, ROOM_Z / 2 - 0.02), skirt)
	_box(self, Vector3(0.04, 0.12, ROOM_Z), Vector3(-ROOM_X / 2 + 0.02, 0.06, 0), skirt)
	_box(self, Vector3(0.04, 0.12, ROOM_Z), Vector3(ROOM_X / 2 - 0.02, 0.06, 0), skirt)
	# 天花
	_box(self, Vector3(ROOM_X, 0.05, ROOM_Z), Vector3(0, WALL_H, 0), ceil_mat, "Ceiling")

# ---------------------------------------------------------------- 灯光

func _build_lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.045, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.55, 0.50)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.15
	env.ssao_enabled = true
	env.ssao_intensity = 1.2
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_bloom = 0.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_color = Color(0.92, 0.88, 0.80)
	sun.light_energy = 0.45
	sun.shadow_enabled = true
	add_child(sun)

	# 工作台主灯（暖白）
	var l1 := OmniLight3D.new()
	l1.position = Vector3(-2.8, 2.95, 0.9)
	l1.light_color = Color(1.0, 0.90, 0.76)
	l1.light_energy = 3.0
	l1.omni_range = 9.5
	l1.shadow_enabled = true
	add_child(l1)
	# 展示台顶灯（聚光，突出地形）
	var spot := SpotLight3D.new()
	spot.position = Vector3(2.6, 3.0, -0.6)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.light_color = Color(1.0, 0.94, 0.84)
	spot.light_energy = 5.0
	spot.spot_range = 7.0
	spot.spot_angle = 36.0
	spot.shadow_enabled = true
	add_child(spot)
	# 全屋补光（无影）
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 3.0, 2.0)
	fill.light_color = Color(0.85, 0.88, 0.92)
	fill.light_energy = 1.6
	fill.omni_range = 13.0
	add_child(fill)

# ---------------------------------------------------------------- 档案工作台

func _build_workbench() -> void:
	var desk := Node3D.new()
	desk.name = "Workbench"
	desk.position = Vector3(-2.8, 0, 0.8)
	add_child(desk)
	var top_mat := _mat(Color(0.36, 0.28, 0.20), 0.55)
	var leg_mat := _mat(Color(0.20, 0.16, 0.12), 0.6)
	# 台面 3.6 x 0.06 x 1.9，面高 0.78
	_box(desk, Vector3(3.6, 0.06, 1.9), Vector3(0, 0.75, 0), top_mat, "DeskTop")
	_box(desk, Vector3(3.4, 0.10, 1.7), Vector3(0, 0.66, 0), leg_mat, "DeskApron")
	for off in [Vector3(-1.62, 0, -0.78), Vector3(1.62, 0, -0.78), Vector3(-1.62, 0, 0.78), Vector3(1.62, 0, 0.78)]:
		_box(desk, Vector3(0.10, 0.66, 0.10), off + Vector3(0, 0.33, 0), leg_mat)
	# 桌面文具：放大镜架（圆柱+柄）与墨水瓶，纯装饰
	var brass := _mat(Color(0.55, 0.45, 0.25), 0.35, 0.6)
	var stand := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.055
	cyl.bottom_radius = 0.07
	cyl.height = 0.05
	stand.mesh = cyl
	stand.material_override = brass
	stand.position = Vector3(-1.35, 0.805, -0.55)
	desk.add_child(stand)
	var glass := MeshInstance3D.new()
	var lens := CylinderMesh.new()
	lens.top_radius = 0.10
	lens.bottom_radius = 0.10
	lens.height = 0.012
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.75, 0.82, 0.85, 0.35)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.05
	glass.mesh = lens
	glass.material_override = glass_mat
	glass.position = Vector3(-1.35, 0.835, -0.55)
	desk.add_child(glass)

# ---------------------------------------------------------------- 地形展示台

func _build_display_table() -> void:
	var tbl := Node3D.new()
	tbl.name = "DisplayTable"
	tbl.position = Vector3(2.6, 0, -0.6)
	add_child(tbl)
	var top_mat := _mat(Color(0.30, 0.25, 0.19), 0.6)
	var frame_mat := _mat(Color(0.18, 0.14, 0.11), 0.7)
	# 台面 3.8 x 2.6，面高 0.95；中央薄衬板（1cm 高出 3mm）作为地形基座
	_box(tbl, Vector3(3.8, 0.07, 2.6), Vector3(0, 0.915, 0), top_mat, "TableTop")
	_box(tbl, Vector3(3.0, 0.012, 2.1), Vector3(0, 0.956, 0), _mat(Color(0.24, 0.20, 0.16), 0.8), "TableInset")
	for off in [Vector3(-1.75, 0, -1.15), Vector3(1.75, 0, -1.15), Vector3(-1.75, 0, 1.15), Vector3(1.75, 0, 1.15)]:
		_box(tbl, Vector3(0.12, 0.92, 0.12), off + Vector3(0, 0.46, 0), frame_mat)
	# 边缘黄铜包角
	var brass := _mat(Color(0.52, 0.42, 0.24), 0.35, 0.65)
	for off in [Vector3(-1.87, 0, -1.27), Vector3(1.87, 0, -1.27), Vector3(-1.87, 0, 1.27), Vector3(1.87, 0, 1.27)]:
		_box(tbl, Vector3(0.16, 0.03, 0.16), off + Vector3(0, 0.955, 0), brass)

# ---------------------------------------------------------------- 证据托盘

func _build_evidence_tray() -> void:
	var tray := Node3D.new()
	tray.name = "EvidenceTray"
	tray.position = Vector3(2.6 + 1.45, 0, -0.6 + 0.85)
	add_child(tray)
	var tray_mat := _mat(Color(0.42, 0.33, 0.22), 0.6)
	_box(tray, Vector3(0.62, 0.045, 0.45), Vector3(0, 0.99, 0), tray_mat, "TrayBase")
	_box(tray, Vector3(0.62, 0.05, 0.03), Vector3(0, 1.02, -0.21), tray_mat)
	_box(tray, Vector3(0.62, 0.05, 0.03), Vector3(0, 1.02, 0.21), tray_mat)
	_box(tray, Vector3(0.03, 0.05, 0.45), Vector3(-0.295, 1.02, 0), tray_mat)
	_box(tray, Vector3(0.03, 0.05, 0.45), Vector3(0.295, 1.02, 0), tray_mat)
	# 托盘上的三张证据卡（并排微错位）
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(-0.175, 1.026, 0.01), _mat(Color(0.90, 0.87, 0.78), 1.0))
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(0.0, 1.026, -0.01), _mat(Color(0.93, 0.90, 0.82), 1.0))
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(0.175, 1.026, 0.02), _mat(Color(0.88, 0.84, 0.74), 1.0))
	var area := CallbackInteractable.new()
	area.display_name = "证据分类托盘"
	area.prompt = "开始证据分类"
	area.collision_layer = 2
	area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.70, 0.18, 0.52)
	cs.shape = box
	cs.position = Vector3(0, 1.03, 0)
	area.add_child(cs)
	area.on_call = func(_a: Node) -> void:
		evidence_requested.emit()
	tray.add_child(area)
	# 名称牌
	var tag := Label3D.new()
	tag.text = "证据分类"
	tag.font_size = 40
	tag.pixel_size = 0.0022
	tag.modulate = Color(0.9, 0.85, 0.7)
	tag.position = Vector3(0, 1.16, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tray.add_child(tag)

# ---------------------------------------------------------------- 复盘屏（立式）

func _build_review_kiosk() -> void:
	var kiosk := Node3D.new()
	kiosk.name = "ReviewKiosk"
	kiosk.position = Vector3(5.3, 0, 1.6)
	kiosk.rotation.y = deg_to_rad(-52)
	add_child(kiosk)
	var frame_mat := _mat(Color(0.16, 0.13, 0.11), 0.6)
	var screen_mat := _mat(Color(0.10, 0.12, 0.13), 0.35, 0.2)
	_box(kiosk, Vector3(1.5, 1.05, 0.06), Vector3(0, 1.55, 0), screen_mat, "ReviewScreen")
	_box(kiosk, Vector3(1.62, 1.17, 0.05), Vector3(0, 1.55, -0.03), frame_mat, "ReviewFrame")
	_box(kiosk, Vector3(1.1, 0.06, 0.5), Vector3(0, 0.5, 0.1), frame_mat, "ReviewFoot")
	_box(kiosk, Vector3(0.10, 1.0, 0.10), Vector3(0, 1.0, 0.05), frame_mat, "ReviewPole")
	var area := CallbackInteractable.new()
	area.display_name = "历史复盘屏"
	area.prompt = "开始复盘"
	area.collision_layer = 2
	area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 1.2, 0.2)
	cs.shape = box
	cs.position = Vector3(0, 1.55, 0.05)
	area.add_child(cs)
	area.on_call = func(_a: Node) -> void:
		review_requested.emit()
	kiosk.add_child(area)

# ---------------------------------------------------------------- 资料架（西墙，装饰）

func _build_shelves() -> void:
	var shelf := Node3D.new()
	shelf.name = "Shelves"
	shelf.position = Vector3(-ROOM_X / 2 + 0.35, 0, -0.5)
	add_child(shelf)
	var wood := _mat(Color(0.28, 0.22, 0.16), 0.7)
	var box_mats := [
		_mat(Color(0.52, 0.42, 0.30), 0.9),
		_mat(Color(0.45, 0.38, 0.28), 0.9),
		_mat(Color(0.58, 0.50, 0.36), 0.9),
		_mat(Color(0.40, 0.34, 0.26), 0.9),
	]
	for level in 3:
		var y := 0.9 + level * 0.55
		_box(shelf, Vector3(0.5, 0.04, 2.6), Vector3(0, y, 0), wood)
		# 档案盒
		for k in 5:
			var bm: StandardMaterial3D = box_mats[(level + k) % box_mats.size()]
			var bw := 0.30 if (k % 3) != 1 else 0.38
			_box(shelf, Vector3(bw, 0.34, 0.24),
				Vector3(0.02, y + 0.19, -1.0 + k * 0.5),
				bm)
	# 背板
	_box(shelf, Vector3(0.04, 2.2, 2.6), Vector3(-0.24, 1.7, 0), wood)

# ---------------------------------------------------------------- 门楣铭牌（标题）

func _build_title_plaque() -> void:
	var plaque := Node3D.new()
	plaque.name = "TitlePlaque"
	plaque.position = Vector3(0, 2.35, -ROOM_Z / 2 + 0.10)
	add_child(plaque)
	_box(plaque, Vector3(2.6, 0.5, 0.05), Vector3(0, 0, 0), _mat(Color(0.20, 0.16, 0.12), 0.6))
	var t1 := Label3D.new()
	t1.text = "一封电报与一条河"
	if Fonts.get_font() != null:
		t1.font = Fonts.get_font()
	t1.font_size = 88
	t1.pixel_size = 0.0022
	t1.modulate = Color(0.92, 0.87, 0.76)
	t1.position = Vector3(0, 0.07, 0.03)
	plaque.add_child(t1)
	var t2 := Label3D.new()
	t2.text = "1935.3.20 行动部署 · 3.21—22 实施渡河 —— 《折叠的山河》第一关"
	if Fonts.get_font() != null:
		t2.font = Fonts.get_font()
	t2.font_size = 30
	t2.pixel_size = 0.0022
	t2.modulate = Color(0.72, 0.64, 0.50)
	t2.position = Vector3(0, -0.12, 0.03)
	plaque.add_child(t2)

# ---------------------------------------------------------------- 锚点

func _build_anchors() -> void:
	desk_anchor = _marker("DeskMapAnchor", Vector3(-2.9, 0.782, 0.5))
	terrain_anchor = _marker("TerrainAnchor", Vector3(2.6, 0.958, -0.6))
	spawn_anchor = _marker("SpawnAnchor", Vector3(0, 0, 3.2))  # 默认朝向 -z（面向房间内部）
	result_board_anchor = _marker("ResultBoardAnchor", Vector3(ROOM_X / 2 - 0.12, 1.75, -0.8))
	result_board_anchor.rotation.y = -PI / 2   # 朝西
	timeline_anchor = _marker("TimelineAnchor", Vector3(-2.8, 1.95, -ROOM_Z / 2 + 0.10))
	review_anchor = _marker("ReviewAnchor", kiosk_screen_world_pos())

	# 档案卡锚点（工作台面，卡片底面略高于台面避免深度冲突）
	var doc_pos := {
		"D-deployment": [Vector3(-4.05, 0.786, 1.25), 0.06],
		"D-chronicle": [Vector3(-3.35, 0.786, 1.42), -0.08],
		"D-jiuxikou": [Vector3(-2.55, 0.786, 1.2), 0.12],
		"D-mapnotice": [Vector3(-1.70, 0.786, 1.35), -0.05],
	}
	for id in doc_pos:
		var m := _marker("Doc_" + str(id), doc_pos[id][0])
		m.rotation.y = doc_pos[id][1]
		doc_anchors.append({"id": id, "marker": m})

func _marker(mname: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = mname
	m.position = pos
	add_child(m)
	return m

func kiosk_screen_world_pos() -> Vector3:
	var kiosk := get_node_or_null("ReviewKiosk")
	if kiosk != null:
		return kiosk.global_transform * Vector3(0, 1.55, 0.10)
	return Vector3(5.3, 1.55, 1.6)
