"""Builds every ship part as a low-poly glb: assets/models/parts/<type>.glb.

Run headless:  python assets/src/blender/make_parts.py   (needs `pip install bpy`)

Each glb holds up to five meshes, all in a 1x1x1 cell centred on the origin,
Godot axes (+Y up, -Z forward):
  body         grey-scale shading mask (game multiplies it with team colour)
  glow         emissive accents (game colours them, team tinted)
  barrel       turret part that aims (pivot = origin of the glb)
  barrel_glow  emissive bits on the barrel
  wreck        what is left when the part is destroyed (charred stub)
Size rule (ship-grid spec): parts fit their cell; only barrels and thruster
bells may stick out, at most a quarter cell (|z| <= 0.75 from the pivot).
Silhouette rule: every type must be recognisable by SHAPE alone, in any team
colour and in grey, at 200 m. Facing parts point -Z (shields, guns) or +Z
(thruster nozzle); the game turns them.
"""
import math
import os
import random
import sys

import bpy  # noqa: F401  (must come before bmesh)
import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lc_mesh import (BLACK, DARK, METAL, PANEL, SEAM, box, cyl, export_glb, new_bm, paint,  # noqa: E402
                     reset_scene, ring, sphere, to_object, torus, tube)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models", "parts")
H = 0.47  # half cell


def base(bm, top=0.0, shade=PANEL):
    """Lower deck block every system sits on (keeps the hull surface continuous)."""
    h = top + H
    box(bm, (0.94, h, 0.94), (0, -H + h / 2, 0), shade, bevel=0.035, inset=0.06)


def turret_ring(bm, y=0.0, r=0.3):
    cyl(bm, r, r * 0.92, 0.08, (0, y + 0.04, 0), "y", 12, METAL)
    cyl(bm, r * 0.7, r * 0.7, 0.03, (0, y + 0.095, 0), "y", 12, DARK)


# --- parts -----------------------------------------------------------------------

def p_hull(b):
    box(b["body"], (0.94, 0.94, 0.94), shade=PANEL, bevel=0.04, inset=0.07)


def p_armor(b):
    # Eight thick plates with deep seams: reads as "plated" even far away.
    q = 0.235
    for x in (-q, q):
        for y in (-q, q):
            for z in (-q, q):
                box(b["body"], (0.46, 0.46, 0.46), (x, y, z), shade=0.8, bevel=0.06, seam=0.4)


def p_helm(b):
    base(b["body"], -0.12)
    # Wedge cockpit: dark frame + glowing canopy.
    sphere(b["body"], 0.36, (0, -0.12, 0.02), 2, DARK, squash=(1.0, 0.75, 1.25), hemi=True)
    sphere(b["glow"], 0.33, (0, -0.10, -0.02), 2, 1.0, squash=(0.9, 0.7, 1.15), hemi=True)
    box(b["body"], (0.06, 0.32, 0.06), (0.25, 0.1, 0.3), METAL)  # antenna


def p_bridge(b):
    base(b["body"], -0.15)
    box(b["body"], (0.84, 0.28, 0.8), (0, 0.0, 0.03), DARK, bevel=0.05)
    box(b["glow"], (0.86, 0.08, 0.6), (0, 0.02, 0.0), 1.0)  # window band
    box(b["body"], (0.6, 0.12, 0.6), (0, 0.2, 0.05), PANEL, bevel=0.03)
    box(b["body"], (0.05, 0.22, 0.05), (-0.2, 0.37, 0.2), METAL)


def p_command(b):
    base(b["body"], -0.2)
    box(b["body"], (0.88, 0.22, 0.86), (0, -0.09, 0), DARK, bevel=0.04)
    box(b["glow"], (0.9, 0.07, 0.7), (0, -0.08, 0), 1.0)
    box(b["body"], (0.62, 0.2, 0.62), (0, 0.12, 0.04), PANEL, bevel=0.04)
    box(b["glow"], (0.64, 0.06, 0.46), (0, 0.13, 0.04), 1.0)
    box(b["body"], (0.34, 0.12, 0.34), (0, 0.28, 0.08), DARK, bevel=0.03)
    cyl(b["body"], 0.02, 0.02, 0.2, (0.12, 0.32, 0.16), "y", 6, METAL)
    sphere(b["glow"], 0.035, (0.12, 0.43, 0.16), 1, 1.0)


def p_reactor(b):
    bm = b["body"]
    # Cage: top and bottom plates and four corner posts, glowing core inside.
    box(bm, (0.94, 0.14, 0.94), (0, -0.4, 0), PANEL, bevel=0.03, inset=0.05)
    box(bm, (0.94, 0.14, 0.94), (0, 0.4, 0), PANEL, bevel=0.03, inset=0.05)
    for x in (-0.38, 0.38):
        for z in (-0.38, 0.38):
            box(bm, (0.16, 0.7, 0.16), (x, 0, z), SEAM, bevel=0.02)
    cyl(b["glow"], 0.22, 0.22, 0.66, (0, 0, 0), "y", 10, 1.0)
    for y in (-0.18, 0.0, 0.18):
        torus(bm, 0.25, 0.04, (0, y, 0), "y", 12, 4, METAL)
    cyl(bm, 0.12, 0.12, 0.04, (0, 0.47, 0), "y", 8, DARK)


def p_thruster(b):
    bm = b["body"]
    box(bm, (0.94, 0.94, 0.5), (0, 0, -0.22), PANEL, bevel=0.04, inset=0.06)
    # Bell nozzle pointing +Z (backwards), dark bore, glowing throat.
    cyl(bm, 0.24, 0.42, 0.45, (0, 0, 0.245), "z", 12, METAL, cap1=False, cap2=False)
    v = cyl(bm, 0.2, 0.37, 0.44, (0, 0, 0.25), "z", 12, BLACK, cap1=False, cap2=False)
    bmesh.ops.reverse_faces(bm, faces=list({f for x in v for f in x.link_faces}))
    ring(bm, 0.42, 0.37, (0, 0, 0.47), (0, 0, 1), 12, SEAM)
    cyl(b["glow"], 0.2, 0.2, 0.02, (0, 0, 0.04), "z", 12, 1.0)
    for x in (-0.3, 0.3):
        box(bm, (0.08, 0.6, 0.12), (x, 0, 0.08), SEAM)


def p_shield(b):
    bm = b["body"]
    # Dome generator (reads as "shield" from any side) with a projector lip
    # and glowing chevron on the side it covers (-Z, turned by its facing).
    base(bm, -0.1)
    sphere(bm, 0.36, (0, -0.1, 0.03), 2, DARK, squash=(1, 0.9, 1), hemi=True)
    torus(b["glow"], 0.37, 0.03, (0, -0.07, 0.03), "y", 16, 4, 1.0)
    torus(b["glow"], 0.24, 0.022, (0, 0.13, 0.03), "y", 14, 4, 1.0)
    sphere(b["glow"], 0.07, (0, 0.27, 0.03), 1, 1.0)
    # forward lip: a dish rim on the covered side
    cyl(bm, 0.25, 0.2, 0.12, (0, -0.2, -0.41), "z", 12, METAL, cap1=False)
    for x in (-0.14, 0.14):
        box(b["glow"], (0.2, 0.05, 0.05), (x * 0.9, -0.2, -0.475), 1.0,
            rot=__import__("mathutils").Matrix.Rotation(0.6 if x < 0 else -0.6, 3, "Z"))


def gun_base(b, r=0.3):
    base(b["body"], -0.1)
    turret_ring(b["body"], -0.1, r)


def p_laser(b):
    gun_base(b, 0.28)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.36, 0.2, 0.36), (0, 0.1, 0.02), PANEL, bevel=0.04)
    for x in (-0.08, 0.08):  # twin thin prongs
        box(bm, (0.05, 0.07, 0.6), (x, 0.1, -0.42), METAL, bevel=0.01)
        box(g, (0.02, 0.025, 0.5), (x, 0.145, -0.4), 1.0)
    cyl(g, 0.045, 0.045, 0.03, (0, 0.1, -0.72), "z", 8, 1.0)


def p_cannon(b):
    gun_base(b, 0.34)
    bm = b["barrel"]
    sphere(bm, 0.25, (0, 0.06, 0.04), 1, PANEL, squash=(1.1, 0.8, 1.2), hemi=True)
    box(bm, (0.3, 0.14, 0.26), (0, 0.12, -0.12), DARK, bevel=0.03)
    tube(bm, 0.11, 0.065, 0.55, (0, 0.13, -0.42), "z", 10, METAL)
    cyl(bm, 0.14, 0.14, 0.2, (0, 0.13, -0.2), "z", 10, SEAM)  # recoil sleeve
    box(bm, (0.24, 0.12, 0.08), (0, 0.13, -0.70), DARK, bevel=0.02)  # muzzle brake
    b["barrel_glow"] = None


def p_rocket(b):
    gun_base(b, 0.3)
    bm = b["barrel"]
    box(bm, (0.5, 0.36, 0.6), (0, 0.18, -0.05), PANEL, bevel=0.04, inset=0.04)
    for x in (-0.12, 0.12):
        for y in (0.09, 0.27):
            cyl(bm, 0.085, 0.085, 0.04, (x, y, -0.355), "z", 8, BLACK)
            cyl(b["barrel_glow"], 0.04, 0.04, 0.02, (x, y, -0.37), "z", 6, 1.0)


def p_pd(b):
    base(b["body"], -0.2)
    cyl(b["body"], 0.2, 0.16, 0.1, (0, -0.15, 0), "y", 10, METAL)
    bm = b["barrel"]
    sphere(bm, 0.2, (0, 0.02, 0), 1, PANEL)
    for x in (-0.06, 0.06):
        cyl(bm, 0.03, 0.03, 0.4, (x, 0.02, -0.3), "z", 6, METAL)
    sphere(b["barrel_glow"], 0.05, (0, 0.1, -0.16), 1, 1.0)


def p_clone(b):
    bm = b["body"]
    box(bm, (0.94, 0.16, 0.94), (0, -0.39, 0), PANEL, bevel=0.03, inset=0.05)
    torus(bm, 0.3, 0.05, (0, 0.38, 0), "y", 12, 4, PANEL)
    for i in range(3):  # three ribs around a glowing vat, open top
        a = i * 2 * math.pi / 3 + 0.5
        box(bm, (0.12, 0.7, 0.12), (math.cos(a) * 0.33, 0.02, math.sin(a) * 0.33), SEAM)
    cyl(b["glow"], 0.24, 0.24, 0.62, (0, 0.02, 0), "y", 12, 0.8)
    sphere(bm, 0.1, (0, 0.05, 0), 1, DARK, squash=(0.8, 1.6, 0.8))  # body in the vat


def p_medbay(b):
    bm = b["body"]
    base(bm, -0.12)
    # Hexagonal recovery capsule lying fore-aft.
    cyl(bm, 0.3, 0.3, 0.8, (0, 0.12, 0), "z", 6, PANEL)
    box(b["glow"], (0.16, 0.06, 0.6), (0, 0.42, 0), 1.0)
    for z in (-0.25, 0.0, 0.25):
        torus(bm, 0.31, 0.025, (0, 0.12, z), "z", 6, 3, SEAM)


def p_pod(b):
    bm = b["body"]
    # Launch bay: open frame with a pointed boarding capsule, nose up.
    box(bm, (0.94, 0.2, 0.94), (0, -0.37, 0), PANEL, bevel=0.03, inset=0.05)
    for x in (-0.4, 0.4):
        for z in (-0.4, 0.4):
            box(bm, (0.12, 0.74, 0.12), (x, 0.0, z), SEAM)
    box(bm, (0.94, 0.06, 0.12), (0, 0.4, -0.41), SEAM)
    box(bm, (0.94, 0.06, 0.12), (0, 0.4, 0.41), SEAM)
    cyl(bm, 0.2, 0.2, 0.42, (0, -0.06, 0), "y", 8, DARK)
    cyl(bm, 0.2, 0.0, 0.28, (0, 0.29, 0), "y", 8, METAL)
    torus(b["glow"], 0.21, 0.02, (0, 0.06, 0), "y", 8, 3, 1.0)


PARTS = {
    "hull": p_hull, "armor": p_armor, "helm": p_helm, "bridge": p_bridge, "command": p_command,
    "reactor": p_reactor, "thruster": p_thruster, "shield": p_shield, "laser": p_laser,
    "cannon": p_cannon, "rocket": p_rocket, "pd": p_pd, "clone": p_clone, "medbay": p_medbay,
    "pod": p_pod,
}


# --- wrecks ------------------------------------------------------------------------

def make_wreck(src, name, seed):
    """Charred stub: the part with a jagged bite blown out of it, flattened."""
    rnd = random.Random(seed)
    ob = src.copy()
    ob.data = src.data.copy()
    ob.name = name
    bpy.context.scene.collection.objects.link(ob)
    # Crater: vertices inside a bite sphere are pushed onto its surface, which
    # dents the part like a blast did (robust on open meshes, unlike booleans).
    a = rnd.uniform(0, 6.28)
    c = Vector((math.cos(a) * 0.35, math.sin(a) * 0.35, rnd.uniform(0.35, 0.55)))
    r = rnd.uniform(0.5, 0.62)
    for v in ob.data.vertices:
        d = v.co - c
        if d.length < r:
            v.co = c + d.normalized() * r if d.length > 1e-4 else c - Vector((0, 0, r))
    me = ob.data
    for v in me.vertices:  # crumple
        v.co.z = (v.co.z + 0.47) * 0.8 - 0.47  # slumps, stays on its deck
        v.co += Vector((rnd.uniform(-0.03, 0.03) for _ in range(3)))
        v.co = Vector((max(-0.49, min(0.49, x)) for x in v.co))  # stays in its cell
    col = me.color_attributes.get("Col")
    if col:
        for d in col.data:
            c = d.color
            k = 0.35 * c[0]
            d.color = (k, k, k, 1.0)
    for p in me.polygons:
        p.use_smooth = False
    return ob


def build(name, fn):
    reset_scene()
    b = {k: new_bm() for k in ("body", "glow", "barrel", "barrel_glow")}
    fn(b)
    obs = []
    for k in ("body", "glow", "barrel", "barrel_glow"):
        bm = b.get(k)
        if bm is None:
            continue
        if len(bm.verts) == 0:
            bm.free()
            continue
        obs.append(to_object(bm, k))
    body = next(o for o in obs if o.name == "body")
    obs.append(make_wreck(body, "wreck", hash(name) & 0xFFFF))
    path = os.path.abspath(os.path.join(OUT, name + ".glb"))
    export_glb(path, obs)
    print("part", name, [o.name for o in obs], sum(len(o.data.polygons) for o in obs), "faces")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:]
    for n, f in PARTS.items():
        if not only or n in only:
            build(n, f)
