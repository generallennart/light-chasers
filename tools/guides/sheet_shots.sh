#!/usr/bin/env bash
# Re-shoots one TRAINING course's AT A GLANCE pictures from its own drill:
# the drill autoplays (xvfb + GL compatibility, 1280x720) with --sheet-shots,
# every step with a "sheet" key leaves a clean still (no tutor card), and the
# stills are scaled into assets/guides/<course id>/<step id>.png.
# Usage, from the repo root: tools/guides/sheet_shots.sh <course number>
#   (1 = first course in scripts/tutorial/tutorial.gd COURSES)
set -e
GODOT=${GODOT:-godot}
N=${1:?course number}
ID=$(python3 - "$N" <<'PY'
import re, sys
src = open("scripts/tutorial/tutorial.gd").read()
body = src[src.index("const COURSES"):src.index("const CHAPTERS")]
ids = re.findall(r'^\t\{"id": "([a-z_]+)"', body, re.M)
print(ids[int(sys.argv[1]) - 1])
PY
)
TMP=$(mktemp -d)
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- \
	--offline --tutorial="$N" --tutorial-autoplay --sheet-shots="$TMP" | grep "\[tutorial\]" || true
mkdir -p "assets/guides/$ID"
python3 - "$TMP" "assets/guides/$ID" <<'PY'
import sys, os
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
for f in sorted(os.listdir(src)):
    im = Image.open(os.path.join(src, f)).convert("RGB")
    im.resize((800, 450), Image.LANCZOS).save(os.path.join(dst, f), optimize=True)
    print("sheet picture", os.path.join(dst, f))
PY
rm -rf "$TMP"
