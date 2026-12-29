#!/usr/bin/env bash
# LAN guard: two people on one drawing (scripts/dev/draw_lan_test.gd), once with
# the host's ship and once with the other's. Usage: tools/draw_lan.sh [godot-binary] ["owner guest"]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
for H in ${2:-owner guest}; do
  C=guest; [[ $H == guest ]] && C=owner
  A=$(mktemp -d); B=$(mktemp -d)
  XDG_DATA_HOME="$A" "$GODOT" --headless --path "$ROOT" -- --host --galaxy --together --draw-along --name=Anna --designs-dir="$A" --draw-lan=$H > /tmp/lc_draw_host.log 2>&1 &
  HOST=$!
  sleep ${LAN_WAIT:-3}   # the host is up (a busy machine needs more)
  XDG_DATA_HOME="$B" timeout 150 "$GODOT" --headless --path "$ROOT" -- --play --draw-along --name=Ben --designs-dir="$B" --draw-lan=$C --draw-late=0.2 > /tmp/lc_draw_client.log 2>&1
  for _ in $(seq 40); do kill -0 $HOST 2>/dev/null || break; sleep 1; done; kill $HOST 2>/dev/null; wait $HOST 2>/dev/null
  echo "the host is the $H:"
  grep -h "^DRAWLAN\|SCRIPT ERROR" -A2 /tmp/lc_draw_host.log /tmp/lc_draw_client.log | grep -v "^--" | cut -c1-240 | head -30
  [[ $(cat /tmp/lc_draw_host.log /tmp/lc_draw_client.log | grep -c "^DRAWLAN .* PASS") -eq 2 ]] || FAIL=1
  rm -rf "$A" "$B"
done
if [[ $FAIL -ne 0 ]]; then echo "DRAW LAN TEST FAILED"; exit 1; fi
echo "DRAW LAN TEST PASSED"
