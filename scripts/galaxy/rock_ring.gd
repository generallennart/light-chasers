class_name RockRing
extends RefCounted
## What a white hole throws (vision 24 Dec): every eruption sends a ring of
## rock outward to the rim. A ship it reaches is swept along: whoever flies
## outward already rides it for free, through the old shell too; whoever sits
## still is knocked about, and flying in against it costs the most. It is seen
## coming, and it has gaps. What it carried lies free behind it.
## The rule is here once, for host, clients, line, map and picture.

const TYPE := "white_hole"
const SHELL_AT := 0.65       # the old rock's broken shell, system radii: its middle ...
const SHELL_W := 0.12        # ... and half its width
const CROSS := 36.0          # s from the hole to the rim
const END := 0.86            # here a ring falls apart, system radii (the gates stand at 0.9)
const THICK := 1500.0        # m, half its depth
const HALF_H := 0.16         # its height over and under the plane, system radii (ships may fly to 0.2)
const GAPS := 3
const GAP := 0.24            # rad, half a gap
const RIDE := 0.1            # flying outward at this share of its speed: it only carries you
const HIT_PARTS := 4
const HIT := 45.0            # hull points on each for someone who sits still ...
const HIT_AGAINST := 2.5     # ... times this at most, flying in against it
const COL := Color(0.86, 0.9, 1.0)


static func here(s: Dictionary) -> bool:
	return str(s.get("type", "")) == TYPE


## m/s outward.
static func speed(s: Dictionary) -> float:
	return GalaxyGen.radius_of(s) / CROSS


## The rings on their way: [[when it was thrown, how far out it is], ...].
static func fronts(s: Dictionary, t: float) -> Array:
	var out: Array = []
	for t0 in s.get("thrown", []):
		var r := (t - float(t0)) * speed(s)
		if r > 0.0 and r < GalaxyGen.radius_of(s) * END:
			out.append([float(t0), r])
	return out


## The middles of a ring's gaps (rad).
static func gaps(s: Dictionary, t0: float) -> Array:
	var turn := float(hash([int(s.get("id", 0)), roundi(t0 * 10.0)]) % 1000) / 1000.0 * TAU
	return range(GAPS).map(func(k): return turn + TAU * k / GAPS + 0.35 * sin(turn * 7.0 + k * 2.1))


## Does this ring miss everything on this bearing (a gap, or the lee of a world)?
static func misses(s: Dictionary, t0: float, local: Vector3, t: float) -> bool:
	if absf(local.y) > GalaxyGen.radius_of(s) * HALF_H:
		return true
	var a := atan2(local.z, local.x)
	if gaps(s, t0).any(func(g): return absf(angle_difference(a, g)) < GAP):
		return true
	for p in s.planets:
		var c := GalaxyGen.planet_pos(p, t)
		if c.length() < local.length() and Geometry3D.get_closest_point_to_segment(c, Vector3.ZERO, local).distance_to(c) < float(p[1]) * 1.1:
			return true
	return false


## The ring that has hold of this place: when it was thrown, or -1.
static func on(s: Dictionary, local: Vector3, t: float) -> float:
	for f in fronts(s, t):
		if absf(Vector2(local.x, local.z).length() - float(f[1])) < THICK and not misses(s, f[0], local, t):
			return f[0]
	return -1.0


## The pilot's line: when it comes and what to do about it.
static func line(g, ship: Node) -> String:
	var s: Dictionary = g.system(g.ship_system(ship))
	if not here(s) or g.phenomena == null or ship.design.get("base", false):
		return ""
	var t: float = g.phenomena.clock()
	var local: Vector3 = ship.global_position - s.offset
	if on(s, local, t) >= 0.0:
		return "THROWN ROCK · it carries you outward"
	for f in fronts(s, t):
		var due: float = (Vector2(local.x, local.z).length() - THICK - float(f[1])) / speed(s)
		if due > 0.0:
			return ("THROWN ROCK IN %d s · it misses you here" if misses(s, f[0], local, t) else "THROWN ROCK IN %d s · fly outward, it carries you") % ceili(due)
	return ""


static func soon(t: String) -> bool:
	return t.begins_with("THROWN ROCK IN") and not t.ends_with("here")
