#!/usr/bin/env bash
# LAN guard: choosing a team on the loading cover (specs/change-team-plan.md). Hanna hosts
# (BLUE). Ann would land in RED, clicks BLUE, RED, BLUE: she wakes with Hanna, on every
# screen, and no ship is left behind. Bob clicks nothing: RED; his click after waking does
# nothing. Ann goes and comes back wanting RED: she stays BLUE.
# Usage: tools/team_pick_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D=$(mktemp -d); PIDS=()
trap 'kill -9 "${PIDS[@]}" 2>/dev/null; rm -rf "$D"' EXIT
play() { "$GODOT" --headless --path "$ROOT" -- --team-pick-look "$@" & PIDS+=($!); }
# until LOG WORDS: its newest line holds them
until_said() { for _ in $(seq 240); do grep -a "^PICK" "$D/$1" 2>/dev/null | tail -1 | grep -qE "$2" && return 0; sleep 0.5; done; echo "never: $2 in $1"; tail -2 "$D/$1"; return 1; }
ok=1
play --host --galaxy --teams=2 --name=Hanna > "$D/host.log" 2>&1
until_said host.log "Hanna=0@home" || ok=0
before=$(grep -a "^PICK" "$D/host.log" | tail -1 | sed 's/.*ships //')
play --join=127.0.0.1 --name=Ann --pick-teams=0,1,0 > "$D/ann.log" 2>&1; ANN=${PIDS[-1]}
until_said host.log "Ann=0@home " || ok=0
until_said ann.log "Ann=0@home " || ok=0
after=$(grep -a "^PICK" "$D/host.log" | tail -1 | sed 's/.*ships //')
play --join=127.0.0.1 --name=Bob --pick-late > "$D/bob.log" 2>&1
for l in host ann bob; do until_said $l.log "Ann=0@home Bob=1@home" || ok=0; done
sleep 8
until_said host.log "Ann=0@home Bob=1@home" || ok=0   # his late click changed nothing
kill -9 $ANN; sleep 3
play --join=127.0.0.1 --name=Ann --pick-teams=1 > "$D/ann2.log" 2>&1
sleep 2
until_said ann2.log "Ann=0@[a-z-]+ Bob" || ok=0
sleep 4
for l in host ann2 bob; do until_said $l.log "Ann=0@[a-z-]+ Bob=1" || ok=0; done
echo "ships before $before, after Ann's three clicks $after"
grep -a "^PICK" "$D/host.log" | uniq | tail -14
grep -ah "SCRIPT ERROR" -A2 "$D"/*.log | head -12
grep -aq "SCRIPT ERROR" "$D"/*.log && ok=0
[ $ok = 1 ] && echo "TEAM PICK LAN TEST PASSED" || { echo "TEAM PICK LAN TEST FAILED"; exit 1; }
