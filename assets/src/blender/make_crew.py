"""Crew avatar v2: a stylised spacer in a work suit (1.8 m), built for a close
camera: elbows and knees, gloves, harness, wraparound visor, backpack.

Writes assets/models/crew/crew.glb. Godot axes, metres, -Z = the way the crew
member faces, origin at the body centre, feet at y = -0.9.

Each body part is up to three objects that share one pivot:
  NAME      suit fabric / dark gear (vertex colour = shade)
  NAME__p   team-painted plates
  NAME__g   glow (lamps, visor HUD line)
  NAME__v   visor glass
Parts and pivots (Godot, absolute):
  torso   (0, 0, 0)            chest, helmet, backpack (moves with "upper")
  arm_l/r (-+0.29, 0.42, 0)    upper arm + shoulder pad
  fore_l/r(-+0.29, 0.13, 0)    forearm + glove
  leg_l/r (-+0.1, -0.2, 0)     thigh + knee pad
  shin_l/r(-+0.1, -0.55, 0)    shin + boot
Art.avatar() rebuilds the hierarchy from these names.
Run: bvenv/bin/python assets/src/blender/make_crew.py
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401  (must load before bmesh)
from lc_mesh import new_bm, box, cyl, sphere, torus, to_object, reset_scene, export_glb

SUIT = 0.86     # suit fabric
SEAM = 0.62
DARKS = 0.34    # straps, gloves, boots
BLACK = 0.14
PLATE = 1.0

PIVOTS = {
    "torso": (0, 0, 0),
    "arm_l": (-0.29, 0.42, 0), "arm_r": (0.29, 0.42, 0),
    "fore_l": (-0.29, 0.13, 0), "fore_r": (0.29, 0.13, 0),
    "leg_l": (-0.1, -0.2, 0), "leg_r": (0.1, -0.2, 0),
    "shin_l": (-0.1, -0.55, 0), "shin_r": (0.1, -0.55, 0),
}


def torso(s, p, g, v):
    # body: chest tapering to the waist
    box(s, (0.46, 0.3, 0.27), (0, 0.28, 0), SUIT, bevel=0.07)
    box(s, (0.38, 0.22, 0.24), (0, 0.06, 0), SUIT, bevel=0.06)
    box(s, (0.4, 0.14, 0.26), (0, -0.1, 0), DARKS, bevel=0.04)               # belt
    box(s, (0.08, 0.06, 0.03), (0, -0.1, -0.13), 0.8, bevel=0.01)            # buckle
    for x in (-0.15, 0.15):
        box(s, (0.09, 0.1, 0.07), (x, -0.12, -0.12), DARKS * 1.2, bevel=0.015)  # pouches
    box(s, (0.38, 0.16, 0.25), (0, -0.2, 0), SEAM, bevel=0.05)               # hips
    # harness straps over the chest plate
    for x in (-0.12, 0.12):
        box(s, (0.05, 0.36, 0.02), (x, 0.24, -0.15), DARKS, bevel=0.008)
    # chest plate with a seam line and collar ring
    box(p, (0.34, 0.2, 0.06), (0, 0.32, -0.13), PLATE, bevel=0.025)
    box(p, (0.28, 0.08, 0.05), (0, 0.17, -0.12), PLATE * 0.9, bevel=0.02)
    torus(s, 0.12, 0.035, (0, 0.47, 0), "y", 12, 4, DARKS)                   # collar
    # backpack: frame, two tanks, a vent strip
    box(s, (0.34, 0.42, 0.14), (0, 0.22, 0.2), DARKS, bevel=0.04)
    box(p, (0.3, 0.12, 0.03), (0, 0.38, 0.28), PLATE, bevel=0.012)
    for x in (-0.1, 0.1):
        cyl(s, 0.055, 0.055, 0.34, (x, 0.2, 0.3), "y", 8, 0.78, cap_shade=SEAM)
    box(g, (0.18, 0.025, 0.01), (0, 0.05, 0.275), 1.0)                       # status strip
    # helmet: shell, team stripe, rim around a wraparound visor, side lamp
    sphere(s, 0.165, (0, 0.65, 0.01), 2, SUIT, squash=(1.0, 1.06, 1.05))
    box(p, (0.06, 0.05, 0.33), (0, 0.8, 0.02), PLATE, bevel=0.015)
    torus(s, 0.13, 0.025, (0, 0.635, -0.09), "z", 14, 4, DARKS)              # visor rim
    sphere(v, 0.125, (0, 0.635, -0.105), 2, 1.0, squash=(1.08, 0.62, 0.52))  # visor glass
    box(g, (0.12, 0.012, 0.01), (0, 0.585, -0.168), 1.0)                     # visor HUD line
    box(s, (0.04, 0.06, 0.08), (0.17, 0.66, -0.02), DARKS, bevel=0.01)       # lamp housing
    box(g, (0.02, 0.035, 0.02), (0.17, 0.66, -0.065), 1.0)
    cyl(s, 0.008, 0.008, 0.14, (-0.13, 0.82, 0.08), "y", 4, DARKS)           # antenna
    box(g, (0.05, 0.03, 0.015), (0.11, 0.34, -0.17), 1.0)                    # chest lamp


def arm(s, p, g, side):
    sx = -1 if side == "l" else 1
    box(s, (0.11, 0.3, 0.11), (0, -0.15, 0), SUIT, bevel=0.035)
    box(p, (0.17, 0.09, 0.2), (0.02 * sx, 0.0, 0), PLATE, bevel=0.035)       # shoulder pad
    box(s, (0.13, 0.04, 0.13), (0, -0.07, 0), DARKS, bevel=0.01)             # pad strap


def fore(s, p, g, side):
    sx = -1 if side == "l" else 1
    sphere(s, 0.06, (0, 0, 0), 1, SEAM)                                      # elbow
    box(s, (0.1, 0.24, 0.1), (0, -0.13, 0), SUIT, bevel=0.03)
    box(s, (0.125, 0.07, 0.125), (0, -0.24, 0), DARKS, bevel=0.02)           # cuff
    box(p, (0.03, 0.1, 0.07), (0.06 * sx, -0.14, -0.01), PLATE, bevel=0.01)  # wrist pad
    box(g, (0.012, 0.03, 0.03), (0.075 * sx, -0.14, -0.01), 1.0)             # wrist light
    box(s, (0.1, 0.09, 0.12), (0, -0.31, -0.01), DARKS, bevel=0.025)         # glove
    box(s, (0.09, 0.05, 0.05), (0, -0.37, -0.04), DARKS, bevel=0.015)        # fingers
    box(s, (0.03, 0.05, 0.04), (-0.05 * sx, -0.31, -0.06), DARKS, bevel=0.01)  # thumb


def leg(s, p, g, side):
    box(s, (0.14, 0.34, 0.15), (0, -0.17, 0), SUIT, bevel=0.04)
    box(s, (0.08, 0.1, 0.05), (0.06 if side == "r" else -0.06, -0.15, -0.06), DARKS, bevel=0.012)  # thigh pocket
    box(p, (0.12, 0.1, 0.05), (0, -0.33, -0.08), PLATE, bevel=0.02)          # knee pad


def shin(s, p, g, side):
    sphere(s, 0.07, (0, 0, 0), 1, SEAM)                                      # knee
    box(s, (0.12, 0.26, 0.13), (0, -0.14, 0), SUIT, bevel=0.035)
    box(s, (0.16, 0.12, 0.19), (0, -0.25, -0.01), DARKS, bevel=0.025)        # boot top
    box(s, (0.17, 0.08, 0.27), (0, -0.31, -0.04), DARKS, bevel=0.025)        # boot
    box(s, (0.18, 0.03, 0.28), (0, -0.345, -0.04), BLACK, bevel=0.01)        # sole
    box(p, (0.12, 0.03, 0.06), (0, -0.28, -0.15), PLATE, bevel=0.01)         # toe cap


def build():
    reset_scene()
    obs = []
    parts = [("torso", lambda s, p, g, v: torso(s, p, g, v))]
    for side in ("l", "r"):
        parts += [("arm_" + side, lambda s, p, g, v, sd=side: arm(s, p, g, sd)),
                  ("fore_" + side, lambda s, p, g, v, sd=side: fore(s, p, g, sd)),
                  ("leg_" + side, lambda s, p, g, v, sd=side: leg(s, p, g, sd)),
                  ("shin_" + side, lambda s, p, g, v, sd=side: shin(s, p, g, sd))]
    for name, fn in parts:
        s, p, g, v = new_bm(), new_bm(), new_bm(), new_bm()
        fn(s, p, g, v)
        x, y, z = PIVOTS[name]
        for bm, suffix in ((s, ""), (p, "__p"), (g, "__g"), (v, "__v")):
            if len(bm.verts) == 0:
                bm.free()
                continue
            ob = to_object(bm, name + suffix)
            ob.location = (x, -z, y)    # Godot (x, y, z) -> Blender (x, -z, y)
            obs.append(ob)
    out = os.path.join(os.path.dirname(__file__), "../../models/crew/crew.glb")
    export_glb(os.path.abspath(out), obs)
    print("crew", [o.name for o in obs])


if __name__ == "__main__":
    build()
