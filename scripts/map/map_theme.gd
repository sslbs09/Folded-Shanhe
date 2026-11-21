extends RefCounted
class_name MapTheme
## V08-M §6：两套可运行的视觉配置（不是静态概念图——同一地图的两套实际渲染参数）。
## A「军事档案沙盘」：深色地形、暖钨丝灯低角度、纸质档案 UI、硃砂路线。
## B「立体山河装置」：近黑空间、强烈明暗、冷灰山体、留白构图、电影感镜头。

const THEMES := {
	"archive": {
		"label": "军事档案沙盘",
		"bg": Color(0.055, 0.055, 0.065),
		"ambient_color": Color(0.42, 0.40, 0.36),
		"ambient_energy": 0.85,
		"key_color": Color(1.0, 0.88, 0.70),
		"key_energy": 1.35,
		"key_rot": Vector3(-38.0, 142.0, 0.0),   # 低角度西北光，长阴影
		"light_rot_deg": -38.0,
		"terrain_tint": Color(1.02, 0.96, 0.86), # 纸灰暖调
		"river_color": Color(0.30, 0.55, 0.60),
		"river_energy": 0.55,
		"route_color": Color(0.82, 0.23, 0.16),  # 硃砂
		"route_energy": 0.9,
		"marker_color": Color(0.85, 0.62, 0.18),
		"label_color": Color(0.93, 0.88, 0.76),
		"panel_bg": Color(0.115, 0.105, 0.09),
		"panel_border": Color(0.42, 0.35, 0.24),
		"text_color": Color(0.87, 0.81, 0.68),
		"accent": Color(0.82, 0.23, 0.16),
		"camera_dist": 46.0, "camera_pitch": 0.98, "camera_yaw": 2.35,
	},
	"installation": {
		"label": "立体山河装置",
		"bg": Color(0.028, 0.03, 0.038),
		"ambient_color": Color(0.30, 0.34, 0.42),
		"ambient_energy": 0.55,
		"key_color": Color(0.98, 0.94, 0.88),
		"key_energy": 1.7,
		"key_rot": Vector3(-62.0, 118.0, 0.0),   # 高角度冷光，强调山体明暗
		"light_rot_deg": -62.0,
		"terrain_tint": Color(0.88, 0.92, 1.0),  # 冷灰蓝
		"river_color": Color(0.20, 0.45, 0.52),
		"river_energy": 0.8,
		"route_color": Color(1.0, 0.72, 0.25),   # 亮琥珀
		"route_energy": 1.2,
		"marker_color": Color(0.95, 0.78, 0.35),
		"label_color": Color(0.88, 0.90, 0.94),
		"panel_bg": Color(0.06, 0.065, 0.075),
		"panel_border": Color(0.25, 0.28, 0.33),
		"text_color": Color(0.80, 0.84, 0.90),
		"accent": Color(1.0, 0.72, 0.25),
		"camera_dist": 34.0, "camera_pitch": 0.72, "camera_yaw": 2.05,
	},
}
