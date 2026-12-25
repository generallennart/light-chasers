#!/usr/bin/env bash
# Starts a headless host and a headless client on this machine and checks
# that the client finds the host through LAN discovery (the Play button),
# connects, and that both see each other's ships. Usage: tools/smoke_lan.sh [godot-binary]
set -euo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$ROOT" -- --host --name=HostBot --smoke-test > /tmp/lc_host.log 2>&1 &
HOST=$!
# The host listens itself until its match runs: a friend who starts sooner cannot.
for _ in $(seq 60); do grep -q '"event":"join"' /tmp/lc_host.log && break; sleep 0.5; done; sleep 1
"$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --smoke-test > /tmp/lc_client.log 2>&1 || CLIENT_FAIL=1
wait $HOST || HOST_FAIL=1
echo "--- host";   cat /tmp/lc_host.log
echo "--- client"; cat /tmp/lc_client.log
if [[ -n "${HOST_FAIL:-}" || -n "${CLIENT_FAIL:-}" ]]; then echo "SMOKE TEST FAILED"; exit 1; fi
echo "SMOKE TEST PASSED"
