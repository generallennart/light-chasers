#!/usr/bin/env python3
"""Yellow on screen means the yellow team and nothing else (vision, 23 Dec
2026). Lists every yellow colour literal in the HUD's scripts that is not
allowed by tools/yellow-allow.txt ("path<TAB>reason", or "path:text<TAB>reason"
for lines that hold the text). Exit 1 if there are any.
"""
import colorsys
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALLOW = ROOT / "tools/yellow-allow.txt"
DIRS = ["clarity", "combat", "interior", "galaxy", "economy", "ui", "tutorial", "match"]
HEX = re.compile(r'"#?([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?"|#([0-9a-fA-F]{6})\b')
RGB = re.compile(r"Color\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*,\s*([0-9.]+)\s*[,)]")


def yellow(r, g, b):
    h, s, v = colorsys.rgb_to_hsv(min(r, 1), min(g, 1), min(b, 1))
    return 43 <= h * 360 <= 66 and s >= 0.3 and v >= 0.7


def found():
    for d in DIRS:
        for p in sorted((ROOT / "scripts" / d).rglob("*.gd")):
            for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("##")[0] if line.lstrip().startswith("#") is False else ""
                cols = [tuple(int((a or b)[i:i + 2], 16) / 255 for i in (0, 2, 4)) for a, b in HEX.findall(code)]
                cols += [tuple(float(x) for x in m) for m in RGB.findall(code)]
                if any(yellow(*c) for c in cols):
                    yield p.relative_to(ROOT).as_posix(), n, line.strip()


def main():
    allow = []
    if ALLOW.exists():
        for line in ALLOW.read_text(encoding="utf-8").splitlines():
            if line.strip() and not line.startswith("#"):
                path, _, text = line.split("\t")[0].partition(":")
                allow.append([path, text, False])
    bad = 0
    for path, n, line in found():
        ok = [a for a in allow if a[0] == path and a[1] in line]
        for a in ok:
            a[2] = True
        if not ok:
            bad += 1
            print(f"{path}:{n}  {line[:150]}")
    for a in allow:
        if not a[2]:
            print(f"note: yellow-allow.txt: {a[0]}:{a[1]} matches nothing now, its row can go")
    print("YELLOW CHECK %s (%d)" % ("PASS" if bad == 0 else "FAIL", bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
