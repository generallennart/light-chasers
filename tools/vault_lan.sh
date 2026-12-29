#!/usr/bin/env bash
# LAN guard: a guest sees the shutters over a vault shut and open (scripts/dev/vault_lan_test.gd). Host
# and client on this machine, headless. Usage: tools/vault_lan.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$GODOT" --headless --path "$ROOT" -- --host --galaxy --seed=3 --bots=0 --pirates=0 --name=HostBot --vault-lan=host > /tmp/lc_vault_host.log 2>&1 &
HOST=$!
for _ in $(seq 60); do grep -q "economy on" /tmp/lc_vault_host.log && break; sleep 0.5; done; sleep 2
timeout 120 "$GODOT" --headless --path "$ROOT" -- --play --name=ClientBot --vault-lan=client > /tmp/lc_vault_client.log 2>&1
CS=$?
for _ in $(seq 20); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
grep -h "^VAULT\|SCRIPT ERROR" -A1 /tmp/lc_vault_host.log /tmp/lc_vault_client.log
if [[ $CS -ne 0 ]] || ! grep -q "^VAULT HOST PASS" /tmp/lc_vault_host.log || ! grep -q "^VAULT CLIENT PASS" /tmp/lc_vault_client.log; then echo "VAULT LAN TEST FAILED"; exit 1; fi
echo "VAULT LAN TEST PASSED"
