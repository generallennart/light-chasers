#!/usr/bin/env python3
"""Number, space, unit: "43 %", "720 m", "4 s", never "43%" (vision, 23 Dec).

Looks at every string literal a player can read, in scripts/ and assets/scripts
(scripts/dev and lines that only print to the log are left out), and at the
lines written in docs/hud-voice.md. "%d%%" and "20%" need a space before the
sign, "%dm" and "30s" one before the unit.

    python3 tools/unit_check.py [--fix]
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
SPAN = re.compile(r"`([^`\n]+)`")
LOG = re.compile(r"\b(print|printerr|print_rich|push_error|push_warning|_say|notes\.append|whys\.append|near\.append|_check|fails\.append|problems\.append)\(")
NEGATIVE = re.compile(r"(?<![\w.)–-])-\d+(?:\.\d+)? ?%")   # a share is never below zero (vision, 24 Dec)
HOLE = r"%[-+0-9.]*[df]"
GLUED = [
    re.compile(r"(%[-+0-9.]*[dfs]|\{\w+\}|\d)(?=%%)"),
    re.compile(r"(\d)(?=%(?!%|[-+0-9.]*[dfs]))"),
    re.compile(r"(" + HOLE + r"|(?<![\w#./-])\d[\d.,]*)(?=(?:km/s|m/s|km|m|ly|s|min|h|kg|t|MW)\b(?![-_/.]))"),
]


def spaced(s):
    for g in GLUED:
        s = g.sub(r"\1 ", s)
    return s


def main():
    fix = "--fix" in sys.argv
    found = 0
    files = [p for d in ("scripts", "assets/scripts") for p in (ROOT / d).rglob("*.gd") if "dev" not in p.parts and not p.stem.endswith("_test")]
    files.append(ROOT / "docs" / "hud-voice.md")
    for p in sorted(files):
        code = p.suffix == ".gd"
        lines = p.read_text(encoding="utf-8").split("\n")
        changed = False
        for n, line in enumerate(lines):
            if code and (line.lstrip().startswith("#") or LOG.search(line)):
                continue
            for m in (LITERAL if code else SPAN).finditer(line):
                if NEGATIVE.search(m[1]):
                    found += 1
                    print("%s:%d: below zero percent: %s" % (p.relative_to(ROOT), n + 1, line.strip()[:200]))
            new = (LITERAL if code else SPAN).sub(lambda m: m[0][0] + spaced(m[1]) + m[0][-1], line)
            if new == line:
                continue
            found += 1
            print("%s:%d: %s" % (p.relative_to(ROOT), n + 1, line.strip()[:200]))
            lines[n] = new
            changed = True
        if fix and changed:
            p.write_text("\n".join(lines), encoding="utf-8")
    print("UNIT CHECK %s (%d)" % ("FIXED" if fix else "PASS" if found == 0 else "FAIL: write number, space, unit", found))
    return 0 if fix or found == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
