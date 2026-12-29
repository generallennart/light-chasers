#!/usr/bin/env bash
# Shoots the pictures of THE YARD's sheet from FIRST MATCH's goal 3 into
# assets/guides/yard/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/yard_shots.sh   (about 10 min)
set -e
GODOT=${GODOT:-godot}
TMP=${KEEP:-$(mktemp -d)}
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline --tutorial=14 --tutorial-autoplay --first-quick "--yard-guide=$TMP" > "$TMP/log" 2>&1 &
while [ ! -f "$TMP/aboard.png" ] && kill -0 $! 2> /dev/null; do sleep 2; done
sleep 1; pkill -f -- "--yard-guide=$TMP" || true   # the game too: killing xvfb-run alone leaves it
python3 tools/guides/yard_crop.py "$TMP" assets/guides/yard
