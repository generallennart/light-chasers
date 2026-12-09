"""Crew avatar: a stylised spacer in a work suit (1.8 m), low poly.

Writes assets/models/crew/crew.glb with meshes (metres, Godot axes, -Z = the
way the crew member faces; origin at the body centre, feet at y = -0.9):
  torso        team-painted plates (chest, shoulder pads, helmet stripe)
  torso_metal  suit, helmet shell, backpack, belt
  visor        glowing visor and chest lamp
  arm_l/arm_r  pivot at the shoulder, hang down
  leg_l/leg_r  pivot at the hip, hang down
Run: python assets/src/blender/make_crew.py   (bpy venv)
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401  (must load before bmesh)
from lc_mesh import new_bm, box, cyl, sphere, to_object, reset_scene, export_glb

SUIT = 0.85     # suit fabric (suit material, light grey)
DARKS = 0.42
PLATE = 1.0     # painted


def build():
    reset_scene()
    paint, suit, glow = new_bm(), new_bm(), new_bm()
    # torso + hips
    box(suit, (0.44, 0.52, 0.26), (0, 0.18, 0), SUIT, bevel=0.06)
    box(suit, (0.38, 0.18, 0.24), (0, -0.14, 0), DARKS, bevel=0.04)          # belt / hips
    box(paint, (0.36, 0.3, 0.06), (0, 0.24, -0.13), PLATE, bevel=0.025)       # chest plate
    for x in (-0.25, 0.25):
        box(paint, (0.16, 0.08, 0.24), (x, 0.43, 0), PLATE, bevel=0.03)       # shoulder pads
    box(suit, (0.32, 0.4, 0.16), (0, 0.2, 0.2), DARKS, bevel=0.04)            # backpack
    cyl(suit, 0.05, 0.05, 0.3, (0.11, 0.22, 0.29), "y", 6, SUIT)              # air tanks
    cyl(suit, 0.05, 0.05, 0.3, (-0.11, 0.22, 0.29), "y", 6, SUIT)
    # helmet
    sphere(suit, 0.17, (0, 0.62, 0), 2, SUIT, squash=(1.0, 1.08, 1.0))
    box(paint, (0.05, 0.05, 0.3), (0, 0.79, 0.0), PLATE, bevel=0.015)         # stripe
    sphere(glow, 0.13, (0, 0.63, -0.12), 1, 1.0, squash=(1.05, 0.6, 0.58))    # visor
    box(glow, (0.06, 0.04, 0.02), (0.1, 0.3, -0.17), 1.0)                     # chest lamp
    obs = [to_object(paint, "torso"), to_object(suit, "torso_metal"), to_object(glow, "visor")]
    for side, x in (("l", -0.28), ("r", 0.28)):
        a = new_bm()
        box(a, (0.12, 0.3, 0.12), (0, -0.15, 0), SUIT, bevel=0.03)
        box(a, (0.11, 0.28, 0.11), (0, -0.44, 0), SUIT, bevel=0.03)
        box(a, (0.12, 0.1, 0.13), (0, -0.62, -0.01), DARKS, bevel=0.03)       # glove
        ob = to_object(a, "arm_" + side)
        ob.location = (x, 0.0, 0.42)   # Blender axes: (x, -z, y) of Godot -> set below
        obs.append(ob)
        l = new_bm()
        box(l, (0.15, 0.36, 0.16), (0, -0.18, 0), SUIT, bevel=0.03)
        box(l, (0.14, 0.34, 0.15), (0, -0.5, 0), SUIT, bevel=0.03)
        box(l, (0.16, 0.1, 0.24), (0, -0.7, -0.04), DARKS, bevel=0.03)        # boot
        ob = to_object(l, "leg_" + side)
        obs.append(ob)
    # Pivots: Godot (x, y, z) -> Blender (x, -z, y).
    piv = {"arm_l": (-0.29, 0.42, 0), "arm_r": (0.29, 0.42, 0), "leg_l": (-0.1, -0.2, 0), "leg_r": (0.1, -0.2, 0)}
    for ob in obs:
        if ob.name in piv:
            x, y, z = piv[ob.name]
            ob.location = (x, -z, y)
    out = os.path.join(os.path.dirname(__file__), "../../models/crew/crew.glb")
    export_glb(os.path.abspath(out), obs)
    print("crew", [o.name for o in obs])


if __name__ == "__main__":
    build()
