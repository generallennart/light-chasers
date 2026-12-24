#!/usr/bin/env bash
# Guard: an undefended Outpost holds long enough, hurts big raiders and does
# not swat a lone corvette (vision 23 Dec 2026). Usage: outpost_guard.sh [godot] [seeds]
#   one Vanguard   vault no sooner than 120 s after its first shot; alone it
#                  may fail, but takes a third of the vault on at least half
#                  the seeds, and loses a system on at least half
#   three Rangers  vault 80 to 330 s after their first shot
#   one Ranger     alive after 3 min, vault not broken
#   base crew      never aim at the bridge or reactor
#   the base       never dies of a lost reactor; shot at without a pause it
#                  stands a minute after its vault broke on every map, and
#                  two minutes on at least half (time to fetch the Core)
# Runs four at a time; about 5 min on four cores. REPLAY=dir judges old logs.
set -u
GODOT=${1:-godot}
SEEDS=${2:-"5 7 34"}
OUT=${REPLAY:-$(mktemp -d)}
cd "$(dirname "$0")/.."
run() { # tag spec seed extra
	timeout 900 "$GODOT" --headless --path . --fixed-fps 20 -- --offline --spectate --pirates=0 \
		--seed="$3" --vault-bench="$2" --vault-stock --vault-full --vault-dist=1000 $4 > "$OUT/$1.log" 2>&1
}
export -f run; export GODOT OUT
for s in $SEEDS; do
	echo "V_$s Vanguard:1 $s '--vault-human --vault-secs=320'"
	echo "T_$s Ranger:3 $s '--vault-secs=380'"
done > "$OUT/jobs"
for s in $(echo $SEEDS | cut -d' ' -f1-2); do
	echo "R_$s Ranger:1 $s '--vault-human --vault-secs=215'" >> "$OUT/jobs"
done
[ -n "${REPLAY:-}" ] || xargs -P4 -L1 bash -c 'run "$@"' _ < "$OUT/jobs"

fail=0; bit=0; hurt=0; n=0; short=0; runs=0
bad() { echo "FAIL: $1"; fail=1; }
after() { sed -nE 's/^VAULT BENCH first shot on base at .*; vault ([0-9]+) s after it.*/\1/p' "$1"; }
for f in "$OUT"/*.log; do
	tag=$(basename "$f" .log)
	res=$(grep -E '^VAULT BENCH [A-Z][a-z]+:' "$f")
	echo "$tag | $res | $(grep '^VAULT BENCH story' "$f" | cut -c13-200)"
	[ -n "$res" ] || { bad "$tag printed no result"; continue; }
	grep -q 'SCRIPT ERROR' "$f" && { bad "$tag has script errors"; grep -m3 -A6 'SCRIPT ERROR' "$f"; }
	grep '^VAULT BENCH base crew' "$f" | grep -qE 'helm|bridge|command|reactor' && bad "$tag: base crew aimed at the bridge or reactor"
	# Taking the vault must not end the base; three ships that go on shooting
	# at the ruin for minutes may (or a match could never end).
	dead=$(echo "$res" | sed -nE 's/.*base dead at ([0-9]+) s.*/\1/p')
	open=$(echo "$res" | sed -nE 's/.*: vault ([0-9]+) s.*/\1/p')
	[ -z "$dead" ] || { [ -n "$open" ] && [ $((dead - open)) -ge 60 ]; } || bad "$tag: the base died at $dead s, vault ${open:-held}"
	[ -z "$open" ] || runs=$((runs+1))
	[ -z "$dead" ] || [ -z "$open" ] || [ $((dead - open)) -ge 120 ] || short=$((short+1))
	t=$(after "$f")
	case $tag in
	V_*) n=$((n+1))
		left=$(echo "$res" | sed -nE 's/.*, vault ([0-9]+)%.*/\1/p')
		[ "${left:-100}" -le 67 ] && bit=$((bit+1))
		grep -qE '^VAULT BENCH story:.*(laser|cannon|rocket|thruster|shield)' "$f" && hurt=$((hurt+1))
		if [ -n "$t" ]; then
			[ "$t" -ge 120 ] || bad "$tag: vault gone after $t s"
			grep '^VAULT BENCH story' "$f" | grep -q 'VAULT at hull 0%' && bad "$tag: frigate dead at the vault"
		fi ;;
	T_*) { [ -n "$t" ] && [ "$t" -ge 80 ] && [ "$t" -le 330 ]; } || bad "$tag: three corvettes took ${t:-over 330} s" ;;
	R_*) [ -z "$t" ] || bad "$tag: one corvette broke the vault"
		loss=$(echo "$res" | sed -nE 's/.*first loss ([0-9]+) s.*/\1/p')
		[ -z "$loss" ] || [ "$loss" -ge 180 ] || bad "$tag: corvette dead after $loss s" ;;
	esac
done
[ $((bit*2)) -ge $n ] || bad "a stocked frigate took a third of the vault on only $bit of $n maps"
[ $((short*2)) -le $runs ] || bad "on $short of $runs maps the base died within two minutes of its vault"
[ $((hurt*2)) -ge $n ] || bad "the frigate lost a system on only $hurt of $n maps"
[ $fail = 0 ] && echo "OUTPOST GUARD PASS" || { echo "OUTPOST GUARD FAIL (logs in $OUT)"; exit 1; }
