class_name SystemEdit
## What the star system editor does to a recipe (GalaxyLib): the regions as
## shapes, the things placed by hand, and the Fix behind each mark of
## SystemCheck. No screen in here. Like GalaxyLib, every change returns a new
## recipe.
##
## Shapes here are in the system's own frame (angles as you see them on the
## map); in the recipe the homes' shapes stand in the frame all homes share.

const HomeMarks := preload("res://scripts/galaxy/home_marks.gd")
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const TITLES := {"no_way_out": "NO WAY OUT", "no_way_in": "NO WAY IN", "long_way": "LONG WAY IN", "in_burn": "TOO CLOSE TO THE STAR",
	"overlap": "ON TOP OF EACH OTHER", "region_small": "TOO LITTLE COVER", "region_big": "TOO MUCH COVER",
	"homes_way": "HOMES DIFFER A LOT", "homes_ore": "HOMES DIFFER A LOT",
	"site_lost": "NO BASE HERE ANY MORE", "homes_site": "HOMES WITHOUT A SITE"}
const NO_FIX := ["homes_site"]   # the player's own call
const GAP := 0.14             # half width of a new gap, radians


## The real system behind a recipe, and what is wrong with it. ~0.5 s: call it in a worker.
static func look(recipe: Dictionary, i: int) -> Dictionary:
	var g := Gen.generate(0, {"recipe": recipe.duplicate(true)}, 2)
	var s: Dictionary = g.systems[i]
	return {"s": s, "marks": SystemCheck.marks(s) + (homes_apart(g) if is_home(recipe, i) else []), "bases": bases(s)}


## One home far better placed than another (HomeMarks.TOO_MUCH; G, 29 Dec: homes
## may differ "if they arent too egregious"): advice, it never stops a match. The
## landing sites are said as before.
static func homes_apart(g: Dictionary) -> Array:
	var out: Array = SystemCheck.homes_equal(g).filter(func(m): return m.kind == "homes_site")
	var m: Array = []
	for s in g.systems:
		if s.homes.is_empty() or s.get("outposts", {}).is_empty() or s.jumps.is_empty():
			continue
		var free := Gen.clear_way_free(s)
		for t in s.outposts:
			var from: Vector3 = s.outposts[t]
			var gate := INF
			for j in s.jumps.values():
				var w := Gen.clear_way(s, from, j, free)
				if not w.is_empty():
					gate = minf(gate, HomeMarks.fly(SystemCheck._length(from, w), Gen.radius_of(s)))
			m.append({"team": int(t), "gate": gate, "first": HomeMarks.first(s, from), "worth": HomeMarks.worth(s, from)})
	var said := {}
	for k in ["gate", "first", "worth"]:
		m.sort_custom(func(a, b): return a[k] < b[k])
		if m.size() < 2 or is_inf(m[-1][k]) or HomeMarks.lead(m[-1][k], m[0][k]) <= HomeMarks.TOO_MUCH:
			continue
		var lo: String = Clarity.TEAM_NAMES[m[0].team]
		var hi: String = Clarity.TEAM_NAMES[m[-1].team]
		said[k] = {"gate": "%s is %d s from its gate, %s %d s" % [lo, roundi(m[0].gate), hi, roundi(m[-1].gate)],
			"first": "%s is %d s from its first ore, %s %d s" % [lo, roundi(m[0].first), hi, roundi(m[-1].first)],
			"worth": "%s has %d %% of the ore %s has near home" % [lo, roundi(100.0 * m[0].worth / m[-1].worth), hi]}[k]
	if said.has("gate"):
		SystemCheck._add(out, "homes_way", false, Vector3.ZERO, "HOMES DIFFER A LOT: %s." % said.gate)
	if said.has("first") or said.has("worth"):
		SystemCheck._add(out, "homes_ore", false, Vector3.ZERO, "HOMES DIFFER A LOT: %s." % said.get("worth", said.get("first")))
	if said.is_empty() and HomeMarks.egregious(m) != "":
		SystemCheck._add(out, "homes_way", false, Vector3.ZERO, "HOMES DIFFER A LOT: one is better placed for gate and ore at once.")
	return out


## Homes with more gates than others: a fact, no fault. "" = all the same.
static func gates_fact(recipe: Dictionary) -> String:
	var n: Array = recipe.homes.map(func(h): return recipe.lanes.filter(func(l): return int(h) in [int(l[0]), int(l[1])]).size())
	if n.min() == n.max():
		return ""
	if n.size() == 2:
		return "%s's home has %d gate%s, %s's has %d" % [Clarity.TEAM_NAMES[0], n[0], "" if n[0] == 1 else "s", Clarity.TEAM_NAMES[1], n[1]]
	return "Gates at home: " + ", ".join(range(n.size()).map(func(t): return "%s %d" % [Clarity.TEAM_NAMES[t], n[t]]))


## Where a base could stand: planet index -> LandingSites.stand_on. Empty in
## homes (theirs are fixed) and while landing sites are off.
static func bases(s: Dictionary) -> Dictionary:
	var out := {}
	if s.has("sites") and s.homes.is_empty():
		for k in s.planets.size():
			if not str(s.planets[k][3]) in ["moon", "dwarf"]:
				out[k] = LandingSites.stand_on(s, k)
	return out


static func is_home(recipe: Dictionary, i: int) -> bool:
	return recipe.homes.any(func(h): return int(h) == i)


## Do its regions belong to all homes together?
static func shared(recipe: Dictionary, i: int) -> bool:
	return is_home(recipe, i) and not recipe.systems[i].has("regions")


static func _turned(shapes: Array, by: float) -> Array:
	return shapes.map(func(sh):
		var o: Dictionary = sh.duplicate(true)
		o.from = float(sh.from) + by
		o.to = float(sh.to) + by
		o.gaps = sh.get("gaps", []).map(func(g): return [float(g[0]) + by, float(g[1])])
		return o)


## The regions laid by hand, or null while they are still as rolled.
static func hand_shapes(recipe: Dictionary, i: int, s: Dictionary) -> Variant:
	if recipe.systems[i].has("regions"):
		return recipe.systems[i].regions.duplicate(true)
	if shared(recipe, i) and recipe.has("home_regions"):
		return _turned(recipe.home_regions, -float(s.get("_turn", 0.0)))
	return null


static func shapes(recipe: Dictionary, i: int, s: Dictionary) -> Array:
	var hand: Variant = hand_shapes(recipe, i, s)
	return hand if hand != null else fitted(s)


## The rolled regions as the bands that lie closest to them: rock rings as
## they are, clouds by where most of the band is really filled.
static func fitted(s: Dictionary) -> Array:
	const G := 96
	const RINGS := 24
	const STEPS := 90
	# What no hand can lay (a jet's lobes) stays out of the hands: _lay_hand leaves it.
	var out := Gen.shapes_of(s).filter(func(sh): return str(sh.kind) == "soot" or str(sh.kind) in Gen.HAND_KINDS)
	var mk: Array = Gen.region_mask(s, G)
	for sh in out:
		var kind: int = mk[1].find(str(sh.kind))
		if str(sh.kind) == "soot":   # laid as dust: the system's type makes it soot again
			sh.kind = "dust"
		if str(sh.kind) == "belt" or kind < 0:
			continue
		var full := func(r: float, a: float) -> float:
			var c := Vector2i(((Vector2.from_angle(a) * r / 1.1 + Vector2.ONE) * 0.5 * G).floor())
			return 1.0 if c.x >= 0 and c.y >= 0 and c.x < G and c.y < G and mk[0][c.y * G + c.x] == kind else 0.0
		# Out from the star: the stretch with the most filled against empty space.
		var best := 0.0
		var sum := 0.0
		var start := 0
		var lo := 0
		var hi := RINGS - 1
		for q in RINGS:
			var r := (q + 0.5) / RINGS
			var part := 0.0
			for k in STEPS:
				part += full.call(r, TAU * k / STEPS) / STEPS
			sum += (part - 0.33) * r
			if sum > best:
				best = sum
				lo = start
				hi = q
			if sum <= 0.0:
				sum = 0.0
				start = q + 1
		sh.r = (lo + hi + 1.0) * 0.5 / RINGS
		sh.w = clampf((hi + 1.0 - lo) * 0.5 / RINGS, Gen.HAND_W_CLOUD, Gen.HAND_W[1])
		# Round the star: filled where half the band is. Then its openings.
		var on := PackedByteArray()
		on.resize(STEPS)
		for k in STEPS:
			var part := 0.0
			for q in range(lo, hi + 1):
				part += full.call((q + 0.5) / RINGS, TAU * (k + 0.5) / STEPS)
			on[k] = 1 if part >= (hi + 1 - lo) * 0.4 else 0
		sh.gaps = []
		sh.from = 0.0
		sh.to = TAU
		var first := on.find(1)
		if first < 0 or on.count(1) == STEPS:
			continue
		var open: Array = []   # [middle, half width]
		var from := -1
		for q in range(1, STEPS + 1):
			var there := on[(first + q) % STEPS] == 1
			if not there and from < 0:
				from = first + q
			elif there and from >= 0:
				if first + q - from >= 2:
					open.append([TAU * (from + first + q) * 0.5 / STEPS, TAU * (first + q - from) * 0.5 / STEPS])
				from = -1
		open.sort_custom(func(a, b): return a[1] > b[1])
		if not open.is_empty() and open[0][1] > 0.35:   # the widest is its two ends
			var big: Array = open.pop_front()
			sh.from = float(big[0]) + float(big[1])
			sh.to = float(big[0]) - float(big[1]) + TAU
		sh.gaps = open.slice(0, GalaxyLib.GAPS_MAX).map(func(g): return [fposmod(g[0], TAU), g[1]])
	return out


static func with_shapes(recipe: Dictionary, i: int, s: Dictionary, list: Array) -> Dictionary:
	var r := recipe.duplicate(true)
	if not list.is_empty() and GalaxyLib.clean_shapes(list)[1] != "":
		push_error("system editor: %s" % GalaxyLib.clean_shapes(list)[1])
		return r   # never lose what lies there
	if shared(recipe, i):
		r["home_regions"] = GalaxyLib.clean_shapes(_turned(list, float(s.get("_turn", 0.0))))[0]
	else:
		r.systems[i]["regions"] = GalaxyLib.clean_shapes(list)[0]
	return r


## kind: "worlds" / "ore" (id, [x, z(, size)]), "gates" (id, angle), "station" / "nests" / "site" (whole value).
static func with_place(recipe: Dictionary, i: int, kind: String, id: String, value: Variant) -> Dictionary:
	var r := recipe.duplicate(true)
	var p: Dictionary = r.systems[i].get("places", {})
	if id == "":
		p[kind] = value
	else:
		if not p.has(kind):
			p[kind] = {}
		p[kind][id] = value
	r.systems[i]["places"] = GalaxyLib.clean_places(p, r.systems.size())[0]
	return r


## s.planets[k] put somewhere else (radii), whether rolled or added by hand.
static func with_world_at(recipe: Dictionary, i: int, s: Dictionary, k: int, to: Vector2) -> Dictionary:
	var ids: Array = s.get("world_ids", range(s.planets.size()))
	var p: Dictionary = recipe.systems[i].get("places", {})
	if k >= ids.size():
		var more: Array = p.more_worlds.duplicate(true)
		more[k - ids.size()][0] = to.x
		more[k - ids.size()][1] = to.y
		return with_place(recipe, i, "more_worlds", "", more)
	return with_place(recipe, i, "worlds", str(ids[k]), [to.x, to.y, float(p.get("worlds", {}).get(str(ids[k]), [0, 0, 1.0])[2])])


## The hands' name for s.planets[k].
static func world_piece(s: Dictionary, k: int) -> Array:
	var ids: Array = s.get("world_ids", range(s.planets.size()))
	return ["world", ids[k]] if k < ids.size() else ["more_world", k - ids.size()]


## Half of a shape lies past this angle, half before it.
static func middle(sh: Dictionary) -> float:
	return (float(sh.from) + float(sh.to)) * 0.5


static func closed(sh: Dictionary) -> bool:
	return float(sh.to) - float(sh.from) > TAU - 0.02


## Inside the disc: nobody flies past the rim.
static func keep_in(sh: Dictionary) -> void:
	sh.r = clampf(float(sh.r), float(sh.w) * 0.5, 1.0 - float(sh.w))


## A gap more, unless one is there already (then it gets wide enough).
static func add_gap(sh: Dictionary, at: float, half: float) -> void:
	for g in sh.gaps:
		if absf(angle_difference(float(g[0]), at)) < float(g[1]) + half:
			g[0] = at
			g[1] = maxf(float(g[1]), half)
			return
	if sh.gaps.size() < GalaxyLib.GAPS_MAX:
		sh.gaps.append([at, half])


# --- Fix ------------------------------------------------------------------------

## The change that takes a mark away: {"recipe", "said", "flash": [[kind, id]]},
## or {} when none was found. Tried on the real system, so it never says fixed
## for what the check still rejects and never brings a new mark. In a worker.
static func fix(recipe: Dictionary, i: int, s: Dictionary, was: Array, mark: Dictionary) -> Dictionary:
	var tries: Array
	match str(mark.kind):
		"no_way_out", "no_way_in", "long_way":
			tries = _gap_tries(recipe, i, s, mark)
		"region_small", "region_big":
			tries = _size_tries(recipe, i, s, mark)
		"homes_way":
			tries = _home_tries(recipe)
		"homes_ore":
			tries = _ore_tries(recipe)
		"site_lost":
			tries = [{"recipe": with_place(recipe, i, "site", "", ""), "said": "The game picks the landing site again", "flash": []}]
		_:
			tries = _place_tries(recipe, i, s, mark)
	var good: Array = []   # [how many marks are left, order, try]
	for k in tries.size():
		var t: Dictionary = tries[k]
		if t.has("shapes"):   # quick look first: only the regions change
			var q := s.duplicate(true)
			Gen._lay_hand(q, t.shapes)
			var left := SystemCheck.marks(q)
			if not _better(was, left, mark):
				continue
			good.append([left.size(), k, t])
			if left.size() < was.size():
				break
		else:
			good.append([0, k, t])
	good.sort_custom(func(a, b): return [a[0], a[1]] < [b[0], b[1]])
	for g in good.slice(0, 4):
		var r: Dictionary = g[2].recipe
		var now := look(r, i)
		if _better(was, now.marks, mark):
			return {"recipe": r, "look": now, "said": g[2].said, "flash": g[2].flash}
	return {}


## The mark is gone, and no other kind of mark came for it.
static func _better(was: Array, now: Array, mark: Dictionary) -> bool:
	var many := func(l: Array, kind: String) -> int: return l.filter(func(m): return m.kind == kind).size()
	for m in now:
		if many.call(now, m.kind) > many.call(was, m.kind) and not (mark.stop and not m.stop):   # (a STOP may leave advice behind)
			return false
	return many.call(now, mark.kind) < many.call(was, mark.kind)


static func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


## Openings where the straight way crosses a region: the nearest gap moved
## there first (a long way round), then a new one, then one at each end.
static func _gap_tries(recipe: Dictionary, i: int, s: Dictionary, mark: Dictionary) -> Array:
	var R := Gen.radius_of(s)
	var base := shapes(recipe, i, s)
	var ways: Array = []   # [from, to], system radii
	var from_home: bool = not s.get("outposts", {}).is_empty()
	var hub: Vector3 = s.outposts.values()[0] if from_home else (s.station if s.has("station") else s.jumps.values()[0])
	if mark.kind == "no_way_out":
		for g in s.jumps.values():
			ways.append([_flat(hub) / R, _flat(g) / R])
		ways.sort_custom(func(a, b): return a[0].distance_to(a[1]) < b[0].distance_to(b[1]))
	else:
		ways.append([_flat(hub) / R, _flat(mark.at) / R])
	var out: Array = []
	for half: float in [GAP, GAP * 1.6, GAP * 2.4]:
		for w in ways:
			for how in ["move", "cross", "ends"]:
				if how == "move" and mark.kind != "long_way":
					continue
				var list: Array = base.duplicate(true)
				var flash: Array = []
				for k in list.size():
					var sh: Dictionary = list[k]
					var hit: Array = []   # angles where the straight way lies in this band
					for q in 81:
						var p: Vector2 = w[0].lerp(w[1], q / 80.0)
						if absf(p.length() - float(sh.r)) < float(sh.w) and Gen.shape_runs(sh).any(func(u): return fposmod(p.angle() - float(u[0]), TAU) < float(u[1]) - float(u[0])):
							hit.append(p.angle())
					if hit.is_empty():
						continue
					flash.append(["region", k])
					if how == "ends":
						for e: Vector2 in w:
							add_gap(sh, e.angle(), half)
						continue
					var spread := 0.0
					for a in hit:
						spread = maxf(spread, absf(angle_difference(hit[0], a)))
					var mid: float = hit[0] + angle_difference(hit[0], hit[-1]) * 0.5
					if how == "move":
						if sh.gaps.is_empty():
							flash.pop_back()
							continue
						var near: Array = sh.gaps.reduce(func(a, b): return a if absf(angle_difference(a[0], mid)) <= absf(angle_difference(b[0], mid)) else b)
						near[0] = mid
						near[1] = maxf(float(near[1]), half)
					else:
						add_gap(sh, mid, minf(half + spread * 0.5, 0.9))
				if not flash.is_empty():
					out.append({"shapes": list, "recipe": with_shapes(recipe, i, s, list), "flash": flash,
						"said": "Moved the nearest gap onto the straight way" if how == "move" else ("Opened a gap on the straight way" if how == "cross" else "Opened a gap at each end of the way")})
	return out


static func _size_tries(recipe: Dictionary, i: int, s: Dictionary, mark: Dictionary) -> Array:
	var small: bool = mark.kind == "region_small"
	var out: Array = []
	var mid := (Gen.inner_orbit(s) / Gen.radius_of(s) + 1.0) * 0.5   # only the space out here counts
	var doors: Array = []   # where a bigger region must stay open
	for v: Vector3 in s.jumps.values() + s.get("outposts", {}).values():
		doors.append(_flat(v).angle())
	for n in range(2, 21, 2):
		for open: float in ([0.0, 1.3, 2.0] if small else [0.0]):
			var list := shapes(recipe, i, s)
			var flash: Array = []
			for k in list.size():
				var sh: Dictionary = list[k]
				if str(sh.kind) == "belt" and list.size() > 1:
					continue   # clouds first: a rock ring's width is its look
				flash.append(["region", k])
				sh.w = clampf(float(sh.w) + (0.025 if small else -0.025) * n, Gen.HAND_W_CLOUD, Gen.HAND_W[1])
				if small:   # thicker, longer and out where the ships are
					sh.r = move_toward(float(sh.r), mid, 0.02 * n)
					var more := minf(0.12 * n, (TAU - float(sh.to) + float(sh.from)) * 0.5)
					sh.from = float(sh.from) - more
					sh.to = float(sh.to) + more
				keep_in(sh)
				if open > 0.0:
					for a: float in doors:
						if Gen.shape_runs(sh).any(func(u): return fposmod(a - float(u[0]), TAU) < float(u[1]) - float(u[0])):
							add_gap(sh, a, GAP * open)
			if not flash.is_empty():
				out.append({"shapes": list, "recipe": with_shapes(recipe, i, s, list), "flash": flash,
					"said": "Made the clouds smaller" if not small else ("Made the clouds bigger" + (", with gaps at the gates" if open > 0.0 else ""))})
	return out


## What was changed in one home only goes back to what all homes share.
static func _home_tries(recipe: Dictionary) -> Array:
	var out: Array = []
	for what in [["gates"], ["regions"], ["gates", "regions"], ["gates", "regions", "all"]]:
		var r := recipe.duplicate(true)
		for h in recipe.homes:
			var one: Dictionary = r.systems[int(h)]
			if "gates" in what and one.has("places"):
				one.places.erase("gates")
			if "regions" in what:
				one.erase("regions")
		if "all" in what:
			r.erase("home_regions")
		if var_to_str(r) != var_to_str(recipe):
			out.append({"recipe": r, "flash": [], "said": {1: "Put the homes' gates back" if what[0] == "gates" else "All homes share their clouds again",
				2: "All homes share clouds and gates again", 3: "Put every home's clouds and gates back"}[what.size()]})
	return out


## Even ore again: first more fields in the poorer homes, then every home's
## ore as it was rolled.
static func _ore_tries(recipe: Dictionary) -> Array:
	var out: Array = []
	var g := Gen.generate(0, {"recipe": recipe.duplicate(true)}, 2)
	var most := 0
	for h in recipe.homes:
		most = maxi(most, Gen.home_ore(g.systems[int(h)]))
	var more := recipe.duplicate(true)
	var fits := true
	var where: Array = []
	for h in recipe.homes:
		var s: Dictionary = g.systems[int(h)]
		var need := ceili(most / Gen.HOME_ORE) - Gen.home_ore(s)
		var one: Dictionary = more.systems[int(h)]
		if need <= 0:
			continue
		if not one.has("places"):
			one["places"] = {}
		var list: Array = one.places.get("more_ore", [])
		while need > 0 and list.size() < GalaxyLib.MORE_MAX:
			var at := _ore_spot(s, list)
			list.append([at.x, at.y, GalaxyLib.ORE_KINDS[list.size() % GalaxyLib.ORE_KINDS.size()], need > 1])
			need -= 2 if need > 1 else 1
		one.places["more_ore"] = list
		where.append(str(one.name))
		fits = fits and need <= 0
	if fits:
		out.append({"recipe": more, "said": "Added ore fields in " + " and ".join(where), "flash": []})
	var back := recipe.duplicate(true)
	for h in recipe.homes:
		for k in ["no_ore", "more_ore"]:
			back.systems[int(h)].get("places", {}).erase(k)
	out.append({"recipe": back, "said": "Put the homes' ore back as it was", "flash": []})
	return out


## A free spot for one more ore field: clear of worlds, gates, the Outpost,
## the star and the other fields.
static func _ore_spot(s: Dictionary, list: Array) -> Vector2:
	var R := Gen.radius_of(s)
	var full: Array = list.map(func(o): return [Vector2(o[0], o[1]), 0.08])
	for p in s.pockets:
		full.append([_flat(p.pos) / R, 0.08])
	for p in s.planets:
		full.append([_flat(p[0]) / R, float(p[1]) / R + 0.06])
	for j in s.jumps.values() + s.get("outposts", {}).values():
		full.append([_flat(j) / R, 0.1])
	var lo := Gen.star_reach(s) / R + 0.1
	for k in 200:   # a sunflower's seeds: even all over the disc
		var q := Vector2.from_angle(k * 2.39996) * lerpf(0.4, 0.85, fmod(k * 0.618, 1.0))
		if q.length() > lo and full.all(func(f): return q.distance_to(f[0]) > f[1]):
			return q
	return Vector2(0.6, 0.0)


static func _place_tries(recipe: Dictionary, i: int, s: Dictionary, mark: Dictionary) -> Array:
	var R := Gen.radius_of(s)
	var reach := Gen.star_reach(s)
	var out: Array = []
	var world := func(k: int, to: Vector2, said: String) -> void:
		out.append({"recipe": with_world_at(recipe, i, s, k, to / R), "flash": [world_piece(s, k)], "said": said})
	for k in s.planets.size():
		var p: Array = s.planets[k]
		if str(p[3]) == "moon":
			continue
		var at := _flat(p[0])
		if mark.kind == "in_burn" and p[0] == mark.at:
			for more in [0.02, 0.06, 0.12]:
				world.call(k, at.normalized() * (reach + float(p[1]) + R * more), "Moved the world out of the star's reach")
		elif mark.kind == "overlap" and (p[0] as Vector3).distance_to(mark.at) < float(p[1]) + 1000.0:
			var spot := _flat(mark.at)
			var away := (at - spot).normalized() if at.distance_to(spot) > 1.0 else -spot.normalized()
			for a in [0.0, 0.7, -0.7, 1.4, -1.4, 2.2, -2.2, PI]:
				world.call(k, spot + away.rotated(a) * (float(p[1]) + 1200.0 + R * 0.03), "Moved the world aside")
	if mark.kind == "in_burn" and s.has("station") and s.station == mark.at:
		for more in [0.02, 0.06, 0.12]:
			var to: Vector2 = _flat(s.station).normalized() * (reach / R + more)
			out.append({"recipe": with_place(recipe, i, "station", "", [to.x, to.y]), "flash": [["station", 0]], "said": "Moved the exchange out of the star's reach"})
	return out
