#!/usr/bin/env bash
# LAN guard: a bot boards the second player (scripts/dev/board_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/board_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot --board-lan=host > /tmp/lc_board_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --board-lan=client > /tmp/lc_board_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^BOARDLAN\|SCRIPT ERROR" -A1 /tmp/lc_board_host.log /tmp/lc_board_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^BOARDLAN HOST PASS" /tmp/lc_board_host.log || ! grep -q "^BOARDLAN CLIENT PASS" /tmp/lc_board_client.log; then echo "BOARD LAN TEST FAILED"; exit 1; fi
echo "BOARD LAN TEST PASSED"
