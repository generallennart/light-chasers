#!/bin/sh
# Records the lock camera and fails when more than 3 % of the screen jumps in
# one frame. Two cases:
#   lock  locks on to a target 50 deg off in a dense belt. Guards
#         PlayerController.FADE_ANGLE (30: 0 frames over; 75: 5.6 %).
#   side  a kill, the way back, a new lock and a volley seen from the side among
#         rocks: volley, HUD and belt together, the clip with the least room.
# tools/lock_flash.sh GODOT [lock|side|both] [extra args, e.g. --no-fade to see it fail]
G=${1:-godot}; [ $# -gt 0 ] && shift
CASE=both
case "$1" in lock|side|both) CASE=$1; shift ;; esac
H=$(cd "$(dirname "$0")" && pwd)

# record DIR FRAMES ARGS...
record() {
	d=$1; q=$2; shift 2
	timeout 1500 xvfb-run -a -s "-screen 0 1280x720x24" "$G" --rendering-driver opengl3 --write-movie "$d/a.avi" --fixed-fps 30 --quit-after "$q" --path "$H/.." --resolution 1280x720 -- \
		--offline --test-mode --bots=3 "$@" > "$d/log" 2>&1
}

# check NAME DIR FIRST_FRAME MIN_FRAMES
check() {
	ffmpeg -loglevel error -y -i "$2/a.avi" -an -vf "select='gte(n,$3)',setpts=N/30/TB" -c:v libx264 -crf 18 -pix_fmt yuv420p "$2/b.mp4"
	n=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of csv=p=0 "$2/b.mp4")
	if [ "${n:-0}" -lt "$4" ]; then echo "LOCK FLASH FAIL ($1): only ${n:-0} frames"; return 1; fi
	if python3 "$H/flash_check.py" "$2/b.mp4"; then echo "LOCK FLASH PASS ($1)"; else echo "LOCK FLASH FAIL ($1)"; return 1; fi
}

lock() {
	D=$(mktemp -d)
	record "$D" 400 --lab-enemy-count=1 --playtest=lock_around --lock-one --my-ship=Vanguard "$@"
	# The clip from the click on (movie frames start with the engine's).
	F=$(sed -n 's/^\[playtest\] lock .*, frame \([0-9]*\)$/\1/p' "$D/log" | head -1)
	if [ -z "$F" ]; then echo "LOCK FLASH FAIL (lock): no lock"; tail -5 "$D/log"; R=1
	else check lock "$D" $((F - 3)) 90; R=$?; fi
	rm -rf "$D"; return $R
}

side() {
	D=$(mktemp -d)
	record "$D" 900 --lab-enemy-count=5 --playtest=kill_cam --kill-case=rest --kill-rocks --kill-side --my-ship=Mosquito "$@"
	# The volley must be in it, or the clip shows nothing. The first 4.7 s are the
	# test placing its ships.
	if ! grep -q '^\[playtest\] rest: .*"volley":"[0-9]*/[1-9]' "$D/log"; then echo "LOCK FLASH FAIL (side): no volley"; tail -5 "$D/log"; R=1
	else
		# Counted from the loading cover's end: how many frames it stands depends on the machine.
		F=$(sed -n 's/^\[playtest\] loading cover off, frame \([0-9]*\)$/\1/p' "$D/log" | head -1)
		check side "$D" $((${F:-41} + 100)) 400; R=$?
	fi
	rm -rf "$D"; return $R
}

OUT=0
if [ $CASE != side ]; then lock "$@" || OUT=1; fi
if [ $CASE != lock ]; then side "$@" || OUT=1; fi
exit $OUT
