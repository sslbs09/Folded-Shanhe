extends RefCounted
class_name GeoMap

## V08-M §3：统一的"经纬度 ↔ Godot 世界坐标"接口。
## 路线、会议、人物系统一律经此取坐标，不各自写映射。
##
## 投影（诚实边界）：局部切平面近似——
##   纬线 1° = 111.320·cos(φ0) km；经线 1° = 111.133 - 0.559·cos(2φ0) km，φ0=bbox中心纬度。
##   误差随范围增大：0.8°×0.55° 局部块实测 <0.06%；2.7°×2.2° 全域框实测最大 1.16%（东西向 263km，
##   北缘），苟坝—打鼓新场 40.3km 实测 -0.24%（GeoAudit-01 §4）。跨区距离请勿按本切平面当测量值。
##   DEM 采样走墨卡托反算（AWS 瓦片方案 EPSG:3857），与切平面网格解耦。
## V07 旧映射把墨卡托 33.7m/px 套在度-线性网格 → X 膨胀 17.0%、Z 膨胀 11.2%，V08 已修正。

const KM_PER_DEG_LAT_A := 111.132954
const KM_PER_DEG_LAT_B := 0.559
const TERRARIUM_OFFSET := 32768.0

var bbox_west: float = 0.0
var bbox_east: float = 0.0
var bbox_north: float = 0.0
var bbox_south: float = 0.0
var lat_mid: float = 0.0
var km_per_deg_lon: float = 0.0
var km_per_deg_lat: float = 0.0
var width_km: float = 0.0
var height_km: float = 0.0
var dem: Image = null
var dem_w: int = 0
var dem_h: int = 0
var zoom: int = 12
var tile_x0: int = 0
var tile_y0: int = 0
var elev_min_m: float = 0.0
var elev_max_m: float = 0.0

func setup_from_meta(meta: Dictionary) -> void:
	bbox_west = float(meta.get("bbox_west", 0.0))
	bbox_east = float(meta.get("bbox_east", 0.0))
	bbox_north = float(meta.get("bbox_north", 0.0))
	bbox_south = float(meta.get("bbox_south", 0.0))
	lat_mid = (bbox_north + bbox_south) * 0.5
	km_per_deg_lon = 111.320 * cos(deg_to_rad(lat_mid))
	km_per_deg_lat = KM_PER_DEG_LAT_A - KM_PER_DEG_LAT_B * cos(2.0 * deg_to_rad(lat_mid))
	width_km = (bbox_east - bbox_west) * km_per_deg_lon
	height_km = (bbox_north - bbox_south) * km_per_deg_lat
	zoom = int(meta.get("zoom", 12))
	tile_x0 = _lon_to_tile_x(bbox_west)
	tile_y0 = _lat_to_tile_y(bbox_north)
	elev_min_m = float(meta.get("elev_min_m", 0.0))
	elev_max_m = float(meta.get("elev_max_m", 0.0))

# ---- 瓦片/墨卡托数学（与 AWS Terrain Tiles slippy-map 方案一致） ----

func _lon_to_tile_x(lon: float) -> int:
	return int((lon + 180.0) / 360.0 * float(1 << zoom))

func _lat_to_tile_y(lat: float) -> int:
	var la := deg_to_rad(lat)
	return int((1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * float(1 << zoom))

## 经纬度 → 拼接 DEM 大图像素坐标（墨卡托反算，精确）
func lonlat_to_pxpy(lon: float, lat: float) -> Vector2:
	var n := float(1 << zoom)
	var gx := (lon + 180.0) / 360.0 * n * 256.0
	var la := deg_to_rad(lat)
	var gy := (1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * n * 256.0
	return Vector2(gx - float(tile_x0) * 256.0, gy - float(tile_y0) * 256.0)

## 高程查询（米）。dem 未载入时返回 0 并保持假阴性可检测（0 米=河谷下限之下不存在）
## bbox 外返回 -9999（哨兵），不把 DEM 边缘像素当成真实地形；
## 否则相机轨道/路线越界时会把“假边缘山体”当成遮挡。
func elev_at(lon: float, lat: float) -> float:
	if dem == null:
		return 0.0
	if not contains_lonlat(lon, lat):
		return -9999.0
	var p := lonlat_to_pxpy(lon, lat)
	var ix := clampi(int(round(p.x)), 0, dem_w - 1)
	var iy := clampi(int(round(p.y)), 0, dem_h - 1)
	var c := dem.get_pixel(ix, iy)
	return (float(c.r8) * 256.0 + float(c.g8) + float(c.b8) / 256.0) - TERRARIUM_OFFSET

func contains_lonlat(lon: float, lat: float) -> bool:
	return lon >= bbox_west and lon <= bbox_east and lat >= bbox_south and lat <= bbox_north

## 经纬度 → 世界坐标（1单位=1km，X东 Z南，Y=高程×垂直夸张）。geo_h 是带夸张的高程回调
func lonlat_to_local(lon: float, lat: float, elev_cb: Callable = Callable()) -> Vector3:
	var u := (lon - bbox_west) / (bbox_east - bbox_west)
	var v := (bbox_north - lat) / (bbox_north - bbox_south)
	var x := u * width_km
	var z := v * height_km
	var h := 0.0
	if elev_cb.is_valid():
		h = float(elev_cb.call(lon, lat))
	return Vector3(x, h, z)

## 世界坐标 → 经纬度（逆变换，供测试回环校验）
func local_to_lonlat(p: Vector3) -> Vector2:
	var u := p.x / width_km
	var v := p.z / height_km
	return Vector2(bbox_west + u * (bbox_east - bbox_west), bbox_north - v * (bbox_north - bbox_south))

## 控制点核对：点周围 radius_km 内 DEM 最低点（河谷城镇应紧邻低点）
func valley_check(lon: float, lat: float, radius_km: float = 3.0) -> Dictionary:
	if dem == null:
		return {}
	var c := lonlat_to_pxpy(lon, lat)
	var m_per_px := 156543.03392 * cos(deg_to_rad(lat_mid)) / float(1 << zoom)
	var rp := radius_km * 1000.0 / m_per_px
	var ix0 := int(max(0.0, c.x - rp))
	var ix1 := int(min(float(dem_w - 1), c.x + rp))
	var iy0 := int(max(0.0, c.y - rp))
	var iy1 := int(min(float(dem_h - 1), c.y + rp))
	var best := Vector2i(-1, -1)
	var best_h := 1.0e9
	for iy in range(iy0, iy1 + 1):
		for ix in range(ix0, ix1 + 1):
			var cc := dem.get_pixel(ix, iy)
			var h := (float(cc.r8) * 256.0 + float(cc.g8) + float(cc.b8) / 256.0) - TERRARIUM_OFFSET
			if h < best_h:
				best_h = h
				best = Vector2i(ix, iy)
	if best.x < 0:
		return {}
	var dkm := float(best.x - c.x) * m_per_px / 1000.0
	var dkm2 := float(best.y - c.y) * m_per_px / 1000.0
	return {"valley_min_m": best_h, "offset_km": sqrt(dkm * dkm + dkm2 * dkm2), "point_elev_m": elev_at(lon, lat)}
