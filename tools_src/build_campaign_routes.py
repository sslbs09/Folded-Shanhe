#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Build campaign_routes_1935.json from 天地图“图”步长征路 四渡赤水 GeoJSON.

Source snapshots live outside the Godot project in
validation/route-source-20261207/.  The output keeps only the selected
main-column segments, never the full source files.
"""
from __future__ import annotations

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT.parent.parent / "validation" / "route-source-20261207"
DATA_PATH = ROOT / "data" / "prototype" / "campaign_routes_1935.json"
REPORT_PATH = SOURCE_DIR / "route_extract_report.json"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_geojson(name: str) -> dict[str, Any]:
    path = SOURCE_DIR / name
    if not path.exists():
        raise SystemExit(f"missing source: {path}")
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def flatten_points(feature: dict[str, Any]) -> list[list[float]]:
    geom = feature.get("geometry") or {}
    gtype = geom.get("type", "")
    coords = geom.get("coordinates") or []
    if gtype == "LineString":
        lines = [coords]
    elif gtype == "MultiLineString":
        lines = coords
    else:
        raise SystemExit(f"unexpected geometry: {gtype}")
    points: list[list[float]] = []
    for line in lines:
        for point in line:
            if len(point) < 2:
                raise SystemExit(f"bad coordinate: {point!r}")
            points.append([float(point[0]), float(point[1])])
    return points


def select_feature(
    name: str,
    unit: str | None,
    date: str,
    start: list[float],
    point_count: int,
) -> tuple[dict[str, Any], list[list[float]], str]:
    doc = load_geojson(name)
    matches: list[tuple[dict[str, Any], list[list[float]]]] = []
    for feature in doc.get("features", []):
        props = feature.get("properties") or {}
        if props.get("type") != "红军行动方向":
            continue
        if date and props.get("日期") != date:
            continue
        f_unit = props.get("name")
        if unit is not None and (f_unit or "") != unit:
            continue
        points = flatten_points(feature)
        if len(points) != point_count:
            continue
        if abs(points[0][0] - start[0]) > 1e-6 or abs(points[0][1] - start[1]) > 1e-6:
            continue
        matches.append((feature, points))
    if len(matches) != 1:
        raise SystemExit(
            f"{name} {unit!r} {date!r}: expected exactly 1 feature, got {len(matches)}"
        )
    feature, points = matches[0]
    props = feature.get("properties") or {}
    key = (
        f"{name}#红军行动方向:{unit or '(未注部队)'}@{date}"
        f":start={start[0]:.6f},{start[1]:.6f};pts={len(points)}"
    )
    return feature, points, key


SELECTIONS = [
    {
        "route": "C1",
        "file": "一渡赤水.geojson",
        "unit": "军委纵队、五军团",
        "date": "1935年1月29日",
        "start": [106.031518, 28.24008],
        "points": 22,
        "role": "main",
        "date_note": "1/29 起西渡，续向扎西",
        "available_from": "1935-01-29",
    },
    {
        "route": "C2",
        "file": "二渡赤水.geojson",
        "unit": "军委纵队、一军团",
        "date": "1935年2月11日",
        "start": [105.1863, 27.819124],
        "points": 15,
        "role": "approach",
        "date_note": "2/11 起由扎西回师东进",
        "available_from": "1935-02-21",
    },
    {
        "route": "C2",
        "file": "二渡赤水.geojson",
        "unit": "军委纵队、一、五、九军团",
        "date": "1935年2月25日",
        "start": [106.033949, 28.149402],
        "points": 27,
        "role": "eastward",
        "date_note": "过河后向黔北展开",
        "available_from": "1935-02-25",
    },
    {
        "route": "C3",
        "file": "三渡赤水.geojson",
        "unit": "",
        "date": "1935年3月16日至17日",
        "start": [106.293706, 27.704677],
        "points": 11,
        "role": "main",
        "date_note": "3/16—17 由鲁班场经茅台西渡",
        "available_from": "1935-03-17",
    },
    {
        "route": "C4",
        "file": "四渡赤水.geojson",
        "unit": "",
        "date": "1935年3月21日至22日",
        "start": [105.844116, 28.014526],
        "points": 9,
        "role": "main",
        "date_note": "3/21—22 由西岸集结地东渡",
        "available_from": "1935-03-22",
    },
]

ROUTE_EXTRA = {
    "C1": {
        "summary_lines": ["土城、元厚一带西渡", "转入川南，再向扎西集中"],
        "primary_crossing": "tucheng",
    },
    "C2": {
        "summary_lines": ["太平渡、二郎滩等地东渡"],
        "primary_crossing": "taipingdu",
    },
    "C3": {
        "summary_lines": ["由茅台及附近渡口西渡", "再次转入川南"],
        "primary_crossing": "maotai",
    },
    "C4": {
        "summary_lines": ["由二郎滩、太平渡一带东渡", "随后向南机动"],
        "primary_crossing": "taipingdu",
    },
}


def main() -> None:
    with DATA_PATH.open("r", encoding="utf-8") as f:
        data = json.load(f)

    route_map = {str(r.get("id")): r for r in data.get("routes", [])}
    for route_id in {sel["route"] for sel in SELECTIONS}:
        route_map[route_id]["segments"] = []
    report_routes: list[dict[str, Any]] = []

    for sel in SELECTIONS:
        route_id = sel["route"]
        if route_id not in route_map:
            raise SystemExit(f"route missing: {route_id}")
        feature, points, key = select_feature(
            sel["file"], sel["unit"], sel["date"], sel["start"], sel["points"]
        )
        file_sha = sha256(SOURCE_DIR / sel["file"])
        segment = {
            "role": sel["role"],
            "unit": sel["unit"],
            "unit_label": sel["unit"] or "中央红军主力（源要素未注部队）",
            "source_date": sel["date"],
            "date_note": sel["date_note"],
            "available_from": sel["available_from"],
            "points": points,
            "source_id": "S22",
            "source_feature": key,
        }
        route = route_map[route_id]
        route.setdefault("segments", []).append(segment)
        route["source_ids"] = ["S22", "PLA1935", "CAC2016"]
        route["geometry_status"] = "B2-源级；专题地图数字化；按部队/日期分段；非逐日GPS"
        route["geometry_quality"] = "公里级教学示意；源图比例尺/线宽限制，非逐点测绘"
        route["summary_lines"] = ROUTE_EXTRA[route_id]["summary_lines"]
        route["primary_crossing"] = ROUTE_EXTRA[route_id]["primary_crossing"]
        if route_id != "C2":
            route["points"] = points
        else:
            route["points"] = []
        route["segment_count"] = len(route["segments"])
        report_routes.append(
            {
                "route": route_id,
                "file": sel["file"],
                "sha256": file_sha,
                "unit": sel["unit"],
                "source_date": sel["date"],
                "role": sel["role"],
                "date_note": sel["date_note"],
                "available_from": sel["available_from"],
                "points": len(points),
                "start": points[0],
                "end": points[-1],
                "bbox": [
                    min(p[0] for p in points),
                    min(p[1] for p in points),
                    max(p[0] for p in points),
                    max(p[1] for p in points),
                ],
                "source_feature": key,
            }
        )

    data["schema_version"] = "0.3-source-bounded-b2-source"
    data["purpose"] = (
        "四渡赤水复盘：时间、渡口与主纵队路线。路线采用天地图2026“图”步长征路"
        "专题的红军行动方向线，按部队/日期分段；不是逐日GPS轨迹。"
    )
    data["honesty"] = (
        "教学示意，非精确还原，非审图成果。路线为专题地图数字化（GS（2026）5208），"
        "公里级；C2在太平渡保留渡口缺口，C4起点为西岸集结地、不是渡口点。"
        "林滩等未核准坐标仅文字注记，不放置标记。"
    )

    # Ensure S22 is present in the campaign file's local source list.
    local_sources = data.setdefault("sources", [])
    if not any(str(s.get("id")) == "S22" for s in local_sources):
        local_sources.append(
            {
                "id": "S22",
                "title": "天地图“图”步长征路专题：四渡赤水阶段红军行动方向 GeoJSON",
                "url": "https://www.tianditu.gov.cn/changzheng/",
                "use": "C1–C4 主纵队行动方向线；按部队/日期分段；非逐日GPS。",
            }
        )

    data["geometry_review"] = {
        "removed": "CR1–CR4、KR1–KR2 全部旧折线与新增任意坐标waypoints/battles",
        "reason": "旧折线没有逐点主来源或地理配准记录；已改用 S22 的原始红军行动方向线，不保留猜测线。",
        "added": "C1–C4 主纵队路线，源文件、要素、日期和点数见 route_extract_report.json。",
        "retained": "有依据的历史日期、渡口名与宏观方向；林滩等无核准坐标的地名仅文字注记。",
    }

    DATA_PATH.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    actual_points: dict[str, str] = {}
    for entry in report_routes:
        rid = str(entry["route"])
        actual_points.setdefault(rid, [])
        actual_points[rid].append(str(entry["points"]))
    actual_points = {
        rid: "+".join(counts) if len(counts) > 1 else counts[0]
        for rid, counts in actual_points.items()
    }

    report = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "source_dir": str(SOURCE_DIR),
        "source_ids": ["S22"],
        "route_count": len(report_routes),
        "routes": report_routes,
        "checks": {
            "expected_points": {"C1": "22", "C2": "15+27", "C3": "11", "C4": "9"},
            "actual_points": actual_points,
        },
    }
    REPORT_PATH.write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"wrote {DATA_PATH}")
    print(f"wrote {REPORT_PATH}")
    print(f"routes={len(report_routes)}")


if __name__ == "__main__":
    main()
