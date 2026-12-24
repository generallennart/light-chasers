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
    "frame": (0, 0, 0),
    "arm_l": (-0.29, 0.42, 0), "arm_r": (0.29, 0.42, 0),
    "fore_l": (-0.29, 0.13, 0), "fore_r": (0.29, 0.13, 0),
    "leg_l": (-0.1, -0.2, 0), "leg_r": (0.1, -0.2, 0),
    "shin_l": (-0.1, -0.55, 0), "shin_r": (0.1, -0.55, 0),
}


def torso(s, p, g, v):
    # Astroneer-like spaceman (G 2026-12-09): round, chunky, friendly. A big
    # round helmet with one wide dark visor, a soft barrel torso, a boxy pack.
    sphere(s, 0.24, (0, 0.2, 0), 2, SUIT, squash=(1.0, 1.05, 0.82))          # torso
    sphere(s, 0.2, (0, -0.1, 0), 2, SEAM, squash=(1.0, 0.6, 0.85))           # hips
    torus(s, 0.19, 0.035, (0, -0.04, 0), "y", 16, 4, DARKS)                   # belt
    box(p, (0.3, 0.16, 0.06), (0, 0.24, -0.18), PLATE, bevel=0.03)            # chest plate
    box(g, (0.07, 0.04, 0.02), (-0.08, 0.24, -0.215), 1.0)                    # chest lights
    box(g, (0.04, 0.04, 0.02), (0.05, 0.24, -0.215), 1.0)
    # backpack: rounded box with two side tanks and a status strip
    box(s, (0.38, 0.42, 0.2), (0, 0.2, 0.23), SUIT, bevel=0.08)
    box(p, (0.3, 0.1, 0.03), (0, 0.36, 0.34), PLATE, bevel=0.012)
    for x in (-0.22, 0.22):
        cyl(s, 0.06, 0.06, 0.3, (x, 0.16, 0.24), "y", 10, DARKS, cap_shade=SEAM)
    box(g, (0.16, 0.025, 0.01), (0, 0.1, 0.335), 1.0)
    # helmet: big round dome, wide visor, small lamp, neck ring
    torus(s, 0.13, 0.04, (0, 0.44, 0), "y", 14, 4, DARKS)                     # neck ring
    sphere(s, 0.23, (0, 0.66, 0.01), 3, SUIT)
    sphere(v, 0.2, (0, 0.655, -0.08), 3, 1.0, squash=(1.0, 0.8, 0.85))       # visor glass
    torus(s, 0.175, 0.024, (0, 0.655, -0.16), "z", 20, 4, DARKS)              # visor rim
    torus(p, 0.222, 0.03, (0, 0.7, 0.03), (0, 0.45, 1), 22, 4, PLATE)          # helmet band, ear to ear (lengthwise = Zoltan)
    box(s, (0.05, 0.07, 0.08), (0.22, 0.7, -0.03), DARKS, bevel=0.015)        # lamp housing
    box(g, (0.025, 0.04, 0.02), (0.225, 0.7, -0.075), 1.0)
    box(g, (0.14, 0.012, 0.01), (0, 0.555, -0.245), 1.0)                      # visor HUD line


def arm(s, p, g, side):
    sx = -1 if side == "l" else 1
    sphere(s, 0.09, (0, -0.02, 0), 1, SUIT)                                   # shoulder ball
    cyl(s, 0.065, 0.06, 0.26, (0, -0.15, 0), "y", 10, SUIT)
    box(p, (0.14, 0.07, 0.16), (0.02 * sx, 0.04, 0), PLATE, bevel=0.035)     # shoulder pad


def fore(s, p, g, side):
    sx = -1 if side == "l" else 1
    sphere(s, 0.065, (0, 0, 0), 1, SEAM)                                      # elbow
    cyl(s, 0.06, 0.065, 0.22, (0, -0.12, 0), "y", 10, SUIT)
    cyl(s, 0.075, 0.075, 0.06, (0, -0.24, 0), "y", 10, DARKS)                 # cuff
    box(g, (0.012, 0.03, 0.03), (0.07 * sx, -0.14, -0.01), 1.0)               # wrist light
    sphere(s, 0.065, (0, -0.31, -0.01), 1, DARKS, squash=(0.9, 1.0, 1.1))     # glove (mitt)
    sphere(s, 0.03, (-0.05 * sx, -0.29, -0.05), 1, DARKS)                     # thumb


def leg(s, p, g, side):
    sphere(s, 0.085, (0, -0.02, 0), 1, SEAM)                                  # hip ball
    cyl(s, 0.08, 0.075, 0.32, (0, -0.17, 0), "y", 10, SUIT)
    box(p, (0.12, 0.1, 0.05), (0, -0.33, -0.07), PLATE, bevel=0.025)          # knee pad


def shin(s, p, g, side):
    sphere(s, 0.075, (0, 0, 0), 1, SEAM)                                      # knee
    cyl(s, 0.07, 0.08, 0.22, (0, -0.12, 0), "y", 10, SUIT)
    box(s, (0.17, 0.12, 0.26), (0, -0.29, -0.04), DARKS, bevel=0.05)          # chunky boot
    box(s, (0.18, 0.03, 0.27), (0, -0.345, -0.04), BLACK, bevel=0.01)         # sole
    box(p, (0.12, 0.04, 0.06), (0, -0.25, -0.16), PLATE, bevel=0.015)         # toe cap


def frame(s, p, g, v):
    # carry frame behind the pack (G: crew carry up to 4 loads): a shelf and
    # two rails; Art "pile" socket sits on the shelf. Separate object: shown
    # only while a load is carried (vision 12-18: the frame IS the carry cue).
    box(s, (0.42, 0.035, 0.26), (0, -0.12, 0.47), DARKS, bevel=0.01)
    for x in (-0.2, 0.2):
        box(s, (0.035, 0.62, 0.035), (x, 0.18, 0.59), DARKS)
        box(s, (0.035, 0.035, 0.26), (x, -0.12, 0.47), DARKS)
        box(s, (0.035, 0.035, 0.26), (x, 0.47, 0.47), DARKS)


def build():
    reset_scene()
    obs = []
    parts = [("torso", lambda s, p, g, v: torso(s, p, g, v)), ("frame", frame)]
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
