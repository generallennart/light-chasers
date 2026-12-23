class_name SystemCheck
## What is wrong with a system, for the galaxy designer (marks with Fix) and
## the generator's own check (tools/variety_gen_check.gd): one list, so the
## editor never calls fine what the generator would reject.
##
## A mark: {"kind", "stop": blocks Play, "at": where (system-local), "text":
## the player's line, "path": the way it talks about (points from end to end, may be empty)}.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const LONG_WAY := 1.8        # the clear way may be this much longer than the straight one, system radii (a ratio cries wolf when the two ends lie close)
const COVER := [0.4, 0.85]   # share of the play disc regions may cover


static func marks(s: Dictionary) -> Array:
	var out: Array = []
	if s.has("tangle"):
		return out
	_ways(s, out)
	_places(s, out)
	# Homes and the types built round one region: too little or too much of it.
	if s.has("lane"):
		var cov := Gen.region_coverage(s, 48, float(s.get("_home_io", -1.0)) if not s.homes.is_empty() else -1.0)
		if cov < COVER[0]:
			_add(out, "region_small", false, Vector3.ZERO, "Regions cover %d %% of the space outside the dotted ring. They matter from %d %%." % [roundi(cov * 100.0), roundi(COVER[0] * 100.0)])
		elif cov > COVER[1]:
			_add(out, "region_big", false, Vector3.ZERO, "Regions cover %d %% of the space outside the dotted ring: little of it is open." % roundi(cov * 100.0))
	return out


static func _add(out: Array, kind: String, stop: bool, at: Vector3, text: String, path: Array = []) -> void:
	out.append({"kind": kind, "stop": stop, "at": at, "text": text, "path": path})


static func _length(from: Vector3, way: Array) -> float:
	var sum := 0.0
	var at := Vector3(from.x, 0, from.z)
	for p in way:
		sum += at.distance_to(p)
		at = p
	return sum


## Home to every gate, and every gate to the exchange (or to the first other
## gate): by open space, and not absurdly far round.
static func _ways(s: Dictionary, out: Array) -> void:
	var free := Gen.clear_way_free(s)
	var gates: Array = s.jumps.keys()
	var from_home: bool = not s.get("outposts", {}).is_empty()
	var ends: Array = []   # [from, to, gate's name]
	if from_home:
		for g in gates:
			ends.append([s.outposts.values()[0], s.jumps[g], g])
	elif s.has("station"):
		for g in gates:
			ends.append([s.jumps[g], s.station, g])
	elif gates.size() > 1:
		for k in range(1, gates.size()):
			ends.append([s.jumps[gates[0]], s.jumps[gates[k]], gates[k]])
	var shut := 0
	var shut_marks: Array = []
	for e in ends:
		var way := Gen.clear_way(s, e[0], e[1], free)
		if way.is_empty():
			shut += 1
			shut_marks.append(e)
			continue
		var flat := Vector3(e[0].x, 0, e[0].z).distance_to(Vector3(e[1].x, 0, e[1].z))
		var long := _length(e[0], way)
		if long - flat > Gen.radius_of(s) * LONG_WAY:
			_add(out, "long_way", false, s.jumps[e[2]], "The open way from here is %d km longer than the straight one." % roundi((long - flat) / 1000.0), [e[0]] + way + [e[1]])
	if from_home and shut == ends.size() and shut > 0:
		_add(out, "no_way_out", true, s.outposts.values()[0], "NO WAY OUT: this home has no open way to any gate.")
		return
	for e in shut_marks:
		_add(out, "no_way_in", false, s.jumps[e[2]], "No open way from this gate %s." % ("to the home" if from_home else ("to the exchange" if s.has("station") else "to the others")))


## Worlds, gates, the exchange and Outposts: out of the star's reach and
## not on top of each other.
static func _places(s: Dictionary, out: Array) -> void:
	var reach := Gen.star_reach(s)
	var spots: Array = []   # [name, place, room it needs]
	for g in s.jumps:
		spots.append(["gate", s.jumps[g], 800.0])
	for t in s.get("outposts", {}):
		spots.append(["Outpost", s.outposts[t], 800.0])
	if s.has("station") and not s.has("station_planet"):   # an exchange may stand on a world
		spots.append(["exchange", s.station, 0.0])
	for p in s.planets:
		if (p[0] as Vector3).length() - float(p[1]) < reach:
			_add(out, "in_burn", false, p[0], "This world lies in the star's reach.")
		for sp in spots:
			if (p[0] as Vector3).distance_to(sp[1]) < float(p[1]) + float(sp[2]):
				_add(out, "overlap", false, sp[1], "The %s sits on a world." % sp[0])
	for sp in spots:
		if (sp[1] as Vector3).length() < reach:
			_add(out, "in_burn", false, sp[1], "The %s lies in the star's reach." % sp[0])
