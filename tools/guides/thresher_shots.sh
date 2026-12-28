#!/usr/bin/env bash
# Shoots the pictures of the THRESHER sheet from the real game into
# assets/guides/thresher/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/thresher_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=${KEEP:-$(mktemp -d)}
run() { timeout 280 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline --no-loading "--grinder-shots=$TMP" "$@" > "$TMP/log_$RANDOM" 2>&1 || tail -5 "$TMP"/log_*; }
run --galaxy --seed=5 --pirates=0 --no-bot-teams --grinder-meal &
sleep 1
run --bots=0 --scenario=1 --test-mode --my-ship=Thresher --enemy-ship=Ranger &
sleep 1
run --bots=0 --scenario=1 --test-mode --my-ship=Ranger --enemy-ship=Thresher &
wait
[ -n "$ONLY_SHOTS" ] || python3 tools/guides/thresher_crop.py "$TMP" assets/guides/thresher
