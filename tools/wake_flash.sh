#!/bin/bash
# A sleeping star's flare must not flash (vision: at most 3 % of the screen jumps in
# one frame, the ruler of tools/flash_check.py). Films its waking and its falling
# asleep, with the names in space, without the line of news and hints
# (PLATES=1: with it), from near it and from inside its light.
# tools/wake_flash.sh GODOT [near|in|rim|gate|cloud ...]   (cloud: no star, a flight out of the nebula and back in)
#   (about 2 min a place, two at a time)
G=${1:-godot}; shift
H=$(cd "$(dirname "$0")/.." && pwd); D=$(mktemp -d); export H G D
[ $# -gt 0 ] || set -- near in
one() {
	mkdir -p "$D/$1"
	FLASH=$1 SPOTS=$1 timeout 560 xvfb-run -a -s "-screen 0 1280x720x24" "$G" --path "$H" --rendering-driver opengl3 --resolution 1280x720 --fixed-fps 30 -- \
		--offline --galaxy --quality="${QUALITY:-0}" --pirates=0 --no-bot-teams --no-loading --systems=3 --seed=1 --system-types=common,nebula,common --wake-guard --wake-look="$D/$1" > "$D/$1.log" 2>&1
	bad=0
	for part in wake:200 sleep:120; do
		c="$D/$1_${part%:*}.mp4"; n=$(ls "$D/$1" | grep -c "^${part%:*}_")
		if [ "$n" -lt "${part#*:}" ]; then echo "WAKE FLASH FAIL ($1): only $n frames of ${part%:*}"; tail -3 "$D/$1.log"; return 1; fi
		ffmpeg -loglevel error -y -framerate 30 -i "$D/$1/${part%:*}_%04d.jpg" -c:v libx264 -crf 12 -pix_fmt yuv420p "$c"
		# A film of nothing jumps nowhere: it must show something (it was black once).
		lum=$(ffmpeg -loglevel error -i "$c" -vf "select=eq(n\,10),scale=1:1:flags=area" -frames:v 1 -f rawvideo -pix_fmt gray - | od -An -tu1 | tr -d ' ')
		if [ "${lum:-0}" -lt 30 ]; then echo "WAKE FLASH FAIL ($1): the film of ${part%:*} is dark (${lum:-0} of 255)"; return 1; fi
		python3 "$H/tools/flash_check.py" "$c" || bad=1
	done
	[ $bad = 0 ] && echo "WAKE FLASH PASS ($1)" || echo "WAKE FLASH FAIL ($1)"
	return $bad
}
export -f one
printf '%s\n' "$@" | LP_NUM_THREADS=2 xargs -P 2 -I{} bash -c 'one {}'; R=$?
[ -n "$KEEP" ] && echo "$D" || rm -rf "$D"
exit $R
