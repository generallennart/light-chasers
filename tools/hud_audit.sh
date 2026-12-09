#!/bin/bash
# HUD audit: one screenshot set per screen state.
cd /home/claude/light-chasers
O=${1:-/tmp/audit/out}; mkdir -p $O
G="xvfb-run -a -s \"-screen 0 1600x900x24\" godot --rendering-driver opengl3 --path . --resolution 1600x900"
run() { name=$1; shift; eval timeout 200 $G -- "$@" 2>&1 | grep -E "SCRIPT ERROR" | sort | uniq -c | head -3; }
run menu --menu-shot=$O/menu.png
run pilot --offline --shot=$O/pilot --bots=3 --scenario=1
run gunner --offline --shot=$O/gunner --bots=3 --scenario=0 --seat=gun1
run walk --offline --shot=$O/walk --bots=3 --shot-inside
run dead --offline --shot=$O/dead --bots=3 --shot-dead --burst=4 --shot-gap=3.5
run pod --offline --shot=$O/pod --bots=3 --scenario=0 --shot-pod --burst=3 --shot-gap=1.5
run help --offline --shot=$O/help --bots=3 --help
run big --offline --shot=$O/big --bots=3 --scenario=2 --swap
run galaxy --offline --galaxy-shot=$O/galaxy
ls $O
