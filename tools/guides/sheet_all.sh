#!/usr/bin/env bash
# Rebuilds EVERY AT A GLANCE picture with one command (vision 19 Dec): each
# TRAINING drill autoplays with --sheet-shots, then tools/guides/sheet_crop.py
# cuts the pictures (crop boxes live with each drill step: "sheet_out", or its
# "sheet_focus"), the guide PNGs are re-imported, and every sheet is shot to
# OUT (default /tmp/glance) for a look. A picture whose HUD changed since the
# last rebuild prints "HUD CHANGED" (signatures in tools/guides/hud/).
# Usage, from the repo root: tools/guides/sheet_all.sh [OUT]   (~45 min under xvfb)
# Then commit assets/guides (PNGs + .import) and tools/guides/hud.
set -e
GODOT=${GODOT:-godot}
OUT=${1:-/tmp/glance}
mkdir -p "$OUT"
IDS=$(python3 - <<'PY'
import re
src = open("scripts/tutorial/tutorial.gd").read()
body = src[src.index("const COURSES"):src.index("const CHAPTERS")]
print(" ".join(re.findall(r'^\t\{"id": "([a-z_]+)"', body, re.M)))
PY
)
N=0
FAIL=0
for ID in $IDS; do
	N=$((N + 1))
	if [ "$N" -gt 28 ]; then break; fi   # builder rows: the builder shoots its own
	if [ "$ID" = first ]; then continue; fi   # FIRST MATCH opens the other lessons' sheets
	TMP=$(mktemp -d)
	echo "== $N $ID"
	if ! timeout 1500 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- \
			--offline --tutorial="$N" --tutorial-autoplay --sheet-shots="$TMP" > "$OUT/$ID.log" 2>&1; then
		echo "   drill FAILED ($ID): pictures kept as they were"; FAIL=1; rm -rf "$TMP"; continue
	fi
	grep -a "sheet shot missed" "$OUT/$ID.log" || true
	python3 tools/guides/sheet_crop.py "$TMP" assets/guides "$ID"
	rm -rf "$TMP"
done
timeout 600 "$GODOT" --headless --path . --import > /dev/null 2>&1 || true
for ID in $IDS; do
	timeout 200 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- \
		--offline --glance="$ID" --glance-shot="$OUT/$ID.png" > /dev/null 2>&1 || echo "   sheet shot failed: $ID"
done
echo "sheets in $OUT"
exit $FAIL
