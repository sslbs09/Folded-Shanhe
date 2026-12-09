#!/usr/bin/env python3
"""把 docs/纪念稿_四渡赤水.md 转成可被 Godot RichTextLabel 读取的 BBCode 文本。"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "docs" / "纪念稿_四渡赤水.md"
DST = ROOT / "data" / "memorial" / "memorial.txt"


def esc(text: str) -> str:
    return text.replace("[", "[lb]").replace("]", "[rb]")


def md(text: str) -> str:
    text = esc(text)
    text = re.sub(r"\*\*(.+?)\*\*", r"[b]\1[/b]", text)
    return text.replace("`", "")


def build() -> str:
    lines: list[str] = []
    for raw in SRC.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            if lines and lines[-1] != "":
                lines.append("")
            continue
        if line == "---":
            lines.extend(["[color=#2c3b42]────────────────────────[/color]", ""])
            continue
        if line.startswith("# "):
            lines.append(f"[font_size=42][b]{md(line[2:])}[/b][/font_size]")
            continue
        if line.startswith("## "):
            lines.append(f"[font_size=24][color=#d2aa63]{md(line[3:])}[/color][/font_size]")
            continue
        if line.startswith("### "):
            lines.extend(["", f"[font_size=27][b]{md(line[4:])}[/b][/font_size]"])
            continue
        if line.startswith("> "):
            lines.append(f"[i][color=#d2aa63]{md(line[2:])}[/color][/i]")
            continue
        if line.startswith("- "):
            lines.append(f"• {md(line[2:])}")
            continue
        lines.append(md(line))
    lines.extend(["", "[color=#9e9484]——《折叠的山河》90 周年切片[/color]", ""])
    return "\n".join(lines)


if __name__ == "__main__":
    text = build()
    DST.parent.mkdir(parents=True, exist_ok=True)
    DST.write_text(text, encoding="utf-8", newline="\n")
    print(f"[MEMORIAL] wrote {DST} ({len(text.encode('utf-8'))} bytes)")
