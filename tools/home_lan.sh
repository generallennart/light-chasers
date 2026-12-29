#!/usr/bin/env bash
# LAN guard: a joined player at home earns Scrip and trades at the base
# (home_market.gd). Host and client on this machine, headless; no other Godot
# may run (shared discovery port). Usage: tools/home_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --home-test=host > /tmp/lc_home_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
timeout 200 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --home-test=client > /tmp/lc_home_client.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "HOME" /tmp/lc_home_client.log
grep -h "SCRIPT ERROR" -A2 /tmp/lc_home_host.log /tmp/lc_home_client.log | head -12
if grep -q "HOME CLIENT PASS" /tmp/lc_home_client.log && ! grep -q "SCRIPT ERROR" /tmp/lc_home_host.log /tmp/lc_home_client.log; then
  echo "HOME TEST PASSED"
else
  echo "HOME TEST FAILED"; exit 1
fi
