#!/usr/bin/env bash
# The same whole match without a window, and which functions its time goes to: 60 frames
# after each of the minutes below. tools/long_profile.sh GODOT OUTDIR SEED [teams] [minutes]
# Read one: python3 -I tools/step_profile.py OUTDIR/prof_60.log 30
set -u
mkdir -p "$2"; OUT="$(cd "$2" && pwd)"; cd "$(dirname "$0")/.."
"$1" -d --profiling --headless --fixed-fps 30 --path . -- --offline --galaxy --economy --no-loading --bot-teams --bots=1 \
	--teams="${4:-4}" --systems=5 --quality=0 --seed="$3" --long-watch="${5:-75}" 2>&1 | awk -v out="$OUT" '
	/^\[long\]/ { print | "cat 1>&2"; print > (out "/host.log"); fflush()
		if (match($0, /"min":[0-9]+/)) { m = substr($0, RSTART + 6, RLENGTH - 6)
			if (m == 1 || m == 2 || m == 10 || m == 15 || m == 30 || m == 45 || m == 60 || m == 74) { f = out "/prof_" m ".log"; left = 60; print "[step] start" > f } } next }
	/^\[/ || /SCRIPT ERROR/ { print > (out "/host.log"); next }
	left > 0 { if (/^FRAME/) { left--; if (left == 0) { print "[step] stop" > f; close(f); next } } print > f }'
