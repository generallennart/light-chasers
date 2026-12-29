"""The drones that come out of a bay (specs/drones-look-plan.md): an eye with a
job. One glb per kind, assets/models/crew/drone_<kind>.glb. Axes as in
make_crew.py (Godot: -Z forward, metres), but every part sits at its own
joint and WalkerArt puts it in place; limbs hang down (-Y) from their joint and
their lengths stand in WalkerArt.LIMBS.
mend and watch roll since 29 Dec: no head, arm or leg (specs/crewmate-look-plan.md).
Suffixes: "" metal, __p team plate, __g light, __v dark glass.
Run: python3 assets/src/blender/make_drones.py [mend watch guard fight]
guard and fight fly outside; FlyerArt puts them together
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401  (must load before bmesh)
from lc_mesh import new_bm, box, cyl, sphere, torus, to_object, reset_scene, export_glb
from make_races import eul, limb, SUIT, SEAM, DARKS, BLACK, PLATE


def eye(s, p, g, v, r):
    """The one thing all drones share: a big round eye in a ring of light."""
    cyl(s, r * 1.28, r * 1.18, r * 0.9, (0, 0, r * 0.35), "-z", 14, DARKS)
    torus(g, r * 1.02, r * 0.17, (0, 0, -r * 0.12), "z", 18, 5, 1.0)
    sphere(v, r * 0.92, (0, 0, 0.0), 2, BLACK, (1, 1, 0.75))
    cyl(g, r * 0.3, r * 0.3, 0.02, (0, 0, -r * 0.72), "z", 10, 1.0)


def mend():
    """A tool box on two belts, a tank behind, a short nozzle in front."""
    def body(s, p, g, v):
        box(s, (0.46, 0.3, 0.64), (0, 0, 0), SUIT, 0.03)
        box(p, (0.48, 0.05, 0.66), (0, 0.07, 0), PLATE, 0.01)
        box(s, (0.36, 0.03, 0.3), (0, 0.16, -0.12), DARKS, 0.008)                 # its lid
        cyl(s, 0.09, 0.09, 0.42, (0, 0.23, 0.2), "x", 12, SEAM)                   # its tank, across
        for sx in (-1, 1):
            cyl(s, 0.1, 0.1, 0.05, (0.13 * sx, 0.23, 0.2), "x", 12, DARKS)
        box(g, (0.1, 0.02, 0.03), (0, 0.325, 0.2), 1.0)

    def belt(s, p, g, v):
        box(s, (0.15, 0.2, 0.76), (0, 0, 0), BLACK, 0.08)
        box(p, (0.16, 0.05, 0.44), (0, 0.02, 0), PLATE, 0.01)
        for z in (-0.28, 0.28):
            cyl(s, 0.055, 0.055, 0.165, (0, 0, z), "x", 8, SEAM)

    def tool(s, p, g, v):          # hangs on its joint, points ahead (-Z)
        sphere(s, 0.065, (0, 0, 0), 1, DARKS)
        cyl(s, 0.036, 0.036, 0.3, (0, 0, -0.16), "z", 10, SEAM)
        cyl(s, 0.034, 0.06, 0.13, (0, 0, -0.35), "-z", 10, BLACK)

    def tip(s, p, g, v):
        sphere(g, 0.045, (0, 0, 0), 1, 1.0)

    return {"body": body, "eye": lambda *b: eye(*b, 0.095), "belt": belt, "tool": tool, "tip": tip}


def watch():
    """A black wedge with corners on four rollers, a barrel on top. Nothing round
    and pale: that is a player's helmet, seen from above. Its mark from every
    side: four horns at its corners, each with a lit tip (vision, 29 Dec)."""
    def body(s, p, g, v):
        dark = 0.2
        box(s, (0.6, 0.2, 0.82), (0, -0.08, 0), dark, 0.02, seam=dark)
        box(s, (0.5, 0.2, 0.5), (0, 0.08, 0.14), dark, 0.02, seam=dark)
        box(s, (0.5, 0.05, 0.36), (0, 0.075, -0.24), DARKS, 0.01, rot=eul(-0.52, 0, 0), seam=DARKS)   # the sloped front
        for sx in (-1, 1):
            box(s, (0.07, 0.18, 0.84), (0.32 * sx, -0.05, 0.0), dark, 0.012, seam=dark)
            box(p, (0.02, 0.06, 0.6), (0.36 * sx, -0.04, 0.0), PLATE, 0.004)
            for z in (-0.38, 0.38):
                box(s, (0.075, 0.56, 0.075), (0.33 * sx, 0.24, z), dark, 0.012, seam=dark)
                box(g, (0.085, 0.1, 0.085), (0.33 * sx, 0.55, z), 1.0, 0.012, seam=1.0)
        box(g, (0.24, 0.06, 0.03), (0, 0.06, 0.395), 1.0)                                   # a light behind: its eye faces away from you
        box(s, (0.2, 0.22, 0.2), (0, 0.26, 0.08), DARKS, 0.015, seam=DARKS)                 # the post of its gun

    def gun(s, p, g, v):
        box(s, (0.24, 0.16, 0.36), (0, 0, 0.04), DARKS, 0.015, seam=DARKS)
        box(p, (0.1, 0.03, 0.28), (0, 0.085, 0.05), PLATE, 0.008)
        cyl(s, 0.045, 0.045, 0.3, (0, 0, -0.24), "z", 10, BLACK)

    def barrel(s, p, g, v):
        cyl(s, 0.06, 0.06, 0.34, (0, 0, -0.17), "z", 10, SEAM)
        box(s, (0.15, 0.13, 0.09), (0, 0, -0.33), BLACK, 0.01)

    def tip(s, p, g, v):
        cyl(g, 0.05, 0.05, 0.03, (0, 0, 0), "z", 10, 1.0)

    def wheel(s, p, g, v):
        cyl(s, 0.11, 0.11, 0.13, (0, 0, 0), "x", 10, BLACK)
        box(s, (0.14, 0.05, 0.14), (0, 0, 0), SEAM, 0.01)                                   # a bar across: one sees it turn

    return {"body": body, "eye": lambda *b: eye(*b, 0.115), "gun": gun, "barrel": barrel, "tip": tip, "wheel": wheel}


# ---------------------------------------------------------------- outside
# Real metres, about four times a missile: they are seen from 60 m and more.

def guard():
    """A ball with four plates spread like an open hand, two short barrels."""
    def body(s, p, g, v):
        sphere(s, 0.95, (0, 0, 0.1), 3, SUIT)
        cyl(s, 0.97, 0.97, 0.16, (0, 0, 0.1), "z", 20, DARKS)
        box(p, (0.5, 0.12, 0.9), (0, 0.9, 0.15), PLATE, 0.03)
        cyl(s, 0.5, 0.36, 0.5, (0, 0, 1.05), "z", 14, DARKS)

    def light(s, p, g, v):
        cyl(g, 0.34, 0.34, 0.06, (0, 0, 0), "z", 14, 1.0)

    def plate(s, p, g, v):         # out along +X from the ball's middle
        cyl(s, 0.13, 0.1, 1.0, (1.2, 0, 0), "x", 8, SEAM)
        box(p, (1.5, 1.5, 0.14), (2.25, 0, -0.1), PLATE, 0.05)
        box(s, (0.8, 0.8, 0.12), (2.25, 0, 0.02), DARKS, 0.03)

    def barrel(s, p, g, v):
        cyl(s, 0.13, 0.13, 1.3, (0, 0, -0.65), "z", 10, SEAM)
        cyl(s, 0.18, 0.18, 0.25, (0, 0, -1.25), "z", 10, BLACK)

    return {"body": body, "eye": lambda *b: eye(*b, 0.52), "light": light, "plate": plate, "barrel": barrel}


def fight():
    """An arrow: a long body, broad swept wings, two long barrels."""
    def body(s, p, g, v):
        cyl(s, 0.62, 0.42, 3.4, (0, 0, 0.1), "-z", 12, DARKS)
        box(s, (0.7, 0.5, 1.8), (0, 0.12, 0.7), SUIT, 0.1)
        box(p, (0.3, 0.14, 2.2), (0, 0.5, 0.35), PLATE, 0.03)
        for sx in (-1, 1):
            cyl(s, 0.3, 0.36, 0.7, (0.55 * sx, 0, 1.75), "z", 12, SEAM)
            box(p, (0.1, 0.85, 0.9), (0.55 * sx, 0.55, 1.5), PLATE, 0.03, rot=eul(-0.45, 0, -0.35 * sx))

    def light(s, p, g, v):
        for sx in (-1, 1):
            cyl(g, 0.27, 0.27, 0.05, (0.55 * sx, 0, 0), "z", 12, 1.0)

    def wing(sx):                  # out to its side, swept back
        def build_one(s, p, g, v):
            for shade, bm, y, k in ((PLATE, p, 0.0, 1.0), (DARKS, s, -0.09, 0.92)):
                pts = [(0.3, -0.75), (3.1, 1.15), (3.1, 1.75), (0.3, 1.35)]
                pts = [(sx * (1.6 + (x - 1.6) * k), 0.8 + (z - 0.8) * k) for x, z in pts]
                slab(bm, pts if sx > 0 else [pts[1], pts[0], pts[3], pts[2]], y, 0.12, shade)
        return build_one

    def barrel(s, p, g, v):
        cyl(s, 0.11, 0.11, 2.4, (0, 0, -1.2), "z", 10, SEAM)
        cyl(s, 0.16, 0.16, 0.35, (0, 0, -2.3), "z", 10, BLACK)

    return {"body": body, "eye": lambda *b: eye(*b, 0.42), "light": light, "wing_r": wing(1), "wing_l": wing(-1), "barrel": barrel}


def slab(bm, pts, y, thick, shade):
    """A flat plate at height y with corners pts [(x, z)]: front left, front right, back right, back left."""
    for vert in box(bm, (1, thick, 1), (0, y, 0), shade):
        x, h, z = vert.co
        cx, cz = pts[(0 if x < 0 else 1) if z < 0 else (3 if x < 0 else 2)]
        vert.co = (cx, h, cz)


KINDS = {"mend": mend, "watch": watch, "guard": guard, "fight": fight}


def build(kind):
    reset_scene()
    obs = []
    for part, fn in KINDS[kind]().items():
        bms = [new_bm() for _ in range(4)]
        fn(*bms)
        for bm, suffix in zip(bms, ("", "__p", "__g", "__v")):
            if len(bm.verts) == 0:
                bm.free()
                continue
            obs.append(to_object(bm, part + suffix))
    out = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/crew/drone_%s.glb" % kind))
    export_glb(out, obs)
    print(kind, len(obs), "objects", sum(len(o.data.polygons) for o in obs), "faces")


if __name__ == "__main__":
    for k in sys.argv[1:] or KINDS:
        build(k)
