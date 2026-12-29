#!/usr/bin/env bash
# LAN guard: a client's own saved ship (one the host does not have) gets
# printed in a galaxy match. Host and client on this machine, headless, each
# with its own designs folder. Usage: tools/carry_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
H=$(mktemp -d); C=$(mktemp -d)
cp "$ROOT/tools/carry_ship.json" "$C/Carrier Test.json"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --designs-dir="$H" --carry-test=host > /tmp/lc_carry_host.log 2>&1 &
HOST=$!
sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
"$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --designs-dir="$C" --carry-test=client > /tmp/lc_carry_client.log 2>&1 &
CLIENT=$!
wait $HOST; HS=$?
for _ in $(seq 30); do kill -0 $CLIENT 2>/dev/null || break; sleep 1; done; kill $CLIENT 2>/dev/null; wait $CLIENT 2>/dev/null
grep -h "CARRY" /tmp/lc_carry_host.log /tmp/lc_carry_client.log
grep -h "SCRIPT ERROR" -A2 /tmp/lc_carry_host.log /tmp/lc_carry_client.log | head -12
FAIL=0
[[ $HS -ne 0 ]] || ! grep -q "CARRY PASS" /tmp/lc_carry_host.log && FAIL=1
grep -q "CARRY CLIENT PASS" /tmp/lc_carry_client.log || FAIL=1
grep -q "CARRY FAIL" /tmp/lc_carry_host.log && FAIL=1
# Skirmish, twice: the client offers its ship (the host picks it), then
# brings it ("Bring my own ship").
for MODE in offer own; do
  EXTRA=""; [[ $MODE == own ]] && EXTRA="--bring-own"
  "$GODOT" --headless --path "$ROOT" -- --host --scenario=0 --name=HostBot --designs-dir="$H" --carry-test=host-skirmish > /tmp/lc_carry_host.log 2>&1 &
  HOST=$!
  sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
  "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --designs-dir="$C" "--my-ship=Carrier Test" $EXTRA --carry-test=client-skirmish > /tmp/lc_carry_client.log 2>&1 &
  CLIENT=$!
  wait $HOST; HS=$?
  for _ in $(seq 30); do kill -0 $CLIENT 2>/dev/null || break; sleep 1; done; kill $CLIENT 2>/dev/null; wait $CLIENT 2>/dev/null
  echo "skirmish ($MODE):"; grep -h "CARRY" /tmp/lc_carry_host.log /tmp/lc_carry_client.log
  grep -h "SCRIPT ERROR" -A2 /tmp/lc_carry_host.log /tmp/lc_carry_client.log | head -8
  [[ $HS -ne 0 ]] || ! grep -q "CARRY PASS" /tmp/lc_carry_host.log && FAIL=1
  grep -q "CARRY CLIENT PASS" /tmp/lc_carry_client.log || FAIL=1
  grep -q "CARRY FAIL" /tmp/lc_carry_host.log && FAIL=1
done
rm -rf "$H" "$C"
if [[ $FAIL -ne 0 ]]; then echo "CARRY TEST FAILED"; exit 1; fi
echo "CARRY TEST PASSED"
