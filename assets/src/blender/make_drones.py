"""The drones that come out of a bay (specs/drones-look-plan.md): an eye with a
job. One glb per kind, assets/models/crew/drone_<kind>.glb. Axes as in
make_crew.py (Godot: -Z forward, metres), but every part sits at its own
joint and WalkerArt puts it in place; limbs hang down (-Y) from their joint and
their lengths stand in WalkerArt.LIMBS.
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
    def body(s, p, g, v):
        sphere(s, 0.34, (0, 0.05, 0.03), 2, SUIT, (0.98, 0.52, 1.12))
        box(s, (0.6, 0.09, 0.6), (0, 0.0, 0.03), DARKS, 0.035)
        box(p, (0.17, 0.04, 0.5), (0, 0.222, -0.02), PLATE, 0.012)              # a stripe along the back
        cyl(s, 0.09, 0.09, 0.44, (0, 0.21, 0.27), "x", 12, SEAM)                # its tank, across
        for sx in (-1, 1):
            cyl(s, 0.1, 0.1, 0.05, (0.13 * sx, 0.21, 0.27), "x", 12, DARKS)
            sphere(s, 0.088, (0.22 * sx, 0.21, 0.27), 1, SEAM, (0.6, 1, 1))
        box(g, (0.1, 0.02, 0.03), (0, 0.302, 0.27), 1.0)

    def thigh(s, p, g, v):
        limb(s, (0, 0, 0), (0, -0.34, 0), 0.05, 0.042, DARKS)
        sphere(p, 0.06, (0, -0.34, 0), 1, PLATE)

    def shin(s, p, g, v):
        limb(s, (0, -0.03, 0), (0, -0.52, 0), 0.05, 0.022, SUIT)
        sphere(s, 0.036, (0, -0.52, 0), 1, BLACK)

    def upper(s, p, g, v):
        limb(s, (0, 0, 0), (0, -0.3, 0), 0.045, 0.038, SUIT)
        sphere(s, 0.052, (0, -0.3, 0), 1, DARKS)

    def fore(s, p, g, v):          # the hand that holds: a two-finger clamp
        limb(s, (0, 0, 0), (0, -0.24, 0), 0.036, 0.028, SEAM)
        for sx in (-1, 1):
            box(s, (0.022, 0.12, 0.04), (0.032 * sx, -0.31, 0), BLACK, rot=eul(0, 0, 0.22 * sx))

    def tool(s, p, g, v):          # the hand that works: a nozzle with a lit tip
        limb(s, (0, 0, 0), (0, -0.22, 0), 0.036, 0.04, SEAM)
        cyl(s, 0.03, 0.055, 0.12, (0, -0.28, 0), "-y", 10, BLACK)

    def tip(s, p, g, v):
        sphere(g, 0.045, (0, 0, 0), 1, 1.0)

    return {"body": body, "eye": lambda *b: eye(*b, 0.115), "thigh": thigh, "shin": shin, "upper": upper, "fore": fore, "tool": tool, "tip": tip}


def watch():
    def body(s, p, g, v):
        box(s, (0.34, 0.32, 0.56), (0, 0, 0.06), DARKS, 0.06)
        box(s, (0.24, 0.2, 0.12), (0, 0.0, 0.36), BLACK, 0.03)
        box(g, (0.24, 0.07, 0.03), (0, 0.05, 0.43), 1.0)                       # a light behind: its eye faces away from you
        for sx in (-1, 1):                                                      # two shoulder shields, tilted so that they show from above and behind
            box(p, (0.17, 0.05, 0.58), (0.255 * sx, 0.165, 0.08), PLATE, 0.018, rot=eul(0.0, 0, -0.62 * sx))
            box(g, (0.032, 0.02, 0.5), (0.185 * sx, 0.232, 0.08), 1.0)          # a lit line on each: found at once in a dark room, also in grey
            box(p, (0.05, 0.22, 0.46), (0.315 * sx, 0.0, 0.08), PLATE, 0.018)
            box(p, (0.15, 0.13, 0.05), (0.2 * sx, 0.07, 0.38), PLATE, 0.015, rot=eul(-0.45, 0, 0))
        cyl(s, 0.11, 0.11, 0.1, (0, 0.18, 0.02), "y", 12, SEAM)

    def gun(s, p, g, v):
        box(s, (0.16, 0.14, 0.34), (0, 0, 0.04), SEAM, 0.03)
        box(p, (0.07, 0.03, 0.26), (0, 0.075, 0.05), PLATE, 0.01)
        cyl(s, 0.045, 0.045, 0.3, (0, 0, -0.24), "z", 10, BLACK)

    def barrel(s, p, g, v):
        cyl(s, 0.06, 0.06, 0.34, (0, 0, -0.17), "z", 10, SEAM)
        cyl(s, 0.075, 0.075, 0.08, (0, 0, -0.33), "z", 10, BLACK)

    def tip(s, p, g, v):
        cyl(g, 0.05, 0.05, 0.03, (0, 0, 0), "z", 10, 1.0)

    def thigh(s, p, g, v):
        limb(s, (0, 0, 0), (0, -0.46, 0), 0.075, 0.055, DARKS)
        sphere(p, 0.078, (0, -0.46, 0), 1, PLATE)

    def shin(s, p, g, v):
        limb(s, (0, -0.03, 0), (0, -0.6, 0), 0.055, 0.036, SEAM)

    def foot(s, p, g, v):
        box(s, (0.15, 0.07, 0.32), (0, 0.0, -0.05), BLACK, 0.02)
        box(p, (0.1, 0.03, 0.12), (0, 0.04, -0.13), PLATE, 0.01)

    return {"body": body, "eye": lambda *b: eye(*b, 0.115), "gun": gun, "barrel": barrel, "tip": tip, "thigh": thigh, "shin": shin, "foot": foot}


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
