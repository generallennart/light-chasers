#!/usr/bin/env bash
# LAN guard: asking a friend for their station (scripts/dev/seats_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/seats_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --bots=0 --name=HostBot --seats-lan=host > /tmp/lc_seat_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 200 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --seats-lan=client > /tmp/lc_seat_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^SEATS\|SCRIPT ERROR" -A1 /tmp/lc_seat_host.log /tmp/lc_seat_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^SEATS HOST PASS" /tmp/lc_seat_host.log || ! grep -q "^SEATS CLIENT PASS" /tmp/lc_seat_client.log; then echo "SEATS LAN TEST FAILED"; exit 1; fi
echo "SEATS LAN TEST PASSED"
