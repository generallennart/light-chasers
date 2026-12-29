class_name LandingSites
## Landing sites: marked places on solid worlds where a FIELD POST can stand
## (specs/base-sites-plan.md, vision 24 Dec). A post in open space has a bare
## end; on the ground nobody comes from below. There while there are FIELD POSTS;
## settings.landing_sites = false or --off=landing_sites takes them away alone.
##
## s.sites = [{pos: the spot on the ground, up, world: index into s.planets,
## team: whose home site it is (-1 outside), best: the one two teams want}].
## Every home team has one on a small moon of its own: same size, same distance
## from its Outpost. Outside, every system with a fit world has one; where no
## system has, a dwarf planet on its own orbit carries it, evenly between the homes.
##
## Galaxy designer: places.site = the world a player chose, "3" = the rolled one
## with that id, "+0" = the first one added by hand, "none" = taken away. Missing:
## the game chooses. A choice that no longer fits leaves s.site_lost = {world, why};
## homes without room leave g.no_home_sites = the name of the home in the way ("" = several).

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

const WIDE := 150.0              # m, half the marked ground
const HOME_R := 400.0            # the home moon
const HOME_AT := [9000.0, 11000.0, 13000.0, 15000.0, 18000.0, 22000.0, 7500.0]   # m from the Outpost, the first that fits every home
const SKY := 3000.0              # clear of clouds and belts this far
const SKY_LEAST := 1200.0        # where no spot has that much
const FROM_GATE := 6000.0
const FROM_MOUTH := 3500.0       # a wormhole's mouth
const TIGHT := 0.6               # a small home's moon may stand this share of the innermost orbit from its star
const FROM_WAY := 1500.0         # a home moon never stands in the way to a gate
const ORE_NEAR := 5000.0         # a rich field this near makes the best site
const ORE_PUT := 4000.0
const DWARF_R := 500.0
const NONE := "none"
const NEVER_KIND := ["lava", "strange_planet"]
const NEVER_TYPE := ["lone_bh", "devourer", "merging_bh", "binary_bh", "strange"]   # nobody holds a base where space itself goes, or rots it


static func wanted(settings: Dictionary) -> bool:
	return bool(settings.get("landing_sites", settings.get("field_posts", true)))


static func add(g: Dictionary) -> void:
	for s in g.systems:
		s["sites"] = []
		if not s.has("world_ids"):
			s["world_ids"] = range(s.planets.size())   # the designer's hands: our own moons are none of the rolled
	for w in g.get("wormholes", []):
		for end in [["a", "pos_a"], ["b", "pos_b"]]:
			g.systems[int(w[end[0]])].get_or_add("_mouths", []).append(w[end[1]])
	_homes(g)
	for s in g.systems:
		if s.homes.is_empty():
			_outside(s)
	if g.systems.all(func(s): return not s.homes.is_empty() or (s.sites.is_empty() and by_hand(s) != NONE)):
		_dwarf(g)
	for s in g.systems:
		s.erase("_mouths")
	_best(g)


## Every site of a system: those on worlds (s.sites) and the one on its giant
## asteroid (s.rock_site; world is -1, for it stands on no world).
static func all(s: Dictionary) -> Array:
	return s.get("sites", []) + ([s.rock_site] if s.has("rock_site") else [])


## The middle of what a site lies on: its world, or the giant asteroid.
static func centre(s: Dictionary, si: Dictionary) -> Vector3:
	return s.planets[si.world][0] if int(si.world) >= 0 else GiantAsteroid.of(s).pos


## The giant asteroid's level ground under open sky, on its day side, where it lies as many
## jumps from every home. One a system: it takes the place of the site on a
## world there and its rich ore, but never of one a player chose.
static func on_rock(g: Dictionary) -> void:
	for s in g.systems:
		var f := GiantAsteroid.of(s)
		if f.is_empty() or not f.get("fair", false) or nobody_holds(s) or by_hand(s) != "" or s.sites.any(func(si): return si.team >= 0):
			continue
		var to_star := -(f.pos as Vector3).normalized()
		var best := {}
		var flats := GiantAsteroid.flats(f)
		for k in flats.size():
			var p: Dictionary = flats[k]
			if [300.0, SKY_LEAST].any(func(h): return in_cloud(s, (p.pos as Vector3) + (p.up as Vector3) * h)):
				continue
			if best.is_empty() or (p.up as Vector3).dot(to_star) > (best.up as Vector3).dot(to_star):
				best = {"pos": p.pos, "up": p.up, "k": k}
		if best.is_empty():
			continue
		s["rock_site"] = {"pos": best.pos, "up": best.up, "world": -1, "giant": best.k, "team": -1, "best": s.sites.any(func(si): return si.best)}
		s.sites.clear()
		if s.rock_site.best:
			_bring_ore(s, s.rock_site)


static func nearest(s: Dictionary, local: Vector3, reach: float) -> Dictionary:
	var best := {}
	var near := reach
	for si in all(s):
		var d: float = local.distance_to(si.pos)
		if d <= near:
			near = d
			best = si
	return best


## Above a landing site of the body at `middle`, on the way down or standing there?
static func over(s: Dictionary, local: Vector3, middle: Vector3) -> bool:
	for si in all(s):
		if centre(s, si).distance_to(middle) > 1.0:
			continue
		var off: Vector3 = local - (si.pos as Vector3)
		var h := off.dot(si.up)
		if h > -50.0 and h < 2000.0 and (off - (si.up as Vector3) * h).length() < WIDE * 2.0 + h * 0.6:
			return true
	return false


# --- Homes -----------------------------------------------------------------------

## One moon a team, all at the first distance at which every home has room.
## Four small homes round red dwarfs may have none: then nearer the star and
## the clouds, in every home alike.
static func _homes(g: Dictionary) -> void:
	var ways := {}
	for s in g.systems:
		if not s.homes.is_empty():
			ways[s.id] = _ways(s)
	var full := {}   # homes without room -> at how many distances
	for tight in [false, true]:
		full.clear()
		if _home_moons(g, ways, tight, full):
			return
	g["no_home_sites"] = str(full.keys()[0]) if full.size() == 1 else ""


static func _home_moons(g: Dictionary, ways: Dictionary, tight: bool, full: Dictionary) -> bool:
	for d: float in HOME_AT:
		var put: Array = []
		for s in g.systems:
			for t in s.get("outposts", {}):
				var at = _home_spot(s, s.outposts[t], d, ways[s.id], put, tight)
				if at == null:
					full[s.name] = int(full.get(s.name, 0)) + 1
					break
				put.append([s, t, at])
		if put.size() < int(g.teams):
			continue
		for p in put:
			var s: Dictionary = p[0]
			s.planets.append([p[2], HOME_R, hash([int(g.get("home_seed", g.seed)), "site moon"]), "moon"])
			s.keep.append([p[2], HOME_R * 1.25 + 200.0])
			_site(s, s.planets.size() - 1, int(p[1]))
		return true
	return false


## Everything flown at home: Outposts to gates, gate to gate.
static func _ways(s: Dictionary) -> Array:
	var out: Array = []
	var free := Gen.clear_way_free(s)
	var ends: Array = s.get("outposts", {}).values() + s.jumps.values()
	for i in ends.size():
		for k in range(i + 1, ends.size()):
			var path: Array = [ends[i]] + Gen.clear_way(s, ends[i], ends[k], free)
			path.append(ends[k])
			out.append(path)
	return out


static func _home_spot(s: Dictionary, op: Vector3, d: float, ways: Array, put: Array, tight: bool) -> Variant:
	var out := op.normalized()
	for k in 24:
		# First outward and to the sides, away from the star; the plane last.
		var a := deg_to_rad(15.0) * float((k + 1) / 2) * (1.0 if k % 2 == 0 else -1.0)
		var at := op + out.rotated(Vector3.UP, a) * d
		if _room(s, at, HOME_R, ways, tight) and put.all(func(p): return p[0].id != s.id or (p[2] as Vector3).distance_to(at) > 4000.0):
			return at
	return null


static func _room(s: Dictionary, at: Vector3, r: float, ways: Array, tight: bool) -> bool:
	var inner := maxf(Gen.star_reach(s) + 3000.0, Gen.inner_orbit(s) * (TIGHT if tight else 1.0))
	if at.length() + r > Gen.radius_of(s) * 0.97 or at.length() - r < inner or not Gen.is_free(s, at, r * 1.25 + 600.0):
		return false
	for to in s.jumps:
		if at.distance_to(s.jumps[to]) < FROM_GATE:
			return false
	for m in s.get("_mouths", []):
		if at.distance_to(m) < r + FROM_MOUTH:
			return false
	for p in s.pockets:
		if at.distance_to(p.pos) < r + 1500.0:
			return false
	for q in s.rocks:
		if at.distance_to(q[0]) < r + float(q[1]) + 250.0:
			return false
	for path in ways:
		for k in path.size() - 1:
			var a: Vector3 = path[k]
			var b: Vector3 = path[k + 1]
			if Geometry3D.get_closest_point_to_segment(at, a, b).distance_to(at) < r + FROM_WAY:
				return false
	return clear_sky(s, at, r + (SKY_LEAST if tight else SKY))


# --- Outside ---------------------------------------------------------------------

static func _outside(s: Dictionary) -> void:
	if nobody_holds(s) or by_hand(s) == NONE:
		return
	var mine := chosen(s)
	if mine >= 0:
		var on := stand_on(s, mine)
		if on[0] >= 0:
			_site(s, on[0], -1)
			return
		s["site_lost"] = {"world": mine, "why": on[1]}
	var fit: Array = []
	for i in s.planets.size():
		if fits(s, i) and not up_of(s, i).is_zero_approx():
			fit.append(i)
	if fit.is_empty():
		return
	fit.sort_custom(func(a, b): return _rich_from(s, s.planets[a][0])[0] < _rich_from(s, s.planets[b][0])[0])
	_site(s, fit[0], -1)


## No world outside the homes can carry a base: a dwarf planet (vision: never a
## moon without its planet) goes round the star of a system evenly between the
## homes, where the ways in from all homes are most alike.
static func _dwarf(g: Dictionary) -> void:
	var hops := Gen._hops(g.systems.size(), g.lanes)
	var homes: Array = g.systems.filter(func(x): return not x.homes.is_empty())
	var best := []   # [score, system, spot]
	for s in Gen._even_systems(g):
		if nobody_holds(s):
			continue
		var gates := {}   # the gates people from the homes come in by
		for h in homes:
			for to in s.jumps:
				if int(hops[int(h.id)][int(to)]) < int(hops[int(h.id)][int(s.id)]):
					gates[to] = s.jumps[to]
		var ways := _ways(s)
		for tight in [false, true]:
			for ring in 12:
				for k in 48:
					var at := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 48.0) * maxf(Gen.radius_of(s) * (0.3 + 0.05 * ring), Gen.inner_orbit(s) + DWARF_R)   # all of it outside the star's glare
					var ds: Array = gates.values().map(func(j): return at.distance_to(j))
					var score: float = 0.0 if ds.is_empty() else (ds.max() - ds.min()) + ds.max() * 0.1
					if (best.is_empty() or score < best[0]) and _room(s, at, DWARF_R, ways, tight):
						best = [score, s, at]
			if not best.is_empty():
				break
	if best.is_empty():
		return
	var s: Dictionary = best[1]
	s.planets.append([best[2], DWARF_R, hash([int(s.seed), "dwarf planet"]), "dwarf"])
	s.keep.append([best[2], DWARF_R * 1.25 + 200.0])
	_site(s, s.planets.size() - 1, -1)


static func nobody_holds(s: Dictionary) -> bool:
	return s.has("tangle") or str(s.type) in NEVER_TYPE


## Solid, stays where it is, out of the star's heat and away from the gates.
static func fits(s: Dictionary, i: int) -> bool:
	return why_not(s, i) == ""


## Why no base can stand on a world ("" = it can, given a clear sky), for its card.
static func why_not(s: Dictionary, i: int) -> String:
	var p: Array = s.planets[i]
	if not ST.PLANETS[p[3]].solid:
		return "nothing solid to stand on"
	if p[3] in NEVER_KIND:
		return "its ground is molten" if p[3] == "lava" else "its ground eats what stands on it"
	if p.size() >= 5:
		return "it does not stay where it is"
	var at: Vector3 = p[0]
	var r := float(p[1])
	if at.length() - r < Gen.star_reach(s) + 500.0:
		return "too near the star"
	return "" if s.jumps.values().all(func(j): return at.distance_to(j) - r > 3500.0) else "too near a gate"


## Where a base stands if a player points at world i: on it, else on the first
## of its moons that can carry one. [index into s.planets or -1, why not].
static func stand_on(s: Dictionary, i: int) -> Array:
	if nobody_holds(s):
		return [-1, "nobody can hold one in a system like this"]
	var why := ""
	var k := i
	while k < s.planets.size() and (k == i or str(s.planets[k][3]) == "moon"):
		var no := why_not(s, k)
		if no == "" and up_of(s, k).is_zero_approx():
			no = "clouds or rocks close over it"
		if no == "":
			return [k, ""]
		if k == i:
			why = no
		k += 1
	return [-1, why]


## What a player said about this system's site: a world, NONE, or "" = nothing.
static func by_hand(s: Dictionary) -> String:
	return str(s.get("places", {}).get("site", ""))


## The world a player chose, as an index into s.planets; -1 = none, or it is gone.
static func chosen(s: Dictionary) -> int:
	var said := by_hand(s)
	if said == "" or said == NONE:
		return -1
	if not said.begins_with("+"):
		return s.world_ids.find(int(said))
	var k := int(said.trim_prefix("+"))
	return s.world_ids.size() + k if k < s.places.get("more_worlds", []).size() else -1


## [m, pocket index] of the nearest rich ore field, [INF, -1] without one.
static func _rich_from(s: Dictionary, at: Vector3) -> Array:
	var best := [INF, -1]
	for i in s.pockets.size():
		var p: Dictionary = s.pockets[i]
		if p.rich and str(p.material) != "strange_matter" and at.distance_to(p.pos) < best[0]:
			best = [at.distance_to(p.pos), i]
	return best


# --- The spot --------------------------------------------------------------------

static func _site(s: Dictionary, i: int, team: int) -> void:
	var up := up_of(s, i)
	if up.is_zero_approx():
		up = (s.planets[i][0] as Vector3).normalized()
	s.sites.append({"pos": (s.planets[i][0] as Vector3) + up * float(s.planets[i][1]), "up": up, "world": i, "team": team, "best": false})


## Which way is up at the best spot of a world: at the edge of the day (the
## star lights it from the side, a flare does not hit it full on), near the
## world's middle, with nothing in the sky above. ZERO = no such spot.
static func up_of(s: Dictionary, i: int) -> Vector3:
	var at: Vector3 = s.planets[i][0]
	var r := float(s.planets[i][1])
	var out := Vector3(at.x, 0, at.z).normalized()
	for sky in [SKY, SKY_LEAST]:
		for tilt in [0.25, 0.6, -0.25, -0.6]:
			for turn in [80.0, -80.0, 100.0, -100.0, 125.0, -125.0]:
				var up := (-out).rotated(Vector3.UP, deg_to_rad(turn))
				up = (up + Vector3.UP * tilt).normalized()
				if _sky(s, i, at + up * r, up, sky):
					return up
	return Vector3.ZERO


static func _sky(s: Dictionary, i: int, ground: Vector3, up: Vector3, sky: float) -> bool:
	for h in [200.0, sky * 0.5, sky]:
		var p: Vector3 = ground + up * h
		if in_cloud(s, p):
			return false
		for k in s.planets.size():
			if k != i and p.distance_to(s.planets[k][0]) < float(s.planets[k][1]) + 600.0:
				return false
	for q in s.rocks:
		if ground.distance_to(q[0]) < WIDE + float(q[1]) + 150.0:
			return false
	return true


## No cloud, belt or meteor field within r of a point, in the plane.
static func clear_sky(s: Dictionary, at: Vector3, r: float) -> bool:
	for k in 8:
		if in_cloud(s, at + Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 8.0) * r):
			return false
	return not in_cloud(s, at)


static func in_cloud(s: Dictionary, p: Vector3) -> bool:
	for f in s.features:
		if not f.has("pos") or f.has("motion"):
			continue
		if f.has("arm"):
			if Vector2(p.x, p.z).length() < float(f.radius) and absf(p.y) < float(f.arm.get("half_h", 0.0)):
				return true   # it sweeps round: sooner or later it is here
		elif str(f.kind) == "radiation_belt":
			if CloudShape.belt_inside(f, p - (f.pos as Vector3)):
				return true
		elif BeltField.is_wall(f):
			var d := Vector2(p.x, p.z).length() if not f.has("split") else float(f.mid) + BeltField.split_across(f, p)
			if d > float(f.inner) - 500.0 and d < float(f.radius) + 500.0:
				return true
		elif CloudShape.is_cloud(f) and CloudShape.inside(f, p - (f.pos as Vector3)):
			return true
	for m in s.get("storms", []):
		if p.distance_to(m.pos) < float(m.radius) + 1000.0:
			return true
	return false


# --- The one two teams want --------------------------------------------------------

## Among the systems that lie evenly between the homes: the site with a rich
## field nearest. A field farther off than ORE_NEAR moves there (no extra ore).
static func _best(g: Dictionary) -> void:
	var top := {}
	var near := INF
	for s in Gen._even_systems(g):
		for si in s.sites:
			var r := _rich_from(s, si.pos)
			if top.is_empty() or float(r[0]) < near:
				top = {"s": s, "si": si}
				near = r[0]
	if top.is_empty():
		return
	top.si.best = true
	_bring_ore(top.s, top.si)


## A rich field stands near the best site; the nearest one moves there if none does.
static func _bring_ore(s: Dictionary, si: Dictionary) -> void:
	var rich := _rich_from(s, si.pos)
	var field: int = rich[1]
	if field < 0 or float(rich[0]) <= ORE_NEAR or s.has("places") or s.features.any(func(f): return f.has("trio")):   # (an orange dwarf's rich ore lies in its clusters)
		return
	var up: Vector3 = si.up
	var flat := Vector3(up.x, 0, up.z).normalized()
	for k in 12:
		var to: Vector3 = (si.pos as Vector3) + flat.rotated(Vector3.UP, deg_to_rad(15.0) * float((k + 1) / 2) * (1.0 if k % 2 == 0 else -1.0)) * ORE_PUT
		if to.length() < Gen.radius_of(s) * 0.97 and Gen.is_free(s, to, 700.0) and not in_cloud(s, to) \
				and s.jumps.values().all(func(j): return to.distance_to(j) > 3000.0) \
				and range(s.pockets.size()).all(func(n): return n == field or to.distance_to(s.pockets[n].pos) > 1500.0):
			Gen._move_pocket(s, field, to - (s.pockets[field].pos as Vector3))
			return


## The sign of a site, on the map and in the world: an arrow down onto level ground.
const WORD := "LANDING SITE"
const COL := Color(0.9, 0.93, 0.9)
static func draw_sign(on: CanvasItem, p: Vector2) -> void:
	for ink in [[Color(0.02, 0.03, 0.06, 0.9), 5.0], [COL, 2.0]]:
		on.draw_line(p + Vector2(-8, 1), p + Vector2(8, 1), ink[0], ink[1])
		on.draw_line(p + Vector2(0, -12), p + Vector2(0, -4), ink[0], ink[1])
		on.draw_polyline(PackedVector2Array([p + Vector2(-4, -8), p + Vector2(0, -3), p + Vector2(4, -8)]), ink[0], ink[1])
