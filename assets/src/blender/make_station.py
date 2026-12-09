"""NPC merchant station ("Exchange"), ~76 m across, metres, Godot axes.

Neutral by design (G: no team colour, never reads as ally or enemy):
weathered off-white metal, dark machinery, black/white hazard bands, warm
white lights. Writes assets/models/stations/exchange.glb with objects:
  hub        core tower, docking arms, cradles, masts (shade in vertex colour)
  hub__p     off-white hull plates (accent material)
  hub__g     lights: dock guide lights, sign boards, windows
  ring       habitat ring + spokes (spins slowly around Y)
  ring__g    ring windows
Run: bvenv/bin/python assets/src/blender/make_station.py
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401
from mathutils import Matrix
from lc_mesh import new_bm, box, cyl, torus, tube, sphere, to_object, reset_scene, export_glb

M, SEAM, DARK, BLACK = 0.75, 0.55, 0.3, 0.12


def build():
    reset_scene()
    h, p, g = new_bm(), new_bm(), new_bm()
    # core tower: stacked drums
    cyl(p, 11, 11, 16, (0, 0, 0), "y", 16, 1.0, cap_shade=0.85)
    cyl(h, 12, 12, 2.0, (0, 8.5, 0), "y", 16, DARK)
    cyl(h, 12, 12, 2.0, (0, -8.5, 0), "y", 16, DARK)
    cyl(p, 8, 10, 8, (0, 13.5, 0), "y", 16, 0.95, cap_shade=0.8)
    cyl(p, 10, 7, 8, (0, -13.5, 0), "y", 16, 0.9, cap_shade=0.7)
    cyl(h, 2.5, 1.5, 6, (0, -20, 0), "y", 10, DARK)               # bottom thruster stub
    sphere(h, 5, (0, 18, 0), 1, M, hemi=True)                     # top dome
    # window bands on the core
    for y in (-3.5, 3.5):
        for k in range(16):
            a = 2 * math.pi * (k + 0.5) / 16
            box(g, (2.2, 1.0, 0.2), (math.cos(a) * 11.05, y, math.sin(a) * 11.05), 1.0,
                rot=Matrix.Rotation(-a + math.pi / 2, 3, "Y"))
    # hazard bands (black/white segments) on the middle drums
    for k in range(24):
        a = 2 * math.pi * k / 24
        sh = 0.95 if k % 2 else BLACK
        box(h, (3.0, 1.2, 0.4), (math.cos(a) * 12.15, 8.5, math.sin(a) * 12.15), sh,
            rot=Matrix.Rotation(-a + math.pi / 2, 3, "Y"))
    # docking arms along +-X with open cradles and guide lights
    for sx in (-1, 1):
        box(h, (20, 3, 4), (sx * 20, 0, 0), M, bevel=0.4, inset=0.3)
        box(p, (20, 0.6, 4.4), (sx * 20, 1.8, 0), 1.0)
        # cradle: U-frame at the arm end, opening outward
        x0 = sx * 32
        box(h, (2, 10, 14), (x0, 0, 0), DARK, bevel=0.3)
        for z in (-7, 7):
            box(h, (12, 2, 2), (x0 + sx * 6, 4, z), M, bevel=0.3)
            box(h, (12, 2, 2), (x0 + sx * 6, -4, z), M, bevel=0.3)
            for k in range(5):
                box(g, (0.8, 0.8, 0.8), (x0 + sx * (2 + 2.5 * k), 5.3, z), 1.0)
                box(g, (0.8, 0.8, 0.8), (x0 + sx * (2 + 2.5 * k), -5.3, z), 1.0)
        # sign board on top of each arm, glowing face both sides
        box(h, (10, 4, 0.6), (sx * 18, 5.5, 0), DARK)
        box(g, (9, 3, 0.7), (sx * 18, 5.5, 0), 1.0)
        box(h, (0.6, 3, 0.6), (sx * 18, 2.5, 0), DARK)
    # cargo containers stacked on the lower drum (neutral greys, varied)
    for k in range(8):
        a = 2 * math.pi * (k + 0.25) / 8
        for j in range(2):
            sh = (0.55, 0.7, 0.45, 0.8)[(k + j) % 4]
            box(h, (6, 2.4, 2.4), (math.cos(a) * 9.5, -11 - j * 2.6, math.sin(a) * 9.5), sh, bevel=0.15, inset=0.2,
                rot=Matrix.Rotation(-a + math.pi / 2, 3, "Y"))
    # masts and dishes
    cyl(h, 0.5, 0.3, 16, (0, 26, 0), "y", 6, M)
    box(g, (0.8, 0.8, 0.8), (0, 34, 0), 1.0)
    for sx in (-1, 1):
        cyl(h, 0.4, 0.4, 8, (sx * 5, 21, 3), "y", 6, M)
        cyl(h, 3, 0.5, 1.2, (sx * 5, 25, 3), "y", 12, 0.85)
    obs = [to_object(h, "hub"), to_object(p, "hub__p"), to_object(g, "hub__g")]
    # habitat ring with four spokes
    r, rg = new_bm(), new_bm()
    torus(r, 30, 3.2, (0, -6, 0), "y", 48, 8, 1.0)
    for k in range(4):
        a = 2 * math.pi * (k + 0.5) / 4
        box(r, (17, 1.6, 1.6), (math.cos(a) * 19.5, -6, math.sin(a) * 19.5), M,
            rot=Matrix.Rotation(-a, 3, "Y"))
    for k in range(48):
        a = 2 * math.pi * (k + 0.5) / 48
        box(rg, (1.6, 0.9, 0.2), (math.cos(a) * 33.25, -6, math.sin(a) * 33.25), 1.0,
            rot=Matrix.Rotation(-a + math.pi / 2, 3, "Y"))
    obs += [to_object(r, "ring"), to_object(rg, "ring__g")]
    out = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/stations/exchange.glb"))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    export_glb(out, obs)
    print("station", [o.name for o in obs])


if __name__ == "__main__":
    build()
