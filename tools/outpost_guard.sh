#!/usr/bin/env bash
# Guard: an undefended Outpost holds long enough, hurts big raiders and does
# not swat a lone corvette (vision 23 Dec 2026). Usage: outpost_guard.sh [godot] [seeds]
# What v0.21 ships, flown by people (vision 28 Dec): a full frigate has the vault
# 75 to 105 s after its first shot, three Rangers with two people each after 5.5
# to 8 min with nobody lost, one Ranger never. The bots here have somebody at
# every seat of every ship, so their frigates take a third longer than people
# and their Rangers half as long: the marks below are the bots' own.
#   (one ship: a person at every seat and one who carries, who works for free no more)
#   one Vanguard   vault 95 to 200 s after its first shot on average (118 and 155 measured 28 Dec, single maps 86 to 218); over five
#                  maps it leaves 20 % of the vault at most and opens some
#                  (games must end, vision 24 Dec), and loses two systems or
#                  more in all. Counted over all maps, never per map: one map
#                  in four goes either way, and a count of three said FAIL
#                  every fourth time with nothing changed
#   one Citadel    the same marks as the Vanguard (vision 28 Dec)
#   two Vanguards  not under a minute
#   three Rangers  vault 75 to 270 s after their first shot (90 to 160 measured 29 Dec, with
#                  the open vault at 3.0; people need 177 to 307, vision wants 2 to 4.5 min)
#   one Ranger     alive after 100 s (nobody mends here: 139 to 221 measured; with
#                  somebody mending it lives on), vault not broken after ten (one with two
#                  people had it after 490 s, unhurt, while the Outpost's lasers were walled in)
#   base crew      never aim at the bridge, the reactor or a gun
#   the base       never dies of a lost reactor; shot at without a pause it
#                  stands a minute after its vault broke on every map, and
#                  two minutes on at least half (time to fetch the Core)
# ROOF="--roof-full" = the same with every addition on the roof.
# Runs four at a time; about 12 min on four cores. REPLAY=dir judges old logs.
set -u
GODOT=${1:-godot}
SEEDS=${2:-"5 7 34"}
MORE=${3-"3 9"}   # further maps for the lone Vanguard only
OUT=${REPLAY:-$(mktemp -d)}
cd "$(dirname "$0")/.."
run() { # tag spec seed extra
	timeout 900 "$GODOT" --headless --path . --fixed-fps 20 -- --offline --spectate --pirates=0 \
		--seed="$3" --vault-bench="$2" --vault-stock --vault-full --vault-dist=1000 $4 ${ROOF:-} > "$OUT/$1.log" 2>&1
}
export -f run; export GODOT OUT ROOF=${ROOF:-}
for s in $SEEDS; do
	echo "V_$s Vanguard:1 $s '--vault-human --vault-secs=320'"
	echo "T_$s Ranger:3 $s '--vault-secs=420'"
done > "$OUT/jobs"
for s in $MORE; do echo "V_$s Vanguard:1 $s '--vault-human --vault-secs=320'"; done >> "$OUT/jobs"
for s in $(echo $SEEDS | cut -d' ' -f1-2); do
	echo "R_$s Ranger:1 $s '--vault-human --vault-secs=600'" >> "$OUT/jobs"
	echo "V_c$s Citadel:1 $s '--vault-human --vault-secs=320'" >> "$OUT/jobs"
	echo "P_$s Vanguard:2 $s '--vault-human --vault-secs=260'" >> "$OUT/jobs"
done
[ -n "${REPLAY:-}" ] || xargs -P4 -L1 bash -c 'run "$@"' _ < "$OUT/jobs"

fail=0; maps=0; splits=0; bit=0; hurt=0; left_all=0; n=0; short=0; runs=0; times=0; timed=0
bad() { echo "FAIL: $1"; fail=1; }
after() { sed -nE 's/^VAULT BENCH first shot on base at .*; vault ([0-9]+) s after it.*/\1/p' "$1"; }
for f in "$OUT"/*.log; do
	tag=$(basename "$f" .log)
	res=$(grep -E '^VAULT BENCH [A-Z][a-z]+:' "$f")
	echo "$tag | $res | $(grep '^VAULT BENCH story' "$f" | cut -c13-200)"
	[ -n "$res" ] || { bad "$tag printed no result"; continue; }
	grep -q 'SCRIPT ERROR' "$f" && { bad "$tag has script errors"; grep -m3 -A6 'SCRIPT ERROR' "$f"; }
	grep '^VAULT BENCH base crew' "$f" | grep -qE 'helm|bridge|command|reactor|laser|cannon|rocket' && bad "$tag: base crew aimed at the bridge, the reactor or a gun"
	# Taking the vault must not end the base; three ships that go on shooting
	# at the ruin for minutes may (or a match could never end).
	dead=$(echo "$res" | sed -nE 's/.*base dead at ([0-9]+) s.*/\1/p')
	open=$(echo "$res" | sed -nE 's/.*: vault ([0-9]+) s.*/\1/p')
	[ -z "$dead" ] || { [ -n "$open" ] && [ $((dead - open)) -ge 60 ]; } || bad "$tag: the base died at $dead s, vault ${open:-held}"
	[ -z "$open" ] || runs=$((runs+1))
	[ -z "$dead" ] || [ -z "$open" ] || [ $((dead - open)) -ge 120 ] || short=$((short+1))
	# Shot loose round its heart it once dropped its bigger half, 71 to 106 parts. In
	# two (more than 45 parts) before its vault opens: never. After that bots go on
	# shooting into the hole, people fly in for the Core: on a quarter of the maps at
	# most (with a hull layer two wide below 5 of 14, two of them before; 29 Dec).
	split=$(grep -oE 'broke_off","parts":[0-9]+,"ship":"Outpost","t":[0-9]+' "$f" | sed -E 's/.*parts":([0-9]+),.*"t":([0-9]+)/\1 \2/' | awk '$1 > 45 { print $2; exit }')
	maps=$((maps+1))
	if [ -n "$split" ]; then
		splits=$((splits+1))
		{ [ -n "$open" ] && [ "$split" -ge "$open" ]; } || bad "$tag: the base broke in two at $split s, vault ${open:-held}"
	fi
	t=$(after "$f")
	case $tag in
	V_*) n=$((n+1))
		left=$(echo "$res" | sed -nE 's/.*, vault ([0-9]+)%.*/\1/p')
		left_all=$((left_all+${left:-100}))
		[ "${left:-100}" -le 5 ] && bit=$((bit+1))
		hurt=$((hurt+$(grep '^VAULT BENCH story' "$f" | grep -oE '(laser|cannon|rocket|thruster|shield|reactor|helm|bridge)[a-z_]* [0-9]+ s' | wc -l)))
		if [ -n "$t" ]; then
			times=$((times+t)); timed=$((timed+1))
			[ "$t" -ge 80 ] || bad "$tag: vault gone after $t s"
			grep '^VAULT BENCH story' "$f" | grep -q 'VAULT at hull 0%' && bad "$tag: frigate dead at the vault"
		fi ;;
	T_*) { [ -n "$t" ] && [ "$t" -ge 75 ] && [ "$t" -le 270 ]; } || bad "$tag: three corvettes took ${t:-too many} s" ;;
	P_*) [ -z "$t" ] || [ "$t" -ge 60 ] || bad "$tag: two frigates took $t s" ;;
	R_*) [ -z "$t" ] || bad "$tag: one corvette broke the vault"
		loss=$(echo "$res" | sed -nE 's/.*first loss ([0-9]+) s.*/\1/p')
		[ -z "$loss" ] || [ "$loss" -ge 100 ] || bad "$tag: corvette dead after $loss s" ;;
	esac
done
[ $n = 0 ] || [ $bit -ge 1 ] || bad "a stocked frigate opened the vault on none of $n maps"
[ $n = 0 ] || [ $((left_all/n)) -le 20 ] || bad "a stocked frigate left $((left_all/n)) % of the vault on average"
# An average of two is chance (one map runs from 110 to 210 s with nothing
# changed), and a vault that mostly holds is not too weak: three or more.
[ $timed -lt 3 ] || { [ $((times/timed)) -ge 95 ] && [ $((times/timed)) -le 200 ]; } || bad "a lone frigate opens the vault in $((times/timed)) s on average"
[ $((short*2)) -le $runs ] || bad "on $short of $runs maps the base died within two minutes of its vault"
[ $n -lt 3 ] || [ $hurt -ge 2 ] || bad "the frigates lost only $hurt systems on $n maps"
[ $((splits*4)) -le $maps ] || bad "the base broke in two on $splits of $maps maps"
echo "in two after its vault opened: $splits of $maps maps"
echo "lone frigate: vault opened on $bit of $n maps, $((n ? left_all/n : 0)) % left on average, $((timed ? times/timed : 0)) s when it opened, $hurt systems lost"
[ $fail = 0 ] && echo "OUTPOST GUARD PASS" || { echo "OUTPOST GUARD FAIL (logs in $OUT)"; exit 1; }
