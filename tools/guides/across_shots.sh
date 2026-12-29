#!/usr/bin/env bash
# Shoots the pictures of the GETTING ACROSS sheet from the real game into
# assets/guides/across/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/across_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=${KEEP:-$(mktemp -d)}
run() { timeout "${FOR:-280}" xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline --no-loading "$@" > "$TMP/log_$RANDOM" 2>&1 || tail -5 "$TMP"/log_*; }
run --bots=0 --scenario=1 --my-ship=Wasp --enemy-ship=Ranger "--across-shots=$TMP" &
sleep 1
run --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=Vanguard "--across-shots=$TMP" &
sleep 1
FOR=90 run --bots=0 --scenario=1 --my-ship=Wasp --enemy-ship=Ranger "--pod-guard=$TMP/" &   # lands, lands_flight
wait
# The window at a ship with point defence: the lesson's own ship, on the first step that shows it.
FOR=900 run --tutorial=8 --tutorial-autoplay --quality=0 "--tutorial-shots=$TMP/s"
cp "$TMP"/s*_guard.png "$TMP/guard.png"
[ -n "$ONLY_SHOTS" ] || python3 tools/guides/across_crop.py "$TMP" assets/guides/across
