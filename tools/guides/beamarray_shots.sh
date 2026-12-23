#!/usr/bin/env bash
# Shoots the pictures of the BEAM ARRAY sheet, three from the real builder and
# one from the real game, into assets/guides/beamarray/ (then: godot
# --headless --path . --import).
# Usage, from the repo root: tools/guides/beamarray_shots.sh
set -e
GODOT=${GODOT:-godot}
TMP=$(mktemp -d)
OUT=assets/guides/beamarray
mkdir -p "$OUT"
run() { local s=$1; shift; timeout 240 xvfb-run -a -s "-screen 0 ${s}x24" "$GODOT" --rendering-driver opengl3 --path . --resolution "$s" -- "$@" > "$TMP/log_$BASHPID" 2>&1 || tail -5 "$TMP/log_$BASHPID"; }
grid() { local out=$1; shift; run 2560x1440 --all-parts --builder=Prism --tool=emitter --empty-hand "$@" --shot="$TMP/$out.png"; }
grid two &
grid loose "--builder-add=emitter@3,0,-2;hull@2,0,-2" &
grid one "--builder-add=aperture@0,0,-3@gun1;hull@0,0,-4" &
wait
run 1280x720 --offline --spectate --boost-clip=looks --looks-sheet --looks-out="$TMP" --looks-dist=50 --looks-weapons=array
python3 - "$TMP" "$OUT" <<'PY'
import sys
from PIL import Image
tmp, out = sys.argv[1:]
def cut(shot, x, y, w, h):
    return Image.open(f"{tmp}/{shot}.png").convert("RGB").crop((x, y, x + w, y + h))
cut("two", 850, 295, 590, 262).save(f"{out}/pieces.png")
cut("loose", 750, 295, 860, 300).save(f"{out}/joined.png")
pair = Image.new("RGB", (1010, 262), (90, 110, 140))   # one prism beside two, a thin line between
pair.paste(cut("one", 865, 375, 503, 262), (0, 0))
pair.paste(cut("two", 860, 295, 503, 262), (507, 0))
pair.save(f"{out}/hotter.png")
cut("array_050_4blown2", 80, 130, 1000, 475).resize((800, 380), Image.LANCZOS).save(f"{out}/blast.png")
PY
[ -n "$KEEP" ] && cp "$TMP"/*.png "$KEEP" || true
rm -rf "$TMP"
