#!/usr/bin/env bash
# Shoots the pictures of the FIELD POST sheet from the real game into
# assets/guides/post/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/post_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=${KEEP:-$(mktemp -d)}
run() { timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline --galaxy --pirates=0 "$@" > "$TMP/log_$RANDOM" 2>&1 || tail -5 "$TMP"/log_*; }
run --seed=3 --bots=0 "--post-shots=$TMP/kit" &
sleep 1
run --seed=5 --systems=3 --no-bot-teams "--post-site-shots=$TMP/s" &
wait
[ -n "$ONLY_SHOTS" ] || python3 tools/guides/post_crop.py "$TMP" assets/guides/post
