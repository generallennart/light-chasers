#!/usr/bin/env bash
# Guard: somebody at an Outpost's roof guns (vision, 29 Dec 2026).
# Usage: roof_hand_guard.sh [godot] [seeds]. REPLAY=dir judges old logs.
#   three Rangers  never without guns inside a minute of their first shot (once a part
#                  of them could be marked, all three were after 45 s)
#   one Vanguard   standing off at 690, 800 or 930 m for some four minutes it is hurt (90 to
#                  94 % measured) and never silences the roof guns unhurt. With 640 m
#                  of reach, as up to v0.22, it opened the vault from there at 100 %
# About 5 min on four cores.
set -u
GODOT=${1:-godot}
SEEDS=${2:-"3 7 11"}
OUT=${REPLAY:-$(mktemp -d)}
cd "$(dirname "$0")/.."
run() { # tag spec seed extra
	timeout 900 "$GODOT" --headless --path . --fixed-fps 20 -- --offline --spectate --pirates=0 \
		--seed="$3" --vault-bench="$2" --vault-stock --vault-full $4 > "$OUT/$1.log" 2>&1
}
export -f run; export GODOT OUT
for s in $SEEDS; do
	echo "T_$s Ranger:3 $s '--vault-dist=1000 --vault-hand --vault-secs=150'"
	for d in 690 800 930; do echo "V_${d}_$s Vanguard:1 $s '--vault-human --vault-hover=$d:0 --vault-secs=260'"; done
done > "$OUT/jobs"
[ -n "${REPLAY:-}" ] || xargs -P"${JOBS:-4}" -L1 bash -c 'run "$@"' _ < "$OUT/jobs"

fail=0
bad() { echo "FAIL: $1"; fail=1; }
for f in "$OUT"/*.log; do
	tag=$(basename "$f" .log)
	grep -q 'SCRIPT ERROR' "$f" && bad "$tag has script errors"
	grep -qE '^VAULT BENCH [A-Z][a-z]+:' "$f" || { bad "$tag printed no result"; continue; }
	case $tag in
	T_*) guns=$(sed -nE 's/^VAULT BENCH after a minute, guns left: //p' "$f")
		echo "$tag | guns a minute after the first shot (-1 = lost): ${guns:-?}"
		left=0; for g in ${guns:-}; do [ "$g" -gt 0 ] && left=$((left+g)); done
		[ $left -gt 0 ] || bad "$tag: three Rangers without a gun inside a minute" ;;
	V_*) said=$(grep '^VAULT BENCH roof guns silent' "$f")
		echo "$tag | ${said:-the roof guns were never silenced}"
		hull=$(echo "$said" | sed -nE 's/.*hull: ([0-9.]+).*/\1/p')
		[ -z "$hull" ] || awk "BEGIN { exit !($hull < 99.0) }" || bad "$tag: the frigate silenced the roof guns unhurt ($hull %)"
		end=$(sed -nE 's/^VAULT BENCH V.*avg hull ([0-9]+)%.*/\1/p' "$f")
		echo "$tag | hull at the end ${end:-?} %"
		[ "${end:-100}" -le 97 ] || bad "$tag: a frigate stands there and nothing hurts it" ;;
	esac
done
[ $fail = 0 ] && echo "ROOF HAND GUARD PASS" || { echo "ROOF HAND GUARD FAIL (logs in $OUT)"; exit 1; }
