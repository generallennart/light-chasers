"""Hand-held props and supply fixtures for the crew (metres, Godot axes).

Writes assets/models/props/<name>.glb. Objects per prop share its origin:
  <name>       metal / plastic (vertex colour = shade; Art.prop picks the tint)
  <name>__p    accent paint (Art.prop: per-prop accent colour or the tint)
  <name>__g    glow
  <name>__fill charge glow whose origin is at its bottom (scale.y = charge)
Origins: hand props at their grip; carried props at their centre;
rack/socket at the floor/wall contact point.
Run: bvenv/bin/python assets/src/blender/make_props.py
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401
from lc_mesh import new_bm, paint, box, cyl, sphere, torus, tube, to_object, reset_scene, export_glb

M = 0.8
SEAM = 0.55
DARK = 0.3
BLACK = 0.12
OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/props"))


def cell(b, p, g, f):
    # Energy cell: rounded body, end caps, a window showing the charge
    cyl(b, 0.075, 0.075, 0.26, (0, 0, 0), "y", 10, M, cap_shade=SEAM)
    cyl(b, 0.082, 0.082, 0.04, (0, 0.13, 0), "y", 10, DARK)
    cyl(b, 0.082, 0.082, 0.04, (0, -0.13, 0), "y", 10, DARK)
    cyl(b, 0.03, 0.03, 0.03, (0, 0.165, 0), "y", 8, 0.9)                    # terminal
    torus(b, 0.05, 0.012, (0, 0.2, 0), "z", 10, 4, DARK)                      # handle loop
    box(b, (0.05, 0.2, 0.02), (0, 0, -0.07), BLACK)                           # window
    box(p, (0.16, 0.025, 0.16), (0, 0.095, 0), 1.0)                           # accent band
    box(f, (0.04, 0.19, 0.015), (0, 0.095, -0.076), 1.0)                      # fill, origin bottom


def extinguisher(b, p, g, f):
    cyl(p, 0.075, 0.075, 0.34, (0, -0.12, 0), "y", 12, 1.0, cap_shade=0.8)    # red canister
    box(b, (0.16, 0.03, 0.16), (0, -0.04, 0), 0.95)                           # white band
    sphere(p, 0.075, (0, 0.05, 0), 1, 1.0, hemi=True)
    cyl(b, 0.025, 0.025, 0.06, (0, 0.11, 0), "y", 8, DARK)
    box(b, (0.03, 0.03, 0.14), (0, 0.14, -0.05), M, bevel=0.008)              # lever / grip
    cyl(b, 0.016, 0.022, 0.16, (0, 0.13, -0.16), "z", 8, DARK)                # nozzle
    box(g, (0.02, 0.02, 0.01), (0, 0.13, -0.245), 1.0)


def repair_tool(b, p, g, f):
    # welder-driver: grip at origin, barrel forward (-Z)
    box(b, (0.05, 0.12, 0.06), (0, -0.04, 0.01), DARK, bevel=0.012)           # grip
    box(p, (0.07, 0.08, 0.2), (0, 0.04, -0.06), 1.0, bevel=0.015)             # body
    box(b, (0.08, 0.03, 0.12), (0, 0.095, -0.05), M, bevel=0.01)              # top rail
    cyl(b, 0.02, 0.014, 0.1, (0, 0.04, -0.21), "z", 8, M)                     # barrel
    cyl(g, 0.011, 0.011, 0.02, (0, 0.04, -0.265), "z", 6, 1.0)                # hot tip
    box(g, (0.03, 0.012, 0.005), (0.036, 0.06, -0.06), 1.0)                   # status light


def ammo_shell(b, p, g, f):
    # carried upright: brass case + dark projectile
    cyl(p, 0.07, 0.07, 0.24, (0, -0.06, 0), "y", 12, 1.0, cap_shade=0.8)
    cyl(b, 0.075, 0.075, 0.03, (0, -0.185, 0), "y", 12, 0.75)                 # rim
    cyl(b, 0.065, 0.04, 0.12, (0, 0.12, 0), "y", 12, DARK)
    cyl(b, 0.04, 0.012, 0.06, (0, 0.21, 0), "y", 12, DARK)
    box(g, (0.03, 0.03, 0.005), (0, -0.02, -0.071), 1.0)                      # type mark


def ammo_rocket(b, p, g, f):
    cyl(b, 0.055, 0.055, 0.28, (0, -0.02, 0), "y", 10, M)
    cyl(p, 0.055, 0.015, 0.12, (0, 0.18, 0), "y", 10, 1.0)                    # warhead
    cyl(b, 0.04, 0.05, 0.04, (0, -0.18, 0), "y", 10, DARK)                    # nozzle
    for a in range(4):
        r = math.radians(45 + 90 * a)
        box(b, (0.012, 0.09, 0.07), (math.cos(r) * 0.07, -0.13, math.sin(r) * 0.07), DARK,
            rot=__import__("mathutils").Matrix.Rotation(-r, 3, "Y"))
    box(g, (0.05, 0.01, 0.005), (0, 0.05, -0.056), 1.0)


def core(b, p, g, f):
    # The match Core: a caged glowing crystal, two hands
    for y in (-0.17, 0.17):
        cyl(b, 0.16, 0.16, 0.04, (0, y, 0), "y", 8, DARK)
    for a in range(4):
        r = math.radians(45 + 90 * a)
        cyl(b, 0.018, 0.018, 0.34, (math.cos(r) * 0.14, 0, math.sin(r) * 0.14), "y", 6, M)
    sphere(g, 0.1, (0, 0, 0), 1, 1.0, squash=(0.8, 1.45, 0.8))
    torus(p, 0.15, 0.02, (0, 0, 0), "y", 16, 4, 1.0)


def core_pack(b, p, g, f):
    # The match Core on a carrier's back: a tall crystal in an open cage over a
    # sloping sign (Clarity's team letter, crew_props.gd core_pack). Nothing
    # lies over the crystal: the deck camera looks down on it. Origin = the
    # carry frame's shelf (Art socket "pile"), +z = away from the back.
    Rx = lambda a: __import__("mathutils").Matrix.Rotation(math.radians(a), 3, "X")
    z = 0.06
    cyl(b, 0.24, 0.2, 0.1, (0, 0.03, z), "y", 6, DARK, cap_shade=SEAM)         # foot
    # The crystal, facet by facet: shades differ, so its edges stay visible
    # however bright it glows (room lights blow one flat white out to a blob).
    rows = [(0.08, 0.05), (0.3, 0.2), (0.44, 0.2), (0.86, 0.0)]
    shade = [1.0, 0.62, 0.85, 0.5, 0.95, 0.7]
    pts = [[g.verts.new((math.cos(math.radians(60 * k + 30)) * r, y, z + math.sin(math.radians(60 * k + 30)) * r)) for k in range(6)]
           for y, r in rows[:3]]
    tip = g.verts.new((0, rows[3][0], z))
    for k in range(6):
        n = (k + 1) % 6
        for i in range(2):
            paint(g, [g.faces.new((pts[i][k], pts[i + 1][k], pts[i + 1][n], pts[i][n]))], shade[(k + 2 * i) % 6])
        paint(g, [g.faces.new((pts[2][k], tip, pts[2][n]))], shade[(k + 4) % 6])
    for a in range(4):                                                         # four claws, open at the top
        r = math.radians(45 + 90 * a)
        x, zz = math.cos(r), math.sin(r)
        cyl(b, 0.024, 0.024, 0.3, (x * 0.25, 0.2, z + zz * 0.25), "y", 6, DARK)
        box(p, (0.07, 0.12, 0.07), (x * 0.245, 0.38, z + zz * 0.245), 1.0, bevel=0.012)
    cyl(p, 0.215, 0.195, 0.04, (0, 0.06, z + 0.27), "z", 20, 1.0, rot=Rx(-45))        # the sign's round (square = a room's), its rim in the team's colour
    box(b, (0.1, 0.2, 0.06), (0, 0.3, z - 0.22), DARK, bevel=0.015)            # clamp to the back


# The match Core where it stands or drifts (vision, 30 Dec: one crystal everywhere,
# the carrier's). CoreArt puts stone and holder together.
STONE = ((0.0, 0.0), (0.42, 0.3), (0.62, 0.3), (1.24, 0.0))   # y, r: the pack's crystal one and a half times, its lower point free


def _stone(g, k=1.0, y0=0.0):
    shade = [1.0, 0.62, 0.85, 0.5, 0.95, 0.7]
    low = g.verts.new((0, y0 + STONE[0][0] * k, 0))
    tip = g.verts.new((0, y0 + STONE[3][0] * k, 0))
    pts = [[g.verts.new((math.cos(math.radians(60 * i + 30)) * r * k, y0 + y * k, math.sin(math.radians(60 * i + 30)) * r * k)) for i in range(6)]
           for y, r in STONE[1:3]]
    for i in range(6):
        n = (i + 1) % 6
        paint(g, [g.faces.new((low, pts[0][i], pts[0][n]))], shade[(i + 1) % 6])
        paint(g, [g.faces.new((pts[0][i], pts[1][i], pts[1][n], pts[0][n]))], shade[(i + 2) % 6])
        paint(g, [g.faces.new((pts[1][i], tip, pts[1][n]))], shade[(i + 4) % 6])


def core_stone(b, p, g, f):
    # Alone, its lower point at the origin; 1.24 m tall.
    _stone(g)


def _sign(b, p, y, z, r=0.215):
    # The sloping round CoreArt lays the team's sign on, as on the pack.
    from mathutils import Matrix
    t = Matrix.Rotation(math.radians(-45), 3, "X")
    cyl(p, r, r - 0.02, 0.04, (0, y, z), "z", 20, 1.0, rot=t)


def _cradle(b, p, full):
    # Its place in the vault: 0.66 m square, back to the wall (-z). A stepped foot
    # with a socket, four claws, and a back plate with the crystal's own outline
    # cut out black: empty, one sees what is missing.
    from mathutils import Matrix, Vector
    cyl(b, 0.33, 0.31, 0.1, (0, 0.05, 0), "y", 6, DARK, cap_shade=SEAM)
    cyl(b, 0.27, 0.23, 0.18, (0, 0.19, -0.02), "y", 6, M, cap_shade=SEAM)
    torus(p, 0.2, 0.025, (0, 0.285, -0.02), "y", 6, 4, 1.0)
    cyl(b, 0.17, 0.17, 0.01, (0, 0.286, -0.02), "y", 6, 0.03)                  # the socket
    box(b, (0.66, 1.5, 0.05), (0, 0.78, -0.31), BLACK, bevel=0.02)              # back plate, dark: the pale crystal stands out before it
    box(b, (0.86, 0.02, 0.86), (0, 0.01, 0), BLACK, bevel=0.008)                 # and on a dark floor
    for x in (-0.31, 0.31):
        box(b, (0.06, 1.56, 0.1), (x, 0.78, -0.28), DARK, bevel=0.015)
    box(b, (0.68, 0.08, 0.12), (0, 1.55, -0.28), DARK, bevel=0.02)
    for k, z, col in () if full else ((1.16, -0.281, 0.95),):               # pale rim; the black in it is CoreArt._hollow, which no lamp lightens
        half = [(0.62 * 0.0, 0.0), (0.3, 0.42), (0.3, 0.62), (0.0, 1.24)]
        mid = 0.62
        ring = [(x, y) for x, y in half] + [(-x, y) for x, y in reversed(half[1:3])]
        f = b.faces.new([b.verts.new((x * (k if k > 1 else 1.0), 0.24 + mid + (y - mid) * (1.0 + (k - 1.0) * 0.55), z)) for x, y in ring])
        paint(b, [f], col)
    for a in range(4):
        q = math.radians(45 + 90 * a)
        x, z = math.cos(q), math.sin(q)
        lean = 0.0 if full else 0.75
        foot = Vector((x * 0.24, 0.28, z * 0.24 - 0.02))
        tilt = Matrix.Rotation(lean, 3, Vector((z, 0, -x)))
        cyl(b, 0.022, 0.022, 0.4, tuple(foot + tilt @ Vector((x * 0.07, 0.2, z * 0.07))), "y", 6, DARK, rot=tilt)
        box(p, (0.07, 0.13, 0.07), tuple(foot + tilt @ Vector((x * 0.06, 0.43, z * 0.06))), 1.0, bevel=0.012, rot=tilt)
    _sign(b, p, 0.17, 0.29)


def core_cradle(b, p, g, f):
    _cradle(b, p, True)


def core_cradle_empty(b, p, g, f):
    _cradle(b, p, False)


def core_straps(b, p, g, f):
    # Aboard a ship, and for a stolen one: a cargo frame on a pallet, and four belts
    # from its top corners to a collar round the crystal. The view is from above, so
    # frame and belts lie up there; dark behind and below, the crystal is pale.
    from mathutils import Vector
    box(b, (0.86, 0.05, 0.8), (0, 0.025, 0), BLACK, bevel=0.012)
    for x in (-0.3, 0.3):
        box(b, (0.1, 0.03, 0.8), (x, 0.055, 0), SEAM, bevel=0.008)                 # runners
    cyl(b, 0.2, 0.17, 0.1, (0, 0.1, 0), "y", 6, DARK, cap_shade=BLACK)
    box(b, (0.72, 1.2, 0.04), (0, 0.62, -0.36), BLACK, bevel=0.015)               # the wall behind
    R, TOP = 0.37, 0.98
    for x in (-R, R):
        for z in (-0.34, 0.34):
            box(b, (0.055, TOP, 0.055), (x, TOP / 2, z), DARK, bevel=0.01)
        box(b, (0.055, 0.055, 0.68), (x, TOP, 0), DARK, bevel=0.01)
    box(b, (2 * R, 0.055, 0.055), (0, 0.5, 0.34), DARK, bevel=0.01)
    for y in (0.66, 0.78):
        torus(b, 0.33, 0.022, (0, y, 0), "y", 6, 4, BLACK)
    for x in (-1, 1):
        for z in (-1, 1):
            lo, hi = Vector((x * 0.21, 0.79, z * 0.24)), Vector((x * R, TOP + 0.03, z * 0.34))
            d = hi - lo
            rot = Vector((0, 1, 0)).rotation_difference(d).to_matrix()
            box(p, (0.085, d.length, 0.02), tuple((lo + hi) / 2), 1.0, rot=rot)
            box(b, (0.11, 0.06, 0.035), tuple(lo + d * 0.35), 0.9, bevel=0.008, rot=rot)      # buckle
            box(b, (0.1, 0.07, 0.1), (x * R, TOP, z * 0.34), SEAM, bevel=0.012)            # where it is hooked in
    _sign(b, p, 0.16, 0.4, 0.185)


def core_loose(b, p, g, f):
    # Adrift: the crystal 6 m tall about its middle, in a collar torn from its
    # cradle, with three plates for the sign (CoreArt), one always in sight.
    from mathutils import Matrix
    k = 6.0 / 1.24
    _stone(g, k, -3.0)
    y = 0.52 * k - 3.0
    torus(b, 1.56, 0.13, (0, y + 0.42, 0), "y", 6, 5, DARK)
    torus(b, 1.56, 0.13, (0, y - 0.42, 0), "y", 6, 5, DARK)
    for a in range(3):
        t = Matrix.Rotation(math.tau * a / 3, 3, "Y")
        c = t @ __import__("mathutils").Vector((0, y, 1.62))
        cyl(p, 0.86, 0.8, 0.12, tuple(c), "z", 24, 1.0, rot=t)
        for x in (-1, 1):
            q = t @ Matrix.Rotation(x * 0.62, 3, "Y")
            box(b, (0.16, 1.5 - 0.35 * (a == 1 and x == 1), 0.16), tuple(q @ __import__("mathutils").Vector((0, y, 1.55))), SEAM, bevel=0.03, rot=q)


def crate(b, p, g, f):
    box(p, (0.4, 0.32, 0.4), (0, 0, 0), 1.0, bevel=0.02, inset=0.03, inset_depth=0.015)
    for x in (-0.19, 0.19):
        for z in (-0.19, 0.19):
            box(b, (0.04, 0.34, 0.04), (x, 0, z), DARK, bevel=0.008)          # corner posts
    for y in (-0.15, 0.15):
        box(b, (0.42, 0.03, 0.42), (0, y, 0), M, bevel=0.008)                 # rims
    box(b, (0.14, 0.025, 0.03), (0, 0.07, -0.21), DARK)                       # handle slot


def cell_rack(b, p, g, f):
    # 4-slot charging rack, 0.9 x 0.4 m, 1.2 m tall, origin on the floor centre.
    box(b, (0.9, 0.08, 0.4), (0, 0.04, 0), DARK, bevel=0.015)                  # plinth
    box(b, (0.9, 1.12, 0.06), (0, 0.6, 0.17), M, bevel=0.02, inset=0.03)       # back plate
    for x in (-0.44, 0.44):
        box(b, (0.04, 1.2, 0.4), (x, 0.6, 0), M, bevel=0.012)                  # side walls
    box(p, (0.9, 0.06, 0.42), (0, 1.17, 0), 1.0, bevel=0.015)                  # top cap (team)
    box(b, (0.84, 0.03, 0.36), (0, 0.52, 0), M)                                # shelf
    for i in range(4):
        x = -0.3 + 0.2 * i
        tube(b, 0.09, 0.08, 0.06, (x, 0.12, -0.01), "y", 10, SEAM)             # cradle collar
        box(b, (0.06, 0.3, 0.02), (x, 0.82, 0.135), BLACK)                     # cable channel
        box(b, (0.14, 0.04, 0.04), (x, 0.42, -0.18), DARK)                     # label bar


def cell_socket(b, p, g, f):
    # Wall/console socket 0.35 m wide, origin on the mounting face, faces -Z.
    box(b, (0.35, 0.42, 0.06), (0, 0, -0.03), DARK, bevel=0.015)
    box(p, (0.35, 0.04, 0.065), (0, 0.19, -0.03), 1.0)                         # team strip
    tube(b, 0.1, 0.085, 0.07, (0, -0.04, -0.06), "z", 12, M)                   # receptacle
    cyl(b, 0.085, 0.085, 0.01, (0, -0.04, -0.03), "z", 12, BLACK)


PROPS = {"cell": cell, "extinguisher": extinguisher, "repair_tool": repair_tool,
         "ammo_shell": ammo_shell, "ammo_rocket": ammo_rocket, "core": core, "core_pack": core_pack, "core_stone": core_stone, "core_cradle": core_cradle, "core_cradle_empty": core_cradle_empty,
         "core_straps": core_straps, "core_loose": core_loose, "crate": crate,
         "cell_rack": cell_rack, "cell_socket": cell_socket}


def build(names):
    os.makedirs(OUT, exist_ok=True)
    for name in names:
        reset_scene()
        bms = [new_bm() for _ in range(4)]
        PROPS[name](*bms)
        obs = []
        for bm, suf in zip(bms, ("", "__p", "__g", "__fill")):
            if len(bm.verts) == 0:
                bm.free()
                continue
            obs.append(to_object(bm, name + suf))
        export_glb(os.path.join(OUT, name + ".glb"), obs)
        print("prop", name, [o.name for o in obs])


if __name__ == "__main__":
    build(sys.argv[1:] or list(PROPS))
