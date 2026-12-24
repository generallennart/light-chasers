#!/bin/sh
# Scripted input playtest (needs a display: uses xvfb-run when there is none).
# tools/playtest.sh GODOT SCENARIO [BOTS] [SHOT_PREFIX]
# FPS=30 gives every frame 1/30 s of game time: use it for anything measured in seconds.
RES=${RES:-1600x900}
G=${1:-godot}; SC=${2:-pilot}; BOTS=${3:-3}; SHOTS=${4:-}
ARGS="--offline --bots=$BOTS --playtest=$SC $EXTRA"
[ -n "$SHOTS" ] && ARGS="$ARGS --shots=$SHOTS"
if [ -z "$DISPLAY" ]; then RUN="xvfb-run -a -s \"-screen 0 ${RES}x24\""; else RUN=""; fi
eval timeout ${LIMIT:-240} $RUN "$G" ${FPS:+--fixed-fps $FPS} --rendering-driver opengl3 --path . --resolution $RES -- $ARGS 2>&1 | grep --line-buffered -E "playtest|PLAYTEST|LOCK CAM|KILL CAM|SCRIPT ERROR|at: |rock_impact"
