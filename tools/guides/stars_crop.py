"""Cuts the pictures of the SLEEPING STARS sheet out of the bench's stills:
xvfb, --fixed-fps 20, --wake-guard --wake-look=DIR with SPOTS=steps, SPOTS=map and SPOTS=leave
(scripts/dev/wake_guard.gd names the rest). Usage: stars_crop.py STEPS_DIR MAP_DIR LEAVE_DIR OUT"""
import sys
from PIL import Image

steps, chart, leave, out = sys.argv[1:]
for name, src, box in [
        ("wake", f"{steps}/step_000.0.png", (360, 98, 920, 530)),
        ("off", f"{leave}/leave_700_50.png", (400, 98, 1020, 530)),
        ("light", f"{steps}/step_024.5.png", (400, 98, 960, 530)),
        ("sleep", f"{chart}/map.png", (370, 262, 810, 442))]:
    Image.open(src).convert("RGB").crop(box).save(f"{out}/{name}.png")
