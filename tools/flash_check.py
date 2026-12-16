#!/usr/bin/env python3
"""Flash guard for review clips (vision, v0.15: no full-screen flashes, G's
motion sickness). Fails when, between two frames, more than LIMIT of the
screen jumps in brightness by more than STEP levels: a sheet or streak
smearing over the view, a strobe, a popping effect. Brightness is compared
per block (the frame averaged down to 64x36), so a camera panning over
fine texture (star granulation, rock fields) is not a flash.

    python3 tools/flash_check.py clip.mp4 [--limit=0.03] [--step=40]
Exit 1 and the bad timestamps on failure."""
import subprocess, sys

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opt = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    limit = float(opt.get("limit", 0.03))
    step = int(opt.get("step", 40))
    w, h = 64, 36
    bad = []
    for path in args:
        fps = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=r_frame_rate", "-of", "csv=p=0", path], capture_output=True, text=True).stdout.strip() or "30/1"
        n, d = fps.split("/")
        rate = float(n) / float(d)
        p = subprocess.Popen(["ffmpeg", "-loglevel", "error", "-i", path, "-vf", f"scale={w}:{h}:flags=area", "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE)
        prev = None
        i = 0
        worst = 0.0
        while True:
            buf = p.stdout.read(w * h)
            if len(buf) < w * h:
                break
            if prev is not None:
                jump = sum(1 for a, b in zip(buf, prev) if abs(a - b) > step) / (w * h)
                worst = max(worst, jump)
                if jump > limit:
                    bad.append((path, i / rate, jump))
            prev = buf
            i += 1
        print(f"{path}: {i} frames, worst jump {worst * 100:.2f} % of the screen (limit {limit * 100:.1f} %)")
    for path, t, j in bad:
        print(f"FLASH {path} at {t:.2f} s: {j * 100:.1f} % of the screen jumped")
    sys.exit(1 if bad else 0)

main()
