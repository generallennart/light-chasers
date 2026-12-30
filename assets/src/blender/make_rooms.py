"""Hero machines and station furniture for ship rooms (crew thread,
rooms-allin, G 18 Dec 2026: "go way more all in on the rooms").

Writes assets/models/rooms/<name>.glb. Interior units are metres (one ship
cell = 2 m tile), origin on the floor at the footprint centre, Godot axes.
Objects per model share the origin (RoomModels picks materials by suffix):
  <name>       neutral machinery (vertex colour = shade)
  <name>__p    paint: the ship's team colour (consoles) or the room accent
  <name>__g    glow: room accent emission (status lamps, core)
  <name>__s    screen: animated display shader (uses local position, no UVs)
  <name>__k    dark rubber / glass (fixed dark material)
Run: /tmp/bvenv/bin/python assets/src/blender/make_rooms.py
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(__file__))
import bpy  # noqa: F401
from mathutils import Matrix
from lc_mesh import new_bm, box, cyl, sphere, torus, tube, ring, to_object, reset_scene, export_glb

OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../models/rooms"))
M = 0.85      # main panel shade
SEAM = 0.55
DARK = 0.34
BLACK = 0.12


def rz(a):
    return Matrix.Rotation(a, 3, "Z")


def rx(a):
    return Matrix.Rotation(a, 3, "X")


def ry(a):
    return Matrix.Rotation(a, 3, "Y")


def tilt(c, rot, local):
    """A point `local` in a tilted part's own frame (centre c, rotation rot):
    stacks bezel and screen along the tilted face normal, not world up."""
    from mathutils import Vector
    return tuple(Vector(c) + rot @ Vector(local))


def console(b, p, g, s, k):
    """Station console: front (crew side) +Z. 1.1 wide, 0.55 deep, 1.25 tall."""
    box(k, (0.96, 0.10, 0.40), (0, 0.05, -0.02), 1.0)                                   # recessed kick
    box(b, (1.06, 0.70, 0.48), (0, 0.45, -0.03), M, bevel=0.02, inset=0.035)             # body
    for sx in (-1, 1):
        box(b, (0.06, 0.86, 0.56), (sx * 0.55, 0.47, -0.01), DARK, bevel=0.012)          # side cheeks
    # Sloped desk toward the crew, with a recessed screen.
    t = rx(0.52)
    desk = (0, 0.86, 0.08)
    box(b, (1.08, 0.06, 0.50), desk, M, bevel=0.012, rot=t)
    box(k, (0.84, 0.02, 0.34), tilt(desk, t, (0, 0.035, -0.005)), 1.0, rot=t)          # bezel
    box(s, (0.78, 0.01, 0.29), tilt(desk, t, (0, 0.047, -0.005)), 1.0, rot=t)          # screen
    # Front edge: a row of keys and a paint stripe.
    for i in range(7):
        box(b, (0.08, 0.025, 0.05), (-0.33 + i * 0.11, 0.76, 0.27), 0.95, rot=t)
    box(g, (0.05, 0.02, 0.03), (0.42, 0.77, 0.27), 1.0, rot=t)                          # status lamp
    box(p, (0.98, 0.045, 0.02), (0, 0.62, 0.215), 1.0)                                  # team stripe
    # Upright rear display on a neck, leaning back a little.
    box(b, (0.10, 0.22, 0.08), (0, 1.0, -0.2), DARK)
    u = rx(-0.2)
    box(b, (0.92, 0.38, 0.06), (0, 1.17, -0.2), M, bevel=0.015, rot=u)
    box(k, (0.84, 0.31, 0.01), (0, 1.17, -0.168), 1.0, rot=u)
    box(s, (0.80, 0.27, 0.01), (0, 1.17, -0.162), 1.0, rot=u)
    # Cable bundle down the back into the floor.
    for x in (-0.3, -0.24, 0.26):
        cyl(k, 0.022, 0.022, 0.75, (x, 0.38, -0.29), "y", 6, 1.0)


def chair(b, p, g, s, k):
    """Crew chair, facing -Z (toward its console). Seat top at 0.5 m."""
    cyl(b, 0.22, 0.26, 0.05, (0, 0.025, 0), "y", 10, DARK)                             # foot
    cyl(b, 0.05, 0.05, 0.36, (0, 0.23, 0), "y", 8, M)                                  # post
    box(k, (0.52, 0.09, 0.48), (0, 0.46, 0.02), 1.0, bevel=0.025)                      # seat pad
    box(b, (0.56, 0.05, 0.52), (0, 0.4, 0.02), M, bevel=0.01)                          # seat pan
    box(k, (0.50, 0.58, 0.08), (0, 0.8, 0.26), 1.0, bevel=0.025, rot=rx(-0.12))        # back pad
    box(b, (0.54, 0.62, 0.04), (0, 0.8, 0.31), M, bevel=0.01, rot=rx(-0.12))           # back shell
    box(p, (0.08, 0.5, 0.012), (0, 0.82, 0.335), 1.0, rot=rx(-0.12))                    # team stripe
    for sx in (-1, 1):
        box(b, (0.06, 0.05, 0.36), (sx * 0.3, 0.62, 0.04), M, bevel=0.01)               # arm rests
        box(b, (0.04, 0.18, 0.04), (sx * 0.3, 0.52, 0.18), DARK)


def reactor(b, p, g, s, k):
    """Reactor core, 2 x 2 m footprint, 1.45 m tall. Glowing core behind a
    caged window; four coolant pipes to the floor; a hazard collar."""
    # Plinth: octagon steps.
    cyl(b, 0.86, 0.82, 0.10, (0, 0.05, 0), "y", 8, DARK)
    cyl(b, 0.74, 0.70, 0.14, (0, 0.17, 0), "y", 8, M, cap_shade=SEAM)
    torus(p, 0.72, 0.035, (0, 0.24, 0), "y", 8, 4)                                    # hazard collar (paint)
    # Lower housing with vents.
    cyl(b, 0.5, 0.48, 0.28, (0, 0.38, 0), "y", 12, M)
    for a in range(12):
        ang = a * math.tau / 12
        box(k, (0.05, 0.18, 0.02), (math.cos(ang) * 0.49, 0.38, math.sin(ang) * 0.49), 1.0, rot=ry(-ang + math.pi / 2))
    # Core: glow column inside a cage of ribs, between two rings.
    cyl(g, 0.27, 0.27, 0.62, (0, 0.83, 0), "y", 16, 1.0)                               # the core
    for y in (0.62, 0.83, 1.04):
        torus(k, 0.285, 0.012, (0, y, 0), "y", 16, 4, 1.0)                           # dark bands on the core
    for a in range(8):
        ang = a * math.tau / 8 + math.pi / 8
        box(b, (0.06, 0.66, 0.07), (math.cos(ang) * 0.34, 0.83, math.sin(ang) * 0.34), M, rot=ry(-ang))
    for y in (0.53, 1.13):
        cyl(b, 0.44, 0.44, 0.08, (0, y, 0), "y", 16, M, cap_shade=SEAM)
        torus(b, 0.44, 0.02, (0, y, 0), "y", 16, 4, SEAM)
    # Open top: the core glows up through a ring (the crew camera looks
    # down), crossed by a dark spider holding the conduit stub.
    tube(b, 0.44, 0.27, 0.10, (0, 1.22, 0), "y", 16, M, SEAM)
    sphere(g, 0.25, (0, 1.12, 0), 2, 1.0, squash=(1, 0.55, 1), hemi=True)             # core dome
    for a in range(3):
        ang = a * math.tau / 3
        box(k, (0.04, 0.04, 0.54), (0, 1.25, 0), 1.0, rot=ry(ang))
    cyl(b, 0.09, 0.09, 0.12, (0, 1.30, 0), "y", 10, DARK)
    for a in range(4):                                                                   # plinth lamps
        ang = a * math.tau / 4
        box(g, (0.12, 0.02, 0.04), (math.cos(ang) * 0.6, 0.245, math.sin(ang) * 0.6), 1.0, rot=ry(-ang + math.pi / 2))
    # Four coolant pipes: out of the lower ring, down to floor boxes.
    for a in range(4):
        ang = a * math.tau / 4 + math.pi / 4
        cx, cz = math.cos(ang), math.sin(ang)
        tube(b, 0.06, 0.035, 0.34, (cx * 0.62, 0.62, cz * 0.62), (cx, 0, cz), 8, SEAM)  # elbow out
        cyl(b, 0.06, 0.06, 0.48, (cx * 0.78, 0.38, cz * 0.78), "y", 8, SEAM)
        box(b, (0.22, 0.14, 0.22), (cx * 0.78, 0.07, cz * 0.78), DARK, bevel=0.015)
        box(g, (0.05, 0.02, 0.05), (cx * 0.78, 0.145, cz * 0.78), 1.0)                 # flow lamp


def cabinet(b, p, g, s, k):
    """Wall bank: back against the wall (-Z), front +Z. 1.0 wide, 0.46 deep,
    0.82 tall. Neighbouring cabinets line up into one long bank."""
    box(k, (0.94, 0.08, 0.38), (0, 0.04, -0.02), 1.0)                                   # kick
    box(b, (1.0, 0.70, 0.46), (0, 0.43, 0), M, bevel=0.015)                             # body
    for sx in (-1, 1):                                                                  # two doors
        box(b, (0.44, 0.56, 0.02), (sx * 0.235, 0.40, 0.235), 0.92, bevel=0.008, inset=0.03)
        box(k, (0.03, 0.14, 0.02), (sx * 0.05, 0.42, 0.25), 1.0)                       # handles
    for i in range(6):                                                                  # vent slots
        box(k, (0.30, 0.012, 0.02), (0.235, 0.60 - i * 0.03, 0.25), 1.0)
    box(k, (0.30, 0.16, 0.012), (-0.235, 0.56, 0.25), 1.0)                              # readout bezel
    box(s, (0.27, 0.13, 0.01), (-0.235, 0.56, 0.255), 1.0)                              # readout
    box(b, (1.0, 0.06, 0.46), (0, 0.81, 0), SEAM, bevel=0.01)                           # top lip
    box(b, (0.96, 0.04, 0.40), (0, 0.85, -0.02), M)                                     # top
    for x in (-0.38, -0.30):
        box(g, (0.04, 0.02, 0.012), (x, 0.73, 0.247), 1.0)                              # status lamps


def terminal(b, p, g, s, k):
    """Standing terminal post at a station: front +Z, 0.5 wide, 1.08 tall."""
    box(k, (0.46, 0.04, 0.32), (0, 0.02, -0.02), 1.0, bevel=0.01)                      # foot
    box(b, (0.24, 0.80, 0.18), (0, 0.44, -0.06), M, bevel=0.015, inset=0.02)           # column
    box(p, (0.03, 0.62, 0.012), (0, 0.44, 0.032), 1.0)                                  # team stripe
    t = rx(0.75)
    head = (0, 0.94, 0.0)
    box(b, (0.52, 0.05, 0.34), head, M, bevel=0.012, rot=t)                             # head
    box(k, (0.44, 0.02, 0.26), tilt(head, t, (0, 0.03, 0)), 1.0, rot=t)
    box(s, (0.40, 0.01, 0.22), tilt(head, t, (0, 0.042, 0)), 1.0, rot=t)               # screen
    box(g, (0.04, 0.02, 0.02), (0.2, 0.86, 0.12), 1.0, rot=t)                           # lamp
    cyl(k, 0.02, 0.02, 0.85, (0.08, 0.43, -0.16), "y", 6, 1.0)                          # cable


def medbed(b, p, g, s, k):
    """Medbay bed along X (2 spots long), back to the wall (-Z), crew side +Z.
    A solid scanner arch glows over it; a lit rim runs round the mattress;
    a curtain rail on posts; a head monitor. p = sheet."""
    box(k, (1.70, 0.12, 0.66), (0, 0.06, -0.02), 1.0)                                  # kick
    box(b, (1.84, 0.34, 0.80), (0, 0.29, 0), M, bevel=0.02, inset=0.03)                # base
    box(k, (1.76, 0.025, 0.025), (0, 0.47, 0.405), 1.0)                                # rim seam
    box(b, (1.80, 0.06, 0.76), (0, 0.49, 0), SEAM, bevel=0.01)                         # frame
    box(p, (1.66, 0.10, 0.66), (0.04, 0.56, 0), 1.0, bevel=0.03)                       # mattress / sheet
    box(p, (0.30, 0.08, 0.50), (-0.68, 0.64, 0), 0.92, bevel=0.03)                     # pillow
    box(b, (0.10, 0.50, 0.84), (-0.90, 0.72, 0), M, bevel=0.02, inset=0.025)           # headboard
    box(g, (0.02, 0.06, 0.60), (-0.84, 0.90, 0), 1.0)                                   # headboard lamp
    # Scanner arch: a solid hoop over the chest, glowing underside.
    for z in (-0.44, 0.44):
        box(b, (0.30, 0.70, 0.12), (0.15, 0.82, z), M, bevel=0.02)
        box(g, (0.20, 0.50, 0.02), (0.15, 0.84, z * 0.86), 1.0)
    box(b, (0.30, 0.12, 1.00), (0.15, 1.20, 0), M, bevel=0.02)
    box(g, (0.20, 0.02, 0.78), (0.15, 1.135, 0), 1.0)
    box(g, (0.14, 0.02, 0.92), (0.15, 1.265, 0), 1.0)                                   # lit top: reads from above
    for z in (-0.44, 0.44):
        box(g, (0.14, 0.02, 0.10), (0.15, 1.265, z), 1.0)
        box(g, (0.02, 0.62, 0.06), (0.15 + 0.16, 0.82, z), 1.0)                          # lit outer edge
        box(g, (0.02, 0.62, 0.06), (0.15 - 0.16, 0.82, z), 1.0)
    # Curtain rail on two posts at the foot, a gathered curtain at the head end.
    for x in (-0.86, 0.86):
        cyl(b, 0.025, 0.025, 1.5, (x, 0.75, 0.48), "y", 6, SEAM)
    cyl(b, 0.02, 0.02, 1.72, (0, 1.5, 0.48), "x", 6, SEAM)
    for i in range(5):
        box(b, (0.05, 1.0, 0.06), (-0.80 + i * 0.05, 1.0, 0.48 + (0.02 if i % 2 else -0.02)), 0.95)
    # Head monitor on a post against the wall.
    cyl(b, 0.03, 0.03, 0.9, (-0.62, 0.92, -0.36), "y", 6, SEAM)
    u = rx(-0.25)
    box(b, (0.42, 0.28, 0.05), (-0.62, 1.32, -0.33), M, bevel=0.012, rot=u)
    box(s, (0.36, 0.22, 0.01), tilt((-0.62, 1.32, -0.33), u, (0, 0, 0.03)), 1.0, rot=u)


def coolant(b, p, g, s, k):
    """Reactor wall dressing: two coolant tanks with glowing level windows,
    pipes into the wall, a valve wheel. Back to the wall (-Z), 1.0 wide."""
    box(k, (0.96, 0.06, 0.44), (0, 0.03, -0.01), 1.0)                                  # drip tray
    for x in (-0.24, 0.24):
        cyl(b, 0.2, 0.2, 1.05, (x, 0.58, -0.02), "y", 14, M, cap_shade=SEAM)          # tank
        for y in (0.2, 0.96):
            torus(b, 0.2, 0.018, (x, y, -0.02), "y", 14, 4, SEAM)                     # bands
        box(k, (0.09, 0.62, 0.02), (x, 0.58, 0.18), 1.0)                               # window slot
        box(g, (0.06, 0.56, 0.02), (x, 0.58, 0.185), 1.0)                              # coolant level
        cyl(b, 0.05, 0.05, 0.3, (x, 1.22, -0.08), "y", 8, SEAM)                        # neck
        tube(b, 0.05, 0.03, 0.2, (x, 1.36, -0.15), (0, 0, -1), 8, SEAM)                 # into the wall
    box(p, (0.92, 0.05, 0.03), (0, 0.32, 0.2), 1.0)                                     # hazard band
    torus(b, 0.1, 0.015, (0, 0.82, 0.12), "z", 10, 4, DARK)                            # valve wheel
    cyl(b, 0.025, 0.025, 0.12, (0, 0.82, 0.06), "z", 6, DARK)
    box(b, (0.12, 0.7, 0.1), (0, 0.5, -0.12), DARK)                                    # manifold


def medcab(b, p, g, s, k):
    """Medbay wall dressing: a lit supply fridge, a drip stand and a small
    readout. Back to the wall (-Z), 1.0 wide."""
    box(b, (0.62, 1.10, 0.42), (-0.18, 0.55, 0), M, bevel=0.015)                       # fridge
    box(k, (0.54, 0.92, 0.02), (-0.18, 0.58, -0.17), 1.0)                              # dark back (open front)
    box(g, (0.50, 0.03, 0.012), (-0.18, 0.15, 0.222), 1.0)                              # lit sill
    box(g, (0.03, 0.80, 0.012), (-0.43, 0.58, 0.222), 1.0)                              # lit door edge
    for y in (0.36, 0.62, 0.88):
        box(b, (0.50, 0.02, 0.30), (-0.18, y, 0.03), SEAM)                             # shelves
        for i in range(3):
            cyl(p, 0.04, 0.04, 0.12, (-0.33 + i * 0.15, y + 0.07, 0.06), "y", 8, 1.0)  # vials
    box(p, (0.62, 0.05, 0.43), (-0.18, 1.12, 0), 1.0)                                  # rose cap band
    box(k, (0.22, 0.12, 0.012), (-0.18, 1.02, 0.215), 1.0)
    box(s, (0.19, 0.09, 0.01), (-0.18, 1.02, 0.22), 1.0)                               # readout
    # Drip stand.
    cyl(b, 0.16, 0.16, 0.03, (0.3, 0.015, 0.05), "y", 5, DARK)
    cyl(b, 0.015, 0.015, 1.45, (0.3, 0.74, 0.05), "y", 6, SEAM)
    box(b, (0.26, 0.015, 0.015), (0.3, 1.42, 0.05), SEAM)
    for x in (0.2, 0.4):
        box(p, (0.07, 0.14, 0.04), (x, 1.32, 0.05), 1.0, bevel=0.01)                   # bags
        cyl(k, 0.006, 0.006, 0.5, (x, 1.0, 0.05), "y", 4, 1.0)                         # lines


def viewport(b, p, g, s, k):
    """Cockpit forward screen on the bow wall: wide, low frame, the view
    ahead (screen). Back flat on the wall (-Z), 1.7 wide, 0.95..1.45 high."""
    box(b, (1.74, 0.56, 0.08), (0, 1.18, 0), M, bevel=0.02)
    box(k, (1.62, 0.46, 0.02), (0, 1.18, 0.045), 1.0)
    box(s, (1.56, 0.40, 0.01), (0, 1.18, 0.057), 1.0)
    for x in (-0.82, 0.82):
        box(b, (0.08, 0.66, 0.12), (x, 1.15, 0.01), DARK, bevel=0.01)
    box(p, (1.6, 0.025, 0.02), (0, 0.885, 0.04), 1.0)                                  # team strip under it
    box(g, (0.05, 0.02, 0.02), (0.72, 0.92, 0.05), 1.0)


def _canopy(b, p, g, s, k, segs, ring):
    """Curved forward screen wall for the pilot: panels on an arc round the
    bow side (-Z), leaning back so the play camera (above, behind) sees the
    lit faces. segs = list of segment indices out of -2..2."""
    R = 1.55                      # arc radius round the pilot spot (0, 0, 0.6)
    cz = 0.55
    lean = rx(-0.42)
    for i in segs:
        a = i * 0.36
        x = math.sin(a) * R
        z = cz - math.cos(a) * R
        rot = ry(-a) @ lean
        c = (x, 1.18, z)
        box(b, (0.58, 0.92, 0.07), c, M, bevel=0.015, rot=rot)                     # panel
        box(k, (0.54, 0.86, 0.02), tilt(c, rot, (0, 0, 0.045)), 1.0, rot=rot)      # bezel
        box(s, (0.50, 0.80, 0.01), tilt(c, rot, (0, 0, 0.058)), 1.0, rot=rot)      # screen
        box(b, (0.6, 0.08, 0.12), tilt(c, rot, (0, 0.5, -0.01)), DARK, rot=rot)    # top rail
        box(g, (0.5, 0.02, 0.02), tilt(c, rot, (0, 0.47, 0.07)), 1.0, rot=rot)     # lit lip
        # strut to the floor
        box(b, (0.08, 0.75, 0.08), (x * 1.02, 0.37, z - 0.04), DARK)
    if ring:
        rot = lean
        c = (0, 1.18, cz - R)
        torus(g, 0.2, 0.018, tilt(c, rot, (0, 0, 0.075)), (0, math.sin(0.42), math.cos(0.42)), 20, 4, 1.0)  # helm ring
        for a in range(6):
            ang = a * math.tau / 6
            d = (math.cos(ang) * 0.1, math.sin(ang) * 0.1, 0.075)
            box(g, (0.02, 0.18, 0.01), tilt(c, rot, d), 1.0, rot=rot @ Matrix.Rotation(ang + math.pi / 2, 3, "Z"))


def canopy(b, p, g, s, k):
    _canopy(b, p, g, s, k, [-1, 0, 1], True)


def canopy_split(b, p, g, s, k):
    """For a bow door in the middle: the arc without its centre panel."""
    _canopy(b, p, g, s, k, [-1, 1], False)


def breech(b, p, g, s, k):
    """Small-gun hero on one machine spot: the gun's breech coming through
    the floor mount toward the outer wall (-Z), a glowing charge coil, a
    loading tray toward the crew (+Z). About 0.95 x 0.95 spot, 1.1 m tall."""
    box(k, (0.86, 0.08, 0.86), (0, 0.04, 0), 1.0)                                      # mount plate
    cyl(b, 0.40, 0.36, 0.30, (0, 0.19, 0), "y", 10, M, cap_shade=SEAM)                 # turntable
    box(b, (0.50, 0.40, 0.66), (0, 0.55, -0.05), M, bevel=0.02, inset=0.03)            # breech block
    box(p, (0.52, 0.05, 0.68), (0, 0.78, -0.05), 1.0)                                   # paint band
    cyl(b, 0.16, 0.16, 0.55, (0, 0.62, -0.55), "z", 12, M, cap_shade=SEAM)             # barrel root into the wall
    for z in (-0.38, -0.5, -0.62):
        torus(g, 0.19, 0.025, (0, 0.62, z), "z", 14, 4, 1.0)                           # charge coils
    for x in (-0.2, 0.2):
        box(b, (0.05, 0.05, 0.6), (x, 0.84, -0.1), DARK)                               # recoil rails
    box(b, (0.36, 0.08, 0.34), (0, 0.36, 0.38), SEAM, bevel=0.01)                      # loading tray
    box(k, (0.30, 0.03, 0.26), (0, 0.41, 0.38), 1.0)
    box(g, (0.06, 0.03, 0.02), (0.18, 0.7, 0.28), 1.0)                                 # ready lamp
    box(k, (0.2, 0.12, 0.02), (-0.12, 0.62, 0.28), 1.0)
    box(s, (0.17, 0.09, 0.01), (-0.12, 0.62, 0.29), 1.0)                               # ammo readout


def ammo(b, p, g, s, k):
    """Gun-room wall dressing: a rack of shells / cells, painted tips, a lit
    count strip. Back to the wall (-Z), 1.0 wide."""
    box(b, (0.96, 0.08, 0.40), (0, 0.04, 0), DARK)
    for y in (0.3, 0.62):
        box(b, (0.96, 0.04, 0.40), (0, y - 0.04, 0), SEAM)                             # shelf
        for i in range(5):
            x = -0.38 + i * 0.19
            cyl(b, 0.07, 0.07, 0.22, (x, y + 0.08, 0.05), "y", 10, 0.42)               # shell body
            cyl(p, 0.07, 0.03, 0.08, (x, y + 0.23, 0.05), "y", 10, 1.0)                # painted tip
    for x in (-0.48, 0.48):
        box(b, (0.04, 0.95, 0.40), (x, 0.48, 0), M)                                    # uprights
    box(b, (0.96, 0.06, 0.40), (0, 0.95, 0), M)
    box(g, (0.7, 0.025, 0.012), (0, 0.9, 0.205), 1.0)                                   # count strip


def emitter(b, p, g, s, k):
    """Shield generator hero (one spot): a pedestal with a glowing core
    sphere; the spinning ring is its own model (emitter_ring)."""
    cyl(b, 0.42, 0.46, 0.12, (0, 0.06, 0), "y", 12, DARK)
    cyl(b, 0.30, 0.38, 0.40, (0, 0.32, 0), "y", 12, M, cap_shade=SEAM)
    torus(p, 0.36, 0.025, (0, 0.5, 0), "y", 12, 4, 1.0)
    cyl(b, 0.08, 0.1, 0.5, (0, 0.75, 0), "y", 8, SEAM)
    sphere(g, 0.13, (0, 1.08, 0), 2, 1.0)                                              # core
    for a in range(3):
        ang = a * math.tau / 3
        box(b, (0.04, 0.5, 0.04), (math.cos(ang) * 0.2, 0.85, math.sin(ang) * 0.2), DARK)


def emitter_ring(b, p, g, s, k):
    """The shield emitter's ring: spins round the core (y axis); three lit
    beads show the motion."""
    torus(b, 0.36, 0.035, (0, 1.08, 0), "y", 24, 6, M)
    for a in range(3):
        ang = a * math.tau / 3
        sphere(g, 0.06, (math.cos(ang) * 0.36, 1.08, math.sin(ang) * 0.36), 1, 1.0)


def capbank(b, p, g, s, k):
    """Shield-room wall dressing: capacitor stack with charge bars."""
    box(b, (0.96, 0.08, 0.42), (0, 0.04, 0), DARK)
    for i in range(3):
        x = -0.31 + i * 0.31
        box(b, (0.26, 0.86, 0.34), (x, 0.51, -0.02), M, bevel=0.015, inset=0.02)
        for j in range(2):
            box(g, (0.12, 0.04, 0.012), (x, 0.36 + j * 0.2, 0.155), 1.0)               # charge bars
        cyl(b, 0.035, 0.035, 0.3, (x, 1.06, -0.1), "y", 6, SEAM)
    box(p, (0.92, 0.04, 0.02), (0, 0.97, 0.16), 1.0)


# Landmarks of the gun rooms (vision, 30 Dec): known from the doorway in grey.
# Only the slim part is tall (seen over the 1.5 m walls, but under CEIL: the next
# deck's floor lies at 2 m); whatever could hide a person ends at SHOULDER. st: 0 whole, 1 worn (below half), 2 broken.
SHOULDER = 1.15
CEIL = 1.96


def _shell(b, p, k, at, r, st, lean=0.0):
    """One great shell, point up, its tip under CEIL; lean = fallen against the breech."""
    from mathutils import Vector
    x, y0, z = at
    foot = Vector((x, y0, z))
    t = rz(lean)
    Q = 0.785
    rot = t if lean else None

    def on(y):
        return tuple(foot + t @ Vector((0, y * Q, 0)))
    cyl(b, r * 1.14, r * 1.14, 0.07 * Q, on(0.035), "y", 16, SEAM, rot=rot)                 # rim the hoist holds
    cyl(b, r * 0.94, r * 0.94, 0.05 * Q, on(0.09), "y", 16, DARK, rot=rot)
    cyl(b, r, r, 1.06 * Q, on(0.64), "y", 16, 0.88, rot=rot)                               # case
    cyl(b, r, r * 0.88, 0.07 * Q, on(1.205), "y", 16, SEAM, rot=rot)                       # shoulder
    cyl(b, r * 0.88, r * 0.88, 0.14 * Q, on(1.31), "y", 16, 0.95, rot=rot)                 # the shot itself, bare steel
    cyl(p, r * 0.92, r * 0.92, 0.07 * Q, on(1.415), "y", 16, 1.0, rot=rot)                 # driving band
    for lo, hi, r1, r2 in ((1.45, 1.66, 0.88, 0.80), (1.66, 1.86, 0.80, 0.62), (1.86, 2.02, 0.62, 0.38), (2.02, 2.12, 0.38, 0.14)):
        cyl(p if lo > 1.6 else b, r * r1 - 0.008, r * r2, (hi - lo + 0.02) * Q, on((lo + hi) / 2 - 0.01), "y", 16, 1.0 if lo > 1.6 else 0.95, rot=rot)
    cyl(k, r * 0.14, 0.012, 0.07 * Q, on(2.155), "y", 8, 1.0, rot=rot)                      # fuse


def _breech(b, p, g, s, k, x, z, w, h, d, st):
    """The gun's closed end: a square block in a cradle, its round door toward
    the crew (+Z), swung open and hanging when broken."""
    y = SHOULDER - h / 2 - 0.02
    box(b, (w * 0.8, y - h / 2, d * 0.8), (x, (y - h / 2) / 2 + 0.06, z), DARK, bevel=0.02)          # cradle
    for sx in (-1, 1):
        box(b, (0.05, y + 0.06, d * 0.5), (x + sx * (w / 2 + 0.01), (y + 0.06) / 2 + 0.05, z - 0.05), SEAM, bevel=0.015)
        cyl(b, 0.1, 0.1, 0.05, (x + sx * (w / 2 + 0.05), y, z - 0.05), "x", 12, DARK, cap_shade=M)  # trunnions it kicks in
    box(b, (w, h, d), (x, y, z), 0.5, bevel=0.045, inset=0.05)
    box(p, (w + 0.012, 0.06, d + 0.012), (x, y + h * 0.33, z), 1.0)                                  # band in the room's colour
    r = min(w, h) * 0.36
    front = z + d / 2
    torus(b, r + 0.03, 0.035, (x, y, front), "z", 20, 6, DARK)
    if st < 2:
        cyl(b, r, r * 0.92, 0.09, (x, y, front + 0.045), "z", 20, 0.42, cap_shade=0.62)              # the door
        cyl(b, r * 0.4, r * 0.34, 0.06, (x, y, front + 0.115), "z", 12, DARK)
        for i in range(3):
            q = i * math.tau / 3 + 0.5 + st * 0.35
            box(b, (r * 1.3, 0.035, 0.035), (x + math.cos(q) * r * 0.42, y + math.sin(q) * r * 0.42, front + 0.13), 0.95, rot=rz(q))
    else:
        cyl(k, r, r, 0.02, (x, y, front + 0.012), "z", 20, 1.0)                                      # the bore stands open
        cyl(b, r, r * 0.92, 0.09, (x - r * 1.15, y - r * 0.5, front + r * 0.75), "x", 20, SEAM, cap_shade=DARK, rot=rz(0.35))
    box(k, (0.17, 0.11, 0.02), (x + w * 0.27, y - h * 0.36, front + 0.012), 1.0)
    box(s, (0.14, 0.08, 0.01), (x + w * 0.27, y - h * 0.36, front + 0.024), 1.0)                     # rounds
    box(g, (0.08, 0.03, 0.02), (x - w * 0.27, y - h * 0.36, front + 0.014), 1.0)                     # ready lamp
    return y


def gun_cannon(b, p, g, s, k, st=0):
    """The cannon's landmark at its true size, 1.3 m wide, 2.6 m deep: a square
    breech with a fat barrel into the hull (-Z), and beside it one great shell
    point up in its hoist, the same shell as the sign on the floor."""
    box(k, (1.3, 0.06, 2.6), (0, 0.03, 0), 1.0)
    for x in (-0.63, 0.63):
        box(b, (0.04, 0.08, 2.6), (x, 0.04, 0), SEAM)
    y = _breech(b, p, g, s, k, -0.28, 0.55, 0.66, 0.72, 0.95, st)
    for z, r, d in ((-0.02, 0.29, 0.22), (-0.55, 0.23, 0.95), (-1.12, 0.27, 0.3)):                   # barrel in three steps
        cyl(b, r, r, d, (-0.28, y, z), "z", 16, SEAM if d < 0.5 else M, cap_shade=DARK)
    torus(p, 0.235, 0.02, (-0.28, y, -0.75), "z", 16, 4, 1.0)
    box(b, (0.5, y - 0.2, 0.12), (-0.28, (y - 0.2) / 2 + 0.05, -0.95), DARK, bevel=0.02)             # its rest
    for x in (-0.5, -0.06):
        cyl(b, 0.05, 0.05, 0.9, (x, y + 0.25, -0.35), "z", 8, DARK)                                  # recoil cylinders
        cyl(b, 0.032, 0.032, 0.35, (x, y + 0.25, -0.9), "z", 8, 0.95)
    # The hoist: a shoe, two slim rails, one clamp as high as a shoulder.
    X = 0.36
    box(b, (0.52, 0.16, 0.56), (X, 0.13, 0.55), DARK, bevel=0.03)
    for sx in (-1, 1):
        box(b, (0.05, SHOULDER - 0.1, 0.08), (X + sx * 0.255, SHOULDER / 2, 0.42), SEAM, bevel=0.01)
    for h in ((0.62, 1.02) if st == 0 else (0.62,)):
        torus(b, 0.245, 0.025, (X, h, 0.55), "y", 18, 4, DARK)
    _shell(b, p, k, (X, 0.21, 0.55), 0.21, st, 0.2 if st == 2 else 0.07 * st)
    # Two rounds lie ready on the way from the hoist to the breech's far side.
    box(b, (0.46, 0.05, 0.5), (X, 0.36, -0.35), SEAM)
    box(b, (0.42, 0.3, 0.44), (X, 0.19, -0.35), DARK, bevel=0.02)
    for x in ((X - 0.1, X + 0.1) if st < 2 else (X - 0.1,)):
        cyl(b, 0.075, 0.075, 0.34, (x, 0.46, -0.3), "z", 10, 0.62)
        cyl(p, 0.022, 0.075, 0.14, (x, 0.46, -0.54), "z", 10, 1.0)
    if st == 1:
        cyl(b, 0.245, 0.245, 0.03, (X + 0.05, 1.0, 0.56), "y", 18, DARK, rot=rz(-0.28), cap1=False, cap2=False)   # its clamp has slipped
    if st == 2:
        box(b, (0.42, 0.03, 0.3), (0.3, 0.09, 1.1), SEAM, bevel=0.01, rot=ry(0.5))                   # a plate has come off


def gun_cannon_s(b, p, g, s, k, st=0):
    """The small cannon's landmark on one spot: the same shell before a narrow
    breech."""
    box(k, (0.66, 0.06, 0.66), (0, 0.03, 0), 1.0)
    box(b, (0.6, SHOULDER - 0.3, 0.2), (0, (SHOULDER - 0.3) / 2 + 0.05, -0.22), 0.45, bevel=0.03, inset=0.04)
    box(p, (0.61, 0.05, 0.21), (0, SHOULDER - 0.36, -0.22), 1.0)
    box(b, (0.44, 0.14, 0.42), (0, 0.12, 0.08), DARK, bevel=0.025)
    for sx in (-1, 1):
        box(b, (0.04, SHOULDER - 0.2, 0.06), (sx * 0.225, SHOULDER / 2 - 0.05, 0.0), SEAM, bevel=0.01)
    for h in ((0.55, 0.95) if st == 0 else (0.55,)):
        torus(b, 0.2, 0.022, (0, h, 0.08), "y", 16, 4, DARK)
    _shell(b, p, k, (0.12 if st == 2 else 0.0, 0.19, 0.08), 0.17, st, 0.17 if st == 2 else -0.06 * st)
    box(g, (0.1, 0.03, 0.02), (0.2, 0.14, 0.295), 1.0)
    box(k, (0.16, 0.1, 0.02), (-0.2, 0.2, 0.3), 1.0)
    box(s, (0.13, 0.07, 0.01), (-0.2, 0.2, 0.312), 1.0)


def _stack(b, p, g, k, at, y0, top, plates, r, st):
    """A slim lit column with round plates threaded on it that grow smaller
    upward. Broken: dark, its head snapped off, one plate hangs, one lies below."""
    from mathutils import Vector
    x, _, z = at
    h = top - y0
    end = top if st < 2 else y0 + h * 0.62
    cyl(g, r, r, end - y0, (x, (y0 + end) / 2, z), "y", 12, 1.0)                        # the light
    for a in range(3):                                                                 # three rods hold the plates
        q = a * math.tau / 3 + 0.4
        rr = r + 0.045
        cyl(b, 0.014, 0.014, end - y0, (x + math.cos(q) * rr, (y0 + end) / 2, z + math.sin(q) * rr), "y", 6, SEAM)
    for i, (y, pr) in enumerate(plates):
        t = None
        if st == 2 and y > end - 0.05:
            continue
        if (st == 2 and i == 1) or (st == 1 and i in (0, 2)):
            t = rz(0.3 if st == 2 else (0.13 if i == 0 else -0.24))
        c = Vector((x, y, z))
        q = t if t is not None else rz(0)
        cyl(b, pr * 0.9, pr, 0.035, tuple(c + q @ Vector((0, -0.03, 0))), "y", 24, SEAM, rot=q)
        cyl(b, pr, pr, 0.045, tuple(c + q @ Vector((0, 0.01, 0))), "y", 24, 0.78, cap_shade=0.9, rot=q)
        cyl(p, pr * 0.62, pr * 0.62, 0.02, tuple(c + q @ Vector((0, 0.04, 0))), "y", 20, 1.0, rot=q)
        cyl(b, r + 0.075, r + 0.06, 0.05, tuple(c + q @ Vector((0, 0.07, 0))), "y", 12, DARK, rot=q)
    if st < 2:
        cyl(b, r + 0.08, r + 0.03, 0.1, (x, top + 0.04, z), "y", 12, SEAM)              # head
        sphere(b, r + 0.02, (x, top + 0.09, z), 2, M)
    else:
        for a in range(5):                                                             # splinters of the glass
            q = a * 1.26
            cyl(k, 0.03, 0.004, 0.16 + 0.05 * (a % 2), (x + math.cos(q) * r * 0.7, end + 0.06, z + math.sin(q) * r * 0.7), "y", 4, 1.0)


def gun_laser(b, p, g, s, k, st=0):
    """The laser's landmark at its true size, 1.3 m wide, 2.6 m deep: a slim lit
    column with four plates over a round foot, and a thin barrel through lens
    rings from the foot into the hull (-Z)."""
    box(k, (1.3, 0.06, 2.6), (0, 0.03, 0), 1.0)
    for x in (-0.63, 0.63):
        box(b, (0.04, 0.08, 2.6), (x, 0.04, 0), SEAM)
    Z = 0.6
    cyl(b, 0.56, 0.5, 0.14, (0, 0.13, Z), "y", 20, DARK)
    cyl(b, 0.44, 0.40, 0.44, (0, 0.42, Z), "y", 20, M, cap_shade=SEAM)
    torus(p, 0.435, 0.022, (0, 0.55, Z), "y", 20, 4, 1.0)
    for a in range(6):
        q = a * math.tau / 6 + 0.52
        box(b, (0.07, 0.4, 0.1), (math.sin(q) * 0.44, 0.38, Z + math.cos(q) * 0.44), SEAM, bevel=0.012, rot=ry(q))
    box(k, (0.26, 0.15, 0.03), (0, 0.4, Z + 0.43), 1.0)
    box(s, (0.22, 0.11, 0.01), (0, 0.4, Z + 0.45), 1.0)                                # charge
    _stack(b, p, g, k, (0, 0, Z), 0.62, 1.74, ((0.76, 0.52), (1.0, 0.42), (1.25, 0.29), (1.49, 0.21)), 0.085, st)
    # The barrel: thin, through three lens rings, low enough to look over.
    y = 0.46
    cyl(b, 0.09, 0.09, 1.5, (0, y, -0.55), "z", 12, M, cap_shade=SEAM)
    for i, z in enumerate((-0.15, -0.55, -0.95)):
        torus(b, 0.2 - i * 0.02, 0.035, (0, y, z), "z", 18, 5, SEAM)
        torus(g, 0.16 - i * 0.02, 0.018, (0, y, z), "z", 18, 4, 1.0)
        box(b, (0.1, y - 0.2, 0.08), (0, (y - 0.2) / 2 + 0.05, z), DARK)
    for x in (-0.45, 0.45):                                                           # two flat tanks beside it, piped to the foot
        cyl(b, 0.13, 0.13, 0.95, (x, 0.2, -0.65), "z", 14, 0.7, cap_shade=SEAM)
        for z in (-1.0, -0.3):
            torus(b, 0.135, 0.016, (x, 0.2, z), "z", 14, 4, DARK)
        cyl(b, 0.03, 0.03, 0.4, (x, 0.24, 0.0), "z", 6, SEAM)
    if st == 2:
        cyl(b, 0.29, 0.29, 0.045, (0.42, 0.24, Z + 0.52), "y", 24, SEAM, cap_shade=0.6, rot=rz(0.25) @ rx(0.9))   # a plate lies against the foot


def gun_laser_s(b, p, g, s, k, st=0):
    """The small laser's landmark on one spot: the same column."""
    box(k, (0.66, 0.06, 0.66), (0, 0.03, 0), 1.0)
    cyl(b, 0.32, 0.29, 0.1, (0, 0.11, 0), "y", 18, DARK)
    cyl(b, 0.25, 0.23, 0.36, (0, 0.34, 0), "y", 18, M, cap_shade=SEAM)
    torus(p, 0.245, 0.018, (0, 0.45, 0), "y", 18, 4, 1.0)
    box(k, (0.2, 0.13, 0.03), (0, 0.33, 0.245), 1.0)
    box(s, (0.16, 0.09, 0.01), (0, 0.33, 0.265), 1.0)
    cyl(b, 0.055, 0.055, 0.2, (0, 0.36, -0.28), "z", 10, SEAM)
    _stack(b, p, g, k, (0, 0, 0), 0.52, 1.76, ((0.66, 0.32), (0.94, 0.27), (1.22, 0.21), (1.48, 0.155)), 0.065, st)
    if st == 2:
        cyl(b, 0.21, 0.21, 0.04, (0.2, 0.2, 0.3), "y", 20, SEAM, cap_shade=0.6, rot=rx(1.1))


def _burn(bm, st, seed):
    """Worn: soot on some faces and bare pale steel on a few. Broken: burnt all
    over, in patches."""
    import random
    rnd = random.Random(seed)
    spots = [(rnd.uniform(-0.6, 0.6), rnd.uniform(0.3, 1.6), rnd.uniform(-0.3, 1.1)) for _ in range(3)]
    lay = bm.loops.layers.color.active or bm.loops.layers.float_color.active
    if lay is None:
        return
    for f in bm.faces:
        c = f.calc_center_median()
        d = min(math.dist((c.x, c.y, c.z), q) for q in spots)
        m = (0.3 if d < 0.5 else 0.85) if st == 1 else (0.3 if d < 0.5 else 0.55)
        m *= rnd.uniform(0.85, 1.0)
        for l in f.loops:
            v = l[lay]
            l[lay] = (v[0] * m, v[1] * m, v[2] * m, v[3])


# --- Roll-out heroes (vision r3: every room type to the reactor standard) ------
# Single-spot heroes: ~0.9 x 0.9 footprint, back to the wall (-Z), crew +Z.

def o2_unit(b, p, g, s, k):
    """O2 scrubber: two gas bottles, a lit fan housing (fan spins: o2_fan),
    filter grilles toward the crew, a level window."""
    box(k, (0.88, 0.06, 0.8), (0, 0.03, 0), 1.0)
    for x in (-0.3, 0.3):
        cyl(b, 0.13, 0.13, 1.0, (x, 0.56, -0.24), "y", 12, M, cap_shade=SEAM)          # bottles
        sphere(b, 0.13, (x, 1.06, -0.24), 1, M, squash=(1, 0.6, 1), hemi=True)
        torus(p, 0.13, 0.02, (x, 0.8, -0.24), "y", 12, 4, 1.0)                         # paint band
        box(k, (0.05, 0.5, 0.02), (x, 0.5, -0.11), 1.0)
        box(g, (0.03, 0.44, 0.02), (x, 0.5, -0.105), 1.0)                              # gas level
    box(b, (0.62, 0.6, 0.36), (0, 0.42, 0.12), M, bevel=0.02, inset=0.03)              # scrubber body
    tube(b, 0.24, 0.2, 0.08, (0, 0.5, 0.31), "z", 18, SEAM)                             # fan ring
    cyl(g, 0.2, 0.2, 0.01, (0, 0.5, 0.29), "z", 18, 1.0)                               # lit fan well
    for y in (0.2, 0.8):
        box(k, (0.5, 0.04, 0.02), (0, y, 0.305), 1.0)                                  # grille slots
    box(k, (0.22, 0.12, 0.02), (0.18, 0.86, 0.2), 1.0)
    box(s, (0.18, 0.09, 0.01), (0.18, 0.86, 0.21), 1.0)


def o2_fan(b, p, g, s, k):
    """The scrubber's fan blades (spin about Z), sits in o2_unit's ring."""
    cyl(b, 0.05, 0.05, 0.05, (0, 0.5, 0.33), "z", 10, DARK)
    for a in range(5):
        ang = a * math.tau / 5
        box(b, (0.06, 0.17, 0.015), (math.sin(ang) * 0.1, 0.5 + math.cos(ang) * 0.1, 0.33), SEAM,
            rot=Matrix.Rotation(-ang + 0.35, 3, "Z"))


def scope(b, p, g, s, k):
    """Scanner station: a round radar scope on a pedestal under a small mast
    dish. The scope is the screen (sweeps)."""
    box(k, (0.8, 0.06, 0.7), (0, 0.03, 0), 1.0)
    cyl(b, 0.3, 0.34, 0.7, (0, 0.4, 0.05), "y", 16, M, cap_shade=SEAM)                 # pedestal
    cyl(b, 0.36, 0.34, 0.1, (0, 0.8, 0.05), "y", 24, DARK)                             # scope rim
    cyl(k, 0.31, 0.31, 0.02, (0, 0.86, 0.05), "y", 24, 1.0)
    cyl(s, 0.29, 0.29, 0.02, (0, 0.875, 0.05), "y", 24, 1.0)                           # the scope (flat, up)
    torus(p, 0.35, 0.025, (0, 0.86, 0.05), "y", 24, 4, 1.0)
    cyl(b, 0.04, 0.04, 0.6, (0, 1.0, -0.32), "y", 8, SEAM)                              # mast
    cyl(b, 0.02, 0.22, 0.1, (0, 1.36, -0.28), "z", 14, DARK)                           # dish
    sphere(g, 0.035, (0, 1.36, -0.18), 1, 1.0)


def pd_mount(b, p, g, s, k):
    """Point-defence feed: a drum magazine on a ring, twin short barrels
    to the wall, a belt chute, a ready lamp."""
    box(k, (0.86, 0.06, 0.86), (0, 0.03, 0), 1.0)
    cyl(b, 0.38, 0.34, 0.24, (0, 0.15, 0), "y", 14, DARK, cap_shade=SEAM)
    cyl(b, 0.3, 0.3, 0.42, (0, 0.55, 0.05), "x", 16, M, cap_shade=SEAM)                # drum on its side
    torus(p, 0.3, 0.025, (0.0, 0.55, 0.05), "x", 16, 4, 1.0)
    for x in (-0.09, 0.09):
        tube(b, 0.05, 0.03, 0.45, (x, 0.62, -0.32), "z", 10, SEAM)                     # barrels
    box(b, (0.14, 0.34, 0.12), (0.28, 0.45, 0.2), SEAM)                                 # belt chute
    box(g, (0.06, 0.03, 0.02), (-0.2, 0.8, 0.22), 1.0)
    box(k, (0.2, 0.12, 0.02), (0.0, 0.32, 0.26), 1.0)
    box(s, (0.17, 0.09, 0.01), (0.0, 0.32, 0.27), 1.0)


def clone_vat(b, p, g, s, k):
    """Clone vat: a tall lit glass column on a base, cabling to the wall."""
    cyl(b, 0.38, 0.4, 0.16, (0, 0.08, 0), "y", 18, DARK)
    cyl(b, 0.34, 0.34, 0.1, (0, 0.21, 0), "y", 18, M, cap_shade=SEAM)
    cyl(g, 0.24, 0.24, 0.9, (0, 0.71, 0), "y", 18, 1.0)                                # lit fluid
    for a in range(6):
        ang = a * math.tau / 6
        box(b, (0.04, 0.95, 0.04), (math.cos(ang) * 0.28, 0.71, math.sin(ang) * 0.28), SEAM)
    cyl(b, 0.34, 0.3, 0.14, (0, 1.22, 0), "y", 18, M, cap_shade=SEAM)
    torus(p, 0.34, 0.02, (0, 1.16, 0), "y", 18, 4, 1.0)
    tube(b, 0.05, 0.03, 0.4, (0, 1.26, -0.4), "z", 8, SEAM)


def pod_tube(b, p, g, s, k):
    """Escape pod launch tube: a round hatch ring on the floor with a lit
    rim, a release lever post and hazard paint."""
    cyl(b, 0.44, 0.44, 0.1, (0, 0.05, 0), "y", 20, M, cap_shade=SEAM)
    cyl(k, 0.3, 0.3, 0.02, (0, 0.105, 0), "y", 20, 1.0)
    torus(g, 0.36, 0.02, (0, 0.11, 0), "y", 20, 4, 1.0)                                # lit rim
    for a in range(4):
        ang = a * math.tau / 4 + math.pi / 4
        box(p, (0.12, 0.02, 0.05), (math.cos(ang) * 0.4, 0.11, math.sin(ang) * 0.4), 1.0, rot=ry(-ang))
    box(b, (0.08, 0.9, 0.08), (0.36, 0.45, -0.34), SEAM)                                # lever post
    box(p, (0.12, 0.16, 0.1), (0.36, 0.92, -0.34), 1.0)
    cyl(b, 0.12, 0.12, 0.3, (0, 0.24, 0), "y", 12, DARK)                                # hatch wheel hub
    torus(b, 0.2, 0.02, (0, 0.38, 0), "y", 16, 4, SEAM)


def telepad(b, p, g, s, k):
    """Teleporter: a round lit pad under an emitter arm."""
    cyl(b, 0.42, 0.44, 0.1, (0, 0.05, 0.05), "y", 20, M, cap_shade=SEAM)
    cyl(g, 0.32, 0.32, 0.01, (0, 0.105, 0.05), "y", 20, 1.0)                           # lit pad
    torus(p, 0.4, 0.02, (0, 0.1, 0.05), "y", 20, 4, 1.0)
    box(b, (0.14, 1.3, 0.14), (0, 0.65, -0.4), M)                                       # column
    box(b, (0.12, 0.1, 0.48), (0, 1.3, -0.18), SEAM)                                    # arm
    cyl(b, 0.16, 0.1, 0.1, (0, 1.22, 0.05), "y", 14, DARK)
    cyl(g, 0.09, 0.09, 0.01, (0, 1.165, 0.05), "y", 14, 1.0)                           # emitter eye


def winch(b, p, g, s, k):
    """Tractor / hook winch: a cable drum between two cheeks, a motor, the
    cable to the wall."""
    box(k, (0.86, 0.06, 0.7), (0, 0.03, 0), 1.0)
    for x in (-0.36, 0.36):
        box(b, (0.08, 0.7, 0.56), (x, 0.38, 0), M, bevel=0.015)
    cyl(b, 0.24, 0.24, 0.62, (0, 0.5, 0), "x", 18, DARK)                               # drum
    for x in (-0.2, -0.07, 0.07, 0.2):
        torus(b, 0.25, 0.02, (x, 0.5, 0), "x", 18, 4, SEAM)                            # cable wraps
    box(p, (0.82, 0.05, 0.08), (0, 0.76, 0.24), 1.0)
    cyl(b, 0.14, 0.14, 0.24, (0.52, 0.32, 0), "x", 12, M)                               # motor
    box(g, (0.02, 0.06, 0.12), (0.645, 0.32, 0), 1.0)
    tube(b, 0.03, 0.02, 0.5, (0, 0.6, -0.4), "z", 8, SEAM)                              # cable out


def refinery(b, p, g, s, k):
    """Ore processor: a hopper over a crusher drum, a hot glow slot, an
    output chute toward the crew."""
    box(k, (0.86, 0.06, 0.86), (0, 0.03, 0), 1.0)
    box(b, (0.7, 0.5, 0.6), (0, 0.3, -0.08), M, bevel=0.02, inset=0.03)                # crusher body
    cyl(b, 0.42, 0.22, 0.4, (0, 0.78, -0.12), "y", 4, SEAM, cap_shade=DARK)            # hopper
    box(k, (0.46, 0.06, 0.03), (0, 0.32, 0.225), 1.0)
    box(g, (0.42, 0.04, 0.02), (0, 0.32, 0.23), 1.0)                                   # hot slot
    box(b, (0.3, 0.1, 0.36), (0, 0.12, 0.36), SEAM)                                     # output chute
    box(p, (0.72, 0.05, 0.62), (0, 0.56, -0.08), 1.0)


def drone_bay(b, p, g, s, k):
    """Drone rack: a stand in the middle for the drone you start, and round its
    foot two low nests for the spares, seen from every side past it. BayRack sets
    the bodies in and lights the rings. The third gap is the battery socket's."""
    cyl(b, 0.68, 0.68, 0.06, (0, 0.03, 0), "y", 24, DARK)                               # foot plate
    cyl(b, 0.62, 0.66, 0.14, (0, 0.13, 0), "y", 24, SEAM)                               # drum
    cyl(b, 0.66, 0.66, 0.04, (0, 0.22, 0), "y", 24, M)                                  # its top
    cyl(b, 0.20, 0.26, 0.36, (0, 0.42, 0), "y", 16, SEAM)                               # stand
    cyl(b, 0.37, 0.30, 0.06, (0, 0.63, 0), "y", 24, M)                                  # its plate
    cyl(k, 0.335, 0.335, 0.012, (0, 0.664, 0), "y", 24, 1.0)
    torus(p, 0.355, 0.016, (0, 0.665, 0), "y", 24, 4, 1.0)
    for a in (math.radians(180), math.radians(60)):                                    # where BayRack.NESTS are
        t = ry(a)
        at = lambda x, y, z: tilt((0, 0, 0), t, (x, y, z))
        box(k, (0.34, 0.012, 0.24), at(0, 0.247, -0.50), 1.0, rot=t)                    # the nest
        for x in (-0.19, 0.19):
            box(b, (0.035, 0.10, 0.22), at(x, 0.29, -0.50), M, bevel=0.012, rot=t)      # its cheeks


def clamp(b, p, g, s, k):
    """Dock / yard clamp: a hydraulic arm folded to the wall, jaw and pistons,
    hazard paint."""
    box(k, (0.8, 0.06, 0.7), (0, 0.03, 0), 1.0)
    box(b, (0.5, 0.3, 0.5), (0, 0.18, -0.15), M, bevel=0.02)
    cyl(b, 0.12, 0.12, 0.6, (0, 0.6, -0.2), "y", 10, SEAM)                              # piston
    box(b, (0.2, 0.18, 0.62), (0, 0.95, 0.0), M)                                        # arm
    for x in (-0.12, 0.12):
        box(b, (0.06, 0.32, 0.12), (x, 0.8, 0.3), DARK)                                 # jaw
    box(p, (0.22, 0.05, 0.64), (0, 1.05, 0.0), 1.0)
    box(g, (0.06, 0.03, 0.02), (0.18, 0.3, 0.1), 1.0)


def locker(b, p, g, s, k):
    """Airlock suit locker: two pressure suits behind glass, a lit cycle
    lamp, hazard band."""
    box(b, (0.92, 0.08, 0.44), (0, 0.04, -0.2), M)                                     # sill
    box(b, (0.92, 0.1, 0.44), (0, 1.25, -0.2), M)                                      # lintel
    for x in (-0.43, 0.43):
        box(b, (0.06, 1.3, 0.44), (x, 0.65, -0.2), M, bevel=0.01)                      # cheeks
    box(k, (0.84, 1.14, 0.02), (0, 0.65, -0.4), 1.0)                                   # dark back: open front
    for x in (-0.2, 0.2):
        sphere(b, 0.11, (x, 0.98, -0.05), 1, 0.9)                                       # helmet
        box(k, (0.12, 0.06, 0.02), (x, 0.98, 0.05), 1.0)
        box(b, (0.26, 0.42, 0.16), (x, 0.66, -0.06), 0.9)                               # torso
        box(p, (0.26, 0.04, 0.17), (x, 0.6, -0.06), 1.0)
    box(g, (0.5, 0.03, 0.02), (0, 1.18, 0.03), 1.0)                                    # cycle lamp
    box(p, (0.92, 0.06, 0.02), (0, 0.1, 0.03), 1.0)


def foam_tank(b, p, g, s, k):
    """Fire station: a big foam tank with a hose reel and a red lamp."""
    cyl(b, 0.2, 0.2, 1.0, (-0.2, 0.55, -0.2), "y", 14, M, cap_shade=SEAM)
    torus(p, 0.2, 0.025, (-0.2, 0.75, -0.2), "y", 14, 4, 1.0)
    torus(p, 0.2, 0.025, (-0.2, 0.4, -0.2), "y", 14, 4, 1.0)
    cyl(b, 0.2, 0.2, 0.12, (0.22, 0.7, -0.22), "z", 16, DARK)                          # hose reel
    torus(b, 0.15, 0.03, (0.22, 0.7, -0.15), "z", 16, 4, SEAM)
    box(g, (0.08, 0.08, 0.03), (0.22, 1.05, -0.3), 1.0)


def jump_core(b, p, g, s, k):
    """Jump drive: a lit lens core held in a frame of rails; its ring
    (jump_ring) spins round it."""
    cyl(b, 0.4, 0.42, 0.14, (0, 0.07, 0), "y", 16, DARK)
    cyl(b, 0.3, 0.32, 0.2, (0, 0.24, 0), "y", 16, M, cap_shade=SEAM)
    torus(p, 0.32, 0.025, (0, 0.34, 0), "y", 16, 4, 1.0)
    sphere(g, 0.16, (0, 0.72, 0), 2, 1.0, squash=(1, 1.3, 1))                          # the core
    for a in range(4):
        ang = a * math.tau / 4
        box(b, (0.04, 0.8, 0.04), (math.cos(ang) * 0.3, 0.72, math.sin(ang) * 0.3), SEAM)
    cyl(b, 0.32, 0.3, 0.08, (0, 1.14, 0), "y", 16, M, cap_shade=SEAM)


def jump_ring(b, p, g, s, k):
    """The jump drive's spinning gyro ring (tilted, so the spin reads)."""
    t = rx(0.5)
    torus(b, 0.42, 0.03, (0, 0.72, 0), "y", 24, 6, M)
    for a in range(4):
        ang = a * math.tau / 4
        sphere(g, 0.04, (math.cos(ang) * 0.42, 0.72, math.sin(ang) * 0.42), 1, 1.0)


def crates(b, p, g, s, k):
    """Cargo hero: a pallet with strapped crates and a lit tag (2 x 2 m)."""
    box(k, (1.7, 0.1, 1.5), (0, 0.05, 0), 1.0)                                          # pallet
    for (x, z, w, h, d) in ((-0.42, -0.3, 0.74, 0.62, 0.74), (0.4, -0.32, 0.7, 0.5, 0.7),
                            (-0.4, 0.42, 0.7, 0.44, 0.56), (0.42, 0.4, 0.66, 0.7, 0.6),
                            (-0.4, -0.3, 0.56, 0.36, 0.56)):
        y = 0.1 + h / 2 if (x, z) != (-0.4, -0.3) else 0.72 + h / 2
        box(b, (w, h, d), (x, y, z), 0.72, bevel=0.02, inset=0.03)
        box(p, (w + 0.01, 0.05, d + 0.01), (x, y + h * 0.2, z), 1.0)                  # strap
    box(g, (0.16, 0.08, 0.02), (0.42, 0.6, 0.705), 1.0)                                # cargo tag lamp


def rocket_rack(b, p, g, s, k):
    """Rocket room hero (2 x 2 m): a loader rack of upright rockets with
    painted warheads, a rail hoist over them, a lit arming strip."""
    box(k, (1.8, 0.08, 1.4), (0, 0.04, -0.1), 1.0)
    box(b, (1.7, 0.16, 1.2), (0, 0.16, -0.1), DARK)
    for i in range(4):
        for j in range(2):
            x = -0.6 + i * 0.4
            z = -0.4 + j * 0.5
            cyl(b, 0.11, 0.11, 0.8, (x, 0.64, z), "y", 12, 0.9)                         # rocket body
            cyl(p, 0.11, 0.0, 0.26, (x, 1.17, z), "y", 12, 1.0)                         # warhead
            for a in range(3):
                ang = a * math.tau / 3
                box(b, (0.02, 0.16, 0.08), (x + math.cos(ang) * 0.12, 0.32, z + math.sin(ang) * 0.12), DARK, rot=ry(-ang))
    for x in (-0.86, 0.86):
        box(b, (0.08, 1.5, 0.08), (x, 0.75, -0.65), SEAM)
    box(b, (1.8, 0.1, 0.1), (0, 1.5, -0.65), SEAM)                                      # hoist rail
    box(g, (1.5, 0.03, 0.02), (0, 0.25, 0.51), 1.0)                                    # arming strip


def holo_table(b, p, g, s, k):
    """Control room hero (2 x 2 m): a tactical table with a lit map top and
    rim keys."""
    box(k, (1.3, 0.08, 1.0), (0, 0.04, 0), 1.0)
    box(b, (1.2, 0.7, 0.9), (0, 0.4, 0), M, bevel=0.03, inset=0.04)
    box(b, (1.36, 0.08, 1.06), (0, 0.79, 0), SEAM, bevel=0.015)
    box(k, (1.2, 0.02, 0.9), (0, 0.835, 0), 1.0)
    box(s, (1.12, 0.01, 0.82), (0, 0.85, 0), 1.0)                                      # map top
    box(p, (1.38, 0.04, 0.02), (0, 0.72, 0.54), 1.0)
    for i in range(6):
        box(g, (0.07, 0.02, 0.03), (-0.45 + i * 0.18, 0.84, 0.5), 1.0)


def engine_block(b, p, g, s, k):
    """Thruster hero (2 x 2 m, stretched to the nozzle cluster): the engine
    casing seen from above: a glowing combustion slot under dark ribs, two
    turbine caps with lit fans, fuel feeds from the crew side (+Z), hazard
    paint. The nozzle end is -Z (toward the hull)."""
    box(k, (1.9, 0.08, 1.9), (0, 0.04, 0), 1.0)
    box(b, (1.76, 0.82, 1.7), (0, 0.49, -0.08), DARK, bevel=0.03)                     # casing
    for x in (-0.88, 0.88):
        for z in (-0.6, -0.1, 0.4):
            box(b, (0.06, 0.7, 0.16), (x, 0.45, z), SEAM)                              # side ribs
    box(b, (1.6, 0.06, 1.5), (0, 0.93, -0.12), M, bevel=0.015)                         # top plate
    box(k, (0.5, 0.03, 1.3), (-0.42, 0.965, -0.15), 1.0)
    box(g, (0.42, 0.02, 1.22), (-0.42, 0.97, -0.15), 1.0)                              # combustion slot
    for z in range(7):
        box(b, (0.56, 0.05, 0.05), (-0.42, 0.995, -0.72 + z * 0.19), DARK)            # ribs over it
    for z in (-0.5, 0.2):
        cyl(b, 0.3, 0.3, 0.1, (0.45, 1.0, z), "y", 18, SEAM)                           # turbine caps
        tube(b, 0.26, 0.2, 0.04, (0.45, 1.06, z), "y", 18, M)
        cyl(g, 0.2, 0.2, 0.01, (0.45, 1.05, z), "y", 18, 1.0)                          # lit fan well
        for a in range(4):
            box(b, (0.36, 0.02, 0.05), (0.45, 1.07, z), DARK, rot=ry(a * math.pi / 4))
    box(p, (1.78, 0.06, 0.04), (0, 0.7, 0.785), 1.0)                                   # hazard band
    for x in (-0.5, 0.0, 0.5):
        tube(b, 0.06, 0.04, 0.2, (x, 0.35, 0.88), "z", 10, SEAM)                       # fuel feeds
        box(b, (0.16, 0.16, 0.06), (x, 0.35, 0.96), M)
        box(g, (0.05, 0.02, 0.02), (x, 0.46, 0.97), 1.0)


# --- r5: wall identity pieces for the 1-cell gun rooms (vision: a boarder
# must know which gun room they stand in). Back to the wall (-Z), 1.0 wide.

def veil(b, p, g, s, k):
    """Cloak generator: the part's five dark mirror blades, chest high, falling
    towards the walkway (+z), so that all five lamps are seen from there. The shade of a lamp is its number, counted from the
    back (cloak_lamps.gdshader): the room shows how far the rest has come."""
    from mathutils import Vector
    box(b, (0.92, 0.12, 0.98), (0, 0.06, 0), DARK, bevel=0.02)
    box(p, (0.94, 0.03, 0.06), (0, 0.105, -0.47), 1.0)
    for x in (-0.4, 0.4):
        box(b, (0.07, 0.14, 0.92), (x, 0.17, 0), M, bevel=0.01)
    for i, z in enumerate((-0.36, -0.18, 0.0, 0.17, 0.33)):
        f = 1.0 - i * 0.16
        wide, tall = 0.84 * f, 0.86 * f
        foot = Vector((0, 0.13, z))
        for q in (-1, 0, 1):
            turn = rx(0.12) @ ry(q * 0.42)
            at = Vector((q * wide * 0.32, 0, abs(q) * wide * 0.055))
            box(k, (wide * 0.35, tall, 0.025), foot + rx(0.12) @ (at + Vector((0, tall / 2, 0))), 1.0, rot=turn)
            box(g, (wide * 0.35, 0.045, 0.05), foot + rx(0.12) @ (at + Vector((0, tall + 0.015, 0))), 1.0 - 0.1 * i, rot=turn)


def ion_coil(b, p, g, s, k):
    """Ion: a tall coil stack, lit windings, insulator caps."""
    box(b, (0.9, 0.08, 0.42), (0, 0.04, -0.02), DARK)
    for x in (-0.24, 0.24):
        cyl(b, 0.1, 0.1, 1.0, (x, 0.58, -0.04), "y", 10, SEAM)
        for i in range(6):
            torus(g if i % 2 == 0 else b, 0.15, 0.03, (x, 0.25 + i * 0.13, -0.04), "y", 14, 4, 1.0 if i % 2 == 0 else M)
        cyl(p, 0.13, 0.08, 0.12, (x, 1.14, -0.04), "y", 10, 1.0)
    box(b, (0.6, 0.06, 0.08), (0, 1.0, -0.04), DARK)


def emp_fork(b, p, g, s, k):
    """EMP: a capacitor bank with a two-prong discharge fork on top."""
    box(b, (0.9, 0.62, 0.4), (0, 0.31, -0.02), M, bevel=0.02, inset=0.03)
    for i in range(3):
        box(g, (0.2, 0.03, 0.01), (-0.28 + i * 0.28, 0.45, 0.185), 1.0)
    box(p, (0.92, 0.05, 0.42), (0, 0.6, -0.02), 1.0)
    for x in (-0.2, 0.2):
        cyl(b, 0.035, 0.035, 0.5, (x, 0.88, -0.02), "y", 8, SEAM)
        sphere(g, 0.06, (x, 1.15, -0.02), 1, 1.0)
    box(b, (0.46, 0.05, 0.05), (0, 0.68, -0.02), DARK)


def bomb_cradle(b, p, g, s, k):
    """Bomb bays: three fat bombs lying in a cradle, painted bands."""
    box(b, (0.94, 0.1, 0.44), (0, 0.05, -0.02), DARK)
    for x in (-0.42, 0.42):
        box(b, (0.06, 0.9, 0.44), (x, 0.45, -0.02), SEAM)
    for y in (0.28, 0.66):
        box(b, (0.84, 0.04, 0.4), (0, y - 0.13, -0.02), SEAM)
        for x in ((-0.2, 0.2) if y < 0.5 else (0.0,)):
            sphere(b, 0.15, (x, y, -0.02), 2, 0.4, squash=(1, 1, 1.25))
            torus(p, 0.15, 0.025, (x, y, -0.02), "z", 14, 4, 1.0)
            cyl(b, 0.05, 0.05, 0.1, (x, y + 0.16, -0.02), "y", 8, DARK)
    box(g, (0.3, 0.03, 0.02), (0, 0.98, 0.19), 1.0)


def probe_tube(b, p, g, s, k):
    """Probe launcher: a probe standing in a glass launch tube."""
    box(b, (0.9, 0.1, 0.44), (0, 0.05, -0.02), DARK)
    cyl(b, 0.24, 0.24, 0.08, (0, 0.14, -0.02), "y", 16, M)
    cyl(b, 0.24, 0.24, 0.08, (0, 1.16, -0.02), "y", 16, M)
    for a in range(4):
        ang = a * math.tau / 4 + math.pi / 4
        box(b, (0.03, 1.0, 0.03), (math.cos(ang) * 0.22, 0.65, -0.02 + math.sin(ang) * 0.22), SEAM)
    cyl(b, 0.09, 0.09, 0.5, (0, 0.55, -0.02), "y", 12, 0.9)                            # probe body
    cyl(p, 0.09, 0.0, 0.16, (0, 0.88, -0.02), "y", 12, 1.0)
    for a in range(3):
        ang = a * math.tau / 3
        box(b, (0.02, 0.12, 0.1), (math.cos(ang) * 0.1, 0.36, -0.02 + math.sin(ang) * 0.1), DARK, rot=ry(-ang))
    cyl(b, 0.006, 0.006, 0.18, (0.05, 1.02, -0.02), "y", 4, DARK)                      # antenna
    sphere(g, 0.025, (0.05, 1.11, -0.02), 1, 1.0)
    torus(g, 0.24, 0.015, (0, 0.2, -0.02), "y", 16, 4, 1.0)
    box(k, (0.3, 0.16, 0.02), (0.32, 0.7, 0.19), 1.0)
    box(s, (0.26, 0.12, 0.01), (0.32, 0.7, 0.2), 1.0)


def prism_stand(b, p, g, s, k):
    """Prism: a lit triangular crystal on a clamp stand."""
    box(b, (0.9, 0.5, 0.4), (0, 0.25, -0.02), M, bevel=0.02)
    box(p, (0.92, 0.05, 0.42), (0, 0.48, -0.02), 1.0)
    cyl(b, 0.05, 0.05, 0.2, (0, 0.6, -0.02), "y", 8, SEAM)
    cyl(g, 0.15, 0.15, 0.36, (0, 0.88, -0.02), "y", 3, 1.0)                           # triangular crystal
    for y in (0.7, 1.06):
        cyl(b, 0.17, 0.17, 0.04, (0, y, -0.02), "y", 3, DARK)


def lens_wall(b, p, g, s, k):
    """Aperture: an iris lens set in a wall frame."""
    box(b, (0.9, 1.1, 0.2), (0, 0.6, -0.12), M, bevel=0.02)
    cyl(b, 0.36, 0.36, 0.12, (0, 0.65, 0.0), "z", 24, DARK)
    cyl(g, 0.16, 0.16, 0.02, (0, 0.65, 0.065), "z", 24, 1.0)
    for a in range(6):
        ang = a * math.tau / 6
        box(b, (0.2, 0.05, 0.02), (math.cos(ang) * 0.24, 0.65 + math.sin(ang) * 0.24, 0.07), SEAM,
            rot=Matrix.Rotation(ang + 1.2, 3, "Z"))
    torus(p, 0.36, 0.025, (0, 0.65, 0.06), "z", 24, 4, 1.0)


def stun_coil(b, p, g, s, k):
    """Stunner: a spark gap between two ball electrodes on a box."""
    box(b, (0.9, 0.6, 0.4), (0, 0.3, -0.02), M, bevel=0.02, inset=0.03)
    box(p, (0.92, 0.05, 0.42), (0, 0.58, -0.02), 1.0)
    for x in (-0.24, 0.24):
        cyl(b, 0.04, 0.04, 0.4, (x, 0.8, -0.02), "y", 8, SEAM)
        sphere(b, 0.09, (x, 1.04, -0.02), 1, M)
    box(g, (0.32, 0.02, 0.02), (0, 1.04, -0.02), 1.0)                                  # the spark
    for y in (0.2, 0.4):
        box(g, (0.08, 0.04, 0.01), (0.3, y, 0.185), 1.0)


def rack_shelves(b, p, g, s, k):
    """Storage hero (2 x 2 m): two tall pallet racks with boxes on three
    shelves and a lit aisle tag; reads as shelving, not loose crates."""
    for z in (-0.5, 0.5):
        for x in (-0.82, 0.0, 0.82):
            box(p if x == 0.0 else b, (0.07, 1.5, 0.07), (x, 0.75, z - 0.25), 1.0 if x == 0.0 else SEAM)
            box(p if x == 0.0 else b, (0.07, 1.5, 0.07), (x, 0.75, z + 0.25), 1.0 if x == 0.0 else SEAM)
        for y in (0.1, 0.62, 1.14):
            box(b, (1.72, 0.05, 0.56), (0, y, z), DARK)
            for i, x in enumerate((-0.6, -0.2, 0.22, 0.6)):
                h = 0.28 + 0.12 * ((i + int(y * 10)) % 3)
                if (i + int(y * 10)) % 4 != 3:
                    box(b, (0.34, h, 0.44), (x, y + 0.025 + h / 2, z), 0.72, bevel=0.015)
        box(g, (0.16, 0.06, 0.02), (0, 1.38, z + 0.29), 1.0)


def tool_wall(b, p, g, s, k):
    """Mending bay's wall: a bench under a board with big hand tools on it, a
    painted toolbox. Back to the wall (-Z), 1.0 wide. Nothing on it is lit."""
    box(b, (0.98, 0.50, 0.44), (0, 0.27, 0), M, bevel=0.015, inset=0.02)
    box(k, (0.92, 0.04, 0.36), (0, 0.02, 0), 1.0)
    box(b, (1.0, 0.05, 0.46), (0, 0.545, 0), SEAM)                                      # bench top
    t = rx(-0.65)                                                                       # board leans back: seen from above
    c = (0, 0.80, -0.02)
    box(k, (0.96, 0.62, 0.03), c, 1.0, rot=t)
    def on(x, y):
        return tilt(c, t, (x, y, 0.03))
    box(b, (0.50, 0.17, 0.05), on(0.10, 0.0), 1.0, rot=t)                              # one wrench, as wide as the board:
    box(p, (0.24, 0.19, 0.06), on(0.27, 0.0), 1.0, rot=t)                              # painted grip,
    box(b, (0.16, 0.44, 0.05), on(-0.20, 0.0), 1.0, rot=t)                             # head,
    for sy in (-1, 1):
        box(b, (0.17, 0.14, 0.05), on(-0.35, sy * 0.15), 1.0, rot=t)                   # jaw
    box(p, (0.30, 0.13, 0.13), (0.30, 0.10, 0.27), 1.0, bevel=0.015)                   # toolbox
    box(k, (0.15, 0.04, 0.05), (0.30, 0.18, 0.27), 1.0)


def boot_rack(b, p, g, s, k):
    """Watch bay's wall: heavy boots in pairs on a step, two tall shields with
    a viewing slit behind them. Back to the wall (-Z), 1.0 wide."""
    box(b, (0.98, 0.10, 0.46), (0, 0.05, 0), SEAM, bevel=0.015)
    box(b, (0.98, 0.36, 0.16), (0, 0.24, -0.14), SEAM)
    t = rx(-0.60)
    for x in (-0.25, 0.25):
        c = (x, 0.72, 0.0)
        box(p, (0.42, 0.62, 0.05), c, 1.0, bevel=0.02, rot=t)                          # shield
        box(b, (0.46, 0.05, 0.06), tilt(c, t, (0, 0.31, 0)), M, rot=t)
        box(k, (0.28, 0.09, 0.02), tilt(c, t, (0, 0.14, 0.03)), 1.0, rot=t)            # slit
        for sx in (-1, 1):
            xx = x + sx * 0.10
            box(k, (0.14, 0.05, 0.28), (xx, 0.125, 0.12), 1.0)                         # sole
            box(b, (0.13, 0.09, 0.25), (xx, 0.19, 0.12), 0.62, bevel=0.02)             # foot
            box(b, (0.13, 0.17, 0.13), (xx, 0.29, 0.06), 0.62, bevel=0.02)             # shaft
            box(k, (0.09, 0.02, 0.09), (xx, 0.38, 0.06), 1.0)


def _grille(b, k):
    """A locker behind bars: what is in it feeds the machine, nobody takes it out."""
    box(b, (0.98, 1.10, 0.06), (0, 0.55, -0.19), DARK)
    box(b, (0.98, 0.10, 0.44), (0, 0.05, 0), SEAM, bevel=0.015)
    box(b, (0.98, 0.08, 0.44), (0, 1.08, 0), M, bevel=0.015)
    for x in (-0.47, 0.47):
        box(b, (0.05, 1.0, 0.44), (x, 0.56, 0), SEAM)
    for i in range(6):
        cyl(b, 0.016, 0.016, 0.96, (-0.35 + i * 0.14, 0.56, 0.20), "y", 6, 0.62)
    for y in (0.36, 0.76):
        box(b, (0.94, 0.03, 0.02), (0, y, 0.20), 0.62)


def flak_drums(b, p, g, s, k):
    """Guard bay's wall: two fat flak drums behind bars. Back to the wall (-Z)."""
    for x in (-0.23, 0.23):
        cyl(b, 0.21, 0.21, 0.24, (x, 0.56, -0.02), "z", 16, 0.42)
        cyl(k, 0.17, 0.17, 0.012, (x, 0.56, 0.105), "z", 16, 1.0)
        cyl(b, 0.07, 0.07, 0.03, (x, 0.56, 0.12), "z", 8, 0.5)
    _grille(b, k)


def ammo_drums(b, p, g, s, k):
    """Fighting bay's wall: plain ammunition drums, six on two boards, behind bars."""
    for y in (0.12, 0.60):
        box(b, (0.90, 0.03, 0.34), (0, y, -0.02), SEAM)
        for x in (-0.29, 0.0, 0.29):
            cyl(b, 0.125, 0.125, 0.34, (x, y + 0.19, -0.02), "y", 14, 0.42, cap_shade=0.5)
            cyl(k, 0.128, 0.128, 0.03, (x, y + 0.27, -0.02), "y", 14, 1.0)
    _grille(b, k)


def _tray(b, k, w, d, x, y, z):
    """An open tray: dark well, pale rim. y = its floor."""
    box(k, (w, 0.02, d), (x, y - 0.01, z), 1.0)
    for sx in (-1, 1):
        box(b, (0.022, 0.09, d), (x + sx * (w / 2 - 0.011), y + 0.035, z), 1.0)
    for sz in (-1, 1):
        box(b, (w, 0.09, 0.03), (x, y + 0.035, z + sz * (d / 2 - 0.015)), 1.0)


def stock_rack(b, p, g, s, k):
    """Big storage's hero, true metres (1.33 x 1.33): a table of 2 x 4 trays, all
    at one height, so you see into every one from all four sides. StockShelf puts
    in what the ship really has."""
    box(b, (1.30, 0.70, 1.22), (0, 0.41, 0), 0.62, bevel=0.015)
    box(k, (1.20, 0.06, 1.12), (0, 0.03, 0), 1.0)
    box(p, (1.36, 0.06, 1.28), (0, 0.81, 0), 1.0)
    for z in (0.32, -0.32):
        for i in range(4):
            _tray(b, k, 0.325, 0.60, (i - 1.5) * 0.325, 0.86, z)
        for i in range(1, 4):
            box(k, (0.02, 0.56, 0.012), ((i - 2) * 0.325, 0.42, math.copysign(0.612, z)), 1.0)


def stock_bin(b, p, g, s, k):
    """An open crate on a foot for a corner of the one-cell storage, true metres.
    Deep, so an empty one is a box with nothing in it and not a table; the rim
    stays where it was, so from every side you look into it over the near wall."""
    box(b, (0.52, 0.08, 0.52), (0, 0.04, 0), SEAM, bevel=0.015)
    box(b, (0.30, 0.44, 0.30), (0, 0.28, 0), 0.62, bevel=0.02)
    box(b, (0.60, 0.05, 0.60), (0, 0.655, 0), 0.62)
    box(k, (0.55, 0.012, 0.55), (0, 0.686, 0), 1.0)
    for i in (-1, 1):   # slats on the crate's floor
        box(b, (0.55, 0.012, 0.07), (0, 0.694, i * 0.14), 0.40)
    for sx, sz in ((0, 1), (0, -1), (1, 0), (-1, 0)):
        lx, lz = (0.62, 0.03) if sx == 0 else (0.03, 0.56)
        box(b, (lx, 0.46, lz), (sx * 0.295, 0.75, sz * 0.295), 0.80)
        box(p, (lx + (0.03 if sx == 0 else 0.03), 0.05, lz + 0.03), (sx * 0.295, 1.0, sz * 0.295), 1.0)
    for x in (-0.30, 0.30):
        for z in (-0.30, 0.30):
            box(b, (0.07, 0.47, 0.07), (x, 0.75, z), 0.55)


def gear_wall(b, p, g, s, k):
    """Grinder room's wall: the drive train behind an open cover, three meshing
    wheels on fixed axles. Back to the wall (-Z), 1.0 wide. Nothing is lit."""
    box(b, (0.98, 1.02, 0.10), (0, 0.55, -0.16), DARK, bevel=0.015)
    box(b, (0.98, 0.10, 0.34), (0, 0.05, -0.04), SEAM, bevel=0.015)
    for x, y, r, n in ((-0.20, 0.62, 0.25, 12), (0.21, 0.80, 0.16, 8), (0.21, 0.40, 0.18, 9)):
        cyl(b, r, r, 0.10, (x, y, -0.04), "z", 24, 0.55)
        cyl(k, r * 0.62, r * 0.62, 0.012, (x, y, 0.016), "z", 20, 1.0)
        cyl(b, r * 0.30, r * 0.30, 0.10, (x, y, 0.0), "z", 10, M)
        for a in range(n):
            t = a * math.tau / n
            box(b, (0.055, 0.075, 0.09), (x + math.cos(t) * (r + 0.02), y + math.sin(t) * (r + 0.02), -0.04), 0.62, rot=rz(t - math.pi / 2))
    box(p, (0.98, 0.05, 0.06), (0, 1.06, -0.13), 1.0)


def pulley_wall(b, p, g, s, k):
    """Saw room's wall: a guard frame with two belt wheels and the belt round
    them, bolted down. Back to the wall (-Z), 1.0 wide. Nothing is lit."""
    box(b, (0.98, 0.94, 0.08), (0, 0.51, -0.17), SEAM, bevel=0.015)
    box(b, (0.98, 0.10, 0.34), (0, 0.05, -0.04), DARK, bevel=0.015)
    for x, r in ((-0.27, 0.19), (0.27, 0.13)):
        cyl(b, r, r, 0.10, (x, 0.56, -0.07), "z", 20, 0.62)
        cyl(p, r * 0.45, r * 0.45, 0.03, (x, 0.56, -0.01), "z", 10, 1.0)
    for sy in (-1, 1):
        t = -sy * 0.111
        box(k, (0.56, 0.035, 0.09), (0, 0.56 + sy * 0.165, -0.07), 1.0, rot=rz(t))
    for x in (-0.44, 0.44):
        for y in (0.16, 0.90):
            cyl(b, 0.035, 0.035, 0.03, (x, y, -0.12), "z", 6, M)


def mirror_wall(b, p, g, s, k):
    """Cloak generator's wall: dark mirror tiles, each turned a little, in a
    pale frame: what goes over the hull. Back to the wall (-Z), 1.0 wide.
    Nothing is lit; the blades in the middle carry the lamps."""
    box(b, (0.98, 0.12, 0.34), (0, 0.06, -0.04), DARK, bevel=0.015)
    box(b, (0.98, 1.04, 0.05), (0, 0.60, -0.19), SEAM)
    t0 = rx(-0.30)
    for i in range(3):
        for j in range(3):
            turn = t0 @ ry(((i + j) % 2 - 0.5) * 0.36)
            box(k, (0.27, 0.30, 0.02), (-0.31 + i * 0.31, 0.27 + j * 0.33, -0.09), 0.9, rot=turn)
    for x in (-0.475, 0.475):
        box(b, (0.04, 1.08, 0.10), (x, 0.62, -0.13), M)
    box(b, (0.98, 0.05, 0.10), (0, 1.14, -0.13), M)


def blast_wall(b, p, g, s, k):
    """Mine rack's wall: thick bolted blast plates with a painted edge. Back to
    the wall (-Z), 1.0 wide. Nothing on it can be mistaken for a mine."""
    box(b, (0.98, 0.10, 0.34), (0, 0.05, -0.04), DARK, bevel=0.015)
    for x in (-0.245, 0.245):
        box(b, (0.47, 0.84, 0.14), (x, 0.53, -0.12), 0.66, bevel=0.035, inset=0.03)
        for sx in (-1, 1):
            for y in (0.20, 0.86):
                cyl(k, 0.032, 0.032, 0.03, (x + sx * 0.17, y, -0.045), "z", 6, 1.0)
    box(p, (0.98, 0.05, 0.16), (0, 0.975, -0.12), 1.0)


def respawn_bed(b, p, g, s, k):
    """The medbay's respawn bed (art, respawn stations): medbed's size and
    axes (head -X, wall -Z), but open: no curtain, no fixed arch, a lit
    trough for the body."""
    box(k, (1.70, 0.12, 0.70), (0, 0.06, 0), 1.0)
    box(b, (1.88, 0.36, 0.86), (0, 0.30, 0), M, bevel=0.03, inset=0.03)
    box(k, (1.78, 0.03, 0.76), (0, 0.495, 0), 1.0)
    for z in (-0.40, 0.40):
        box(b, (1.88, 0.12 if z > 0 else 0.30, 0.07), (0, 0.53 if z > 0 else 0.62, z), SEAM, bevel=0.015)                     # the arch's track
        box(g, (1.70, 0.012, 0.02), (0, 0.595 if z > 0 else 0.775, z), 1.0)
    for x in (-0.92, 0.92):
        box(b, (0.08, 0.30, 0.90), (x, 0.55, 0), M, bevel=0.02)


def respawn_arch(b, p, g, s, k):
    """The travelling scanner arch, origin on the floor under its middle."""
    for z in (-0.47, 0.47):
        box(b, (0.22, 0.62, 0.09), (0, 0.86, z), M, bevel=0.02)
        box(g, (0.23, 0.46, 0.03), (0, 0.88, z * 1.09), 1.0)
    box(b, (0.22, 0.10, 1.03), (0, 1.19, 0), M, bevel=0.02)
    box(g, (0.12, 0.02, 0.98), (0, 1.25, 0), 1.0)                                       # lit top: reads from above


def respawn_body(b, p, g, s, k):
    """The person forming, on their back, head -X; "__s" = the lit trough."""
    box(s, (1.74, 0.02, 0.72), (0, 0.515, 0), 1.0)
    y = 0.62
    sphere(b, 0.135, (-0.66, y + 0.02, 0), 2, 1.0, squash=(1.1, 1.0, 0.95))
    box(b, (0.52, 0.17, 0.38), (-0.24, y, 0), 1.0, bevel=0.07)
    box(b, (0.22, 0.15, 0.32), (0.08, y - 0.01, 0), 1.0, bevel=0.06)
    for z in (-1, 1):
        cyl(b, 0.055, 0.045, 0.60, (-0.15, y - 0.02, z * 0.265), "x", 8, 1.0)
        cyl(b, 0.085, 0.060, 0.66, (0.46, y - 0.01, z * 0.095), "x", 8, 1.0)
        box(b, (0.09, 0.16, 0.10), (0.80, y + 0.01, z * 0.10), 1.0, bevel=0.03)


def queue_mark(b, p, g, s, k):
    """One waiting person: a flat figure inlaid in the floor, head -Z."""
    cyl(g, 0.075, 0.075, 0.012, (0, 0.006, -0.165), "y", 12, 1.0)
    box(g, (0.21, 0.012, 0.16), (0, 0.006, 0.005), 1.0)
    for x in (-1, 1):
        box(g, (0.085, 0.012, 0.15), (x * 0.0575, 0.006, 0.16), 1.0)


def feed_riser(b, p, g, s, k):
    """Three pipes up a wall in clamps, into a flat header. Nothing on it
    is lit and nothing on it can be used. Back to the wall (-Z), 0.8 wide."""
    box(b, (0.78, 0.16, 0.30), (0, 0.08, -0.02), DARK, bevel=0.02)                      # foot the pipes stand in
    box(b, (0.70, 0.04, 0.24), (0, 0.18, -0.02), SEAM)
    for x, r in ((-0.24, 0.075), (0.0, 0.105), (0.25, 0.075)):
        cyl(b, r, r, 1.04, (x, 0.70, -0.04), "y", 12, M)
        torus(b, r + 0.008, 0.016, (x, 1.12, -0.04), "y", 12, 4, SEAM)
    box(b, (0.76, 0.18, 0.28), (0, 1.29, -0.03), M, bevel=0.03)                          # header they all end in:
    box(b, (0.60, 0.02, 0.16), (0, 1.385, -0.03), DARK)                                 # flat on top, or the crew's
    for x in (-0.24, 0.25):                                                              # camera sees rocket tips
        box(b, (0.09, 0.025, 0.09), (x, 1.40, -0.03), SEAM)
    for y in (0.5, 0.92):                                                               # clamps
        box(b, (0.74, 0.09, 0.06), (0, y, 0.065), DARK, bevel=0.012)
        for x in (-0.33, -0.12, 0.13, 0.34):
            cyl(b, 0.016, 0.016, 0.02, (x, y, 0.1), "z", 6, SEAM)
    cyl(p, 0.112, 0.112, 0.12, (0, 0.71, -0.04), "y", 12, 1.0)                           # what flows here


MODELS = {"feed_riser": feed_riser, "console": console, "chair": chair, "reactor": reactor, "cabinet": cabinet, "terminal": terminal,
          "canopy": canopy, "canopy_split": canopy_split, "medbed": medbed, "coolant": coolant, "medcab": medcab, "viewport": viewport,
          "breech": breech, "ammo": ammo, "emitter": emitter, "emitter_ring": emitter_ring, "capbank": capbank,
          "gun_cannon": gun_cannon, "gun_laser": gun_laser, "gun_cannon_s": gun_cannon_s, "gun_laser_s": gun_laser_s,
          "o2_unit": o2_unit, "o2_fan": o2_fan, "scope": scope, "pd_mount": pd_mount, "clone_vat": clone_vat,
          "pod_tube": pod_tube, "telepad": telepad, "winch": winch, "refinery": refinery, "drone_bay": drone_bay,
          "clamp": clamp, "locker": locker, "foam_tank": foam_tank, "jump_core": jump_core, "jump_ring": jump_ring,
          "crates": crates, "rocket_rack": rocket_rack, "holo_table": holo_table, "engine_block": engine_block,
          "ion_coil": ion_coil, "veil": veil, "emp_fork": emp_fork, "bomb_cradle": bomb_cradle, "probe_tube": probe_tube,
          "prism_stand": prism_stand, "lens_wall": lens_wall, "stun_coil": stun_coil, "rack_shelves": rack_shelves, "tool_wall": tool_wall, "boot_rack": boot_rack, "flak_drums": flak_drums, "ammo_drums": ammo_drums, "gear_wall": gear_wall, "pulley_wall": pulley_wall, "mirror_wall": mirror_wall, "blast_wall": blast_wall, "stock_rack": stock_rack, "stock_bin": stock_bin,
          "respawn_bed": respawn_bed, "respawn_arch": respawn_arch, "respawn_body": respawn_body, "queue_mark": queue_mark}


# What stands there instead below half its strength, and broken (RoomModels.set_state).
LANDMARKS = {"gun_cannon": gun_cannon, "gun_laser": gun_laser, "gun_cannon_s": gun_cannon_s, "gun_laser_s": gun_laser_s}
for _n, _f in LANDMARKS.items():
    MODELS[_n + "_worn"] = lambda b, p, g, s, k, f=_f: f(b, p, g, s, k, 1)
    MODELS[_n + "_broken"] = lambda b, p, g, s, k, f=_f: f(b, p, g, s, k, 2)


def build(name, fn):
    reset_scene()
    parts = {"": new_bm(), "__p": new_bm(), "__g": new_bm(), "__s": new_bm(), "__k": new_bm()}
    fn(parts[""], parts["__p"], parts["__g"], parts["__s"], parts["__k"])
    st = 1 if name.endswith("_worn") else 2 if name.endswith("_broken") else 0
    if st:
        for suf in ("", "__p"):
            _burn(parts[suf], st, len(name))
    objs = []
    for suf, bm in parts.items():
        if len(bm.faces) == 0:
            bm.free()
            continue
        if name.startswith("gun_"):
            top = max(v.co.y for v in bm.verts)
            assert top < CEIL, "%s%s pokes through the deck above: %.2f m" % (name, suf, top)
        objs.append(to_object(bm, name + suf))
    export_glb(os.path.join(OUT, name + ".glb"), objs)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:] or list(MODELS)
    for n in only:
        build(n, MODELS[n])
        print("wrote", n)
