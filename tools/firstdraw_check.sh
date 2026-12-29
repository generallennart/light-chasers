#!/usr/bin/env bash
# Guard (perf, vision 2026-12-17): no shader may compile for the first time
# mid-game. GL Compatibility compiles a shader when it is first DRAWN; the
# loading screen's FxWarm must have drawn it already. Two rendered runs
# (xvfb + llvmpipe, tiny window): a galaxy cruise and a duel. Any shader
# first drawn after the warm-up fails (perf_probe --perf-firstdraw).
# Plus a static check: shaders built in code (Shader.new()) must be listed
# in the allowlist below and warmed in FxWarm section 6.
# Usage: tools/firstdraw_check.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
# Code-built shaders and where they are warmed (FxWarm section 6) or why not.
ALLOW='assets/scripts/nebula_fog.gd|assets/scripts/hulk_look.gd|assets/scripts/zone_edge.gd|assets/scripts/fx_warm.gd|scripts/clarity/clarity_fx.gd|scripts/clarity/globe.gd|scripts/clarity/pane_mask.gd|scripts/galaxy/phenomena_art.gd|scripts/galaxy/galaxy.gd|scripts/clarity/wind_line.gd'
# globe.gd, pane_mask.gd: drawn from the first frame of every match (inside the loading cover).
# phenomena_art.gd: debug_effect_rims, a dev aid only. galaxy.gd _star: unused legacy.
BAD=$(cd "$ROOT" && grep -rn "Shader.new()" scripts assets --include=*.gd | grep -v "^scripts/dev/" | grep -vE "^($ALLOW)" || true)
if [[ -n "$BAD" ]]; then
	echo "FIRSTDRAW STATIC FAIL: Shader.new() outside the warmed list (put it in a .gdshader or warm it in FxWarm section 6, then add it here):"
	echo "$BAD"; FAIL=1
else
	echo "FIRSTDRAW STATIC PASS"
fi
run() {
	local name=$1; shift
	timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --path "$ROOT" --resolution 320x180 -- "$@" --perf=/tmp/firstdraw_$name.txt --perf-firstdraw > /tmp/firstdraw_$name.log 2>&1
	local rc=$?
	grep "\[firstdraw\]" /tmp/firstdraw_$name.log | sort -u | head -20
	local verdict; verdict=$(grep -m1 "FIRSTDRAW" /tmp/firstdraw_$name.txt 2>/dev/null)
	echo "$name: ${verdict:-no verdict (exit $rc)}"
	[[ $rc -eq 0 && "$verdict" == FIRSTDRAW\ PASS* ]] || FAIL=1
}
run cruise --offline --galaxy --seed=5 --quality=2 --perf-warm=8 --perf-win=1 --perf-cruise=70
run duel --offline --sim=999 --my-ship=Vanguard --enemy-ship=Ranger --bots=1 --quality=2 --perf-warm=8 --perf-win=30
if [[ $FAIL -ne 0 ]]; then echo "FIRSTDRAW CHECK FAILED"; exit 1; fi
echo "FIRSTDRAW CHECK PASSED"
