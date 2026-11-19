class_name TerrainGenerator
extends RefCounted
## TerrainGenerator —— 概略教学河谷地形生成
##
## 程序生成的简化概念地形（赤水河谷示意）：
## - 河道沿展布折线深切，两侧谷坡抬升；
## - 明确标注为“基于现代地形的概略教学模型”，不代表 1935 年精确地貌；
## - 不写入任何经纬度、行军轨迹、兵力数据。
## 地形脚手架与《地图示意》纹理共用同一河道函数，保证纸图与三维地形对位。

const SIZE_U := 2.6   # 地形宽（米，东西）
const SIZE_V := 1.8   # 地形深（米，南北；v 增大朝南）
const H_MAX := 0.26   # 最大起伏（米）

var _noise1 := FastNoiseLite.new()
var _noise2 := FastNoiseLite.new()

func _init() -> void:
	_noise1.seed = 20260320
	_noise1.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise1.frequency = 2.4
	_noise2.seed = 20260321
	_noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise2.frequency = 6.5

## 河道中心 u 随 v 变化（与 MapPainter 同一函数形态）
static func river_center_u(v: float) -> float:
	return 0.5 + 0.05 * sin(v * PI * 1.7 + 0.5) + 0.025 * sin(v * PI * 4.3 + 1.2)

func river_uv_points(steps: int = 64) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in steps + 1:
		var v := 0.02 + 0.96 * i / steps
		pts.append(Vector2(river_center_u(v), v))
	return pts

## uv -> 高度（米）。u,v ∈ 0..1
func height_at(u: float, v: float) -> float:
	var d := absf(u - river_center_u(v))
	# 基础起伏：低频丘陵 + 高频细碎
	var base := 0.10
	base += absf(_noise1.get_noise_2d(u * 100.0, v * 100.0)) * 0.10
	base += absf(_noise2.get_noise_2d(u * 100.0, v * 100.0)) * 0.035
	# 远离河谷的山体增强
	var away := smoothstep(0.14, 0.42, d)
	base += away * 0.10
	# 谷坡收束：近河谷压低
	var valley := lerpf(0.22, 1.0, smoothstep(0.015, 0.17, d))
	# 河床深切
	var bed := 0.10 * exp(-pow(d / 0.042, 2.0))
	var h := base * valley - bed
	# 边缘裙边（落到展台底座）
	var edge := 1.0
	edge *= smoothstep(0.0, 0.045, u) * smoothstep(1.0, 0.955, u)
	edge *= smoothstep(0.0, 0.045, v) * smoothstep(1.0, 0.955, v)
	h = h * edge + 0.018 * (1.0 - edge)
	return clampf(h, 0.008, H_MAX)

## 地形局部坐标（米）：u=0.5,v=0.5 为中心，y 为高度
func local_pos(u: float, v: float) -> Vector3:
	return Vector3((u - 0.5) * SIZE_U, height_at(u, v), (v - 0.5) * SIZE_V)

## 生成地形网格（含 UV 与解析法线）
func build_mesh(sub_u: int = 128, sub_v: int = 96) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var eps := 1.0 / maxf(sub_u, sub_v)
	for i in sub_u:
		for j in sub_v:
			var u0 := i / float(sub_u)
			var v0 := j / float(sub_v)
			var u1 := (i + 1) / float(sub_u)
			var v1 := (j + 1) / float(sub_v)
			_emit_quad(st, u0, v0, u1, v1, eps)
	st.generate_tangents()
	return st.commit()

func _emit_quad(st: SurfaceTool, u0: float, v0: float, u1: float, v1: float, eps: float) -> void:
	var p00 := local_pos(u0, v0)
	var p10 := local_pos(u1, v0)
	var p01 := local_pos(u0, v1)
	var p11 := local_pos(u1, v1)
	var n00 := _normal_at(u0, v0, eps)
	var n10 := _normal_at(u1, v0, eps)
	var n01 := _normal_at(u0, v1, eps)
	var n11 := _normal_at(u1, v1, eps)
	# 顶点色 R 通道承载归一化高度（地形着色器按高度分层着色/画等高线）
	var c00 := Color(p00.y / TerrainGenerator.H_MAX, 0, 0)
	var c10 := Color(p10.y / TerrainGenerator.H_MAX, 0, 0)
	var c01 := Color(p01.y / TerrainGenerator.H_MAX, 0, 0)
	var c11 := Color(p11.y / TerrainGenerator.H_MAX, 0, 0)
	# 两个三角形（逆时针朝上）
	_tri(st, p00, n00, Vector2(u0, v0), c00, p10, n10, Vector2(u1, v0), c10, p11, n11, Vector2(u1, v1), c11)
	_tri(st, p00, n00, Vector2(u0, v0), c00, p11, n11, Vector2(u1, v1), c11, p01, n01, Vector2(u0, v1), c01)

func _tri(st: SurfaceTool, p0: Vector3, n0: Vector3, uv0: Vector2, c0: Color, p1: Vector3, n1: Vector3, uv1: Vector2, c1: Color, p2: Vector3, n2: Vector3, uv2: Vector2, c2: Color) -> void:
	st.set_normal(n0); st.set_uv(uv0); st.set_color(c0); st.add_vertex(p0)
	st.set_normal(n1); st.set_uv(uv1); st.set_color(c1); st.add_vertex(p1)
	st.set_normal(n2); st.set_uv(uv2); st.set_color(c2); st.add_vertex(p2)

func _normal_at(u: float, v: float, eps: float) -> Vector3:
	var hl := height_at(maxf(u - eps, 0.0), v)
	var hr := height_at(minf(u + eps, 1.0), v)
	var hd := height_at(u, maxf(v - eps, 0.0))
	var hu := height_at(u, minf(v + eps, 1.0))
	var dx := (hr - hl) / (2.0 * eps * SIZE_U)
	var dz := (hu - hd) / (2.0 * eps * SIZE_V)
	return Vector3(-dx, 1.0, -dz).normalized()

## 河面水带（半透明），略微抬高以贴住河床
func build_water_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := river_uv_points(80)
	var half_w := 0.028
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var dir := (b - a).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var h_a := height_at(a.x, a.y) + 0.012
		var h_b := height_at(b.x, b.y) + 0.012
		var p0 := Vector3((a.x - 0.5) * SIZE_U, h_a, (a.y - 0.5) * SIZE_V)
		var p1 := Vector3((b.x - 0.5) * SIZE_U, h_b, (b.y - 0.5) * SIZE_V)
		var off_a := Vector3(perp.x * half_w, 0, perp.y * half_w)
		var off_b := Vector3(perp.x * half_w, 0, perp.y * half_w)
		var q0 := p0 - off_a
		var q1 := p0 + off_a
		var q2 := p1 - off_b
		var q3 := p1 + off_b
		var up := Vector3.UP
		var wc := Color.WHITE
		_tri(st, q0, up, a, wc, q1, up, a, wc, q3, up, b, wc)
		_tri(st, q0, up, a, wc, q3, up, b, wc, q2, up, b, wc)
	return st.commit()
