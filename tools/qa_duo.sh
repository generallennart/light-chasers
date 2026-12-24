#!/bin/bash
# inside unshare -rn: NAME SEED SHIP FOE
python3 -I -c "
import socket,fcntl,struct
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
fcntl.ioctl(s,0x8914,struct.pack('16sH14s',b'lo',0x1|0x40|0x8|0x2,b''))"
G=/home/claude/godot-dl/Godot_v4.7.1-stable_linux.x86_64; cd /home/claude/wt-r18
C="--quality=0 --qa-dark --playtest=qa --no-loading --qa-shot-every=999 --qa-secs=200"
Xvfb :$((100+$2)) -screen 0 1280x720x24 -nolisten tcp >/dev/null 2>&1 & X=$!
sleep 1; export DISPLAY=:$((100+$2))
XDG_DATA_HOME=/tmp/dh$2 timeout 500 $G --rendering-driver opengl3 --max-fps 30 --path . --resolution 1280x720 -- --host --name=Ann --scenario=1 --bots=2 --my-ship=$3 --enemy-ship=$4 --seed=$2 --qa-scene=alone --qa-way=duo $5 $C > /tmp/dk_$1.log 2>&1 & H=$!
sleep 14
XDG_DATA_HOME=/tmp/df$2 timeout 480 $G --rendering-driver opengl3 --max-fps 30 --path . --resolution 1280x720 -- --join=127.0.0.1 --name=Ben --qa-scene=mate $C > /tmp/dkm_$1.log 2>&1 & F=$!
wait $H; kill $F 2>/dev/null; kill $X
