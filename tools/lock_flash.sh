#!/bin/sh
# Lock camera among close rocks: locks on to a target 50 deg off in a dense belt,
# records it and fails when more than 3 % of the screen jumps in one frame.
# Guards PlayerController.FADE_ANGLE (30: 0 frames over; 75: 5.6 %).
# tools/lock_flash.sh GODOT [extra args, e.g. --no-fade to see it fail]
G=${1:-godot}; [ $# -gt 0 ] && shift
D=$(mktemp -d); H=$(cd "$(dirname "$0")" && pwd)
timeout 600 xvfb-run -a -s "-screen 0 1280x720x24" "$G" --rendering-driver opengl3 --write-movie "$D/a.avi" --fixed-fps 30 --quit-after 400 --path "$H/.." --resolution 1280x720 -- \
	--offline --test-mode --bots=3 --lab-enemy-count=1 --playtest=lock_around --lock-one --my-ship=Vanguard "$@" > "$D/log" 2>&1
# The clip from the click on (movie frames start with the engine's).
F=$(sed -n 's/^\[playtest\] lock .*, frame \([0-9]*\)$/\1/p' "$D/log" | head -1)
if [ -z "$F" ]; then echo "LOCK FLASH FAIL: no lock"; tail -5 "$D/log"; exit 1; fi
ffmpeg -loglevel error -y -i "$D/a.avi" -an -vf "select='gte(n,$F-3)',setpts=N/30/TB" -c:v libx264 -crf 18 -pix_fmt yuv420p "$D/b.mp4"
N=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$D/b.mp4")
if [ "${N:-0}" -lt 90 ]; then echo "LOCK FLASH FAIL: only ${N:-0} frames after the lock"; exit 1; fi
if python3 "$H/flash_check.py" "$D/b.mp4"; then echo "LOCK FLASH PASS"; R=0; else echo "LOCK FLASH FAIL"; R=1; fi
rm -rf "$D"; exit $R
