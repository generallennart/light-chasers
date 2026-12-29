#!/usr/bin/env bash
# LAN guard: two people and one change at the dock, over the builder's button
# (scripts/dev/refit_play_test.gd). Usage: tools/refit_play_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
A=$(mktemp -d); B=$(mktemp -d)
XDG_DATA_HOME="$A" "$GODOT" --headless --path "$ROOT" -- --host --galaxy --together --bots=0 --no-bot-teams --pirates=0 --name=Anna --refit-play=host > /tmp/lc_rplay_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
XDG_DATA_HOME="$B" timeout 200 "$GODOT" --headless --path "$ROOT" -- --play --name=Ben --refit-play=client > /tmp/lc_rplay_client.log 2>&1
for _ in $(seq 30); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^REFITPLAY\|SCRIPT ERROR" -A2 /tmp/lc_rplay_host.log /tmp/lc_rplay_client.log | cut -c1-300 | head -40
rm -rf "$A" "$B"
if [[ $(cat /tmp/lc_rplay_host.log /tmp/lc_rplay_client.log | grep -c "^REFITPLAY .* PASS") -ne 2 ]]; then echo "REFIT PLAY LAN TEST FAILED"; exit 1; fi
echo "REFIT PLAY LAN TEST PASSED"
