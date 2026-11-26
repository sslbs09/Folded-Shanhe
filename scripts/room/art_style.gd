class_name ArtStyle
extends Object
## ArtStyle —— 研究室「参数化表现层」：方向调色板 + 程序化 PBR 纹理。
##
## 两个方向共用同一套房间几何与锚点，只换：颜色 / 纹理 / 灯光能量与色温 / 环境光与雾。
##   A = 夜里的山河档案室（深胡桃木、手工纸、氧化黄铜、墨绿灰泥墙，低照度）
##   B = 博物馆展陈阅览室（暖灰岩墙、白橡木、钢铜、米白纸，高照度展陈光）
##
## 全部纹理由 GDScript 程序化生成（FastNoiseLite + 逐像素 Image），无外部贴图。

# ---------------------------------------------------------------- 调色板

static func palette(direction: String) -> Dictionary:
	if direction == "B":
		return {
			"dir": "B",
			"wall": Color(0.70, 0.66, 0.58),      # 暖灰岩墙（博物馆）
			"wall_rough": 0.95,
			"wood_dark": Color(0.38, 0.29, 0.20),  # 木作/护墙板
			"wood_top": Color(0.56, 0.45, 0.32),  # 白橡木桌面
			"floor": Color(0.46, 0.37, 0.27),
			"paper": Color(0.92, 0.89, 0.82),
			"brass": Color(0.55, 0.44, 0.28),     # 拉丝青铜
			"metal": Color(0.42, 0.42, 0.44),     # 展陈钢件
			"rug": Color(0.28, 0.32, 0.38),       # 灰蓝地毯
			"rug_border": Color(0.16, 0.18, 0.22),
			"ceiling": Color(0.62, 0.60, 0.55),   # 亮天花
			# 环境
			"env_bg": Color(0.55, 0.60, 0.68),
			"ambient_color": Color(0.85, 0.82, 0.74),
			"ambient_energy": 0.62,
			"exposure": 1.05,
			"ssao": 0.55,
			"fog": 0.0,
			"glow": 0.10,
			# 灯光
			"moon_color": Color(0.82, 0.88, 1.0),
			"moon_energy": 0.55,
			"lamp_a_color": Color(1.0, 0.93, 0.78),
			"lamp_a_energy": 1.5,
			"spot_b_color": Color(1.0, 0.97, 0.90),
			"spot_b_energy": 3.2,
			"window_color": Color(0.72, 0.82, 1.0),
			"window_emit": Color(0.55, 0.66, 0.85),
			"window_energy": 1.6,
			"fill_color": Color(0.80, 0.82, 0.88),
			"fill_energy": 0.7,
			"bounce_color": Color(0.55, 0.62, 0.78),
			"bounce_energy": 0.0,
			"bounce_range": 9.0,
			"shade_material": Color(0.30, 0.32, 0.30),  # 展陈射灯白漆灯罩
			"ink_color": Color(0.18, 0.14, 0.10),  # 浅色牌匾上的深色字
			"lamp_on_desk": false,
		}
	# A = 夜里的山河档案室
	return {
		"dir": "A",
		"wall": Color(0.155, 0.185, 0.165),     # 墨绿灰泥
		"wall_rough": 0.97,
		"wood_dark": Color(0.135, 0.085, 0.050),  # 深胡桃木
		"wood_top": Color(0.24, 0.155, 0.085),
		"floor": Color(0.155, 0.095, 0.052),
		"paper": Color(0.85, 0.78, 0.62),
		"brass": Color(0.40, 0.31, 0.15),        # 氧化黄铜
		"metal": Color(0.20, 0.19, 0.17),
		"rug": Color(0.20, 0.07, 0.055),        # 赭红地毯
		"rug_border": Color(0.10, 0.06, 0.045),
		"ceiling": Color(0.10, 0.095, 0.085),
		# 环境：冷色月夜环境底，暗部保留细节不死黑
		"env_bg": Color(0.05, 0.07, 0.11),
		"ambient_color": Color(0.42, 0.50, 0.62),
		"ambient_energy": 0.40,
		"exposure": 1.25,
		"ssao": 1.35,
		"fog": 0.007,
		"glow": 0.20,
		# 灯光
		"moon_color": Color(0.55, 0.68, 0.95),
		"moon_energy": 0.45,
		"lamp_a_color": Color(1.0, 0.80, 0.50),  # 台灯暖钨丝
		"lamp_a_energy": 2.2,
		"spot_b_color": Color(1.0, 0.94, 0.82),   # 地形聚光（全屋最亮）
		"spot_b_energy": 5.0,
		"window_color": Color(0.55, 0.68, 0.92),
		"window_emit": Color(0.30, 0.45, 0.75),
		"window_energy": 2.0,
		"fill_color": Color(0.55, 0.62, 0.78),
		"fill_energy": 0.35,
		# 右半区弱冷回弹：西窗月光在地面/墙面反射，只抬暗部轮廓，不提亮
		"bounce_color": Color(0.42, 0.52, 0.72),
		"bounce_energy": 0.22,
		"bounce_range": 9.0,
		"shade_material": Color(0.10, 0.22, 0.15),  # 银行灯绿玻璃灯罩
		"ink_color": Color(0.92, 0.87, 0.76),  # 深色牌匾上的暖亮字
		"lamp_on_desk": true,
	}

# ---------------------------------------------------------------- 程序化纹理

static func _noise(seed: int, freq: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = freq
	# 分形参数使用引擎默认（FBM 3 octaves），跨版本最稳。
	return n

## 木纹：沿一个方向拉伸的噪声条纹 + 细毛孔
static func make_wood(c: Color, seed: int) -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var n := _noise(seed, 0.04)
	var pore := _noise(seed + 7, 0.35)
	for y in sz:
		for x in sz:
			var grain := n.get_noise_2d(x * 0.06, y * 0.012)
			var fine := pore.get_noise_2d(x * 0.30, y * 0.10)
			var shade := 1.0 + grain * 0.28 + fine * 0.06
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade, c.b * shade))
	return ImageTexture.create_from_image(img)

## 灰泥：斑驳颗粒 + 极淡色渍
static func make_plaster(c: Color, seed: int) -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var n := _noise(seed, 0.08)
	var grit := _noise(seed + 3, 0.5)
	for y in sz:
		for x in sz:
			var blotch := n.get_noise_2d(x * 0.02, y * 0.02)
			var g := grit.get_noise_2d(x * 0.3, y * 0.3)
			var shade := 1.0 + blotch * 0.10 + g * 0.05
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade, c.b * shade))
	return ImageTexture.create_from_image(img)

## 手工纸：纤维短纹 + 边角泛黄
static func make_paper(c: Color, seed: int) -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var n := _noise(seed, 0.12)
	for y in sz:
		for x in sz:
			var fiber: float = n.get_noise_2d(x * 0.25, y * 0.05)
			var dx: float = abs(float(x) / sz - 0.5)
			var dy: float = abs(float(y) / sz - 0.5)
			var edge: float = maxf(dx, dy) * 2.0  # 0 中心 → 1 角
			var shade: float = 1.0 + fiber * 0.05 - edge * 0.12
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade, c.b * shade))
	return ImageTexture.create_from_image(img)

## 氧化黄铜：纵向拉丝 + 暗斑
static func make_brass(c: Color, seed: int) -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var n := _noise(seed, 0.06)
	var spot := _noise(seed + 11, 0.25)
	for y in sz:
		for x in sz:
			var brush: float = n.get_noise_2d(x * 0.30, y * 0.015)
			var ox: float = maxf(0.0, spot.get_noise_2d(x * 0.05, y * 0.05))
			var shade: float = 1.0 + brush * 0.10 - ox * 0.25
			img.set_pixel(x, y, Color(c.r * shade, c.g * shade * (1.0 - ox * 0.1), c.b * shade))
	return ImageTexture.create_from_image(img)

## 地毯：编织杂色 + 双色边带
static func make_rug(c: Color, border: Color, seed: int) -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var n := _noise(seed, 0.4)
	for y in sz:
		for x in sz:
			var weave: float = n.get_noise_2d(x * 0.5, y * 0.5)
			var fx: float = float(x) / sz
			var fy: float = float(y) / sz
			var edge: float = 1.0 - smoothstep(0.0, 0.10, minf(minf(fx, 1.0 - fx), minf(fy, 1.0 - fy)))
			var col: Color = c.lerp(border, edge)
			var shade: float = 1.0 + weave * 0.10
			img.set_pixel(x, y, Color(col.r * shade, col.g * shade, col.b * shade))
	return ImageTexture.create_from_image(img)
