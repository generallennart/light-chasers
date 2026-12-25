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


## The ring round an ordinary pair (vision 24 Dec; young pairs keep one, GG
## Tauri): the same dust as a closed band with a calm hollow inside. Every gate
## has an opening of its own that stays, off to one side of it, so going
## straight costs; two more openings turn with the pair.
const RING_IN := 0.6         # system radii
const RING_OUT := 0.8
const RING_OPEN := 0.05
const RING_ASIDE := 0.55     # rad from a gate to its opening
const RING_TURNING := 2
static func make_ring(s: Dictionary) -> Dictionary:
	var R := GalaxyGen.radius_of(s)
	var rm := R * (RING_IN + RING_OUT) * 0.5
	var w := R * (RING_OUT - RING_IN) * 0.5
	var side := 1.0 if hash([int(s.seed), "ring openings"]) % 2 == 0 else -1.0
	var holes: Array = []
	for to in s.jumps:
		if holes.size() < HOLES_MAX - RING_TURNING:
			holes.append(_opening(rm, w, R, atan2((s.jumps[to] as Vector3).z, (s.jumps[to] as Vector3).x) + side * RING_ASIDE))
	# (r0 and r1 only bound the drawing: the middle never leaves rm.)
	var a := {"ring": rm, "r0": rm - 20000.0, "r1": rm + 20000.0, "step": R, "w0": w, "w1": w,
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25, "id": float(s.get("id", 0)), "holes": holes, "open": R * RING_OPEN}
	return {"kind": "dust", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": rm + w}


## A black widow's tail (vision 24 Dec): the gas the pulsar boils off its small
## companion, dragged once round the star and out. Glowing gas by its rule
## (hides, slows, harms nothing), one bank by its shape; it starts at the
## companion and turns with it. Every straight way through the middle meets it
## twice; outside its end there is always a way round.
const TAIL_OUT := 0.6       # its middle ends here, system radii
const TAIL_THICK := [0.07, 0.2]
static func make_tail(s: Dictionary) -> Dictionary:
	var R := GalaxyGen.radius_of(s)
	var c: Dictionary = s.features.filter(func(f): return str(f.kind) == "companion")[0]
	var r0 := float(c.orbit)
	var a := {"r0": r0, "r1": R * TAIL_OUT, "step": R * TAIL_OUT - r0, "w0": R * float(TAIL_THICK[0]), "w1": R * float(TAIL_THICK[1]),
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25, "id": float(s.get("id", 0)), "holes": [], "phase": float(c.phase), "w": float(c.w), "gas": true}
	return {"kind": "nebula_emission", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": float(a.r1) + float(a.w1)}


## Cruise inside, times plain cruise: glowing gas is crossed like any other.
static func pace(s: Dictionary) -> float:
	return 1.0 if of(s).get("arm", {}).has("gas") else CRUISE


static func _opening(rm: float, w: float, R: float, ang: float) -> Vector4:
	return Vector4(cos(ang) * (rm + w), sin(ang) * (rm + w), R * RING_OPEN, w * 2.0)


## The openings at time t: those that stay, then a ring's turning ones.
static func holes_at(a: Dictionary, t: float) -> Array:
	if not a.has("ring"):
		return a.holes
	var out: Array = a.holes.duplicate()
	for k in RING_TURNING:
		out.append(_opening(float(a.ring), float(a.w0), float(a.open) / RING_OPEN, angle(a, t) + TAU * k / RING_TURNING))
	return out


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
	out["holes"] = holes_at(f.arm, t)
	return out


## Its name in the CLEAR WAY lines (clear_way.gd OUT, NAME).
static func word(s: Dictionary) -> String:
	var a: Dictionary = of(s).get("arm", {})
	return "dust_ring" if a.has("ring") else ("tail" if a.has("gas") else "arm")


static func angle(a: Dictionary, t: float) -> float:
	if a.has("phase"):
		return fposmod(float(a.phase) + float(a.w) * t, TAU)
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
	if a.has("ring"):
		d = rho - float(a.ring)
	var rc := rho - d   # the arm's middle there
	if rc < r0 or rc > r1:
		return 0.0
	var w := lerpf(float(a.w0), float(a.w1), (rc - r0) / (r1 - r0))
	var k := 1.0 - smoothstep(0.8 * w, w, absf(d))
	if k <= 0.0:
		return 0.0
	for h in holes_at(a, t):   # (x, z, half width, length toward the centre)
		var p := Vector2(h.x, h.y)
		var q := p - p.normalized() * minf(float(h.w), p.length())
		k *= smoothstep(float(h.z), float(h.z) * 1.3, flat.distance_to(Geometry2D.get_closest_point_to_segment(flat, p, q)))
	return k
