#!/usr/bin/env bash
# Shoots the pictures of the DISRUPT sheet from the real game into
# assets/guides/disrupt/, and the bombs and the ward of the BOMBS sheet into
# assets/guides/bombs/ (then: godot --headless --path . --import).
# Usage, from the repo root: tools/guides/disrupt_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=$(mktemp -d)
OUT=assets/guides/disrupt
mkdir -p "$OUT" assets/guides/bombs
run() { timeout 240 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path . --resolution 1280x720 -- --offline "$@" > "$TMP/log" 2>&1 || tail -5 "$TMP/log"; }
run --spectate --boost-clip=looks --looks-sheet --looks-out="$TMP" --looks-dist=24 --looks-weapons=ion,emp,firebomb,breachbomb,ward &
sleep 1
run --scenario=1 --test-mode --no-loading --my-ship=Vanguard --enemy-ship=Ranger --disrupt-shots="$TMP" &
wait
python3 - "$TMP" "$OUT" <<'PY'
import sys
from PIL import Image
tmp, out = sys.argv[1:]
WIDE = (230, 160, 1030, 540)   # the hit, as wide as a card
for name, shot, box in [("ion", "ion_024_3works", WIDE), ("emp", "emp_024_2hit1", WIDE), ("fire", "firebomb_024_3works", WIDE),
        ("breach", "breachbomb_024_3works", WIDE), ("ward", "ward_024_2hit2", WIDE), ("stun", "stun", (350, 232, 854, 471))]:
    Image.open(f"{tmp}/{shot}.png").convert("RGB").crop(box).save(f"{out if name in ('ion', 'emp', 'stun') else 'assets/guides/bombs'}/{name}.png")
PY
mkdir "$TMP/tiles"
run --builder --save-icons="$TMP/tiles"
for t in ion emp stunner; do
	convert "$TMP/tiles/tile_$t.png" -trim +repage "$OUT/tile_$t.png"
done
[ -n "$KEEP" ] && cp "$TMP"/*.png "$KEEP" || true
rm -rf "$TMP"
