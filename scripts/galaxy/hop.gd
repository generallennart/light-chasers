class_name Hop
## Jumps inside a system (docs: specs/in-system-jump.md, passed by vision):
## point the nose at a known place, hold Space, arrive SHORT metres before it.
## Costs a gate jump's fuel and needs a straight line through open space, so
## every region still has to be flown.
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const MIN_WAY := 30000.0     # nearer than this you fly
const SHORT := 5000.0        # arrive this far before the place
const STEP := 600.0          # the line is looked at every so many metres
const BODY_CLEAR := 400.0    # as Galaxy.gravity_well: 1.5 radii and this
const EDGE_CLEAR := 300.0    # beside a ring or belt


## Where a jump to `place` ends: SHORT before it on the ship's side; before a
## world's surface, not its middle.
static func arrival(from: Vector3, place: Vector3, r := 0.0) -> Vector3:
	return place + (from - place).normalized() * (SHORT + r)


## What stands in the straight line from a to b (system-local), "" when it is
## open. Clouds, rings and belts block over their whole height and also at
## their openings: a way through is there to be flown.
static func blocker(s: Dictionary, a: Vector3, b: Vector3, now: float) -> String:
	if s.has("tangle"):
		return "FOLDED SPACE"
	var flat_a := Vector3(a.x, 0, a.z)
	var flat_b := Vector3(b.x, 0, b.z)
	var well := Gen.star_reach(s)
	if well > 0.0 and _near(flat_a, flat_b, Vector3.ZERO) < well * 1.25 + 600.0:
		return "STAR"
	for p in s.planets:
		var pp: Vector3 = Gen.planet_pos(p, now) if p.size() >= 5 else p[0]
		if _near(a, b, pp) < float(p[1]) * 1.5 + BODY_CLEAR:
			return "A WORLD"
	var clouds := []
	for f in s.get("features", []):
		if f.has("inner"):
			var lo := _near(flat_a, flat_b, Vector3.ZERO)
			var hi := maxf(flat_a.length(), flat_b.length())
			if lo < float(f.radius) + EDGE_CLEAR and hi > float(f.inner) - EDGE_CLEAR:
				return _ring_name(f)
		elif CloudShape.is_cloud(f) and PhenomenaArt.REGION_NAME.has(str(f.kind)) or str(f.get("region", "")) != "":
			clouds.append([f, Gen.feature_pos(f, now)])
	var n := maxi(1, ceili(a.distance_to(b) / STEP))
	for c in clouds:
		for k in n + 1:
			var p := a.lerp(b, float(k) / n) - (c[1] as Vector3)
			if CloudShape.inside(c[0], p) or CloudShape.inside(c[0], Vector3(p.x, 0, p.z)):
				var name := PhenomenaArt.region_name(str(c[0].kind), str(s.get("type", "")), c[0].get("shell", false))
				return name if name != "" else str(c[0].kind).to_upper()
	return ""


static func _ring_name(f: Dictionary) -> String:
	if str(f.kind) == "belt":
		return PhenomenaArt.belt_name(f)
	return PhenomenaArt.RAD_ZONE_NAME if str(f.kind) == "radiation_belt" else "THE DISC"


static func _near(a: Vector3, b: Vector3, p: Vector3) -> float:
	return Geometry3D.get_closest_point_to_segment(p, a, b).distance_to(p)
