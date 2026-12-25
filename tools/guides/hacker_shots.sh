#!/usr/bin/env bash
# Shoots the pictures of the HACKER sheet from the real game into
# assets/guides/hacker/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/hacker_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=${KEEP:-$(mktemp -d)}
OUT=assets/guides/hacker
mkdir -p "$OUT"
run() { timeout 280 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline "$@" > "$TMP/log_$RANDOM" 2>&1 || tail -5 "$TMP"/log_*; }
run --spectate --boost-clip=looks --looks-sheet --looks-out="$TMP" --looks-dist=14 --looks-weapons=probe &
sleep 1
run --scenario=1 --test-mode --no-loading --my-ship=Hacker --enemy-ship=Vanguard --hacker-shots="$TMP" &
wait
python3 tools/guides/hacker_crop.py "$TMP" "$OUT"
