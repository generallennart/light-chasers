#!/usr/bin/env bash
# Headless economy tests in simulated time.
#   tools/econ_test.sh [godot]          mine, haul, refine, print, ghosts, ammo, wreck, salvage
#   tools/econ_test.sh [godot] greed    farming-only team: when does it launch a Behemoth?
set -uo pipefail
GODOT="${1:-godot}"; MODE="${2:-econ}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
timeout 300 "$GODOT" --headless --fixed-fps 20 --path "$ROOT" -- --offline --economy --spectate --bots=1 "--$MODE-test" 2>&1 \
  | grep -E '^\[econ\]|SCRIPT ERROR|ERROR:|"printed"|"wreck"'
exit "${PIPESTATUS[0]}"
