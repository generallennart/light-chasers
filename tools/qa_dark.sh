#!/bin/bash
# dk.sh NAME args...  dark run: real window, nothing drawn, faster than real time
N=$1; shift; cd ${WT:-/home/claude/wt-r18}
exec timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" /home/claude/godot-dl/Godot_v4.7.1-stable_linux.x86_64 --rendering-driver opengl3 --fixed-fps 30 --path . --resolution 1280x720 -- --offline --quality=0 --qa-dark "$@" > /tmp/dk_$N.log 2>&1
