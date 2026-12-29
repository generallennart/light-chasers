#!/usr/bin/env bash
# LAN guard: a joined player's line after death names the part that ended the
# ship (end_lan_test.gd), once for the reactor and once for the cockpit. Headless;
# no other Godot may run (shared discovery port). Usage: tools/end_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
bad=0
for k in heart brain; do
  "$GODOT" --headless --path "$ROOT" -- --host --scenario=1 --bots=0 --my-ship=Ranger --enemy-ship=Ranger --name=HostBot --end-test=$k > /tmp/lc_end_host_$k.log 2>&1 &
  HOST=$!
  sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
  timeout 100 "$GODOT" --headless --path "$ROOT" -- --join=127.0.0.1 --name=ClientBot --end-test=$k --end-guest > /tmp/lc_end_client_$k.log 2>&1
  kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
  grep -h "^END" /tmp/lc_end_host_$k.log /tmp/lc_end_client_$k.log
  grep -h "SCRIPT ERROR" -A2 /tmp/lc_end_host_$k.log /tmp/lc_end_client_$k.log | head -12
  grep -q "END CLIENT PASS" /tmp/lc_end_client_$k.log && ! grep -q "SCRIPT ERROR" /tmp/lc_end_host_$k.log /tmp/lc_end_client_$k.log || bad=1
done
[ $bad = 0 ] && echo "END TEST PASSED" || { echo "END TEST FAILED"; exit 1; }
