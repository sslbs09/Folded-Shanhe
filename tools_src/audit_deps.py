#!/usr/bin/env python3
"""Reachability audit for the Godot project.

Not a runtime tool. It builds a conservative graph from scenes/scripts to
res:// resources and reports .gd/.tscn files not reachable from the two
runtime entry scenes plus autoloads.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
RUNTIME_ROOTS = [
    "res://scenes/experience/research_room.tscn",
    "res://scenes/xr/research_room_xr.tscn",
]
RES_RE = re.compile(r'res://[^"\'\)\s]+\.(?:gd|tscn|tres|res|json|png|jpg|jpeg|webp|glb|gltf|wav|ogg|mp3)')
CLASS_RE = re.compile(r'^class_name\s+([A-Za-z_][A-Za-z0-9_]*)', re.M)
EXT_RES_RE = re.compile(r'\[ext_resource[^\]]*path="(res://[^"]+)"', re.M)


def res_to_path(res: str) -> Path:
    return ROOT / res.removeprefix("res://")


def norm(path: Path) -> str:
    return "res://" + path.relative_to(ROOT).as_posix()


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def refs_from(path: Path) -> set[str]:
    text = read(path)
    found = set(RES_RE.findall(text))
    # .tscn attached scripts / scenes
    found.update(EXT_RES_RE.findall(text))
    return found


def main() -> int:
    project = read(ROOT / "project.godot")
    autoloads = re.findall(r'^([A-Za-z_][A-Za-z0-9_]*)="\*?(res://[^"]+)"', project, re.M)
    class_to_path: dict[str, str] = {}
    all_gd = sorted(ROOT.rglob("*.gd"))
    for p in all_gd:
        m = CLASS_RE.search(read(p))
        if m:
            class_to_path[m.group(1)] = norm(p)

    roots = set(RUNTIME_ROOTS)
    roots.update(res for _, res in autoloads)
    # class references can pull a script in even without a path literal
    name_refs = {name: set() for name in class_to_path}
    for p in all_gd:
        text = read(p)
        for name in class_to_path:
            if name in text and norm(p) != class_to_path[name]:
                name_refs[name].add(norm(p))

    reachable: set[str] = set()
    queue = list(roots)
    while queue:
        res = queue.pop()
        if res in reachable:
            continue
        reachable.add(res)
        p = res_to_path(res)
        if not p.exists():
            continue
        for ref in refs_from(p):
            if ref not in reachable:
                queue.append(ref)

    # Pull in scripts whose class_name is used by a reachable script.
    changed = True
    while changed:
        changed = False
        for name, users in name_refs.items():
            path = class_to_path[name]
            if path not in reachable and users & reachable:
                reachable.add(path)
                for ref in refs_from(res_to_path(path)):
                    if ref not in reachable:
                        reachable.add(ref)
                changed = True

    all_scenes = sorted(ROOT.rglob("*.tscn"))
    all_scripts = sorted(ROOT.rglob("*.gd"))
    dead_scenes = [p for p in all_scenes if norm(p) not in reachable]
    dead_scripts = [p for p in all_scripts if norm(p) not in reachable]

    def loc(p: Path) -> int:
        return len(read(p).splitlines())

    print(f"ROOT={ROOT}")
    print(f"autoloads={len(autoloads)} classes={len(class_to_path)} "
          f"reachable={len(reachable)}")
    print(f"scenes total={len(all_scenes)} dead={len(dead_scenes)}")
    for p in dead_scenes:
        print(f"DEAD_SCENE\t{loc(p):5d}\t{norm(p)}")
    print(f"scripts total={len(all_scripts)} dead={len(dead_scripts)}")
    for p in sorted(dead_scripts, key=loc, reverse=True):
        print(f"DEAD_SCRIPT\t{loc(p):5d}\t{norm(p)}")
    print(f"dead_gd_loc={sum(loc(p) for p in dead_scripts)} "
          f"all_gd_loc={sum(loc(p) for p in all_scripts)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
