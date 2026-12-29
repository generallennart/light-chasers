#!/usr/bin/env bash
# Takes the pictures of the builder's parts list anew (assets/builder/parts.png + .json).
# and of our ships (ships_0..3.webp + ships.json).
# Run from the repo root after a part's model, a ship's design or the look of a hull changed.
#   tools/part_pictures.sh          the parts
#   tools/part_pictures.sh ships    the ships, in the four teams' colours (2 min)
#   tools/part_pictures.sh check    say which no longer look like the part
set -e
GODOT=${GODOT:-godot}
FLAG=--bake-icons; [ "$1" = check ] && FLAG=--icons-check; [ "$1" = ships ] && FLAG=--bake-ships
export XDG_DATA_HOME=$(mktemp -d)
xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --builder $FLAG 2>&1 </dev/null | grep "PICTURES\|SCRIPT ERROR" -A3
