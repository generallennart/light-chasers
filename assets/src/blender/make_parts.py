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
import zlib

import bpy  # noqa: F401  (must come before bmesh)
import bmesh
import bpy
from mathutils import Matrix, Vector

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
    # 2 x 1 x 2: a raised bridge with a wraparound window band, nose to -Z.
    bm, g = b["body"], b["glow"]
    fbase(bm, 2, 2, -0.2)
    box(bm, (1.6, 0.3, 1.5), (0, -0.05, 0.1), DARK, bevel=0.06)
    box(g, (1.64, 0.09, 1.3), (0, -0.03, 0.05), 1.0)
    box(bm, (1.2, 0.2, 1.1), (0, 0.2, 0.2), PANEL, bevel=0.05, inset=0.06)
    box(g, (0.9, 0.06, 0.08), (0, 0.22, -0.36), 1.0)
    cyl(bm, 0.025, 0.025, 0.25, (0.45, 0.42, 0.55), "y", 6, METAL)
    cyl(bm, 0.025, 0.025, 0.18, (-0.45, 0.38, 0.55), "y", 6, METAL)
    sphere(g, 0.03, (0.45, 0.46, 0.55), 1, 1.0)


def p_command(b):
    # 3 x 1 x 3: the command deck, a stepped tower with window bands, a
    # sensor dish and masts. Biggest brain, biggest silhouette.
    bm, g = b["body"], b["glow"]
    fbase(bm, 3, 3, -0.25)
    box(bm, (2.6, 0.26, 2.5), (0, -0.12, 0.1), DARK, bevel=0.06)
    box(g, (2.64, 0.08, 2.2), (0, -0.1, 0.05), 1.0)
    box(bm, (2.0, 0.2, 1.9), (0, 0.11, 0.2), PANEL, bevel=0.06, inset=0.08)
    box(g, (2.04, 0.06, 1.6), (0, 0.12, 0.15), 1.0)
    box(bm, (1.2, 0.16, 1.1), (0, 0.29, 0.35), DARK, bevel=0.04)
    box(g, (1.0, 0.05, 0.08), (0, 0.3, -0.21), 1.0)
    cyl(bm, 0.035, 0.035, 0.12, (0.0, 0.42, 0.55), "y", 6, METAL)
    rot = __import__("mathutils").Matrix.Rotation(-0.5, 3, "X")
    v = cyl(bm, 0.3, 0.08, 0.08, (0.0, 0.44, 0.55), "y", 12, METAL, cap2=False)
    bmesh.ops.rotate(bm, verts=v, cent=(0, 0.44, 0.55), matrix=rot)
    for x, h in ((-0.85, 0.35), (0.85, 0.25)):
        cyl(bm, 0.03, 0.03, h, (x, 0.2 + h / 2, 0.9), "y", 6, METAL)
        sphere(g, 0.04, (x, 0.2 + h, 0.9), 1, 1.0)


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


# --- systems added by the weapons, economy and galaxy workstreams --------------

def fbase(bm, fx=1, fz=1, top=0.0, shade=PANEL):
    """Deck block for a multi-cell footprint (fx by fz cells, one deck)."""
    h = top + H
    box(bm, (fx - 0.06, h, fz - 0.06), (0, -H + h / 2, 0), shade, bevel=0.035, inset=0.06)


def p_vault(b):
    bm = b["body"]
    # Strongroom: thick armoured block with a round safe door on top.
    box(bm, (0.94, 0.94, 0.94), shade=0.85, bevel=0.07, seam=0.4)
    cyl(bm, 0.3, 0.3, 0.06, (0, 0.49, 0), "y", 12, METAL)
    cyl(bm, 0.22, 0.22, 0.04, (0, 0.53, 0), "y", 12, DARK)
    for a in range(4):
        x, z = math.cos(a * math.pi / 2) * 0.17, math.sin(a * math.pi / 2) * 0.17
        box(bm, (0.05, 0.04, 0.05), (x, 0.56, z), METAL)
    torus(b["glow"], 0.32, 0.015, (0, 0.475, 0), "y", 16, 3, 1.0)


def p_scanner(b):
    bm = b["body"]
    base(bm, -0.15)
    cyl(bm, 0.06, 0.08, 0.25, (0, -0.03, 0), "y", 8, METAL)
    # Tilted radar dish.
    rot = __import__("mathutils").Matrix.Rotation(-0.6, 3, "X")
    v = cyl(bm, 0.38, 0.12, 0.14, (0, 0.2, 0), "y", 14, PANEL, cap_shade=DARK)
    bmesh.ops.rotate(bm, verts=v, cent=(0, 0.2, 0), matrix=rot)
    sphere(b["glow"], 0.05, (0, 0.28, -0.08), 1, 1.0)


def p_deep_scanner(b):
    bm = b["body"]
    base(bm, -0.2)
    # Array of three tall masts with glowing sensor bulbs.
    for i, (x, z, h) in enumerate(((-0.25, -0.2, 0.55), (0.25, -0.1, 0.45), (0.0, 0.25, 0.65))):
        cyl(bm, 0.04, 0.03, h, (x, -0.2 + h / 2, z), "y", 6, METAL)
        sphere(b["glow"], 0.07, (x, -0.2 + h, z), 1, 1.0)
        torus(bm, 0.1, 0.015, (x, -0.2 + h * 0.6, z), "y", 8, 3, SEAM)


def p_mining(b):
    # 1 x 1 x 2: long drill-laser housing, cutting head at -Z.
    bm = b["body"]
    box(bm, (0.9, 0.7, 1.5), (0, -0.1, 0.2), PANEL, bevel=0.05, inset=0.06)
    cyl(bm, 0.3, 0.22, 0.35, (0, -0.05, -0.72), "z", 8, METAL)
    cyl(bm, 0.18, 0.04, 0.22, (0, -0.05, -0.97), "z", 8, DARK)
    torus(b["glow"], 0.26, 0.02, (0, -0.05, -0.6), "z", 12, 3, 1.0)
    for z in (-0.2, 0.2, 0.6):
        box(bm, (0.95, 0.12, 0.1), (0, 0.18, z), SEAM)


def p_cargo(b):
    bm = b["body"]
    # Open rack holding four crates.
    box(bm, (0.94, 0.08, 0.94), (0, -0.43, 0), SEAM, bevel=0.02)
    for x in (-0.43, 0.43):
        for z in (-0.43, 0.43):
            box(bm, (0.07, 0.9, 0.07), (x, 0, z), METAL)
    for x in (-0.2, 0.2):
        for z in (-0.2, 0.2):
            box(bm, (0.36, 0.36, 0.36), (x, -0.2, z), PANEL, bevel=0.03, inset=0.04)
    box(bm, (0.36, 0.3, 0.36), (0.2, 0.15, -0.2), PANEL, bevel=0.03, inset=0.04)


def p_ion(b):
    gun_base(b, 0.3)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.34, 0.22, 0.4), (0, 0.11, 0.0), PANEL, bevel=0.05)
    cyl(bm, 0.06, 0.06, 0.6, (0, 0.12, -0.42), "z", 8, METAL)
    for z in (-0.3, -0.45, -0.6):   # coil rings along the barrel
        torus(g, 0.11, 0.025, (0, 0.12, z), "z", 10, 3, 1.0)
    sphere(g, 0.06, (0, 0.12, -0.72), 1, 1.0)


def _torpedo_launcher(b, prongs=False):
    gun_base(b, 0.32)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.42, 0.34, 0.7), (0, 0.17, -0.2), PANEL, bevel=0.05, inset=0.04)
    cyl(bm, 0.14, 0.14, 0.04, (0, 0.17, -0.56), "z", 10, BLACK)
    sphere(g, 0.08, (0, 0.17, -0.5), 1, 1.0, squash=(1, 1, 1.6))
    if prongs:
        for x in (-0.16, 0.16):
            box(bm, (0.04, 0.04, 0.2), (x, 0.3, -0.62), METAL)
            sphere(g, 0.03, (x, 0.3, -0.72), 1, 1.0)


def p_emp(b):
    _torpedo_launcher(b)


def p_stunner(b):
    _torpedo_launcher(b, True)


def p_halberd(b):
    # 1 x 1 x 3: a long beam spine. Focus rings get bigger toward the muzzle.
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.5, 2.9), (0, -0.22, 0.0), PANEL, bevel=0.05, inset=0.07)
    box(bm, (0.5, 0.3, 2.6), (0, 0.18, 0.1), DARK, bevel=0.04)
    for i, z in enumerate((0.9, 0.3, -0.3, -0.9)):
        r = 0.2 + i * 0.03
        torus(bm, r, 0.05, (0, 0.18, z), "z", 12, 4, METAL)
        torus(g, r - 0.05, 0.02, (0, 0.18, z - 0.06), "z", 12, 3, 1.0)
    cyl(bm, 0.3, 0.22, 0.2, (0, 0.18, -1.36), "z", 12, METAL, cap1=False)
    sphere(g, 0.12, (0, 0.18, -1.38), 1, 1.0)
    box(g, (0.06, 0.04, 2.2), (0, 0.34, 0.0), 1.0)


def p_emitter(b):
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.94, 0.94), shade=PANEL, bevel=0.04, inset=0.06)
    # Coil column through the block: reads as "power runs through here".
    for y in (-0.25, 0.0, 0.25):
        torus(bm, 0.3, 0.05, (0, y, 0), "z", 12, 4, METAL)
    cyl(g, 0.18, 0.18, 0.96, (0, 0, 0), "z", 8, 1.0)


def p_prism(b):
    bm, g = b["body"], b["glow"]
    for x in (-0.42, 0.42):
        for y in (-0.42, 0.42):
            box(bm, (0.1, 0.1, 0.94), (x, y, 0), METAL)
    for x in (-0.42, 0.42):
        box(bm, (0.1, 0.94, 0.1), (x, 0, -0.42), SEAM)
        box(bm, (0.1, 0.94, 0.1), (x, 0, 0.42), SEAM)
    # The crystal: an elongated octahedron along the beam axis.
    sphere(g, 0.32, (0, 0, 0), 0, 1.0, squash=(0.8, 0.8, 1.4))


def p_aperture(b):
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.94, 0.5), (0, 0, 0.22), PANEL, bevel=0.04, inset=0.06)
    cyl(bm, 0.46, 0.4, 0.3, (0, 0, -0.18), "z", 14, METAL, cap1=False)
    for i in range(6):   # iris blades
        a = i * math.pi / 3
        box(bm, (0.08, 0.3, 0.04), (math.cos(a) * 0.25, math.sin(a) * 0.25, -0.33), DARK,
            rot=__import__("mathutils").Matrix.Rotation(a, 3, "Z"))
    sphere(g, 0.14, (0, 0, -0.3), 1, 1.0)


def p_tractor(b):
    # 3 x 1 x 3: a wide, low projector ring on a deck plate.
    bm, g = b["body"], b["glow"]
    fbase(bm, 3, 3, -0.2)
    torus(bm, 1.15, 0.12, (0, -0.05, 0), "y", 28, 4, METAL)
    torus(g, 1.0, 0.04, (0, -0.02, 0), "y", 28, 3, 1.0)
    torus(g, 0.65, 0.035, (0, 0.06, 0), "y", 22, 3, 1.0)
    cyl(bm, 0.25, 0.15, 0.45, (0, 0.0, 0), "y", 10, DARK)
    sphere(g, 0.14, (0, 0.28, 0), 1, 1.0)
    for i in range(4):
        a = i * math.pi / 2 + math.pi / 4
        box(bm, (0.12, 0.35, 0.12), (math.cos(a) * 1.15, 0.05, math.sin(a) * 1.15), SEAM)


def _bomb_launcher(b, kind):
    base(b["body"], -0.1)
    turret_ring(b["body"], -0.1, 0.3)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.44, 0.28, 0.5), (0, 0.14, -0.05), PANEL, bevel=0.05)
    # The bomb sits in an open cradle: fire bombs round, breach bombs spiked.
    if kind == "fire":
        sphere(bm, 0.14, (0, 0.34, -0.1), 1, DARK)
        sphere(g, 0.06, (0, 0.47, -0.1), 1, 1.0)
    else:
        cyl(bm, 0.12, 0.12, 0.2, (0, 0.34, -0.1), "y", 6, DARK)
        cyl(bm, 0.12, 0.0, 0.14, (0, 0.34, -0.3), "z", 6, METAL)
        torus(g, 0.13, 0.015, (0, 0.34, -0.1), "y", 6, 3, 1.0)


def p_firebomb(b):
    _bomb_launcher(b, "fire")


def p_breachbomb(b):
    _bomb_launcher(b, "breach")


def _probe_launcher(b, big):
    """A lit probe in a tall fork: the fork breaks the ship's outline from every
    side, the light says what to shoot. As tall and wide as a barrel may be."""
    bm, g = b["body"], b["glow"]
    base(bm, -0.22)
    box(bm, (0.5, 0.2, 0.6), (0, -0.14, 0), DARK, bevel=0.04)
    for s in (-1, 1):
        # Each horn leans out, then stands up; its edge is a lamp.
        foot, knee, tip = Vector((s * 0.22, -0.2, 0.1)), Vector((s * 0.6, 0.2, 0.1)), Vector((s * 0.68, 0.75, -0.06))
        for p0, p1, w0, w1 in ((foot, knee, 0.24, 0.2), (knee, tip, 0.16, 0.09)):
            for vert in box(bm, (1, 1, 1), (0, 0, 0), METAL):
                t = vert.co.y + 0.5
                w = w0 + (w1 - w0) * t
                vert.co = p0.lerp(p1, t) + Vector((vert.co.x * w, 0, vert.co.z * w * 1.9))
        for vert in box(g, (1, 1, 1), (0, 0, 0), 1.0):      # the blade itself is the lamp, its spine is steel
            t = vert.co.y + 0.5
            vert.co = knee.lerp(tip, 0.08 + 0.92 * t) + Vector((vert.co.x * (0.13 - 0.04 * t), 0, vert.co.z * (0.34 - 0.12 * t)))
    bm, g = b["barrel"], b["barrel_glow"]
    # The hacking probe: a long spike with fins, nose forward, lit all along.
    r = 0.21 if big else 0.18
    y = 0.27
    cyl(bm, r, 0.0, 0.42, (0, y, -0.54), "-z", 6, METAL)
    cyl(bm, r, r, 0.2, (0, y, 0.42), "z", 6, METAL)
    cyl(g, r * 0.86, r * 0.86, 0.66, (0, y, 0.0), "z", 6, 1.0)
    for z in (-0.3, 0.02, 0.32):
        cyl(bm, r * 1.12, r * 1.12, 0.07, (0, y, z), "z", 6, DARK)
    for k in range(4 if big else 3):
        t = math.pi / 2 + k * 2 * math.pi / (4 if big else 3)
        box(bm, (0.26, 0.035, 0.24), (math.cos(t) * (r + 0.1), y + math.sin(t) * (r + 0.1), 0.44), METAL, rot=Matrix.Rotation(t, 3, "Z"))
    box(bm, (0.1, 0.24, 0.16), (0, 0.02, 0.05), DARK)
    if big:   # the armoured one: a second pair of rails closes the cradle
        for s in (-1, 1):
            box(bm, (0.08, 0.16, 0.9), (s * 0.3, y, -0.02), PANEL, bevel=0.02)


def p_probe(b):
    _probe_launcher(b, False)


def p_probe2(b):
    _probe_launcher(b, True)


def p_ward(b):
    bm, g = b["body"], b["glow"]
    base(bm, -0.2)
    # Counter-hacking ward: a ring of short pylons around a humming core.
    for i in range(6):
        a = i * math.pi / 3
        x, z = math.cos(a) * 0.33, math.sin(a) * 0.33
        box(bm, (0.07, 0.4, 0.07), (x, 0.0, z), METAL)
        sphere(g, 0.035, (x, 0.22, z), 1, 1.0)
    sphere(bm, 0.15, (0, -0.05, 0), 1, DARK)
    torus(g, 0.22, 0.015, (0, 0.05, 0), "y", 12, 3, 1.0)


def p_drones(b):
    bm, g = b["body"], b["glow"]
    base(bm, -0.25)
    # Drone bay: two pads with a parked repair drone on each.
    for x in (-0.22, 0.22):
        cyl(bm, 0.2, 0.2, 0.03, (x, -0.21, 0), "y", 10, SEAM)
        torus(g, 0.19, 0.012, (x, -0.19, 0), "y", 10, 3, 1.0)
        sphere(bm, 0.1, (x, -0.08, 0), 1, PANEL, squash=(1, 0.6, 1))
        for a in range(4):
            dx, dz = math.cos(a * math.pi / 2 + 0.78) * 0.14, math.sin(a * math.pi / 2 + 0.78) * 0.14
            cyl(bm, 0.045, 0.045, 0.02, (x + dx, -0.06, dz), "y", 6, DARK)
        sphere(g, 0.025, (x, -0.04, -0.09), 1, 1.0)
    box(bm, (0.94, 0.1, 0.94), (0, 0.42, 0), SEAM, bevel=0.02)   # roof hatch rails
    for x in (-0.44, 0.44):
        box(bm, (0.06, 0.62, 0.94), (x, 0.1, 0), METAL)


def warning_stripes(b, c, u, v, n, length, height, count):
    """A dark plate (centre c, along u, up v, facing n) with slanted stripes in
    the owner's lights: danger by PATTERN, whose it is by colour."""
    c, u, v, n = Vector(c), Vector(u), Vector(v), Vector(n)

    def slab(bm, at, lu, lv, ln, shade, slant=0.0):
        size = [abs(u[k]) * lu + abs(v[k]) * lv + abs(n[k]) * ln for k in range(3)]
        for vert in box(bm, size, at, shade):
            vert.co += u * (vert.co - at).dot(v) * slant

    slab(b["body"], c, length, height, 0.03, BLACK)
    step = length / count
    for i in range(count):
        at = c + u * (-length / 2 + step * (i + 0.5)) + n * 0.012
        slab(b["glow"], at, step * 0.5, height * 0.98, 0.02, 0.7, min(1.0, step * 0.5 / height))


def p_charge(b):
    bm = b["body"]
    base(bm, -0.25)
    # Explosive charge: four fat canisters strapped between striped plates.
    for x, z in ((-0.14, -0.14), (0.14, -0.14), (-0.14, 0.14), (0.14, 0.14)):
        cyl(bm, 0.13, 0.13, 0.5, (x, 0.02, z), "y", 8, METAL)
        cyl(bm, 0.07, 0.07, 0.06, (x, 0.3, z), "y", 6, DARK)
    box(bm, (0.05, 0.05, 0.54), (0, 0.3, 0), DARK)
    box(bm, (0.54, 0.05, 0.05), (0, 0.3, 0), DARK)
    # Few and broad, so they stay stripes from a hundred metres.
    for s in (-1, 1):
        warning_stripes(b, (0, 0.27, s * 0.375), (1, 0, 0), (0, 0, 1), (0, 1, 0), 0.94, 0.19, 3)    # rim, seen from above
        warning_stripes(b, (s * 0.375, 0.27, 0), (0, 0, 1), (1, 0, 0), (0, 1, 0), 0.56, 0.19, 2)
        warning_stripes(b, (0, 0.13, s * 0.455), (1, 0, 0), (0, 1, 0), (0, 0, s), 0.94, 0.26, 3)    # sides
        warning_stripes(b, (s * 0.455, 0.13, 0), (0, 0, 1), (0, 1, 0), (s, 0, 0), 0.94, 0.26, 3)


def p_mines(b):
    """Mine rack, 1x1x2, its open end astern (+Z): two mines, the balls with horns
    that lie out there, hang in the open under a rail; the tail end wears the
    stripes. Said by shape: don't follow me."""
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.94, 0.2), (0, 0, -0.89), PANEL, bevel=0.04, inset=0.08)       # where it holds the ship
    # The roof the mines hang from: broad bright stripes, seen from far above
    # and behind, where a hunter looks from.
    warning_stripes(b, (0, 0.44, 0.02), (0, 0, 1), (1, 0, 0), (0, 1, 0), 1.7, 0.94, 3)
    box(bm, (0.94, 0.06, 1.7), (0, 0.395, 0.02), DARK)
    for s in (-1, 1):
        box(bm, (0.08, 0.08, 1.7), (s * 0.4, -0.43, -0.05), METAL)
        box(bm, (0.08, 0.9, 0.08), (s * 0.4, 0.0, 0.78), METAL)                    # the gate the mines leave by
    box(bm, (0.88, 0.1, 0.1), (0, 0.43, 0.78), METAL)
    warning_stripes(b, (0, 0.38, 0.86), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.94, 0.24, 3)
    for z in (-0.32, 0.6):
        c = Vector((0, -0.07, z))
        sphere(bm, 0.36, c, 2, 0.6)
        box(bm, (0.08, 0.14, 0.12), (0, 0.36, z), DARK)
        for d in ((1, 0.35, 0), (-1, 0.35, 0), (0, 0.35, 1), (0, 0.35, -1), (1, -0.6, 1), (-1, -0.6, 1),
                  (1, -0.6, -1), (-1, -0.6, -1), (0, -1, 0)):
            n = Vector(d).normalized()
            cyl(bm, 0.075, 0.045, 0.17, c + n * 0.42, tuple(n), 6, METAL)
        torus(g, 0.365, 0.045, c, "y", 16, 4, 1.0)                                  # a lit belt: seen from every side


def p_ram(b):
    bm = b["body"]
    # Ram spike: a heavy steel wedge to the front (-Z) on a braced block. Its
    # four cutting edges are lamps the game lights when a hit would hurt.
    box(bm, (0.94, 0.94, 0.4), (0, 0, 0.27), shade=0.6, bevel=0.05, seam=0.4)
    v = cyl(bm, 0.66, 0.02, 0.72, (0, 0, -0.26), "-z", 4, METAL)
    bmesh.ops.rotate(bm, verts=v, cent=(0, 0, -0.26), matrix=__import__("mathutils").Matrix.Rotation(math.pi / 4, 3, "Z"))
    for x in (-0.3, 0.3):
        box(bm, (0.08, 0.94, 0.08), (x, 0, 0.06), DARK)
    tip = Vector((0, 0, -0.64))
    for x in (-1, 1):
        for y in (-1, 1):
            foot = Vector((x * 0.47, y * 0.47, 0.08))
            for vert in box(b["glow"], (0.05, 0.05, 1.0), (0, 0, 0), 1.0):
                t = vert.co.z + 0.5            # 0 at the tip, 1 at the foot
                vert.co = tip.lerp(foot, t) + Vector((vert.co.x, vert.co.y, 0)) * (0.3 + 0.7 * t)


def p_jump(b):
    bm, g = b["body"], b["glow"]
    base(bm, -0.3)
    # Jump drive: a gyroscope of two crossed rings around a bright core.
    torus(bm, 0.36, 0.05, (0, 0.1, 0), "x", 16, 4, METAL)
    torus(bm, 0.36, 0.05, (0, 0.1, 0), "z", 16, 4, METAL)
    sphere(g, 0.16, (0, 0.1, 0), 2, 1.0)
    torus(g, 0.25, 0.015, (0, 0.1, 0), "y", 14, 3, 1.0)


def p_jump_l(b):
    # 2 x 2 x 2: the big jump drive, a caged gyroscope two decks tall.
    bm, g = b["body"], b["glow"]
    box(bm, (1.94, 0.2, 1.94), (0, -0.88, 0), PANEL, bevel=0.04, inset=0.08)
    box(bm, (1.94, 0.14, 1.94), (0, 0.9, 0), PANEL, bevel=0.04, inset=0.08)
    for x in (-0.85, 0.85):
        for z in (-0.85, 0.85):
            box(bm, (0.22, 1.7, 0.22), (x, 0, z), SEAM, bevel=0.03)
    torus(bm, 0.75, 0.08, (0, 0, 0), "x", 24, 4, METAL)
    torus(bm, 0.75, 0.08, (0, 0, 0), "z", 24, 4, METAL)
    torus(bm, 0.6, 0.06, (0, 0, 0), (1, 1, 0), 22, 4, METAL)
    sphere(g, 0.32, (0, 0, 0), 2, 1.0)
    torus(g, 0.45, 0.02, (0, 0, 0), "y", 20, 3, 1.0)


def p_refinery(b):
    bm, g = b["body"], b["glow"]
    base(bm, -0.3)
    # Two tanks, a crusher hopper and a stack.
    cyl(bm, 0.18, 0.18, 0.6, (-0.22, 0.0, 0.18), "y", 10, PANEL)
    cyl(bm, 0.14, 0.14, 0.5, (0.22, -0.05, 0.22), "y", 10, PANEL)
    cyl(bm, 0.3, 0.12, 0.3, (0.05, 0.0, -0.22), "y", 8, DARK)
    cyl(bm, 0.06, 0.06, 0.8, (0.32, 0.1, -0.3), "y", 8, METAL)
    torus(g, 0.19, 0.015, (-0.22, 0.15, 0.18), "y", 10, 3, 1.0)
    cyl(g, 0.12, 0.12, 0.02, (0.05, 0.16, -0.22), "y", 8, 0.8)


def p_dock(b):
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.5, 0.94), (0, -0.22, 0), PANEL, bevel=0.04, inset=0.06)
    # Docking clamp: a collar with four arms reaching out.
    cyl(bm, 0.3, 0.3, 0.12, (0, 0.09, 0), "y", 12, METAL)
    for i in range(4):
        a = i * math.pi / 2
        box(bm, (0.08, 0.32, 0.08), (math.cos(a) * 0.36, 0.2, math.sin(a) * 0.36), SEAM)
        box(bm, (0.16, 0.06, 0.06), (math.cos(a) * 0.3, 0.37, math.sin(a) * 0.3), METAL,
            rot=__import__("mathutils").Matrix.Rotation(-a, 3, "Y"))
    torus(g, 0.24, 0.02, (0, 0.16, 0), "y", 12, 3, 1.0)


def p_yard(b):
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.12, 0.94), (0, -0.41, 0), PANEL, bevel=0.03, inset=0.05)
    # Shipyard gantry: an open frame with a crane bridge and print head.
    for x in (-0.42, 0.42):
        for z in (-0.42, 0.42):
            box(bm, (0.08, 0.86, 0.08), (x, 0.0, z), SEAM)
        box(bm, (0.08, 0.08, 0.94), (x, 0.43, 0), METAL)
    box(bm, (0.94, 0.08, 0.1), (0, 0.38, 0.05), METAL)
    box(bm, (0.14, 0.14, 0.14), (0.1, 0.27, 0.05), DARK)
    cyl(g, 0.025, 0.025, 0.25, (0.1, 0.08, 0.05), "y", 6, 1.0)



# --- small-shuttle parts (builder thread, G's 2026-12-09 sketch) ---------------

def prism(bm, pts, y0, y1, top_shade, side_shade, bottom_shade=DARK):
    """Vertical prism over a 2D outline (x, z), cell units."""
    lo = [bm.verts.new((x, y0, z)) for x, z in pts]
    hi = [bm.verts.new((x, y1, z)) for x, z in pts]
    faces = []
    ft = bm.faces.new(hi)
    fb = bm.faces.new(list(reversed(lo)))
    n = len(pts)
    sides = []
    for i in range(n):
        j = (i + 1) % n
        sides.append(bm.faces.new((lo[i], lo[j], hi[j], hi[i])))
    bmesh.ops.recalc_face_normals(bm, faces=[ft, fb] + sides)
    paint(bm, [ft], top_shade)
    paint(bm, [fb], bottom_shade)
    paint(bm, sides, side_shade)
    return ft, fb, sides


def shrink(pts, k):
    cx = sum(p[0] for p in pts) / len(pts)
    cz = sum(p[1] for p in pts) / len(pts)
    return [(cx + (x - cx) * k, cz + (z - cz) * k) for x, z in pts]


def armour_prism(b, pts):
    # Matches the plated armour skin: dark gap body, a thick raised plate on
    # top (painted), heavy dark plates on the slanted face, bolts.
    bm = b["body"]
    s = 0.97
    outer = [(x * s, z * s) for x, z in pts]
    prism(bm, outer, -0.47, 0.42, DARK, 0.68)
    prism(bm, shrink(outer, 0.86), 0.42, 0.5, 0.8, SEAM)
    cx = sum(p[0] for p in outer) / 3
    cz = sum(p[1] for p in outer) / 3
    for x, z in shrink(outer, 0.62):
        box(bm, (0.04, 0.012, 0.04), (x, 0.505, z), 0.7)


def p_wedge(b):
    # front = the front-left corner is cut off (PartShapes.OUTLINES).
    armour_prism(b, [(0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)])


def p_nose(b):
    armour_prism(b, [(0.0, -0.5), (0.5, 0.5), (-0.5, 0.5)])


def small_nozzle(bm, g, center, axis, r=0.2, depth=0.26):
    cx, cy, cz = center
    d = {"z": (0, 0, 1), "-x": (-1, 0, 0), "x": (1, 0, 0)}[axis]
    cyl(bm, r * 0.62, r, depth, center, axis, 10, METAL, cap1=False, cap2=False)
    v = cyl(bm, r * 0.5, r * 0.86, depth * 0.96, center, axis, 10, BLACK, cap1=False, cap2=False)
    bmesh.ops.reverse_faces(bm, faces=list({f for x in v for f in x.link_faces}))
    ring(bm, r, r * 0.86, (cx + d[0] * depth / 2, cy + d[1] * depth / 2, cz + d[2] * depth / 2), d, 10, SEAM)
    cyl(g, r * 0.5, r * 0.5, 0.02, (cx - d[0] * depth * 0.4, cy, cz - d[2] * depth * 0.4), axis, 10, 1.0)


def p_thruster_s(b):
    # Small two-way thruster: one nozzle back (+z), one out to the left (-x).
    bm = b["body"]
    box(bm, (0.62, 0.6, 0.62), (0.1, -0.12, -0.08), PANEL, bevel=0.04, inset=0.05)
    box(bm, (0.5, 0.12, 0.5), (0.1, 0.24, -0.08), SEAM, bevel=0.02)
    small_nozzle(bm, b["glow"], (0.1, -0.12, 0.36), "z")
    small_nozzle(bm, b["glow"], (-0.34, -0.12, -0.08), "-x", 0.17, 0.22)
    for z in (-0.3, 0.14):
        box(bm, (0.66, 0.08, 0.06), (0.1, 0.06, z), DARK)


def p_thruster_s_r(b):
    # Mirror image: side nozzle on the right (+x), for facing "right".
    p_thruster_s(b)
    for k in ("body", "glow"):
        bm = b[k]
        for v in bm.verts:
            v.co.x = -v.co.x
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))


def p_core_s(b):
    # Small energy core: a bright crystal in a tight cage, hazard bands,
    # vents. Reads "volatile": exposed glow, warning stripes.
    bm, g = b["body"], b["glow"]
    box(bm, (0.86, 0.16, 0.86), (0, -0.4, 0), DARK, bevel=0.03)
    box(bm, (0.6, 0.1, 0.6), (0, 0.33, 0), PANEL, bevel=0.03, inset=0.04)
    for x in (-0.3, 0.3):
        for z in (-0.3, 0.3):
            box(bm, (0.1, 0.62, 0.1), (x, -0.02, z), METAL, bevel=0.015)
    # hazard band: alternating light/dark blocks around the base
    for i in range(8):
        a = i / 8 * 6.2832
        import math
        x, z = math.cos(a) * 0.4, math.sin(a) * 0.4
        box(bm, (0.12, 0.08, 0.12), (x, -0.28, z), 0.95 if i % 2 else BLACK, rot=None)
    sphere(g, 0.2, (0, -0.02, 0), 1, 1.0, squash=(0.8, 1.3, 0.8))
    for y in (-0.16, 0.12):
        torus(bm, 0.24, 0.025, (0, y, 0), "y", 12, 4, SEAM)
    for x in (-0.15, 0.15):
        box(bm, (0.06, 0.08, 0.4), (x, 0.42, 0), BLACK)


def p_storage_l(b):
    # 2x2 cells, each split into 4 storage squares (16 bins): a shallow tray
    # grid with raised rims, so you can count the squares from above.
    bm = b["body"]
    fbase(bm, 2, 2, -0.25, SEAM)
    for i in range(4):
        for j in range(4):
            x = -0.75 + i * 0.5
            z = -0.75 + j * 0.5
            box(bm, (0.46, 0.12, 0.46), (x, -0.1, z), PANEL, bevel=0.02, inset=0.06, inset_depth=0.05)
    for k in range(5):
        c = -1.0 + k * 0.5
        box(bm, (2.0, 0.08, 0.04), (0, -0.02, c * 0.97), METAL)
        box(bm, (0.04, 0.08, 2.0), (c * 0.97, -0.02, 0), METAL)

PARTS.update({
    "wedge": p_wedge, "nose": p_nose, "thruster_s": p_thruster_s, "thruster_s_r": p_thruster_s_r, "core_s": p_core_s, "storage_l": p_storage_l,
    "vault": p_vault, "scanner": p_scanner, "deep_scanner": p_deep_scanner, "mining": p_mining,
    "cargo": p_cargo, "ion": p_ion, "emp": p_emp, "stunner": p_stunner, "halberd": p_halberd,
    "emitter": p_emitter, "prism": p_prism, "aperture": p_aperture, "tractor": p_tractor,
    "firebomb": p_firebomb, "breachbomb": p_breachbomb, "probe": p_probe, "probe2": p_probe2,
    "ward": p_ward, "drones": p_drones, "charge": p_charge, "ram": p_ram, "mines": p_mines, "jump": p_jump,
    "jump_l": p_jump_l, "refinery": p_refinery, "dock": p_dock, "yard": p_yard,
})

# Native footprint of each model in cells (x, y up, z). The game scales by
# CELL only when a part's footprint matches (turned parts are rotated); other
# models are stretched to fit. Mining 1x1x2 and Halberd 1x1x3 run along Z.
FOOTPRINT = {"storage_l": (2, 1, 2), "mining": (1, 1, 2), "mines": (1, 1, 2), "halberd": (1, 1, 3), "tractor": (3, 1, 3), "jump_l": (2, 2, 2),
             "bridge": (2, 1, 2), "command": (3, 1, 3)}


# --- prototype weapons: lasers, cannons, missiles in S/M/L (Cosmoteer-like) -------
# Turret top (aim pivot) at the cell centre; barrel geometry points -Z from it.
# Multi-cell guns: 1x1x2 runs along Z, 2x1x2 is a 2x2 deck mount.

def deck_mount(b, fx, fz, r):
    fbase(b["body"], fx, fz, -0.1)
    turret_ring(b["body"], -0.1, r)


def p_laser_lite(b):
    gun_base(b, 0.22)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.24, 0.16, 0.28), (0, 0.08, 0.02), PANEL, bevel=0.03)
    box(bm, (0.05, 0.06, 0.45), (0, 0.08, -0.32), METAL, bevel=0.01)
    box(g, (0.02, 0.02, 0.34), (0, 0.115, -0.3), 1.0)
    cyl(g, 0.035, 0.035, 0.03, (0, 0.08, -0.55), "z", 8, 1.0)


def p_laser_m(b):
    # Heavy blaster: long housing, two synced barrels side by side.
    deck_mount(b, 1, 2, 0.34)
    for z in (-0.6, 0.6):
        box(b["body"], (0.7, 0.06, 0.25), (0, -0.07, z), SEAM)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.5, 0.26, 0.6), (0, 0.13, 0.05), PANEL, bevel=0.05, inset=0.04)
    for x in (-0.13, 0.13):
        box(bm, (0.09, 0.1, 0.85), (x, 0.13, -0.62), METAL, bevel=0.015)
        box(g, (0.03, 0.03, 0.7), (x, 0.19, -0.6), 1.0)
        cyl(g, 0.05, 0.05, 0.03, (x, 0.13, -1.05), "z", 8, 1.0)
        torus(bm, 0.07, 0.02, (x, 0.13, -0.95), "z", 8, 3, DARK)


def p_laser_l(b):
    # "Lance": a big square turret with one huge emitter and focusing rings.
    deck_mount(b, 2, 2, 0.6)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.9, 0.38, 0.9), (0, 0.19, 0.1), PANEL, bevel=0.07, inset=0.07)
    box(bm, (0.6, 0.12, 0.5), (0, 0.42, 0.25), DARK, bevel=0.03)
    cyl(bm, 0.17, 0.17, 0.85, (0, 0.2, -0.75), "z", 10, METAL)
    for i, z in enumerate((-0.5, -0.78, -1.06)):
        torus(bm, 0.24 - i * 0.02, 0.05, (0, 0.2, z), "z", 12, 4, SEAM)
        torus(g, 0.2 - i * 0.02, 0.018, (0, 0.2, z - 0.06), "z", 12, 3, 1.0)
    sphere(g, 0.12, (0, 0.2, -1.18), 1, 1.0)
    box(g, (0.5, 0.04, 0.04), (0, 0.39, -0.36), 1.0)


def p_cannon_lite(b):
    gun_base(b, 0.26)
    bm = b["barrel"]
    box(bm, (0.3, 0.18, 0.34), (0, 0.09, 0.02), PANEL, bevel=0.04)
    tube(bm, 0.07, 0.04, 0.4, (0, 0.1, -0.33), "z", 8, METAL)
    box(bm, (0.14, 0.09, 0.06), (0, 0.1, -0.54), DARK)
    b["barrel_glow"] = None


def p_cannon_m(b):
    # Large cannon: armoured mantlet, one long barrel, recoil sleeve.
    deck_mount(b, 1, 2, 0.38)
    bm = b["barrel"]
    sphere(bm, 0.32, (0, 0.05, 0.1), 1, PANEL, squash=(1.1, 0.8, 1.4), hemi=True)
    box(bm, (0.42, 0.2, 0.3), (0, 0.15, -0.2), DARK, bevel=0.04)
    cyl(bm, 0.16, 0.16, 0.3, (0, 0.16, -0.45), "z", 10, SEAM)
    tube(bm, 0.12, 0.075, 0.75, (0, 0.16, -0.85), "z", 10, METAL)
    box(bm, (0.3, 0.14, 0.1), (0, 0.16, -1.2), DARK, bevel=0.02)
    b["barrel_glow"] = None


def p_cannon_l(b):
    # Deck cannon: a big round turret on top with two heavy barrels.
    deck_mount(b, 2, 2, 0.75)
    bm = b["barrel"]
    cyl(bm, 0.7, 0.62, 0.3, (0, 0.15, 0.1), "y", 14, PANEL)
    box(bm, (0.9, 0.28, 0.5), (0, 0.36, -0.2), PANEL, bevel=0.06, inset=0.05)
    box(bm, (0.5, 0.12, 0.4), (0, 0.52, 0.2), DARK, bevel=0.03)
    for x in (-0.22, 0.22):
        cyl(bm, 0.15, 0.15, 0.25, (x, 0.34, -0.55), "z", 10, SEAM)
        tube(bm, 0.11, 0.07, 0.6, (x, 0.34, -0.9), "z", 10, METAL)
        box(bm, (0.26, 0.14, 0.08), (x, 0.34, -1.2), DARK, bevel=0.02)
    b["barrel_glow"] = None


def p_rocket_lite(b):
    gun_base(b, 0.24)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.36, 0.2, 0.45), (0, 0.1, -0.05), PANEL, bevel=0.03, inset=0.03)
    for x in (-0.08, 0.08):
        cyl(bm, 0.06, 0.06, 0.03, (x, 0.1, -0.28), "z", 8, BLACK)
        cyl(g, 0.03, 0.03, 0.02, (x, 0.1, -0.29), "z", 6, 1.0)


def p_rocket_m(b):
    # Missile rack: a long box launcher with three tubes in a row.
    deck_mount(b, 1, 2, 0.34)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.62, 0.3, 1.2), (0, 0.15, -0.3), PANEL, bevel=0.05, inset=0.05)
    for x in (-0.19, 0.0, 0.19):
        cyl(bm, 0.08, 0.08, 0.04, (x, 0.15, -0.92), "z", 8, BLACK)
        sphere(g, 0.045, (x, 0.15, -0.88), 1, 1.0, squash=(1, 1, 1.5))
    box(bm, (0.66, 0.06, 0.08), (0, 0.32, -0.6), SEAM)


def p_rocket_l(b):
    # Heavy HE missile: a big launch rail with the missile itself on it.
    deck_mount(b, 2, 2, 0.6)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.8, 0.22, 1.4), (0, 0.11, -0.25), PANEL, bevel=0.06, inset=0.06)
    for x in (-0.36, 0.36):
        box(bm, (0.08, 0.3, 1.3), (x, 0.3, -0.25), SEAM)
    cyl(bm, 0.2, 0.2, 1.1, (0, 0.42, -0.2), "z", 10, DARK)
    cyl(bm, 0.0, 0.2, 0.32, (0, 0.42, -0.91), "z", 10, METAL)   # the nose, tip ahead
    for a in range(4):
        rot = __import__("mathutils").Matrix.Rotation(a * math.pi / 2, 3, "Z")
        box(bm, (0.04, 0.18, 0.22), (0, 0.42, 0.25), SEAM, rot=rot)
    torus(g, 0.205, 0.015, (0, 0.42, -0.6), "z", 10, 3, 1.0)


def p_pd_l(b):
    # Flak: twin short barrels and an ammo drum on a 1x1x2 mount.
    deck_mount(b, 1, 2, 0.3)
    cyl(b["body"], 0.22, 0.22, 0.3, (0, -0.0, 0.6), "x", 12, DARK)
    bm, g = b["barrel"], b["barrel_glow"]
    sphere(bm, 0.24, (0, 0.06, 0), 1, PANEL)
    for x in (-0.09, 0.09):
        tube(bm, 0.05, 0.03, 0.55, (x, 0.08, -0.38), "z", 8, METAL)
    sphere(g, 0.05, (0, 0.2, -0.12), 1, 1.0)


PARTS.update({
    "laser_lite": p_laser_lite, "laser_m": p_laser_m, "laser_l": p_laser_l,
    "cannon_lite": p_cannon_lite, "cannon_m": p_cannon_m, "cannon_l": p_cannon_l,
    "rocket_lite": p_rocket_lite, "rocket_m": p_rocket_m, "rocket_l": p_rocket_l, "pd_l": p_pd_l,
})
FOOTPRINT.update({"laser_m": (1, 1, 2), "laser_l": (2, 1, 2), "cannon_m": (1, 1, 2), "cannon_l": (2, 1, 2),
                  "rocket_m": (1, 1, 2), "rocket_l": (2, 1, 2), "pd_l": (1, 1, 2)})


def _control_room(b, fx, fz):
    """Control room (G 28: cameras, doors, drones, scanners in one room): a low
    armoured block with a ring of camera eyes and a slim sensor mast; a window
    band of monitor light on its front. Distinct from helm (canopy) and bridge."""
    bm, g = b["body"], b["glow"]
    fbase(bm, fx, fz, -0.02)
    box(bm, (fx * 0.7, 0.16, fz * 0.7), (0, 0.06, 0), PANEL, bevel=0.04, inset=0.05)
    box(g, (fx * 0.6, 0.05, 0.02), (0, 0.0, -fz * 0.47 + 0.0), 1.0)          # monitor window band
    n = 4 if fx * fz == 1 else 6
    r = 0.22 * min(fx, fz) + 0.08 * (fx - 1)
    for k in range(n):   # camera eyes around a turntable
        a = k * 2 * math.pi / n
        x, z = math.cos(a) * r, math.sin(a) * r
        cyl(bm, 0.05, 0.05, 0.06, (x, 0.17, z), "y", 8, DARK)
        sphere(g, 0.035, (x, 0.21, z), 1, 1.0)
    cyl(bm, r * 0.5, r * 0.55, 0.06, (0, 0.17, 0), "y", 12, METAL)
    cyl(bm, 0.025, 0.02, 0.42, (0, 0.4, 0), "y", 6, METAL)                    # mast
    for y in (0.34, 0.46):
        box(bm, (0.18, 0.015, 0.015), (0, y, 0), METAL)
    sphere(g, 0.03, (0, 0.62, 0), 1, 1.0)


def p_control(b):
    _control_room(b, 1, 1)


def p_control_l(b):
    _control_room(b, 2, 2)


PARTS.update({"control": p_control, "control_l": p_control_l})
FOOTPRINT.update({"control_l": (2, 1, 2)})

from mathutils import Matrix  # noqa: E402


def p_laser_rapid(b):
    # Rapid laser: a rotary cluster of six thin emitters in a drum, cooling fins.
    gun_base(b, 0.3)
    bm, g = b["barrel"], b["barrel_glow"]
    box(bm, (0.36, 0.22, 0.32), (0, 0.11, 0.08), PANEL, bevel=0.04, inset=0.03)
    cyl(bm, 0.13, 0.13, 0.12, (0, 0.12, -0.13), "z", 12, METAL)
    for k in range(6):
        a = k * math.pi / 3
        x, y = math.cos(a) * 0.075, 0.12 + math.sin(a) * 0.075
        cyl(bm, 0.022, 0.022, 0.42, (x, y, -0.38), "z", 6, METAL)
        cyl(g, 0.016, 0.016, 0.02, (x, y, -0.6), "z", 6, 1.0)
    torus(bm, 0.11, 0.02, (0, 0.12, -0.5), "z", 12, 3, DARK)
    for x in (-0.2, 0.2):
        for z in (0.0, 0.08, 0.16):
            box(bm, (0.04, 0.16, 0.03), (x, 0.11, z), SEAM)


def _teleporter(b, fx, fz):
    # Teleporter: a raised round pad with a glowing ring and four emitter
    # pylons leaning in over it (beam-in focus above the pad).
    bm, g = b["body"], b["glow"]
    fbase(bm, fx, fz, -0.25)
    r = 0.36 * min(fx, fz)
    cyl(bm, r + 0.04, r + 0.06, 0.08, (0, -0.21, 0), "y", 20, METAL)
    cyl(bm, r, r, 0.03, (0, -0.16, 0), "y", 20, DARK)
    torus(g, r * 0.85, 0.022, (0, -0.14, 0), "y", 24, 3, 1.0)
    torus(g, r * 0.5, 0.015, (0, -0.14, 0), "y", 18, 3, 1.0)
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        x, z = math.cos(a) * (r + 0.06), math.sin(a) * (r + 0.06)
        box(bm, (0.08, 0.6, 0.08), (x * 0.93, 0.1, z * 0.93), SEAM,
            rot=Matrix.Rotation(-0.25, 3, Vector((math.sin(a), 0, -math.cos(a)))))
        sphere(g, 0.04, (x * 0.8, 0.4, z * 0.8), 1, 1.0)


def p_teleporter(b):
    _teleporter(b, 1, 1)


def p_teleporter_l(b):
    # 1x1 like the small one (Defs size), but a second focusing ring on top.
    _teleporter(b, 1, 1)
    torus(b["body"], 0.3, 0.03, (0, 0.42, 0), "y", 20, 4, METAL)
    torus(b["glow"], 0.3, 0.012, (0, 0.46, 0), "y", 20, 3, 1.0)


def p_dock_spike(b):
    # Docking spike: a heavy harpoon in a long launch tube on a fixed mount,
    # barbed head out front, coiled tether drum behind. Faces -Z like a gun.
    bm, g = b["body"], b["glow"]
    base(bm, -0.15)
    box(bm, (0.5, 0.3, 0.8), (0, -0.02, 0.0), PANEL, bevel=0.05, inset=0.04)
    tube(bm, 0.14, 0.11, 0.9, (0, 0.13, -0.1), "z", 10, METAL)
    cyl(bm, 0.05, 0.05, 0.5, (0, 0.13, -0.35), "z", 8, DARK)
    cyl(bm, 0.11, 0.0, 0.22, (0, 0.13, -0.66), "z", 8, METAL)            # harpoon head
    for k in range(3):
        a = k * 2 * math.pi / 3
        box(bm, (0.03, 0.12, 0.08), (math.cos(a) * 0.09, 0.13 + math.sin(a) * 0.09, -0.52), DARK)
    cyl(bm, 0.16, 0.16, 0.3, (0, 0.1, 0.36), "x", 12, SEAM)              # tether drum
    for x in (-0.12, 0.0, 0.12):
        torus(bm, 0.165, 0.012, (x, 0.1, 0.36), "x", 12, 3, DARK)
    box(g, (0.04, 0.03, 0.5), (0.2, 0.12, -0.05), 1.0)


def p_strange_seeder(b):
    # 2 x 1 x 2: half a ball of strange matter, near-black shards with white
    # cracks between them, held down by four steel claws.
    bm, g = b["body"], b["glow"]
    fbase(bm, 2, 2, -0.24)
    cyl(bm, 0.86, 0.90, 0.10, (0, -0.20, 0), "y", 24, METAL)
    rnd = random.Random(4)
    ball = bmesh.new()
    bmesh.ops.create_icosphere(ball, subdivisions=2, radius=1.0)
    size = Vector((0.74, 0.66, 0.74))
    for v in ball.verts:
        if v.co.y > 0.05:
            v.co = (v.co + Vector([rnd.uniform(-0.13, 0.13) for _ in range(3)])).normalized() * rnd.uniform(0.95, 1.03)
    at = {v: Vector((v.co.x * size.x, v.co.y * size.y - 0.20, v.co.z * size.z)) for v in ball.verts}
    layer = bm.loops.layers.float_color["Col"]
    new = {v: bm.verts.new(p) for v, p in at.items()}
    for f in ball.faces:                 # whole, or its faces turn inside out
        shade = rnd.uniform(0.002, 0.016)
        for lo in bm.faces.new([new[v] for v in f.verts]).loops:
            lo[layer] = (shade, shade, shade, 1.0)
    bm.normal_update()
    for e in ball.edges:
        a, c = (at[v] for v in e.verts)
        if min(a.y, c.y) < -0.22 or rnd.random() < 0.36:   # not every seam has opened
            continue
        mid, along = (a + c) / 2, (c - a)
        out = (mid - Vector((0, -0.20, 0))).normalized()
        side = along.cross(out).normalized() * rnd.uniform(0.016, 0.030)
        lift = out * 0.012
        q = [a + lift - side, c + lift - side, c + lift + side, a + lift + side]
        if (q[1] - q[0]).cross(q[2] - q[0]).dot(out) < 0:
            q.reverse()
        gf = g.faces.new([g.verts.new(p) for p in q])
        gl = g.loops.layers.float_color["Col"]
        for lo in gf.loops:
            lo[gl] = (1.0, 1.0, 1.0, 1.0)
    ball.free()
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        x, z = math.cos(a), math.sin(a)
        turn = Matrix.Rotation(-a, 3, "Y")
        box(bm, (0.22, 0.44, 0.16), (x * 0.84, -0.04, z * 0.84), PANEL, bevel=0.03, rot=turn)
        box(bm, (0.26, 0.08, 0.10), (x * 0.70, 0.17, z * 0.70), METAL, rot=turn)


ROUND_LEAN = Matrix.Rotation(0.13, 3, "X")       # nose up
ROUND_AT = Vector((0, 0.20, 0.0))                  # its middle in the cradle


def p_strange_launcher(b):
    # 2 x 1 x 3: an open cradle for one big round, no turret and no tubes. A tall
    # blast wall astern, a rail that climbs to a fork at the bow. The round is a
    # model of its own (strange_round): the game shows it only while one is loaded.
    bm = b["body"]
    paint_it = (1.0, 1.0, 1.0, 2.0)                # painted on every side, so the outline holds from afar
    fbase(bm, 2, 3, -0.27)
    box(bm, (1.5, 0.05, 2.5), (0, -0.25, -0.1), DARK)
    for s in (-1, 1):                              # the wall, its wings bent forward
        box(bm, (0.72, 0.86, 0.14), (s * 0.36, 0.14, 1.34), paint_it, bevel=0.03)
        box(bm, (0.14, 0.70, 0.42), (s * 0.80, 0.06, 1.18), paint_it, bevel=0.03, rot=Matrix.Rotation(s * 0.35, 3, "Y"))
        box(bm, (0.14, 0.86, 0.26), (s * 0.66, 0.14, -0.98), paint_it, bevel=0.03, rot=Matrix.Rotation(-s * 0.32, 3, "Z"))   # the fork
        box(bm, (0.09, 0.10, 2.2), ROUND_AT + ROUND_LEAN @ Vector((s * 0.24, -0.34, 0.1)), METAL, rot=ROUND_LEAN)
    for z in (0.85, 0.1, -0.7):
        box(bm, (0.62, 0.30, 0.12), (0, -0.16 + (0.85 - z) * 0.055, z), METAL)


def p_strange_round(b):
    # The strange warhead itself: a swollen near-black head, a slimmer body, four
    # fins; broad white cracks. One mesh, its own light: the shade is the colour.
    g = b["glow"]
    rnd = random.Random(11)
    layer = g.loops.layers.float_color["Col"]
    segs = 9
    rings = [(-1.32, 0.03), (-1.20, 0.22), (-0.95, 0.38), (-0.62, 0.42), (-0.30, 0.32), (0.05, 0.27), (0.45, 0.27), (0.85, 0.27), (1.12, 0.22)]

    def put(p):
        return ROUND_AT + ROUND_LEAN @ Vector(p)

    grid = []
    for k, (z, r) in enumerate(rings):
        row = []
        for a in range(segs):
            t = (a + 0.5 * (k % 2)) * math.tau / segs
            wob = rnd.uniform(-0.05, 0.05) if 0 < k < len(rings) - 1 else 0.0
            row.append(Vector((math.cos(t) * r, math.sin(t) * r, z + wob)))
        grid.append(row)

    def face(pts, shade):
        f = g.faces.new([g.verts.new(put(q)) for q in pts])
        for lo in f.loops:
            lo[layer] = (shade, shade, shade * 1.1, 1.0)

    edges = set()
    for k in range(len(rings) - 1):
        for a in range(segs):
            n = (a + 1) % segs
            lo, hi = (k, a), (k, n)
            up, un = (k + 1, a), (k + 1, n)
            tris = ((lo, hi, up), (hi, un, up)) if k % 2 else ((lo, un, up), (lo, hi, un))
            for t in tris:
                face([grid[i][j] for i, j in t], rnd.uniform(0.006, 0.075))
                for q in range(3):
                    edges.add(tuple(sorted((t[q], t[(q + 1) % 3]))))
    face(grid[-1], 0.01)
    for (e0, e1) in sorted(edges):
        if rnd.random() < 0.70:
            continue
        p0, p1 = grid[e0[0]][e0[1]], grid[e1[0]][e1[1]]
        mid = (p0 + p1) / 2
        out = Vector((mid.x, mid.y, 0)).normalized()
        side = (p1 - p0).cross(out).normalized() * rnd.uniform(0.018, 0.032)
        lift = out * 0.014
        face([p0 + lift - side, p1 + lift - side, p1 + lift + side, p0 + lift + side], 1.0)
    for a in range(4):                             # fins, a white seam along each edge
        t = a * math.pi / 2 + math.pi / 4
        o = Vector((math.cos(t), math.sin(t), 0))
        fin = [o * 0.22 + Vector((0, 0, 0.62)), o * 0.52 + Vector((0, 0, 1.02)), o * 0.52 + Vector((0, 0, 1.24)), o * 0.20 + Vector((0, 0, 1.12))]
        face(fin, 0.015)
        face([fin[0], fin[1], fin[1] + Vector((0, 0, 0.07)), fin[0] + Vector((0, 0, 0.07))], 1.0)


FOOTPRINT["strange_seeder"] = (2, 1, 2)
FOOTPRINT["strange_launcher"] = FOOTPRINT["strange_round"] = (2, 1, 3)
PARTS.update({"strange_seeder": p_strange_seeder, "strange_launcher": p_strange_launcher, "strange_round": p_strange_round})
PARTS.update({"laser_rapid": p_laser_rapid, "teleporter": p_teleporter, "teleporter_l": p_teleporter_l,
              "dock_spike": p_dock_spike})


# --- multi-cell rooms (builder-3d sizes, 2026-12-09): one model spans the footprint ----
# fx x fz cells, centred on the origin; facing parts point -Z (shield) / +Z (nozzle).
from mathutils import Matrix  # noqa: E402


def _reactor_n(b, n):
    """n x n reactor room: a heavy cage around a tall glowing core, coolant
    rings, conduits running out to the corners, a hazard-ringed deck."""
    bm, g = b["body"], b["glow"]
    w = n - 0.06
    box(bm, (w, 0.16, w), (0, -0.39, 0), PANEL, bevel=0.04, inset=0.08)
    box(bm, (w * 0.86, 0.12, w * 0.86), (0, 0.41, 0), PANEL, bevel=0.04, inset=0.08)
    r = 0.24 * n
    c = 0.5 * n - 0.2
    for x in (-c, c):
        for z in (-c, c):
            box(bm, (0.2, 0.7, 0.2), (x, 0, z), SEAM, bevel=0.03)
            # conduit from the post to the core
            box(bm, (abs(x) - r, 0.08, 0.1), (x / 2 + (r / 2 if x < 0 else -r / 2), -0.22, z * 0.0 + (0.12 if z > 0 else -0.12)), DARK)
    cyl(g, r * 0.75, r * 0.75, 0.72, (0, 0.02, 0), "y", 16, 1.0)
    for y in (-0.2, 0.02, 0.24):
        torus(bm, r, 0.05 + 0.01 * n, (0, y, 0), "y", 18, 4, METAL)
    for k in range(8):   # vertical cooling fins around the core
        a = k * math.pi / 4
        box(bm, (0.05, 0.6, 0.18), (math.cos(a) * (r + 0.12), 0.02, math.sin(a) * (r + 0.12)), SEAM,
            rot=Matrix.Rotation(-a, 3, "Y"))
    cyl(bm, r * 0.5, r * 0.5, 0.06, (0, 0.48, 0), "y", 12, DARK)
    sphere(g, r * 0.25, (0, 0.5, 0), 1, 1.0)
    # hazard ring (dark/light segments) on the deck around the core
    for k in range(12):
        a = k * math.pi / 6
        box(bm, (0.16 * n, 0.02, 0.08), (math.cos(a) * (r + 0.3), -0.3, math.sin(a) * (r + 0.3)),
            0.9 if k % 2 else BLACK, rot=Matrix.Rotation(-a + math.pi / 2, 3, "Y"))


def p_reactor2(b):
    _reactor_n(b, 2)


def p_reactor3(b):
    _reactor_n(b, 3)


def _thruster_long(b, fx, fz):
    """Engine room fx x fz: a long housing with ribs, fuel lines, and one big
    bell (or two for fx 2) at the +Z end."""
    bm, g = b["body"], b["glow"]
    L = fz - 0.06
    box(bm, (fx - 0.06, 0.9, L - 0.25), (0, 0, -0.12), PANEL, bevel=0.05, inset=0.07)
    for k in range(int(fz * 2)):
        z = -fz / 2 + 0.35 + k * 0.5
        if z > fz / 2 - 0.4:
            break
        box(bm, (fx - 0.02, 0.96, 0.08), (0, 0, z), SEAM)
    xs = [0.0] if fx == 1 else [-0.48, 0.48]
    rb = 0.42 if fx == 1 else 0.46
    for x in xs:
        z0 = fz / 2 - 0.3
        cyl(bm, rb * 0.55, rb, 0.55, (x, 0, z0 + 0.22), "z", 14, METAL, cap1=False, cap2=False)
        v = cyl(bm, rb * 0.48, rb * 0.9, 0.54, (x, 0, z0 + 0.23), "z", 14, BLACK, cap1=False, cap2=False)
        bmesh.ops.reverse_faces(bm, faces=list({f for vv in v for f in vv.link_faces}))
        ring(bm, rb, rb * 0.9, (x, 0, z0 + 0.5), (0, 0, 1), 14, SEAM)
        cyl(g, rb * 0.48, rb * 0.48, 0.02, (x, 0, z0 - 0.04), "z", 14, 1.0)
        # gimbal ring and actuators
        torus(bm, rb * 0.62, 0.04, (x, 0, z0 - 0.02), "z", 14, 4, DARK)
        for sx in (-1, 1):
            box(bm, (0.06, 0.06, 0.4), (x + sx * rb * 0.7, 0.0, z0 - 0.1), METAL)
    # fuel lines along the top
    for x in ((-0.25, 0.25) if fx == 1 else (-0.7, -0.25, 0.25, 0.7)):
        cyl(bm, 0.05, 0.05, L - 0.6, (x, 0.47, -0.25), "z", 6, DARK)
    box(g, (0.1, 0.03, L * 0.5), (0, 0.46, -0.3), 1.0)


def p_thruster12(b):
    _thruster_long(b, 1, 2)


def p_thruster22(b):
    _thruster_long(b, 2, 2)


def _shield_room(b, fx, fz):
    """Shield generator room: projector dome over a ring of capacitor banks,
    emitter dish on the covered side (-Z)."""
    bm, g = b["body"], b["glow"]
    fbase(bm, fx, fz, -0.12)
    r = 0.36 * min(fx, fz) + 0.08 * (fz - 1)
    zc = 0.1 * fz
    sphere(bm, r, (0, -0.12, zc), 2, DARK, squash=(1, 0.85, 1), hemi=True)
    torus(g, r * 1.02, 0.03, (0, -0.08, zc), "y", 20, 4, 1.0)
    torus(g, r * 0.66, 0.025, (0, -0.12 + r * 0.55, zc), "y", 18, 4, 1.0)
    sphere(g, 0.08, (0, -0.12 + r * 0.85, zc), 1, 1.0)
    for k in range(6):   # capacitor cans around the dome
        a = k * math.pi / 3 + 0.3
        rr = r + 0.14
        cyl(bm, 0.07, 0.07, 0.32, (max(-fx / 2 + 0.12, min(fx / 2 - 0.12, math.cos(a) * rr)), -0.08, min(fz / 2 - 0.12, zc + math.sin(a) * rr)), "y", 8, METAL, cap_shade=SEAM)
    # emitter dish at the front end
    zf = -fz / 2 + 0.12
    cyl(bm, 0.32 * fx, 0.24 * fx, 0.16, (0, -0.15, zf), "z", 14, METAL, cap1=False)
    box(g, (0.4 * fx, 0.05, 0.05), (0, -0.15, zf - 0.08), 1.0)
    box(bm, (0.14, 0.14, fz * 0.5), (0, -0.25, zf + fz * 0.25), SEAM)   # feed to the dish


def p_shield12(b):
    _shield_room(b, 1, 2)


def p_shield22(b):
    _shield_room(b, 2, 2)


def p_clone12(b):
    # Clone bay: two glowing vats in a row on a service deck, a control desk between.
    bm, g = b["body"], b["glow"]
    fbase(bm, 1, 2, -0.3)
    for z in (-0.5, 0.5):
        torus(bm, 0.3, 0.05, (0, 0.38, z), "y", 12, 4, PANEL)
        cyl(bm, 0.34, 0.34, 0.08, (0, -0.24, z), "y", 12, METAL)
        for i in range(3):
            a = i * 2 * math.pi / 3 + 0.5
            box(bm, (0.1, 0.62, 0.1), (math.cos(a) * 0.32, 0.07, z + math.sin(a) * 0.32), SEAM)
        cyl(g, 0.24, 0.24, 0.56, (0, 0.06, z), "y", 12, 0.8)
        sphere(bm, 0.09, (0, 0.08, z), 1, DARK, squash=(0.8, 1.7, 0.8))
    box(bm, (0.5, 0.14, 0.12), (0, -0.16, 0), DARK)


def p_medbay22(b):
    # Medbay: two recovery capsules side by side, a scanner arch over each, a med console.
    bm, g = b["body"], b["glow"]
    fbase(bm, 2, 2, -0.16)
    for x in (-0.5, 0.5):
        cyl(bm, 0.28, 0.28, 1.3, (x, 0.06, 0.1), "z", 6, PANEL)
        box(g, (0.14, 0.05, 1.0), (x, 0.34, 0.1), 1.0)
        for z in (-0.35, 0.1, 0.55):
            torus(bm, 0.29, 0.025, (x, 0.06, z), "z", 6, 3, SEAM)
        # arch
        box(bm, (0.08, 0.6, 0.1), (x - 0.36, 0.15, -0.2), METAL)
        box(bm, (0.08, 0.6, 0.1), (x + 0.36, 0.15, -0.2), METAL)
        box(bm, (0.8, 0.08, 0.1), (x, 0.45, -0.2), METAL)
        box(g, (0.6, 0.03, 0.04), (x, 0.41, -0.2), 1.0)
    box(bm, (0.9, 0.36, 0.22), (0, -0.1, -0.82), DARK, bevel=0.03)
    box(g, (0.6, 0.12, 0.02), (0, 0.0, -0.94), 1.0)
    # medical cross plate (neutral light tile with a dark cross)
    box(bm, (0.4, 0.02, 0.4), (0, -0.29, 0.75), 0.95)
    box(bm, (0.3, 0.03, 0.08), (0, -0.28, 0.75), BLACK)
    box(bm, (0.08, 0.03, 0.3), (0, -0.28, 0.75), BLACK)


def p_pod12(b):
    # Boarding pod bay: a launch rail along Z with the capsule lying on it, nose -Z.
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.18, 1.94), (0, -0.38, 0), PANEL, bevel=0.03, inset=0.05)
    for x in (-0.38, 0.38):
        box(bm, (0.1, 0.12, 1.8), (x, -0.24, 0), SEAM)
        for z in (-0.8, 0.0, 0.8):
            box(bm, (0.1, 0.7, 0.1), (x, 0.05, z), SEAM)
    box(bm, (0.86, 0.06, 0.1), (0, 0.4, -0.8), SEAM)
    box(bm, (0.86, 0.06, 0.1), (0, 0.4, 0.8), SEAM)
    cyl(bm, 0.22, 0.22, 0.9, (0, -0.02, 0.15), "z", 8, DARK)
    cyl(bm, 0.0, 0.22, 0.4, (0, -0.02, -0.5), "z", 8, METAL)
    cyl(bm, 0.24, 0.18, 0.12, (0, -0.02, 0.66), "z", 8, METAL)
    torus(g, 0.23, 0.02, (0, -0.02, 0.2), "z", 8, 3, 1.0)
    for z in (-0.6, -0.2, 0.2, 0.6):
        box(g, (0.05, 0.03, 0.05), (0.38, -0.16, z), 1.0)


def p_deep_scanner12(b):
    # Deep scanner array: a big dish on a mast at one end, sensor masts at the other.
    bm, g = b["body"], b["glow"]
    fbase(bm, 1, 2, -0.2)
    cyl(bm, 0.06, 0.05, 0.5, (0, 0.0, -0.45), "y", 8, METAL)
    cyl(bm, 0.42, 0.08, 0.16, (0, 0.32, -0.45), "y", 16, PANEL, cap1=False)
    sphere(g, 0.06, (0, 0.42, -0.45), 1, 1.0)
    torus(bm, 0.42, 0.02, (0, 0.4, -0.45), "y", 16, 3, SEAM)
    for i, (x, z, h) in enumerate(((-0.25, 0.25, 0.5), (0.25, 0.4, 0.42), (0.0, 0.7, 0.62))):
        cyl(bm, 0.04, 0.03, h, (x, -0.2 + h / 2, z), "y", 6, METAL)
        sphere(g, 0.065, (x, -0.2 + h, z), 1, 1.0)
        torus(bm, 0.09, 0.015, (x, -0.2 + h * 0.6, z), "y", 8, 3, SEAM)


PARTS.update({"reactor": p_reactor2, "reactor_l": p_reactor3, "thruster": p_thruster12, "thruster_l": p_thruster22,
              "shield": p_shield12, "shield_l": p_shield22, "clone": p_clone12, "medbay": p_medbay22,
              "pod": p_pod12, "deep_scanner": p_deep_scanner12})
FOOTPRINT.update({"reactor": (2, 1, 2), "reactor_l": (3, 1, 3), "thruster": (1, 1, 2), "thruster_l": (2, 1, 2),
                  "shield": (1, 1, 2), "shield_l": (2, 1, 2), "clone": (1, 1, 2), "medbay": (2, 1, 2),
                  "pod": (1, 1, 2), "deep_scanner": (1, 1, 2)})
def p_collector(b):
    # Collector: four tractor emitters (one per beam) on a ring around a short
    # mast, with a wide glowing pull-ring: reads as "pull", not as a gun.
    bm, g = b["body"], b["glow"]
    base(bm, -0.18)
    cyl(bm, 0.12, 0.09, 0.36, (0, -0.0, 0), "y", 10, METAL)
    torus(bm, 0.32, 0.05, (0, 0.2, 0), "y", 20, 4, PANEL)
    torus(g, 0.32, 0.018, (0, 0.255, 0), "y", 20, 3, 1.0)
    for k in range(4):
        a = k * math.pi / 2 + math.pi / 4
        x, z = math.cos(a) * 0.32, math.sin(a) * 0.32
        cyl(bm, 0.07, 0.1, 0.12, (x, 0.3, z), "y", 8, SEAM)
        cyl(bm, 0.1, 0.06, 0.05, (x, 0.385, z), "y", 8, DARK, cap2=False)
        sphere(g, 0.045, (x, 0.38, z), 1, 1.0)
    sphere(g, 0.07, (0, 0.24, 0), 1, 1.0)


PARTS.update({"collector": p_collector})


# --- wrecks ------------------------------------------------------------------------

def make_wreck(src, name, seed, fp=(1, 1, 1)):
    """Charred stub: the part with a crater blown into it, slumped onto its
    deck, never leaving its footprint."""
    rnd = random.Random(seed)
    ob = src.copy()
    ob.data = src.data.copy()
    ob.name = name
    bpy.context.scene.collection.objects.link(ob)
    # Blender axes: x = x, y = -z (Godot), z = up.
    hx, hy, hz = fp[0] / 2 - 0.03, fp[2] / 2 - 0.03, fp[1] / 2 - 0.03
    k = min(fp)
    # Craters: vertices inside a bite sphere are pushed onto its surface
    # (robust on open meshes, unlike booleans). Big parts get several.
    for _ in range(max(1, (fp[0] * fp[2]) // 2)):
        a = rnd.uniform(0, 6.28)
        c = Vector((rnd.uniform(-hx, hx) * 0.7 + math.cos(a) * 0.3, rnd.uniform(-hy, hy) * 0.7 + math.sin(a) * 0.3,
                    hz - fp[1] + 0.5 + rnd.uniform(0.35, 0.55)))
        r = rnd.uniform(0.5, 0.62) * k
        for v in ob.data.vertices:
            d = v.co - c
            if d.length < r:
                v.co = c + d.normalized() * r if d.length > 1e-4 else c - Vector((0, 0, r))
    me = ob.data
    for v in me.vertices:  # crumple and slump onto the deck
        v.co.z = (v.co.z + hz) * 0.8 - hz
        v.co += Vector((rnd.uniform(-0.03, 0.03) for _ in range(3)))
        v.co = Vector((max(-hx, min(hx, v.co.x)), max(-hy, min(hy, v.co.y)), max(-hz, min(hz, v.co.z))))
    col = me.color_attributes.get("Col")
    if col:
        for d in col.data:
            c = d.color
            k2 = 0.35 * c[0]
            d.color = (k2, k2, k2, 1.0)
    for p in me.polygons:
        p.use_smooth = False
    return ob


def weather(bm, seed, fp):
    """Bake wear into the shading: each panel a little different, grime toward
    the underside, edges a touch lighter. Keeps the grey mask grey."""
    rnd = random.Random(seed)
    layer = bm.loops.layers.float_color["Col"]
    hy = fp[1] / 2
    for f in bm.faces:
        c = f.calc_center_median()
        under = max(0.0, min(1.0, (-c.y + hy * 0.3) / (hy * 1.3)))   # Godot axes: y up
        k = rnd.uniform(0.88, 1.03) * (1.0 - 0.18 * under)
        if f.normal.y < -0.5:
            k *= 0.8
        for l in f.loops:
            col = l[layer]
            l[layer] = (col[0] * k, col[1] * k, col[2] * k, 1.0)


def p_cloak(b):
    """Cloak generator, 2x1x2: five dark mirror blades across the part, tall and
    broad astern, low and narrow towards the bow: the ship's own fading, as its
    sign on the floor shows it. Dark glass, a thin lamp along each top edge."""
    bm, g = b["body"], b["glow"]
    box(bm, (1.94, 0.3, 1.94), (0, -0.33, 0), PANEL, bevel=0.035, inset=0.08)
    box(bm, (1.6, 0.05, 1.76), (0, -0.165, 0), DARK)
    for i, z in enumerate((0.72, 0.36, 0.01, -0.33, -0.66)):
        k = 1.0 - i * 0.17
        wide, tall = 1.8 * k, 0.98 * k
        lean = Matrix.Rotation(-0.3, 3, "X")
        foot = Vector((0, -0.16, z))
        for s in (-1, 0, 1):          # three panes: the outer two bent towards the bow
            turn = Matrix.Rotation(-s * 0.42, 3, "Y")
            mid = Vector((s * wide * 0.32, tall * 0.5, -abs(s) * wide * 0.055))
            box(bm, (wide * 0.35, tall, 0.045), foot + lean @ mid, BLACK, rot=lean @ turn)
            top = Vector((s * wide * 0.32, tall + 0.03, -abs(s) * wide * 0.055))
            box(g, (wide * 0.35, 0.085 - i * 0.008, 0.09), foot + lean @ top, 1.0 - 0.1 * i, rot=lean @ turn)   # the shade is the lamp's number (cloak_lamps.gdshader)
            if i == 0:                # a broad band on the back, for whoever hunts it from astern:
                back = Vector((mid.x, tall * 0.58, mid.z + 0.035))   # the last lamp's number, so lit = ready
                box(g, (wide * 0.34, 0.62, 0.03), foot + lean @ back, 0.6, rot=lean @ turn)
    for s in (-1, 1):                 # the rails that carry them
        box(bm, (0.1, 0.16, 1.8), (s * 0.88, -0.12, 0), METAL)


PARTS["cloak"] = p_cloak
FOOTPRINT["cloak"] = (2, 1, 2)


# --- parts that were plain grey boxes (vision 25 Dec): each told by outline alone -----

STEEL = 0.7      # bare metal that never takes the team's paint (split_paint: 0.72 and up does)


def saddle(bm, fx, fz, top=-0.3):
    fbase(bm, fx, fz, top)


def capsule(bm, r, length, center, axis="y", segs=10, shade=STEEL, nose=0.5):
    """Bottle: a cylinder with domed ends (nose = height of a dome over r)."""
    c, d = Vector(center), {"x": Vector((1, 0, 0)), "y": Vector((0, 1, 0)), "z": Vector((0, 0, 1))}[axis]
    cyl(bm, r, r, length, c, axis, segs, shade)
    for s in (-1, 1):
        h = r * nose
        a, b2 = (r * 0.55, r) if s < 0 else (r, r * 0.55)
        cyl(bm, a, b2, h, c + d * s * (length / 2 + h / 2), axis, segs, shade)


def pipe(bm, pts, r, segs=6, shade=STEEL):
    """Straight pieces of pipe from point to point, a ball at every bend."""
    for a, b2 in zip(pts, pts[1:]):
        a, b2 = Vector(a), Vector(b2)
        cyl(bm, r, r, (b2 - a).length, (a + b2) / 2, tuple(b2 - a), segs, shade)
    for q in pts[1:-1]:
        sphere(bm, r * 1.05, q, 1, shade)


def funnel(bm, c, r0, r1, y0, y1, shade, inside=False):
    """Four slanting walls round c (x, z), half as wide as r0 below and r1 above."""
    def loop(r, y):
        return [bm.verts.new((c[0] + sx * r, y, c[1] + sz * r)) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    lo, hi = loop(r0, y0), loop(r1, y1)
    faces = [bm.faces.new((hi[k], hi[(k + 1) % 4], lo[(k + 1) % 4], lo[k])) for k in range(4)]
    if inside:                                           # seen from within, with a floor
        bmesh.ops.reverse_faces(bm, faces=faces)
        faces.append(bm.faces.new(list(reversed(lo))))
    paint(bm, faces, shade)


def p_o2(b):
    """Oxygen generator: a ship's air cowl, a bent pipe with a wide horn that
    looks ahead over the deck, and the bottle it fills."""
    bm, g = b["body"], b["glow"]
    base(bm, -0.1)
    pipe(bm, [(0.12, -0.12, 0.26), (0.12, 0.34, 0.26), (0.12, 0.36, 0.05)], 0.16, 10)
    cyl(bm, 0.34, 0.16, 0.42, (0.12, 0.34, -0.17), "z", 12, STEEL, cap1=False, cap2=False)
    v = cyl(bm, 0.3, 0.12, 0.42, (0.12, 0.34, -0.17), "z", 12, BLACK, cap1=False)
    bmesh.ops.reverse_faces(bm, faces=list({f for x in v for f in x.link_faces}))
    ring(bm, 0.34, 0.3, (0.12, 0.34, -0.38), (0, 0, -1), 12, SEAM)
    for k in range(3):                                  # the fan's blades in the horn
        box(g, (0.42, 0.06, 0.02), (0.12, 0.34, -0.24), 1.0, rot=Matrix.Rotation(k * math.pi / 3, 3, "Z"))
    capsule(bm, 0.12, 0.34, (-0.33, 0.14, 0.2), "y", 8)
    pipe(bm, [(-0.33, 0.36, 0.2), (-0.33, 0.46, 0.2), (0.0, 0.46, 0.26)], 0.035)
    torus(g, 0.125, 0.022, (-0.33, 0.14, 0.2), "y", 8, 3, 1.0)


def p_extinguisher(b):
    """Fire extinguisher: one big bottle upright, lever on top, the hose in a
    loop beside it."""
    bm, g = b["body"], b["glow"]
    base(bm, -0.1)
    capsule(bm, 0.22, 0.4, (-0.06, 0.17, 0.02), "y", 12, 0.71, 0.6)
    cyl(bm, 0.06, 0.06, 0.1, (-0.06, 0.55, 0.02), "y", 8, DARK)
    box(bm, (0.12, 0.05, 0.46), (-0.06, 0.63, -0.08), DARK, rot=Matrix.Rotation(-0.25, 3, "X"))    # lever
    cyl(bm, 0.235, 0.235, 0.05, (-0.06, 0.3, 0.02), "y", 12, DARK)
    pipe(bm, [(0.0, 0.54, 0.02), (0.28, 0.54, 0.02), (0.4, 0.4, 0.02), (0.4, 0.08, 0.02), (0.34, 0.0, -0.12)], 0.045)
    cyl(bm, 0.05, 0.11, 0.22, (0.32, 0.0, -0.28), "-z", 8, DARK)                                  # horn of the hose
    torus(g, 0.225, 0.028, (-0.06, 0.1, 0.02), "y", 12, 3, 1.0)


def p_hatch(b):
    """Outer hatch: a wide lit ring on four posts over a round well, seen from
    above and from afar; its door with a wheel at -Z, where people come out."""
    bm, g = b["body"], b["glow"]
    base(bm, -0.3)
    cyl(bm, 0.4, 0.3, 0.42, (0, -0.1, 0.02), "y", 12, STEEL, cap_shade=BLACK)      # the well, dark inside
    torus(bm, 0.4, 0.055, (0, 0.55, 0), "y", 16, 4, STEEL)
    torus(g, 0.4, 0.045, (0, 0.6, 0), "y", 16, 4, 1.0)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        x, z = math.cos(a) * 0.4, math.sin(a) * 0.4
        cyl(bm, 0.04, 0.04, 0.85, (x, 0.13, z), "y", 5, STEEL)
    cyl(bm, 0.2, 0.2, 0.08, (0, -0.02, -0.4), "z", 10, DARK)                 # the door and its wheel
    torus(bm, 0.14, 0.03, (0, -0.02, -0.455), "z", 8, 4, STEEL)


BOOST_Y = 0.12   # how high the bells lie; Art.make_part puts the flame there


def _bell(bm, g, z0, z1, r0, r1, segs=14):
    """A wide bell, open to +Z, lit deep inside."""
    y, d, m = BOOST_Y, z1 - z0, (z0 + z1) / 2
    cyl(bm, r0, r1, d, (0, y, m), "z", segs, STEEL, cap1=False, cap2=False)
    v = cyl(bm, r0 * 0.85, r1 * 0.93, d * 0.98, (0, y, m), "z", segs, BLACK, cap1=False, cap2=False)
    bmesh.ops.reverse_faces(bm, faces=list({f for q in v for f in q.link_faces}))
    ring(bm, r1, r1 * 0.93, (0, y, z1), (0, 0, 1), segs, SEAM)
    cyl(g, r0 * 0.9, r0 * 0.9, 0.02, (0, y, z0 + 0.03), "z", segs, 1.0)


def p_booster_s(b):
    """Small booster: a stubby drum with a flat cap and a bell far wider than
    itself, hanging free astern. Blunt ahead: no missile."""
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.3, 0.46), (0, -0.32, -0.24), PANEL, bevel=0.035, inset=0.06)
    cyl(bm, 0.24, 0.24, 0.4, (0, BOOST_Y, -0.24), "z", 10, STEEL)
    cyl(bm, 0.2, 0.2, 0.05, (0, BOOST_Y, -0.45), "z", 10, DARK)
    for z in (-0.36, -0.14):
        cyl(bm, 0.28, 0.28, 0.06, (0, BOOST_Y, z), "z", 10, DARK)
    _bell(bm, g, -0.04, 0.49, 0.13, 0.46)


def p_booster(b):
    """Booster, 1x1x2: two fat drums with flat caps feed one huge bell astern."""
    bm, g = b["body"], b["glow"]
    box(bm, (0.94, 0.3, 1.2), (0, -0.32, -0.37), PANEL, bevel=0.035, inset=0.06)
    for x in (-0.235, 0.235):
        cyl(bm, 0.225, 0.225, 0.86, (x, BOOST_Y, -0.5), "z", 10, STEEL)
        cyl(bm, 0.17, 0.17, 0.05, (x, BOOST_Y, -0.95), "z", 10, DARK)
        cyl(bm, 0.225, 0.1, 0.16, (x * 0.9, BOOST_Y, 0.0), "z", 10, SEAM)
    for z in (-0.78, -0.24):
        box(bm, (0.94, 0.5, 0.09), (0, BOOST_Y, z), DARK, bevel=0.1)
    cyl(bm, 0.2, 0.2, 0.2, (0, BOOST_Y, 0.12), "z", 10, DARK)
    _bell(bm, g, 0.2, 0.99, 0.17, 0.485)


def p_hook(b):
    """Harpoon, 1x1x2: a wide anchor out ahead, two arms swept back with barbs
    and a third one up, on its line from a winch drum astern. A hook, no
    barrel: anchor and line turn to aim. The pad stops short, so the anchor
    stands free."""
    bm = b["body"]
    box(bm, (0.94, 0.3, 0.7), (0, -0.32, 0.62), PANEL, bevel=0.035, inset=0.06)
    for x in (-0.36, 0.36):                              # the winch
        box(bm, (0.08, 0.4, 0.4), (x, -0.02, 0.7), STEEL)
        cyl(bm, 0.27, 0.27, 0.05, (x * 0.8, 0.14, 0.7), "x", 12, SEAM)
    cyl(bm, 0.17, 0.17, 0.6, (0, 0.14, 0.7), "x", 10, DARK)
    box(bm, (0.14, 0.5, 0.14), (0, 0.0, 0.36), STEEL)      # the post it rests on
    k, g = b["barrel"], b["barrel_glow"]
    y = 0.3
    cyl(k, 0.06, 0.06, 1.7, (0, y, -0.25), "z", 6, STEEL)                     # line and shaft
    sphere(k, 0.13, (0, y, -1.08), 1, STEEL)
    for a in (math.pi / 2, -math.pi / 2, 0.0):
        r = Matrix.Rotation(a, 3, "Z")
        q = [(0.0, 0.0, -1.1), (0.0, 0.27, -1.0), (0.0, 0.43, -0.74), (0.0, 0.47, -0.36)]
        if a == 0.0:
            q = [(0.0, v[1] * 0.8, v[2]) for v in q]
        q = [Vector((0, y, 0)) + r @ Vector(v) for v in q]
        for u, v in zip(q[:3], q[1:3]):
            cyl(k, 0.075, 0.07, (v - u).length + 0.05, (u + v) / 2, tuple(v - u), 6, STEEL)
        cyl(k, 0.13, 0.01, (q[3] - q[2]).length, (q[2] + q[3]) / 2, tuple(q[3] - q[2]), 4, STEEL)     # the barb
    torus(g, 0.11, 0.03, (0, y, -0.75), "z", 10, 3, 1.0)


def _drone(bm, g, at, r):
    c = Vector(at)
    sphere(bm, r, c, 1, STEEL, squash=(1, 0.7, 1))
    sphere(g, r * 0.32, c + Vector((0, 0, -r * 0.92)), 1, 1.0)


def p_drones_guard(b):
    """Guard drones, 2x1x2: a cage of hoops over the bay, under it two round
    drones, each with two barrels that look out ahead."""
    bm, g = b["body"], b["glow"]
    saddle(bm, 2, 2, -0.2)
    n = 6
    for z in (-0.72, 0.0, 0.72):                         # a shield over what lies behind
        q = [(math.cos(math.pi * k / n) * 0.88, -0.2 + math.sin(math.pi * k / n) * 0.86, z) for k in range(n + 1)]
        for a, b2 in zip(q, q[1:]):
            a, b2 = Vector(a), Vector(b2)
            cyl(bm, 0.055, 0.055, (b2 - a).length + 0.04, (a + b2) / 2, tuple(b2 - a), 5, STEEL)
    box(bm, (0.1, 0.06, 1.56), (0, 0.66, 0), STEEL)
    for x in (-0.38, 0.38):
        _drone(bm, g, (x, 0.08, 0.05), 0.26)
        for dx in (-0.13, 0.13):
            cyl(bm, 0.045, 0.045, 0.56, (x + dx, 0.08, -0.36), "z", 6, DARK)
        torus(g, 0.31, 0.022, (x, -0.17, 0.05), "y", 12, 3, 1.0)


def p_drones_fight(b):
    """Fight drones, 2x1x2: a launching ramp that rises to the bow, two broad
    darts on it."""
    bm, g = b["body"], b["glow"]
    saddle(bm, 2, 2, -0.24)
    tilt = Matrix.Rotation(0.17, 3, "X")
    for x in (-0.48, 0.48):
        for dx in (-0.13, 0.13):
            box(bm, (0.06, 0.08, 1.9), (x + dx, 0.3, 0), STEEL, rot=tilt)
        c = Vector((x, 0.38, 0.0))
        ft, fb, _ = prism(bm, [(0.0, -0.62), (0.4, 0.5), (0.0, 0.26), (-0.4, 0.5)], 0.0, 0.1, STEEL, SEAM)
        for w in list(ft.verts) + list(fb.verts):
            w.co = c + tilt @ w.co
        box(bm, (0.1, 0.16, 0.6), c + tilt @ Vector((0, 0.14, 0.0)), DARK, rot=tilt)
        for dx in (-0.24, 0.24):                         # tail fins
            box(bm, (0.05, 0.3, 0.26), c + tilt @ Vector((dx, 0.2, 0.32)), STEEL, rot=tilt)
        box(g, (0.16, 0.07, 0.04), c + tilt @ Vector((0, 0.09, 0.28)), 1.0, rot=tilt)
    for x in (-0.9, 0.9):                                # the props that hold the ramp up
        box(bm, (0.12, 0.62, 0.12), (x, 0.06, -0.78), STEEL)
        box(bm, (0.12, 0.4, 0.12), (x, -0.05, 0.78), STEEL)
    for z, y in ((-0.78, 0.37), (0.78, 0.12)):
        box(bm, (1.9, 0.1, 0.12), (0, y, z), STEEL)


def p_drones_watch(b):
    """Watch drone, 2x1x2: one drone with a big eye on its perch, four rotors
    spread wide round it."""
    bm, g = b["body"], b["glow"]
    saddle(bm, 2, 2, -0.2)
    cyl(bm, 0.46, 0.26, 0.16, (0, -0.1, 0), "y", 10, STEEL)
    cyl(bm, 0.08, 0.08, 0.3, (0, 0.06, 0), "y", 8, DARK)
    _drone(bm, g, (0, 0.38, 0), 0.3)
    sphere(g, 0.15, (0, 0.38, -0.24), 1, 1.0)
    for k in range(4):
        a = math.pi / 4 + k * math.pi / 2
        x, z = math.cos(a), math.sin(a)
        cyl(bm, 0.05, 0.05, 0.72, (x * 0.54, 0.44, z * 0.54), (x, 0.12, z), 6, STEEL)
        cyl(bm, 0.27, 0.27, 0.04, (x * 0.9, 0.54, z * 0.9), "y", 10, STEEL)
        torus(g, 0.27, 0.022, (x * 0.9, 0.56, z * 0.9), "y", 10, 3, 1.0)


def p_fabricator(b):
    """Fabricator, 2x1x2: astern a hopper that swallows the raw matter, ahead a
    press in a portal over the table where the finished plates come out."""
    bm, g = b["body"], b["glow"]
    saddle(bm, 2, 2, -0.2)
    funnel(bm, (0, 0.46), 0.26, 0.5, -0.2, 0.64, STEEL)
    funnel(bm, (0, 0.46), 0.18, 0.44, -0.05, 0.64, BLACK, inside=True)
    for s in (-1, 1):                                    # its rim
        box(bm, (1.04, 0.06, 0.08), (0, 0.65, 0.46 + s * 0.47), SEAM)
        box(bm, (0.08, 0.06, 1.0), (s * 0.47, 0.65, 0.46), SEAM)
    for x in (-0.8, 0.8):
        box(bm, (0.18, 0.8, 0.24), (x, 0.18, -0.42), STEEL)
    box(bm, (1.78, 0.18, 0.3), (0, 0.6, -0.42), PANEL)
    cyl(bm, 0.14, 0.14, 0.3, (0, 0.38, -0.42), "y", 8, DARK)
    box(bm, (0.9, 0.14, 0.4), (0, 0.2, -0.42), STEEL)
    box(g, (0.88, 0.04, 0.38), (0, 0.11, -0.42), 1.0)
    box(bm, (1.0, 0.08, 1.0), (0, -0.16, -0.46), DARK)                      # the table
    for k in range(3):
        box(bm, (0.7, 0.05, 0.22), (0, -0.1 + k * 0.055, -0.82), STEEL)      # finished plates


def p_lookout(b):
    """The Outpost's Lookout, 2x1x2: a tall mast on three legs with a wide crossbar
    that ends in two big round eyes. A T from every side, no barrel, no dish.
    The head is the barrel mesh, so it can look around."""
    bm, g, h, hg = b["body"], b["glow"], b["barrel"], b["barrel_glow"]
    saddle(bm, 2, 2, -0.3)
    for k in range(3):                                   # legs
        a = math.pi / 2 + k * math.tau / 3
        foot = (math.cos(a) * 0.76, -0.28, math.sin(a) * 0.76)
        pipe(bm, [foot, (0, 1.5, 0)], 0.085, 6, STEEL)
        cyl(bm, 0.17, 0.2, 0.1, foot, "y", 8, DARK)
    cyl(bm, 0.12, 0.17, 2.8, (0, 1.1, 0), "y", 8, STEEL)                  # the mast
    for y in (0.7, 1.5):
        cyl(bm, 0.25, 0.25, 0.1, (0, y, 0), "y", 8, DARK)
    cyl(bm, 0.3, 0.3, 0.14, (0, 2.52, 0), "y", 10, DARK)                    # what it turns on
    box(h, (0.62, 0.44, 0.52), (0, 2.84, 0), PANEL, bevel=0.06)
    box(h, (2.2, 0.24, 0.24), (0, 2.86, 0), PANEL)                           # crossbar
    for s in (-1, 1):
        cyl(h, 0.42, 0.42, 0.54, (s * 1.15, 2.86, 0), "z", 12, PANEL)
        cyl(h, 0.49, 0.49, 0.12, (s * 1.15, 2.86, -0.27), "z", 12, DARK)
        cyl(hg, 0.36, 0.36, 0.06, (s * 1.15, 2.86, -0.33), "z", 12, 1.0)      # the eyes
    sphere(g, 0.07, (0, 1.68, -0.24), 1, 1.0)


PARTS.update({"hook": p_hook, "o2": p_o2, "extinguisher": p_extinguisher, "hatch": p_hatch, "booster_s": p_booster_s, "booster": p_booster,
              "drones_guard": p_drones_guard, "drones_fight": p_drones_fight, "drones_watch": p_drones_watch, "fabricator": p_fabricator, "lookout": p_lookout})
FOOTPRINT.update({"hook": (1, 1, 2), "booster": (1, 1, 2), "drones_guard": (2, 1, 2), "drones_fight": (2, 1, 2), "drones_watch": (2, 1, 2), "fabricator": (2, 1, 2), "lookout": (2, 1, 2)})


def split_paint(bm):
    """Painted panels (team colour) and bare metal (frames, machinery) go to
    two meshes. Returns (painted, metal) bmeshes."""
    layer = bm.loops.layers.float_color["Col"]
    painted = bm.copy()
    metal = bm.copy()
    bm.free()
    for target, keep_painted in ((painted, True), (metal, False)):
        lay = target.loops.layers.float_color["Col"]
        kill = []
        for f in target.faces:
            # Team paint on upward faces only (plus forced paint): the sides
            # show bare metal, so ships read as metal with team panels at range.
            is_paint = f.loops[0][lay][3] > 1.5 or (f.loops[0][lay][0] >= 0.72 and f.normal.y > 0.45)
            if is_paint != keep_painted:
                kill.append(f)
        bmesh.ops.delete(target, geom=kill, context="FACES")
    return painted, metal


def orient(bm):
    """Closed pieces turn their faces outward. Open ones (flat plates,
    bells, bores) keep the side they were built with. Must happen before the paint is split off: guessing again after
    that turned lone painted plates downwards, so nobody saw them."""
    todo = set(bm.faces)
    while todo:
        piece, front = set(), [todo.pop()]
        while front:
            f = front.pop()
            piece.add(f)
            for e in f.edges:
                for f2 in e.link_faces:
                    if f2 in todo:
                        todo.discard(f2)
                        front.append(f2)
        if all(len(e.link_faces) == 2 for f in piece for e in f.edges):
            bmesh.ops.recalc_face_normals(bm, faces=list(piece))


def build(name, fn):
    reset_scene()
    fp = FOOTPRINT.get(name, (1, 1, 1))
    seed = zlib.crc32(name.encode())
    b = {k: new_bm() for k in ("body", "glow", "barrel", "barrel_glow")}
    fn(b)
    for bm in b.values():
        if bm is not None:
            orient(bm)
    obs = []
    # The wreck is made from the whole body before it is split.
    whole = b["body"].copy()
    wreck_src = to_object(whole, "whole")
    for k in ("body", "barrel"):
        bm = b.get(k)
        if bm is None or len(bm.verts) == 0:
            continue
        painted, metal = split_paint(bm)
        weather(painted, seed + len(k), fp)
        weather(metal, seed + 7 + len(k), fp)
        b[k] = painted
        b[k + "_metal" if k == "barrel" else "metal"] = metal
    for k in ("body", "metal", "glow", "barrel", "barrel_metal", "barrel_glow"):
        bm = b.get(k)
        if bm is None:
            continue
        if len(bm.verts) == 0:
            bm.free()
            continue
        obs.append(to_object(bm, k, recalc=False))
    if len(wreck_src.data.polygons):
        obs.append(make_wreck(wreck_src, "wreck", seed, fp))
    bpy.data.objects.remove(wreck_src)
    path = os.path.abspath(os.path.join(OUT, name + ".glb"))
    export_glb(path, obs)
    print("part", name, [o.name for o in obs], sum(len(o.data.polygons) for o in obs), "faces")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:]
    for n, f in PARTS.items():
        if not only or n in only:
            build(n, f)
