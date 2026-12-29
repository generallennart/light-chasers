#!/usr/bin/env bash
# The pictures that come with the game (assets/builder): the parts of the builder's
# list, and our ships in the four teams' colours for the shipyard and the ship list.
# They go stale when a part, a ship's design, a hull, an engine or the team sign is
# drawn anew. Run from the repo root (needs xvfb):
#   tools/part_pictures.sh          take them all again (about 90 s)
#   tools/part_pictures.sh check    red when one no longer looks like the game (about 45 s)
set -uo pipefail
GODOT=${GODOT:-godot}
one() {
  XDG_DATA_HOME=$(mktemp -d) timeout 400 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --builder "$1" 2>&1 </dev/null | grep "PICTURES\|SCRIPT ERROR" -A2 | grep -v "RID\|_free_rids\|ObjectDB\|^--"
  return "${PIPESTATUS[0]}"
}
if [ "${1:-}" = check ]; then A=--icons-check; B=--ships-check; else A=--bake-icons; B=--bake-ships; fi
one $A & P=$!
one $B; R=$?
wait $P || R=1
if [ "${1:-}" != check ]; then
  XDG_DATA_HOME=$(mktemp -d) timeout 280 "$GODOT" --headless --path . --import </dev/null >/dev/null 2>&1   # the game reads the imported ones
fi
exit $R
