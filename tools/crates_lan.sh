#!/usr/bin/env bash
# LAN guard: a joined player sees a friend's load go ashore
# (CrateRun). Host and client on this machine; the client has a screen if xvfb is there. No other Godot
# may run (shared discovery port). Usage: tools/crates_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --name=HostBot --crates-test=host > /tmp/lc_crates_host.log 2>&1 &
HOST=$!
# The host listens itself until its match runs: a friend who starts sooner cannot find it.
for _ in $(seq 120); do grep -q '"event":"join"' /tmp/lc_crates_host.log && break; sleep 0.5; done; sleep 1
timeout 200 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --rendering-driver opengl3 --audio-driver Dummy --resolution 640x360 --path "$ROOT" -- --play --name=ClientBot --crates-test=client > /tmp/lc_crates_client.log 2>&1
kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "CRATES" /tmp/lc_crates_client.log
grep -h "SCRIPT ERROR" -A2 /tmp/lc_crates_host.log /tmp/lc_crates_client.log | head -12
if grep -q "CRATES CLIENT PASS" /tmp/lc_crates_client.log && ! grep -q "SCRIPT ERROR" /tmp/lc_crates_host.log /tmp/lc_crates_client.log; then
  echo "CRATES TEST PASSED"
else
  echo "CRATES TEST FAILED"; exit 1
fi
