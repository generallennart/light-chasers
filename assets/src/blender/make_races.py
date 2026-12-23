"""The other seven races (make_crew.py is the Human). One glb per race:
assets/models/crew/<race>.glb. Same axes, part names, suffixes and origin as
make_crew.py, so every pose, prop and load works on every race; only the
pivots differ, and Godot reads those from the node positions.

Rule (specs/races-look-plan.md): one mark above the shoulders, which a load on
the back never hides, and one in the body. Seen from behind and above, 120 px.

  arm_/fore_   the Mantis' arms are solved to the hands (CrewArt.solve_arms),
               so its pivots are the real joints and may sit anywhere
  leg_l/shin_l of the Slug are its one foot; it has no leg_r/shin_r
  tail         child of shin_l (Slug)
Run: python3 assets/src/blender/make_races.py [race ...]
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401  (must load before bmesh)
import bmesh
from mathutils import Euler, Matrix, Vector
from lc_mesh import new_bm, box, cyl, sphere, torus, paint, to_object, reset_scene, export_glb

SUIT, SEAM, DARKS, BLACK, PLATE = 0.86, 0.62, 0.34, 0.14, 1.0


def eul(x=0.0, y=0.0, z=0.0):
    """Turn in Godot axes: about z, then x, then y."""
    return (Matrix.Rotation(y, 3, "Y") @ Matrix.Rotation(x, 3, "X") @ Matrix.Rotation(z, 3, "Z"))


def limb(bm, a, b, ra, rb, shade=SUIT, segs=10, ends=True):
    a, b = Vector(a), Vector(b)
    cyl(bm, ra, rb, (b - a).length, (a + b) / 2, b - a, segs, shade)
    if ends:
        sphere(bm, ra * 0.98, a, 1, shade)
        sphere(bm, rb * 0.98, b, 1, shade)


def shard(bm, a, b, r, shade=PLATE, twist=0.0, flat=1.0, waist=0.22):
    """A four-sided crystal or blade from a (blunt) to b (point)."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    side = d.cross(Vector((0.3, 0.1, 1.0))).normalized()
    up = side.cross(d)
    ring = lambda at, k: [bm.verts.new(at + (side * math.cos(t) + up * math.sin(t) * flat) * r * k)
                          for t in (twist + i * math.pi / 2 for i in range(4))]
    lo, mid, tip = ring(a, 0.55), ring(a + (b - a) * waist, 1.0), bm.verts.new(b)
    fs = [bm.faces.new(lo)]
    for i in range(4):
        j = (i + 1) % 4
        fs += [bm.faces.new((lo[i], lo[j], mid[j], mid[i])), bm.faces.new((mid[i], mid[j], tip))]
    paint(bm, fs, shade)


def boulder(bm, size, center, shade, seed, bevel=0.05, rough=0.018, rot=None):
    """A hewn block: a bevelled box whose corners are not quite square."""
    rnd = random.Random(seed)
    before = set(bm.verts)
    box(bm, size, center, shade, bevel=bevel, seam=shade * 0.84, rot=rot)
    for v in set(bm.verts) - before:
        v.co += Vector([rnd.uniform(-rough, rough) for _ in range(3)])


def rock():
    """Wide, square, no neck: the head is a block sunk between the shoulders."""
    piv = {"torso": (0, 0, 0)}
    for s, sx in (("l", -1), ("r", 1)):
        piv.update({"arm_" + s: (0.37 * sx, 0.42, 0), "fore_" + s: (0.39 * sx, 0.11, 0),
                    "leg_" + s: (0.17 * sx, -0.2, 0), "shin_" + s: (0.17 * sx, -0.55, 0)})

    def torso(s, p, g, v):
        boulder(s, (0.66, 0.5, 0.42), (0, 0.23, 0.02), SUIT, 1, 0.07)
        boulder(s, (0.5, 0.24, 0.35), (0, -0.12, 0.01), DARKS, 2, 0.05)
        boulder(p, (0.42, 0.2, 0.06), (0, 0.24, -0.205), PLATE, 3, 0.02, 0.008)        # chest slab
        boulder(p, (0.24, 0.26, 0.07), (-0.135, 0.27, 0.25), PLATE, 4, 0.025, 0.01)    # two back slabs, not level
        boulder(p, (0.24, 0.22, 0.07), (0.135, 0.24, 0.25), PLATE, 5, 0.025, 0.01)
        box(g, (0.2, 0.025, 0.012), (0, 0.065, 0.232), 1.0)
        box(g, (0.07, 0.035, 0.02), (-0.12, 0.09, -0.2), 1.0)
        boulder(s, (0.3, 0.22, 0.3), (0, 0.54, -0.09), SUIT, 6, 0.05)                  # head, sunk and forward
        boulder(p, (0.2, 0.05, 0.2), (0, 0.655, -0.07), PLATE, 7, 0.02, 0.008)
        box(v, (0.23, 0.075, 0.05), (0, 0.555, -0.235), 1.0, bevel=0.015)
        box(g, (0.12, 0.012, 0.01), (0, 0.508, -0.246), 1.0)

    def arm(s, p, g, v, sx):
        boulder(p, (0.25, 0.2, 0.34), (0.0 * sx, 0.05, 0.01), PLATE, 11 + sx, 0.05, 0.012, eul(z=-0.12 * sx))
        boulder(s, (0.18, 0.26, 0.22), (0.02 * sx, -0.14, 0), SUIT, 14 + sx, 0.045)

    def fore(s, p, g, v, sx):
        boulder(s, (0.21, 0.24, 0.26), (0, -0.1, -0.01), SUIT, 17 + sx, 0.045)
        boulder(p, (0.05, 0.16, 0.2), (0.1 * sx, -0.1, -0.01), PLATE, 20 + sx, 0.015, 0.006)
        boulder(s, (0.2, 0.17, 0.23), (0, -0.29, -0.03), DARKS, 23 + sx, 0.05)         # fist
        boulder(s, (0.07, 0.08, 0.09), (-0.09 * sx, -0.27, -0.12), DARKS, 26 + sx, 0.025, 0.006)

    def leg(s, p, g, v, sx):
        boulder(s, (0.24, 0.36, 0.27), (0, -0.17, 0), SUIT, 29 + sx, 0.045)
        boulder(p, (0.17, 0.13, 0.05), (0, -0.28, -0.145), PLATE, 32 + sx, 0.018, 0.006)

    def shin(s, p, g, v, sx):
        boulder(s, (0.27, 0.3, 0.33), (0, -0.2, -0.02), DARKS, 35 + sx, 0.05)
        box(s, (0.28, 0.035, 0.34), (0, -0.333, -0.02), BLACK, bevel=0.01)
        boulder(p, (0.2, 0.05, 0.08), (0, -0.2, -0.18), PLATE, 38 + sx, 0.015, 0.005)

    return piv, {"torso": torso}, {"arm": arm, "fore": fore, "leg": leg, "shin": shin}


def mantis():
    """Bent forward, a wedge head with two big eyes, elbows high and wide."""
    piv = {"torso": (0, 0, 0)}
    for s, sx in (("l", -1), ("r", 1)):
        piv.update({"arm_" + s: (0.18 * sx, 0.41, -0.03), "fore_" + s: (0.18 * sx, 0.07, -0.03),
                    "leg_" + s: (0.1 * sx, -0.2, 0.02), "shin_" + s: (0.14 * sx, -0.5, -0.09)})

    def torso(s, p, g, v):
        sphere(s, 0.2, (0, 0.25, -0.02), 2, SUIT, squash=(0.88, 1.3, 0.76))
        torus(s, 0.105, 0.03, (0, 0.0, 0.03), "y", 12, 4, DARKS)
        sphere(s, 0.14, (0, -0.11, 0.04), 2, SEAM, squash=(1.0, 1.0, 0.95))
        box(p, (0.17, 0.22, 0.06), (0, 0.3, -0.155), PLATE, bevel=0.025, rot=eul(0.18))
        for i, w in enumerate((0.27, 0.23, 0.18)):                                     # back plates, overlapping
            box(p, (w, 0.115, 0.035), (0, 0.42 - 0.105 * i, 0.135 + 0.012 * i), PLATE - 0.07 * i, bevel=0.014, rot=eul(-0.32))
        for i, r in enumerate((0.118, 0.1, 0.078, 0.052)):                             # tail body in rings
            sphere(s, r, (0, 0.0 - 0.1 * i, 0.13 + 0.05 * i), 1, SUIT if i % 2 == 0 else SEAM, squash=(1, 0.85, 1))
        box(g, (0.02, 0.17, 0.012), (0, 0.305, 0.178), 1.0, rot=eul(-0.32))
        limb(s, (0, 0.46, -0.02), (0, 0.6, -0.09), 0.055, 0.05, DARKS, 8, False)       # neck
        # Head: a wedge, broad behind, narrow at the jaw; eyes at its corners.
        ring = lambda y, z, w, h: [Vector((x * w, y + yy * h, z)) for x, yy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        a = [s.verts.new(c) for c in ring(0.69, 0.02, 0.13, 0.06)]
        b = [s.verts.new(c) for c in ring(0.685, -0.16, 0.12, 0.075)]
        c = [s.verts.new(c) for c in ring(0.61, -0.30, 0.04, 0.035)]
        fs = [s.faces.new(a), s.faces.new(c)]
        for q, r in ((a, b), (b, c)):
            fs += [s.faces.new((q[i], q[(i + 1) % 4], r[(i + 1) % 4], r[i])) for i in range(4)]
        paint(s, fs, SUIT)
        box(p, (0.07, 0.03, 0.2), (0, 0.765, -0.07), PLATE, bevel=0.012)
        for sx in (-1, 1):
            sphere(v, 0.085, (0.14 * sx, 0.71, -0.14), 2, 1.0, squash=(0.85, 0.95, 1.15))
            limb(s, (0.06 * sx, 0.74, -0.02), (0.13 * sx, 0.87, 0.12), 0.018, 0.014, DARKS, 6, False)
            limb(s, (0.13 * sx, 0.87, 0.12), (0.2 * sx, 0.86, 0.30), 0.014, 0.007, DARKS, 6, False)
        box(g, (0.06, 0.014, 0.01), (0, 0.66, -0.262), 1.0)

    # Upper arm 0.34 m, forearm 0.60 m, both modelled hanging straight down.
    def arm(s, p, g, v, sx):
        sphere(s, 0.075, (0, 0, 0), 1, SEAM)
        limb(s, (0, 0, 0), (0, -0.34, 0), 0.055, 0.045, SUIT, 8, False)
        box(p, (0.05, 0.2, 0.1), (0, -0.17, 0.045), PLATE, bevel=0.02)

    def fore(s, p, g, v, sx):
        sphere(s, 0.068, (0, 0, 0), 1, DARKS)
        limb(s, (0, 0, 0), (0, -0.56, 0), 0.05, 0.036, SUIT, 8, False)
        shard(p, (0, 0.1, 0.05), (0, -0.46, 0.05), 0.075, PLATE, 0.0, 0.6, 0.3)       # long shin of the blade, over the elbow
        for i in range(3):
            shard(s, (0, -0.16 - 0.1 * i, -0.03), (0, -0.2 - 0.1 * i, -0.105), 0.026, DARKS)   # teeth
        cyl(s, 0.05, 0.05, 0.05, (0, -0.55, 0), "y", 8, DARKS)
        for z in (-0.045, 0.045):                                                      # two claws hold what a hand holds
            shard(s, (0, -0.56, z), (0, -0.72, z * 0.45), 0.034, DARKS)

    def leg(s, p, g, v, sx):
        sphere(s, 0.075, (0, 0, 0), 1, SEAM)
        limb(s, (0, 0, 0), (0.04 * sx, -0.3, -0.11), 0.066, 0.05, SUIT, 8, False)
        box(p, (0.09, 0.16, 0.05), (0.03 * sx, -0.17, -0.125), PLATE, bevel=0.02, rot=eul(0.35))

    def shin(s, p, g, v, sx):
        sphere(s, 0.058, (0, 0, 0), 1, DARKS)
        limb(s, (0, 0, 0), (-0.01 * sx, -0.3, 0.13), 0.05, 0.038, SUIT, 8, False)
        box(s, (0.11, 0.08, 0.16), (-0.01 * sx, -0.355, 0.07), DARKS, bevel=0.025)
        for x in (-0.035, 0.035):
            shard(s, (x, -0.37, 0.02), (x * 1.5, -0.39, -0.13), 0.035, DARKS)          # two toes
        box(s, (0.11, 0.02, 0.16), (-0.01 * sx, -0.39, 0.07), BLACK)

    return piv, {"torso": torso}, {"arm": arm, "fore": fore, "leg": leg, "shin": shin}


def slug():
    """No legs: one broad foot with a tail. Two eyes on stalks."""
    piv = {"torso": (0, 0, 0), "leg_l": (0, -0.2, 0), "shin_l": (0, -0.55, 0), "tail": (0, -0.78, 0.26)}
    for s, sx in (("l", -1), ("r", 1)):
        piv.update({"arm_" + s: (0.27 * sx, 0.4, 0), "fore_" + s: (0.28 * sx, 0.11, 0)})

    def torso(s, p, g, v):
        sphere(s, 0.25, (0, 0.22, 0), 2, SUIT, squash=(1.0, 1.1, 0.84))
        cyl(s, 0.215, 0.2, 0.24, (0, -0.1, 0), "y", 16, SUIT)
        torus(s, 0.205, 0.035, (0, -0.08, 0), "y", 16, 4, DARKS)
        torus(p, 0.222, 0.03, (0, -0.19, 0.0), "y", 16, 4, PLATE)
        box(p, (0.28, 0.14, 0.06), (0, 0.25, -0.185), PLATE, bevel=0.03)
        box(g, (0.07, 0.04, 0.02), (-0.07, 0.25, -0.22), 1.0)
        # A round pack like a small shell, its coil as a raised band.
        sphere(p, 0.17, (0, 0.24, 0.17), 2, PLATE, squash=(1.0, 1.0, 0.75))
        torus(s, 0.115, 0.02, (0, 0.24, 0.27), "z", 14, 4, DARKS)
        sphere(s, 0.045, (0, 0.24, 0.295), 1, DARKS)
        box(g, (0.14, 0.022, 0.012), (0, 0.055, 0.215), 1.0)
        # Head: low and round, the stalks carry the eyes.
        torus(s, 0.135, 0.035, (0, 0.44, -0.01), "y", 14, 4, DARKS)
        sphere(s, 0.19, (0, 0.55, -0.03), 2, SUIT, squash=(1.0, 0.78, 1.0))
        sphere(v, 0.15, (0, 0.55, -0.115), 2, 1.0, squash=(1.0, 0.62, 0.8))
        box(g, (0.1, 0.012, 0.01), (0, 0.475, -0.215), 1.0)
        for sx in (-1, 1):
            limb(s, (0.075 * sx, 0.64, -0.02), (0.165 * sx, 0.84, -0.03), 0.036, 0.028, SEAM, 8, False)
            sphere(p, 0.072, (0.168 * sx, 0.86, -0.03), 2, PLATE)
            sphere(v, 0.05, (0.168 * sx, 0.86, -0.072), 2, 1.0, squash=(1.0, 1.0, 0.8))

    def arm(s, p, g, v, sx):
        sphere(s, 0.082, (0, -0.02, 0), 1, SUIT)
        limb(s, (0, -0.02, 0), (0.01 * sx, -0.29, 0), 0.062, 0.055, SUIT, 10, False)
        torus(s, 0.058, 0.014, (0.005 * sx, -0.16, 0), "y", 10, 4, SEAM)

    def fore(s, p, g, v, sx):
        sphere(s, 0.06, (0, 0, 0), 1, SEAM)
        limb(s, (0, 0, 0), (0, -0.23, 0), 0.054, 0.062, SUIT, 10, False)
        torus(p, 0.066, 0.02, (0, -0.22, 0), "y", 10, 4, PLATE)
        sphere(s, 0.068, (0, -0.3, -0.01), 1, DARKS, squash=(0.95, 1.0, 1.1))
        sphere(s, 0.03, (-0.05 * sx, -0.28, -0.05), 1, DARKS)

    def leg(s, p, g, v):
        cyl(s, 0.25, 0.205, 0.37, (0, -0.17, 0), "y", 16, SUIT)
        torus(s, 0.224, 0.018, (0, -0.11, 0), "y", 16, 4, SEAM)
        torus(s, 0.24, 0.018, (0, -0.24, 0), "y", 16, 4, SEAM)

    def shin(s, p, g, v):
        cyl(s, 0.3, 0.25, 0.2, (0, -0.08, 0.02), "y", 16, SUIT)
        torus(p, 0.275, 0.022, (0, -0.1, 0.015), "y", 16, 4, PLATE)
        sphere(s, 0.34, (0, -0.255, 0.07), 3, DARKS, squash=(1.0, 0.3, 1.22))
        sphere(s, 0.35, (0, -0.325, 0.07), 3, BLACK, squash=(1.0, 0.07, 1.22))

    def tail(s, p, g, v):
        for i, r in enumerate((0.21, 0.165, 0.115, 0.065)):
            sphere(s, r, (0, -0.045 - 0.012 * i, 0.07 + 0.105 * i), 2, DARKS if i % 2 else SEAM, squash=(1.0, 0.45, 1.0))

    return piv, {"torso": torso, "leg_l": leg, "shin_l": shin, "tail": tail}, {"arm": arm, "fore": fore}


RACES = {"rock": rock, "mantis": mantis, "slug": slug}


def build(name):
    reset_scene()
    piv, single, paired = RACES[name]()
    jobs = dict(single)
    for part, fn in paired.items():
        for side, sx in (("l", -1), ("r", 1)):
            jobs[part + "_" + side] = lambda s, p, g, v, f=fn, x=sx: f(s, p, g, v, x)
    obs = []
    for part, fn in jobs.items():
        bms = [new_bm() for _ in range(4)]
        fn(*bms)
        x, y, z = piv[part]
        for bm, suffix in zip(bms, ("", "__p", "__g", "__v")):
            if len(bm.verts) == 0:
                bm.free()
                continue
            ob = to_object(bm, part + suffix)
            ob.location = (x, -z, y)
            obs.append(ob)
    out = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/crew/%s.glb" % name))
    export_glb(out, obs)
    print(name, len(obs), "objects", sum(len(o.data.polygons) for o in obs), "faces", os.path.getsize(out) // 1024, "KB")


if __name__ == "__main__":
    for n in sys.argv[1:] or RACES:
        build(n)
