# -*- coding: utf-8 -*-
"""从 FOLDED-SHANHE-MAP-POC 的省界 GeoJSON 中裁出四渡赤水视野内的省界折线（简化后写进 data/prototype/provinces_plan.json）。
只作教学示意用（今省界）。运行：python tools/map/extract_provinces.py
"""
import json, math, os, sys

SRC = r"E:\PROJECTS\FOLDED-SHANHE\FOLDED-SHANHE-MAP-POC\repos\long-march-map-kangbo\01-地图底图\china-provinces-level1.geojson"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "data", "prototype", "provinces_plan.json")
# 视野框（与地图页 pbox 同量级，留 0.15° 余量）
LON0, LON1, LAT0, LAT1 = 103.80, 108.15, 26.65, 29.15
EPS = 0.0035  # 简化容差（度），约 350 m
WANT = {"四川": "川", "贵州": "黔", "云南": "滇", "重庆": "渝", "湖南": "湘", "广西": "桂"}

def clip_seg(a, b):
    """Liang-Barsky：线段裁到矩形；返回 (pa, pb) 或 None。"""
    x0, y0 = a; x1, y1 = b
    dx = x1 - x0; dy = y1 - y0
    t0, t1 = 0.0, 1.0
    for p, q in ((-dx, x0 - LON0), (dx, LON1 - x0), (-dy, y0 - LAT0), (dy, LAT1 - y0)):
        if abs(p) < 1e-12:
            if q < 0:
                return None
        else:
            r = q / p
            if p < 0:
                if r > t1: return None
                if r > t0: t0 = r
            else:
                if r < t0: return None
                if r < t1: t1 = r
    return ((x0 + t0 * dx, y0 + t0 * dy), (x0 + t1 * dx, y0 + t1 * dy))

def rdp(pts, eps):
    if len(pts) < 3:
        return pts
    a = pts[0]; b = pts[-1]
    ax, ay = a; bx, by = b
    dx = bx - ax; dy = by - ay
    den = math.hypot(dx, dy)
    imax, dmax = 0, -1.0
    for i in range(1, len(pts) - 1):
        px, py = pts[i]
        if den < 1e-12:
            d = math.hypot(px - ax, py - ay)
        else:
            d = abs(dy * px - dx * py + bx * ay - by * ax) / den
        if d > dmax:
            dmax = d; imax = i
    if dmax > eps:
        left = rdp(pts[:imax + 1], eps)
        right = rdp(pts[imax:], eps)
        return left[:-1] + right
    return [a, b]

def ring_runs(ring):
    """一个闭合环 → 若干条被裁到视野框内的折线。"""
    runs = []
    cur = []
    n = len(ring)
    for i in range(n):
        a = tuple(ring[i][:2]); b = tuple(ring[(i + 1) % n][:2])
        c = clip_seg(a, b)
        if c is None:
            if len(cur) >= 2: runs.append(cur)
            cur = []
            continue
        pa, pb = c
        if cur and math.hypot(cur[-1][0] - pa[0], cur[-1][1] - pa[1]) < 1e-9:
            cur.append(pb)
        else:
            if len(cur) >= 2: runs.append(cur)
            cur = [pa, pb]
    if len(cur) >= 2: runs.append(cur)
    return runs

def point_in_ring(pt, ring):
    x, y = pt; inside = False
    n = len(ring)
    for i in range(n):
        x1, y1 = ring[i][:2]; x2, y2 = ring[(i + 1) % n][:2]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-30) + x1:
            inside = not inside
    return inside

def point_in_polys(pt, polys):
    for poly in polys:
        if not poly:
            continue
        if point_in_ring(pt, poly[0]):
            hole = False
            for h in poly[1:]:
                if point_in_ring(pt, h):
                    hole = True; break
            if not hole:
                return True
    return False

def main():
    with open(SRC, "r", encoding="utf-8") as f:
        gj = json.load(f)
    out = []
    for ft in gj["features"]:
        pr = ft.get("properties", {})
        name = pr.get("name", "")
        if name not in WANT:
            continue
        geom = ft.get("geometry") or {}
        gtype = geom.get("type", "")
        coords = geom.get("coordinates", [])
        polys = coords if gtype == "MultiPolygon" else ([coords] if gtype == "Polygon" else [])
        lines = []
        for poly in polys:
            for ring in poly:
                # 先粗略过滤：环的 bbox 不碰视野框就跳过
                xs = [p[0] for p in ring]; ys = [p[1] for p in ring]
                if max(xs) < LON0 or min(xs) > LON1 or max(ys) < LAT0 or min(ys) > LAT1:
                    continue
                for run in ring_runs(ring):
                    simp = rdp(run, EPS)
                    if len(simp) >= 2 and sum(math.hypot(simp[i+1][0]-simp[i][0], simp[i+1][1]-simp[i][1]) for i in range(len(simp)-1)) > 0.02:
                        lines.append([[round(p[0], 4), round(p[1], 4)] for p in simp])
        if not lines:
            continue
        # 省名标签点：视野框内、省界内部、离省界最远的格点（粗网格 0.05°）
        flat = [p for ln in lines for p in ln]
        best = None; best_d = -1.0
        los0, los1, las0, las1 = 104.02, 107.86, 26.86, 28.94  # 标签只能落在默认视野内
        la = las0
        while la <= las1:
            lo = los0
            while lo <= los1:
                if point_in_polys((lo, la), polys):
                    d = min((lo - p[0]) ** 2 + (la - p[1]) ** 2 for p in flat) ** 0.5
                    if d > best_d:
                        best_d = d; best = [round(lo, 3), round(la, 3)]
                lo += 0.05
            la += 0.05
        out.append({"name": name, "short": WANT[name], "label_at": best, "polylines": lines})
        print(f"{name}: {len(lines)} lines, pts={sum(len(l) for l in lines)}, label_at={best}")
    doc = {
        "schema": "provinces-plan-v1",
        "source": "china-provinces-level1.geojson（FOLDED-SHANHE-MAP-POC/repos/long-march-map-kangbo）",
        "note": "今省界示意，仅用于课堂地图参照；1935 年省界与此略有差异。裁剪框 [%.2f,%.2f,%.2f,%.2f]，简化容差 %.4f°" % (LON0, LAT0, LON1, LAT1, EPS),
        "provinces": out,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print("wrote", os.path.abspath(OUT), os.path.getsize(OUT), "bytes")

if __name__ == "__main__":
    main()