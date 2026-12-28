"""Small bmesh toolkit for Light Chasers' low-poly art.

Every helper adds geometry to a bmesh and paints its faces with a per-corner
colour ("Col"). Ships use the colour as a grey-scale shading mask that the
game multiplies with the team colour, so shapes read in any team colour.
Glow objects use it as the emission colour.

Units: one ship cell = 1.0. Godot axes: +Y up, -Z forward, so geometry is
built in Godot axes and converted to Blender axes (Z up) on export by the
glTF exporter (export_yup=True does Y-up conversion).
"""
import math
import bpy  # noqa: F401  (must come before bmesh)
import bmesh
import bpy
from mathutils import Matrix, Vector

# Shading values (grey-scale masks multiplied with the team colour in game).
PANEL = 1.0      # main panels
SEAM = 0.55      # panel seams and bevels
DARK = 0.32      # machinery, vents, recesses
METAL = 0.75     # bare metal details
BLACK = 0.12     # nozzle interiors, holes


def g2b(v):
    """Godot (x, y up, z back) -> Blender (x, -z, y)."""
    return Vector((v[0], -v[2], v[1]))


def new_bm():
    bm = bmesh.new()
    bm.loops.layers.float_color.new("Col")
    return bm


def _col(bm):
    return bm.loops.layers.float_color["Col"]


def paint(bm, faces, shade):
    layer = _col(bm)
    if isinstance(shade, (int, float)):
        c = (shade, shade, shade, 1.0)
    else:
        c = tuple(shade) + ((1.0,) if len(shade) == 3 else ())
    for f in faces:
        for l in f.loops:
            l[layer] = c


def _transform(bm, verts, size=None, center=(0, 0, 0), rot=None):
    m = Matrix.Identity(4)
    if size is not None:
        m = Matrix.Diagonal(Vector((size[0], size[1], size[2], 1.0))) @ m
    if rot is not None:
        m = rot.to_4x4() @ m
    m = Matrix.Translation(Vector(center)) @ m
    bmesh.ops.transform(bm, matrix=m, verts=verts)


def axis_rot(axis):
    """Rotation that turns +Z (bmesh primitives) into the given Godot axis."""
    a = {"x": Vector((1, 0, 0)), "-x": Vector((-1, 0, 0)), "y": Vector((0, 1, 0)), "-y": Vector((0, -1, 0)),
         "z": Vector((0, 0, 1)), "-z": Vector((0, 0, -1))}[axis] if isinstance(axis, str) else Vector(axis).normalized()
    return Vector((0, 0, 1)).rotation_difference(a).to_matrix()


def box(bm, size, center=(0, 0, 0), shade=PANEL, bevel=0.0, inset=0.0, inset_depth=0.02, seam=SEAM, rot=None):
    """Box with optional bevelled edges and recessed panels (inset faces)."""
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    _transform(bm, verts, size, center, rot)
    faces = list({f for v in verts for f in v.link_faces})
    paint(bm, faces, shade)
    if bevel > 0:
        edges = list({e for v in verts for e in v.link_edges})
        r = bmesh.ops.bevel(bm, geom=edges + verts, offset=bevel, segments=1, affect="EDGES", profile=0.5)
        paint(bm, r["faces"], seam)
        faces = [f for f in faces if f.is_valid]
    if inset > 0:
        big = [f for f in faces if f.is_valid and f.calc_area() > (inset * 6) ** 2]
        r = bmesh.ops.inset_individual(bm, faces=big, thickness=inset, depth=-inset_depth)
        paint(bm, r["faces"], seam)
    return verts


def cyl(bm, r1, r2, depth, center=(0, 0, 0), axis="y", segs=8, shade=PANEL, cap_shade=None, cap1=True, cap2=True, rot=None):
    """Cylinder or cone along a Godot axis. r1 at -axis end, r2 at +axis end.
    rot (as in box) tilts it afterwards about its centre."""
    res = bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs,
                                radius1=r1, radius2=r2, depth=depth)
    verts = res["verts"]
    _transform(bm, verts, None, (0, 0, 0), None)
    tilt = rot
    rot = axis_rot(axis) if tilt is None else tilt @ axis_rot(axis)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(center)) @ rot.to_4x4(), verts=verts)
    faces = list({f for v in verts for f in v.link_faces})
    paint(bm, faces, shade)
    caps = [f for f in faces if len(f.verts) == segs]
    if cap_shade is not None:
        paint(bm, caps, cap_shade)
    kill = []
    if not cap1 or not cap2:
        ax = Vector(center)
        d = rot @ Vector((0, 0, 1))
        for f in caps:
            s = (f.calc_center_median() - ax).dot(d)
            if (s < 0 and not cap1) or (s > 0 and not cap2):
                kill.append(f)
        bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
    return verts


def tube(bm, r_out, r_in, depth, center=(0, 0, 0), axis="y", segs=12, shade=PANEL, inner_shade=BLACK):
    """Open tube (nozzle, barrel) with a visible dark bore."""
    cyl(bm, r_out, r_out, depth, center, axis, segs, shade, cap1=False, cap2=False)
    v = cyl(bm, r_in, r_in, depth, center, axis, segs, inner_shade, cap1=False, cap2=False)
    inner = list({f for x in v for f in x.link_faces})
    bmesh.ops.reverse_faces(bm, faces=inner)
    # ring caps
    rot = axis_rot(axis)
    d = rot @ Vector((0, 0, 1))
    for s in (-1, 1):
        ring(bm, r_out, r_in, Vector(center) + d * (depth / 2 * s), d * s, segs, shade)


def ring(bm, r_out, r_in, center, normal, segs=12, shade=PANEL):
    rot = Vector((0, 0, 1)).rotation_difference(Vector(normal).normalized()).to_matrix()
    outer, inner = [], []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        outer.append(bm.verts.new(Vector(center) + rot @ Vector((math.cos(a) * r_out, math.sin(a) * r_out, 0))))
        inner.append(bm.verts.new(Vector(center) + rot @ Vector((math.cos(a) * r_in, math.sin(a) * r_in, 0))))
    faces = []
    for i in range(segs):
        j = (i + 1) % segs
        faces.append(bm.faces.new((outer[i], outer[j], inner[j], inner[i])))
    paint(bm, faces, shade)
    return faces


def torus(bm, r_major, r_minor, center=(0, 0, 0), axis="y", segs=16, segs_minor=4, shade=PANEL):
    rot = axis_rot(axis)
    grid = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        row = []
        for j in range(segs_minor):
            b = 2 * math.pi * j / segs_minor + math.pi / segs_minor
            p = Vector(((r_major + r_minor * math.cos(b)) * math.cos(a),
                        (r_major + r_minor * math.cos(b)) * math.sin(a),
                        r_minor * math.sin(b)))
            row.append(bm.verts.new(Vector(center) + rot @ p))
        grid.append(row)
    faces = []
    for i in range(segs):
        for j in range(segs_minor):
            a, b = grid[i][j], grid[(i + 1) % segs][j]
            c, d = grid[(i + 1) % segs][(j + 1) % segs_minor], grid[i][(j + 1) % segs_minor]
            faces.append(bm.faces.new((a, b, c, d)))
    paint(bm, faces, shade)
    return faces


def sphere(bm, r, center=(0, 0, 0), subdiv=1, shade=PANEL, squash=(1, 1, 1), hemi=False):
    res = bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=r)
    verts = res["verts"]
    if hemi:
        kill = [v for v in verts if v.co.z < -1e-4]
        for v in verts:
            if -1e-4 <= v.co.z < 0:
                v.co.z = 0
        bmesh.ops.delete(bm, geom=kill, context="VERTS")
        verts = [v for v in verts if v.is_valid]
    # icosphere is Z-up in bmesh space; treat bmesh Z as Godot Y
    for v in verts:
        v.co = Vector((v.co.x * squash[0], v.co.z * squash[1], -v.co.y * squash[2])) + Vector(center)
    faces = list({f for v in verts for f in v.link_faces})
    paint(bm, faces, shade)
    return verts


def godot_to_blender(bm):
    """All helpers build in Godot axes; convert once before export."""
    for v in bm.verts:
        v.co = g2b(v.co)


def to_object(bm, name, collection=None, recalc=True):
    godot_to_blender(bm)
    if recalc:
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    if "Col" in me.color_attributes:
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = me.color_attributes.active_color_index
    ob = bpy.data.objects.new(name, me)
    (collection or bpy.context.scene.collection).objects.link(ob)
    return ob


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def export_glb(path, objects):
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True,
                              export_yup=True, export_apply=True, export_materials="NONE",
                              export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                              export_normals=True, export_texcoords=False)
