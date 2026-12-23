class_name WindArm
extends Object
## The dust arm of a colliding-wind binary (vision 24 Dec): where the two
## winds meet, dust is made, and it winds outward round both stars. The rule
## (DUST CLOUD) and the picture (art's shader) come from this one formula.
## It is a feature {"kind": "dust", "arm": {...}} and turns on the stars' own
## clock (GalaxyGen.binary_pos).

const STEP := 0.26          # from turn to turn, system radii (40 km)
const THICK := [0.016, 0.078]   # half its thickness at the stars and far out, system radii (5 to 24 km across)
const END := 1.08           # past the rim: no way round outside it
const OPEN := 0.05          # clear round each gate and the Exchange, system radii (8 km) ...
const OPEN_IN := 0.8        # ... and from there inward this share of a turn: a gate always opens on a lane
const HOLES_MAX := 6
## Cutting through a turn: no pulse, about 700 m/s for a Dart; grit takes this
## share of the whole hull per second (shields first). Gate to gate straight
## through is then about 2.4x the clear lane in the middle of all positions
## of the arm (1.4x to 4x: far out it sweeps along as fast as a ship crawls).
const CRUISE := 1.27
const GRIT := 0.002
const SPEED := 750.0        # m/s: what a bank slows a faster ship down to ...
const DRAG := 2.0           # ... in about 1 / this many s

## The match clock, set every frame by Phenomena on every machine: cloud
## tests (CloudShape.inside) have no time of their own.
static var clock := 0.0


## Called by the generator once gates and Exchange stand.
static func make(s: Dictionary) -> Dictionary:
	var R := GalaxyGen.radius_of(s)
	var spots: Array = s.jumps.values()
	if s.get("station") is Vector3:
		spots.append(s.station)
	var holes: Array = spots.slice(0, HOLES_MAX).map(func(p): return Vector4(p.x, p.z, R * OPEN, R * STEP * OPEN_IN))
	# Begins where the small star's own heat ends: closer in, the dust stood
	# inside the star and hid the shock it comes from.
	var a := {"r0": float(GalaxyGen.star_of(s).binary) + float(GalaxyGen.pair_star(s, 1).heat), "r1": R * END, "step": R * STEP, "w0": R * float(THICK[0]), "w1": R * float(THICK[1]),
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25, "id": float(s.get("id", 0)), "holes": holes}
	return {"kind": "dust", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": float(a.r1) + float(a.w1)}


static func of(s: Dictionary) -> Dictionary:
	for f in s.get("features", []):
		if f.has("arm"):
			return f
	return {}


## What the shader needs at time t (a2: angle of the smaller star).
static func arm_params(s: Dictionary, t: float) -> Dictionary:
	var f := of(s)
	if f.is_empty():
		return {}
	var out: Dictionary = f.arm.duplicate()
	out["a2"] = angle(f.arm, t)
	return out


static func angle(a: Dictionary, t: float) -> float:
	return fposmod(TAU * t / GalaxyGen.BINARY_PERIOD + float(a.id) + PI, TAU)


## 0..1: how much of the arm is at a system-local point.
static func arm_at(s: Dictionary, local: Vector3, t: float) -> float:
	var f := of(s)
	return 0.0 if f.is_empty() else at(f.arm, local, t)


static func at(a: Dictionary, local: Vector3, t: float) -> float:
	if absf(local.y) > float(a.half_h):
		return 0.0
	var flat := Vector2(local.x, local.z)
	var rho := flat.length()
	var r0: float = a.r0
	var r1: float = a.r1
	var step: float = a.step
	var u := (rho - r0) / step - fposmod((angle(a, t) - atan2(local.z, local.x)) / TAU, 1.0)
	var d := (u - maxf(roundf(u), 0.0)) * step
	var rc := rho - d   # the arm's middle there
	if rc < r0 or rc > r1:
		return 0.0
	var w := lerpf(float(a.w0), float(a.w1), (rc - r0) / (r1 - r0))
	var k := 1.0 - smoothstep(0.8 * w, w, absf(d))
	for h in a.holes:   # (x, z, half width, length toward the centre)
		var p := Vector2(h.x, h.y)
		var q := p - p.normalized() * minf(float(h.w), p.length())
		k *= smoothstep(float(h.z), float(h.z) * 1.3, flat.distance_to(Geometry2D.get_closest_point_to_segment(flat, p, q)))
	return k
