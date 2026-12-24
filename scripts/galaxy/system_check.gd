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
	if s.has("site_lost"):
		_add(out, "site_lost", false, s.planets[s.site_lost.world][0], "No base can stand on this world any more: %s. %s" % [s.site_lost.why,
			"The game picked another one." if not s.sites.is_empty() else "This system has no landing site now."])
	# Homes and the types built round one region: too little or too much of it.
	if s.has("lane"):
		var cov := Gen.region_coverage(s, 48, float(s.get("_home_io", -1.0)) if not s.homes.is_empty() else -1.0)
		if cov < COVER[0]:
			if not s.homes.is_empty() or s.lane.get("rolled", true):   # an open system may have one small cloud: the player's call
				_add(out, "region_small", false, Vector3.ZERO, "Clouds and rock cover %d %% of the space outside the dotted ring. From %d %% on there is enough to hide in." % [roundi(cov * 100.0), roundi(COVER[0] * 100.0)])
		elif cov > COVER[1]:
			_add(out, "region_big", false, Vector3.ZERO, "Clouds and rock cover %d %% of the space outside the dotted ring: little of it is open." % roundi(cov * 100.0))
	return out


## Homes that give one team a better start than another (home_way = the open
## way from the Outpost to the nearest gate, system radii).
const HOME_WAY := 0.3     # difference allowed for the ways to the nearest three gates, system radii (vision 23 Dec 2026)
const HOME_COVER := 0.15  # difference in how much regions cover
static func homes_equal(g: Dictionary) -> Array:
	var out: Array = []
	if g.has("no_home_sites"):
		_add(out, "homes_site", false, Vector3.ZERO, "No home has a landing site: %s, and all homes get one or none does." % ("%s has no room for its moon" % g.no_home_sites if g.no_home_sites != "" else "their moons don't all find room at the same distance"))
	var seen: Array = []   # [system, ways (nearest gate first), cover]
	for s in g.systems:
		if s.homes.is_empty() or s.get("outposts", {}).is_empty() or s.jumps.is_empty():
			continue
		var free := Gen.clear_way_free(s)
		var from: Vector3 = s.outposts.values()[0]
		var ways: Array = s.jumps.values().map(func(j):
			var w := Gen.clear_way(s, from, j, free)
			return INF if w.is_empty() else _length(from, w) / Gen.radius_of(s))
		ways.sort()
		seen.append([s, ways, Gen.region_coverage(s, 48, float(s.get("_home_io", -1.0)))])
	if seen.size() < 2:
		return out
	seen.sort_custom(func(a, b): return Gen.home_ore(a[0]) < Gen.home_ore(b[0]))
	if Gen.home_ore(seen[-1][0]) > Gen.HOME_ORE * Gen.home_ore(seen[0][0]):
		_add(out, "homes_ore", false, Vector3.ZERO, "HOMES NOT EQUAL: %s has %s, %s only %s." % [seen[-1][0].name, _ore_text(seen[-1][0]), seen[0][0].name, _ore_text(seen[0][0])])
	for k in 3:
		var some: Array = seen.filter(func(h): return h[1].size() > k).map(func(h): return [h[0], h[1][k]])
		if some.size() < 2:
			break
		some.sort_custom(func(a, b): return a[1] < b[1])
		var near: Array = some[0]
		var far: Array = some[-1]
		if float(far[1]) - float(near[1]) > HOME_WAY:   # (two shut ones: INF - INF is no difference)
			_add(out, "homes_way", false, Vector3.ZERO, "HOMES NOT EQUAL: from %s the way to the %s gate is %s, from %s %s." % [far[0].name, ["nearest", "second", "third"][k], _far_text(far), near[0].name, _far_text(near)])
			break
	seen.sort_custom(func(a, b): return a[2] < b[2])
	if float(seen[-1][2]) - float(seen[0][2]) > HOME_COVER:
		_add(out, "homes_cover", false, Vector3.ZERO, "HOMES NOT EQUAL: clouds and rock cover %d %% of %s but %d %% of %s." % [roundi(seen[-1][2] * 100.0), seen[-1][0].name, roundi(seen[0][2] * 100.0), seen[0][0].name])
	return out


static func _ore_text(s: Dictionary) -> String:
	var all: Array = s.pockets.filter(func(p): return str(p.material) != "strange_matter")
	var rich := all.filter(func(p): return p.rich).size()
	return "%d ore fields and %d rich ones" % [all.size() - rich, rich]


static func _far_text(home: Array) -> String:
	return "shut" if is_inf(home[1]) else "%d km" % roundi(float(home[1]) * Gen.radius_of(home[0]) / 1000.0)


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
