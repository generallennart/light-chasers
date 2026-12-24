"""The giant asteroid (specs/landmark-asteroid-plan.md): two lumps grown
together, about 1.4 km long. The game's solid balls (GiantAsteroid.BALLS) are
the shape; this grows the picture round them and says how far the two differ.

  python3 assets/src/blender/make_giant_asteroid.py

Metres, Godot axes. Vertex colour: r = fine dust (0 bare rubble), g = how open
to the sky a place is.
"""
import os, re, sys
import bpy
import bmesh
import numpy as np
from mathutils import noise, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from lc_mesh import reset_scene, export_glb

ROOT = os.path.join(HERE, "..", "..")
SRC = open(os.path.join(ROOT, "scripts", "giant_asteroid.gd")).read()
LIST = SRC[SRC.index("const BALLS"):]
LIST = LIST[:LIST.index("\n]")]
BALLS = np.array([[float(x) for x in m] for m in re.findall(r"\[Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\), ([-\d.]+)\]", LIST)])
FLAT = SRC[SRC.index("const FLATS"):]
FLAT = [[Vector([float(x) for x in v]) for v in re.findall(r"Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", FLAT[:FLAT.index("\n]")])][k:k + 2] for k in (0, 2)]
LEVEL = float(re.search(r"const LEVEL := ([\d.]+)", SRC).group(1))
VOXEL = 17.0
SOFT = 18.0        # m over which two balls melt into each other
OVER, UNDER = 7.0, 2.0   # m the ground may lie over the balls, and under them: nobody may crash into what they do not see


def field(p):
    """Distance to the melted balls, and to the nearest bare ball."""
    d = np.linalg.norm(p[:, None, :] - BALLS[None, :, :3], axis=2) - BALLS[None, :, 3]
    low = d.min(axis=1)
    return low - SOFT * np.log(np.exp(-(d - low[:, None]) / SOFT).sum(axis=1)), low


def slope(p, h=2.0):
    g = np.stack([field(p + h * e)[0] - field(p - h * e)[0] for e in np.eye(3)], axis=1)
    return g / np.linalg.norm(g, axis=1)[:, None]


def main():
    reset_scene()
    bm = bmesh.new()
    for x, y, z, r in BALLS:
        got = bmesh.ops.create_icosphere(bm, subdivisions=5, radius=r)
        bmesh.ops.translate(bm, verts=got["verts"], vec=(x, y, z))
    me = bpy.data.meshes.new("GiantAsteroid")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("GiantAsteroid", me)
    bpy.context.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    mod = ob.modifiers.new("r", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = VOXEL
    bpy.ops.object.modifier_apply(modifier="r")
    me = ob.data
    n = len(me.vertices)
    p = np.empty(n * 3)
    me.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3)
    # The melted sum of many balls lies over all of them: bring it down evenly.
    lift = np.median(field(p)[0])
    for _ in range(12):
        p = p - slope(p) * (field(p)[0] - lift)[:, None]
    nor = slope(p)
    bump = np.array([noise.fractal(Vector(q / 95.0), 1.0, 2.1, 4) * 0.6 + noise.noise(Vector(q / 240.0 + 9.0)) * 0.5 for q in p])
    p = p + nor * np.clip(bump, -1, 1)[:, None] * 5.0
    low = field(p)[1]
    p = p - nor * (low - np.where(low < -UNDER, -UNDER, np.where(low > OVER, OVER + (low - OVER) * 0.15, low)))[:, None]
    pond = np.zeros(n)   # how much of a level place's dust lies here
    for mid, up in FLAT:
        mid, up = np.array(mid), np.array(up)
        off = p - mid
        high = off @ up
        side = np.linalg.norm(off - high[:, None] * up, axis=1)
        # No two sides end alike: a pond of dust, not a pad somebody poured.
        edge = LEVEL + 4.0 + np.array([14.0 * noise.noise(Vector(q / 38.0 + 3.0)) + 9.0 * noise.noise(Vector(q / 17.0)) + 6.0 for q in p]).clip(0.0, 22.0)
        w = 1.0 - np.clip((side - edge) / 42.0, 0.0, 1.0)
        w = np.where(np.abs(high) < 60.0, w * w * (3.0 - 2.0 * w), 0.0)
        p = p - (high * w)[:, None] * up
        pond = np.maximum(pond, np.where(np.abs(high) < 60.0, 1.0 - np.clip((side - edge) / 16.0, 0.0, 1.0), 0.0))
    nor = slope(p)
    low = field(p)[1]
    print("verts %d, ground against the balls: median %.1f, 1 %% %.1f, 99 %% %.1f, most %.1f m" % (n, np.median(low), *np.percentile(low, [1, 99]), low.max()))
    # Open to the sky: how much of a fan of rays leaves without meeting the body.
    rng = np.random.default_rng(4)
    rays = rng.normal(size=(40, 3))
    rays /= np.linalg.norm(rays, axis=1)[:, None]
    seen, total = np.zeros(n), np.zeros(n)
    for ray in rays:
        up = nor @ ray
        ok = up > 0.05
        free = np.ones(n, bool)
        for far in (30.0, 70.0, 140.0, 260.0, 420.0):
            free &= field(p + nor * 6.0 + ray * far)[1] > 0.0
        seen += np.where(ok & free, up, 0.0)
        total += np.where(ok, up, 0.0)
    sky = seen / np.maximum(total, 1e-6)
    patch = np.array([noise.noise(Vector(q / 150.0 + 40.0)) for q in p])
    neck = np.exp(-((p[:, 0] - 75.0) / 60.0) ** 2)
    dust = np.clip(neck * 1.3 + (0.92 - sky) * 1.2 + patch * 0.5 - 0.15 + pond * 0.8, 0.0, 1.0)
    # Godot axes to Blender's, which the export turns back.
    me.vertices.foreach_set("co", np.stack([p[:, 0], -p[:, 2], p[:, 1]], axis=1).astype(np.float32).ravel())
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    col.data.foreach_set("color", np.stack([dust, sky, np.zeros(n), np.ones(n)], axis=1).astype(np.float32).ravel())
    me.color_attributes.active_color = col
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.update()
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    print("tris", sum(len(f.vertices) - 2 for f in me.polygons), "size", p.max(axis=0) - p.min(axis=0))
    out = os.path.join(ROOT, "models", "rocks", "giant_asteroid.glb")
    export_glb(out, [ob])
    print("wrote", out)


main()
