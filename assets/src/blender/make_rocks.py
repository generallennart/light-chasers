"""Low-poly asteroids: assets/models/rocks/rock_<n>.glb (n = 0..7).

Unit radius (mean ~0.95, max ~1.05: the game's collision sphere is radius 1).
Meshes: body (grey-scale shading in vertex colours: crevices dark, ridges
light) and, for n >= 4, crystal (pale Lumen shards, emissive in game).
Run: python assets/src/blender/make_rocks.py
"""
import math
import os
import random
import sys

import bpy  # noqa: F401
import bmesh
from mathutils import Vector, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lc_mesh import export_glb, new_bm, paint, reset_scene, to_object  # noqa: E402

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models", "rocks")


def rock(seed):
    rnd = random.Random(seed)
    bm = new_bm()
    bmesh.ops.create_icosphere(bm, subdivisions=3, radius=1.0)
    off = Vector((rnd.uniform(-50, 50) for _ in range(3)))
    stretch = Vector((rnd.uniform(0.8, 1.15), rnd.uniform(0.7, 1.0), rnd.uniform(0.85, 1.2)))
    craters = [(Vector((rnd.uniform(-1, 1) for _ in range(3))).normalized(), rnd.uniform(0.25, 0.5)) for _ in range(rnd.randint(2, 4))]
    heights = {}
    for v in bm.verts:
        n = v.co.normalized()
        h = 0.82 + 0.16 * noise.noise(n * 1.3 + off) + 0.07 * noise.noise(n * 3.1 + off * 2)
        for c, r in craters:
            d = (n - c).length
            if d < r:
                h -= 0.12 * (1 - (d / r) ** 2)
            elif d < r * 1.25:
                h += 0.03
        heights[v] = h
        v.co = Vector((n.x * stretch.x, n.y * stretch.y, n.z * stretch.z)) * h
    # normalise so max radius is 1.05
    m = max(v.co.length for v in bm.verts)
    for v in bm.verts:
        v.co *= 1.05 / m
    # low-poly look: collapse some edges
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(9), verts=bm.verts, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    lo, hi = min(heights.values()), max(heights.values())
    for f in bm.faces:
        r = sum(v.co.length for v in f.verts) / len(f.verts) / 1.05
        k = 0.45 + 0.55 * max(0.0, min(1.0, (r - 0.62) / 0.4))
        k *= rnd.uniform(0.9, 1.05)
        paint(bm, [f], k)
    return bm, rnd


def shards(rnd, count):
    bm = new_bm()
    for _ in range(count):
        n = Vector((rnd.uniform(-1, 1) for _ in range(3))).normalized()
        base = n * 0.82
        length = rnd.uniform(0.25, 0.5)
        w = rnd.uniform(0.05, 0.1)
        res = bmesh.ops.create_cone(bm, cap_ends=True, segments=4, radius1=w, radius2=0.0, depth=length)
        q = Vector((0, 0, 1)).rotation_difference(n.lerp(Vector((rnd.uniform(-1, 1) for _ in range(3))), 0.3).normalized())
        for v in res["verts"]:
            v.co = q @ (v.co + Vector((0, 0, length / 2))) + base
        paint(bm, list({f for v in res["verts"] for f in v.link_faces}), rnd.uniform(0.75, 1.0))
    return bm


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for i in range(8):
        reset_scene()
        bm, rnd = rock(1000 + i * 17)
        obs = [to_object(bm, "body")]
        if i >= 4:
            obs.append(to_object(shards(rnd, rnd.randint(5, 9)), "crystal"))
        export_glb(os.path.abspath(os.path.join(OUT, "rock_%d.glb" % i)), obs)
        print("rock", i, sum(len(o.data.polygons) for o in obs))
