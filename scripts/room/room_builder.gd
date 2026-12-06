class_name RoomBuilder
extends Node3D
# 显式 preload，避免 headless 直接跑场景时全局类缓存未刷新导致 ArtStyle 未注册。
const ArtStyle = preload("res://scripts/room/art_style.gd")
## RoomBuilder —— 虚拟档案研究室（程序化生成）· V19 参数化表现层
##
## 空间契约与 V18.1 完全一致：ROOM_X=14 / ROOM_Z=10 / WALL_H=3.4，
## 所有锚点世界坐标不变；只换「皮」：颜色、程序化纹理、灯光能量与色温、环境光。
##
## 方向由 art_direction 或命令行 --art=A|B 选择：
##   A = 夜里的山河档案室（深胡桃木 / 手工纸 / 氧化黄铜 / 墨绿灰泥，低照度实用光）
##   B = 博物馆展陈阅览室（暖灰岩墙 / 白橡木 / 钢铜 / 米白纸，高照度展陈光）
## 调试：--artshots=<dir> 会在树就绪后按三机位截图并退出（纯本文件内行为）。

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
var review_anchor: Marker3D       # 复盘屏
var lamp_anchor: Marker3D         # 桌 A 台灯（V19 新增）
var reading_anchor: Marker3D     # 阅读区落地灯（V19 新增）
var window_anchor: Marker3D      # 西窗（V19 新增）
var cabinet_anchor: Marker3D     # 地图柜（V19 新增）

var art_direction: String = "B"   # 可在 build() 前由外部覆盖
var P: Dictionary = {}            # 当前方向调色板

var _tex_wood: Texture2D
var _tex_plaster: Texture2D
var _tex_paper: Texture2D
var _tex_brass: Texture2D
var _tex_rug: Texture2D

func build() -> void:
	# 命令行方向 / 截图入口（不破坏任何既有接口）
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--art="):
			art_direction = a.get_slice("=", 1).to_upper()
		elif a.begins_with("--artshots="):
			var sd := a.get_slice("=", 1)
			_run_artshots.call_deferred(sd)
	P = ArtStyle.palette(art_direction)
	_make_textures()
	_build_shell()
	_build_lights()
	_build_window()
	_build_ceiling_beams()
	_build_rug()
	_build_workbench()
	_build_display_table()
	_build_seating()
	_build_evidence_tray()
	_build_review_kiosk()
	_build_map_cabinet()
	_build_shelves()
	_build_reading_lamp()
	_build_wall_frames()
	_build_title_plaque()
	_build_anchors()

# ---------------------------------------------------------------- 材质工具

func _mat(color: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

func _tm(tex: Texture2D, rough: float, metal := 0.0, uscale := Vector2(1.0, 1.0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = rough
	m.metallic = metal
	m.uv1_scale = Vector3(uscale.x, uscale.y, 1.0)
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

func _make_textures() -> void:
	var seed := 7 if art_direction == "A" else 23
	_tex_wood = ArtStyle.make_wood(P["wood_dark"], seed)
	_tex_plaster = ArtStyle.make_plaster(P["wall"], seed + 1)
	_tex_paper = ArtStyle.make_paper(P["paper"], seed + 2)
	_tex_brass = ArtStyle.make_brass(P["brass"], seed + 3)
	_tex_rug = ArtStyle.make_rug(P["rug"], P["rug_border"], seed + 4)

# ---------------------------------------------------------------- 房间壳体

func _build_shell() -> void:
	var wall_mat := _tm(_tex_plaster, P["wall_rough"])
	var ceil_mat := _mat(P["ceiling"], 0.98)
	# 地板：狭长木条，逐条色差；木纹沿板长方向
	var pw := 0.34
	var pl := 2.0
	var nx := int(ROOM_X / pw)
	var nz := int(ROOM_Z / pl)
	for i in nx:
		for j in nz:
			var v := 0.06 * sin(float(i) * 1.7 + float(j) * 0.9)
			var shade := 1.0 + v
			var pm := _tm(_tex_wood, 0.62)
			pm.albedo_color = Color(shade, shade, shade)
			_box(self, Vector3(pw - 0.012, 0.02, pl - 0.016),
				Vector3(-ROOM_X / 2 + pw * (i + 0.5), -0.011, -ROOM_Z / 2 + pl * (j + 0.5)),
				pm)
	# 四面墙
	var t := 0.12
	_box(self, Vector3(ROOM_X, WALL_H, t), Vector3(0, WALL_H / 2, -ROOM_Z / 2), wall_mat, "WallN")
	_box(self, Vector3(ROOM_X, WALL_H, t), Vector3(0, WALL_H / 2, ROOM_Z / 2), wall_mat, "WallS")
	_box(self, Vector3(t, WALL_H, ROOM_Z), Vector3(-ROOM_X / 2, WALL_H / 2, 0), wall_mat, "WallW")
	_box(self, Vector3(t, WALL_H, ROOM_Z), Vector3(ROOM_X / 2, WALL_H / 2, 0), wall_mat, "WallE")
	# 护墙板 + 腰线 + 顶角线
	var wain := _tm(_tex_wood, 0.66)
	var rail := _tm(_tex_wood, 0.5)
	_box(self, Vector3(ROOM_X - 0.24, 1.0, 0.05), Vector3(0, 0.5, -ROOM_Z / 2 + 0.085), wain, "WainN")
	_box(self, Vector3(ROOM_X - 0.24, 1.0, 0.05), Vector3(0, 0.5, ROOM_Z / 2 - 0.085), wain, "WainS")
	_box(self, Vector3(0.05, 1.0, ROOM_Z - 0.24), Vector3(-ROOM_X / 2 + 0.085, 0.5, 0), wain, "WainW")
	_box(self, Vector3(0.05, 1.0, ROOM_Z - 0.24), Vector3(ROOM_X / 2 - 0.085, 0.5, 0), wain, "WainE")
	_box(self, Vector3(ROOM_X - 0.22, 0.05, 0.07), Vector3(0, 1.02, -ROOM_Z / 2 + 0.10), rail, "RailN")
	_box(self, Vector3(ROOM_X - 0.22, 0.05, 0.07), Vector3(0, 1.02, ROOM_Z / 2 - 0.10), rail, "RailS")
	_box(self, Vector3(0.07, 0.05, ROOM_Z - 0.22), Vector3(-ROOM_X / 2 + 0.10, 1.02, 0), rail, "RailW")
	_box(self, Vector3(0.07, 0.05, ROOM_Z - 0.22), Vector3(ROOM_X / 2 - 0.10, 1.02, 0), rail, "RailE")
	# 踢脚线与顶角线
	var skirt := _tm(_tex_wood, 0.75)
	_box(self, Vector3(ROOM_X, 0.14, 0.05), Vector3(0, 0.07, -ROOM_Z / 2 + 0.03), skirt)
	_box(self, Vector3(ROOM_X, 0.14, 0.05), Vector3(0, 0.07, ROOM_Z / 2 - 0.03), skirt)
	_box(self, Vector3(0.05, 0.14, ROOM_Z), Vector3(-ROOM_X / 2 + 0.03, 0.07, 0), skirt)
	_box(self, Vector3(0.05, 0.14, ROOM_Z), Vector3(ROOM_X / 2 - 0.03, 0.07, 0), skirt)
	_box(self, Vector3(ROOM_X, 0.09, 0.09), Vector3(0, WALL_H - 0.10, -ROOM_Z / 2 + 0.06), rail)
	_box(self, Vector3(ROOM_X, 0.09, 0.09), Vector3(0, WALL_H - 0.10, ROOM_Z / 2 - 0.06), rail)
	_box(self, Vector3(0.09, 0.09, ROOM_Z), Vector3(-ROOM_X / 2 + 0.06, WALL_H - 0.10, 0), rail)
	_box(self, Vector3(0.09, 0.09, ROOM_Z), Vector3(ROOM_X / 2 - 0.06, WALL_H - 0.10, 0), rail)
	# 天花
	_box(self, Vector3(ROOM_X, 0.05, ROOM_Z), Vector3(0, WALL_H, 0), ceil_mat, "Ceiling")

# ---------------------------------------------------------------- 灯光与环境

func _build_lights() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = P["env_bg"]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = P["ambient_color"]
	env.ambient_light_energy = P["ambient_energy"]
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = P["exposure"]
	env.ssao_enabled = true
	env.ssao_intensity = P["ssao"]
	env.ssao_radius = 1.4
	env.ssil_enabled = true
	env.glow_enabled = true
	env.glow_intensity = P["glow"]
	env.glow_bloom = 0.05
	var fog_e: float = P["fog"]
	env.volumetric_fog_enabled = fog_e > 0.0
	env.volumetric_fog_density = fog_e
	env.volumetric_fog_albedo = Color(0.66, 0.62, 0.55)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# 西向月光 / 日窗方向光
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, 118, 0)
	sun.light_color = P["moon_color"]
	sun.light_energy = P["moon_energy"]
	sun.shadow_enabled = true
	add_child(sun)

	# 桌 A 吊灯（方向 B 为展陈吸顶射灯；方向 A 为台灯上方低照度吊灯，二者灯罩材质不同）
	var shade_mat := _mat(P["shade_material"], 0.5, 0.1)
	var l1 := OmniLight3D.new()
	l1.position = Vector3(-2.8, 2.40, 0.85)
	l1.light_color = P["lamp_a_color"]
	l1.light_energy = P["lamp_a_energy"] * (0.55 if bool(P["lamp_on_desk"]) else 1.0)
	l1.omni_range = 6.5
	l1.shadow_enabled = true
	add_child(l1)
	var shade_a := MeshInstance3D.new()
	var cyl_a := CylinderMesh.new()
	cyl_a.top_radius = 0.09
	cyl_a.bottom_radius = 0.24
	cyl_a.height = 0.20
	shade_a.mesh = cyl_a
	shade_a.material_override = shade_mat
	shade_a.position = Vector3(-2.8, 2.52, 0.85)
	add_child(shade_a)
	_box(self, Vector3(0.02, 0.55, 0.02), Vector3(-2.8, 2.90, 0.85), _mat(P["metal"], 0.6), "CordA")

	# 桌 B 聚光（地形是全屋最亮物体）
	var spot := SpotLight3D.new()
	spot.position = Vector3(2.6, 2.95, -0.6)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.light_color = P["spot_b_color"]
	spot.light_energy = P["spot_b_energy"]
	spot.spot_range = 6.0
	spot.spot_angle = 42.0
	spot.spot_angle_attenuation = 0.6
	spot.shadow_enabled = true
	add_child(spot)
	var shade_b := MeshInstance3D.new()
	var cyl_b := CylinderMesh.new()
	cyl_b.top_radius = 0.10
	cyl_b.bottom_radius = 0.30
	cyl_b.height = 0.16
	shade_b.mesh = cyl_b
	shade_b.material_override = shade_mat
	shade_b.position = Vector3(2.6, 3.05, -0.6)
	add_child(shade_b)

	# 全屋冷补光（低能量，只抬暗部）
	var fill := OmniLight3D.new()
	fill.position = Vector3(0, 3.05, 2.6)
	fill.light_color = P["fill_color"]
	fill.light_energy = P["fill_energy"]
	fill.omni_range = 12.0
	add_child(fill)

	# 右半区（东墙/地面）弱冷回弹：模拟西窗月光在地面墙面反射，只让档案柜/墙轮廓可读
	var bounce := OmniLight3D.new()
	bounce.position = Vector3(3.7, 0.55, -0.4)
	bounce.light_color = P.get("bounce_color", P["fill_color"])
	bounce.light_energy = float(P.get("bounce_energy", 0.0))
	bounce.omni_range = float(P.get("bounce_range", 9.0))
	bounce.shadow_enabled = false
	add_child(bounce)

	# 方向 A：桌 A 银行式台灯（黄铜底座 + 绿玻璃罩 + 暖光）
	if bool(P["lamp_on_desk"]):
		var lamp := Node3D.new()
		lamp.name = "DeskLamp"
		lamp.position = Vector3(-4.12, 0.78, 0.18)
		add_child(lamp)
		var brass := _tm(_tex_brass, 0.32, 0.8)
		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.09
		bm.bottom_radius = 0.12
		bm.height = 0.03
		base.mesh = bm
		base.material_override = brass
		base.position.y = 0.015
		lamp.add_child(base)
		_box(lamp, Vector3(0.025, 0.34, 0.025), Vector3(0, 0.19, 0), brass, "LampStem")
		_box(lamp, Vector3(0.26, 0.02, 0.02), Vector3(0.12, 0.35, 0), brass, "LampArm")
		var gshade := MeshInstance3D.new()
		var gm := CylinderMesh.new()
		gm.top_radius = 0.05
		gm.bottom_radius = 0.13
		gm.height = 0.11
		gshade.mesh = gm
		gshade.material_override = _mat(P["shade_material"], 0.25, 0.0)
		gshade.position = Vector3(0.24, 0.28, 0)
		lamp.add_child(gshade)
		var ll := OmniLight3D.new()
		ll.position = Vector3(0.24, 0.22, 0)
		ll.light_color = P["lamp_a_color"]
		ll.light_energy = P["lamp_a_energy"] * 0.34  # 台灯离纸面仅 0.2m，原能量把纸图洗成白板
		ll.omni_range = 2.8
		ll.shadow_enabled = true
		lamp.add_child(ll)

# ---------------------------------------------------------------- 西窗

func _build_window() -> void:
	var x := -ROOM_X / 2 + 0.07
	var zc := -1.55
	var w := 3.5
	var h := 2.0
	var frame := _tm(_tex_wood, 0.6)
	_box(self, Vector3(0.10, h + 0.20, 0.10), Vector3(x, 1.85, zc - w / 2), frame, "WinL")
	_box(self, Vector3(0.10, h + 0.20, 0.10), Vector3(x, 1.85, zc + w / 2), frame, "WinR")
	_box(self, Vector3(0.10, 0.10, w + 0.20), Vector3(x, 1.85 + h / 2, zc), frame, "WinT")
	_box(self, Vector3(0.10, 0.10, w + 0.20), Vector3(x, 1.85 - h / 2, zc), frame, "WinB")
	# 玻璃（自发光 = 室外天光 / 月光）
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.20, 0.24, 0.29)
	glass.emission_enabled = true
	glass.emission = P["window_emit"]
	glass.emission_energy_multiplier = 1.15
	glass.roughness = 0.12
	_box(self, Vector3(0.03, h, w), Vector3(x + 0.02, 1.85, zc), glass, "WindowGlass")
	for k in 3:
		var zz := zc - w / 2 + w * float(k + 1) / 4.0
		_box(self, Vector3(0.06, h, 0.055), Vector3(x + 0.05, 1.85, zz), frame, "MullionV")
	_box(self, Vector3(0.06, 0.05, w), Vector3(x + 0.05, 1.85, zc), frame, "MullionH")
	_box(self, Vector3(0.34, 0.07, w + 0.24), Vector3(x + 0.12, 0.86, zc), _tm(_tex_wood, 0.5), "WindowSill")
	# 冷光从窗口进入
	var wl := SpotLight3D.new()
	wl.position = Vector3(x + 0.30, 2.30, zc)
	wl.rotation_degrees = Vector3(-12, -90, 0)
	wl.light_color = P["window_color"]
	wl.light_energy = P["window_energy"]
	wl.spot_range = 10.0
	wl.spot_angle = 56.0
	wl.spot_angle_attenuation = 0.6
	wl.shadow_enabled = true
	add_child(wl)

# ---------------------------------------------------------------- 天花梁

func _build_ceiling_beams() -> void:
	var beam := _tm(_tex_wood, 0.75)
	for k in 5:
		var z := -ROOM_Z / 2 + 1.0 + k * 2.0
		_box(self, Vector3(ROOM_X, 0.16, 0.15), Vector3(0, WALL_H - 0.12, z), beam, "BeamX")
	for k in 3:
		var x := -4.2 + k * 4.2
		_box(self, Vector3(0.14, 0.12, ROOM_Z), Vector3(x, WALL_H - 0.24, 0), beam, "BeamZ")

# ---------------------------------------------------------------- 地毯

func _build_rug() -> void:
	var rug_mat := _tm(_tex_rug, 0.94)
	_box(self, Vector3(9.3, 0.012, 5.2), Vector3(0, 0.006, 0.15), rug_mat, "Rug")

# ---------------------------------------------------------------- 座椅

func _chair(pos: Vector3, yaw: float) -> void:
	var c := Node3D.new()
	c.position = pos
	c.rotation.y = yaw
	add_child(c)
	var leather := _mat(P["paper"].darkened(0.55), 0.78)
	_box(c, Vector3(0.52, 0.07, 0.50), Vector3(0, 0.46, 0), leather, "Seat")
	_box(c, Vector3(0.52, 0.62, 0.07), Vector3(0, 0.78, 0.24), leather, "Back")
	_box(c, Vector3(0.46, 0.05, 0.05), Vector3(0, 1.10, 0.25), _tm(_tex_wood, 0.55), "BackRail")
	for off in [Vector3(-0.22, 0, -0.20), Vector3(0.22, 0, -0.20), Vector3(-0.22, 0, 0.20), Vector3(0.22, 0, 0.20)]:
		_box(c, Vector3(0.055, 0.46, 0.055), off + Vector3(0, 0.23, 0), _tm(_tex_wood, 0.6))

func _build_seating() -> void:
	_chair(Vector3(-2.8, 0, 2.30), 0.0)
	_chair(Vector3(2.6, 0, 1.30), 0.0)
	_chair(Vector3(-5.35, 0, 0.85), deg_to_rad(78.0))

# ---------------------------------------------------------------- 地图柜

func _build_map_cabinet() -> void:
	var cab := Node3D.new()
	cab.name = "MapCabinet"
	cab.position = Vector3(ROOM_X / 2 - 0.42, 0, -2.85)
	add_child(cab)
	var wood := _tm(_tex_wood, 0.58)
	var brass := _tm(_tex_brass, 0.3, 0.8)
	_box(cab, Vector3(0.52, 1.10, 1.78), Vector3(0, 0.55, 0), wood, "CabinetBody")
	_box(cab, Vector3(0.56, 0.04, 1.84), Vector3(0, 1.12, 0), _tm(_tex_wood, 0.5), "CabinetTop")
	for k in 6:
		var y := 0.18 + k * 0.155
		_box(cab, Vector3(0.035, 0.125, 1.62), Vector3(-0.27, y, 0), wood, "Drawer")
		_box(cab, Vector3(0.02, 0.018, 0.16), Vector3(-0.295, y, 0), brass, "Handle")

# ---------------------------------------------------------------- 墙面图框

func _frame_map(pos: Vector3, size: Vector2, caption: String, relief: Texture2D) -> void:
	var f := Node3D.new()
	f.position = pos
	add_child(f)
	_box(f, Vector3(size.x + 0.10, size.y + 0.10, 0.05), Vector3(0, 0, 0), _tm(_tex_wood, 0.55), "Frame")
	_box(f, Vector3(size.x, size.y, 0.02), Vector3(0, 0, 0.035), _tm(_tex_paper, 0.95), "Paper")
	var panel := QuadMesh.new()
	var image_height := minf(size.y - 0.24, (size.x - 0.10) / relief.get_size().aspect())
	panel.size = Vector2(image_height * relief.get_size().aspect(), image_height)
	var ink := StandardMaterial3D.new()
	ink.albedo_texture = relief
	ink.roughness = 1.0
	panel.material = ink
	var print_mesh := MeshInstance3D.new()
	print_mesh.mesh = panel
	print_mesh.position = Vector3(0, 0.075, 0.052)
	f.add_child(print_mesh)
	if caption != "":
		var l := Label3D.new()
		l.text = caption
		if Fonts.get_font() != null:
			l.font = Fonts.get_font()
		l.font_size = 42
		l.pixel_size = 0.00125
		l.modulate = P["ink_color"] if P.has("ink_color") else Color(0.30, 0.24, 0.16)
		l.position = Vector3(0, -size.y / 2 + 0.09, 0.05)
		f.add_child(l)

func _build_wall_frames() -> void:
	_frame_map(Vector3(3.45, 2.10, -ROOM_Z / 2 + 0.08), Vector2(1.45, 0.95), "川黔滇交界 · 地形晕渲", preload("res://data/terrain_real/hillshade/global_relief.jpg"))
	_frame_map(Vector3(-4.95, 2.10, -ROOM_Z / 2 + 0.08), Vector2(1.25, 0.82), "遵义—苟坝 · 局部地形", preload("res://data/terrain_real/hillshade/zg_relief.jpg"))
	# 挂钟
	var clock := Node3D.new()
	clock.position = Vector3(4.55, 2.62, -ROOM_Z / 2 + 0.09)
	add_child(clock)
	var rim := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.20
	cm.bottom_radius = 0.20
	cm.height = 0.04
	rim.mesh = cm
	rim.rotation.x = PI / 2
	rim.material_override = _tm(_tex_wood, 0.45)
	clock.add_child(rim)
	var face := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.17
	fm.bottom_radius = 0.17
	fm.height = 0.045
	face.mesh = fm
	face.material_override = _tm(_tex_paper, 0.9)
	clock.add_child(face)
	_box(clock, Vector3(0.012, 0.12, 0.01), Vector3(0, 0.05, 0.03), _mat(P["ink_color"] if P.has("ink_color") else Color(0.12, 0.10, 0.08), 0.6), "HandH")
	_box(clock, Vector3(0.008, 0.15, 0.01), Vector3(0.05, 0.02, 0.03), _mat(P["ink_color"] if P.has("ink_color") else Color(0.12, 0.10, 0.08), 0.6), "HandM")

# ---------------------------------------------------------------- 档案工作台（桌 A）

func _build_workbench() -> void:
	var desk := Node3D.new()
	desk.name = "Workbench"
	desk.position = Vector3(-2.8, 0, 0.8)
	add_child(desk)
	# 台面 3.6 x 0.06 x 1.9，面高 0.78
	_box(desk, Vector3(3.6, 0.06, 1.9), Vector3(0, 0.75, 0), _tm(_tex_wood, 0.45, 0.0, Vector2(2.0, 1.2)), "DeskTop")
	_box(desk, Vector3(3.4, 0.10, 1.7), Vector3(0, 0.66, 0), _tm(_tex_wood, 0.6), "DeskApron")
	for off in [Vector3(-1.62, 0, -0.78), Vector3(1.62, 0, -0.78), Vector3(-1.62, 0, 0.78), Vector3(1.62, 0, 0.78)]:
		_box(desk, Vector3(0.10, 0.66, 0.10), off + Vector3(0, 0.33, 0), _tm(_tex_wood, 0.6))
	# 桌面文具：放大镜架（黄铜 + 玻璃）
	var brass := _tm(_tex_brass, 0.32, 0.8)
	var stand := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.055
	cyl.bottom_radius = 0.07
	cyl.height = 0.05
	stand.mesh = cyl
	stand.material_override = brass
	stand.position = Vector3(-1.35, 0.805, -0.55)
	desk.add_child(stand)
	var lens := CylinderMesh.new()
	lens.top_radius = 0.10
	lens.bottom_radius = 0.10
	lens.height = 0.012
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.75, 0.82, 0.85, 0.35)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.roughness = 0.05
	var glass := MeshInstance3D.new()
	glass.mesh = lens
	glass.material_override = glass_mat
	glass.position = Vector3(-1.35, 0.835, -0.55)
	desk.add_child(glass)

# ---------------------------------------------------------------- 地形展示台（桌 B 本体；内嵌沙盘托盘归地形方向）

func _build_display_table() -> void:
	var tbl := Node3D.new()
	tbl.name = "DisplayTable"
	tbl.position = Vector3(2.6, 0, -0.6)
	add_child(tbl)
	_box(tbl, Vector3(3.8, 0.07, 2.6), Vector3(0, 0.915, 0), _tm(_tex_wood, 0.5, 0.0, Vector2(2.0, 1.4)), "TableTop")
	_box(tbl, Vector3(3.0, 0.012, 2.1), Vector3(0, 0.956, 0), _mat(P["paper"].darkened(0.72), 0.7), "TableInset")
	for off in [Vector3(-1.75, 0, -1.15), Vector3(1.75, 0, -1.15), Vector3(-1.75, 0, 1.15), Vector3(1.75, 0, 1.15)]:
		_box(tbl, Vector3(0.12, 0.92, 0.12), off + Vector3(0, 0.46, 0), _tm(_tex_wood, 0.65))
	# 边缘黄铜包角（低粗糙度，折叠态也有微弱高光）
	var brass := _tm(_tex_brass, 0.22, 0.85)
	for off in [Vector3(-1.87, 0, -1.27), Vector3(1.87, 0, -1.27), Vector3(-1.87, 0, 1.27), Vector3(1.87, 0, 1.27)]:
		_box(tbl, Vector3(0.16, 0.03, 0.16), off + Vector3(0, 0.955, 0), brass)

# ---------------------------------------------------------------- 证据托盘

func _build_evidence_tray() -> void:
	var tray := Node3D.new()
	tray.name = "EvidenceTray"
	tray.position = Vector3(5.55, 0, 2.15)
	add_child(tray)
	_box(tray, Vector3(0.72, 0.86, 0.52), Vector3(0, 0.43, 0), _tm(_tex_wood, 0.65), "TrayStand")
	_box(tray, Vector3(0.80, 0.04, 0.60), Vector3(0, 0.88, 0), _tm(_tex_wood, 0.5), "TrayStandTop")
	var tray_mat := _tm(_tex_wood, 0.55)
	_box(tray, Vector3(0.62, 0.045, 0.45), Vector3(0, 0.99, 0), tray_mat, "TrayBase")
	_box(tray, Vector3(0.62, 0.05, 0.03), Vector3(0, 1.02, -0.21), tray_mat)
	_box(tray, Vector3(0.62, 0.05, 0.03), Vector3(0, 1.02, 0.21), tray_mat)
	_box(tray, Vector3(0.03, 0.05, 0.45), Vector3(-0.295, 1.02, 0), tray_mat)
	_box(tray, Vector3(0.03, 0.05, 0.45), Vector3(0.295, 1.02, 0), tray_mat)
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(-0.175, 1.026, 0.01), _tm(_tex_paper, 0.95))
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(0.0, 1.026, -0.01), _tm(_tex_paper, 0.95))
	_box(tray, Vector3(0.17, 0.02, 0.34), Vector3(0.175, 1.026, 0.02), _tm(_tex_paper, 0.95))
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
	var tag := Label3D.new()
	tag.text = "证据分类"
	tag.font_size = 40
	tag.pixel_size = 0.0022
	tag.modulate = Color(0.9, 0.85, 0.7)
	tag.position = Vector3(0, 1.16, 0)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tray.add_child(tag)

# ---------------------------------------------------------------- 复盘屏

func _build_review_kiosk() -> void:
	var kiosk := Node3D.new()
	kiosk.name = "ReviewKiosk"
	kiosk.position = Vector3(5.3, 0, 1.6)
	kiosk.rotation.y = deg_to_rad(-52)
	add_child(kiosk)
	var frame_mat := _tm(_tex_wood, 0.55)
	var screen_mat := _mat(P["ink_color"] if P.has("ink_color") else Color(0.10, 0.12, 0.13), 0.35, 0.2)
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

# ---------------------------------------------------------------- 资料架

func _build_shelves() -> void:
	var shelf := Node3D.new()
	shelf.name = "Shelves"
	shelf.position = Vector3(-ROOM_X / 2 + 0.35, 0, -0.5)
	add_child(shelf)
	var wood := _tm(_tex_wood, 0.65)
	var box_mats := [
		_tm(_tex_paper, 0.9),
		_tm(_tex_paper, 0.9),
		_tm(_tex_paper, 0.9),
		_tm(_tex_paper, 0.9),
	]
	for level in 3:
		var y := 0.9 + level * 0.55
		_box(shelf, Vector3(0.5, 0.04, 2.6), Vector3(0, y, 0), wood)
		for k in 5:
			var bm: StandardMaterial3D = box_mats[(level + k) % box_mats.size()]
			var bw := 0.30 if (k % 3) != 1 else 0.38
			# 档案盒做轻微色差
			var mm := bm.duplicate()
			mm.albedo_color = Color(0.8 + 0.08 * sin(float(level * 3 + k)), 0.78, 0.7)
			_box(shelf, Vector3(bw, 0.34, 0.24),
				Vector3(0.02, y + 0.19, -1.0 + k * 0.5),
				mm)
	_box(shelf, Vector3(0.04, 2.2, 2.6), Vector3(-0.24, 1.7, 0), wood)

# ---------------------------------------------------------------- 阅读区落地灯（新增锚点对象）

func _build_reading_lamp() -> void:
	var lamp := Node3D.new()
	lamp.name = "ReadingLamp"
	lamp.position = Vector3(-6.25, 0, 1.55)
	add_child(lamp)
	var brass := _tm(_tex_brass, 0.35, 0.7)
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.13
	bm.bottom_radius = 0.16
	bm.height = 0.03
	base.mesh = bm
	base.material_override = brass
	base.position.y = 0.015
	lamp.add_child(base)
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.018
	pm.bottom_radius = 0.018
	pm.height = 1.55
	pole.mesh = pm
	pole.material_override = brass
	pole.position.y = 0.78
	lamp.add_child(pole)
	var shade := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.09
	sm.bottom_radius = 0.20
	sm.height = 0.18
	shade.mesh = sm
	shade.material_override = _mat(P["shade_material"], 0.5)
	shade.position.y = 1.62
	lamp.add_child(shade)
	var ll := OmniLight3D.new()
	ll.position.y = 1.55
	ll.light_color = P["lamp_a_color"]
	ll.light_energy = 1.0 if art_direction == "A" else 0.5
	ll.omni_range = 4.0
	ll.shadow_enabled = true
	lamp.add_child(ll)

# ---------------------------------------------------------------- 门楣铭牌

func _build_title_plaque() -> void:
	var plaque := Node3D.new()
	plaque.name = "TitlePlaque"
	plaque.position = Vector3(0, 2.35, -ROOM_Z / 2 + 0.10)
	add_child(plaque)
	_box(plaque, Vector3(2.6, 0.5, 0.05), Vector3(0, 0, 0), _tm(_tex_wood, 0.55))
	var ink: Color = P["ink_color"] if P.has("ink_color") else Color(0.92, 0.87, 0.76)
	var t1 := Label3D.new()
	t1.text = "折叠的山河"
	if Fonts.get_font() != null:
		t1.font = Fonts.get_font()
	t1.font_size = 88
	t1.pixel_size = 0.0022
	t1.modulate = ink
	t1.position = Vector3(0, 0.07, 0.03)
	plaque.add_child(t1)
	var t2 := Label3D.new()
	t2.text = "四渡赤水 · 历史研究室 ｜ 1935"
	if Fonts.get_font() != null:
		t2.font = Fonts.get_font()
	t2.font_size = 30
	t2.pixel_size = 0.0022
	t2.modulate = ink.darkened(0.35)
	t2.position = Vector3(0, -0.12, 0.03)
	plaque.add_child(t2)

# ---------------------------------------------------------------- 锚点

func _build_anchors() -> void:
	desk_anchor = _marker("DeskMapAnchor", Vector3(-2.9, 0.782, 0.5))
	terrain_anchor = _marker("TerrainAnchor", Vector3(2.6, 0.958, -0.6))
	spawn_anchor = _marker("SpawnAnchor", Vector3(0, 0, 3.2))
	result_board_anchor = _marker("ResultBoardAnchor", Vector3(ROOM_X / 2 - 0.12, 1.75, -0.8))
	result_board_anchor.rotation.y = -PI / 2
	timeline_anchor = _marker("TimelineAnchor", Vector3(-2.8, 1.95, -ROOM_Z / 2 + 0.10))
	review_anchor = _marker("ReviewAnchor", kiosk_screen_world_pos())
	lamp_anchor = _marker("LampAnchor", Vector3(-4.12, 0.78, 0.18))
	reading_anchor = _marker("ReadingAnchor", Vector3(-6.25, 0.0, 1.55))
	window_anchor = _marker("WindowAnchor", Vector3(-6.9, 1.85, -1.55))
	cabinet_anchor = _marker("CabinetAnchor", Vector3(6.58, 1.12, -2.85))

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

# ---------------------------------------------------------------- V19 艺术对比截图（纯本文件内行为）

func _run_artshots(dir: String) -> void:
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(dir)
	# 等待桌面相机就绪
	var cam: Camera3D = null
	for i in 1200:
		await get_tree().process_frame
		cam = get_viewport().get_camera_3d()
		if cam != null:
			break
	if cam == null:
		return
	# 隐藏全部 HUD 画布层，只留世界
	_hide_canvas_layers(get_tree().root)
	cam.fov = 76.0
	var viewer := _find_node_of_type(get_tree().root, "TerrainViewer")

	# --- 折叠态（纸图未展开）三机位 ---
	var folded := [
		{"p": Vector3(-0.25, 1.76, 3.30), "l": Vector3(0.0, 0.90, -0.60), "n": "01_default"},
		{"p": Vector3(-2.45, 1.32, 1.72), "l": Vector3(-2.9, 0.80, 0.55), "n": "02_deskA"},
		{"p": Vector3(0.95, 1.50, 2.05), "l": Vector3(2.6, 0.98, -0.60), "n": "03_deskB_folded"},
	]
	for s in folded:
		cam.global_position = s["p"]
		cam.look_at(s["l"], Vector3.UP)
		for f in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := "%s/%s_%s.png" % [dir, art_direction.to_lower(), s["n"]]
		get_viewport().get_texture().get_image().save_png(path)
		print("[ARTSHOT] ", path)

	# --- 展开桌 B 地形后补一张展开态 ---
	if viewer != null and viewer.has_method("apply_teaching_state"):
		viewer.call("apply_teaching_state", {
			"chapter_id": "N4_gouba", "time_sort": 10.2, "focus_location": "dagu_xinchang",
			"map_scope": "event", "map_mode": "terrain_3d", "scene_mode": "research_room",
			"fast": true, "layers": ["terrain", "red_ops", "kmt_ops", "battle_sites"]})
		for i in 2400:
			await get_tree().process_frame
			if bool(viewer.call("is_interactive")):
				break
		cam.global_position = Vector3(0.95, 1.50, 2.05)
		cam.look_at(Vector3(2.6, 0.98, -0.60), Vector3.UP)
		for f in 18:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var upath := "%s/%s_%s.png" % [dir, art_direction.to_lower(), "04_deskB_unfolded"]
		get_viewport().get_texture().get_image().save_png(upath)
		print("[ARTSHOT] ", upath)
	get_tree().quit(0)

func _hide_canvas_layers(n: Node) -> void:
	for c in n.get_children():
		if c is CanvasLayer:
			c.visible = false
		_hide_canvas_layers(c)

func _find_node_of_type(root: Node, cls: String) -> Node:
	if root.get_class() == cls:
		return root
	var scr: Variant = root.get_script()
	if scr is GDScript:
		var snake := cls.to_snake_case()
		if String(scr.resource_path).ends_with(snake + ".gd"):
			return root
	for c in root.get_children():
		var r := _find_node_of_type(c, cls)
		if r != null:
			return r
	return null
