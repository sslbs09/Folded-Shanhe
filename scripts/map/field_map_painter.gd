class_name FieldMapPainter
extends Control
## V17：桌 A 的二维历史战役地图（真实地理数据驱动）。
##
## 底图 = 预生成 DEM 山体阴影（与教师网页同一份 JPEG）；
## 叠加 = V09 地点、V09 行动、带时间门控的示意路线、赤水河、交战标记。
## 不是卫星影像，不新造路线；路线一律标注“示意”，点位精度写入图注。

## 讲座样片 / 三屏平面板同一套画法：米色平底、细蓝河道、红色粗实线（带箭头）+
## 红底白字圆角标签写“一渡…”、蓝虚线+蓝底白字标签写敌军兵线、深墨描边地名、
## 会议地点画小房子图标、左下角图例、右上指北针。全部章节同一张图，不再按阶段隐藏路线。
const PAPER := Color(0.953, 0.933, 0.886)
const PAPER_LIGHT := Color(0.985, 0.972, 0.940)
const INK := Color(0.118, 0.145, 0.196)
const INK_SOFT := Color(0.365, 0.315, 0.245)
const RED := Color(0.741, 0.208, 0.145)
const RED_DEEP := Color(0.612, 0.153, 0.110)
const BLUE := Color(0.169, 0.396, 0.647)
const RIVER := Color(0.541, 0.722, 0.855)
const GOLD := Color(0.690, 0.505, 0.160)

const PLAN_ROUTE_CHIP := {
	"C1": "一渡 · 1/29",
	"C2": "二渡 · 2/18—21",
	"C3": "三渡 · 3/16—17",
	"C4": "四渡 · 3/21—22",
}
const PLAN_ROUTE_ANCHOR := {"C1": "tucheng", "C2": "taipingdu", "C3": "maotai", "C4": "erlangtan"}
## 标签左上角相对锚点的像素偏移（1400×972 页面上调好的位置）。
const PLAN_ROUTE_OFFSET := {
	"C1": Vector2(-200, -66),
	"C2": Vector2(-242, -53),
	"C3": Vector2(60, 25),
	"C4": Vector2(32, 53),
}
const PLAN_ROUTE_TITLE_AT := [106.52, 28.32]
const PLAN_ROUTE_TITLE_OFFSET := Vector2(-50, -56)
## 会议地点：小房子图标 + 会议名。
const PLAN_MEETING := {
	"zunyi_site": "遵义会议",
	"gouba": "苟坝会议",
	"zhaxi": "扎西会议",
}
const PLAN_PLACE_NAME := {
	"gouba": "苟坝",
	"zunyi_site": "遵义",
	"dagu_xinchang": "打鼓新场",
	"lubanchang": "鲁班场",
	"tanchang": "坛厂",
	"pingzheng_ganxi": "平正·干溪",
	"maotai": "茅台",
	"tucheng": "土城",
	"erlangtan": "二郎滩",
	"taipingdu": "太平渡",
	"jiuxikou": "九溪口",
	"zhaxi": "扎西",
	"wujiang_crossings": "乌江渡口",
}
const PLAN_FERRIES := ["tucheng", "taipingdu", "erlangtan", "jiuxikou", "maotai", "wujiang_crossings"]
const PLAN_ENEMY_CHIP := {
	"K2": "滇军鲁旅 → 新场（示意）",
	"K3": "中央军十三师 → 鲁班场（示意）",
}
const PLAN_ENEMY_OFFSET := {
	"K2": Vector2(-24, 12),
	"K3": Vector2(94, -87),
}
## 敌军外围兵力部署（全面示意）：战役图默认页常显，蓝虚线箭头从四面压向赤水河—
## 遵义一带。只表示 1935 年 1—3 月国民党军各部的方向/驻守要点，不是逐日 GPS；
## 每条都标“示意”，与红方四渡实线、预演节拍里可考的 K1/K2/K3 区分。
## chip：标签左上角相对折线中点（锚点）的像素偏移（按 1600×1200 页面调）。
const PLAN_ENEMY_SITUATION := [
	{
		"pts": [[105.18, 28.86], [105.45, 28.66], [105.72, 28.46], [105.86, 28.36]],
		"label": "川军·长江南岸堵截（示意）",
		"chip": Vector2(-260, -92)
	},
	{
		"pts": [[106.46, 28.88], [106.28, 28.66], [106.12, 28.46], [106.05, 28.38]],
		"label": "川军郭勋祺部·尾追（示意）",
		"chip": Vector2(150, -100)
	},
	{
		"pts": [[107.90, 27.68], [107.62, 27.73], [107.30, 27.77]],
		"label": "中央军吴奇伟纵队·追击（示意）",
		"chip": Vector2(-250, -148)
	},
	{
		"pts": [[107.92, 27.28], [107.68, 27.34], [107.46, 27.40]],
		"label": "湘军何键部·东线防堵（示意）",
		"chip": Vector2(-120, -100)
	},
	{
		"pts": [[104.98, 27.10], [105.36, 27.20], [105.74, 27.32], [106.08, 27.42]],
		"label": "滇军孙渡纵队·安龚两旅（示意）",
		"chip": Vector2(50, 82)
	},
	{
		"pts": [[106.62, 28.07], [106.34, 28.105], [106.06, 28.135], [105.86, 28.16]],
		"label": "敌主力·西压川南（示意）",
		"chip": Vector2(-250, 64)
	},
]
## 敌军驻军/碉堡要点（蓝方框+外圈，与预演同一套符号）。
const PLAN_ENEMY_GARRISON := [
	{
		"at": [106.3108, 27.7247],
		"label": "周浑元纵队·碉堡固守（示意）",
		"chip": Vector2(-400, 37)
	},
	{
		"at": [106.2167, 27.4625],
		"label": "黔军王家烈部·驻新场（示意）",
		"chip": Vector2(-262, -32)
	},
	{
		"at": [106.90, 27.26],
		"label": "黔军·乌江防线（示意）",
		"chip": Vector2(-30, 34)
	},
]
const PLAN_RIVER_LABEL_AT := [105.976, 27.756]
## 今省界示意（由 tools/map/extract_provinces.py 从省界 GeoJSON 裁出）
const PROVINCES_PATH := "res://data/prototype/provinces_plan.json"
const PROV_LINE := Color(0.47, 0.40, 0.31, 0.55)
const PROV_TEXT := Color(0.44, 0.37, 0.28, 0.62)
## 省名大字的位置（覆盖 JSON 里自动算的 label_at，避开比例尺与图框）
const PROV_LABEL_OVERRIDE := {
	"四川": [105.12, 28.80],
	"重庆": [106.70, 28.86],
	"贵州": [107.30, 27.30],
	"云南": [104.45, 27.42],
}
var _provinces_cache: Array = []
var _provinces_loaded := false

## 双方兵线预演：不是“补一条敌军箭头”，而是把“敌情—我情—选择”按
## 可考的 March 10—17 节点串起来。敌军位置来自 ops_v09 的 K1/K2/K3，
## 路线一律虚线；没有逐日档案的地方用“态势示意”箭头，不伪装成 GPS 轨迹。
const ENEMY_BEATS := [
	{
		"id": "B0",
		"label": "① 苟坝",
		"date": "3月10—12日",
		"title": "为什么取消进攻打鼓新场",
		"plain": "新场看似好打，其实敌人正越聚越多；先取消进攻，才不会被合围。",
		"coach": "先看蓝虚线——敌军正往新场集中；再看红箭头——红军停在苟坝，没有发起进攻。",
		"bbox": [105.88, 27.36, 106.66, 28.03],
		"time": 11.2,
		"enemy_actions": ["K1", "K2"],
		"enemy_routes": ["K2"],
		"enemy_labels": {"K1": "敌周浑元·碉堡", "K2": "敌黔军·新场"},
		"enemy_route_labels": {"K2": "滇军鲁旅→新场（示意）"},
		"red_actions": ["O2"],
		"red_routes": [],
		"red_labels": {"O2": "红军主力·苟坝"},
		"red_route_labels": {},
		"campaign_routes": [],
		"rejected": {
			"points": [[106.5649, 27.6524], [106.50, 27.58], [106.42, 27.51], [106.2167, 27.4625]],
			"label": "原计划：攻新场（3/11 取消）"
		},
		"intent_arrows": [],
		"why": {
			"enemy": "周浑元纵队在鲁班场—坛厂筑碉固守；黔军驻打鼓新场；滇军鲁旅12日可到新场，安龚两旅跟进。",
			"red": "红军主力12日才能赶到；四周还有周、吴两纵队和孙渡4个旅。攻新场，容易撞上以逸待劳的黔军，再被侧击合围。",
			"choice": "3/11凌晨取消进攻，转兵鲁班场—茅台方向：先避开硬钉子，再找机动空间。"
		},
		"small": "鲁旅先到黔西、12日可到新场，安龚两旅跟进 → 新场变硬；周、吴、孙渡在外围 → 攻新场会被侧击。",
		"source": "GX-03 / GX-07 / GX-19"
	},
	{
		"id": "B1",
		"label": "② 鲁班场",
		"date": "3月15日",
		"title": "为什么攻而不克就撤",
		"plain": "鲁班场是硬碉堡，再攻只会把人耗光；当夜撤出，转去茅台。",
		"coach": "先看红箭头——红军正在进攻鲁班场；再看蓝虚线——敌十三师正从东南方向（三元洞一带）赶来增援。",
		"bbox": [106.30, 27.55, 106.60, 27.82],
		"time": 15.9,
		"enemy_actions": ["K3"],
		"enemy_routes": ["K3"],
		"enemy_labels": {"K3": "敌周浑元·碉堡"},
		"enemy_route_labels": {},
		"red_actions": ["O7"],
		"red_routes": ["O7"],
		"red_labels": {"O7": ""},
		"red_route_labels": {"O7": "红军攻击方向"},
		"campaign_routes": [],
		"rejected": {},
		"intent_arrows": [],
		"why": {
			"enemy": "周浑元退守鲁班场碉堡，坚守不出；敌十三师4个团由三元洞增援，红军越攻，敌援越近。",
			"red": "3/15红军进攻，攻击未克，伤亡489人。继续硬拼，只会把有限兵力耗在碉堡前。",
			"choice": "当夜撤出战斗，16日进占茅台，准备三渡——不再和碉堡拼消耗。"
		},
		"small": "敌13师4个团增援 → 鲁班场敌军12个团；红军14个团攻碉堡未克、伤亡489 → 再拼会耗尽。",
		"source": "GX-03 / GX-13 / GX-20"
	},
	{
		"id": "B2",
		"label": "③ 三渡",
		"date": "3月16—17日",
		"title": "为什么三渡赤水",
		"plain": "三渡是故意让敌人看见一部分部队：把敌军主力引向西边，东岸才会出现空子。",
		"coach": "先看紫线——红军从茅台向西渡过赤水河；再看蓝箭头——敌军主力正被引向川南。",
		"bbox": [105.96, 27.55, 106.62, 28.06],
		"time": 16.5,
		"enemy_actions": ["K3"],
		"enemy_routes": ["K3"],
		"enemy_labels": {"K3": "敌周浑元·碉堡"},
		"enemy_route_labels": {},
		"red_actions": ["O8"],
		"red_routes": ["O8"],
		"red_labels": {"O8": "红军·茅台"},
		"red_route_labels": {"O8": "红军三渡（3/16—17）"},
		"campaign_routes": [],
		"focus_campaign_route": "C3",
		"rejected": {},
		"intent_arrows": [
			{
				"points": [[106.55, 27.98], [106.35, 28.00], [106.12, 28.02], [105.95, 28.04]],
				"label": "敌主力西压川南（态势示意）",
				"label_offset": [-30, 20]
			}
		],
		"why": {
			"enemy": "蒋介石判断红军将北渡长江，急调重兵向赤水河以西、川南方向压来。",
			"red": "红军需要把敌军主力再往西调，才能争到东返的空间；三渡时是部分部队在白天公开架桥西渡。",
			"choice": "3/16—17由茅台西渡（三渡，部分部队白天公开架桥）→ 诱敌西压，为下一步秘密东返埋下伏笔。"
		},
		"small": "三渡部分部队公开架桥西渡 → 蒋判主力北渡长江，重兵西压川南 → 东岸出现空档。",
		"source": "S01、S13（课程目录可查）"
	},
	{
		"id": "B3",
		"label": "④ 四渡",
		"date": "3月21—22日",
		"title": "为什么又折回东岸",
		"plain": "一个团往西佯装主力，大部队趁机东渡，再南渡乌江。",
		"coach": "先看绿线——红军从太平渡、二郎滩东渡；再看西边——红1军团一个团正在佯装主力。",
		"bbox": [105.72, 27.38, 106.72, 28.28],
		"time": 99.0,
		"enemy_actions": ["K3"],
		"enemy_routes": ["K3"],
		"enemy_labels": {"K3": "敌周浑元·固守"},
		"enemy_route_labels": {},
		"red_actions": [],
		"red_routes": [],
		"red_labels": {},
		"red_route_labels": {},
		"campaign_labels": {"C4": "四渡东渡（3/21—22）"},
		"campaign_routes": ["C4"],
		"rejected": {},
		"intent_arrows": [
			{
				"points": [[106.55, 28.06], [106.28, 28.10], [106.02, 28.12], [105.78, 28.14]],
				"label": "敌按“聚歼古蔺”西压（示意）",
				"label_offset": [-170, 34]
			}
		],
		"why": {
			"enemy": "敌按“聚歼于古蔺地区”方案继续西压；21—22日东岸没有设拦截。当日各部具体位置无档案，箭头只表示态势方向。",
			"red": "红军截获蒋介石古蔺“聚歼”电报，必须抢在合围形成前东返，否则西岸越待越窄。",
			"choice": "3/21—22由二郎滩、太平渡、九溪口秘密东渡（四渡）→ 跳出合围圈，再南渡乌江。"
		},
		"small": "四渡时红1军团1个团伪装主力向古蔺 → 川滇军西追，主力东渡；四渡后（3/27）红9军团在马鬃岭牵制 → 掩护主力南渡乌江。",
		"source": "S01、S02、S04 及军史文章"
	}
]

var bbox: Array = [104.6, 26.8, 107.3, 29.0]
var focus_id := ""
var time_sort := 10.0
var chapter_id := "N4_gouba"
var layers: Array = ["terrain", "red_ops", "kmt_ops", "battle_sites"]
var scope := "global"
var overview := false
var show_debug := false
var compact := false
var show_enemy := true
var enemy_allowed := false
var rehearsal_beat := -1
var access_state: Dictionary = {}
var _font: Font
var _placed: Array = []
var _label_bounds := Rect2()
var _pbox: Array = []
var _view_from: Array = []
var _view_to: Array = []
var _view_t := 1.0
var _anim := 0.0
var _reveal := 1.0

func _ready() -> void:
	_font = Fonts.get_font()
	if _font == null:
		_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	queue_redraw()

func set_compact(v: bool) -> void:
	compact = v
	queue_redraw()

func set_overview(v: bool) -> void:
	overview = v
	queue_redraw()

func set_enemy_allowed(v: bool) -> void:
	enemy_allowed = v
	queue_redraw()

func set_show_enemy(v: bool) -> void:
	show_enemy = v
	queue_redraw()

func rehearsal_count() -> int:
	return ENEMY_BEATS.size()

func rehearsal_info(index: int) -> Dictionary:
	if index < 0 or index >= ENEMY_BEATS.size():
		return {}
	return (ENEMY_BEATS[index] as Dictionary).duplicate(true)

func set_rehearsal_beat(index: int) -> void:
	rehearsal_beat = clampi(index, -1, ENEMY_BEATS.size() - 1)
	var target: Array = GeoData.global_bbox.duplicate()
	if rehearsal_beat >= 0:
		var beat: Dictionary = ENEMY_BEATS[rehearsal_beat]
		var bb: Array = beat.get("bbox", []) as Array
		if _valid_bbox(bb):
			target = bb.duplicate()
		if not layers.has("kmt_ops"):
			layers.append("kmt_ops")
		_anim = 0.0
		_reveal = 0.0
	else:
		_anim = 0.0
		_reveal = 1.0
	_begin_view_transition(target)
	queue_redraw()

func _begin_view_transition(target: Array) -> void:
	if not _valid_bbox(target):
		return
	if bbox.size() != 4:
		bbox = target.duplicate()
	_view_from = bbox.duplicate()
	_view_to = target.duplicate()
	_view_t = 0.0
	set_process(true)

func _process(delta: float) -> void:
	var moving := _view_t < 1.0 and _view_from.size() == 4 and _view_to.size() == 4
	if moving:
		_view_t = minf(1.0, _view_t + delta * 2.8)
		# 三段缓入缓出：像镜头把这一拍从全图里“推”出来，而不是硬切。
		var e := _view_t * _view_t * (3.0 - 2.0 * _view_t)
		for i in 4:
			bbox[i] = float(_view_from[i]) + (float(_view_to[i]) - float(_view_from[i])) * e
	var animating := rehearsal_beat >= 0 and overview
	if animating:
		_anim += delta
		_reveal = minf(1.0, _reveal + delta * 1.8)
	if moving or animating:
		queue_redraw()
	else:
		set_process(false)

func current_rehearsal() -> Dictionary:
	return rehearsal_info(rehearsal_beat)

func set_view(p_bbox: Array, p_focus: String, p_time: float, p_chapter: String,
		p_layers: Array, p_scope: String) -> void:
	if not _valid_bbox(p_bbox):
		push_warning("[FieldMapPainter] 拒绝非法 bbox: %s" % str(p_bbox))
		return
	bbox = p_bbox.duplicate()
	focus_id = p_focus
	time_sort = p_time
	chapter_id = p_chapter
	layers = p_layers.duplicate()
	scope = p_scope
	_view_t = 1.0
	_view_from.clear()
	_view_to.clear()
	_anim = 0.0
	_reveal = 1.0
	set_process(false)
	queue_redraw()

func _valid_bbox(b: Array) -> bool:
	if b.size() != 4:
		return false
	for v in b:
		var t := typeof(v)
		if t != TYPE_FLOAT and t != TYPE_INT:
			return false
		if not is_finite(float(v)):
			return false
	return float(b[2]) > float(b[0]) and float(b[3]) > float(b[1])

# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	if rehearsal_beat >= 0:
		# 双方兵线预演保留原有的节拍叠层画法
		_draw_legacy()
		return
	_draw_plan()

# ---------------------------------------------------------------- 讲座样片风战役图（默认页）

func _draw_plan() -> void:
	_pbox = []
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	_draw_paper_texture()
	# 页眉
	_txt(Vector2(28, 40), "四渡赤水 · 战役图", 26, INK)
	_txt(Vector2(28, 64), "1935 年 1—3 月 · 中央红军四渡赤水｜教学示意，非逐日 GPS", 15, INK_SOFT)
	var mr := plan_rect()
	_pbox = _fill_pbox(bbox, mr)
	_placed.clear()
	_label_bounds = mr.grow(-2.0)
	draw_rect(mr, PAPER)
	# 预留图例、指北针、比例尺、关注标签与会议小房子占位，避免路线标签/省名/地名压盖
	_reserve_plan_chrome(mr)
	_draw_plan_province_lines(mr)
	_draw_plan_rivers(mr)
	_draw_plan_enemy(mr)
	_draw_plan_red(mr)
	_draw_plan_province_labels(mr)
	_draw_plan_places(mr)
	_draw_plan_focus(mr)
	_draw_plan_frame(mr)
	_draw_plan_legend(mr)
	_draw_footer(mr)

func _reserve_plan_chrome(mr: Rect2) -> void:
	# 指北针（右上角）
	_placed.append(Rect2(mr.end.x - 62.0, mr.position.y + 2.0, 60.0, 72.0))
	# 图例（左下角，7 行）
	var leg_h := 7.0 * 25.0 + 20.0
	_placed.append(Rect2(mr.position.x + 10.0, mr.end.y - 18.0 - leg_h, 282.0, leg_h + 8.0))
	# 比例尺（右下角）
	_placed.append(Rect2(mr.end.x - 230.0, mr.end.y - 46.0, 224.0, 42.0))
	# 当前关注芯片（左上角）
	if focus_id != "":
		var note := "当前关注 · %s" % str(PLAN_MEETING.get(focus_id, PLAN_PLACE_NAME.get(focus_id, GeoData.focus_name(focus_id))))
		var sz := _chip_size(note, 15)
		_placed.append(Rect2(mr.position + Vector2(12.0, 12.0), sz + Vector2(6.0, 6.0)))
	# 会议地点小房子图元
	for raw in GeoData.locations:
		var d: Dictionary = raw
		var lid := str(d.get("location_id", ""))
		if not PLAN_MEETING.has(lid):
			continue
		var lon := float(d.get("lon", 0.0))
		var lat := float(d.get("lat", 0.0))
		if not GeoData.bbox_contains(bbox, lon, lat, 0.02):
			continue
		var hp := _p(lon, lat, mr)
		if mr.grow(4.0).has_point(hp):
			_placed.append(Rect2(hp - Vector2(14.0, 14.0), Vector2(28.0, 28.0)))

func plan_rect() -> Rect2:
	var left := 22.0
	var top := 80.0
	var bottom := 44.0
	var right := size.x - 22.0
	return Rect2(left, top, maxf(120.0, right - left), maxf(120.0, size.y - top - bottom))

## 把视野按等距经纬度长宽比撑满整块图框（不裁掉任何内容，只补边）。
func _fill_pbox(b: Array, mr: Rect2) -> Array:
	var out: Array = b.duplicate()
	var c := GeoData.bbox_center(b)
	var k := cos(deg_to_rad(c.y))
	var w_km := (float(b[2]) - float(b[0])) * k
	var h_km := float(b[3]) - float(b[1])
	var target := mr.size.x / maxf(1.0, mr.size.y)
	var cur := w_km / maxf(0.0001, h_km)
	if cur < target:
		var need_w := h_km * target / k
		out[0] = c.x - need_w * 0.5
		out[2] = c.x + need_w * 0.5
	elif cur > target:
		var need_h := w_km / target
		out[1] = c.y - need_h * 0.5
		out[3] = c.y + need_h * 0.5
	return out

func _txt_halo(pos: Vector2, text: String, size_px: int, color: Color, outline: int = 4) -> void:
	if text == "":
		return
	draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, outline, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.96))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

func _chip_size(text: String, size_px: int) -> Vector2:
	return Vector2(_text_width(text, size_px) + 18.0, float(size_px) + 10.0)

## 圆角实心标签（红底白字 / 蓝底白字），左上角定位。
func _chip_at(top_left: Vector2, text: String, bg: Color, size_px: int = 14, fg: Color = Color(0.992, 0.976, 0.945)) -> Rect2:
	var sz := _chip_size(text, size_px)
	var r := Rect2(top_left, sz)
	if _label_bounds.size.x > 0.0:
		r.position.x = clampf(r.position.x, _label_bounds.position.x + 4.0, _label_bounds.end.x - sz.x - 4.0)
		r.position.y = clampf(r.position.y, _label_bounds.position.y + 4.0, _label_bounds.end.y - sz.y - 4.0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(3)
	draw_style_box(sb, r)
	_txt(r.position + Vector2(9, float(size_px) + 2.0), text, size_px, fg)
	_placed.append(r.grow(3.0))
	return r

## 带引线的标签：从锚点拉一根同色细线到标签最近边。
func _chip_leader(anchor: Vector2, top_left: Vector2, text: String, bg: Color, size_px: int = 14) -> Rect2:
	var sz := _chip_size(text, size_px)
	var target := Vector2(clampf(anchor.x, top_left.x, top_left.x + sz.x), clampf(anchor.y, top_left.y, top_left.y + sz.y))
	if target.distance_to(anchor) > 8.0:
		draw_line(anchor, target, Color(bg.r, bg.g, bg.b, 0.6), 1.5, true)
		draw_circle(anchor, 2.6, bg)
	return _chip_at(top_left, text, bg, size_px)

## 简笔小房子：三角屋顶 + 墙 + 门，底边中心落在 p 下方。
func _draw_house(p: Vector2, col: Color = RED_DEEP, s: float = 1.0) -> void:
	var w := 18.0 * s
	var wall_h := 8.0 * s
	var roof_h := 9.0 * s
	var top := p.y - (wall_h + roof_h) * 0.5 - 0.5
	var xl := p.x - w * 0.5
	var xr := p.x + w * 0.5
	var wall_top := top + roof_h
	var wall_bot := wall_top + wall_h
	# 纸色描边圈，压住底下的路线
	var halo := PAPER_LIGHT
	draw_colored_polygon(PackedVector2Array([
		Vector2(p.x, top - 3.0 * s), Vector2(xr + 3.5 * s, wall_top + 1.0), Vector2(xl - 3.5 * s, wall_top + 1.0)]), halo)
	draw_rect(Rect2(xl - 2.5 * s, wall_top, w + 5.0 * s, wall_h + 2.5 * s), halo)
	# 屋顶
	draw_colored_polygon(PackedVector2Array([
		Vector2(p.x, top), Vector2(xr + 1.5 * s, wall_top), Vector2(xl - 1.5 * s, wall_top)]), col)
	# 墙（纸色填充 + 红边）
	draw_rect(Rect2(xl, wall_top, w, wall_h), PAPER_LIGHT)
	draw_rect(Rect2(xl, wall_top, w, wall_h), col, false, 1.8 * s)
	# 门
	var dw := w * 0.28
	var dh := wall_h * 0.62
	draw_rect(Rect2(p.x - dw * 0.5, wall_bot - dh, dw, dh), col)

func _load_provinces() -> void:
	if _provinces_loaded:
		return
	_provinces_loaded = true
	var f := FileAccess.open(PROVINCES_PATH, FileAccess.READ)
	if f == null:
		return
	var j: Variant = JSON.parse_string(f.get_as_text())
	if typeof(j) != TYPE_DICTIONARY:
		return
	var arr: Variant = (j as Dictionary).get("provinces", [])
	if typeof(arr) == TYPE_ARRAY:
		_provinces_cache = arr

## 省界线（今省界示意）：细棕灰虚线，压在河道/路线下面。
func _draw_plan_province_lines(mr: Rect2) -> void:
	_load_provinces()
	var clip_rect := mr.grow(-1.0)
	for raw in _provinces_cache:
		var prov: Dictionary = raw
		for lraw in prov.get("polylines", []):
			var line: Array = lraw
			for i in range(line.size() - 1):
				var a: Array = line[i]
				var b: Array = line[i + 1]
				if a.size() < 2 or b.size() < 2:
					continue
				var clipped := _clip(_p(float(a[0]), float(a[1]), mr), _p(float(b[0]), float(b[1]), mr), clip_rect)
				if clipped.size() != 2:
					continue
				draw_dashed_line(clipped[0], clipped[1], PROV_LINE, 1.4, 8.0, true, true)

## 省名（大字、淡棕、纸色描边）：和地名一样提前占位，防止地名压上去。
func _draw_plan_province_labels(mr: Rect2) -> void:
	_load_provinces()
	for raw in _provinces_cache:
		var prov: Dictionary = raw
		var name := str(prov.get("name", ""))
		var at: Variant = PROV_LABEL_OVERRIDE.get(name, prov.get("label_at", null))
		if typeof(at) != TYPE_ARRAY or (at as Array).size() < 2:
			continue
		if name == "":
			continue
		var spaced := " ".join(name.split(""))
		var size_px := 26
		var p := _p(float(at[0]), float(at[1]), mr)
		var w := _text_width(spaced, size_px)
		if not mr.grow(-8.0).has_point(p):
			continue
		var chosen := Vector2(p.x - w * 0.5, p.y - size_px * 0.5)
		var box := Rect2(chosen, Vector2(w, float(size_px) + 2.0))
		var offsets := [Vector2.ZERO, Vector2(0, -32), Vector2(0, 32), Vector2(44, 0), Vector2(-44, 0), Vector2(36, -30), Vector2(-36, 30)]
		for off in offsets:
			var cand := Rect2(chosen + off, Vector2(w, float(size_px) + 2.0))
			if not _label_bounds.encloses(cand):
				continue
			var clash := false
			for other in _placed:
				if (other as Rect2).grow(2.0).intersects(cand):
					clash = true
					break
			if not clash:
				box = cand
				break
		draw_string_outline(_font, box.position + Vector2(0, size_px - 2), spaced, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 4, Color(PAPER.r, PAPER.g, PAPER.b, 0.9))
		draw_string(_font, box.position + Vector2(0, size_px - 2), spaced, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, PROV_TEXT)
		_placed.append(box)

func _draw_plan_rivers(mr: Rect2) -> void:
	var clip_rect := mr.grow(-1.0)
	for seg in GeoData.rivers:
		var d: Dictionary = seg
		var pts: Array = d.get("pts", [])
		if pts.size() < 2:
			continue
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			if a.size() < 2 or b.size() < 2:
				continue
			var clipped := _clip(_p(float(a[0]), float(a[1]), mr), _p(float(b[0]), float(b[1]), mr), clip_rect)
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_line(ca, cb, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.85), 5.2, true)
			draw_line(ca, cb, RIVER, 2.2, true)
	# 河名：找离锚点最近的河道折点放“赤水河”
	var best := Vector2.INF
	var best_d := 1e9
	var anchor := _p(float(PLAN_RIVER_LABEL_AT[0]), float(PLAN_RIVER_LABEL_AT[1]), mr)
	for seg in GeoData.rivers:
		for raw in (seg as Dictionary).get("pts", []):
			var q: Array = raw
			if q.size() < 2:
				continue
			var sp := _p(float(q[0]), float(q[1]), mr)
			if not mr.has_point(sp):
				continue
			var dd := sp.distance_squared_to(anchor)
			if dd < best_d:
				best_d = dd
				best = sp
	if best != Vector2.INF:
		var rl := "赤水河"
		var rw := _text_width(rl, 15) + 8.0
		draw_string_outline(_font, best + Vector2(12 - rw * 0.5, 26), rl, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 3, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.96))
		draw_string(_font, best + Vector2(12 - rw * 0.5, 26), rl, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.33, 0.51, 0.68))
		_placed.append(Rect2(best + Vector2(12 - rw * 0.5, 8), Vector2(rw, 20)))

## 蓝色虚线箭头（敌军），带蓝底白字标签。
func _draw_plan_dashed_enemy(pts: Array, mr: Rect2, top_left: Vector2, label: String) -> Vector2:
	var last_a := Vector2.ZERO
	var last_b := Vector2.ZERO
	var drew := false
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var clipped := _clip(_p(float(a[0]), float(a[1]), mr), _p(float(b[0]), float(b[1]), mr), mr.grow(-1.0))
		if clipped.size() != 2:
			continue
		var ca: Vector2 = clipped[0]
		var cb: Vector2 = clipped[1]
		draw_dashed_line(ca, cb, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.9), 6.4, 11.0, true, true)
		draw_dashed_line(ca, cb, BLUE, 3.0, 11.0, true, true)
		last_a = ca
		last_b = cb
		drew = true
	if not drew:
		return Vector2.ZERO
	_arrowhead(last_b, last_b - last_a, BLUE, 22.0, 11.0)
	if label != "":
		_chip_leader(last_b, top_left, label, BLUE, 14)
	return last_b

func _draw_plan_enemy(mr: Rect2) -> void:
	# 1) 可考的敌军示意路线（K2 / K3）
	for raw in GeoData.routes:
		var r: Dictionary = raw
		if str(r.get("side", "")) != "kmt":
			continue
		var rid := str(r.get("event", ""))
		var pts: Array = r.get("points", [])
		if pts.size() < 2:
			continue
		var mid: Array = pts[int(pts.size() / 2)]
		var mp := _p(float(mid[0]), float(mid[1]), mr)
		var off: Vector2 = PLAN_ENEMY_OFFSET.get(rid, Vector2(10, 10))
		_draw_plan_dashed_enemy(pts, mr, mp + off, str(PLAN_ENEMY_CHIP.get(rid, r.get("label", ""))))
	# 2) 外围敌军部署（川军/中央军/滇军/黔军/湘军）：先画箭头与驻军符号，再挂标签。
	for raw in PLAN_ENEMY_SITUATION:
		var e: Dictionary = raw
		_draw_plan_enemy_situation(e, mr)
	for raw in PLAN_ENEMY_GARRISON:
		var g: Dictionary = raw
		_draw_plan_enemy_garrison(g, mr)


func _draw_plan_enemy_situation(e: Dictionary, mr: Rect2) -> void:
	var pts: Array = e.get("pts", [])
	if pts.size() < 2:
		return
	var mid: Array = pts[int(pts.size() / 2)]
	var anchor := _p(float(mid[0]), float(mid[1]), mr)
	_draw_plan_dashed_enemy(pts, mr, Vector2.ZERO, "")
	var label := str(e.get("label", ""))
	if label != "":
		var off: Vector2 = e.get("chip", Vector2(10, 10))
		_chip_leader(anchor, anchor + off, label, BLUE, 14)


func _draw_plan_enemy_garrison(g: Dictionary, mr: Rect2) -> void:
	var at: Array = g.get("at", [])
	if at.size() < 2:
		return
	var p := _p(float(at[0]), float(at[1]), mr)
	if not mr.grow(4.0).has_point(p):
		return
	# 与预演里同一套“驻军/碉堡”符号：蓝方框 + 外圈，和红方渡口红方块区分。
	draw_circle(p, 15.0, Color(BLUE.r, BLUE.g, BLUE.b, 0.10))
	draw_arc(p, 15.0, 0, TAU, 40, Color(BLUE.r, BLUE.g, BLUE.b, 0.42), 1.3)
	draw_rect(Rect2(p - Vector2(7, 7), Vector2(14, 14)), BLUE)
	draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color(0.96, 0.94, 0.87))
	var label := str(g.get("label", ""))
	if label != "":
		var off: Vector2 = g.get("chip", Vector2(12, 12))
		_chip_leader(p, p + off, label, BLUE, 14)

func _draw_plan_red(mr: Rect2) -> void:
	var clip_rect := mr.grow(-1.0)
	for raw in GeoData.campaign_routes:
		var ev: Dictionary = raw
		var rid := str(ev.get("id", ""))
		var segs: Array = ev.get("segments", [])
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		var last_seg_idx := -1
		for si in segs.size():
			var pts: Array = (segs[si] as Dictionary).get("points", [])
			if pts.size() < 2:
				continue
			last_seg_idx = si
		if last_seg_idx < 0:
			continue
		for si in segs.size():
			var pts: Array = (segs[si] as Dictionary).get("points", [])
			if pts.size() < 2:
				continue
			var prev := Vector2.ZERO
			var have_prev := false
			for i in pts.size():
				var q: Array = pts[i]
				var sp := _p(float(q[0]), float(q[1]), mr)
				if have_prev:
					var clipped := _clip(prev, sp, clip_rect)
					if clipped.size() == 2:
						var ca: Vector2 = clipped[0]
						var cb: Vector2 = clipped[1]
						draw_line(ca, cb, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.96), 10.0, true)
						draw_line(ca, cb, RED, 5.2, true)
						last_a = ca
						last_b = cb
				prev = sp
				have_prev = true
		if last_b != Vector2.ZERO:
			_arrowhead(last_b, last_b - last_a, RED, 26.0, 13.0)
		# 每渡在对应渡口旁挂红底白字标签
		var anchor_id := str(PLAN_ROUTE_ANCHOR.get(rid, ""))
		var loc := GeoData.location(anchor_id)
		if not loc.is_empty():
			var ap := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
			var off: Vector2 = PLAN_ROUTE_OFFSET.get(rid, Vector2(8, -24))
			_chip_leader(ap, ap + off, str(PLAN_ROUTE_CHIP.get(rid, rid)), RED, 15)
	# 路线总标注（与样片“红军路线”同一位置感：贴在二渡东进的长弧线上方）
	var best_v := Vector2.INF
	var best_d := 1e9
	var title_ref := _p(float(PLAN_ROUTE_TITLE_AT[0]), float(PLAN_ROUTE_TITLE_AT[1]), mr)
	for raw in GeoData.campaign_routes:
		var ev2: Dictionary = raw
		if str(ev2.get("id", "")) != "C2":
			continue
		for sraw in ev2.get("segments", []):
			for qraw in (sraw as Dictionary).get("points", []):
				var q2: Array = qraw
				if q2.size() < 2:
					continue
				var sp2 := _p(float(q2[0]), float(q2[1]), mr)
				var dd2 := sp2.distance_squared_to(title_ref)
				if dd2 < best_d:
					best_d = dd2
					best_v = sp2
	if best_v != Vector2.INF:
		_chip_at(best_v + PLAN_ROUTE_TITLE_OFFSET, "红军路线", RED, 14)

func _draw_plan_places(mr: Rect2) -> void:
	for raw in GeoData.locations:
		var d: Dictionary = raw
		var lid := str(d.get("location_id", ""))
		var lon := float(d.get("lon", 0.0))
		var lat := float(d.get("lat", 0.0))
		if not GeoData.bbox_contains(bbox, lon, lat, 0.02):
			continue
		var p := _p(lon, lat, mr)
		if not mr.grow(4.0).has_point(p):
			continue
		if PLAN_MEETING.has(lid):
			_draw_house(p)
			_plan_label(p + Vector2(0, -2), str(PLAN_MEETING[lid]), 19, INK, true)
		elif PLAN_FERRIES.has(lid):
			# 渡口：红方块 + 纸心
			draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), PAPER_LIGHT)
			draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), RED_DEEP)
			draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), PAPER_LIGHT)
			_plan_label(p, str(PLAN_PLACE_NAME.get(lid, d.get("name", lid))), 16, INK, false)
		else:
			draw_circle(p, 4.2, PAPER_LIGHT)
			draw_circle(p, 3.0, INK)
			_plan_label(p, str(PLAN_PLACE_NAME.get(lid, d.get("name", lid))), 15, INK, false)

## 描边文字地名；按候选方位自动避让已占位置（标签框、其他地名）。
func _plan_label(p: Vector2, text: String, size_px: int, color: Color, bold: bool) -> bool:
	if text == "":
		return false
	var w := _text_width(text, size_px) + 4.0
	var h := float(size_px) + 4.0
	var cands := [
		Vector2(10, 6), Vector2(-w - 10, 6),
		Vector2(10, -size_px - 2), Vector2(-w - 10, -size_px - 2),
		Vector2(10, -h * 0.5 + 4), Vector2(-w - 10, -h * 0.5 + 4),
		Vector2(10, h + 2), Vector2(-w - 10, h + 2),
		Vector2(10, -h - 6), Vector2(-w - 10, -h - 6),
	]
	for off in cands:
		var r := Rect2(p + off + Vector2(0, -size_px + 2), Vector2(w, h))
		if not _label_bounds.encloses(r):
			continue
		var clash := false
		for other in _placed:
			if (other as Rect2).grow(2.0).intersects(r):
				clash = true
				break
		if clash:
			continue
		# 画在基线：r.position.y 是文字框顶，基线 ≈ top + size_px
		_txt_halo(Vector2(r.position.x + 2.0, r.position.y + float(size_px)), text, size_px, color, 5 if bold else 4)
		_placed.append(r)
		return true
	return false

func _draw_plan_focus(mr: Rect2) -> void:
	if focus_id == "":
		return
	var l := GeoData.location(focus_id)
	if l.is_empty():
		return
	if not GeoData.bbox_contains(bbox, float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), 0.02):
		return
	var p := _p(float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), mr)
	draw_arc(p, 15.0, 0, TAU, 40, Color(RED.r, RED.g, RED.b, 0.95), 2.4)
	draw_arc(p, 20.0, 0, TAU, 40, Color(RED.r, RED.g, RED.b, 0.45), 1.2)
	var note := "当前关注 · %s" % str(PLAN_MEETING.get(focus_id, PLAN_PLACE_NAME.get(focus_id, GeoData.focus_name(focus_id))))
	var sz := _chip_size(note, 15)
	_chip_at(mr.position + Vector2(14, 14), note, RED, 15)

func _draw_plan_frame(mr: Rect2) -> void:
	# 图框
	draw_rect(mr, Color(0.45, 0.39, 0.31), false, 1.8)
	# 指北针（右上角，样片同位）
	var n := Vector2(mr.end.x - 34.0, mr.position.y + 30.0)
	draw_line(n + Vector2(0, 30), n + Vector2(0, -22), INK, 2.0, true)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -34), n + Vector2(-7, -16), n + Vector2(7, -16)]), INK)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -34), n + Vector2(0, -16), n + Vector2(7, -16)]), Color(INK.r, INK.g, INK.b, 0.55))
	_txt_halo(n + Vector2(-5, -40), "N", 14, INK, 3)
	# 比例尺（右下角）
	var span_km := GeoData.bbox_span_km(_pbox if _pbox.size() == 4 else bbox)
	var km := 20.0
	if span_km < 60:
		km = 10.0
	elif span_km > 220:
		km = 50.0
	var px := km / maxf(0.001, span_km) * mr.size.x
	var s0 := Vector2(mr.end.x - 28.0 - px, mr.end.y - 22.0)
	draw_line(s0, s0 + Vector2(px, 0), INK, 2.4, true)
	draw_line(s0 + Vector2(0, -5), s0 + Vector2(0, 5), INK, 1.6, true)
	draw_line(s0 + Vector2(px, -5), s0 + Vector2(px, 5), INK, 1.6, true)
	_txt_halo(s0 + Vector2(px * 0.5 - 16, 20), "约 %d km" % int(km), 13, INK, 3)

func _draw_plan_legend(mr: Rect2) -> void:
	var rows := 7
	var row_h := 25.0
	var w := 272.0
	var h := float(rows) * row_h + 20.0
	var box := Rect2(mr.position + Vector2(14, mr.size.y - 14 - h), Vector2(w, h))
	draw_rect(box, Color(PAPER_LIGHT.r, PAPER_LIGHT.g, PAPER_LIGHT.b, 0.93))
	draw_rect(box, Color(0.45, 0.39, 0.31, 0.75), false, 1.2)
	var x := box.position.x + 14.0
	var y := box.position.y + 14.0
	# 红军路线
	var la := Vector2(x, y + 6)
	var lb := Vector2(x + 44, y + 6)
	draw_line(la, lb, RED, 4.6, true)
	_arrowhead(lb + Vector2(7, 0), Vector2(1, 0), RED, 13.0, 6.5)
	_txt(Vector2(x + 62, y + 11), "红军路线（一渡—四渡）", 15, INK)
	y += row_h
	# 敌军兵线
	draw_dashed_line(Vector2(x, y + 6), Vector2(x + 44, y + 6), BLUE, 2.8, 9.0, true, true)
	_arrowhead(Vector2(x + 52, y + 6), Vector2(1, 0), BLUE, 12.0, 6.0)
	_txt(Vector2(x + 62, y + 11), "敌军兵线（示意）", 15, INK)
	y += row_h
	# 敌军驻军/碉堡
	draw_circle(Vector2(x + 20, y + 6), 11.0, Color(BLUE.r, BLUE.g, BLUE.b, 0.10))
	draw_arc(Vector2(x + 20, y + 6), 11.0, 0, TAU, 32, Color(BLUE.r, BLUE.g, BLUE.b, 0.42), 1.2)
	draw_rect(Rect2(x + 15, y + 1, 10, 10), BLUE)
	draw_rect(Rect2(x + 18, y + 4, 4, 4), Color(0.96, 0.94, 0.87))
	_txt(Vector2(x + 62, y + 11), "敌军驻军 / 碉堡（示意）", 15, INK)
	y += row_h
	# 会议地点
	_draw_house(Vector2(x + 20, y + 6), RED_DEEP, 0.62)
	_txt(Vector2(x + 62, y + 11), "会议地点（小房子）", 15, INK)
	y += row_h
	# 渡口
	draw_rect(Rect2(x + 16, y + 2, 9, 9), RED_DEEP)
	draw_rect(Rect2(x + 19, y + 5, 3, 3), PAPER_LIGHT)
	_txt(Vector2(x + 62, y + 11), "渡口", 15, INK)
	y += row_h
	# 河道
	draw_line(Vector2(x, y + 6), Vector2(x + 44, y + 6), RIVER, 2.6, true)
	_txt(Vector2(x + 62, y + 11), "赤水河（细蓝线）", 15, INK)
	y += row_h
	# 省界
	draw_dashed_line(Vector2(x, y + 6), Vector2(x + 44, y + 6), Color(PROV_LINE.r, PROV_LINE.g, PROV_LINE.b, 0.85), 1.6, 7.0, true, true)
	_txt(Vector2(x + 62, y + 11), "省界（今省界示意）", 15, INK)

func _draw_legacy() -> void:
	_pbox = []
	draw_rect(Rect2(Vector2.ZERO, size), PAPER)
	_draw_paper_texture()
	# 双线档案边框
	draw_rect(Rect2(Vector2(13, 13), size - Vector2(26, 26)), INK, false, 2.6)
	draw_rect(Rect2(Vector2(18, 18), size - Vector2(36, 36)), INK_SOFT, false, 1.0)
	var title := "四渡赤水 · 历史地图查阅"
	var gate := GeoData.map_access(access_state if not access_state.is_empty() else {"chapter_id": chapter_id, "time_sort": time_sort, "layers": layers})
	var sub := "课程地点定位｜当前：%s｜史实截止到 %s" % [GeoData.node_title(chapter_id), str(gate.get("historical_cutoff", ""))]
	if chapter_id == "N7_sidu" and not bool(gate.get("campaign_review", false)):
		sub = "课程地点定位｜%s｜历史节点 %s｜沙盘时间轴止于 3/18" % [
			GeoData.node_title(chapter_id), GeoData.node_date_label(chapter_id)]
	if bool(gate.get("campaign_review", false)):
		sub = "完整战役复盘 · 1935年1—3月｜史料截止 3/31｜沙盘止于 3/18｜" + ("独立自由查阅" if str(gate.get("learning_mode", "")) == "free_browse" else "课程完成后复盘")
	var beat_now := current_rehearsal()
	if not beat_now.is_empty():
		sub = "双方兵线预演 · %s｜%s｜敌军位置为可考要点，线段为示意" % [str(beat_now.get("date", "")), str(beat_now.get("title", ""))]
	_txt(Vector2(30, 44), title, 29, INK)
	_txt(Vector2(30, 72), sub, 18, INK_SOFT)
	var mr := map_rect()
	_placed.clear()
	_label_bounds = mr.grow(-2.0)
	# 统一白底省界图（不再绘制旧棕色晕渲底图）
	draw_rect(mr, PAPER)
	_draw_plan_province_lines(mr)
	_draw_graticule(mr)
	_draw_rivers(mr)
	if overview:
		_draw_focus(mr)
		_draw_enemy_overview(mr)
		_draw_rehearsal_red(mr)
		_draw_campaign_routes(mr)
		_draw_campaign(mr)
		_draw_campaign_places(mr)
		_draw_rehearsal_overlay(mr)
	else:
		_draw_enemy_overview(mr)
		_draw_rehearsal_red(mr)
		_draw_routes(mr)
		_draw_actions(mr)
		_draw_battles(mr)
		_draw_campaign(mr)
		_draw_locations(mr)
		_draw_rehearsal_overlay(mr)
	if not overview:
		_draw_focus(mr)
	_draw_map_frame(mr)
	_draw_legend(mr)
	_draw_footer(mr)

func map_rect() -> Rect2:
	var legend_w := 346.0
	var left := 24.0 if compact else 30.0
	var top := 98.0
	var bottom := 58.0
	var right := size.x - legend_w - 24.0
	var avail := Rect2(left, top, maxf(120.0, right - left), maxf(120.0, size.y - top - bottom))
	var w := (float(bbox[2]) - float(bbox[0]))
	var h := (float(bbox[3]) - float(bbox[1]))
	var aspect := w * cos(deg_to_rad((float(bbox[1]) + float(bbox[3])) * 0.5)) / maxf(0.0001, h)
	var fit_w := minf(avail.size.x, avail.size.y * aspect)
	var fit_h := fit_w / maxf(0.0001, aspect)
	return Rect2(avail.position + (avail.size - Vector2(fit_w, fit_h)) * 0.5, Vector2(fit_w, fit_h))

func _p(lon: float, lat: float, mr: Rect2) -> Vector2:
	var pb: Array = _pbox if _pbox.size() == 4 else bbox
	return mr.position + GeoData.project(lon, lat, pb) * mr.size

func _relief_layer() -> Dictionary:
	return GeoData.relief_for(bbox)

func _draw_relief(mr: Rect2) -> void:
	if not layers.has("terrain"):
		draw_rect(mr, Color(0.80, 0.77, 0.68))
		return
	# 分层铺底：global 粗底图铺满视野，zg 细底图只画与视野相交的那一块。
	# 旧写法把“相交子区域”拉伸到整幅图，一旦视野跨出图层范围就会错位或留白。
	var drew := false
	for layer in GeoData.relief_layers:
		var d: Dictionary = layer
		var lb: Array = d.get("bbox", [])
		if lb.size() < 4:
			continue
		# 预演会切到更小的视野；如果细底图没有完整覆盖这个视野，就只用全域底图，
		# 否则会在 106.3° 附近留下一条明显的图层接缝，像“半边地图”。
		if rehearsal_beat >= 0 and str(d.get("id", "")) == "zg":
			var inside := float(bbox[0]) >= float(lb[0]) and float(bbox[1]) >= float(lb[1]) \
				and float(bbox[2]) <= float(lb[2]) and float(bbox[3]) <= float(lb[3])
			if not inside:
				continue
		var tex := GeoData.relief_texture_by_id(str(d.get("id", "global")))
		if tex == null:
			continue
		var ix0 := maxf(float(bbox[0]), float(lb[0]))
		var ix1 := minf(float(bbox[2]), float(lb[2]))
		var iy0 := maxf(float(bbox[1]), float(lb[1]))
		var iy1 := minf(float(bbox[3]), float(lb[3]))
		if ix1 <= ix0 or iy1 <= iy0:
			continue
		var iw := float(d.get("width", 1))
		var ih := float(d.get("height", 1))
		var su := iw / maxf(0.0001, float(lb[2]) - float(lb[0]))
		var sv := ih / maxf(0.0001, float(lb[3]) - float(lb[1]))
		var src := Rect2((ix0 - float(lb[0])) * su, (float(lb[3]) - iy1) * sv,
			(ix1 - ix0) * su, (iy1 - iy0) * sv)
		var dx0 := mr.position.x + (ix0 - float(bbox[0])) / (float(bbox[2]) - float(bbox[0])) * mr.size.x
		var dx1 := mr.position.x + (ix1 - float(bbox[0])) / (float(bbox[2]) - float(bbox[0])) * mr.size.x
		var dy0 := mr.position.y + (float(bbox[3]) - iy1) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		var dy1 := mr.position.y + (float(bbox[3]) - iy0) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		draw_texture_rect_region(tex, Rect2(dx0, dy0, dx1 - dx0, dy1 - dy0), src, Color(1, 1, 1, 1) if drew == false else Color(1, 0.99, 0.95, 0.86))
		drew = true
	if not drew:
		draw_rect(mr, Color(0.80, 0.77, 0.68))
		return
	# 暖赭罩染：让山体阴影与三维地形同调，像手工设色的历史地图
	draw_rect(mr, Color(0.72, 0.58, 0.34, 0.22))
	# 低地（河谷）略偏橄榄绿，高坡偏暖赭
	draw_rect(mr, Color(0.40, 0.42, 0.26, 0.10))

func _draw_graticule(mr: Rect2) -> void:
	var span := float(bbox[2]) - float(bbox[0])
	var step := 0.5
	if span < 0.45:
		step = 0.1
	elif span < 1.1:
		step = 0.25
	elif span < 2.0:
		step = 0.5
	else:
		step = 1.0
	var lon := ceilf(float(bbox[0]) / step) * step
	while lon < float(bbox[2]):
		var x := mr.position.x + (lon - float(bbox[0])) / span * mr.size.x
		draw_line(Vector2(x, mr.position.y), Vector2(x, mr.end.y), Color(0.30, 0.26, 0.20, 0.16), 1.0)
		_txt(Vector2(x + 3, mr.position.y + 13), "%.2f°E" % lon, 10, Color(0.25, 0.22, 0.17, 0.55))
		lon += step
	var lat := ceilf(float(bbox[1]) / step) * step
	while lat < float(bbox[3]):
		var y := mr.position.y + (float(bbox[3]) - lat) / (float(bbox[3]) - float(bbox[1])) * mr.size.y
		draw_line(Vector2(mr.position.x, y), Vector2(mr.end.x, y), Color(0.30, 0.26, 0.20, 0.16), 1.0)
		_txt(Vector2(mr.position.x + 4, y - 4), "%.2f°N" % lat, 10, Color(0.25, 0.22, 0.17, 0.55))
		lat += step

func _draw_rivers(mr: Rect2) -> void:
	var clip_rect := mr.grow(-2.0)
	for seg in GeoData.rivers:
		var d: Dictionary = seg
		var pts: Array = d.get("pts", [])
		if pts.size() < 2:
			continue
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			if a.size() < 2 or b.size() < 2:
				continue
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, clip_rect)
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			# 河岸深色双线 + 青绿水面 + 高光，保证河与谷可辨
			draw_line(ca, cb, Color(0.16, 0.28, 0.30, 0.85), 6.0)
			draw_line(ca, cb, RIVER, 3.6)
			draw_line(ca, cb, Color(0.62, 0.80, 0.82, 0.85), 1.1)

func _draw_routes(mr: Rect2) -> void:
	for r in GeoData.routes_at(time_sort):
		var d: Dictionary = r
		var side := str(d.get("side", "red"))
		if side == "red" and not layers.has("red_ops"):
			continue
		if side == "kmt" and not layers.has("kmt_ops"):
			continue
		var pts: Array = d.get("points", [])
		var col := RED if side == "red" else BLUE
		var drawn := 0
		var prev := Vector2.ZERO
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, mr.grow(-1.0))
			if clipped.is_empty():
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_line(ca, cb, Color(col.r, col.g, col.b, 0.30), 9.0)
			draw_line(ca, cb, col, 4.6)
			last_a = ca
			last_b = cb
			prev = cb
			drawn += 1
		if drawn > 0:
			_arrowhead(last_b, last_b - last_a, col)
			var mid := (last_a + last_b) * 0.5
			var lab := str(d.get("label", d.get("note", "")))
			if lab.length() > 26:
				lab = lab.substr(0, 26) + "…"
			if lab != "" and not compact:
				_label(mid + Vector2(6, -8), lab, col.darkened(0.15), 10)

# ---------------------------------------------------------------- 全局态势（四渡赤水）

func set_access_state(s: Dictionary) -> void:
	access_state = GeoData.map_access(s)
	layers = (access_state.get("layers", ["terrain"]) as Array).duplicate()
	time_sort = float(access_state.get("time_sort", 8.0))
	chapter_id = str(access_state.get("chapter_id", "N1_zunyi"))
	queue_redraw()

func _visible_campaign() -> Array:
	return GeoData.campaign_visible(_campaign_access_state())


func _campaign_access_state() -> Dictionary:
	var st: Dictionary = access_state if not access_state.is_empty() else {"chapter_id": chapter_id, "time_sort": time_sort, "layers": layers}
	# 前三个阶段以地形为主；一旦学生揭示史实，二维读图应能显示已完成的渡河阶段，
	# 否则会出现“已揭示二渡、右侧仍写后续未开放”的自相矛盾。
	if bool(st.get("stage_revealed", false)):
		var active: Array = st.get("layers", []) as Array
		if not active.has("red_ops"):
			var st2 := st.duplicate(true)
			var active2: Array = active.duplicate()
			active2.append("red_ops")
			st2["layers"] = active2
			st = st2
	return st

func _draw_campaign_places(mr: Rect2) -> void:
	_draw_locations(mr)

func _label_place(pos: Vector2, text: String, color: Color, size_px: int) -> bool:
	if text == "":
		return false
	var w := _text_width(text, size_px) + 6.0
	var h := float(size_px) + 5.0
	var candidates := [
		Vector2(8, -size_px - 2), Vector2(-w - 8, -size_px - 2),
		Vector2(8, 6), Vector2(-w - 8, 6),
		Vector2(8, -h * 0.5), Vector2(-w - 8, -h * 0.5),
		Vector2(8, -h - 8), Vector2(-w - 8, -h - 8),
	]
	for off in candidates:
		var r := Rect2(pos + off, Vector2(w, h))
		if not _label_bounds.encloses(r):
			continue
		var clash := false
		for other in _placed:
			if (other as Rect2).grow(1.0).intersects(r):
				clash = true
				break
		if clash:
			continue
		_draw_label_box(r.position, text, color, size_px)
		_placed.append(r)
		return true
	return false

func _draw_label_box(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	var w := _text_width(text, size_px) + 6.0
	var h := float(size_px) + 5.0
	var r := Rect2(pos, Vector2(w, h))
	draw_rect(r, Color(0.965, 0.935, 0.855, 0.94))
	draw_rect(r, Color(0.42, 0.34, 0.22, 0.38), false, 0.7)
	_txt(r.position + Vector2(3, float(size_px) - 1), text, size_px, color)

## 近河小地名（九溪口等）与相邻渡口过近，自动避让会放不下；用引线把
## 标签移到空白处，保证任务卡要求“在桌 A 找到”的地名确实可见。
func _label_with_leader(p: Vector2, text: String, off: Vector2) -> void:
	var w := _text_width(text, 16) + 6.0
	var h := 21.0
	var lp := p + off
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p + Vector2(-w - off.x, off.y)
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p + Vector2(off.x, -h - 8)
	if not _label_bounds.encloses(Rect2(lp, Vector2(w, h))):
		lp = p - Vector2(w * 0.5, h + 8)
	var r := Rect2(lp, Vector2(w, h))
	var attach := Vector2(clampf(p.x, r.position.x, r.end.x), r.position.y if p.y < r.position.y else r.end.y)
	draw_line(p, attach, Color(0.42, 0.34, 0.22, 0.55), 1.0)
	_draw_label_box(lp, text, INK, 16)
	_placed.append(r)

func _arrowhead(tip: Vector2, dir: Vector2, col: Color, length := 15.0, half_width := 7.0) -> void:
	if dir.length() < 0.5:
		return
	var d := dir.normalized()
	var n := Vector2(-d.y, d.x)
	var p := PackedVector2Array([
		tip + d * length,
		tip - d * 2.0 + n * half_width,
		tip - d * 2.0 - n * half_width,
	])
	draw_colored_polygon(p, col)

func _partial_points(pts: Array, fraction: float) -> Array:
	if fraction >= 0.999 or pts.size() < 2:
		return pts
	var total := 0.0
	for i in range(1, pts.size()):
		total += Vector2(float(pts[i][0]), float(pts[i][1])).distance_to(
			Vector2(float(pts[i - 1][0]), float(pts[i - 1][1])))
	if total <= 0.001:
		return pts
	var budget := total * clampf(fraction, 0.0, 1.0)
	var out: Array = [pts[0]]
	var used := 0.0
	for i in range(1, pts.size()):
		var a := Vector2(float(pts[i - 1][0]), float(pts[i - 1][1]))
		var b := Vector2(float(pts[i][0]), float(pts[i][1]))
		var seg := a.distance_to(b)
		if used + seg <= budget:
			out.append(pts[i])
			used += seg
		else:
			var t := (budget - used) / maxf(seg, 0.0001)
			out.append([lerpf(a.x, b.x, t), lerpf(a.y, b.y, t)])
			break
	return out

## 敌军虚线不是静止装饰：用相位偏移让短划缓慢向前走，方向比静态箭头更好读。
func _draw_marching_dashes(a: Vector2, b: Vector2, col: Color, width: float,
		dash: float, gap: float, phase: float) -> void:
	var length := a.distance_to(b)
	if length < 0.5:
		return
	var dir := (b - a) / length
	var step := dash + gap
	var t := fmod(phase, step) - step
	while t < length:
		var s := maxf(t, 0.0)
		var e := minf(t + dash, length)
		if e > s:
			draw_line(a + dir * s, a + dir * e, col, width, true)
		t += step

func _draw_actions(mr: Rect2) -> void:
	var shown := 0
	for a in GeoData.actions_in_view(time_sort, bbox):
		var d: Dictionary = a
		var side := str(d.get("side", "red"))
		if side == "red" and not layers.has("red_ops"):
			continue
		if side == "kmt" and not layers.has("kmt_ops"):
			continue
		var loc := GeoData.action_location(d)
		if loc.is_empty():
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		var col := RED if side == "red" else BLUE
		var dir := -1.0 if side == "red" else 1.0
		var poly := PackedVector2Array([
			p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0),
		])
		draw_colored_polygon(poly, col)
		draw_polyline(PackedVector2Array([p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0), p + Vector2(0, -13 * dir)]), col.darkened(0.3), 0.8)
		if shown < 7 and scope == "event" and not compact:
			var unit := str(d.get("unit", ""))
			if unit.length() > 12:
				unit = unit.substr(0, 12) + "…"
			_label(p + Vector2(11, -7), unit, col.darkened(0.2), 10)
		shown += 1

func _draw_battles(mr: Rect2) -> void:
	if not layers.has("battle_sites"):
		return
	for bs in GeoData.battle_sites(time_sort):
		var d: Dictionary = bs
		var loc := GeoData.location(str(d.get("location", "")))
		if loc.is_empty():
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		draw_line(p + Vector2(-7, -7), p + Vector2(7, 7), GOLD.darkened(0.28), 2.4)
		draw_line(p + Vector2(7, -7), p + Vector2(-7, 7), GOLD.darkened(0.28), 2.4)
		_label(p + Vector2(10, 14), str(d.get("label", "")), GOLD.darkened(0.35), 10)

# ---------------------------------------------------------------- 国民党军兵线

func _draw_enemy_overview(mr: Rect2) -> void:
	if not enemy_allowed or not show_enemy or not layers.has("kmt_ops"):
		return
	var beat := current_rehearsal()
	var t := float(beat.get("time", 99.0)) if not beat.is_empty() else 99.0
	var action_ids: Array = beat.get("enemy_actions", []) if not beat.is_empty() else []
	var route_ids: Array = beat.get("enemy_routes", []) if not beat.is_empty() else []
	var labels: Dictionary = beat.get("enemy_labels", {}) if not beat.is_empty() else {}
	var route_labels: Dictionary = beat.get("enemy_route_labels", {}) if not beat.is_empty() else {}
	var default_labels := {"K1": "敌周浑元·碉堡", "K2": "敌黔军·新场", "K3": "敌周浑元·碉堡"}
	# 先画线，再画点，最后放标签；红方路线随后覆盖，避免蓝线压住渡河主线。
	for raw in GeoData.routes_at(t):
		var r: Dictionary = raw
		if str(r.get("side", "red")) != "kmt":
			continue
		if not route_ids.is_empty() and not route_ids.has(str(r.get("event", ""))):
			continue
		var rid := str(r.get("event", ""))
		var rlab := ""
		if not beat.is_empty():
			rlab = str(route_labels.get(rid, ""))
		_draw_enemy_route(r, mr, rlab)
	for raw in GeoData.actions_at(t):
		var a: Dictionary = raw
		if str(a.get("side", "red")) != "kmt":
			continue
		if not action_ids.is_empty() and not action_ids.has(str(a.get("id", ""))):
			continue
		var loc := GeoData.action_location(a)
		if loc.is_empty():
			continue
		# 全域总览不再给同一驻地叠两枚 K1/K3 标签；预演节拍仍按指定 ID 显示。
		if beat.is_empty() and str(a.get("id", "")) == "K3":
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		if not mr.has_point(p):
			continue
		# 钢蓝方框 + 外圈：像地图上的“碉堡/驻军”符号，和红军的三角箭头区分。
		draw_circle(p, 17.0, Color(BLUE.r, BLUE.g, BLUE.b, 0.10))
		draw_arc(p, 17.0, 0, TAU, 40, Color(BLUE.r, BLUE.g, BLUE.b, 0.38), 1.2)
		draw_rect(Rect2(p - Vector2(7, 7), Vector2(14, 14)), BLUE)
		draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), Color(0.96, 0.94, 0.87))
		var text := str(labels.get(str(a.get("id", "")), default_labels.get(str(a.get("id", "")), a.get("unit", ""))))
		if text.length() > 14:
			text = text.substr(0, 14) + "…"
		var lp := p + Vector2(12, 22)
		if beat.is_empty() and str(a.get("id", "")) == "K1":
			# 总览里鲁班场东侧紧邻苟坝标签，敌军注记放左下，避开红色 C3 进路线。
			lp = p + Vector2(-_text_width(text, 11) - 18, 24)
		_label_small(lp, text, BLUE.darkened(0.18), 11)

func _draw_enemy_route(r: Dictionary, mr: Rect2, label_text: String = "") -> void:
	var pts: Array = r.get("points", [])
	if pts.size() < 2:
		return
	var last_a := Vector2.ZERO
	var last_b := Vector2.ZERO
	var drew := false
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var pa := _p(float(a[0]), float(a[1]), mr)
		var pb := _p(float(b[0]), float(b[1]), mr)
		var clipped := _clip(pa, pb, mr.grow(-1.0))
		if clipped.size() != 2:
			continue
		var ca: Vector2 = clipped[0]
		var cb: Vector2 = clipped[1]
		draw_line(ca, cb, Color(BLUE.r, BLUE.g, BLUE.b, 0.22), 8.0)
		_draw_marching_dashes(ca, cb, Color(BLUE.r, BLUE.g, BLUE.b, 0.92), 2.8, 7.0, 6.0, _anim * 26.0)
		last_a = ca
		last_b = cb
		drew = true
	if not drew:
		return
	_arrowhead(last_b, last_b - last_a, BLUE)
	var lab := label_text
	if lab.length() > 24:
		lab = lab.substr(0, 24) + "…"
	if lab != "" and not compact:
		_label_small((last_a + last_b) * 0.5 + Vector2(8, -14), lab, BLUE.darkened(0.12), 11)

func _draw_rehearsal_red(mr: Rect2) -> void:
	var beat := current_rehearsal()
	if beat.is_empty():
		return
	var t := float(beat.get("time", 99.0))
	var action_ids: Array = beat.get("red_actions", []) as Array
	var route_ids: Array = beat.get("red_routes", []) as Array
	var labels: Dictionary = beat.get("red_labels", {}) as Dictionary
	var route_labels: Dictionary = beat.get("red_route_labels", {}) as Dictionary
	var tone := RED
	if str(beat.get("id", "")) == "B2":
		# 三渡拍的红线就是 C3；与总览四色图例保持同一颜色。
		tone = _campaign_color("C3")
	for raw in GeoData.routes_at(t):
		var r: Dictionary = raw
		if str(r.get("side", "red")) != "red":
			continue
		var rid := str(r.get("event", ""))
		if route_ids.is_empty() or not route_ids.has(rid):
			continue
		_draw_red_beat_route(r, mr, str(route_labels.get(rid, "")), tone)
	for raw in GeoData.actions_at(t):
		var a: Dictionary = raw
		if str(a.get("side", "red")) != "red":
			continue
		var aid := str(a.get("id", ""))
		if action_ids.is_empty() or not action_ids.has(aid):
			continue
		var loc := GeoData.action_location(a)
		if loc.is_empty():
			continue
		var p := _p(float(loc.get("lon", 0.0)), float(loc.get("lat", 0.0)), mr)
		if not mr.has_point(p):
			continue
		var dir := -1.0
		var poly := PackedVector2Array([
			p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0),
		])
		draw_colored_polygon(poly, tone)
		draw_polyline(PackedVector2Array([p + Vector2(0, -13 * dir), p + Vector2(9 * dir, 0),
			p, p + Vector2(-9 * dir, 0), p + Vector2(0, -13 * dir)]), tone.darkened(0.3), 0.8)
		var text := str(labels.get(aid, a.get("title", "")))
		if text.length() > 16:
			text = text.substr(0, 16) + "…"
		if not text.is_empty():
			var tw := _text_width(text, 11) + 10.0
			_label_small(p + Vector2(-tw - 12, -26), text, tone.darkened(0.12), 11)

func _draw_red_beat_route(r: Dictionary, mr: Rect2, label_text: String, tone: Color = RED) -> void:
	var pts: Array = r.get("points", [])
	if rehearsal_beat >= 0:
		pts = _partial_points(pts, _reveal)
	if pts.size() < 2:
		return
	var pulse := 1.0 + 0.10 * sin(_anim * 4.4)
	var glow := 0.24 + 0.10 * (0.5 + 0.5 * sin(_anim * 4.0))
	var last_a := Vector2.ZERO
	var last_b := Vector2.ZERO
	var drew := false
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var pa := _p(float(a[0]), float(a[1]), mr)
		var pb := _p(float(b[0]), float(b[1]), mr)
		var clipped := _clip(pa, pb, mr.grow(-1.0))
		if clipped.size() != 2:
			continue
		var ca: Vector2 = clipped[0]
		var cb: Vector2 = clipped[1]
		draw_line(ca, cb, Color(tone.r, tone.g, tone.b, glow), 11.0 * pulse)
		draw_line(ca, cb, tone, 4.8 * pulse)
		last_a = ca
		last_b = cb
		drew = true
	if not drew:
		return
	_arrowhead(last_b, last_b - last_a, tone)
	if label_text != "":
		_label_small((last_a + last_b) * 0.5 + Vector2(8, 22), label_text, tone.darkened(0.12), 11)

func _draw_rehearsal_overlay(mr: Rect2) -> void:
	var beat := current_rehearsal()
	if beat.is_empty():
		return
	# 原计划箭头：告诉学生“不是没有别的路”，而是这条路在 3/11 被否决。
	var rejected: Dictionary = beat.get("rejected", {}) as Dictionary
	if not rejected.is_empty():
		var rp: Array = rejected.get("points", [])
		if rehearsal_beat >= 0:
			rp = _partial_points(rp, _reveal)
		var last := Vector2.ZERO
		var mid := Vector2.ZERO
		for i in range(rp.size() - 1):
			var a: Array = rp[i]
			var b: Array = rp[i + 1]
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, mr.grow(-1.0))
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_dashed_line(ca, cb, Color(0.42, 0.30, 0.22, 0.60), 2.0, 5.0, true, true)
			mid = (ca + cb) * 0.5
			last = cb
		if last != Vector2.ZERO:
			draw_line(last + Vector2(-7, -7), last + Vector2(7, 7), Color(0.55, 0.19, 0.14, 0.95), 2.6)
			draw_line(last + Vector2(7, -7), last + Vector2(-7, 7), Color(0.55, 0.19, 0.14, 0.95), 2.6)
			_label_small(mid + Vector2(8, 18), str(rejected.get("label", "取消")), Color(0.48, 0.22, 0.16), 11)
	# 态势示意箭头：粗、淡、带“示意”字样，和可考路线分开。
	for raw in beat.get("intent_arrows", []):
		var arrow: Dictionary = raw
		var pts: Array = arrow.get("points", [])
		if pts.size() < 2:
			continue
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		var mid := Vector2.ZERO
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var pa := _p(float(a[0]), float(a[1]), mr)
			var pb := _p(float(b[0]), float(b[1]), mr)
			var clipped := _clip(pa, pb, mr.grow(-1.0))
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			draw_line(ca, cb, Color(BLUE.r, BLUE.g, BLUE.b, 0.16), 13.0)
			_draw_marching_dashes(ca, cb, Color(BLUE.r, BLUE.g, BLUE.b, 0.66), 4.2, 10.0, 8.0, _anim * 30.0)
			last_a = ca
			last_b = cb
			mid = (ca + cb) * 0.5
		if last_b != Vector2.ZERO:
			_arrowhead(last_b, last_b - last_a, Color(BLUE.r, BLUE.g, BLUE.b, 0.78))
			var loff: Array = arrow.get("label_offset", [10, 18]) as Array
			var lv := Vector2(float(loff[0]), float(loff[1])) if loff.size() >= 2 else Vector2(10, 18)
			_label_small(mid + lv, str(arrow.get("label", "态势示意")), BLUE.darkened(0.10), 11)

func _draw_campaign_routes(mr: Rect2) -> void:
	if scope != "global":
		return
	var st := _campaign_access_state()
	var segments := GeoData.campaign_route_segments(st)
	if segments.is_empty():
		return
	var allowed: Array = []
	var focus_route := ""
	if rehearsal_beat >= 0:
		var beat: Dictionary = ENEMY_BEATS[rehearsal_beat]
		allowed = beat.get("campaign_routes", []) as Array
		focus_route = str(beat.get("focus_campaign_route", ""))
		# 先铺一层“上一拍/下一拍”的淡线。单拍聚焦不是把全图抹掉：
		# 学生的眼睛仍需要看见四渡之间的相对位置，只是不该和当前拍抢。
		for raw in segments:
			var gseg: Dictionary = raw
			var gid := str(gseg.get("route_id", ""))
			if allowed.has(gid):
				continue
			if focus_route != "" and gid == focus_route:
				continue
			_draw_campaign_ghost_segment(gseg, mr)
	for raw in segments:
		var seg: Dictionary = raw
		var route_id := str(seg.get("route_id", ""))
		if rehearsal_beat >= 0 and (allowed.is_empty() or not allowed.has(route_id)):
			continue
		var pts: Array = seg.get("points", []) as Array
		if rehearsal_beat >= 0:
			pts = _partial_points(pts, _reveal)
		if pts.size() < 2:
			continue
		var style := _campaign_style(route_id)
		var route_col: Color = style.get("col", RED)
		var route_offset: float = float(style.get("offset", 0.0))
		var last_a := Vector2.ZERO
		var last_b := Vector2.ZERO
		var drew := false
		var pulse := 1.0 + 0.08 * sin(_anim * 4.4)
		var width := (5.6 if rehearsal_beat < 0 else 6.4) * pulse
		# 屏幕坐标的轻微法向错位只用于同走廊分流；不改变经纬数据。
		var offset_vec := Vector2.ZERO
		if pts.size() >= 2:
			var p0 := _p(float(pts[0][0]), float(pts[0][1]), mr)
			var pn := _p(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]), mr)
			if pn.distance_to(p0) > 2.0 and absf(route_offset) > 0.1:
				var tangent := (pn - p0).normalized()
				offset_vec = Vector2(-tangent.y, tangent.x) * route_offset
		for i in range(1, pts.size()):
			var a := _p(float(pts[i - 1][0]), float(pts[i - 1][1]), mr) + offset_vec
			var b := _p(float(pts[i][0]), float(pts[i][1]), mr) + offset_vec
			var clipped := _clip(a, b, mr)
			if clipped.size() != 2:
				continue
			var ca: Vector2 = clipped[0]
			var cb: Vector2 = clipped[1]
			# 深色描边先铺底，再压亮色，避免在黄褐地形上糊成一条暗红线。
			draw_line(ca, cb, Color(0.16, 0.12, 0.08, 0.58), width + 4.0, true)
			draw_line(ca, cb, route_col, width, true)
			last_a = ca
			last_b = cb
			drew = true
		if not drew:
			continue
		# 末端箭头与新式粗线匹配；中间再加一枚小箭头，读图时不必猜方向。
		_arrowhead(last_b, last_b - last_a, route_col, 20.0, 10.0)
		if pts.size() >= 4:
			var mid_i := int(pts.size() * 0.55)
			var ma := _p(float(pts[mid_i - 1][0]), float(pts[mid_i - 1][1]), mr) + offset_vec
			var mb := _p(float(pts[mid_i][0]), float(pts[mid_i][1]), mr) + offset_vec
			if mr.has_point(ma) and mr.has_point(mb):
				_arrowhead(mb, mb - ma, route_col, 13.0, 6.2)
		if rehearsal_beat >= 0:
			var clabels: Dictionary = ENEMY_BEATS[rehearsal_beat].get("campaign_labels", {}) as Dictionary
			if clabels.has(route_id):
				_label_small(last_b + Vector2(34, 26), str(clabels.get(route_id, "")), route_col.darkened(0.10), 11)
		if chapter_id == "N7_sidu" and route_id == "C4":
			var start := _p(float(pts[0][0]), float(pts[0][1]), mr) + offset_vec
			if mr.has_point(start):
				draw_circle(start, 5.0, route_col)
				draw_circle(start, 2.0, PAPER.lightened(0.2))
				_label(start + Vector2(8, 18), "西岸集结", route_col.darkened(0.12), 13)


func _draw_campaign_ghost_segment(seg: Dictionary, mr: Rect2) -> void:
	var pts: Array = seg.get("points", []) as Array
	if pts.size() < 2:
		return
	var route_id := str(seg.get("route_id", ""))
	var style := _campaign_style(route_id)
	var route_col: Color = style.get("col", RED)
	var route_offset: float = float(style.get("offset", 0.0))
	var offset_vec := Vector2.ZERO
	var p0 := _p(float(pts[0][0]), float(pts[0][1]), mr)
	var pn := _p(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]), mr)
	if pn.distance_to(p0) > 2.0 and absf(route_offset) > 0.1:
		var tangent := (pn - p0).normalized()
		offset_vec = Vector2(-tangent.y, tangent.x) * route_offset
	var ghost := Color(route_col.r, route_col.g, route_col.b, 0.22)
	for i in range(1, pts.size()):
		var a := _p(float(pts[i - 1][0]), float(pts[i - 1][1]), mr) + offset_vec
		var b := _p(float(pts[i][0]), float(pts[i][1]), mr) + offset_vec
		var clipped := _clip(a, b, mr)
		if clipped.size() != 2:
			continue
		var ca: Vector2 = clipped[0]
		var cb: Vector2 = clipped[1]
		draw_line(ca, cb, Color(0.16, 0.12, 0.08, 0.08), 5.0, true)
		draw_line(ca, cb, ghost, 2.4, true)

func _campaign_style(route_id: String) -> Dictionary:
	# 黑板书式的四色分线：先分清“哪一渡”，再读方向；颜色不是史料信息。
	match route_id:
		"C1":
			return {"col": Color(0.80, 0.17, 0.11, 1.0), "offset": 0.0, "label": "① 一渡 1/29"}
		"C2":
			return {"col": Color(0.88, 0.55, 0.05, 1.0), "offset": 0.0, "label": "② 二渡 2/18—21"}
		"C3":
			return {"col": Color(0.63, 0.22, 0.50, 1.0), "offset": 0.0, "label": "③ 三渡 3/16—17"}
		"C4":
			return {"col": Color(0.05, 0.42, 0.30, 1.0), "offset": 0.0, "label": "④ 四渡 3/21—22"}
	return {"col": RED, "offset": 0.0, "label": "红军主纵队"}


func _campaign_color(route_id: String) -> Color:
	return _campaign_style(route_id).get("col", RED)


func _campaign_short(route_id: String) -> String:
	return str(_campaign_style(route_id).get("label", "红军主纵队"))


func _draw_campaign(mr: Rect2) -> void:
	if scope != "global":
		return
	if rehearsal_beat >= 0:
		return
	for item in _visible_campaign():
		var event: Dictionary = item
		var order := int(event.get("order", 0))
		var route_id := "C%d" % order
		var stage_col := _campaign_color(route_id)
		var ids: Array = event.get("crossings", [])
		var primary := str(event.get("primary_crossing", ""))
		if primary == "" and not ids.is_empty():
			primary = str(ids[0])
		if primary == "":
			continue
		var place := GeoData.location(primary)
		if place.is_empty():
			continue
		var p := _p(float(place.get("lon", 0)), float(place.get("lat", 0)), mr)
		if not mr.has_point(p):
			continue
		# One stage badge per event. 2 and 4 share the Taiping area: 2 sits on the
		# C2 approach west of the label, 4 sits on the short C4 line toward
		# 二郎滩. This avoids stacking 1/2 above 土城 and keeps 2 off the C4 line.
		var offset := Vector2(-40, 12) if order == 2 else (Vector2(26, 24) if order == 4 else Vector2(-22, -22))
		# 徽标与本阶段关注点同一渡口时，向外再让一圈，避免盖住关注圆环。
		if primary == focus_id and offset.length() > 0.1:
			offset = offset.normalized() * 46.0
		var badge := p + offset
		draw_line(p, badge, stage_col, 2.0)
		draw_circle(badge, 13, PAPER.lightened(0.2))
		draw_arc(badge, 13, 0, TAU, 32, stage_col, 2.6)
		_txt(badge + Vector2(-5, 6), str(order), 18, stage_col)
		_placed.append(Rect2(badge - Vector2(15, 15), Vector2(30, 30)))

func _draw_locations(mr: Rect2) -> void:
	for l in GeoData.locations_in(bbox):
		var d: Dictionary = l
		if str(d.get("location_id", "")) == focus_id:
			continue
		var p := _p(float(d.get("lon", 0.0)), float(d.get("lat", 0.0)), mr)
		var precise := str(d.get("precision", "")).find("推定") < 0
		draw_circle(p, 3.2, Color(0.42, 0.32, 0.18) if precise else Color(0.52, 0.48, 0.40))
		draw_circle(p, 1.2, Color(0.96, 0.93, 0.84))
		var name := str(d.get("name", ""))
		if not precise:
			name += "（推定）"
		if compact and not ["gouba", "dagu_xinchang", "lubanchang", "maotai", "tucheng", "zunyi_site"].has(str(d.get("location_id", ""))):
			continue
		if str(d.get("location_id", "")) == "jiuxikou":
			# 1/29 一渡阶段还没有二渡的九溪口事象；只保留地理点，不提前放
			# 这个后阶段渡口的名称。
			if chapter_id in ["N1_zunyi", "N2_tucheng"]:
				continue
			_label_with_leader(p, name, Vector2(76, -42))
			continue
		_label_place(p, name, INK, 16)

func _draw_focus(mr: Rect2) -> void:
	if focus_id == "":
		return
	var l := GeoData.location(focus_id)
	if l.is_empty():
		return
	if not GeoData.bbox_contains(bbox, float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), 0.02):
		return
	var p := _p(float(l.get("lon", 0.0)), float(l.get("lat", 0.0)), mr)
	draw_arc(p, 12.0, 0, TAU, 40, Color(0.72, 0.16, 0.10, 0.95), 2.4)
	draw_arc(p, 17.0, 0, TAU, 40, Color(0.72, 0.16, 0.10, 0.45), 1.0)
	_label_place(p, GeoData.focus_name(focus_id), INK, 16)
	# 关注点名称固定在地图左上角；贴着圆环放会压住渡口、徽标与路线。
	var note := "◎ 当前关注：%s" % GeoData.focus_name(focus_id)
	var nw := _text_width(note, 16) + 14.0
	var nr := Rect2(mr.position + Vector2(12, 12), Vector2(nw, 27))
	draw_rect(nr, Color(0.96, 0.94, 0.87, 0.94))
	draw_rect(nr, Color(0.72, 0.16, 0.10, 0.55), false, 1.0)
	_txt(nr.position + Vector2(7, 16), note, 16, RED.darkened(0.2))

func _draw_map_frame(mr: Rect2) -> void:
	draw_rect(mr, INK, false, 1.8)
	draw_rect(mr.grow(3.0), Color(0.30, 0.25, 0.19, 0.35), false, 1.0)
	# 指北针
	var n := mr.end - Vector2(26, 26)
	draw_line(n, n + Vector2(0, -24), INK, 1.6)
	draw_colored_polygon(PackedVector2Array([n + Vector2(0, -31), n + Vector2(-5, -20), n + Vector2(5, -20)]), INK)
	_txt(n + Vector2(-3, 12), "N", 11, INK)
	# 比例尺
	var span_km := GeoData.bbox_span_km(bbox)
	var km := 20.0
	if span_km < 40:
		km = 10.0
	elif span_km > 140:
		km = 50.0
	var px := km / maxf(0.001, span_km) * mr.size.x
	var s0 := mr.position + Vector2(14, mr.size.y - 14)
	draw_line(s0, s0 + Vector2(px, 0), INK, 2.2)
	draw_line(s0 + Vector2(0, -4), s0 + Vector2(0, 4), INK, 1.4)
	draw_line(s0 + Vector2(px, -4), s0 + Vector2(px, 4), INK, 1.4)
	_txt(s0 + Vector2(px + 6, 4), "%d km" % int(km), 10, INK)

func _draw_legend(_mr: Rect2) -> void:
	var x := size.x - 342.0
	var y := 124.0
	draw_rect(Rect2(x - 14, 98, 326, size.y - 156), Color(0.96, 0.94, 0.87, 0.98))
	_txt(Vector2(x, y), "怎么看这张图", 21, INK)
	y += 34
	_txt(Vector2(x, y + 2), "红军路线（四种颜色）", 15, INK)
	y += 24
	for i in 4:
		var rid: String = ["C1", "C2", "C3", "C4"][i]
		var col := _campaign_color(rid)
		var lx := x + float(i % 2) * 158.0
		var ly := y + float(int(i / 2)) * 24.0 + 2.0
		draw_line(Vector2(lx, ly - 4), Vector2(lx + 20, ly - 4), col, 5.0, true)
		_txt(Vector2(lx + 26, ly), _campaign_short(rid), 13, INK)
	y += 48
	if enemy_allowed and show_enemy:
		_legend_line(x, y, BLUE, "⇢", "敌军兵线 / 增援（示意）"); y += 26
	_legend_line(x, y, RIVER, "〜", "河道 · OpenStreetMap"); y += 28
	_legend_line(x, y, INK, "•", "地点（现代位置；灰点是推测）"); y += 28
	_legend_line(x, y, RED, "◎", "当前重点"); y += 32
	var beat := current_rehearsal()
	if not beat.is_empty():
		_txt(Vector2(x, y), "%s  %s" % [str(beat.get("label", "")), str(beat.get("date", ""))], 19, INK); y += 28
		_txt(Vector2(x, y), str(beat.get("title", "")), 18, RED.darkened(0.12)); y += 24
		var plain := str(beat.get("plain", ""))
		if plain != "":
			draw_rect(Rect2(x - 6, y - 8, 320, 86), Color(0.99, 0.91, 0.68, 0.62))
			draw_rect(Rect2(x - 6, y - 8, 320, 86), Color(0.60, 0.43, 0.18, 0.45), false, 0.8)
			_txt(Vector2(x + 2, y + 10), "一句话看懂", 12, Color(0.42, 0.28, 0.12))
			_draw_wrapped(x + 4, y + 28, plain, 14, INK, 292.0, 19.0)
			y += 90
		var why: Dictionary = beat.get("why", {}) as Dictionary
		y = _draw_why(x, y, "敌人怎么动", str(why.get("enemy", "")), BLUE.darkened(0.08), 300.0)
		y = _draw_why(x, y, "红军怎么动", str(why.get("red", "")), RED.darkened(0.08), 300.0)
		y = _draw_why(x, y, "为什么这样走", str(why.get("choice", "")), GOLD.darkened(0.30), 300.0)
		if str(beat.get("small", "")) != "":
			y = _draw_why(x, y, "一个关键细节", str(beat.get("small", "")), Color(0.42, 0.26, 0.48), 300.0)
		y += 6
		_txt(Vector2(x, y), "哪些是确定的", 14, INK_SOFT); y += 22
		y = _draw_wrapped(x, y, "能查到的是敌军驻地和时间点；蓝虚线、箭头是示意，不是每天的行军 GPS。点位来自 %s。" % str(beat.get("source", "")), 13, INK_SOFT, 300.0, 19.0)
		return
	var events := _visible_campaign()
	if events.is_empty():
		_txt(Vector2(x, y), "本阶段先看地形与地点", 18, INK); y += 28
		_txt(Vector2(x, y), "渡河路线会在阶段完成后出现。", 16, INK_SOFT); y += 28
	else:
		for item in events:
			var event: Dictionary = item
			_txt(Vector2(x, y), "%d  %s · %s" % [int(event.get("order", 0)), str(event.get("title", "")), str(event.get("date_label", ""))], 17, RED); y += 26
			for line_index in (event.get("summary_lines", []) as Array).size():
				var line := str(event.get("summary_lines", [])[line_index])
				if line_index == 0:
					line = ("← " + line) if str(event.get("direction", "")) == "west" else (line + " →")
				_txt(Vector2(x + 8, y), str(line), 15, INK); y += 23
			y += 10
	if enemy_allowed and show_enemy:
		_txt(Vector2(x, y + 2), "预演怎么看", 17, INK); y += 24
		y = _draw_wrapped(x, y, "点上方「开始四渡预演」：先看敌军怎么动，再看红军怎么选，最后看一个关键细节怎样影响全局。", 14, INK_SOFT, 300.0, 20.0)
		y = _draw_wrapped(x, y, "蓝线是 3/10—3/16 可考要点的叠加，不是同一时刻的完整敌军态势。", 13, INK_SOFT, 300.0, 19.0)
		y += 4
	if chapter_id != "N7_sidu" and not events.is_empty():
		_txt(Vector2(x, y + 4), "一渡路线经太平渡—二郎滩走廊西转扎西，", 13, INK_SOFT); y += 21
		_txt(Vector2(x, y + 4), "不是在这两处渡河。", 13, INK_SOFT); y += 21
	_txt(Vector2(x, y + 4), "路线源：天地图“图”步长征路", 13, INK_SOFT); y += 22
	_txt(Vector2(x, y + 4), "源图审图号：GS（2026）5208号", 13, INK_SOFT); y += 24
	_txt(Vector2(x, y + 2), "按部队/日期分段；非逐日 GPS 轨迹", 14, INK_SOFT); y += 24
	_txt(Vector2(x, y + 2), "教学示意 · 非精确复原 · 非审图成果", 14, INK_SOFT); y += 24
	if chapter_id == "N7_sidu":
		_txt(Vector2(x, y + 2), "沙盘时间轴止于 3/18；3/21—22 为文字复盘。", 13, INK_SOFT); y += 21
		_txt(Vector2(x, y + 2), "四渡路线是复盘叠加线，不代表沙盘时轴推进。", 13, INK_SOFT); y += 21

func _draw_why(x: float, y: float, label: String, text: String, col: Color, max_w: float) -> float:
	draw_circle(Vector2(x + 4, y - 4), 3.2, col)
	_txt(Vector2(x + 12, y), label, 15, col); y += 22
	return _draw_wrapped(x + 4, y, text, 13, INK, max_w - 4.0, 19.0) + 18.0

func _draw_wrapped(x: float, y: float, text: String, size_px: int, color: Color, max_w: float, line_h: float) -> float:
	if text == "":
		return y
	var line := ""
	for i in text.length():
		var ch := text.substr(i, 1)
		if ch == "\n":
			_txt(Vector2(x, y + float(size_px)), line, size_px, color)
			y += line_h
			line = ""
			continue
		if _text_width(line + ch, size_px) > max_w and line != "":
			_txt(Vector2(x, y + float(size_px)), line, size_px, color)
			y += line_h
			line = ch
		else:
			line += ch
	if line != "":
		_txt(Vector2(x, y + float(size_px)), line, size_px, color)
		y += line_h
	return y

func _legend_line(x: float, y: float, col: Color, glyph: String, label: String) -> void:
	_txt(Vector2(x, y + 4), glyph, 15, col)
	_txt(Vector2(x + 26, y + 4), label, 16, INK_SOFT)

func _draw_footer(mr: Rect2) -> void:
	if compact:
		return
	var y := size.y - 26.0
	_txt(Vector2(26, y), "底图：AWS Terrain Tiles（DEM）· 河道：© OpenStreetMap contributors · 省界为今省界示意 · 地点为候选位置｜教学示意，非精确还原，非审图成果", 12, INK_SOFT)

func _draw_paper_texture() -> void:
	# 轻纸纹：等距细线，避免大面积纯色
	var y := 0.0
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(0.62, 0.55, 0.42, 0.035), 1.0)
		y += 4.0

# ---------------------------------------------------------------- 文本与裁剪

func _txt(pos: Vector2, text: String, size_px: int, color: Color) -> void:
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)

func _text_width(text: String, size_px: int) -> float:
	return _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x

func _label(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	if text == "":
		return
	var w := _text_width(text, size_px)
	var box := Rect2(pos + Vector2(-2, -size_px + 2), Vector2(w + 5, size_px + 3))
	draw_rect(box, Color(0.945, 0.915, 0.835, 0.72))
	_txt(pos, text, size_px, color)

## 小字号标签：给敌军/红军行动和路线用，自动夹在图纸内，避免跑出边框。
func _label_small(pos: Vector2, text: String, color: Color, size_px: int) -> void:
	if text == "":
		return
	var w := _text_width(text, size_px) + 7.0
	var h := float(size_px) + 5.0
	var p := pos
	if _label_bounds.size.x > 0.0:
		p.x = clampf(p.x, _label_bounds.position.x + 2.0, _label_bounds.end.x - w - 2.0)
		p.y = clampf(p.y, _label_bounds.position.y + float(size_px) + 2.0, _label_bounds.end.y - h - 2.0)
	draw_rect(Rect2(p + Vector2(-3, -float(size_px)), Vector2(w, h)), Color(0.955, 0.930, 0.850, 0.92))
	draw_rect(Rect2(p + Vector2(-3, -float(size_px)), Vector2(w, h)), Color(color.r, color.g, color.b, 0.25), false, 0.8)
	_txt(p, text, size_px, color)

## Liang-Barsky 线段裁剪，避免行动线越出图框
func _clip(a: Vector2, b: Vector2, r: Rect2) -> Array:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	var p: Array[float] = [-d.x, d.x, -d.y, d.y]
	var q: Array[float] = [a.x - r.position.x, r.end.x - a.x, a.y - r.position.y, r.end.y - a.y]
	for i in 4:
		if absf(p[i]) < 0.00001:
			if q[i] < 0.0:
				return []
		else:
			var t := q[i] / p[i]
			if p[i] < 0.0:
				t0 = maxf(t0, t)
			else:
				t1 = minf(t1, t)
			if t0 > t1:
				return []
	return [a + d * t0, a + d * t1]
