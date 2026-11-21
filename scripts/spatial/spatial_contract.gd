extends RefCounted
class_name SpatialContract
## V11 阶段二：三域空间契约（显式、可测试的坐标转换；不使用散落的 magic scale）。
##
## 三域定义：
##   geographic —— 经纬度（Vector2: lon, lat）+ 真实海拔高程（米）。历史地理定位与史料/时间轴数据的基准域，与场景缩放无关。
##   strategic  —— 缩比沙盘显示坐标（单位=km，y 含 ×3 竖向夸张；V09/V10 既有 world_map 域，不改动）。
##   immersive  —— 局部真实尺度（单位=米，1 unit = 1 m；y 为相对事件锚点的真实高差，无夸张）。
##
## 转换原则：strategic ↔ immersive 一律经由 geographic（反算经纬度+真实高程），
## 不做跨域直接线性缩放——沙盘竖向夸张使两域不存在全局仿射关系。
##
## 事件锚点：苟坝会议（与 locations_v09.json / gouba_meeting.gd 的 106.5649, 27.6524 一致）；
## 锚点高程 1099m 为 SRTM30 独立核查值（V101_evidence/dem_crosscheck_v101.json 留痕；三源 1096/1110/1099，最大差值 14m）。

const GOUBA_EVENT_ID := "gouba"
const GOUBA_ANCHOR_LON := 106.5649
const GOUBA_ANCHOR_LAT := 27.6524
const GOUBA_ANCHOR_ELEV_M := 1099.0

const STRATEGIC_V_EXAG := 3.0          # 与 world_map.gd / geo 缓存构建一致
const M_PER_KM := 1000.0

# 纬线/经线米每度（与 GeoMap 同一套公式，锚点纬度处取值）
static func km_per_deg_lonlat() -> Vector2:
	var lat := GOUBA_ANCHOR_LAT
	return Vector2(111.320 * cos(deg_to_rad(lat)), 111.133 - 0.559 * cos(2.0 * deg_to_rad(lat)))

## 事件锚点（事件→局部空间原点的绑定）
static func event_anchor(event_id: String) -> Dictionary:
	if event_id != GOUBA_EVENT_ID:
		return {}
	return {
		"event_id": GOUBA_EVENT_ID,
		"lonlat": Vector2(GOUBA_ANCHOR_LON, GOUBA_ANCHOR_LAT),
		"elev_m": GOUBA_ANCHOR_ELEV_M,
		"immersive_origin": Vector3.ZERO,   # 沉浸域原点=锚点地面（y=0 = 锚点真实高程）
	}

## geographic -> immersive（米）：x=东、z=南（与 strategic 一致：z 向南增大）、y=相对锚点真实高差
static func geographic_to_immersive(lonlat: Vector2, elev_m: float) -> Vector3:
	var k := km_per_deg_lonlat()
	var dlon := lonlat.x - GOUBA_ANCHOR_LON
	var dlat := lonlat.y - GOUBA_ANCHOR_LAT
	return Vector3(dlon * k.x * M_PER_KM, elev_m - GOUBA_ANCHOR_ELEV_M, -dlat * k.y * M_PER_KM)

## immersive -> geographic
static func immersive_to_geographic(p_m: Vector3) -> Dictionary:
	var k := km_per_deg_lonlat()
	return {
		"lonlat": Vector2(GOUBA_ANCHOR_LON + p_m.x / (k.x * M_PER_KM), GOUBA_ANCHOR_LAT - p_m.z / (k.y * M_PER_KM)),
		"elev_m": GOUBA_ANCHOR_ELEV_M + p_m.y,
	}

## strategic -> immersive：经由 geographic（反算经纬度 + 反夸张真实高程）
## geo 需为全局参照系 GeoMap（bbox 104.6-107.3 / 26.8-29.0，与 world_map.geo 同参）。
static func strategic_to_immersive(p_km: Vector3, geo: GeoMap) -> Vector3:
	var ll: Vector2 = geo.local_to_lonlat(p_km)
	var elev_m: float = geo.elev_at(ll.x, ll.y)   # geo.elev_at 返回真实米（未夸张）
	return geographic_to_immersive(ll, elev_m)

## immersive -> strategic：经由 geographic（米高程反算 km+×3 夸张沙盘 y，y 用 strategic_y_from_elev_m 显式生成）
static func immersive_to_strategic(p_m: Vector3, geo: GeoMap) -> Vector3:
	var g := immersive_to_geographic(p_m)
	var ll: Vector2 = g["lonlat"]
	var elev_m: float = g["elev_m"]
	var p := geo.lonlat_to_local(ll.x, ll.y, Callable())
	return Vector3(p.x, strategic_y_from_elev_m(elev_m), p.z)

## 真实米高程 -> strategic y（km，×3 夸张）——显式单一函数，禁止散落换算
static func strategic_y_from_elev_m(elev_m: float) -> float:
	return elev_m * STRATEGIC_V_EXAG * 0.001

## strategic y -> 真实米高程（反夸张）
static func elev_m_from_strategic_y(y_km: float) -> float:
	return y_km * M_PER_KM / STRATEGIC_V_EXAG

## 数据域独立性断言用：事件数据（beats/claims/史料）不得携带场景缩放字段
static func data_is_scale_independent(data: Dictionary) -> bool:
	for key in ["beats", "viewpoints", "evidence_items", "figures_v10"]:
		var blob := JSON.stringify(data.get(key, ""))
		for bad in ["\"units\"", "\"scale\"", "\"unit_m\"", "\"km_per_unit\""]:
			if blob.find(bad) >= 0:
				return false
	return true
