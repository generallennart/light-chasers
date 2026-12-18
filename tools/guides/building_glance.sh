#!/usr/bin/env bash
# Re-shoots the BUILDING AT A GLANCE pictures from the real builder
# (1600x900, xvfb + GL compatibility) and crops them into
# assets/guides/building/1..6.png. Run from the repo root after builder
# changes so the sheet never shows an old screen.
set -e
GODOT=${GODOT:-godot}
TMP=$(mktemp -d)
run() { xvfb-run -a -s "-screen 0 1600x900x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1600x900 -- "$@" >/dev/null 2>&1; }
shot() { run --builder "$@"; }
shot --builder=Vanguard --layer=1 --shot="$TMP/van1.png"
# Flight frame: tools/guides/src/fly.png (fixed still). To re-shoot it:
#   run --offline --bots=1 --scenario=1 --my-ship=Lancer --enemy-ship=Ranger --shot=/tmp/fly.png  at --resolution 1600x850 (use /tmp/fly.png_1.png)
shot --builder=Ranger --tool=laser --mouse=600,470 --shot="$TMP/place.png"
shot --builder=Vanguard --shot="$TMP/van.png"
shot --builder-cold --shot="$TMP/cold.png"
shot --builder=Lancer --shot="$TMP/lancer.png"
python3 tools/guides/building_glance.py "$TMP" assets/guides/building
rm -rf "$TMP"
