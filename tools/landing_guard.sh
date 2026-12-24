#!/usr/bin/env bash
# Guard: a ship held on cruise toward a landing site comes down at the site,
# on the home moon and on a big world (vision 24 Dec: cruise once steered round
# the ground and threw it 9 km away), docks, leaves and sets down beside the
# post without a scratch; and the post's guns see out of its ground works.
# Three headless runs at once, about 100 s. Usage: tools/landing_guard.sh [godot-binary]
set -uo pipefail
GODOT="${1:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
run() {
  timeout 300 "$GODOT" --headless --fixed-fps 60 --path "$ROOT" -- --offline --galaxy --economy --field-posts \
    --pirates=0 --bots=0 --no-enemies --no-bot-teams --post-raid=Lancer:1 --post-ground --landing-sites --post-site \
    --seed=5 "${@:2}" > "$OUT/$1.log" 2>&1
}
run moon --systems=3 --post-land &
run world --systems=5 --post-site-out --post-land &
run works --systems=3 --post-works-test --post-shot=x &
wait
bad=0
for one in moon world works; do
  grep -hE "POST on|POST LAND [a-zPF]|WORKS (FAIL|GUARD)|SCRIPT ERROR" "$OUT/$one.log"
  grep -qE "POST LAND PASS|WORKS GUARD PASS" "$OUT/$one.log" && ! grep -q "SCRIPT ERROR" "$OUT/$one.log" || bad=1
done
rm -rf "$OUT"
[ $bad = 0 ] && echo "LANDING GUARD PASSED" || { echo "LANDING GUARD FAILED"; exit 1; }
