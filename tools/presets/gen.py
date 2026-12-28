#!/usr/bin/env python3
"""Preset generator: readable full-block ship drawings -> designs.gd layers.

Source files tools/presets/*.ship, one ship each:
    name: Sparrow
    const: FRAME_S
    category: Frame
    size: S
    note: ...
    deck 0:
    . ^f.
    lpH lp
    ...
Every cell is 2 chars (part letter + seat/facing code or space). A multi-cell
part is drawn on ALL its cells with the same 2 chars (a 2x2 reactor is
"R R " on two rows); the generator finds the block, writes the anchor and
"+ " covers, and turns parts drawn sideways (rot 1). Facings of seated guns
and turned parts that need the second char go to "facings"/"rots".
Optional "facing x,y,z: dir" lines; "door x,y,z: right|back|up" adds a door
(up = a deck hatch) to the fewest that join all rooms, for a shorter walk; "//" starts a comment. Run: python3 tools/presets/gen.py
"""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFS = open(os.path.join(ROOT, "scripts/combat/defs.gd")).read()
LIB = open(os.path.join(ROOT, "scripts/builder/design_lib.gd")).read()
DESIGNS = os.path.join(ROOT, "scripts/combat/designs.gd")

codes_block = LIB[LIB.index("const CODES"):LIB.index("const SEAT_CODES")]
CODES = dict(re.findall(r'"(.)": "([a-z_0-9]+)"', codes_block))
SIZES = {}
for m in re.finditer(r'^\t"([a-z_0-9]+)":\s*\{[^}]*?"size": Vector3i\((\d+), (\d+), (\d+)\)', DEFS, re.M):
    SIZES[m.group(1)] = (int(m.group(2)), int(m.group(3)), int(m.group(4)))
FACING = {"f": "front", "b": "back", "l": "left", "r": "right", "u": "up", "d": "down"}


def parse(path):
    meta, decks, cur, extra_f = {"doors": []}, {}, None, {}
    for raw in open(path).read().split("\n"):
        line = raw.rstrip("\n")
        if line.startswith("//") or (not line.strip() and cur is None):
            continue
        m = re.match(r"deck (-?\d+):\s*$", line)
        if m:
            cur = int(m.group(1)); decks[cur] = []; continue
        m = re.match(r"facing (-?\d+),(-?\d+),(-?\d+): (\w+)\s*$", line)
        if m:
            extra_f["%s,%s,%s" % m.groups()[:3]] = m.group(4); continue
        m = re.match(r"door (-?\d+),(-?\d+),(-?\d+): (right|back|up)\s*$", line)
        if m:
            meta["doors"].append([int(v) for v in m.groups()[:3]] + [{"right": 0, "back": 1, "up": 6}[m.group(4)]]); continue
        if cur is None:
            k, _, v = line.partition(":"); meta[k.strip()] = v.strip(); continue
        if line.strip():
            decks[cur].append(line)
    return meta, decks, extra_f


def convert(meta, decks, extra_f):
    W = max(len(r) for rows in decks.values() for r in rows)
    W += W % 2
    D = max(len(rows) for rows in decks.values())
    grid = {}
    for y, rows in decks.items():
        rows = rows + [""] * (D - len(rows))
        for z, r in enumerate(rows):
            r = r.ljust(W)
            for x in range(W // 2):
                grid[(x, y, z)] = r[2 * x:2 * x + 2]
    out = {k: (". " if v[0] in ". " else v) for k, v in grid.items()}
    done, rots, facings, errs = set(), {}, dict(extra_f), []
    for (x, y, z) in sorted(grid, key=lambda k: (k[1], k[2], k[0])):
        c = grid[(x, y, z)]
        if c[0] in ". " or (x, y, z) in done:
            continue
        if c[0] not in CODES:
            errs.append("unknown code %r at %s" % (c, (x, y, z))); continue
        part = CODES[c[0]]
        sx, sy, sz = SIZES.get(part, (1, 1, 1))
        rot = None
        for r, (a, b) in ((0, (sx, sz)), (1, (sz, sx))):
            cells = [(x + i, y + j, z + k) for i in range(a) for j in range(sy) for k in range(b)]
            if all(grid.get(q) == c and q not in done for q in cells):
                rot = r; break
        if rot is None:
            errs.append("%s at %s: block %dx%d not found" % (part, (x, y, z), sx, sz)); continue
        for q in cells:
            done.add(q); out[q] = "+ "
        code = c
        cx = x - (W // 2 - 1) // 2
        cz = z - (D - 1) // 2
        key = "%d,%d,%d" % (cx, y, cz)
        if rot == 1:
            if c[1] == " ":
                code = c[0] + "t"
            else:
                rots[key] = 1
        out[(x, y, z)] = code
    anchors = set()
    for (x, y, z), v in out.items():
        if v[0] not in ". +":
            anchors.add("%d,%d,%d" % (x - (W // 2 - 1) // 2, y, z - (D - 1) // 2))
    for k in facings:
        if k not in anchors:
            errs.append("facing %s names no part anchor (anchors use x = col - %d, z = row - %d)" % (k, (W // 2 - 1) // 2, (D - 1) // 2))
    if errs:
        raise SystemExit(meta.get("name", "?") + ": " + "; ".join(errs))
    layers = {}
    for y in sorted(decks, key=lambda d: -d):
        layers[y] = ["".join(out[(x, y, z)] for x in range(W // 2)) for z in range(D)]
    return layers, rots, facings


def emit(meta, layers, rots, facings):
    s = "const %s := {\n\t\"name\": \"%s\", \"category\": \"%s\", \"size\": \"%s\",\n" % (
        meta["const"], meta["name"], meta["category"], meta["size"])
    s += "\t\"note\": \"%s\",\n" % meta["note"].replace('"', '\\"')
    if facings:
        s += "\t\"facings\": {%s},\n" % ", ".join('"%s": "%s"' % kv for kv in sorted(facings.items()))
    if rots:
        s += "\t\"rots\": {%s},\n" % ", ".join('"%s": %d' % kv for kv in sorted(rots.items()))
    if meta["doors"]:
        s += "\t\"more_doors\": %s,\n" % sorted(meta["doors"])
    s += "\t\"layers\": {\n"
    for y, rows in layers.items():
        s += "\t\t%d: [\n" % y + "".join('\t\t\t"%s",\n' % r for r in rows) + "\t\t],\n"
    return s + "\t},\n}\n"


def main():
    src = open(DESIGNS).read()
    files = sorted(glob.glob(os.path.join(ROOT, "tools/presets/*.ship")))
    if len(sys.argv) > 1:   # only these presets: gen.py sparrow ranger
        files = [f for f in files if os.path.basename(f)[:-5] in sys.argv[1:]]
    for f in files:
        meta, decks, extra_f = parse(f)
        layers, rots, facings = convert(meta, decks, extra_f)
        block = emit(meta, layers, rots, facings)
        m = re.search(r"^const %s := \{\n.*?^\}\n" % meta["const"], src, re.S | re.M)
        if not m:
            raise SystemExit("no const %s in designs.gd" % meta["const"])
        src = src[:m.start()] + block + src[m.end():]
        print("ok", meta["name"])
    open(DESIGNS, "w").write(src)


if __name__ == "__main__":
    main()
