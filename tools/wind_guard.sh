#!/usr/bin/env bash
# Wolf-Rayet shell crossing guard (vision 19 Dec): a Dart cruising straight
# in through the wall takes 1.7-3.5x the gap route (the whole crossing, in and out,
# is what ends at about 3 clear ways: vision 24 Dec, --cross-bench=wolf_rayet);
# straight out takes less than half of straight in, and never more than 60 s (the wind
# helps you leave, the gap stays the quickest way; measured against the gap the
# limit moved with every small change to the Dart's turning). Four headless runs in parallel (~3 min).
# Usage: tools/wind_guard.sh [godot] [design]
GODOT=${1:-godot}
DESIGN=${2:-}
D=""; [ -n "$DESIGN" ] && D="--wind-design=$DESIGN"
B="--offline --galaxy --seed=5 --system-types=,wolf_rayet,wolf_rayet,wolf_rayet --pirates=0 --no-bot-teams --wind-cross $D"
T=$(mktemp -d)
for v in in in_gap out out_gap; do
	F=""; [[ $v == out* ]] && F="--wind-out"; [[ $v == *gap ]] && F="$F --wind-gap"
	timeout 1500 "$GODOT" --headless --path . --fixed-fps 60 -- $B $F > "$T/$v.log" 2>&1 &
done
wait
t() { grep -h "WIND DONE" "$T/$1.log" | sed -E 's/.* in ([0-9]+) s .*/\1/'; }
IN=$(t in); ING=$(t in_gap); OUT=$(t out); OUTG=$(t out_gap)
echo "WIND GUARD times: in $IN s (gap $ING s), out $OUT s (gap $OUTG s)"
if [ -z "$IN" ] || [ -z "$ING" ] || [ -z "$OUT" ] || [ -z "$OUTG" ]; then
	echo "WIND GUARD FAIL: a run did not finish"; grep -h "WIND\|ERROR" "$T"/*.log | tail -20; exit 1
fi
python3 - "$IN" "$ING" "$OUT" "$OUTG" <<'P'
import sys
i, ig, o, og = map(float, sys.argv[1:])
r = i / ig
ok = 1.7 <= r <= 3.5 and o <= i / 2 and o <= 60
print("WIND GUARD %s: in/gap %.2f (1.7-3.5), out/in %.2f (at most 0.5), out %.0f s (at most 60), by the gap %.0f s" % ("PASS" if ok else "FAIL", r, o / i, o, og))
sys.exit(0 if ok else 1)
P
