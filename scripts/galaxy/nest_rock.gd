class_name NestRock
## What a pirate nest hangs on (specs/places-look-plan.md, A): one round rock
## straight below it, a real one like the landmarks, without ore. From any side
## the nest is then a place, not one more small ship. Below, because its guns
## keep all they reach in front and at the sides, and the way in from behind,
## which none of them covers, stays open.
## The same on every machine: all of it follows from the map.

const R := 26.0
const AT := Vector3(0, -1, 0)   # which way it lies, as the nest stands (its bow is -Z)
const GAP := 9.0                # from the nest's middle to the rock


## The way nest `n` of a system looks, by the map: never by chance, or its rock
## and its cables would lie elsewhere on a friend's machine.
static func turn_of(spot: Vector3) -> float:
	return float(hash(Vector3i(spot.round())) % 6283) / 1000.0


static func place_of(spot: Vector3) -> Vector3:
	return spot + (Basis(Vector3.UP, turn_of(spot)) * AT) * (R + GAP)


## Once a system, before its rocks are built. A nest with a world in the way has none.
static func add(s: Dictionary) -> void:
	if s.has("nest_rocks"):
		return
	s["nest_rocks"] = []   # [the nest's spot, the rock's]
	if not s.get("homes", []).is_empty():
		return
	for spot: Vector3 in s.get("nests", []):
		var at := place_of(spot)
		if s.planets.any(func(p: Array) -> bool: return at.distance_to(p[0]) < float(p[1]) * 1.1 + R):
			continue
		s.nest_rocks.append([spot, at])
		s.rocks.append([at, R, "", 0.0, "medium", -1, "plain", {}])


## A guard starts beside the rock, never in it.
static func clear(s: Dictionary, p: Vector3, room: float) -> Vector3:
	for q in s.get("nest_rocks", []):
		var off: Vector3 = p - q[1]
		if off.length() < R + room:
			return q[1] + (off.normalized() if off.length() > 0.1 else Vector3.RIGHT) * (R + room)
	return p
