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


## Two holes about to merge sit in the hollow of a thick ring of gas, with two
## streams running in from it (vision 24 Dec). The streams turn with the pair,
## faster and faster; the burst of the merger blows them away and tears the
## ring open for the rest of the match. Glowing gas by its rule. Between the
## streams' tips and the ring a lane goes all the way round.
const HOLLOW := [0.5, 0.74]        # the ring, system radii
const STREAM_OUT := 0.36          # the streams' outer end
const STREAM_THICK := [0.018, 0.045]
const STREAM_TURN := 0.6          # turns each winds round the pair
const BURST_S := 9.0              # s the burst takes to tear it all
static func make_merger(s: Dictionary) -> Dictionary:
	var ring := make_ring(s)
	var R := GalaxyGen.radius_of(s)
	var st := GalaxyGen.star_of(s)
	var a: Dictionary = ring.arm
	a["band"] = R * (float(HOLLOW[0]) + float(HOLLOW[1])) * 0.5
	a["band_w"] = R * (float(HOLLOW[1]) - float(HOLLOW[0])) * 0.5
	a.erase("ring")
	a.holes = a.holes.map(func(h): return _opening(float(a.band), float(a.band_w), R, atan2(h.y, h.x)))
	a.r0 = float(st.binary) + float(GalaxyGen.pair_star(s, 1).r) * 1.5
	a.r1 = R * STREAM_OUT
	a.step = (float(a.r1) - float(a.r0)) / STREAM_TURN
	a.w0 = R * float(STREAM_THICK[0])
	a.w1 = R * float(STREAM_THICK[1])
	a.merge({"arms": 2, "burst_at": float(s.merge_at), "gas": true})
	return {"kind": "nebula_emission", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": float(a.band) + float(a.band_w)}


## The star a devouring hole has torn apart (vision 24 Dec): one glowing stream
## one and a half times round it, from the rim to the hole. Thin at first; it
## swells with every world the hole eats and runs dry when nothing is left.
const STREAM_END := 0.72
const FEED_THICK := [0.03, 0.06]
const FEED_TURNS := 1.5
const FEED_PERIOD := 2400.0       # s for one turn of the whole stream
const MEAL := 0.25                # each world makes it this much thicker (times the start) ...
const SWELL_MAX := 1.6            # ... up to this, so its lanes stay open
const MEAL_S := 60.0              # s one meal takes to spread
static func make_feed(s: Dictionary) -> Dictionary:
	var R := GalaxyGen.radius_of(s)
	var r0 := maxf(GalaxyGen.star_reach(s) * 0.8, R * 0.06)
	var a := {"r0": r0, "r1": R * STREAM_END, "step": (R * STREAM_END - r0) / FEED_TURNS, "w0": R * float(FEED_THICK[0]), "w1": R * float(FEED_THICK[1]),
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25, "id": float(s.get("id", 0)), "holes": [], "gas": true,
		"phase": TAU * (hash([int(s.seed), "torn star"]) % 1000) / 1000.0, "w": TAU / FEED_PERIOD,
		"meals": s.planets.filter(func(p): return p.size() >= 5).map(func(p): return float(p[4].t_end)), "dry_at": float(s.devour_at)}
	return {"kind": "nebula_emission", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": float(a.r1) + float(a.w1) * SWELL_MAX}


## Two suns far apart (vision 28 Dec; after HD 100453): each keeps a disc of gas,
## and its partner's pull cuts it short, so an open street stays between the two.
## The first disc is pulled into two arms; one runs on to the rim on the far side
## from the partner. Glowing gas by its rule. It stands still: such pairs take
## thousands of years for one turn.
const TWIN_IN := 0.13        # the first disc, system radii ...
const TWIN_OUT := 0.36
const TWIN_2 := [0.055, 0.26]   # ... and the second one, round its own sun
const TWIN_AT := 0.74        # the second sun's distance from the first
const TWIN_ARM := [0.055, 0.1]  # half the long arm's width at the disc and at its end
const TWIN_WIND := 0.27      # turns it takes from the disc to the rim
static func make_twin(s: Dictionary, second: Vector3, from: float, end: float) -> Dictionary:
	var R := GalaxyGen.radius_of(s)
	var r0 := R * (TWIN_OUT - 0.02)
	var a := {"r0": r0, "r1": R * end, "step": (R * 1.02 - r0) / TWIN_WIND, "w0": R * float(TWIN_ARM[0]), "w1": R * float(TWIN_ARM[1]),
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25, "id": float(s.get("id", 0)), "holes": [], "gas": true, "phase": from, "w": 0.0,
		"disc": [R * TWIN_IN, R * TWIN_OUT], "second": Vector4(second.x, second.z, R * float(TWIN_2[0]), R * float(TWIN_2[1]))}
	return {"kind": "nebula_emission", "arm": a, "region": "arm", "pos": Vector3.ZERO, "radius": maxf(float(a.r1), R * (TWIN_AT + float(TWIN_2[1])))}


## 0..1: how much of a disc (inner, outer radius) lies at rho from its sun.
static func disc_k(rho: float, inner: float, outer: float) -> float:
	var half := (outer - inner) * 0.5
	return 1.0 - smoothstep(0.92 * half, half, absf(rho - (inner + outer) * 0.5))


## How thick the arms are now, times how they were made.
static func swell(a: Dictionary, t: float) -> float:
	var k := 1.0 - torn(a, t)
	if a.has("meals"):
		for m in a.meals:
			k += MEAL * smoothstep(0.0, MEAL_S, t - float(m))
		k = minf(k, SWELL_MAX) * (1.0 - smoothstep(0.0, Phenomena.DEVOUR_SWALLOW, t - float(a.dry_at)))
	return k


## The closed ring of an arm that has one: [its middle, half its width] ([]: none).
static func rim(a: Dictionary) -> Array:
	if a.has("ring"):
		return [float(a.ring), float(a.w0)]
	return [float(a.band), float(a.band_w)] if a.has("band") else []


## 0..1: how far a merger's burst has torn it.
static func torn(a: Dictionary, t: float) -> float:
	return smoothstep(0.0, BURST_S, t - float(a.burst_at)) if a.has("burst_at") else 0.0


## Cruise inside, times plain cruise: glowing gas is crossed like any other.
static func pace(s: Dictionary) -> float:
	var a: Dictionary = of(s).get("arm", {})
	if a.has("meals"):   # the thicker it is, the thinner: crossing it gets dearer, never twice as dear
		return pow(maxf(swell(a, clock), 1.0), 0.6)
	return 1.0 if a.has("gas") else CRUISE


static func _opening(rm: float, w: float, R: float, ang: float) -> Vector4:
	return Vector4(cos(ang) * (rm + w), sin(ang) * (rm + w), R * RING_OPEN, w * 2.0)


## The openings at time t: those that stay, then a ring's turning ones.
static func holes_at(a: Dictionary, t: float) -> Array:
	var band := rim(a)
	if band.is_empty():   # (two discs have none)
		return a.holes
	var gone := torn(a, t)
	var out: Array = a.holes.duplicate()
	for k in RING_TURNING:
		out.append(_opening(band[0], band[1], float(a.open) / RING_OPEN, angle(a, t) + TAU * k / RING_TURNING))
	if gone > 0.0:   # the gates' own openings double, the two others become wide gaps
		for k in out.size():
			out[k].z *= 1.0 + gone * (1.0 if k < a.holes.size() else 4.0)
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
	out["turned"] = turned(f.arm, t)
	out["swell"] = swell(f.arm, t)
	return out


## Its name in the CLEAR WAY lines (clear_way.gd OUT, NAME).
static func word(s: Dictionary) -> String:
	var a: Dictionary = of(s).get("arm", {})
	if a.has("disc"):
		return "gas_disc"
	if a.has("band"):
		return "gas_ring"
	return "dust_ring" if a.has("ring") else ("tail" if a.has("gas") else "arm")


static func angle(a: Dictionary, t: float) -> float:
	return fposmod(turned(a, t) * TAU, TAU)


## Turns of the pair since the match began, the start angle in it.
static func turned(a: Dictionary, t: float) -> float:
	if a.has("phase"):
		return (float(a.phase) + float(a.w) * t) / TAU
	if a.has("burst_at"):
		return GalaxyGen.merger_phase(float(a.burst_at), t) / TAU + float(a.id) / TAU
	return t / GalaxyGen.BINARY_PERIOD + (float(a.id) + PI) / TAU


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
	var arms: int = a.get("arms", 1)
	var step: float = float(a.step) / arms   # from one arm to the next
	var u := (rho - r0) / step - fposmod((angle(a, t) - atan2(local.z, local.x)) / TAU * arms, 1.0)
	var d := (u - maxf(roundf(u), 0.0)) * step
	if a.has("ring"):
		d = rho - float(a.ring)
	var rc := rho - d   # the arm's middle there
	var k := 0.0
	if rc >= r0 and rc <= r1:
		var w := lerpf(float(a.w0), float(a.w1), (rc - r0) / (r1 - r0)) * swell(a, t)
		k = 1.0 - smoothstep(0.8 * w, w, absf(d)) if w > 1.0 else 0.0
	if a.has("disc"):
		k = maxf(k, disc_k(rho, a.disc[0], a.disc[1]))
		return maxf(k, disc_k(flat.distance_to(Vector2(a.second.x, a.second.y)), a.second.z, a.second.w))
	if a.has("band"):   # (its openings are the ring's alone)
		var kb := 1.0 - smoothstep(0.8 * float(a.band_w), float(a.band_w), absf(rho - float(a.band)))
		return maxf(k, kb * _open_at(a, flat, t)) if kb > 0.0 else k
	return k * _open_at(a, flat, t) if k > 0.0 else 0.0


## 0 in an opening, 1 clear of all of them.
static func _open_at(a: Dictionary, flat: Vector2, t: float) -> float:
	var k := 1.0
	for h in holes_at(a, t):   # (x, z, half width, length toward the centre)
		var p := Vector2(h.x, h.y)
		var q := p - p.normalized() * minf(float(h.w), p.length())
		k *= smoothstep(float(h.z), float(h.z) * 1.3, flat.distance_to(Geometry2D.get_closest_point_to_segment(flat, p, q)))
	return k
