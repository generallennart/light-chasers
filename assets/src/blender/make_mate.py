"""The hired crewmate and the two drones that roll (specs/crewmate-look-plan.md).
mate.glb: a small person in a plain work suit: bare face, soft cap, no pack, no
lights. Same axes, part names and suffixes as make_crew.py, so every pose, prop
and load works on it; Godot reads the joints from the node positions. The hips
stay where a player's are, so it sits in the same chairs.
Run: python3 assets/src/blender/make_mate.py
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401  (must load before bmesh)
from lc_mesh import new_bm, box, cyl, sphere, torus, to_object, reset_scene, export_glb
from make_races import eul

CLOTH, SEAM, DARKS, BLACK = (0.40, 0.36, 0.30), (0.28, 0.25, 0.21), (0.16, 0.14, 0.12), (0.06, 0.055, 0.05)
SKIN, HAIR = (0.80, 0.53, 0.38), (0.14, 0.08, 0.05)
A = 0.235    # half the way between the arms
PIVOTS = {"torso": (0, 0, 0), "arm_l": (-A, 0.33, 0), "arm_r": (A, 0.33, 0), "fore_l": (-A, 0.08, 0), "fore_r": (A, 0.08, 0),
          "leg_l": (-0.085, -0.2, 0), "leg_r": (0.085, -0.2, 0), "shin_l": (-0.085, -0.55, 0), "shin_r": (0.085, -0.55, 0)}


def torso(s, p, g, v):
    sphere(s, 0.19, (0, 0.17, 0), 2, CLOTH, squash=(1.0, 1.15, 0.66))          # chest
    sphere(s, 0.165, (0, -0.1, 0), 2, CLOTH, squash=(1.0, 0.75, 0.8))          # hips
    cyl(s, 0.15, 0.15, 0.05, (0, -0.02, 0), "y", 14, DARKS)                    # belt
    for x in (-0.13, 0.13):
        box(s, (0.07, 0.1, 0.06), (x, -0.07, 0.07), DARKS, bevel=0.015)        # pouches
    for x in (-0.085, 0.085):                                                  # braces, over the shoulders
        box(p, (0.045, 0.3, 0.015), (x, 0.17, -0.128), 1.0, bevel=0.005)
        box(p, (0.045, 0.3, 0.015), (x, 0.17, 0.128), 1.0, bevel=0.005)
        box(p, (0.045, 0.02, 0.2), (x, 0.355, 0), 1.0, bevel=0.005)
    torus(s, 0.075, 0.03, (0, 0.375, 0), "y", 12, 4, SEAM)                     # collar
    cyl(s, 0.05, 0.05, 0.08, (0, 0.4, 0), "y", 10, SKIN)
    sphere(s, 0.122, (0, 0.515, 0), 2, SKIN, squash=(0.92, 1.05, 1.0))         # head
    sphere(s, 0.126, (0, 0.53, 0.022), 2, HAIR, squash=(0.95, 0.95, 0.95))     # hair, behind and at the sides
    sphere(s, 0.024, (0, 0.5, -0.122), 1, SKIN)                                # nose
    for x in (-0.042, 0.042):
        sphere(s, 0.014, (x, 0.53, -0.112), 1, BLACK)
        sphere(s, 0.026, (x * 2.8, 0.51, 0.0), 1, SKIN)                        # ears
    cyl(p, 0.14, 0.125, 0.075, (0, 0.6, 0.015), "y", 16, 1.0, cap_shade=1.0)   # a soft flat cap
    cyl(p, 0.1, 0.14, 0.02, (0, 0.645, 0.015), "y", 16, 1.0)
    box(s, (0.17, 0.018, 0.11), (0, 0.572, -0.15), DARKS, bevel=0.008)         # its peak


def arm(s, p, g, sx):
    sphere(s, 0.07, (0, -0.015, 0), 1, CLOTH)
    cyl(s, 0.052, 0.048, 0.23, (0, -0.13, 0), "y", 10, CLOTH)


def fore(s, p, g, sx):
    sphere(s, 0.05, (0, 0, 0), 1, SEAM)
    cyl(s, 0.05, 0.052, 0.07, (0, -0.03, 0), "y", 10, CLOTH)                   # sleeves rolled up
    cyl(s, 0.036, 0.04, 0.2, (0, -0.15, 0), "y", 10, SKIN)
    sphere(s, 0.052, (0, -0.29, -0.01), 1, DARKS, squash=(0.9, 1.1, 1.1))      # glove


def leg(s, p, g, sx):
    cyl(s, 0.075, 0.066, 0.36, (0, -0.16, 0), "y", 10, CLOTH)


def shin(s, p, g, sx):
    sphere(s, 0.066, (0, 0, 0), 1, SEAM)
    cyl(s, 0.066, 0.062, 0.24, (0, -0.12, 0), "y", 10, CLOTH)
    box(s, (0.12, 0.1, 0.22), (0, -0.3, -0.03), BLACK, bevel=0.035)            # low shoes


def write(name, parts, piv):
    reset_scene()
    obs = []
    for part, fn in parts.items():
        bms = [new_bm() for _ in range(4)]
        fn(*bms)
        x, y, z = piv.get(part, (0, 0, 0))
        for bm, suf in zip(bms, ("", "__p", "__g", "__v")):
            if len(bm.verts) == 0:
                bm.free()
                continue
            ob = to_object(bm, part + suf)
            ob.location = (x, -z, y)
            obs.append(ob)
    export_glb(os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/crew", name + ".glb")), obs)
    print(name, [o.name for o in obs])


def lamp(s, g, v, at, r):
    cyl(s, r * 1.3, r * 1.2, r * 0.8, (at[0], at[1], at[2] + r * 0.4), "-z", 14, W_DARK)
    cyl(g, r, r, 0.03, at, "z", 16, 1.0)


W_DARK, W_BLACK, W_SEAM = 0.3, 0.12, 0.6


def watch_body(s, p, g, v):
    """Round and low, one wheel all round under it, a barrel on top."""
    cyl(s, 0.36, 0.3, 0.12, (0, -0.8, 0), "y", 20, W_BLACK)                      # the skirt over its rollers
    cyl(s, 0.4, 0.4, 0.2, (0, -0.64, 0), "y", 20, W_DARK)
    cyl(p, 0.42, 0.42, 0.06, (0, -0.6, 0), "y", 20, 1.0)
    sphere(s, 0.38, (0, -0.54, 0), 3, 0.45, squash=(1, 0.62, 1), hemi=False)
    cyl(s, 0.15, 0.17, 0.12, (0, -0.28, 0.0), "y", 14, W_DARK)
    box(s, (0.2, 0.15, 0.34), (0, -0.17, 0.02), 0.62, bevel=0.03)
    box(p, (0.08, 0.03, 0.26), (0, -0.09, 0.03), 1.0, bevel=0.01)
    cyl(s, 0.05, 0.05, 0.36, (0, -0.17, -0.3), "z", 10, W_BLACK)
    lamp(s, g, v, (0, -0.45, -0.38), 0.09)


def mend_body(s, p, g, v):
    """A tool box on two belts, with a short mast that welds."""
    for x in (-0.3, 0.3):
        box(s, (0.14, 0.2, 0.74), (x, -0.79, 0), W_BLACK, bevel=0.07)
        for z in (-0.24, 0, 0.24):
            cyl(s, 0.065, 0.065, 0.15, (x, -0.79, z), "x", 10, W_SEAM)
    box(s, (0.48, 0.3, 0.62), (0, -0.6, 0.02), 0.7, bevel=0.04)
    box(p, (0.5, 0.05, 0.64), (0, -0.53, 0.02), 1.0, bevel=0.01)
    cyl(s, 0.085, 0.085, 0.4, (0, -0.38, 0.2), "x", 12, W_SEAM)                  # its tank
    cyl(s, 0.05, 0.05, 0.2, (0.12, -0.36, -0.12), "y", 10, W_DARK)              # mast and nozzle
    cyl(s, 0.04, 0.055, 0.26, (0.12, -0.27, -0.24), "z", 10, W_BLACK)
    lamp(s, g, v, (-0.1, -0.6, -0.32), 0.085)


if __name__ == "__main__":
    parts = {"torso": torso}
    for side, sx in (("l", -1), ("r", 1)):
        for n, fn in (("arm", arm), ("fore", fore), ("leg", leg), ("shin", shin)):
            parts["%s_%s" % (n, side)] = lambda s, p, g, v, f=fn, k=sx: f(s, p, g, k)
    write("mate", parts, PIVOTS)
    write("roll_watch", {"torso": watch_body}, {})
    write("roll_mend", {"torso": mend_body}, {})
