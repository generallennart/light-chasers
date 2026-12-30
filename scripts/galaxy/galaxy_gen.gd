class_name GalaxyGen
## Builds a match map as plain data, the same on every machine for the same
## seed and settings. Rules from the design bible ("Galaxy and system
## generation"):
##   - one system per two players, 3 to 5, joined by jump lanes a few
##     light-years long; every system has 2 to 4 lanes, no long dead ends;
##   - homes as far apart as the lanes allow, a neutral system between two
##     homes where the map is big enough;
##   - every home gets the same resources (same layout, turned), Common or
##     Rich vein; rare types only in neutral systems;
##   - a system is a disc about 12 km across, over half of its content within
##     300 m of the system plane, jump points at the edge.
## Units: metres inside a system, light-years between systems.
##
## A system in world space: systems sit side by side along X, SPACING apart,
## all in one physics world (float precision stays below 1 cm).

const ST := preload("res://scripts/galaxy/system_types.gd")
const HomeMarks := preload("res://scripts/galaxy/home_marks.gd")

## Scale (thread "Fill the galaxy with varied systems", G 2026-12-10: big
## planets, "you decide" on size). Systems are 40 km discs; the in-system
## pulse cruise (Galaxy.cruise_mult) crosses one in about half a minute.
## 5 systems side by side stay within ~125 km of the origin (8 mm float steps,
## as before the rescale).
const SPACING := 50000.0          # metres between system centres in the world
const RADIUS := 20000.0           # reference disc radius, metres (each system has s.radius)
const WORM_CLEAR := 5000.0   # m: a wormhole mouth keeps this clear of worlds, gates and stations (beyond their keep radius)
const GAP := 12000.0              # metres of empty space between two systems' discs
const GATE_TILT_MIN := 3.0       # degrees a gate sits out of the system plane (up or down)
const GATE_TILT_MAX := 5.0 
const JUMP_RADIUS := 18000.0      # jump gates sit this far out
const PLANE_BAND := 400.0         # "near the plane"
const NEAR_PLANE_SHARE := 0.6     # share of content inside the band
const OUTPOST_RADIUS := 7500.0    # where the home Outpost sits (outside every heat band)
const PLANET_MAX_R := 16000.0     # planets stay inside this (clear of the gates)

## type -> look and content (system_types.gd). weights only matter for
## neutral systems.
const TYPES := ST.T
## Bible abundance knob: absent / scarce / normal / rich.
const ABUNDANCE := {"absent": 0.0, "scarce": 0.5, "normal": 1.0, "rich": 1.8}

const SYLLABLES := ["ka", "ve", "lo", "ri", "sen", "tal", "mor", "ae", "qu", "dra", "ni", "os", "tir", "ul", "zan", "pe", "cor", "vas", "il", "ny"]


## settings: Net.settings. players: humans at match start (bots don't count).
static func system_count(settings: Dictionary, players: int) -> int:
	var n := int(settings.get("systems", 0))
	var teams := team_count(settings)
	if n <= 0:
		# One system more than teams, as with two: where every system is a home
		# there is no Exchange and nothing to meet over.
		# Three teams get two such systems, so that no home borders on another.
		n = maxi(ceili(maxi(players, 1) / 2.0), 5 if teams >= 3 else teams + 1)
	return clampi(maxi(n, teams), 3, 5)


static func team_count(settings: Dictionary) -> int:
	if settings.get("recipe", {}).has("teams"):
		return clampi(int(settings.recipe.teams), 2, 4)   # a saved galaxy brings its teams
	return clampi(int(settings.get("teams", 2)), 2, 4)



static func generate(seed_value: int, settings: Dictionary, players: int) -> Dictionary:
	# A seed must give the same galaxy on every machine whatever was made there
	# before: nothing remembered from another galaxy (the keys round to a metre).
	for memory in [_home_template, _wo_cache, _rc_ring, _ring_cache, _cover_ring]:
		_own(memory).clear()
	CloudShape.forget()
	# A saved galaxy (recipe, see to_recipe) says what it pins; everything it
	# leaves open rolls as in any other galaxy.
	var recipe: Dictionary = settings.get("recipe", {})
	var pins: Array = recipe.get("systems", [])
	if not recipe.is_empty():
		seed_value = int(recipe.get("seed", seed_value))
	# The galaxy's own dice: layout, types, names, traders. Each system rolls
	# its content from its own seed, so changing one leaves the others alone.
	var rng := RandomNumberGenerator.new()
	# "roll" (the Galaxies screen): a recipe with holes in it. What a system
	# doesn't pin rolls from this seed, by the same rules as a new galaxy.
	var rolls: bool = pins.is_empty() or recipe.has("roll")
	var dice := int(recipe.get("roll", seed_value))
	rng.seed = dice
	var n := pins.size() if not pins.is_empty() else system_count(settings, players)
	var teams := team_count(settings)
	# Equal homes: galaxies saved before the rule keep their old homes.
	var equal: bool = recipe.is_empty() or int(recipe.get("homes_rule", 1)) >= 2
	# Systems of one galaxy differ in kind (rule 3); older saved ones roll as they did.
	var apart: bool = recipe.is_empty() or int(recipe.get("homes_rule", 1)) >= 3
	if equal and rolls and not settings.has("_home_try"):
		settings = settings.duplicate()
		settings["_home_try"] = _equal_try(seed_value, settings, players)
	var home_try := int(settings.get("_home_try", 0))
	var hrng := RandomNumberGenerator.new()
	hrng.seed = hash([dice, "homes", home_try])
	var g := {"seed": seed_value, "teams": teams, "systems": [], "lanes": [], "wormholes": [], "homes_rule": HOMES_RULE if apart else 2 if equal else 1}

	# --- Layout: a ring (no dead ends), a line for 3 systems with 2 teams so
	# a neutral system sits between the homes. 5 systems get one chord,
	# between two neutral ones.
	var lanes: Array = []
	var laid := {}
	if not recipe.has("lanes"):
		laid = _fair_layout(n, teams, dice)
	if recipe.has("lanes"):
		lanes = (recipe.lanes as Array).map(func(l): return [int(l[0]), int(l[1])])
	elif n == 3 and teams == 2:
		lanes = [[0, 1], [1, 2]]
	elif not laid.is_empty():
		lanes = laid.lanes
	else:
		for i in n:
			lanes.append([i, (i + 1) % n])
		if n == 5:
			lanes.append([1, 3])
	g["home_seed"] = int(recipe.get("home_seed", seed_value))
	# Homes: as far apart in lane hops as possible.
	var homes: Array = (recipe.homes as Array).map(func(h): return int(h)) if recipe.has("homes") else laid.homes if not laid.is_empty() else _pick_homes(n, lanes, teams, settings.get("separate_starts", false))

	# Galaxy-map positions (light-years): around a circle, jittered.
	var ly: Array = []
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.25, 0.25) + PI * 0.5
		var r := 5.0 + rng.randf_range(-0.8, 0.8) + (1.0 if n == 5 else 0.0)
		if n == 3 and teams == 2:   # a line: home, middle, home
			ly.append(Vector2((i - 1) * 6.0 + rng.randf_range(-0.6, 0.6), rng.randf_range(-1.5, 1.5)))
		elif not laid.is_empty():
			ly.append(laid.ly[i])
		else:
			ly.append(Vector2(cos(a), sin(a)) * r)
		if i < pins.size() and pins[i].has("ly"):
			ly[i] = Vector2(float(pins[i].ly[0]), float(pins[i].ly[1]))
		ly[i] = (ly[i] as Vector2).snapped(Vector2(0.001, 0.001))   # as a saved galaxy writes it

	# Types: homes share one gentle type (fair start), neutrals roll, as
	# varied as the pool allows. Lobby/Test Lab can force types.
	# G's review: each team's home rolls its own type from hostility 1-3 (a
	# harder home gets a start boost); nobody is told where the enemy lives.
	var names_used := {}
	var types_used := {}
	var forced: Array = settings.get("system_types", [])
	if recipe.has("roll"):
		forced = pins.map(func(p): return str(p.get("type", "")))
		for p in pins:
			if p.has("name"):
				names_used[str(p.name)] = true
			if p.has("type"):
				types_used[str(p.type)] = 1
	# The homes are drawn before anything else: systems of one galaxy differ.
	var home_kinds := {}
	var home_size := ""   # rule 2: the first home decides for all
	if apart:
		home_kinds = _home_kinds(hrng, settings, homes, lanes, teams)
		settings = settings.duplicate()
		settings["_taken"] = home_kinds.values()
		# Between two giant homes no third giant: the way to the enemy took 330 s, the mark is 240.
		settings["_no_giant"] = n == 3 and home_kinds.values().any(func(k): return ST.home_size(k) == "giant")
	for i in n:
		var home_of := []
		for t in teams:
			if homes[t] == i:
				home_of.append(t)
		var type: String = str(home_kinds[i]) if home_kinds.has(i) else _roll_home(hrng if equal else rng, settings, equal) if not home_of.is_empty() else _roll_type(rng, settings, types_used)
		if equal and not apart and not home_of.is_empty():
			for again in 30:
				if home_size in ["", ST.home_size(type)]:
					break
				type = _roll_home(hrng, settings)
		# A forced type lands on a home slot only if it could be a home (a
		# lone hole or strange star as a home would trap the team).
		if i < forced.size() and TYPES.has(str(forced[i])) and (home_of.is_empty() or ST.home_ok(str(forced[i]), equal)):
			type = str(forced[i])
		var pin: Dictionary = pins[i] if i < pins.size() else {}
		if TYPES.has(str(pin.get("type", ""))) and (home_of.is_empty() or ST.home_ok(str(pin.type), equal)):
			type = str(pin.type)
		if not home_of.is_empty():
			home_size = ST.home_size(type)
		types_used[type] = int(types_used.get(type, 0)) + 1
		var nm := _name(rng, names_used)
		if str(pin.get("name", "")) != "":
			nm = str(pin.name)
		var own: Array = [dice, "system", i]
		if home_try > 0 and not home_of.is_empty():
			own.append(home_try)
		g.systems.append({
			"seed": int(pin.get("seed", hash(own) & 0x7FFFFFFF)),
			"id": i, "name": nm, "type": type, "ly": ly[i], "homes": home_of,
			"offset": Vector3.ZERO,
			# Look seed for discs etc. (was the system id, so every galaxy's
			# system 1 hole got the same disc); no rng draw, nothing shifts.
			"disc_seed": hash([int(pin.get("seed", hash(own) & 0x7FFFFFFF)), "disc"]) & 0xFFFFF,
			"links": [], "jumps": {},
		})
	for l in lanes:
		var a: int = l[0]
		var b: int = l[1]
		g.systems[a].links.append(b)
		g.systems[b].links.append(a)
		g.lanes.append([a, b, snappedf(ly[a].distance_to(ly[b]), 0.1)])
	if rolls:   # a saved galaxy keeps the types it was saved with
		_keep_extremes_off_route(g, rng, settings, types_used, forced)
	if equal and pins.is_empty() and forced.is_empty() and int(settings.get("merchants", -1)) < 0:
		_room_for_exchange(g, settings, types_used)
	# Test lab "start in a system type" (QA: reach it fast): make sure one
	# neutral system next to team 0's home is that type.
	var ls := str(settings.get("lab_start", ""))
	if TYPES.has(ls) and not types_used.has(ls) and pins.is_empty():
		var home0: Dictionary = g.systems.filter(func(x): return 0 in x.homes)[0]
		var pick := -1
		for to in home0.links:
			if g.systems[to].homes.is_empty():
				pick = to
				break
		if pick < 0:
			for sy in g.systems:
				if sy.homes.is_empty():
					pick = sy.id
					break
		if pick >= 0:
			g.systems[pick].type = ls
			types_used[ls] = 1
	# Sizes (G: bigger stars are bigger; systems vary): radius per type +-20%,
	# laid side by side along X with a GAP between discs.
	var x := 0.0
	for s in g.systems:
		s["radius"] = ST.radius_m(s.type) * _srng(s, "size").randf_range(0.8, 1.2)
		if s.type == "red_dwarf" and s.homes.is_empty():
			s.radius *= CHAIN_SIZE
		# Room for the nearest orbit (Space.INNER_ORBIT star radii) inside
		# INNER_SHARE of the disc: a big star gets a big system.
		var bb: Dictionary = TYPES[s.type].body
		if str(bb.get("kind", "")) in ["star", "gas"] and s.type != "tangle":
			var full := (float(bb.r) * Space.BODY) * Space.INNER_ORBIT + float(bb.get("binary", 0.0)) * Space.BODY
			s.radius = maxf(float(s.radius), minf(full / Space.INNER_SHARE, Space.MAX_SYSTEM))
		s["level"] = ST.hostility(s.type)
		if not s.homes.is_empty():
			# Start help by home type (SystemTypes.HOME_HELP; lobby scale).
			var help: Array = ST.home_help(s.type)
			var k := float(settings.get("home_boost", 1.0))
			s["home_boost"] = float(help[0]) * k
			s["home_spares"] = int(round(float(help[1]) * k))
			s["home_scout"] = bool(help[2]) and k > 0.0
	# Laid out on a square grid round the origin (not one long row): space is
	# Space.SCALE times bigger now, and single-precision floats lose detail
	# far from the origin (2 m cells must not jitter).
	var cols := ceili(sqrt(float(g.systems.size())))
	var rows := ceili(float(g.systems.size()) / cols)
	var cell := 0.0
	for s in g.systems:
		cell = maxf(cell, 2.0 * float(s.radius) + GAP)
	for i in g.systems.size():
		var s: Dictionary = g.systems[i]
		s.offset = Vector3.ZERO if Space.STACKED else Vector3((i % cols - (cols - 1) * 0.5) * cell, 0, (i / cols - (rows - 1) * 0.5) * cell)
	# Jump points face the system they lead to, as on the galaxy map.
	for s in g.systems:
		for to in s.links:
			var trng := _srng(s, "gate %d" % to)
			var d: Vector2 = (ly[to] - s.ly).normalized()
			# Vision (space-big 1c): gates sit 15-25 degrees above or below the
			# plane, so an arrival looks ONTO the system, not along a line.
			var v := trng.randf_range(-1.0, 1.0)
			var el := deg_to_rad(GATE_TILT_MIN + (GATE_TILT_MAX - GATE_TILT_MIN) * absf(v)) * signf(v if v != 0.0 else 1.0)
			s.jumps[to] = Vector3(d.x * cos(el), sin(el), -d.y * cos(el)) * JUMP_RADIUS * _k(s)
	var fair_lanes := _fair_lanes(g)
	if fair_lanes:   # everybody meets there: its gates far apart
		for s in g.systems:
			if s.homes.is_empty() and s.links.size() >= 3:
				_spread_gates(s)
	# Disc group (vision): its gates stand >= DISC_GATE_SEP apart round the
	# star, so each gate meets its own stretch of ring (they still face
	# their neighbour roughly, as on the galaxy map).
	for s in g.systems:
		if (DISC_TYPES.has(str(s.type)) or is_giant(str(s.type))) and s.links.size() >= 2 and s.get("homes", []).is_empty():
			_spread_gates(s)
	# Fair homes: gates in the same order and at the same angles in all of them.
	var gate_angle := home_gate_angle(int(g.home_seed))
	var homes_all: Array = g.systems.filter(func(s): return not s.homes.is_empty() and str(s.type) != "tangle")
	for s in homes_all:
		_order_gates(s, gate_angle < 0.0)
		if fair_lanes:   # the gates to the free systems first, in every home
			var free: Array = s.links.filter(func(to): return g.systems[to].homes.is_empty())
			free.sort()
			s.links = free + s.links.filter(func(to): return not g.systems[to].homes.is_empty())
	_even_gates(homes_all, signf(gate_angle), fair_lanes)
	for i in pins.size():
		if pins[i].has("places"):
			_place_gates(g.systems[i], pins[i].places)
			_spread_gates(g.systems[i], PLACED_GATE_SEP)
			if not g.systems[i].homes.is_empty() and not pins[i].places.get("gates", {}).is_empty():
				_order_gates(g.systems[i], gate_angle < 0.0)
	# Each gate of Tangled space has its own hollow, with void between them.
	for s in g.systems:
		if str(s.type) == "tangle" and s.links.size() >= 2:
			_spread_gates(s, TANGLE_GATE_SEP)
	# Merchants (Exchanges): by the type's trader odds, never in a home. The
	# lobby's old "merchants" count, when set, still picks exactly that many.
	var merchants := int(settings.get("merchants", -1))
	var neutral: Array = []
	for s in g.systems:
		s["merchant"] = false
		if s.homes.is_empty():
			neutral.append(s.id)
	_shuffle(rng, neutral)
	if merchants >= 0:
		neutral.sort_custom(func(a, b): return float(TYPES[g.systems[a].type].traders) > float(TYPES[g.systems[b].type].traders))
		for k in mini(merchants, neutral.size()):
			g.systems[neutral[k]].merchant = true
	else:
		var any := false
		for k in neutral:
			if rng.randf() < float(TYPES[g.systems[k].type].traders):
				g.systems[k].merchant = true
				any = true
		# One Exchange at least (trading is part of the loop), at the system
		# that trades most.
		if not any and not neutral.is_empty():
			var best: int = neutral[0]
			for k in neutral:
				if float(TYPES[g.systems[k].type].traders) > float(TYPES[g.systems[best].type].traders):
					best = k
			if float(TYPES[g.systems[best].type].traders) > 0.0:
				g.systems[best].merchant = true

	for i in pins.size():
		if pins[i].has("trader") and g.systems[i].homes.is_empty():
			g.systems[i].merchant = bool(pins[i].trader)
	if settings.get("layout_only", false):
		return g   # what to_recipe() pins, without the content (milliseconds)

	# Fair homes (vision): every home's Outpost at the same share of its
	# system's radius (the farthest any home needs), so one region template
	# gives every team the same obstacle and route.
	var frac := 0.0
	for s in g.systems:
		if not s.homes.is_empty():
			frac = maxf(frac, outpost_r(s) / radius_of(s))
	var home_sets: Array = []   # per home: its own gates (aligned frame, first gate first), play ring
	var home_ios: Array = []
	var rmin := INF
	for s in g.systems:
		if not s.homes.is_empty():
			rmin = minf(rmin, radius_of(s))
			s["_home_lo"] = star_reach(s) / radius_of(s)   # this home's own real hazard (heat, horizon, binary), as drawn on its map; vision: a measure must not close a gap the pilot sees open
			home_ios.append(inner_orbit(s) / radius_of(s))
	for s in g.systems:
		if not s.homes.is_empty():
			s["home_outpost_frac"] = frac
			if not s.get("links", []).is_empty() and s.get("jumps", {}).has(s.links[0]):
				var g0: Vector3 = s.jumps[s.links[0]]
				var un := Basis(Vector3.UP, gate_angle - atan2(g0.z, g0.x)).inverse()
				var gs: Array = []
				for to in s.links:
					if s.jumps.has(to):
						gs.append(un * (s.jumps[to] as Vector3) / radius_of(s))
				home_sets.append({"name": str(s.name), "gates": gs, "io": inner_orbit(s) / radius_of(s), "lo": float(s._home_lo), "R": radius_of(s), "turn": gate_angle - atan2(g0.z, g0.x)})
	for s in g.systems:
		if not s.homes.is_empty():
			s["_home_rmin"] = rmin
			s["_home_ios"] = home_ios
			s["_home_sets"] = home_sets
			s["_home_io"] = home_ios.max() if not home_ios.is_empty() else inner_orbit(s) / radius_of(s)   # shared play ring: cover is judged there in every home
	# Content. Home template generated once and turned for each home.
	for s in g.systems:
		var srng := RandomNumberGenerator.new()
		srng.seed = hash([int(s.seed), "content"])
		var turn := srng.randf_range(0, TAU) if not s.homes.is_empty() else 0.0
		if not s.homes.is_empty() and not s.get("links", []).is_empty() and s.get("jumps", {}).has(s.links[0]):
			# Vision (fair homes): every home is turned so its first gate sits at
			# the same angle from its Outpost; the home region (same seed for
			# all homes) then gives every team the same obstacle and route.
			var g0: Vector3 = s.jumps[s.links[0]]
			turn = gate_angle - atan2(g0.z, g0.x)
		s["_turn"] = turn
		s["_gseed"] = int(g.home_seed)   # the homes' shared region
		s["_equal"] = equal
		_fill_system(s, srng, settings, not s.homes.is_empty())
		var t: Dictionary = TYPES[s.type]
		s["pirate_odds"] = float(t.pirates)
		s["haulers"] = int(t.haulers)
		if not s.homes.is_empty():
			# Each home has its own content now; a random turn is harmless.
			_turn_content(s, turn)
			_place_outposts(s, rng)
		else:
			# Pirates live in neutral systems, as many as the type draws.
			s["nests"] = []
			var nests := 0
			if int(settings.get("pirates", 1)) > 0:
				nests = clampi(int(float(t.pirates) * srng.randf_range(0.6, 1.6) + 0.25), 0, 3)
			for k in nests:
				var spot := _free_point(s, srng, 3500.0, 16000.0 * _k(s), 600.0, 0.8)
				var pl := _pick_solid_planet(s, srng)
				if pl >= 0 and srng.randf() < 0.35:
					spot = _surface_spot(s, pl, srng)
				if s.has("tangle"):
					# Pirates lurk in the inner hollows' fog.
					var hs: Array = s.tangle.hollows.filter(func(h): return int(h.gate) < 0)
					var h: Dictionary = hs[srng.randi_range(0, hs.size() - 1)]
					spot = h.pos + _rand_dir(srng) * float(h.r) * 0.4
				s.nests.append(spot)
			if s.merchant:
				# G: stations ON planets, not covering them.
				var pl := _pick_solid_planet(s, srng)
				if pl >= 0 and srng.randf() < 0.7:
					s["station"] = _surface_spot(s, pl, srng)
					s["station_planet"] = pl
				else:
					# Never in a prominence's reach or the star's glare (vision): from the nearest orbit out.
					var r0 := maxf(4000.0, inner_orbit(s))
					s["station"] = _free_point(s, srng, r0, maxf(12000.0 * _k(s), r0 + 8000.0), 800.0, 1.0)
				if SHELL_TYPES.has(s.type) and not is_giant(s.type) and Vector2(s.station.x, s.station.z).length() > radius_of(s) * 0.3:
					# Shell types: the exchange sits inside the shell (vision: what
					# players want lies on both sides of it).
					var r1 := maxf(4000.0, inner_orbit(s))
					s["station"] = _free_point(s, srng, r1, maxf(r1 + 8000.0, radius_of(s) * 0.25), 800.0, 1.0)
					s.erase("station_planet")
				if s.has("twin"):   # everybody meets in the street
					var c: Vector3 = s.twin
					s["station"] = c.normalized() * radius_of(s) * (WindArm.TWIN_OUT + WindArm.TWIN_AT - float(WindArm.TWIN_2[1])) * 0.5 + Vector3.UP * srng.randf_range(-300.0, 300.0)
					s.erase("station_planet")
				if s.has("tangle"):
					var hub: Dictionary = s.tangle.hollows.filter(func(h): return int(h.gate) < 0)[0]
					s["station"] = hub.pos + Vector3(0, 0, float(hub.r) * 0.3)
			if s.type in BELT_TYPES and not s.has("tangle") and not s.has("twin") and not s.has("chain"):
				_clouds_by_gates(s, Basis(), star_reach(s))
			if s.type in ["colliding_wind", "binary"]:
				s.features.append(WindArm.make(s) if s.type == "colliding_wind" else WindArm.make_ring(s))
				s["turns"] = true
			if not s.homes.is_empty():   # nobody watches a whole system from home (vision)
				s.features = s.features.filter(func(f): return str(f.kind) != "dark_knot")
			if s.type == "microquasar":
				_jet_lobes(s)
			if s.type == "boson":
				_boson_halo(s)
			if s.type == "lbv":
				_two_lobes(s)
			if s.type == "cepheid":
				_echo_shells(s)
			if s.type == "merging_bh":
				s.features.append(WindArm.make_merger(s))
				s["turns"] = true
			if s.type == "devourer":
				s.features.append(WindArm.make_feed(s))
				s["turns"] = true
			if s.type == "black_widow":
				s.features.append(WindArm.make_tail(s))
				s["turns"] = true
			if s.type == "magnetar" and s.homes.is_empty():
				s.features.append(MagField.make(s))
				if s.has("station"):   # nobody trades where shields are dead
					s["station"] = _free_point(s, srng, radius_of(s) * MagField.OUT, radius_of(s) * 0.8, 800.0, 1.0)
					s.erase("station_planet")
			if s.type == "brown_dwarf":
				# Its magnetic field holds a belt of charged gas (vision 24 Dec).
				s.features.append({"kind": "charged_belt", "pos": Vector3.ZERO, "inner": radius_of(s) * CHARGED_IN, "radius": radius_of(s) * CHARGED_OUT})
			if s.type in DOMINANT_TYPES:
				_dominant_region(s, Basis(), star_reach(s))
				if DISC_TYPES.has(s.type) or is_giant(s.type):
					_group_ore(s)
	# Strange stars shed strangelet clouds into their neighbours (doc).
	for s in g.systems:
		if s.type != "strange":
			continue
		for to in s.links:
			var o: Dictionary = g.systems[to]
			if o.homes.is_empty() and not o.has("tangle"):
				var nrng := _srng(o, "strangelets of %d" % int(s.id))
				if nrng.randf() >= 0.6:
					continue
				_add_feature(o, nrng, "strangelet", settings, star_reach(o))
				o.features[-1]["drifted"] = true
	_even_ore(g, settings)
	if equal:
		_even_worth(g)
	if recipe.has("home_regions"):
		g["home_regions"] = recipe.home_regions
	for i in pins.size():
		var ps: Dictionary = g.systems[i]
		if pins[i].has("regions") and not ps.has("tangle"):
			_lay_hand(ps, pins[i].regions)
			ps["regions"] = pins[i].regions
		elif recipe.has("home_regions") and not ps.homes.is_empty():
			_lay_hand(ps, recipe.home_regions, float(ps.get("_turn", 0.0)))
		if pins[i].has("places") and not ps.has("tangle"):
			_place_things(ps, pins[i].places)
			ps["places"] = pins[i].places
	var calm: Array = []   # neutral yellow stars laid by the dice, not by hand
	for i in g.systems.size():
		if g.systems[i].type == "common" and g.systems[i].homes.is_empty() and not (i < pins.size() and pins[i].has("regions")):
			calm.append(int(g.systems[i].id))
			if _empty_way(g.systems[i]):
				_make_belt(g.systems[i], settings, TYPES.common.mats, true, true)
	for i in g.systems.size():
		if g.systems[i].homes.is_empty() and not int(g.systems[i].id) in calm and not (i < pins.size() and pins[i].has("regions")):
			_thin_dust(g.systems[i])
	for s in g.systems:
		_stand_belts(s)
		if int(s.id) in calm:
			_ease_way(s)
			if _empty_way(s, true):
				_cloud_the_way(s)
		_pace_belts(s)
		if s.features.any(func(f): return f.get("torn", false)):
			_ore_in_debris(s)
		for f in s.features:
			if f.has("split"):
				_ore_on_faces(s, f)
		s.erase("_hold")
	# Meteor fields (G 2026-12-10: FTL-style constant bombardment, distinct
	# from single asteroids). Own rng per system, so the rest stays the same.
	for s in g.systems:
		_make_storms(s, _srng(s, "storms"), settings)
		if not s.homes.is_empty():
			s["storms"] = []   # fair homes: no meteor field in one home and not another
	# Rare wormholes (G: "I will demand rare wormholes").
	var wrng := RandomNumberGenerator.new()
	wrng.seed = hash([seed_value, "wormholes"])
	_make_wormholes(g, wrng, settings)
	# Vision: nobody arrives already inside a cloud that harms or blinds,
	# in any system type (except one whose whole space is the cloud).
	for s in g.systems:
		if not s.has("tangle") and s.type != "quiet_nebula":
			_clear_arrivals(s)
		_lay_strings(s)
		_lay_holes(s)
		_lay_rogues(s)
		_lay_plates(s)
		_lay_lens(s)
		_lay_near(s)
		_only_in_reach(s)
	# After the wanderers are laid: only one that found its place is of use.
	if pins.is_empty():
		_ensure_cool(g, settings)
	else:
		_saved_cool(g, pins, settings)
	g.cool.sort()
	if LandingSites.wanted(settings):
		LandingSites.add(g)
	if "--giant-asteroid" in OS.get_cmdline_user_args():
		GiantAsteroid.place_test(g)
	elif not "--no-giant" in OS.get_cmdline_user_args():
		GiantAsteroid.place(g)
		if LandingSites.wanted(settings):
			LandingSites.on_rock(g)
	for s in g.systems:
		_stop_worlds(s)
	_usable_ore(g)
	for s in g.systems:
		if s.features.any(func(f): return f.has("trio")):
			_rich_to_trio(s)
	if PureFields.wanted(settings):
		PureFields.add(g, seed_value)
	_place_finds(g)
	for s in g.systems:
		if is_soot(s):
			_dust_to_soot(s)
		if s.has("twin"):
			_pace_twin(s)
		if CLOUD_COST.has(s.type) and s.homes.is_empty():
			_pace_cloud(s)
		s["info"] = _info(g, s)
	return g


## A world on the move (retrograde) leaves behind what was built on it, and may run
## into what stands on its way: such a world stands still (29 Dec 2026: an Exchange
## hung in the void, and a world ran over it). The others go on.
const STOP_ROOM := 400.0   # m between its ground and a place
static func _stop_worlds(s: Dictionary) -> void:
	if not s.get("retrograde", false):
		return
	var spots: Array = s.jumps.values() + s.get("outposts", {}).values() + s.get("nests", []) \
			+ s.get("sites", []).map(func(x): return x.pos)
	for k in ["station", "rock_site"]:
		if s.has(k):
			spots.append(s[k] if s[k] is Vector3 else s[k].pos)
	for p: Array in s.planets:
		if p.size() < 5:
			continue
		var r0 := float(p[4].r0)
		for at: Vector3 in spots:   # its circle, and not where on it: it comes round in 8 to 15 minutes
			if Vector2(Vector2(at.x, at.z).length() - r0, at.y - float(p[4].y)).length() < float(p[1]) + STOP_ROOM:
				p.resize(4)
				break
	if not s.planets.any(func(p): return p.size() >= 5):
		s.erase("retrograde")


static func _cloud_first(s: Dictionary, p: Vector3) -> bool:
	for f in s.features:
		if f.has("arm") and WindArm.at(f.arm, p, 0.0) > 0.5:
			return true   # as it lies when the match begins (WindArm.clock runs in another match's time here)
	return cloud_at({"features": s.features.filter(func(f): return not f.has("arm"))}, p)


## Inside a cloud that stays where it is (a wall, a shell, a bank)?
static func cloud_at(s: Dictionary, local: Vector3) -> bool:
	for f in s.features:
		if (CloudShape.is_cloud(f) or f.has("arm")) and f.has("pos") and not f.has("orbit") and not f.has("motion") and str(f.kind) != "radiation_belt":
			if CloudShape.inside(f, local - (f.pos as Vector3)):
				return true
	return false


## A shell that is thin for its system holds ships longer, by the map, so that
## straight through costs 2 to 3 times the clear way: [times the clear way, km/s
## of a Dart in the open, s for each km of cloud at plain pace] (flown 24 Dec).
const CLOUD_COST := {"cataclysmic": [2.1, 5.5, 1.22], "blue_giant": [2.4, 9.5, 1.22], "merging_bh": [1.6, 5.5, 1.22], "devourer": [2.1, 5.5, 1.22], "boson": [2.3, 5.5, 1.22]}
static func _pace_cloud(s: Dictionary) -> void:
	var cost: Array = CLOUD_COST[s.type]
	var gates: Array = s.jumps.values()
	var paces: Array = []
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a: Vector3 = gates[i]
			var n := 0
			for k in 300:
				n += int(_cloud_first(s, a.lerp(gates[j], (k + 0.5) / 300.0)))
			var km := a.distance_to(gates[j]) / 1000.0
			var cloud := km * n / 300.0
			var way := [a] + clear_way(s, a, gates[j]) + [gates[j]]
			var clear := 0.0
			for k in way.size() - 1:
				clear += (way[k] as Vector3).distance_to(way[k + 1]) / 1000.0
			paces.append(cloud * cost[2] / maxf(cost[0] * clear / cost[1] - (km - cloud) / cost[1], 1.0))
	if not paces.is_empty():
		s["lobe_pace"] = clampf(paces.reduce(func(x, y): return x + y, 0.0) / paces.size(), 0.4, 1.6)
		s["cloud_stop"] = true


## How fast the gas of a wide binary's discs is crossed (times plain cruise), for
## each straight way of its own, so that every one of them costs TWIN_COST clear
## ways. Reckoned from a Dart's flights on seven ways (28 Dec).
const TWIN_COST := 2.5
static func _pace_twin(s: Dictionary) -> void:
	var gates: Array = s.jumps.values()
	var ways := []
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a: Vector3 = gates[i]
			var b: Vector3 = gates[j]
			var km := a.distance_to(b) / 1000.0
			var n := 0
			for k in 300:
				n += int(_cloud_first(s, a.lerp(b, (k + 0.5) / 300.0)))
			var gas := km * n / 300.0
			if gas < 6.0:
				continue   # two gates beside each other
			if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, a, b).length() < radius_of(s) * WindArm.TWIN_IN:
				gas *= 1.35   # it has to go round the sun inside its disc
			var pts: Array = [a] + clear_way(s, a, b) + [b]
			var way := 15.0
			var gone := 0.0
			for k in range(1, pts.size()):
				gone += (pts[k - 1] as Vector3).distance_to(pts[k])
				# (A sharp turn at full speed costs; not the last one, into the gate.)
				if k < pts.size() - 2 and gone > 90000.0 and rad_to_deg((pts[k] - pts[k - 1]).angle_to(pts[k + 1] - pts[k])) > 50.0:
					way += 6.0
			way += gone / 11500.0
			ways.append([Vector2(a.x, a.z), Vector2(b.x, b.z), clampf(gas / (0.82 * (TWIN_COST * way - 19.0 - maxf(km - gas, 0.0) / 10.0)), 0.35, 1.8)])
	s["lobe_pace"] = 1.0
	s["lobe_ways"] = ways
	s["cloud_stop"] = true


## Cruise in this system's gas at a local point, times plain cruise.
static func lobe_pace(s: Dictionary, local: Vector3) -> float:
	return BeltField.way_value(s.lobe_ways, local, 1.0) if s.has("lobe_ways") else float(s.lobe_pace)


## A carbon star's clouds are laid by the rules of dust and are soot: slow and
## hiding, harmless (vision 24 Dec). How fast it is crossed (soot_pace, times
## plain cruise) follows from how much of it lies between the gates and how long
## the clear way takes, so straight costs 2 to 3 times the clear way on every
## map. The numbers are a Dart's, flown on three maps: the clear way takes about
## 35 s and 35 s more for each radian it bends, the open rest of the straight
## way 55 s, and soot is crossed at SOOT_SPEED times the pace.
## A red giant's shed shell is the same outside the homes: it was a wall.
## Straight, in clear ways, by the estimate below (flown: 2 to 3 in both; a red
## giant's shell bends the way more than it costs).
const SOOT_COST := {"carbon_star": 2.45, "red_giant": 2.0, "cepheid": 2.0}
static func is_soot(s: Dictionary) -> bool:
	return s.type == "carbon_star" or (SOOT_COST.has(s.type) and s.homes.is_empty())


static func _dust_to_soot(s: Dictionary) -> void:
	for f in s.features:
		if f.kind == "dust":
			f.kind = "soot"
	var gates: Array = s.jumps.values()
	var paces: Array = []
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a: Vector3 = gates[i]
			var n := 0
			for k in 300:
				n += int(Phenomena.soot_in(s, a.lerp(gates[j], (k + 0.5) / 300.0), 0.0))
			var way := clear_way(s, a, gates[j])
			var bends := 0.0
			for k in range(1, way.size() - 1):
				bends += absf((way[k] - way[k - 1] as Vector3).angle_to(way[k + 1] - way[k]))
			var clear := 35.0 + 35.0 * (bends if way.size() > 1 else 2.0)
			paces.append(a.distance_to(gates[j]) * n / 300.0 / Phenomena.SOOT_SPEED / (float(SOOT_COST[s.type]) * clear - 55.0))
	s["soot_pace"] = clampf(paces.reduce(func(x, y): return x + y, 0.0) / maxf(paces.size(), 1.0), 0.5, 12.0)


## A system's own dice for one purpose.
static func _srng(s: Dictionary, what: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([int(s.seed), what])
	return r


## A galaxy as a recipe: small, plain data (JSON) that generate() turns back
## into the same galaxy, given in settings.recipe. It pins what the galaxy's
## shared dice decided; each system's content follows from its own seed.
const RECIPE_VERSION := 1
static func to_recipe(g: Dictionary, title := "") -> Dictionary:
	var homes: Array = []
	homes.resize(int(g.teams))
	var list: Array = []
	for s in g.systems:
		for t in s.homes:
			homes[int(t)] = int(s.id)
		var one := {"seed": int(s.seed), "type": str(s.type), "name": str(s.name), "ly": [snappedf(s.ly.x, 0.001), snappedf(s.ly.y, 0.001)], "trader": bool(s.merchant)}
		if s.has("cool_extra"):
			one["extra"] = str(s.cool_extra)
		if s.has("regions"):
			one["regions"] = s.regions
		if s.has("places"):
			one["places"] = s.places
		list.append(one)
	var out := {"v": RECIPE_VERSION, "homes_rule": int(g.get("homes_rule", 1)), "title": title, "seed": int(g.seed), "home_seed": int(g.get("home_seed", g.seed)), "teams": int(g.teams),
		"homes": homes, "lanes": g.lanes.map(func(l): return [int(l[0]), int(l[1])]), "systems": list}
	if g.has("home_regions"):
		out["home_regions"] = g.home_regions
	return out


## What a home's ore counts for: its fields, rich ones double. Strange matter
## is a hazard, not ore.
static func home_ore(s: Dictionary) -> int:
	var sum := 0
	for p in s.pockets:
		if str(p.material) != "strange_matter":
			sum += 2 if p.rich else 1
	return sum


## What the rocks of a home hold together.
static func home_yield(s: Dictionary) -> float:
	var sum := 0.0
	for r in s.rocks:
		if str(r[2]) not in ["", "strange_matter"]:
			sum += float(r[3])
	return sum


## Equal homes (vision 29 Dec 2026): the better placed home wins a match. So all
## homes of a galaxy are of one size group, hold the same first fields at the
## same places, and as much ore in reach; a draw whose gates or raid ways differ
## too much in flight time (HomeMarks) is drawn again. Nothing in a match evens
## them afterwards.
const HOMES_RULE := 3
const HOME_TRIES := 24
const LONGEST_WAY := 304.0   # seconds by the layout alone; the clear way then stays under 300 (60 maps, tools/way_legs.gd)
const JUMP_TAKES := 13.0
const EVEN_WORTH := 0.06   # so far from the mean may a home lie, in each material


## Which draw of the homes is the first one that is equal, or the best of all.
static func _equal_try(seed_value: int, settings: Dictionary, players: int) -> int:
	var ask := settings.duplicate()
	ask["layout_only"] = true
	var best := 0
	var least := INF
	for k in HOME_TRIES:
		ask["_home_try"] = k
		var g := generate(seed_value, ask, players)
		var m := HomeMarks.ways(g, layout_outposts(g), HomeMarks.straight)
		if m.size() < 2:
			return 0
		var off := maxf(HomeMarks.ratio(m, "gate") / HomeMarks.GATE, HomeMarks.ratio(m, "way") / HomeMarks.WAY)
		if m.size() == 2 and int(settings.get("recipe", {}).get("homes_rule", HOMES_RULE)) >= 3:   # Outpost to Outpost, two jumps: never over LONGEST_WAY (vision, 30 Dec 2026)
			var whole: float = m[0].gate + m[0].way - 2.0 * (HomeMarks.JUMP_SECS - JUMP_TAKES)
			off = maxf(off, 0.96 * whole / LONGEST_WAY)
		if off < least - 0.001:
			least = off
			best = k
		if off <= 0.96:   # (the real clear ways differ a little more than the layout)
			break
	return best


## Where the Outposts will stand, team -> place, before a system is filled.
static func layout_outposts(g: Dictionary) -> Dictionary:
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty())
	var frac := 0.0
	for s in homes:
		frac = maxf(frac, outpost_r(s) / radius_of(s))
	var out := {}
	for s in homes:
		var turn := 0.0
		if not s.links.is_empty():
			var g0: Vector3 = s.jumps[s.links[0]]
			turn = home_gate_angle(int(g.home_seed)) - atan2(g0.z, g0.x)
		for k in s.homes.size():
			out[int(s.homes[k])] = Basis(Vector3.UP, turn + PI * k) * Vector3(radius_of(s) * frac, 0, 0)
	return out


## The same first fields for every home, in metres from its Outpost: at least
## what a start needs (HomeMarks.FIRST_ORE), rolled once for the galaxy.
const FIRST_FIELDS := ["ferrite", "volatiles", "ferrite", "ferrite", "volatiles", "ferrite"]
static func _first_fields(s: Dictionary, spot: Vector3, settings: Dictionary) -> void:
	for roll in 20:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([int(s.get("_gseed", 0)), "first fields", roll])
		var try := {"pockets": [], "rocks": []}
		for mat in FIRST_FIELDS:
			if _abund(mat, settings) <= 0.0:
				continue
			var off := Vector3(rng.randf_range(600.0, 1900.0), 0, 0).rotated(Vector3.UP, rng.randf_range(0, TAU))
			off.y = rng.randf_range(-150.0, 150.0)
			_add_pocket(try, rng, spot + off, mat, rng.randf() < 0.3, rng.randi_range(3, 8), settings, TYPES.common)
		var enough := true
		for what in HomeMarks.FIRST_ORE:
			var got := 0.0
			for r in try.rocks:
				if str(r[2]) == what:
					got += float(r[3])
			enough = enough and (got >= float(HomeMarks.FIRST_ORE[what]) * 1.2 or _abund(what, settings) <= 0.0)
		if enough or roll == 19:
			var n: int = s.pockets.size()
			for p in try.pockets:
				p["first"] = true
				s.pockets.append(p)
			for r in try.rocks:
				r[5] = int(r[5]) + n
				s.rocks.append(r)
			return


## Then what lies in reach is evened, Ferrite and Volatiles each on its own (a
## home without Volatiles prints nothing): fields of a home that has too much of
## one hold the other, and the last bit is how much its rocks hold. All homes
## meet at their mean, so a map has no more ore for it. Not the first fields.
static func _even_worth(g: Dictionary) -> void:
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty() and s.has("outposts"))
	for s in homes:
		for r in s.rocks:
			r[2] = _usable(str(r[2]), int(r[5]), true)
		for i in s.pockets.size():
			s.pockets[i].material = _usable(str(s.pockets[i].material), i, true)
	if homes.size() < 2:
		return
	var mean := {}
	for what in HomeMarks.FIRST_ORE:
		mean[what] = homes.reduce(func(sum, s): return sum + _held(s, what), 0.0) / homes.size()
	for s in homes:
		_trade_fields(s, mean)
		for what in mean:
			var own := _held(s, what)
			var goal := clampf(own, float(mean[what]) * (1.0 - EVEN_WORTH), float(mean[what]) * (1.0 + EVEN_WORTH))
			var open := 0.0
			for r in s.rocks + s.gas:
				if str(r[2]) == what and not _is_first(s, r):
					open += float(r[3])
			if open > 0.0 and goal != own:
				var k := clampf(1.0 + (goal - own) / open, 0.2, 4.0)
				for r in s.rocks + s.gas:
					if str(r[2]) == what and not _is_first(s, r):
						r[3] = roundf(float(r[3]) * k)


static func _held(s: Dictionary, what: String) -> float:
	return HomeMarks.held(s, s.outposts.values()[0], what)


static func _is_first(s: Dictionary, r: Array) -> bool:
	return r.size() > 5 and int(r[5]) >= 0 and s.pockets[int(r[5])].get("first", false)


## Fields change what they hold as long as that brings both materials nearer to the mean.
static func _trade_fields(s: Dictionary, mean: Dictionary) -> void:
	var have := {"ferrite": _held(s, "ferrite"), "volatiles": _held(s, "volatiles")}
	var off := func(f: float, v: float) -> float: return absf(f / maxf(mean.ferrite, 1.0) - 1.0) + absf(v / maxf(mean.volatiles, 1.0) - 1.0)
	for turn in s.pockets.size():
		var best := -1
		var least: float = float(off.call(have.ferrite, have.volatiles)) - 0.02
		var moved := {}
		for i in s.pockets.size():
			var p: Dictionary = s.pockets[i]
			var m := str(p.material)
			if p.get("first", false) or not have.has(m):
				continue
			var n := 0.0
			for r in s.rocks:
				if int(r[5]) == i and str(r[2]) == m:
					n += float(r[3])
			var to: float = n if m == "ferrite" else -n
			var now: float = off.call(have.ferrite - to, have.volatiles + to)
			if now < least:
				least = now
				best = i
				moved = {"ferrite": have.ferrite - to, "volatiles": have.volatiles + to}
		if best < 0:
			return
		have = moved
		var field: Dictionary = s.pockets[best]
		var was := str(field.material)
		var mat := "volatiles" if was == "ferrite" else "ferrite"
		var kinds: Array = ST.KINDS_FOR[mat]
		field.material = mat
		field.kind = kinds[best % kinds.size()]
		for r in s.rocks:
			if int(r[5]) == best and str(r[2]) == was:
				r[2] = mat
				r[6] = field.kind


## Fair homes (vision: twice the ore decides a match): the richest home has at
## most HOME_ORE times the ore of any other. A poorer home gets copies of
## fields the richest one has, at the same place seen from its own Outpost
## where that is free; nobody loses any.
const HOME_ORE := 1.5
static func _even_ore(g: Dictionary, settings: Dictionary) -> void:
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty())
	if homes.size() < 2:
		return
	var best: Dictionary = homes[0]
	for s in homes:
		if home_ore(s) > home_ore(best):
			best = s
	var from: Array = best.pockets.filter(func(p): return str(p.material) != "strange_matter")
	var back := Basis(Vector3.UP, -float(best.get("_turn", 0.0)))
	for s in homes:
		var lack := ceili(home_ore(best) / HOME_ORE) - home_ore(s)
		if lack <= 0:
			continue
		var rng := _srng(s, "even ore")
		var b := Basis(Vector3.UP, float(s.get("_turn", 0.0))) * back
		var near := star_reach(s) + 1500.0
		var order: Array = range(from.size())
		_shuffle(rng, order)
		for k in order:
			if lack <= 0:
				break
			var f: Dictionary = from[k]
			var at: Vector3 = b * (f.pos as Vector3) * (radius_of(s) / radius_of(best))
			if at.length() < near or not is_free(s, at, 250.0):
				at = _free_point(s, rng, near, maxf(near + 3000.0, 17000.0 * _k(s)), 250.0)
			_add_pocket(s, rng, at, str(f.material), f.rich, int(f.count), settings, TYPES[s.type])
			lack -= 2 if f.rich else 1
	# As many fields can still hold a fifth of the ore: then each rock of the
	# poorer home holds more.
	var most := 0.0
	for s in homes:
		most = maxf(most, home_yield(s))
	for s in homes:
		var own := home_yield(s)
		if own > 0.0 and own * HOME_ORE < most:
			for r in s.rocks:
				if str(r[2]) != "strange_matter":
					r[3] = float(r[3]) * most / (own * HOME_ORE)


## Every ore rock holds something a laser can cut and a base or an Exchange
## takes: Ferrite, Volatiles or rare matter (one ore rock in four held nothing
## of use, counted 23 Dec 2026). Rocks of the old materials keep their place,
## size and kind and hold one of the two. Homes hold no rare matter: a rare
## home rock would be luck, not play.
static func _usable_ore(g: Dictionary) -> void:
	for s in g.systems:
		var home: bool = not s.homes.is_empty()
		for r in s.rocks:
			r[2] = _usable(str(r[2]), int(r[5]), home)
			if Items.is_rare(r[2]):
				r[3] = rare_amount(float(r[1]), r[2])
		for i in s.pockets.size():
			s.pockets[i].material = _usable(str(s.pockets[i].material), i, home)


## A pocket stays one material: a third of the crystal ones turn to Volatiles.
static func _usable(m: String, pocket: int, home := false) -> String:
	if m == "" or EconDefs.MATERIALS.has(m) or (Items.is_rare(m) and not home):
		return m
	return "volatiles" if m == "biomass" or (m == "lumen" and pocket % 3 == 0) else "ferrite"


## Pieces of rare matter in a rock: RARE_ROCK_WORTH times the value of the
## Ferrite in a rock of that size, at least one, always whole.
static func rare_amount(rad: float, m: String) -> float:
	var value := minf(EconDefs.RARE_ROCK_MAX, _amount(rad, false, "ferrite", {}) * EconDefs.RARE_ROCK_WORTH)
	return maxf(1.0, roundf(value / float(Items.KINDS[m].value)))


## Finds (scripts/economy/finds.gd): one to three wrecks, caches or abandoned
## ships per galaxy, never at a home, each beside an ore field that does not
## hurt. And every galaxy of three or more systems holds at least one source of
## the really rare kinds, a rock field or a big cache, a different one from
## match to match (vision, 23 Dec: findable by scouting).
const FINDS := [1, 3]
## In this share of galaxies (3 or more systems) three finds each have one piece
## of strange matter beside them: together one strange warhead. So a crew that
## finds one piece knows there are two more (vision, 23 Dec: 1 match in 8 to 10).
const STRANGE_MATCH := 0.11
const STRANGE_PIECES := 3   # what a warhead needs (specs/fabricator-strange-loads-plan.md)
const REALLY_RARE := ["heavy_metals", "neutronium", "axion_condensate", "antimatter", "strange_matter"]

static func _place_finds(g: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(g.seed), "finds"])
	var far: Array = g.systems.filter(func(s): return s.homes.is_empty() and not s.has("tangle") and not _safe_pockets(s).is_empty())
	for s in g.systems:
		s["finds"] = []
	# Knotted space takes no wreck or cache (they could lie in a wall), but its
	# ore can be the rare source when there is no other neutral system.
	var knots := far.is_empty()
	if knots:
		far = g.systems.filter(func(s): return s.homes.is_empty() and not _safe_pockets(s).is_empty())
	if far.is_empty():
		return
	var count := 0 if knots else rng.randi_range(FINDS[0], FINDS[1])
	var strange: bool = not knots and g.systems.size() >= 3 and rng.randf() < STRANGE_MATCH
	for k in maxi(count, STRANGE_PIECES) if strange else count:
		var s := _drawn(g, far, k)
		var own := _srng(s, "find%d" % k)
		var kind: String = ["cache", "derelict", "half_ship"][_pick_index(own, [5, 3, 2])]
		_add_find(s, own, kind, 0)
		if strange and k < STRANGE_PIECES:
			s.finds[-1]["strange"] = 1
	if g.systems.size() < 3 or not rare_sources(g).is_empty():
		return
	var s := _drawn(g, far, "rare")
	g["rare_put"] = int(s.id)   # the one system another one's change can touch
	var own := _srng(s, "rare")
	var roll := own.randi() % (2 if knots else 3)
	if roll == 2:
		_add_find(s, own, "cache", 3)
		return
	# One of its ore fields holds something better.
	var m: String = ["neutronium", "heavy_metals"][roll]
	var spots := _safe_pockets(s)
	var pk: int = spots[own.randi() % spots.size()]
	s.pockets[pk].material = m
	s.pockets[pk].kind = ST.KINDS_FOR[m][0]
	for r in s.rocks:
		if int(r[5]) == pk and str(r[2]) != "":
			r[2] = m
			r[6] = ST.KINDS_FOR[m][0]
			r[3] = rare_amount(float(r[1]), m)


## One system of the list, by a number of its own: a change to another system
## in the designer does not deal the finds of the whole galaxy anew.
static func _drawn(g: Dictionary, list: Array, what: Variant) -> Dictionary:
	var best: Dictionary = list[0]
	for s in list:
		if hash([int(g.seed), "draw", what, int(s.id)]) > hash([int(g.seed), "draw", what, int(best.id)]):
			best = s
	return best


static func _pick_index(rng: RandomNumberGenerator, weights: Array) -> int:
	var roll := rng.randi() % int(weights.reduce(func(a, b): return a + b))
	for i in weights.size():
		roll -= int(weights[i])
		if roll < 0:
			return i
	return 0


static func _safe_pockets(s: Dictionary) -> Array:
	var with_ore := {}
	for r in s.rocks:
		if str(r[2]) != "":
			with_ore[int(r[5])] = true
	return with_ore.keys().filter(func(k): return k >= 0 and k < s.pockets.size() and not s.pockets[k].get("pure", false) and not _find_hurts(s, s.pockets[k].pos))


## A find must still be there when someone comes: not where ore hurts, and not
## in a meteor field.
static func _find_hurts(s: Dictionary, pos: Vector3) -> bool:
	return pocket_hurts(s, pos) or s.get("storms", []).any(func(st): return pos.distance_to(st.pos) < float(st.radius) + 300.0)


## tier 0 = by how hostile the system is.
static func _add_find(s: Dictionary, rng: RandomNumberGenerator, kind: String, tier: int) -> void:
	var spots := _safe_pockets(s)
	var at: Vector3 = s.pockets[spots[rng.randi() % spots.size()]].pos
	var side := Vector3(rng.randf_range(-1, 1), 0.0, rng.randf_range(-1, 1)).normalized()
	if side.length() < 0.5:
		side = Vector3.RIGHT
	for d in [500.0, 700.0, -500.0, -700.0, 350.0]:
		if not _find_hurts(s, at + side * d):
			at += side * d
			break
	if tier == 0:
		tier = clampi(int(ceil(ST.hostility(s.type) / 2.0)), 1, 3)
	s.finds.append({"kind": kind, "pos": at, "tier": tier, "seed": rng.randi(), "sys": int(s.id)})


## [[system id, what]] of every source of the really rare kinds.
static func rare_sources(g: Dictionary) -> Array:
	var out := []
	for s in g.systems:
		var seen := {}
		for r in s.rocks:
			if str(r[2]) in REALLY_RARE:
				seen[r[2]] = true
		for m in seen:
			out.append([int(s.id), m])
		for f in s.get("finds", []):
			if f.kind == "cache" and int(f.tier) == 3:
				out.append([int(s.id), "cache"])
	return out


## Meteor fields: [{pos (local), radius, rate (meteors per minute per ship)}].
## Clear of the star, the Outposts, jump points and stations. Lobby
## "meteor_fields" (true) turns them off.
const STORM_COUNT := {"shattered": [3, 4], "rich": [1, 2], "common": [1, 2], "nebula": [0, 1],
	"binary": [1, 2], "flare": [1, 2], "white_hole": [2, 3], "red_giant": [1, 1], "protoplanetary": [1, 2],
	"magnetar": [1, 2], "brown_dwarf": [1, 1], "blue_giant": [1, 1], "merging_bh": [1, 2]}
const STORM_RATE := 24.0          # meteors per minute per ship inside a field
const STORM_RADIUS := [650.0, 1100.0]


static func _make_storms(s: Dictionary, rng: RandomNumberGenerator, settings: Dictionary) -> void:
	s["storms"] = []
	if not bool(settings.get("meteor_fields", true)):
		return
	if s.has("tangle"):
		return   # the hollows are too small for a meteor field
	var range_n: Array = STORM_COUNT.get(s.type, [0, 1])
	var n := rng.randi_range(range_n[0], range_n[1])
	var keep_clear: Array = []
	for t in s.get("outposts", {}):
		keep_clear.append([s.outposts[t], 2600.0])
	for to in s.get("jumps", {}):
		keep_clear.append([s.jumps[to], 1300.0])
	if s.has("station"):
		keep_clear.append([s.station, 1500.0])
	for k in s.get("keep", []):
		keep_clear.append([k[0], k[1]])
	var tries := 0
	while s.storms.size() < n and tries < 80:
		tries += 1
		# Space-big (vision): a meteor field is a region you see from arrival.
		var r := maxf(rng.randf_range(STORM_RADIUS[0], STORM_RADIUS[1]), rng.randf_range(0.05, 0.09) * radius_of(s) * Space.CLOUD_SHARE)
		var p := _disc_point(rng, maxf(3000.0, inner_orbit(s) * 0.6) + r, maxf(16500.0 * _k(s), radius_of(s) * 0.85) - r * 0.5, 0.8)
		var ok := true
		for kc in keep_clear:
			if p.distance_to(kc[0]) < kc[1] + r:
				ok = false
				break
		for st in s.storms:
			if p.distance_to(st.pos) < st.radius + r + 600.0:
				ok = false
		for f in s.features:
			# A gate's own opening through a dust ring is the safe way in (vision).
			if f.has("arm") and not WindArm.rim(f.arm).is_empty():
				for h in f.arm.holes:
					var out := Vector3(h.x, 0, h.y)
					var q := Geometry3D.get_closest_point_to_segment(Vector3(p.x, 0, p.z), out * 1.25, out - out.normalized() * h.w * 1.4)
					ok = ok and q.distance_to(Vector3(p.x, 0, p.z)) > float(h.z) + r + 1500.0
			# Standing rock (disc ring, belt) is the region: no meteor field sits in it.
			if BeltField.is_wall(f):
				var pr := Vector2(p.x, p.z).length()
				if pr > float(f.inner) - r - 1000.0 and pr < float(f.radius) + r + 1000.0:
					ok = false
		if s.has("twin"):   # not in a sun's gas, where nobody sees it, nor in the street
			var street: Vector3 = (s.twin as Vector3) * 0.57
			ok = ok and p.length() > radius_of(s) * WindArm.TWIN_OUT + r and p.distance_to(s.twin) > radius_of(s) * float(WindArm.TWIN_2[1]) + r and p.distance_to(street) > radius_of(s) * 0.3 + r
		if ok:
			var rate := STORM_RATE * rng.randf_range(0.7, 1.4) * float(settings.get("meteor_rate", 1.0))
			s.storms.append({"pos": p, "radius": r, "rate": rate, "drift": rng.randf_range(0.0, TAU)})


## Fair lanes for three and four teams (vision 28 Dec 2026): every home has as
## many gates as the others, leading to the same kinds of system. In a ring one
## or two teams lay between two enemies and went out first in every match.
## Four teams: the free system in the middle, the homes neighbours two by two.
## Three teams: two free systems with a lane to every home; with four systems
## one, and all homes border on each other.
## {} = nothing to mend: two teams, or every system is a home.
static func _fair_layout(n: int, teams: int, dice: int) -> Dictionary:
	if teams < 3 or n <= teams:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([dice, "fair lanes"])
	var lanes: Array = []
	var ly: Array = []
	for f in range(teams, n):   # the homes are systems 0 to teams - 1
		for h in teams:
			lanes.append([h, f])
	# All lanes of one kind within a tenth of the same length.
	var r := rng.randf_range(5.6, 6.4)
	var turn := rng.randf_range(-0.2, 0.2)
	if teams == 4:
		lanes.append_array([[0, 1], [2, 3]])
		for a in [37.0, -37.0, 143.0, 217.0]:
			ly.append(Vector2.from_angle(deg_to_rad(a) + turn) * r * rng.randf_range(0.97, 1.03))
		ly.append(Vector2.ZERO)
	elif n == 5:
		for h in 3:
			ly.append(Vector2(0.0, (h - 1) * 2.4).rotated(turn))
		ly.append_array([Vector2(-r, 0.0).rotated(turn), Vector2(r, 0.0).rotated(turn)])
	else:
		lanes.append_array([[0, 1], [1, 2], [2, 0]])
		for h in 3:
			ly.append(Vector2.from_angle(TAU * h / 3 + PI * 0.5 + turn) * r * rng.randf_range(0.97, 1.03))
		ly.append(Vector2.ZERO)
	# Which team lives where, and so who is whose neighbour, is the seed's roll.
	var homes: Array = range(teams)
	_shuffle(rng, homes)
	return {"lanes": lanes, "homes": homes, "ly": ly}


## Do all homes (three or more) have the same kinds of neighbour, at least one
## of them free? Read from the lanes, so a saved galaxy stays the same one.
static func _fair_lanes(g: Dictionary) -> bool:
	var homes: Array = g.systems.filter(func(s): return not s.homes.is_empty())
	if homes.size() < 3 or homes.size() < int(g.teams):
		return false
	var kinds: Array = homes.map(func(s): return [s.links.size(), s.links.filter(func(to): return g.systems[to].homes.is_empty()).size()])
	return int(kinds[0][1]) > 0 and kinds.all(func(k): return k == kinds[0])


static func _pick_homes(n: int, lanes: Array, teams: int, separate: bool) -> Array:
	var dist := _hops(n, lanes)
	# Try every combination of distinct systems (n <= 5, teams <= 4: tiny).
	var best: Array = []
	var best_score := -INF
	for combo in _combos(n, mini(teams, n)):
		var mn := 99
		var sum := 0
		for a in combo:
			for b in combo:
				if a < b:
					mn = mini(mn, dist[a][b])
					sum += dist[a][b]
		var gates: Array = combo.map(func(i): return lanes.filter(func(l): return i in [int(l[0]), int(l[1])]).size())
		var score := mn * 100.0 + sum - 1000.0 * (int(gates.max()) - int(gates.min()))   # fair homes: as many gates each
		if score > best_score:
			best_score = score
			best = combo
	var homes: Array = best.duplicate()
	# More teams than systems: share (the lobby may forbid it, but a map
	# can't make systems out of nothing).
	var k := 0
	while homes.size() < teams:
		homes.append(best[k % best.size()])
		k += 1
	return homes


static func _combos(n: int, k: int) -> Array:
	var out: Array = []
	if k == 0:
		return [[]]
	for i in n:
		for rest in _combos(n, k - 1):
			if rest.is_empty() or rest[0] > i:
				out.append([i] + rest)
	return out


static func _hops(n: int, lanes: Array) -> Array:
	var d: Array = []
	for i in n:
		var row: Array = []
		for j in n:
			row.append(0 if i == j else 99)
		d.append(row)
	for l in lanes:
		d[l[0]][l[1]] = 1
		d[l[1]][l[0]] = 1
	for k in n:
		for i in n:
			for j in n:
				d[i][j] = mini(d[i][j], d[i][k] + d[k][j])
	return d


static func _name(rng: RandomNumberGenerator, used: Dictionary) -> String:
	for attempt in 20:
		var s := ""
		for k in rng.randi_range(2, 3):
			s += SYLLABLES[rng.randi_range(0, SYLLABLES.size() - 1)]
		s = s.capitalize()
		if not used.has(s):
			used[s] = true
			return s
	return "System %d" % used.size()




## The shared home type: a gentle one (vision 2026-12-10), unless the lobby
## names one ("home_type").
## G 2026-12-10: extreme systems are fine as long as the map can always be
## crossed without entering them. Any extreme system whose removal cuts the
## other systems apart is rerolled to a non-extreme type.
static func _keep_extremes_off_route(g: Dictionary, rng: RandomNumberGenerator, settings: Dictionary, used: Dictionary, forced: Array) -> void:
	for attempt in 6:
		var bad := -1
		for s in g.systems:
			if ST.hostility(s.type) >= 4 and not (s.id < forced.size() and str(forced[s.id]) == s.type):
				if not _connected_without(g, s.id):
					bad = s.id
					break
		if bad < 0:
			return
		var tries := 0
		var t := _roll_type(rng, settings, used)
		while ST.hostility(t) >= 4 and tries < 30:
			t = _roll_type(rng, settings, used)
			tries += 1
		if ST.hostility(t) >= 4:
			var calm: Array = ["common", "rich", "red_giant", "binary"].filter(func(k): return not k in settings.get("_taken", []))
			t = calm[0] if not calm.is_empty() else "common"
		# Testing pick: tell the tester what was swapped (vision), so nobody
		# hunts for a system that was never generated.
		g["pick_swaps"] = g.get("pick_swaps", []) + [[str(g.systems[bad].type), t]]
		g.systems[bad].type = t


## One free system at least can hold an Exchange: without one nobody trades
## (every eighth small galaxy had none, until 29 Dec 2026).
static func _room_for_exchange(g: Dictionary, settings: Dictionary, used: Dictionary) -> void:
	var free: Array = g.systems.filter(func(s): return s.homes.is_empty())
	if free.is_empty() or free.any(func(s): return float(TYPES[s.type].traders) > 0.0):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(g.seed), "exchange"])
	for again in 60:
		var t := _roll_type(rng, settings, used)
		if float(TYPES[t].traders) > 0.0 and ST.hostility(t) < 4:
			free[-1].type = t
			return


## Are all systems except `cut` (and other extreme ones) still connected?
static func _connected_without(g: Dictionary, cut: int) -> bool:
	var keep: Array = []
	for s in g.systems:
		if s.id != cut and ST.hostility(s.type) < 4:
			keep.append(s.id)
	if keep.size() <= 1:
		return true
	var seen := {keep[0]: true}
	var queue: Array = [keep[0]]
	while not queue.is_empty():
		var c: int = queue.pop_front()
		for l in g.lanes:
			var o := -1
			if l[0] == c:
				o = l[1]
			elif l[1] == c:
				o = l[0]
			if o >= 0 and o in keep and not seen.has(o):
				seen[o] = true
				queue.append(o)
	return seen.size() == keep.size()


## Testing option (G 2026-12-16, lobby "System types: Pick", off by default):
## only the ticked types roll. [] = off (the random baseline).
static func picked_types(settings: Dictionary) -> Array:
	if not bool(settings.get("system_pick", false)):
		return []
	return Array(settings.get("system_pick_types", [])).filter(func(t): return TYPES.has(str(t)))


## Which kind every home system is, system -> kind (vision, 30 Dec 2026): all of one
## size, no two alike with two or three teams, at most two with four, and those two
## not side by side where the lanes allow it. Both homes were the same kind in every
## fourth galaxy, and with four teams three or four of them in every fifth.
static func _home_kinds(rng: RandomNumberGenerator, settings: Dictionary, homes: Array, lanes: Array, teams: int) -> Dictionary:
	var out := {}
	var size := ""   # the first home decides for all
	var twins := 1 if teams >= 4 else 0
	for h in homes:
		if out.has(int(h)):
			continue
		var type := ""
		for again in 200:   # (a pick or ban may leave too few kinds: then alike is better than none)
			var t := _roll_home(rng, settings)
			if not size in ["", ST.home_size(t)]:
				continue
			type = t
			if again >= 120 or out.values().count(t) == 0:
				break
			if twins > 0 and out.values().count(t) == 1 and rng.randf() < 0.08:
				twins -= 1
				break
		if type == "":
			type = _roll_home(rng, settings)
		size = ST.home_size(type)
		out[int(h)] = type
	var beside := func(a, b): return lanes.any(func(l): return (l[0] == a and l[1] == b) or (l[0] == b and l[1] == a))
	var at := out.keys()
	for a in at:
		for b in at:
			if a < b and out[a] == out[b] and beside.call(a, b):
				for c in at:
					if c != a and c != b and out[c] != out[a] and not beside.call(a, c):
						var was = out[c]
						out[c] = out[b]
						out[b] = was
						return out
	return out


static func _roll_home(rng: RandomNumberGenerator, settings: Dictionary, now := true) -> String:
	var want := str(settings.get("home_type", ""))
	if TYPES.has(want):
		return want
	var picked := picked_types(settings)
	var picked_homes := picked.filter(func(t): return ST.home_ok(str(t), now))
	if not picked_homes.is_empty():
		# Ticked types that can be a home: homes roll among them only (a
		# pick with none falls back to the usual calm homes).
		var pw := {}
		for k in picked_homes:
			pw[k] = ST.roll_weight(k)
		var hp := _pick_weighted(rng, pw)
		if hp != "":
			return hp
	var bans: Array = settings.get("system_bans", [])
	var mult: Dictionary = settings.get("system_weights", {})
	var w := {}
	for k in TYPES:
		if ST.home_ok(k, now) and not k in bans:
			# Calm homes most often: level 1 x3, level 2 x1.5, level 3 x0.6.
			w[k] = ST.roll_weight(k) * [0.0, 3.0, 1.5, 0.6][ST.hostility(k)] * float(mult.get(k, 1.0))
	# Old maps (and tests) keep Common/Rich unless the lobby opens the pool.
	if not bool(settings.get("varied_homes", true)):
		w = {"common": 1.0, "rich": 1.0}
	var pick := _pick_weighted(rng, w)
	return pick if pick != "" else "common"

## A neutral type: by rarity, each type at most once while others remain
## (G: variety). Lobby: "system_weights" {type: mult}, "system_bans" [types],
## "hostility" (0.5 calmer .. 2 harsher: scales levels 3+ up and 1-2 down).
## Level 5 only rolls when the lobby allows it ("lethal_systems", on).
static func _roll_type(rng: RandomNumberGenerator, settings: Dictionary, used: Dictionary) -> String:
	var weights := {}
	var bans: Array = settings.get("system_bans", [])
	var mult: Dictionary = settings.get("system_weights", {})
	var hostility := float(settings.get("hostility", 1.0))
	var picked := picked_types(settings)
	for t in TYPES:
		if not picked.is_empty() and not t in picked:
			continue   # testing pick: only the ticked types
		var lv := ST.hostility(t)
		var w := ST.roll_weight(t) * float(mult.get(t, 1.0))
		if lv >= 3:
			w *= hostility
		else:
			w /= maxf(hostility, 0.1)
		if lv == 5 and not bool(settings.get("lethal_systems", true)) and picked.is_empty():
			w = 0.0
		if t in bans or w <= 0.0 or (picked.is_empty() and t in settings.get("_taken", [])) \
				or (picked.is_empty() and bool(settings.get("_no_giant", false)) and t in ST.GIANTS):
			continue   # (a home's kind stands nowhere else)
		if used.has(t):
			w *= 0.05
		weights[t] = w
	var pick := _pick_weighted(rng, weights)
	return pick if pick != "" else "common"

static func _shuffle(rng: RandomNumberGenerator, a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


## A point in the disc: radius between r0 and r1, mostly near the plane.
static func _disc_point(rng: RandomNumberGenerator, r0: float, r1: float, plane_share := NEAR_PLANE_SHARE) -> Vector3:
	var a := rng.randf_range(0, TAU)
	var r := sqrt(rng.randf_range(r0 * r0, r1 * r1))
	var y := rng.randf_range(-PLANE_BAND, PLANE_BAND) if rng.randf() < plane_share else rng.randf_range(-2400.0, 2400.0)
	return Vector3(cos(a) * r, y, sin(a) * r)


## A point that keeps `clear` metres away from every keep-out zone (star
## heat, planets, Outposts). Falls back to the last try.
static func _free_point(s: Dictionary, rng: RandomNumberGenerator, r0: float, r1: float, clear: float, plane_share := NEAR_PLANE_SHARE) -> Vector3:
	var p := Vector3.ZERO
	for attempt in 50:
		p = _disc_point(rng, r0, r1, plane_share)
		if is_free(s, p, clear):
			return p
	return p


## This system's size relative to the 20 km reference (distances scale by it).
static func _k(s: Dictionary) -> float:
	return float(s.get("radius", RADIUS)) / RADIUS


## This system's disc radius in metres.
static func radius_of(s: Dictionary) -> float:
	return float(s.get("radius", RADIUS))


static func is_free(s: Dictionary, p: Vector3, clear: float) -> bool:
	for k in s.get("keep", []) + s.get("_hold", []):
		if p.distance_to(k[0]) < k[1] + clear:
			return false
	return true


## While a system is filled its big band of rock holds its ground as well
## (s._hold: spheres along it, for is_free): worlds and stations stay out.
static func _hold_band(s: Dictionary, f: Dictionary) -> void:
	s["_hold"] = []
	if f.has("split"):
		var half := float(f.width) * 0.5
		var c: Dictionary = f.split
		for k in range(-12, 13):
			var t := k * 0.1 * radius_of(s)
			s._hold.append([c.side * t + c.dir * (float(c.off) - float(c.bow) * t * t), half * 1.08 + 600.0])
		for e: float in [-1.0, 1.0]:   # and the way in and out of the gap
			s._hold.append([(c.at as Vector3) + c.dir * e * (half + 6000.0), 7000.0])
		return
	if f.has("trio"):
		for c: Vector3 in BeltField.trio_spots(f):
			s._hold.append([c, float(f.trio.r) + 600.0])
		for k in 96:
			var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 96.0)
			var ln := BeltField.trio_line(f, atan2(d.z, d.x))
			var open := BeltField.arc_k(f, d * ln.x) <= 0.0
			s._hold.append([d * ln.x, float(f.trio.band) + 600.0])
			if open:   # and the way through an opening, before it and behind it
				for q: float in [-0.08, 0.0, 0.08]:
					s._hold.append([d * (ln.x + q * radius_of(s)), 7000.0])
		return
	for k in 96:
		var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 96.0) * float(f.mid)
		if BeltField.arc_k(f, d) > 0.0:
			s._hold.append([d, float(f.width) * 0.5 * BeltField.arc_wide(f, d) + 600.0])


## The star (or whatever sits in the middle): radii in metres.
## Biggest a world may be here: PLANET_CAP of the star (planets stay
## clearly smaller than their sun), never below its old size.
static func _planet_cap(s: Dictionary, base_max: float) -> float:
	var st := star_of(s)
	# Ordinary stars (vision 2026-12-10 on the 10x stills): a world at most
	# ~18% of its star, so it never reads as "a ball beside a ball".
	if st.kind == "star" and float(st.r) > 0.0 and float(st.g) < 40.0:
		return float(st.r) * Space.PLANET_CAP_STAR
	if st.kind in ["star", "hole", "white_hole"] and float(st.r) > 0.0:
		return maxf(float(st.r) * Space.PLANET_CAP, base_max)
	return INF


static func star_of(s: Dictionary) -> Dictionary:
	var b: Dictionary = TYPES[s.type].body
	# A binary's pair and their orbit must fit together under the cap.
	var sc := Space.body(str(s.type), float(b.r) + float(b.get("binary", 0.0)), radius_of(s))
	if str(b.get("kind", "")) in ["star", "gas"] and s.type != "tangle":
		# The nearest orbit fits inside INNER_SHARE of the disc: a giant too
		# big for the largest system (Space.MAX_SYSTEM) is drawn smaller.
		var need := float(b.r) * Space.INNER_ORBIT + float(b.get("binary", 0.0))
		sc = minf(sc, maxf(1.0, Space.INNER_SHARE * radius_of(s) / maxf(need, 1.0)))
	var r := float(b.r) * sc
	if GIANT_BODY.has(str(s.type)) and s.get("homes", []).is_empty():
		# Vision 20 Dec: giants must LOOK giant (the star fills the sky on
		# approach), not the same 0.07 R ball as any sun. Homes keep a plain star.
		var rg := radius_of(s) * float(GIANT_BODY[str(s.type)])
		if rg > r:
			sc *= rg / r
			r = rg
	# Surface gravity (G: every big body pulls). Stars ~8 m/s^2 at the
	# surface, giants less, compact stars far more (but they are tiny).
	var g := float(b.get("g", {"star": 8.0, "gas": 6.0, "white_hole": 0.0, "hole": 0.0}.get(str(b.kind), 0.0)))
	var kill := r * float(b.kill)
	var heat := r * float(b.heat)
	var r0 := float(b.r)
	if str(b.kind) == "star":
		# Vision 2026-12-10: the star fills the sky long before it can hurt
		# you. The corona and heat band keep their old depth in metres above
		# a surface that grew Space.body times.
		kill = r + r0 * maxf(float(b.kill) - 1.0, 0.0)
		heat = maxf(maxf(r + r0 * maxf(float(b.heat) - 1.0, 0.0), minf(r * Space.HEAT_REACH, r + radius_of(s) * 0.12)), kill)
	elif str(b.kind) in ["hole", "white_hole"]:
		# The horizon is the body and grows; the disc's heat band keeps its
		# old depth in metres beyond it.
		heat = maxf(kill + r0 * maxf(float(b.heat) - float(b.kill), 0.0), kill)
	if GIANT_HEAT.has(str(s.type)) and s.get("homes", []).is_empty():
		# (A home keeps its plain star: homes stay fair, vision 19 Dec.)
		# Vision 19 Dec (disc group, option B): a giant fills its system; the
		# graded heat band (mild outside, deadly near the surface) reaches
		# out to GIANT_HEAT system radii and is the dominant region.
		heat = maxf(heat, radius_of(s) * float(GIANT_HEAT[str(s.type)]))
	return {"r": r, "kill": kill, "heat": heat, "dps": float(b.dps),
		"kind": str(b.kind), "binary": float(b.get("binary", 0.0)) * sc, "harvest": b.harvest, "g": g}


## Surface gravity of a world (m/s^2) by kind and size.
const PLANET_G := {"rock": 3.0, "ocean": 3.0, "ice": 2.0, "lava": 3.0, "gas": 5.0, "moon": 0.9, "ice_giant": 4.0, "iron": 4.0, "carbon": 3.0, "dwarf": 1.2}


## Star k of a pair as it is (0 the big one = star_of). The second star of a
## colliding-wind binary is a quarter smaller, and so is what it burns.
const SMALL_STAR := {"colliding_wind": 0.75}
static func pair_star(s: Dictionary, k: int) -> Dictionary:
	var st := star_of(s)
	var share := float(SMALL_STAR.get(str(s.get("type", "")), 1.0))
	if k == 1 and share != 1.0:
		for key in ["r", "kill", "heat"]:
			st[key] = float(st[key]) * share
	return st


## How far out the star (or both stars of a binary) can hurt.
static func star_reach(s: Dictionary) -> float:
	var st := star_of(s)
	var reach := maxf(st.heat, st.kill)
	if st.kind == "gas":
		reach = st.r * 1.25
	if GIANT_RAD.has(str(s.get("type", ""))) and s.get("homes", []).is_empty():
		reach = maxf(reach, radius_of(s) * float(GIANT_RAD[str(s.type)]))
	return reach + st.binary


## Pockets of rocks, gas clouds, planets, features.
## Rocks: [local pos, radius, material, amount, size class, pocket index,
## rock kind (SystemTypes.ROCK_KINDS), motion {} / orbit / line].
static func _fill_system(s: Dictionary, rng: RandomNumberGenerator, settings: Dictionary, home: bool) -> void:
	var t: Dictionary = TYPES[s.type]
	var mats: Dictionary = t.mats
	var scale := float(settings.get("players_scale", 1.0))
	var n_pockets := roundi(rng.randi_range(t.pockets[0], t.pockets[1]) * clampf(scale, 0.7, 1.4))
	s["pockets"] = []
	s["rocks"] = []
	s["gas"] = []
	s["planets"] = []
	s["landmarks"] = []
	s["features"] = []
	s["keep"] = []
	if "tangle" in t.effects:
		_fill_tangle(s, rng, settings)
		return
	var reach := star_reach(s)
	if reach > 0.0:
		s.keep.append([Vector3.ZERO, reach + 300.0])
	# Jump gates (in the unturned frame: homes are turned after filling).
	var unturn := Basis(Vector3.UP, float(s.get("_turn", 0.0))).inverse()
	for to in s.get("jumps", {}):
		s.keep.append([unturn * (s.jumps[to] as Vector3), 600.0])
	var outpost_spot := Vector3(outpost_r(s), 0, 0)
	if home:
		s.keep.append([outpost_spot, 1400.0])
	# A band the system lives by comes before its worlds, which go round it
	# (homes keep the region all homes share).
	if not home and s.type == "binary":
		var ring := WindArm.make_ring(s)   # laid with the Exchange, in generate()
		_hold_band(s, {"mid": ring.arm.ring, "width": float(ring.arm.w0) * 2.0})
	if s.type == "merging_bh":
		var gas: Array = WindArm.HOLLOW.map(func(k): return radius_of(s) * float(k))
		_hold_band(s, {"mid": (gas[0] + gas[1]) * 0.5, "width": gas[1] - gas[0]})
	if not home and s.type == "wide_binary":
		_make_twin(s)
	if not home and s.type == "red_dwarf" and not s.has("tangle"):
		_make_chain(s)
	var band_first: bool = not home and s.type in ["rich", "dwarf", "flare", "shattered", RockRing.TYPE]
	if band_first:
		if s.type == "dwarf":
			_tear_planet(s)
		elif s.type == "shattered" and _split_planet(s):
			pass
		elif s.type == "rich" and not s.has("tangle") and s.jumps.size() < 4:   # (three clusters are never fair to four gates: there it keeps its belt)
			_make_trio(s, settings, mats)
		else:
			_make_belt(s, settings, mats)
		for f in s.features:
			if f.kind == "belt":
				_hold_band(s, f)
	# Planets first: big worlds, clear of the star, the gates and each other.
	var np := rng.randi_range(t.planets[0], t.planets[1])
	for k in (0 if s.has("chain") else np):
		var kind := _pick_weighted(rng, t.pkinds)
		if kind == "":
			break
		var pd: Dictionary = ST.PLANETS[kind]
		var pr := minf(rng.randf_range(pd.r[0], pd.r[1]) * Space.planet(str(s.type)), _planet_cap(s, pd.r[1]))
		var lo := maxf(reach + pr + 2000.0, inner_orbit(s) + pr)
		var hi := PLANET_MAX_R * _k(s) - pr
		if lo >= hi:
			pr = minf(maxf(float(pd.r[0]) * Space.planet(str(s.type)), hi - reach - 2000.0) * 0.8, _planet_cap(s, pd.r[1]))
			lo = maxf(reach + pr + 2000.0, inner_orbit(s) + pr)
			hi = PLANET_MAX_R * _k(s) - pr
			if lo >= hi:
				continue
		var placed := false
		for attempt in 40:
			var p := _disc_point(rng, lo, hi, 0.95)
			p.y = clampf(p.y, -300.0, 300.0)
			if is_free(s, p, pr + 1500.0):
				s.planets.append([p, pr, rng.randi(), kind])
				s.keep.append([p, pr * 1.25 + 200.0])
				placed = true
				_planet_extras(s, rng, s.planets.size() - 1)
				break
		if not placed:
			continue
	# Asteroid belt (vision space-big 1c, G "larger asteroid fields"): a
	# wide band round an ordinary star, clear of the worlds' orbits, with
	# mining pockets strung along it. Own rng, so the rest stays as rolled.
	if not band_first:
		_make_belt(s, settings, mats)
	elif s.type in ["rich", "flare"]:
		s.erase("_hold")   # its ore and Exchange may lie in the belt
	if s.has("twin"):
		s.erase("_hold")   # its ore lies in the discs
	# Pockets.
	if home and bool(s.get("_equal", false)):
		_first_fields(s, outpost_spot, settings)
	for k in range(6 if home and bool(s.get("_equal", false)) else 0, n_pockets):
		var mat := _pick_mat(rng, mats, settings)
		if mat == "":
			continue
		var centre: Vector3
		if home and k < 6:
			# Homes: a few rich pockets close to the Outpost spot (+X side
			# before turning), the rest spread out.
			centre = outpost_spot + Vector3(rng.randf_range(-1400, 1400), rng.randf_range(-150, 150), rng.randf_range(-1400, 1400))
			if centre.distance_to(outpost_spot) < 450.0:
				centre += Vector3(0, 0, 700)
		else:
			centre = _free_point(s, rng, reach + 1500.0, 17000.0 * _k(s), 250.0)
		if "disc" in t.effects:
			centre.y = rng.randf_range(-120.0, 120.0)   # the dusty disc: all in the plane
		if s.type == "shattered" and rng.randf() < 0.6:
			# The dense belt: a ring at about 11 km.
			var a := rng.randf_range(0, TAU)
			centre = Vector3(cos(a) * 11000.0 * _k(s), rng.randf_range(-80, 80), sin(a) * 11000.0 * _k(s))
		_add_pocket(s, rng, centre, mat, rng.randf() < 0.3, rng.randi_range(2, 8), settings, t)
	# Landmarks: large rocks (80-200 m), where forward outposts anchor.
	for k in rng.randi_range(3, 6):
		var p := _free_point(s, rng, reach + 2000.0, 17000.0 * _k(s), 300.0, 0.8)
		var rad := rng.randf_range(40.0, 100.0)
		var lk := "iron" if rng.randf() < 0.4 else "plain"
		var amount := _amount(rad, false, "ferrite", settings) * 0.12 if lk == "iron" else 0.0
		s.rocks.append([p, rad, "ferrite" if lk == "iron" else "", amount, "large", -1, lk, {}])
	# Fast runners (G: "fast and slow" asteroids): a few rocks on long straight
	# paths across the system; worth chasing, deadly to fly into.
	for k in rng.randi_range(0, 3):
		var d := rng.randf_range(maxf(reach + 1500.0, 4000.0), 15000.0 * _k(s))
		var a := rng.randf_range(0, TAU)
		var normal := Vector3(cos(a), 0, sin(a))
		var dir := normal.cross(Vector3.UP).normalized()
		var span := 2.0 * sqrt(maxf(1.0, (19000.0 * _k(s)) ** 2 - d * d))
		var rk_kind: String = ["iron", "geode", "crystal", "veined"][rng.randi_range(0, 3)]
		var rm: String = ST.ROCK_KINDS[rk_kind].mat
		if not mats.has(rm):
			rk_kind = "iron"
			rm = "ferrite"
		var rad := rng.randf_range(8.0, 18.0)
		var motion := {"line": true, "p0": normal * d + Vector3(0, rng.randf_range(-200, 200), 0), "dir": dir,
			"speed": rng.randf_range(30.0, 80.0), "span": span, "ph": rng.randf() * span}
		s.rocks.append([line_pos(motion, 0.0), rad, rm, _amount(rad, true, rm, settings) * 2.0, "medium", -1, rk_kind, motion])
	# Gas clouds (Volatiles), no collision.
	var clouds := rng.randi_range(2, 4) + (3 if s.type == "nebula" else 0)
	for k in clouds:
		var p := _free_point(s, rng, reach + 1500.0, 17000.0 * _k(s), 400.0, 0.8)
		var amt := 2000.0 * _abund("volatiles", settings) * (3.0 if s.type == "nebula" else 1.0)
		if amt > 0.0:
			s.gas.append([p, rng.randf_range(180.0, 420.0), "volatiles", amt])
	# Features from the type, plus (neutral systems) one surprise.
	var feats: Dictionary = t.features.duplicate()
	if not home and rng.randf() < float(settings.get("extra_features", 0.65)):
		var extra := _pick_weighted(rng, ST.EXTRA_POOL)
		if extra == "dyson_plates" and star_of(s).kind != "star":
			extra = "derelict"   # a swarm needs a sun to collect
		var cur: Array = feats.get(extra, [0, 0])
		feats[extra] = [cur[0] + 1, cur[1] + 1]
	if s.has("chain"):   # no cloud lies across the chain
		for kind: String in feats.keys():
			if CloudShape.is_cloud({"kind": kind}):
				feats.erase(kind)
	for kind in feats:
		var cnt := rng.randi_range(feats[kind][0], feats[kind][1])
		for k in cnt:
			_add_feature(s, rng, kind, settings, reach)
	# Vision ("still full"): every ordinary system shows a large region from
	# its gates: a belt, or a big cloud. Own rng, so nothing else moves.
	if s.has("twin"):   # no cloud but its own, and no rock across the street
		s.features = s.features.filter(func(f): return f.has("arm") or not (CloudShape.is_cloud(f) or str(f.kind) in ["ion_storm", "belt", "dyson_plates", "cosmic_string"]))
		_twin_ore(s)
	elif s.type in BELT_TYPES and not s.has("tangle") and not _has_region(s):
		_make_belt(s, settings, mats, true)
		if not _has_region(s):
			var rr := RandomNumberGenerator.new()
			rr.seed = hash([int(s.seed), "region"])
			_add_feature(s, rr, "dust" if rr.randf() < 0.5 else "nebula_emission", settings, reach)
	if s.type == RockRing.TYPE and not _has_region(s):
		_make_belt(s, settings, mats, true, true)
	# Vision (step 1d): the big clouds read from the gates (a quarter of the
	# screen or more): biggest beside the first gate, next beside the second.
	# (Neutral systems: after their exchange is placed, in generate().)
	if home and s.type in BELT_TYPES and not s.has("tangle"):
		_clouds_by_gates(s, unturn, reach)
	if home and not s.has("tangle"):
		# Vision (fair homes): the template region is a home's only region:
		# no other clouds, ion storms or belts that one team's home has and
		# another's lacks.
		s.features = s.features.filter(func(f): return not (CloudShape.is_cloud(f) or str(f.kind) in ["ion_storm", "belt"]))
		_dominant_region(s, unturn, reach, hash([int(s.get("_gseed", 0)), "home_region", str(s.get("_home_sets", []).map(func(h): return [h.gates, h.io, h.lo, h.R]))]))
	# Retrograde worlds (G: something that happens in any system, not a
	# type): rarely, the worlds were captured and orbit backwards.
	if s.planets.size() >= 2 and not s.has("chain") and rng.randf() < float(settings.get("retrograde_chance", 0.06)) and not s.type in ["devourer"]:
		s["retrograde"] = true
		for p in s.planets:
			var pos: Vector3 = p[0]
			p.append({"r0": Vector2(pos.x, pos.z).length(), "a0": atan2(pos.z, pos.x), "w": -TAU / rng.randf_range(500.0, 900.0),
				"y": pos.y, "t_end": 1.0e9, "r_end": Vector2(pos.x, pos.z).length()})
	# Black holes eat (G): a companion star and the worlds spiral in over
	# the match and are torn apart (tidal disruption).
	if "inspiral" in t.effects:
		# Two holes spiral in (a ~ (t_c - t)^(1/4)) and merge this match;
		# the new hole is kicked by the blast (recoil) and drifts.
		s["merge_at"] = rng.randf_range(900.0, 1800.0)
		var ka := rng.randf_range(0, TAU)
		s["kick"] = Vector3(cos(ka), 0, sin(ka)) * rng.randf_range(6.0, 12.0)
	if s.type == "devourer":
		_add_feature(s, rng, "companion", settings, reach)
		s.features[-1]["doomed"] = true
		for i in s.planets.size():
			var p: Array = s.planets[i]
			var pos: Vector3 = p[0]
			var r0 := Vector2(pos.x, pos.z).length()
			var end := rng.randf_range(1500.0, 3000.0)   # seconds until it is torn apart
			p.append({"r0": r0, "a0": atan2(pos.z, pos.x), "w": TAU / rng.randf_range(1200.0, 2400.0),
				"y": pos.y, "t_end": end, "r_end": reach * 0.55})
			s.features.append({"kind": "consumed", "pos": pos, "radius": p[1], "planet": i})
		# When the last of it is gone the system is a lone black hole (G).
		var last := float(s.features.filter(func(f): return f.kind == "companion")[-1].t_end)
		for p in s.planets:
			last = maxf(last, float(p[4].t_end))
		s["devour_at"] = last


static func _pick_weighted(rng: RandomNumberGenerator, w: Dictionary) -> String:
	var total := 0.0
	for k in w:
		total += float(w[k])
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for k in w:
		r -= float(w[k])
		if r <= 0.0:
			return k
	return w.keys()[0]


## A pocket of rocks around centre. Rock kinds follow the material, with
## plain stone mixed in (cover, nothing inside). Some pockets drift slowly.
static func _add_pocket(s: Dictionary, rng: RandomNumberGenerator, centre: Vector3, mat: String, rich: bool, count: int, settings: Dictionary, t: Dictionary) -> int:
	var kinds: Array = ST.KINDS_FOR.get(mat, ["iron"])
	var kw := {}
	for k in kinds:
		kw[k] = float(t.rocks.get(k, 0.5)) + 0.5
	var main_kind := _pick_weighted(rng, kw)
	var plain_share := clampf(float(t.rocks.get("plain", 1)) / 12.0, 0.05, 0.45)
	var drifting := rng.randf() < 0.18
	var spin := rng.randf_range(0.004, 0.012) * (1.0 if rng.randf() < 0.5 else -1.0)
	s.pockets.append({"pos": centre, "material": mat, "rich": rich, "count": count, "kind": main_kind, "drift": drifting})
	var pk: int = s.pockets.size() - 1
	for r in count:
		var roll := rng.randf()
		var rad: float
		var size: String
		if roll < 0.08:
			rad = rng.randf_range(30.0, 60.0)
			size = "big"
		elif roll < 0.38:
			rad = rng.randf_range(10.0, 20.0)
			size = "medium"
		else:
			rad = rng.randf_range(2.5, 5.0)
			size = "small"
		if r == 0 and size == "small":
			rad = rng.randf_range(10.0, 20.0)
			size = "medium"
		var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.4), rng.randf_range(-1, 1)) * (40.0 + count * 12.0)
		var kind := main_kind
		var m := mat
		if r > 0 and rng.randf() < plain_share:
			kind = "plain"
			m = ""
		var amount := 0.0 if m == "" else _amount(rad, rich, m, settings) * float(ST.ROCK_KINDS[kind].amount)
		var motion := {}
		if drifting and size != "big":
			# Slow tumble around the pocket centre (2-6 m/s).
			motion = {"orbit": true, "c": centre, "off": off, "w": spin}
		s.rocks.append([centre + off, rad, m, amount, size, pk, kind, motion])
	return pk


## Rings, moons and radiation belts around a planet.
static func _planet_extras(s: Dictionary, rng: RandomNumberGenerator, i: int) -> void:
	var p: Array = s.planets[i]
	var pos: Vector3 = p[0]
	var pr: float = p[1]
	var kind: String = p[3]
	if kind == "gas":
		if rng.randf() < 0.55:
			# Icy ring: a belt of small ice rocks in the planet's plane.
			s.features.append({"kind": "rings", "pos": pos, "radius": pr * 2.1, "planet": i})
			var ring_r := pr * rng.randf_range(1.6, 2.0)
			for k in rng.randi_range(5, 8):
				var a := rng.randf_range(0, TAU)
				var c := pos + Vector3(cos(a), 0, sin(a)) * ring_r
				var hot := c.length() < star_reach(s) + 1500.0   # big worlds' rings can swing near the star
				var ice := rng.randf() < 0.4
				var cnt := rng.randi_range(3, 7)
				if hot:
					continue
				_add_pocket(s, rng, c, "volatiles", ice, cnt, {}, TYPES[s.type])
				s.pockets[-1].kind = "ice"
		if rng.randf() < 0.45:
			s.features.append({"kind": "radiation_belt", "pos": pos, "radius": pr * 2.4, "inner": pr * 1.3, "planet": i})
	if kind in ["rock", "ice", "ocean", "gas"] and rng.randf() < 0.45:
		var msc := Space.planet(str(s.type))
		var mr := minf(rng.randf_range(ST.PLANETS.moon.r[0], ST.PLANETS.moon.r[1]) * msc, pr * 0.35)
		var a := rng.randf_range(0, TAU)
		var md := pr + mr + rng.randf_range(1200.0, 2200.0) * msc
		var mp := pos + Vector3(cos(a), rng.randf_range(-0.1, 0.1), sin(a)) * md
		if mp.length() - mr < inner_orbit(s):
			# A moon never swings in nearer the star than the nearest orbit: put it on the outer side.
			var out := Vector3(pos.x, 0, pos.z).normalized().rotated(Vector3.UP, rng.randf_range(-1.0, 1.0))
			mp = pos + out * md
		if mp.length() < PLANET_MAX_R * _k(s) and is_free(s, mp, mr + 400.0):
			s.planets.append([mp, mr, rng.randi(), "moon"])
			s.keep.append([mp, mr * 1.25 + 150.0])


## Turns the biggest clouds to sit beside the gates, about 2.2 radii in from
## each and ~25 deg off the line to the star, so a pilot arriving sees one
## big (vision: >= a quarter of the screen). Positions only; sizes unchanged.
static func _clouds_by_gates(s: Dictionary, unturn: Basis, reach: float) -> void:
	var clouds: Array = s.features.filter(func(f): return str(f.kind) in ["nebula_emission", "nebula_dark", "nebula_ion", "dust"])
	clouds.sort_custom(func(a, b): return float(a.radius) > float(b.radius))
	var gates: Array = []
	for to in s.get("links", []):
		if s.get("jumps", {}).has(to):
			gates.append(unturn * (s.jumps[to] as Vector3))
	var placed: Array = []
	# Vision: never the same spot in every system: side, angle and distance by seed.
	var vr := RandomNumberGenerator.new()
	vr.seed = hash([int(s.seed), "cloud_by_gate"])
	var lo := maxf(reach, inner_orbit(s) * 0.6)
	var hi := radius_of(s) * 0.85
	# Straight cruise lines from each gate stay clear: to the star, the exchange, the Outpost.
	var targets: Array = [Vector3.ZERO]
	if s.has("station"):
		targets.append(unturn * (s.station as Vector3))
	if not s.homes.is_empty():
		targets.append(Vector3(outpost_r(s), 0, 0))
		targets.append(Vector3(-outpost_r(s), 0, 0))   # a shared home's second Outpost
	for i in mini(clouds.size(), gates.size()):
		var f: Dictionary = clouds[i]
		var r: float = f.radius
		var g: Vector3 = gates[i]
		var gf := Vector3(g.x, 0.0, g.z)
		var in_dir := -gf.normalized()
		var done := false
		var side := 1.0 if vr.randf() < 0.5 else -1.0
		var a0 := vr.randf_range(0.3, 0.7)
		var l0 := vr.randf_range(1.9, 2.7)
		for lk in [l0, l0 + 0.35, l0 - 0.3, 2.9]:
			for ang in [a0 * side, a0 * -side, (a0 + 0.15) * side, (a0 + 0.15) * -side, 0.3 * side, 0.3 * -side]:
				var np: Vector3 = gf + in_dir.rotated(Vector3.UP, ang) * r * lk
				np.y = (f.pos as Vector3).y
				var d := np.length()
				if d < lo + r * 0.6 or d > hi:
					continue
				var ok := is_free(s, np, 0.0)
				for gg in gates:
					if np.distance_to(gg) < r + 3000.0:
						ok = false
					# Keep the straight cruise lines from each gate to the star and the exchange clear.
					for tgt in targets:
						if _seg_dist(gg, tgt, np) < r + 1500.0:
							ok = false
				for o in clouds:
					if o != f and np.distance_to(o.pos) < (r + float(o.radius)) * 0.8:
						ok = false
				for o in s.features:
					if o != f and not o in clouds and o.has("pos") and float(o.get("radius", 0.0)) > 1000.0 and str(o.kind) != "belt" and np.distance_to(o.pos) < (r + float(o.radius)) * 0.7:
						ok = false
				if ok:
					f.pos = np
					placed.append(f)
					done = true
					break
			if done:
				break
	# Any other cloud still over a cruise line is turned round the star until clear.
	for f in clouds:
		if not _blocks_lines(f, gates, targets):
			continue
		var p0: Vector3 = f.pos
		var d := Vector2(p0.x, p0.z).length()
		var a0 := atan2(p0.z, p0.x)
		for k in range(1, 22):
			var a := a0 + 0.3 * float((k + 1) / 2) * (1.0 if k % 2 else -1.0)
			var np := Vector3(cos(a) * d, p0.y, sin(a) * d)
			f.pos = np
			var ok := is_free(s, np, 0.0) and not _blocks_lines(f, gates, targets)
			for o in clouds:
				if o != f and np.distance_to(o.pos) < (float(f.radius) + float(o.radius)) * 0.8:
					ok = false
			if ok:
				break
			f.pos = p0


const ARRIVE_IN := 850.0       # a jump lands this far in from the gate (galaxy JUMP_ARRIVE_IN)
const ARRIVE_CLEAR := 1500.0   # and that spot stays this far outside any cloud


## Arrival spots (final frame) of every gate in s.
static func arrival_spots(s: Dictionary) -> Array:
	var out: Array = []
	for to in s.get("jumps", {}):
		var gp: Vector3 = s.jumps[to]
		out.append(gp - gp.normalized() * ARRIVE_IN)
	return out


## Turns static clouds round the star (storm cells: shifts their orbit) until
## no arrival spot is inside one. Ordinary systems keep their cruise lines.
static func _clear_arrivals(s: Dictionary) -> void:
	var spots := arrival_spots(s)
	if spots.is_empty():
		return
	var gates: Array = s.jumps.values()
	var targets: Array = [Vector3.ZERO]
	if s.has("station"):
		targets.append(s.station)
	for t in s.get("outposts", {}):
		targets.append(s.outposts[t])
	var ordinary: bool = s.type in BELT_TYPES
	for f in s.features:
		if not CloudShape.is_cloud(f):
			continue
		var r: float = f.radius
		if f.has("orbit"):
			var o0: float = f.orbit
			for k in 13:
				var bad := false
				for sp in spots:
					var rho := Vector2(sp.x, sp.z).length()
					if Vector2(rho - float(f.orbit), sp.y - float(f.get("y", 0.0))).length() < r + ARRIVE_CLEAR:
						bad = true
				if not bad:
					break
				f.orbit = maxf(o0 * (1.0 + 0.1 * float(k / 2 + 1) * (1.0 if k % 2 == 0 else -1.0)), r * 1.2)
			continue
		if f.has("motion"):
			continue
		if f.has("region") and _on_arrival_shape(f, spots):
			push_warning("region cloud on an arrival spot in %s (laid clear of gates; left in place)" % s.name)
		if f.has("region"):
			continue   # a region is laid clear of the gates by its builder; turning it breaks its routes
		var p0: Vector3 = f.pos
		if not _on_arrival(p0, r, spots):
			continue
		var d := Vector2(p0.x, p0.z).length()
		var a0 := atan2(p0.z, p0.x)
		for k in range(1, 30):
			var a := a0 + 0.25 * float((k + 1) / 2) * (1.0 if k % 2 else -1.0)
			var np := Vector3(cos(a) * d, p0.y, sin(a) * d)
			var ok := not _on_arrival(np, r, spots)
			if ok and ordinary and not f.has("region"):   # a lane keeps its own clear route (_dominant_region)
				f.pos = np
				ok = not _blocks_lines(f, gates, targets)
			if ok:
				for o in s.features:
					if o != f and CloudShape.is_cloud(o) and not o.has("orbit") and np.distance_to(o.pos) < (r + float(o.radius)) * 0.8:
						ok = false
			f.pos = np if ok else p0
			if ok:
				break


static func _on_arrival_shape(f: Dictionary, spots: Array) -> bool:
	for sp in spots:
		if CloudShape.inside(f, (sp as Vector3) - (f.pos as Vector3)):
			return true
	return false


static func _on_arrival(p: Vector3, r: float, spots: Array) -> bool:
	for sp in spots:
		if p.distance_to(sp) < r + ARRIVE_CLEAR:
			return true
	return false


## G 2026-12-18: "every game with 3+ systems has at least one cool thing,
## big or small". Vision: hinted ("SOMETHING UNUSUAL" on the galaxy map until
## scouted, the scouting line names it), never the same standout twice in a
## row (host passes the last one as settings "avoid_cool"), plain star + belt
## never counts. s.cool = the standout's name; g.cool = [system ids].
## Vision 23 Dec: a cool thing is one a crew can USE (small is fine); a type's
## name is not one. The one every game is promised lies as many jumps from
## each home as the lanes allow, or the same one lies in every home.
const COOL_EXTRAS := {"dyson_plates": "Dyson swarm remnant", "rogue_planet": "rogue planet", "wandering_bh": "wandering black hole", "cosmic_string": "cosmic string"}
const COOL_HOME := {"comet": "comet", "antimatter": "antimatter trap"}   # when every system is a home
const COOL_ALSO := {"antimatter": "antimatter trap", "comet": "comet", "dark_knot": "dark matter lens", "derelict": "old wrecks"}
const COOL_TYPES := ["tangle", "boson"]   # whole systems a crew uses: shortcuts, shields that fill
const COOL_PLAIN_PAIRS := ["wide_binary"]   # two stars that leave each other alone

## Can a crew use this one where it lies? (a string or a wanderer that found
## no room between gates is only scenery)
static func _cool_usable(f: Dictionary) -> bool:
	match str(f.kind):
		"cosmic_string", "rogue_planet":
			return not (f.get("gates", []) as Array).is_empty()
		"wandering_bh":
			return f.has("between")
		"dyson_plates":
			return f.plates.any(func(pl): return pl.get("live", false))
	return true


## The kind of feature this system's cool thing is ("": the system itself is).
static func cool_kind(s: Dictionary) -> String:
	for names in [COOL_EXTRAS, COOL_ALSO]:
		for f in s.features:
			if str(f.kind) != "derelict" and names.has(str(f.kind)) and _cool_usable(f):
				return str(f.kind)
	return ""


static func _cool_of(g: Dictionary, s: Dictionary) -> String:
	if str(s.type) in COOL_TYPES:
		return str(ST.T[s.type].name)
	if s.has("chain"):
		return "chain of worlds"
	for names in [COOL_EXTRAS, COOL_ALSO]:
		for f in s.features:
			if str(f.kind) == "derelict":
				continue   # plain salvage is no cool thing (vision 24 Dec)
			if names.has(str(f.kind)) and _cool_usable(f):
				return names[str(f.kind)]
	for f in s.features:
		if str(f.kind) == "companion" and not str(s.type) in COOL_PLAIN_PAIRS:
			return "star being eaten"
	for w in g.get("wormholes", []):
		if int(w.get("a", -1)) == int(s.id) or int(w.get("b", -1)) == int(s.id):
			return "wormhole"
	return ""


## Is a usable one as near to every home as this galaxy allows?
static func cool_fair(g: Dictionary) -> bool:
	var even := _even_systems(g)
	if even.is_empty():
		return g.systems.all(func(s): return _cool_of(g, s) != "")
	return even.any(func(s): return _cool_of(g, s) != "")


## Neutral systems that lie as evenly between the homes as this galaxy has.
static func _even_systems(g: Dictionary) -> Array:
	var hops := _hops(g.systems.size(), g.lanes)
	var homes: Array = g.systems.filter(func(x): return not x.homes.is_empty())
	var best := 99
	var out: Array = []
	for s in g.systems:
		if not s.homes.is_empty():
			continue
		var far: Array = homes.map(func(h): return int(hops[int(h.id)][int(s.id)]))
		var apart: int = far.max() - far.min()
		if apart < best:
			best = apart
			out = []
		if apart == best:
			out.append(s)
	return out


static func _ensure_cool(g: Dictionary, settings: Dictionary) -> void:
	g["cool"] = []
	if COOL_EXTRAS.has(str(settings.get("cool_kind", ""))) or COOL_ALSO.has(str(settings.get("cool_kind", ""))):   # dev: --cool-kind=
		for s in g.systems:
			if s.homes.is_empty() and not s.has("tangle"):
				_add_cool(g, s, str(settings.cool_kind), settings)
		return
	var avoid := str(settings.get("avoid_cool", ""))
	var even := _even_systems(g)
	var fair := false
	for s in g.systems:
		var c := _cool_of(g, s)
		if c != "" and c != avoid:
			s["cool"] = c
			g.cool.append(int(s.id))
			fair = fair or s in even
	if g.systems.size() < 3 or fair:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(g.seed), "cool"])
	if even.is_empty():
		var same: Array = COOL_HOME.keys().filter(func(k): return COOL_HOME[k] != avoid)
		var one: String = same[rng.randi() % same.size()]
		for s in g.systems:
			_add_cool(g, s, one, settings)
		return
	var spots: Array = even.filter(func(x): return not x.has("tangle"))
	if spots.is_empty():
		return   # tangled space itself, avoided this once
	var s: Dictionary = spots[rng.randi() % spots.size()]
	var kinds: Array = COOL_EXTRAS.keys().filter(func(k): return COOL_EXTRAS[k] != avoid and (k != "dyson_plates" or star_of(s).kind == "star"))
	var first := rng.randi() % kinds.size()
	for k in kinds.size():
		if _add_cool(g, s, kinds[(first + k) % kinds.size()], settings):
			return
	_add_cool(g, s, "antimatter" if avoid != COOL_ALSO.antimatter else "comet", settings)


## A hole or a working plate nobody passes is scenery: the galaxy needs another cool thing. Known
## only when all is laid and the clear ways are final.
static func _only_in_reach(s: Dictionary) -> void:
	for f in s.features:
		if str(f.kind) == "wandering_bh" and f.has("between") and off_trip(trips(s), _flat(f.pos)) > NEAR_WAY[1]:
			f.erase("between")
		if str(f.kind) == "dyson_plates":
			for pl in f.plates:
				if pl.get("live", false) and off_trip(trips(s), _flat(pl.pos)) > NEAR_WAY[1]:
					pl.erase("live")


## False (and nothing added) when it has no room to be of use here.
static func _add_cool(g: Dictionary, s: Dictionary, kind: String, settings: Dictionary) -> bool:
	if s.has("twin") and kind in ["cosmic_string", "dyson_plates"]:
		return false   # a string through a sun's gas is a way round the street
	var had: int = s.features.size()
	var kept: int = s.keep.size() if s.has("keep") else 0
	var ore: Array = [s.pockets.size(), s.rocks.size(), s.gas.size()]
	var rng := _srng(s, "cool")
	if not s.homes.is_empty():
		rng.seed = hash([int(g.home_seed), "cool"])   # the same in every home
	_add_feature(s, rng, kind, settings, star_reach(s))
	match kind:
		"cosmic_string": _lay_strings(s)
		"wandering_bh":
			_lay_holes(s)
			_only_in_reach(s)
		"rogue_planet": _lay_rogues(s)
		"dyson_plates":
			_lay_plates(s)
			_only_in_reach(s)
		"dark_knot": _lay_lens(s)
		"antimatter", "derelict": _lay_near(s)
	if s.features.size() == had or not _cool_usable(s.features[-1]):
		s.features.resize(had)
		if s.has("keep"):
			s.keep.resize(kept)
		if s["_equal"]:   # its ore too, or the galaxy differs once it is saved
			s.pockets.resize(ore[0])
			s.rocks.resize(ore[1])
			s.gas.resize(ore[2])
		return false
	s["cool_extra"] = kind
	if kind == "derelict":
		return true   # (a galaxy saved before wrecks stopped counting)
	s["cool"] = COOL_EXTRAS.get(kind, COOL_ALSO.get(kind, kind))
	if not int(s.id) in g.cool:
		g.cool.append(int(s.id))
	return true


## A saved galaxy has the standouts it was saved with. One changed by hand
## that has none left gets one like any other game (G: always 1 cool thing).
static func _saved_cool(g: Dictionary, pins: Array, settings: Dictionary) -> void:
	g["cool"] = []
	for s in g.systems:
		var kind := str(pins[int(s.id)].get("extra", ""))
		var c := _cool_of(g, s)
		if (COOL_EXTRAS.has(kind) or COOL_ALSO.has(kind)) and not s.has("tangle"):
			_add_cool(g, s, kind, settings)
		elif c != "":
			s["cool"] = c
			g.cool.append(int(s.id))
	if g.cool.is_empty():
		_ensure_cool(g, settings)


## G 2026-12-18: "varied system bits way too small ... not massive bits of a
## map that make it up". Vision: one DOMINANT region per system, 40-60 % of
## the disc, lying where play happens; one clear route from each gate to the
## exchange/Outpost, usually the long way round, so cutting through and paying
## against going round is a real choice. Pattern (common first): a lane of
## overlapping clouds of one kind sweeping 220-280 deg round the star between
## the gates and the exchange, with one gap. Lane clouds carry region "lane".
const DOMINANT_TYPES := ["common", "nebula", "quiet_nebula", "rogue", "carbon_star", "planetary_nebula", "wolf_rayet", "cataclysmic", "protoplanetary", "red_giant", "blue_giant", "blackhole", "binary_bh", "tzo"]
## Fill types (vision group 6): most of the disc in cloud, clear tunnels from
## every gate to the middle (and the exchange). Homes never get the fill (a
## home of these types takes the fair lane like every other home).
const FILL_TYPES := {"nebula": "nebula_emission", "quiet_nebula": "nebula_emission", "rogue": "nebula_dark", "carbon_star": "dust"}
const FILL_TUNNEL := 0.05    # tunnel half-width, system radii (10 km wide in a 100 km system: fights fit)
const FOUR_WAYS := 0.75     # ... narrower where four gates meet, or the ways eat the cloud (two in five came out thin)
const FILL_SEALS := 8      # extra clouds that close gaps the clear way slips through
const FILL_RATIO := 1.3    # gate to gate: clear way >= this x the straight one (gen check 1.25)
const FILL_RATIO_MIN := 1.25  # a layout under this (best gate pair) is re-rolled
const FILL_MAX := 10       # greedy fill clouds (each a ray-marched volume)
const FILL_TOTAL := 11     # fill + seals: never more volumes than this (vision: 11, Low perf, same for every player)
const FILL_COVER_MIN := 0.55  # vision: a fill is mostly cloud, never under this
const FILL_BRANCH := true   # 3rd+ gate tunnel joins an earlier one (tried for cover: no gain)
const FILL_TRIES := 10      # re-rolls when a layout misses the gate-pair or hub rule
const FILL_CLOUD := 0.6    # fill cloud radius, system radii (big and few: overlapping volumes cost fill rate)
const LANE_COVER := 0.45   # tries until regions cover this share of the play disc (vision: 40-60 %)
const LANE_MIN := 0.40     # below this after 8 tries the shape changes (vision: least 40 %)
const HOME_DETOUR_TOL := 0.06   # system radii: homes' region detours may differ this much (gen check FAILs past 0.15... kept well inside)
const HOME_UNEVEN := 0.08   # ... and this much where the homes' stars make them differ (the gen check allows 0.10)
const HOME_DETOUR_MIN := 0.4   # system radii: a home region always costs the approach at least this
const HOME_WAY_MIN := 1.2   # the way there is at least this much longer than straight
const HOME_CORNERS := 5   # turns from the Outpost to the first gate
const HOME_TURNS_SEEN := 4   # ways walked per try, looking for one with few turns
const HOME_DRY := 72   # tries of a round that bring nothing better before it ends
const HOME_CORNER_TRIES := 12   # tries spent on a straighter way once a region passes
## Where every home's first gate sits, seen from its centre (Outpost at angle
## 0): the same in all homes of a galaxy, another in the next galaxy, and half
## of the galaxies are laid out the other way round. It was 2.4 rad always, and
## home after home looked the same.
const HOME_GATE_ANGLES := [deg_to_rad(105.0), deg_to_rad(170.0)]
const LANE_CLOUD := {"islands": 0.66, "crescent": 0.75}   # shapes with an outline of their own need smaller clouds
static func home_gate_angle(home_seed: int) -> float:
	var r := RandomNumberGenerator.new()
	r.seed = hash([home_seed, "gate angle"])
	return r.randf_range(HOME_GATE_ANGLES[0], HOME_GATE_ANGLES[1]) * (1.0 if r.randf() < 0.5 else -1.0)


const LANE_SHAPES := {"arc": 1.0, "wedge": 1.0, "band": 1.0, "half": 0.7, "spiral": 1.0, "twins": 1.0, "islands": 1.0, "crescent": 0.6}
const HOME_SHAPES := {"arc": 1.0, "wedge": 0.8, "half": 0.6, "spiral": 0.8, "twins": 1.0, "islands": 1.6, "crescent": 0.5}   # (a band never fits every home)
const LANE_KINDS := {"dust": 0.35, "nebula_emission": 0.35, "nebula_dark": 0.15, "nebula_ion": 0.15}

static var _home_template := [{}, {}]   # home region seed -> the first home's region (fair copies for the rest)

## The dictionaries above exist twice, for the main thread and for a worker
## (the Galaxies screen makes its pictures in one): a cache shared by both
## crashed when one cleared or grew it while the other read. Workers take
## turns (GalaxyLib.work).
static func _own(two: Array) -> Dictionary:
	if two.is_empty():   # tools run with -s skip the line that fills it
		two.append_array([{}, {}])
	return two[0 if OS.get_thread_caller_id() == OS.get_main_thread_id() else 1]


static func _dominant_region(s: Dictionary, unturn: Basis, reach: float, seed := -1) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s.seed), str(s.type), "dominant"]) if seed == -1 else seed   # homes share one seed
	var R := radius_of(s)
	var gates: Array = []
	for to in s.get("links", []):
		if s.get("jumps", {}).has(to):
			gates.append(unturn * (s.jumps[to] as Vector3))
	var hubs: Array = []
	if s.has("station"):
		hubs.append(unturn * (s.station as Vector3))
	if not s.homes.is_empty():
		hubs.append(Vector3(outpost_r(s), 0, 0))
		hubs.append(Vector3(-outpost_r(s), 0, 0))
	var R0 := radius_of(s)
	if seed != -1:
		_home_region(s, gates, hubs, reach, seed)
		return
	if FILL_TYPES.has(s.type):
		_fill_type_region(s, gates, hubs, reach, rng)
		return
	if SHELL_TYPES.has(s.type) or DISC_TYPES.has(s.type):
		_shell_type_region(s, gates, hubs, reach, rng)
		return
	var gclear := 4000.0
	var mg := 1.0
	var kind := _pick_weighted(rng, LANE_KINDS)
	var lo := maxf(reach, inner_orbit(s) * 0.6)
	# Vision: no two maps alike, so the region's SHAPE varies by seed.
	var shape := _pick_weighted(rng, LANE_SHAPES)
	var best_cov := -1.0
	var best: Array = []
	var before: Array = s.features.duplicate()
	for attempt in (40 if seed == -1 else 160):
		if attempt > 0 and attempt % 8 == 0 and best_cov < LANE_MIN:
			shape = LANE_SHAPES.keys()[(LANE_SHAPES.keys().find(shape) + 1) % LANE_SHAPES.size()]   # this shape won't fit here: next one
		var cr := R * rng.randf_range(0.26, 0.32) * (1.0 + 0.12 * float((attempt % 8) / 3))
		var centres := _shape_centres(shape, rng, R, lo, cr)
		var lane: Array = []
		for p0 in centres:
			var p: Vector3 = p0
			var r := cr * rng.randf_range(0.85, 1.15)
			# Gates and hubs keep clear: push the cloud away rather than drop it
			# (a dropped cloud is an accidental second gap).
			for k in 6:
				var push := Vector3.ZERO
				for h in hubs:
					var d := Vector3(p.x - h.x, 0, p.z - h.z)
					if d.length() < r + 2500.0 * mg:
						push += d.normalized() * (r + 2600.0 * mg - d.length())
				for g in gates:
					var d2 := Vector3(p.x - g.x, 0, p.z - g.z)
					if d2.length() < r + gclear * mg:
						push += d2.normalized() * (r + (gclear + 100.0) * mg - d2.length())
				if push == Vector3.ZERO:
					break
				p += push
			var rho := Vector2(p.x, p.z).length()
			if rho + r * 0.3 > R or rho - r * 0.6 < lo:
				continue
			var ok := true
			for h in hubs:
				if Vector2(p.x - h.x, p.z - h.z).length() < r + 2500.0 * mg:
					ok = false
			for g in gates:
				if Vector2(p.x - g.x, p.z - g.z).length() < r + gclear * mg:
					ok = false
			if ok:
				p.y = rng.randf_range(-0.05, 0.05) * cr
				lane.append({"kind": kind, "radius": r, "pos": p, "region": "lane", "shape": shape, "lobe_seed": hash([rng.seed, attempt, lane.size()]) % 1000000007})
		if lane.size() < 3 or not _routes_clear(lane, gates, hubs, R, lo):
			continue
		var keep: Array = []
		for f in before:
			var swallowed := false
			if CloudShape.is_cloud(f) and f.has("pos") and str(f.kind) != "ion_storm":
				for c in lane:
					if (f.pos as Vector3).distance_to(c.pos) < float(c.radius):
						swallowed = true
			if not swallowed:
				keep.append(f)
		s.features = keep
		s.features.append_array(lane)
		var cov := region_coverage(s)
		if cov > best_cov:
			best_cov = cov
			best = [s.features.duplicate(), {"kind": kind, "shape": shape, "cloud_r": cr, "cover": cov}]
		s.features = before
		if cov >= LANE_COVER:
			break
	if not best.is_empty():
		s.features = best[0]
		s["lane"] = best[1]
		if float(best[1].cover) < LANE_COVER:
			_fill_region(s, rng, gates, hubs, lo, mg, gclear, seed)


## A cloud that stands still: part of the map's regions.
static func static_cloud(f: Dictionary) -> bool:
	return CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion") and str(f.kind) != "radiation_belt" and str(f.kind) != "ion_storm"


## Which region covers each cell of the map (also the Galaxies screen's
## pictures): [cell kinds (-1 none), kind names].
static func region_mask(sys: Dictionary, G := 96) -> Array:
	var R := radius_of(sys)
	var kinds: Array = []
	var m := PackedInt32Array()
	m.resize(G * G)
	m.fill(-1)
	var fs: Array = sys.features.filter(func(f): return static_cloud(f) or f.has("arm"))
	# A disc's rock ring (variety disc pattern) is a region too: filled at
	# its true band, openings left clear (drawn = measured).
	var rings: Array = sys.features.filter(func(f): return BeltField.is_wall(f))
	for iz in G:
		for ix in G:
			var p := Vector3((ix + 0.5) / float(G) * 2.0 - 1.0, 0.0, (iz + 0.5) / float(G) * 2.0 - 1.0) * R * 1.1
			var rho := Vector2(p.x, p.z).length()
			for bf in rings:
				var rs := rho - BeltField.arc_shift(bf, p)   # shattered arcs sit in or out
				if rs > float(bf.inner) and rs < float(bf.radius) and BeltField.arc_k(bf, p) > 0.5:
					var bk := "burn" if bf.get("burn", false) else "belt"
					var kb := kinds.find(bk)
					if kb < 0:
						kinds.append(bk)
						kb = kinds.size() - 1
					m[iz * G + ix] = kb
			if m[iz * G + ix] >= 0:
				continue
			for f in fs:
				var q: Vector3 = p
				q.y = (f.pos as Vector3).y
				if CloudShape.inside(f, q - (f.pos as Vector3)):
					var k := kinds.find(str(f.kind))
					if k < 0:
						kinds.append(str(f.kind))
						k = kinds.size() - 1
					m[iz * G + ix] = k
					break
	return [m, kinds]


# --- A region laid by hand (galaxy designer) ------------------------------------
# The player holds one shape; the clouds are ours. A shape is
#   {"kind": cloud kind or "belt" (rock), "r": middle of the band, "w": half its
#    width, "from", "to": where it starts and ends (radians, to > from; a full
#    turn = a closed shell or ring), "gaps": [[angle, half width], ...]}
# with lengths in system radii, angles as atan2(z, x).

const HAND_W := [0.05, 0.42]      # half width of a band, system radii
const HAND_W_CLOUD := 0.1          # clouds at least this: a thinner band needs too many of them to draw
const HAND_KINDS := ["dust", "nebula_emission", "nebula_dark", "nebula_ion", "belt"]


## A shape's solid stretches between its ends and gaps: [[from, to], ...].
## A closed one without gaps is one stretch of a full turn.
static func shape_runs(sh: Dictionary) -> Array:
	var from := float(sh.from)
	var to := minf(float(sh.to), from + TAU)
	var cuts: Array = []   # gaps as [start, end] past `from`
	for g in sh.get("gaps", []):
		var a := fposmod(float(g[0]) - from, TAU)
		for turn in [-TAU, 0.0, TAU]:
			cuts.append([a + turn - float(g[1]), a + turn + float(g[1])])
	cuts.sort_custom(func(x, y): return x[0] < y[0])
	var out: Array = []
	var at := 0.0
	for c in cuts:
		if c[0] > to - from:
			break
		if c[0] > at:
			out.append([from + at, from + c[0]])
		at = maxf(at, c[1])
	if at < to - from:
		out.append([from + at, to])
	# A full turn's seam is no gap.
	if to - from > TAU - 0.02 and out.size() > 1 and out[0][0] <= from + 0.001 and out[-1][1] >= to - 0.001:
		out[0][0] = float(out[-1][0]) - TAU
		out.pop_back()
	return out


## What fills a shape: clouds, or one standing rock belt.
static func lay_shape(s: Dictionary, sh: Dictionary) -> Array:
	var R := radius_of(s)
	var w := (float(sh.w) if str(sh.kind) == "belt" else maxf(float(sh.w), HAND_W_CLOUD)) * R
	var mid := float(sh.r) * R
	var runs := shape_runs(sh)
	if str(sh.kind) == "belt":
		var f := {"kind": "belt", "pos": Vector3.ZERO, "radius": mid + w, "inner": mid - w, "mid": mid, "width": 2.0 * w,
			"stand": true, "hand": true, "half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25}
		if runs.size() != 1 or float(runs[0][1]) - float(runs[0][0]) < TAU - 0.02:
			f["arcs"] = runs.map(func(u): return [fposmod(float(u[0]), TAU), float(u[1]) - float(u[0]), 0.0])
		return [f]
	# One row of clouds as thick as the band; a wide band takes two or three
	# rows, so its clouds stay round.
	var rows := clampi(int(ceil(w / (mid * 0.5))), 1, 3)
	var r := w / rows * (1.18 if rows == 1 else 1.45)   # rows overlap: no hollow between them
	var spots: Array = []   # [angle, distance, radius]
	for row in rows:
		var rho := mid + (0.0 if rows == 1 else lerpf(-1.0, 1.0, float(row) / float(rows - 1)) * (w - r * 0.86))
		if rho < r * 0.5:
			continue
		var pad := r * 0.86 / rho   # the cloud's rim, not its middle, meets a gap
		for u in runs:
			var len := float(u[1]) - float(u[0])
			if len > TAU - 0.02:
				var k := int(ceil(TAU * rho / (r * 1.25)))
				for i in k:
					spots.append([TAU * i / k, rho, r])
			elif len <= 2.0 * pad:   # shorter than one cloud: a smaller one
				if len * 0.5 * rho > r * 0.3:
					spots.append([(float(u[0]) + float(u[1])) * 0.5, rho, len * 0.5 * rho / 0.86])
			else:
				var k := maxi(1, int(ceil((len - 2.0 * pad) * rho / (r * 1.25))))
				for i in k + 1:
					spots.append([lerpf(float(u[0]) + pad, float(u[1]) - pad, float(i) / k), rho, r])
	var out: Array = []
	for i in spots.size():
		var c: Array = spots[i]
		out.append({"kind": str(sh.kind), "radius": float(c[2]), "pos": Vector3(cos(c[0]), 0, sin(c[0])) * float(c[1]), "region": "lane", "shape": "hand", "lobe_seed": hash([int(s.seed), str(sh.kind), i]) % 1000000007})
	return out


## Replaces a system's regions by hand-made shapes ([] = none at all). turn:
## the homes' shapes are drawn once, in the frame all homes share.
static func _lay_hand(s: Dictionary, shapes: Array, turn := 0.0) -> void:
	s.features = s.features.filter(func(f): return (str(f.get("region", "")) != "lane" or not str(f.kind) in HAND_KINDS + ["soot"]) and str(f.kind) != "belt")
	var rolled: bool = s.has("lane") and bool(s.lane.get("rolled", true))   # was there a region before any hand?
	s.erase("lane")
	for sh0 in shapes:
		var sh: Dictionary = sh0.duplicate(true)
		sh.from = float(sh.from) - turn
		sh.to = float(sh.to) - turn
		sh["gaps"] = sh.get("gaps", []).map(func(g): return [float(g[0]) - turn, float(g[1])])
		s.features.append_array(lay_shape(s, sh))
	# Nobody arrives inside a cloud: what reaches an arrival spot shrinks.
	for sp in arrival_spots(s):
		for f in s.features:
			if str(f.get("shape", "")) == "hand":
				f.radius = minf(float(f.radius), (f.pos as Vector3).distance_to(sp) - ARRIVE_CLEAR - 200.0)
	s.features = s.features.filter(func(f): return str(f.get("shape", "")) != "hand" or float(f.radius) > 0.02 * radius_of(s))
	if not shapes.is_empty():
		s["lane"] = {"kind": str(shapes[0].kind), "shape": "hand", "rolled": rolled, "cover": region_coverage(s, 48, float(s.get("_home_io", -1.0)))}


## Every home counts its gates the same way round, starting after the widest
## empty stretch (a mirrored home the other way). It is turned so that the
## first one stands at the same angle from its Outpost in every home.
static func _order_gates(s: Dictionary, mirrored: bool) -> void:
	if s.links.size() < 2:
		return
	var ang := func(to: int) -> float: return fposmod(atan2(s.jumps[to].z, s.jumps[to].x), TAU)
	s.links.sort_custom(func(a, b): return ang.call(a) < ang.call(b))
	var wide := 0
	var most := -1.0
	for k in s.links.size():
		var room := fposmod(float(ang.call(s.links[k])) - float(ang.call(s.links[k - 1])), TAU)
		if room > most:
			most = room
			wide = k
	s.links = s.links.slice(wide) + s.links.slice(0, wide)
	if mirrored:
		s.links.reverse()


## Fair homes (vision 23 Dec 2026): the ways to the nearest three gates differ
## by at most 0.3 system radii between teams. So the gates every home has
## stand at the same angles from each other in all of them: the middle of what
## the galaxy map asks for, and each home turned to stay close to it. A gate
## only some homes have (lanes drawn by hand) keeps its own bearing, clear of
## the others; the check says when it is a short way out the others lack.
const EXTRA_GATE := deg_to_rad(28.0)
static func _even_gates(homes: Array, way_round: float, spaced := false) -> void:
	if homes.size() < 2:
		return
	var shared := 99
	for s in homes:
		shared = mini(shared, s.links.size())
	if shared < 1 or homes.all(func(s): return s.links.size() < 2):
		return
	var bearing := func(s: Dictionary, k: int) -> float: return atan2(s.jumps[s.links[k]].z, s.jumps[s.links[k]].x)
	var at: Array = [0.0]
	for k in range(1, shared):
		var sum := 0.0
		for s in homes:
			sum += fposmod((float(bearing.call(s, k)) - float(bearing.call(s, 0))) * way_round, TAU)
		# Neighbours are mirror images on the galaxy map, the same gates in the
		# same order are not: evenly round the star is as near for both.
		at.append(TAU * k / shared if spaced else sum / homes.size())
	for s in homes:
		var want: Array = at.duplicate()
		for k in range(shared, s.links.size()):
			var a := fposmod((float(bearing.call(s, k)) - float(bearing.call(s, 0))) * way_round, TAU)
			for turn in 12:
				if want.all(func(w): return absf(angle_difference(float(w), a)) > EXTRA_GATE * 0.99):
					break
				a += EXTRA_GATE
			want.append(a)
		var off := Vector2.ZERO   # how far the map would turn it, on average
		for k in want.size():
			off += Vector2.from_angle(float(bearing.call(s, k)) - float(want[k]) * way_round)
		var first := off.angle() if off.length() > 0.01 else float(bearing.call(s, 0))
		for k in want.size():
			var j: Vector3 = s.jumps[s.links[k]]
			var flat := Vector2(j.x, j.z).length()
			var a := first + float(want[k]) * way_round
			s.jumps[s.links[k]] = Vector3(cos(a) * flat, j.y, sin(a) * flat)


## Hand-placed things (recipe systems[i].places), positions as [x, z] in
## system radii, seen from above:
##   gates {neighbour id: angle}   worlds {index: [x, z, size]} (1 = as rolled)
##   ore {pocket index: [x, z]}    station [x, z]    nests [[x, z], ...] (all of them)
##   more_worlds [[x, z, size, kind]]    more_ore [[x, z, material, rich]]
##   no_worlds [index]    no_ore [index]   (rolled ones taken away)
##   site "index" / "+added" / "none"   (landing_sites.gd)
## Indices always mean what the system's own dice rolled.
## What stands on or circles a world goes with it.
static func _place_gates(s: Dictionary, places: Dictionary) -> void:
	var gates: Dictionary = places.get("gates", {})
	for to in s.jumps:
		if gates.has(str(to)):
			var j: Vector3 = s.jumps[to]
			var flat := Vector2(j.x, j.z).length()
			var a := float(gates[str(to)])
			s.jumps[to] = Vector3(cos(a) * flat, j.y, sin(a) * flat)


static func _place_things(s: Dictionary, places: Dictionary) -> void:
	var R := radius_of(s)
	var worlds: Dictionary = places.get("worlds", {})
	for key in worlds:
		var i := int(key)
		if i < 0 or i >= s.planets.size() or str(s.planets[i][3]) == "moon":
			continue
		var p: Array = s.planets[i]
		var from: Vector3 = p[0]
		var r0 := float(p[1])
		var to := Vector3(float(worlds[key][0]) * R, from.y, float(worlds[key][1]) * R)
		var k := float(worlds[key][2])
		# Everything close to it keeps its place on or round it.
		var near := r0 * 2.45
		var go := func(q: Vector3) -> Vector3: return to + (q - from) * k if q.distance_to(from) < near else q
		var last := i
		while last + 1 < s.planets.size() and str(s.planets[last + 1][3]) == "moon":
			last += 1
			s.planets[last][0] = to + (s.planets[last][0] - from) * k
			s.planets[last][1] = float(s.planets[last][1]) * k
		p[0] = to
		p[1] = r0 * k
		for f in s.features:
			if int(f.get("planet", -1)) == i:
				f.pos = to + (f.pos - from) * k
				f.radius = float(f.radius) * k
				if f.has("inner"):
					f.inner = float(f.inner) * k
		for n in s.pockets.size():
			var at: Vector3 = s.pockets[n].pos
			_move_pocket(s, n, go.call(at) - at)
		if s.has("station"):
			s.station = go.call(s.station)
		s["nests"] = s.get("nests", []).map(go)
		for g in s.gas:
			g[0] = go.call(g[0])
		for q in s.keep:
			if (q[0] as Vector3).distance_to(from) < 1.0:
				q[0] = to
				q[1] = float(q[1]) * k
	var ore: Dictionary = places.get("ore", {})
	for key in ore:
		var n := int(key)
		if n >= 0 and n < s.pockets.size():
			var at: Vector3 = s.pockets[n].pos
			_move_pocket(s, n, Vector3(float(ore[key][0]) * R, at.y, float(ore[key][1]) * R) - at)
	if places.has("station") and s.has("station"):
		s.station = Vector3(float(places.station[0]) * R, (s.station as Vector3).y, float(places.station[1]) * R)
		s.erase("station_planet")
	if places.has("nests"):
		s["nests"] = places.nests.map(func(q): return Vector3(float(q[0]) * R, 0.0, float(q[1]) * R))
	s["world_ids"] = range(s.planets.size())   # which rolled one each is, for the editor's hands
	s["ore_ids"] = range(s.pockets.size())
	_take_away(s, places.get("no_worlds", []), places.get("no_ore", []))
	var k := 0
	for w in places.get("more_worlds", []):
		var kind := str(w[3])
		var pd: Dictionary = ST.PLANETS[kind]
		var r := minf(lerpf(pd.r[0], pd.r[1], 0.5) * Space.planet(str(s.type)), _planet_cap(s, pd.r[1])) * float(w[2])
		var at := Vector3(float(w[0]) * R, 0.0, float(w[1]) * R)
		s.planets.append([at, r, hash([int(s.seed), "more world", k]), kind])
		s.keep.append([at, r * 1.25 + 200.0])
		k += 1
	k = 0
	for o in places.get("more_ore", []):
		var orng := _srng(s, "more ore %d" % k)
		_add_pocket(s, orng, Vector3(float(o[0]) * R, 0.0, float(o[1]) * R), str(o[2]), bool(o[3]), orng.randi_range(5, 8), {}, TYPES[s.type])
		k += 1


## Rolled worlds (with their moons, rings and belts) and ore fields that a
## player took away; what is left closes ranks.
static func _take_away(s: Dictionary, worlds: Array, ore: Array) -> void:
	var gone := {}
	var with_moons := false
	for i in s.planets.size():
		if str(s.planets[i][3]) != "moon":
			with_moons = i in worlds
		if with_moons:
			gone[i] = true
	if not gone.is_empty():
		var to := {}
		var planets: Array = []
		for i in s.planets.size():
			if gone.has(i):
				var at: Vector3 = s.planets[i][0]
				s.keep = s.keep.filter(func(q): return (q[0] as Vector3).distance_to(at) > 1.0)
			else:
				to[i] = planets.size()
				planets.append(s.planets[i])
		s.planets = planets
		s.world_ids = to.keys()
		s.features = s.features.filter(func(f): return not gone.has(int(f.get("planet", -1))))
		for f in s.features:
			if f.has("planet"):
				f.planet = to.get(int(f.planet), -1)
		if s.has("station_planet"):
			if to.has(int(s.station_planet)):
				s.station_planet = to[int(s.station_planet)]
			else:
				s.erase("station_planet")
	if ore.is_empty():
		return
	var left := {}
	var pockets: Array = []
	for n in s.pockets.size():
		if not n in ore:
			left[n] = pockets.size()
			pockets.append(s.pockets[n])
	s.pockets = pockets
	s.ore_ids = left.keys()
	s.rocks = s.rocks.filter(func(r): return int(r[5]) < 0 or left.has(int(r[5])))
	for r in s.rocks:
		if int(r[5]) >= 0:
			r[5] = left[int(r[5])]


static func _move_pocket(s: Dictionary, n: int, by: Vector3) -> void:
	if by == Vector3.ZERO:
		return
	s.pockets[n].pos += by
	for r in s.rocks:
		if int(r[5]) == n:
			r[0] += by
			if r[7].has("c"):
				r[7].c += by


## The regions a system has, as shapes to take hold of: what the generator
## rolled comes out as the nearest band round the star.
static func shapes_of(s: Dictionary, turn := 0.0) -> Array:
	var R := radius_of(s)
	var out: Array = []
	for f in s.features:
		if BeltField.is_wall(f) and not f.get("burn", false):
			var sh := {"kind": "belt", "r": (float(f.inner) + float(f.radius)) * 0.5 / R, "w": (float(f.radius) - float(f.inner)) * 0.5 / R, "from": 0.0, "to": TAU, "gaps": []}
			var arcs: Array = f.get("arcs", []).duplicate()
			arcs.sort_custom(func(x, y): return x[0] < y[0])
			for k in arcs.size():
				var end := float(arcs[k][0]) + float(arcs[k][1])
				var next := float(arcs[(k + 1) % arcs.size()][0]) + (TAU if k == arcs.size() - 1 else 0.0)
				if next > end:
					sh.gaps.append([fposmod((end + next) * 0.5 + turn, TAU), (next - end) * 0.5])
			out.append(sh)
	var kinds := {}
	for f in s.features:
		if str(f.get("region", "")) == "lane" and not f.get("plug", false):
			if not kinds.has(str(f.kind)):
				kinds[str(f.kind)] = []
			kinds[str(f.kind)].append(f)
	for kind in kinds:
		var lo := INF
		var hi := 0.0
		var full := PackedByteArray()
		full.resize(180)
		for f in kinds[kind]:
			var rho := Vector2(f.pos.x, f.pos.z).length()
			var rr := float(f.radius) * 0.86
			lo = minf(lo, maxf(rho - rr, 0.0))
			hi = maxf(hi, rho + rr)
			var half := asin(clampf(rr / maxf(rho, 1.0), 0.0, 1.0))
			var a := atan2(f.pos.z, f.pos.x) + turn
			for k in 180:
				if absf(angle_difference(TAU * (k + 0.5) / 180.0, a)) < half:
					full[k] = 1
		var sh := {"kind": kind, "r": (lo + hi) * 0.5 / R, "w": clampf((hi - lo) * 0.5 / R, HAND_W[0], HAND_W[1]), "from": 0.0, "to": TAU, "gaps": []}
		var start := full.find(1)
		var k0 := -1
		for q in range(1, 181):
			var k := (start + q) % 180
			if full[k] == 0 and k0 < 0:
				k0 = start + q
			elif full[k] == 1 and k0 >= 0:
				var half := TAU * (start + q - k0) / 360.0
				sh.gaps.append([fposmod(TAU * k0 / 180.0 + half, TAU), half])
				k0 = -1
		if not sh.gaps.is_empty():
			# The widest opening is the two ends, the others are gaps.
			var big: Array = sh.gaps.reduce(func(x, y): return x if x[1] >= y[1] else y)
			if float(big[1]) > 0.35:
				sh.gaps.erase(big)
				sh.from = float(big[0]) + float(big[1])
				sh.to = float(big[0]) - float(big[1]) + TAU
		out.append(sh)
	return out


## Fair homes (vision), built for all homes at once by the first home to
## be generated: every try draws ONE shape (kind, shape, size, puffs, the
## same random numbers) and lays it into every home, each pushed clear of its
## own gates only. Every home's first gate sits at the same spot and its
## Outpost too, so the clouds on that approach are the same in all homes. A
## try counts only when every home covers >= LANE_COVER of its play ring,
## keeps every route clear, its first-gate detour is >= HOME_DETOUR_MIN and
## all detours lie within HOME_DETOUR_TOL of each other. The later homes take
## their own laid-out copy. All in the aligned frame, system radii.
static func _home_region(s: Dictionary, own_gates: Array, hubs: Array, reach: float, seed: int) -> void:
	var tkey := str(seed)
	var R0 := radius_of(s)
	var name := str(s.name)
	if not _own(_home_template).has(tkey) or not (_own(_home_template)[tkey].lanes as Dictionary).has(name):
		var built := _home_build(s, hubs, reach, seed)
		var no_way := int(built.lanes.is_empty())
		for again in 8:   # (seed 200 of the check needs the 5th or later)
			# A crowded set of homes where no try reached the cover: roll the
			# whole region again (other kind, shape and numbers). From the 5th
			# on also tries that look too thin at first.
			if _home_rank(built) >= HOME_COVER_BUILT:
				break
			# Two whole rounds and not one try that serves every home: on to the
			# looser rounds, and no more of them than bring something (four
			# homes took minutes, 24 Dec).
			if again < 4 and no_way >= 2:
				continue
			var had := _home_rank(built) if not built.lanes.is_empty() else -INF
			var b2 := _home_build(s, hubs, reach, hash([seed, "again", again]), 180, again < 4)
			no_way += int(b2.lanes.is_empty())
			if not b2.lanes.is_empty() and _home_rank(b2) > _home_rank(built):
				built = b2
			if again > 4 and no_way >= 2 and _home_rank(built) < had + 0.005:
				break
		_own(_home_template)[tkey] = built
		if _own(_home_template).size() > 16:
			var keep: Dictionary = _own(_home_template)[tkey]
			_own(_home_template).clear()
			_own(_home_template)[tkey] = keep
	var tp: Dictionary = _own(_home_template)[tkey]
	var lane: Array = []
	for c in (tp.lanes as Dictionary).get(name, []):
		lane.append({"kind": c.kind, "radius": float(c.radius) * R0, "pos": (c.pos as Vector3) * R0, "region": "lane", "shape": c.shape, "lobe_seed": c.lobe_seed, "plug": c.get("plug", false)})
	if lane.is_empty():
		return
	s.features.append_array(lane)
	s["lane"] = (tp.info as Dictionary).duplicate()
	s.lane["cover"] = region_coverage(s, 48, float(s.get("_home_io", -1.0)))
	if OS.has_environment("REGION_DEBUG"):
		print("HOME %s %s cover %.2f detour %.3f (try %s)" % [name, str(s.lane.shape), float(s.lane.cover), _home_detour(s, own_gates, Basis()), str(tp.info.get("try", -1))])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, int(s.seed)])
	var d_copy := _home_detour(s, own_gates, Basis())
	_home_fill(s, rng, own_gates, hubs, HOME_FILL_TOL, d_copy)
	# Still short (crowded home): a second pass may move this home's detour a
	# little more, only when the copies started out within 0.03 R of each
	# other (gen check limit 0.10 R between homes).
	var dl: Array = tp.info.get("detours", [])
	if float(s.lane.cover) < LANE_COVER - 0.02 and not dl.is_empty() and dl.max() - dl.min() <= 0.03:
		_home_fill(s, rng, own_gates, hubs, 0.03, d_copy)
	if OS.has_environment("REGION_DEBUG"):
		print("HOME %s after fill cover %.2f detour %.3f build %s" % [name, float(s.lane.cover), _home_detour(s, own_gates, Basis()), str(tp.info.get("detours", []))])
		var _ls: Array = s.features.filter(func(f): return f.get("region", "") == "lane")
		print("HOMEL %s n %d %s" % [name, _ls.size(), " ".join(_ls.map(func(f): return "%.2f@%.2f/%.2f" % [f.radius / radius_of(s), Vector2(f.pos.x, f.pos.z).length() / radius_of(s), atan2(f.pos.z, f.pos.x)]))])


const HOME_COVER_BUILT := 0.385   # enough before the fill, which adds up to ~0.1, in a small home sometimes nothing


## How good a built home region is: enough cover, then a way out that is easy to follow, and as long as the others' to every gate.
static func _home_rank(built: Dictionary) -> float:
	var enough := minf(float(built.info.get("cover", 0.0)), HOME_COVER_BUILT)
	return enough - (0.03 if int(built.info.get("turns", 0)) > HOME_CORNERS + 2 else 0.0) - (0.03 if float(built.info.get("apart", 0.0)) > HOME_WAYS_APART else 0.0)


static func _home_build(s: Dictionary, hubs: Array, reach: float, seed: int, tries := 180, strict := true) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var R := radius_of(s)
	var sets: Array = s.get("_home_sets", [])
	if sets.is_empty():
		var own: Array = []
		for to in s.get("links", []):
			if s.get("jumps", {}).has(to):
				own.append(Basis() * (s.jumps[to] as Vector3) / R)
		sets = [{"name": str(s.name), "gates": own, "io": inner_orbit(s) / R}]
	var mg := maxf(1.0, R / float(s.get("_home_rmin", R)))
	var gclear := (ARRIVE_IN + ARRIVE_CLEAR + 400.0) * mg
	var io_max := 0.0
	for hset in sets:
		io_max = maxf(io_max, float(hset.io))
	var lo := maxf(maxf(reach, inner_orbit(s) * 0.6), io_max * R * 0.6)
	var kind := _pick_weighted(rng, LANE_KINDS)
	var shape := _pick_weighted(rng, HOME_SHAPES)
	var before: Array = s.features.duplicate()
	var hz := float(sets[0].get("lo", s.get("_home_lo", 0.0))) * R
	var g00: Vector3 = (sets[0].gates[0] as Vector3) * R if not (sets[0].gates as Array).is_empty() else Vector3(-R, 0, 0)
	var arr0: Vector3 = g00 - g00.normalized() * ARRIVE_IN
	var op0 := Vector3(outpost_r(s), 0, 0)
	# A home round a wider star has a longer way even on an empty map, so the
	# same region costs it less: that much the detours differ whatever is laid.
	var uneven := 0.0
	var bare: Array = []
	for hset in sets:
		if not (hset.gates as Array).is_empty():
			var g: Vector3 = (hset.gates[0] as Vector3) * R
			bare.append(route_len(s, g - g.normalized() * ARRIVE_IN, op0, false, float(hset.get("lo", hz / R)), 0.012 * R) / R)
	if not bare.is_empty() and bare.max() < INF:
		uneven = minf(bare.max() - bare.min(), HOME_UNEVEN)
	var better := 0        # the try that last brought something
	var ways: Array = []   # short ways home of earlier tries, see _open_way
	var walled := before.any(func(f): return BeltField.is_wall(f) or f.get("region", "") == "lane")
	var best_score := -INF
	var best := {}
	var passed := 0
	var since := 0
	for attempt in tries:
		if attempt > 0 and attempt % 12 == 0 and best_score < 0.0:
			var others := HOME_SHAPES.duplicate()
			others.erase(shape)
			shape = _pick_weighted(rng, others)
		var aseed := rng.randi()
		# Crowded homes (big inner orbit, many gates) get bigger clouds as
		# the tries of one shape go on.
		var grow := 1.15 + 0.14 * float((attempt % 12) / 3)
		# Turn the shape so it lies across the first gate's approach (same
		# turn for every home; their first gates and Outposts coincide).
		var turn := 0.0
		var g0s: Array = (sets[0].gates as Array).map(func(v): return (v as Vector3) * R)
		# Cheap screen first (cover hardly depends on the turn): a try whose
		# clouds can't cover the ring is not worth the 16 route walks.
		var sub_q := RandomNumberGenerator.new()
		sub_q.seed = aseed
		if _cover_quick(_lay_lane(sub_q, shape, kind, R, lo, g0s, hubs, gclear, mg, aseed, 0.0, grow), R, io_max * R, 28) < 0.30:
			if OS.has_environment("REGION_DEBUG2"):
				print("TRY %d %s screened out" % [attempt, shape])
			continue
		# This shape in every home, turned by tr. [] when it covers too little
		# somewhere: the cheap question first, most tries fail on it (a third
		# of a millisecond against the 15 ms of walking the ways).
		var lay := func(tr: float, least: float, which: Array) -> Array:
			var all: Array = []
			for hset in which:
				var sq := RandomNumberGenerator.new()
				sq.seed = aseed
				var hl := _lay_lane(sq, shape, kind, R, lo, (hset.gates as Array).map(func(v): return (v as Vector3) * R), hubs, gclear, mg, aseed, tr, grow)
				hl.append_array(_home_plug(R, lo, float(hset.get("lo", hz / R)) * R, arr0, op0, kind, shape, aseed))
				if _cover_quick(hl, R, io_max * R, 28) < least:
					return []
				all.append(hl)
			return all
		var best_t := INF
		var looked := 0
		var order: Array = range(16)
		var trng := RandomNumberGenerator.new()
		trng.seed = aseed
		for i in range(15, 0, -1):
			var j := trng.randi_range(0, i)
			var tmp: int = order[i]
			order[i] = order[j]
			order[j] = tmp
		for k in order:
			var tr := TAU * float(k) / 16.0
			var laid: Array = lay.call(tr, 0.34 if strict else 0.0, sets.slice(0, 1))
			if laid.is_empty() or g0s.is_empty() or (laid[0] as Array).size() < 3:
				continue
			var l0: Array = laid[0]
			# A short way found in an earlier try that is open here too says
			# enough: this one fails as well, without the walk.
			var at_least := HOME_DETOUR_MIN + 0.05 - _open_way(ways, l0, R)
			if at_least > 0.0 and (strict or at_least >= best_t):
				continue
			var walked: Array = []
			s.features = before + l0
			var d0 := _home_detour(s, g0s, Basis(), hz / R, walked)
			s.features = before
			if d0 < HOME_DETOUR_MIN + 0.05 and not walled:
				_keep_way(ways, walked, d0, R)
			laid.append_array(lay.call(tr, 0.34 if strict else 0.0, sets.slice(1)))
			if laid.size() < sets.size():
				continue
			# Any detour inside [HOME_DETOUR_MIN, 1.5] is fine (the way round
			# may be the long way: vision); nearest the window otherwise.
			var miss := maxf(0.0, HOME_DETOUR_MIN + 0.05 - d0) + maxf(0.0, d0 - 1.4)
			if strict and miss > 0.0:
				continue
			# ... and the same in every home.
			for h in range(1, sets.size()):
				if miss < best_t:
					s.features = before + (laid[h] as Array)
					var dh := _home_detour(s, (sets[h].gates as Array).map(func(v): return (v as Vector3) * R), Basis(), float(sets[h].get("lo", hz / R)))
					miss += maxf(0.0, absf(dh - d0) - HOME_DETOUR_TOL * 0.5 - uneven)
					s.features = before
			if strict and miss > HOME_DETOUR_TOL:
				continue
			if miss < best_t and _routes_clear(l0, g0s, hubs, R, lo):
				s.features = before.duplicate()
				s.features.append_array(l0)
				miss += 0.001 * maxi(0, _home_corners(s, g0s, maxf(hz / R, float(sets[0].io) * 0.6), float(sets[0].get("turn", 0.0)), R / float(sets[0].get("R", R))) - HOME_CORNERS)
				s.features = before
				looked += 1
				if miss < best_t:
					best_t = miss
					turn = tr
				if best_t == 0.0 or looked >= HOME_TURNS_SEEN:
					break   # first good turn (random order) will do
		if strict and best_t == INF:
			continue
		var lanes := {}
		var covs: Array = []
		var dets: Array = []
		var turns := 0
		var apart := 0.0
		var ok := true
		for hset in sets:
			var gates: Array = (hset.gates as Array).map(func(v): return (v as Vector3) * R)
			var sub := RandomNumberGenerator.new()
			sub.seed = aseed
			var lane := _lay_lane(sub, shape, kind, R, lo, gates, hubs, gclear, mg, aseed, turn, grow)
			var hz_h := float(hset.get("lo", hz / R)) * R   # each home's own hazard: its plug and its measure
			lane.append_array(_home_plug(R, lo, hz_h, arr0, op0, kind, shape, aseed))
			if lane.size() < 3 or gates.is_empty() or not _routes_clear_at(lane, gates, hubs, R, lo, float(hset.get("R", R))):
				ok = false
				break
			s.features = before.duplicate()
			s.features.append_array(lane)
			covs.append(_cover_quick(lane, R, io_max * R, 28))
			dets.append(_home_detour(s, gates, Basis(), hz_h / R))
			var turns_before := turns
			turns = maxi(turns, _home_corners(s, gates, maxf(hz_h / R, float(hset.io) * 0.6), float(hset.get("turn", 0.0)), R / float(hset.get("R", R))))
			if turns > HOME_CORNERS and turns < 98 and not dets.is_empty() and float(dets[-1]) < 1.6:
				var wlo := maxf(hz_h / R, float(hset.io) * 0.6)
				var trim := _home_straighten(s, lane, gates, wlo, R / float(hset.get("R", R)))
				if trim != lane:
					s.features = before.duplicate()
					s.features.append_array(trim)
					var d2 := _home_detour(s, gates, Basis(), hz_h / R)
					var t2 := _home_corners(s, gates, wlo, float(hset.get("turn", 0.0)), R / float(hset.get("R", R)))
					if OS.has_environment("REGION_DEBUG2"):
						print("TRIM %s turns %d to %d, detour %.2f to %.2f" % [str(hset.name), turns, t2, dets[-1], d2])
					if d2 >= HOME_DETOUR_MIN and t2 < 98:
						lane = trim
						dets[-1] = d2
						covs[-1] = _cover_quick(lane, R, io_max * R, 28)
						turns = maxi(turns_before, t2)
			lanes[str(hset.name)] = lane
		s.features = before
		if not ok:
			continue
		var cmin: float = covs.min()
		var dmin: float = dets.min()
		var dmax: float = dets.max()
		# Score: fairness first (the fill can raise cover later, never fix a
		# detour), then the cost of the approach, then cover.
		var score := 0.0
		score -= maxf(0.0, (dmax - dmin) - maxf(HOME_DETOUR_TOL, uneven + 0.001)) * 10.0
		score -= maxf(0.0, HOME_DETOUR_MIN - dmin) * 4.0
		score -= maxf(0.0, dmax - 1.5) * 4.0
		score -= maxf(0.0, 0.34 - cmin)   # each home's own fill tops up the rest
		if OS.has_environment("REGION_DEBUG2"):
			print("TRY %d %s quick %s det %s score %.3f" % [attempt, shape, str(covs.map(func(c): return snappedf(c, 0.01))), str(dets.map(func(d): return snappedf(d, 0.01))), score])
		if score >= 0.0:
			# Passed on the quick measure: now the real one (drawn shapes, the
			# gen check's grid) for every home; the fill can add only a little.
			var sw := _home_swell(s, sets, lanes, dets, hubs, R, lo, io_max, hz, gclear)
			var swollen: bool = sw[0] != lanes
			lanes = sw[0]
			dets = sw[1]
			cmin = INF
			for hset in sets:
				s.features = before + (lanes[str(hset.name)] as Array)
				cmin = minf(cmin, region_coverage(s, 48, io_max))
			if swollen and cmin >= LANE_MIN + 0.01:
				turns = 0
				for hset in sets:
					s.features = before + (lanes[str(hset.name)] as Array)
					turns = maxi(turns, _home_corners(s, (hset.gates as Array).map(func(v): return (v as Vector3) * R), maxf(float(hset.get("lo", hz / R)), float(hset.io) * 0.6), float(hset.get("turn", 0.0)), R / float(hset.get("R", R))))
			s.features = before
			score -= maxf(0.0, LANE_MIN + 0.01 - cmin)
			if OS.has_environment("REGION_DEBUG2"):
				print("REAL %d cover %.3f turns %d" % [attempt, cmin, turns])
			# A winding way only loses against another region that passes.
			if score >= 0.0:
				passed += 1
				score = -1.0 if turns >= 98 else maxf(-0.005, -0.0005 * maxi(0, turns - HOME_CORNERS))
				apart = _ways_apart(s, sets, lanes, before, hz)
				if apart > HOME_WAYS_APART:
					score -= 0.02
		if score > best_score + 0.005:
			better = attempt
		if score > best_score:
			best_score = score
			best = {"lanes": lanes, "info": {"kind": kind, "shape": shape, "cover": cmin, "try": attempt, "detours": dets, "turns": turns, "apart": apart, "lo": lo / R}}
		if passed > 0:
			since += 1
		elif attempt - better > (HOME_DRY if strict else HOME_DRY / 2):
			break   # every try ends as the ones before
		# 8 turns and more fail the check: look on longer than for a mere 6 or 7
		# (then _home_region rolls the whole region again).
		if score >= 0.0 or since > HOME_CORNER_TRIES * (1 if int(best.info.turns) <= HOME_CORNERS + 2 else 3):
			break
	if best.is_empty():
		return {"lanes": {}, "info": {}}
	# Last resort for crowded homes.
	if passed == 0:
		var sw := _home_swell(s, sets, best.lanes, best.info.detours, hubs, R, lo, io_max, hz, gclear)
		best.lanes = sw[0]
		best.info.detours = sw[1]
		best.info.turns = 0
		for hset in sets:
			s.features = before + (best.lanes[str(hset.name)] as Array)
			best.info.turns = maxi(best.info.turns, _home_corners(s, (hset.gates as Array).map(func(v): return (v as Vector3) * R), maxf(float(hset.get("lo", hz / R)), float(hset.io) * 0.6), float(hset.get("turn", 0.0)), R / float(hset.get("R", R))))
		s.features = before
	# The real cover of the pick (the re-roll above compares it).
	var creal := INF
	for hset in sets:
		s.features = before.duplicate()
		s.features.append_array(best.lanes[str(hset.name)])
		creal = minf(creal, region_coverage(s, 48, io_max))
	s.features = before
	best.info.cover = creal
	# Store in system radii: homes differ in size.
	var out := {}
	for nm in best.lanes:
		out[nm] = (best.lanes[nm] as Array).map(func(c): return {"kind": c.kind, "radius": float(c.radius) / R, "pos": (c.pos as Vector3) / R, "shape": c.shape, "lobe_seed": c.lobe_seed, "plug": c.get("plug", false)})
	return {"lanes": out, "info": best.info}


## Swells every home's clouds by the same share until they cover enough,
## while every route stays clear and the detours stay equal: [lanes, detours].
static func _home_swell(s: Dictionary, sets: Array, lanes: Dictionary, dets: Array, hubs: Array, R: float, lo: float, io_max: float, hz: float, gclear: float) -> Array:
	var before: Array = s.features
	for step in 5:
		var cm := INF
		for hset in sets:
			s.features = before + (lanes[str(hset.name)] as Array)
			cm = minf(cm, region_coverage(s, 48, io_max))
		s.features = before
		if cm >= LANE_COVER - 0.02:
			break
		var grown := {}
		var dets2: Array = []
		for hset in sets:
			var gates: Array = (hset.gates as Array).map(func(v): return (v as Vector3) * R)
			var gl: Array = (lanes[str(hset.name)] as Array).map(func(c):
				var c2: Dictionary = c.duplicate()
				var room := INF   # arrivals stay clear
				for g in gates:
					room = minf(room, Vector2(c.pos.x - g.x, c.pos.z - g.z).length() - gclear)
				c2.radius = maxf(float(c.radius), minf(float(c.radius) * 1.07, room))
				return c2)
			if not _routes_clear_at(gl, gates, hubs, R, lo, float(hset.get("R", R))):
				return [lanes, dets]
			s.features = before + gl
			dets2.append(_home_detour(s, gates, Basis(), float(hset.get("lo", hz / R))))
			s.features = before
			grown[str(hset.name)] = gl
		if dets2.max() - dets2.min() > maxf(HOME_DETOUR_TOL, minf(HOME_UNEVEN, dets.max() - dets.min() + 0.001)) or dets2.min() < HOME_DETOUR_MIN or dets2.max() > 1.5:
			break
		lanes = grown
		dets = dets2
	return [lanes, dets]


## Homes: a dust collar round the star, from its real hazard out to the
## region's inner edge, so the region's cost is not dodged by cutting past
## a small star (every home has the middle closed at the same radius, by
## real clouds: drawn = measured, vision). Empty if the hazard already
## reaches the region's edge.
static func _home_plug(R: float, lo: float, hz: float, _arr: Vector3, _op: Vector3, kind: String, shape: String, aseed: int) -> Array:
	if lo - hz < R * 0.04:
		return []
	var cr := (lo + hz) * 0.5
	var pr := minf((lo - hz) * 0.5 * 1.4, (cr - hz * 1.02) / 0.9)
	pr = maxf(pr, R * 0.03)
	# Lobes reach ~0.9 r: space the clouds so their edges overlap.
	var n := maxi(3, ceili(TAU * cr / (pr * 0.9)))
	var out: Array = []
	var a0 := float(hash([aseed, "collar"]) % 1000) / 1000.0 * TAU
	for k in n:
		var a := a0 + TAU * float(k) / float(n)
		out.append({"kind": kind, "radius": pr, "pos": Vector3(cos(a), 0.0, sin(a)) * cr, "region": "lane", "shape": shape, "lobe_seed": hash([aseed, "plug", k]) % 1000000007, "plug": true})
	return out


## Fill types: clouds on a jittered hex grid over the play disc, each shrunk
## (or dropped) so it keeps clear of the tunnels: straight from every gate to
## the middle, gate to exchange and exchange to the middle, so every straight
## cruise line the map promises stays open and the tunnels read as the gaps.
## Shell types: the star's shed shell as a band of standing clouds round the
## core (exchange inside, gates outside), crossed only through a few gaps set
## away from the gates' own bearings (vision: a shell matters only if what
## players want lies on both sides; the gaps make going in a choice of route).
const SHELL_TYPES := {"planetary_nebula": "nebula_emission", "wolf_rayet": "dust", "cataclysmic": "nebula_ion", "red_giant": "dust", "blue_giant": "nebula_emission"}
## Giants (vision 19 Dec, option B): heat band out to this share of the
## system radius; it counts as region cover, and the shell (shed dust arcs)
## stands outside it with the exchange outside the shell.
const GIANT_HEAT := {"red_giant": 0.45, "tzo": 0.56}
## Giant bodies (vision 20 Dec "giants do not look giant"): the star's own
## radius as a share of the system radius (any sun is ~0.07 R). Kept well
## inside the heat/radiation zone so that zone still has depth.
const GIANT_BODY := {"red_giant": 0.22, "tzo": 0.18, "blue_giant": 0.15}
## Blue giant (option B): its radiation zone (shields drain, then crew) out
## to this share of the radius is the dominant region; emission rim outside.
const GIANT_RAD := {"blue_giant": 0.42}
## A strange star's wind rots what no shield covers out to this share of the
## radius. The gates stand at 0.9: who arrives has time to read and turn back
## (vision, 24 Dec), and the clear way goes round it.
const STRANGE_WIND_R := 0.55


## Radius of the strange wind, 0 if none (or a star turned by a seed: everywhere).
static func strange_wind(s: Dictionary) -> float:
	return radius_of(s) * STRANGE_WIND_R if str(s.get("type", "")) == "strange" else 0.0


static func is_giant(t: String) -> bool:
	return GIANT_HEAT.has(t) or GIANT_RAD.has(t)


## The giant's own central zone radius (heat or radiation), 0 if none.
static func giant_zone(s: Dictionary) -> float:
	var t := str(s.get("type", ""))
	if not s.get("homes", []).is_empty():
		return 0.0   # a home keeps its plain star (fair homes)
	if GIANT_RAD.has(t):
		return radius_of(s) * float(GIANT_RAD[t])
	if GIANT_HEAT.has(t):
		return float(star_of(s).heat)
	return 0.0
const SHELL_MAX := 11        # volumes (vision's fill cap)
const SHELL_PLUGS := 2       # of them kept for closing leaks in the wall
const SHELL_GAP := 0.06      # gap half-width, system radii
const SHELL_GAP_OFF := 0.6   # gaps at least this far (radians) from any gate's bearing
const SHELL_COVER_MIN := 0.40   # same as the gen check (vision: 40-60% where play happens)
const SHELL_TRIES := 12

static func _shell_type_region(s: Dictionary, gates: Array, hubs: Array, reach: float, rng: RandomNumberGenerator) -> void:
	var feats0: Array = s.features.duplicate()
	var best_score := -1.0
	var best_state: Array = []
	for t in SHELL_TRIES:
		s.features = feats0.duplicate()
		if DISC_TYPES.has(s.type):
			_disc_try(s, gates, hubs.duplicate(), reach, rng)
		else:
			_shell_try(s, gates, hubs.duplicate(), reach, rng)
		var sc := shell_score(s)
		if OS.has_environment("FILL_DEBUG"):
			print("SHELLTRY %s try %d score %.2f cover %.2f clouds %d band %s gaps %s seed %d" % [s.name, t, sc, float(s.lane.cover), int(s.lane.clouds), str(s.lane.band), str(s.lane.gaps.map(func(a): return int(rad_to_deg(a)))), s.get("seed", -1)])
		if sc > best_score:
			best_score = sc
			best_state = [s.features, s.lane, s.get("fill_tunnels", []), s.get("fill_hub", Vector3.ZERO), s.get("station", null)]
		if sc >= 1.0:
			break
	s.features = best_state[0]
	s["lane"] = best_state[1]
	s["fill_tunnels"] = best_state[2]
	s["fill_hub"] = best_state[3]
	if best_state[4] != null:
		s["station"] = best_state[4]
	# A giant's shell is the dust it shed (vision: one thing, one word: DUST
	# CLOUD on map, label and plate), never the Wolf-Rayet wind look.
	if is_giant(str(s.type)):
		for f in s.features:
			if f.get("shell", false):
				f["shed"] = true


## 1.0 or more when the shell does its job: every gate reaches the inside
## (exchange) by a clear way, that way is a real detour (>= 1.2x the line
## through cloud) for at least one gate, and the band covers enough.
static func shell_score(s: Dictionary) -> float:
	var R := radius_of(s)
	var lo := star_reach(s) / R
	var hub: Vector3 = s.get("fill_hub", Vector3.ZERO)
	var best := 0.0
	for to in s.jumps:
		var gp: Vector3 = s.jumps[to]
		var a: Vector3 = gp - gp.normalized() * ARRIVE_IN
		var w := route_len(s, a, hub, true, lo, 0.012 * R)
		if w == INF:
			return 0.0
		var wo := route_len(s, a, hub, false, lo, 0.012 * R)
		if wo > 0.0:
			best = maxf(best, w / wo)
	var cov: float = float(s.lane.cover)
	if not is_giant(str(s.type)) and shell_leak(s) != Vector3.INF:
		return minf(0.5, minf(best / 1.2, cov / SHELL_COVER_MIN))   # the wall leaks off the gaps
	# A giant's shed shell is broken (vision's table): breaks are real, drawn
	# at true size; it still makes every gate's way in a detour.
	return minf(best / 1.2, cov / SHELL_COVER_MIN)


## Shell wall thickness: along every bearing outside the gaps, the share of
## the band (lo..hi) that is inside cloud. Returns [lowest share, bearing deg].
## A wall thinner than this lets a pilot slip through in a breath (vision:
## the map must show exactly the real gaps, and a thin wall is a gap).
static func shell_thickness(s: Dictionary) -> Array:
	var R := radius_of(s)
	var lo: float = float(s.lane.band[0]) * R
	var hi: float = float(s.lane.band[1]) * R
	var lane: Array = s.features.filter(func(f): return CloudShape.is_cloud(f) and str(f.get("region", "")) == "lane")
	var worst := 1.0
	var worst_d := 0
	for d in range(0, 360, 3):
		var a := deg_to_rad(float(d))
		var in_gap := false
		for ga in s.lane.gaps:
			if absf(wrapf(a - float(ga), -PI, PI)) * (lo + hi) * 0.5 < R * (SHELL_GAP + 0.03):
				in_gap = true
		if in_gap:
			continue
		var n := 0
		var hit := 0
		var rr := lo
		while rr <= hi:
			var p := Vector3(cos(a), 0.0, sin(a)) * rr
			n += 1
			for f in lane:
				if Vector2(p.x - f.pos.x, p.z - f.pos.z).length() > float(f.radius):
					continue
				var q := p
				q.y = (f.pos as Vector3).y
				if CloudShape.inside(f, q - (f.pos as Vector3)):
					hit += 1
					break
			rr += R * 0.01
		var sh := float(hit) / maxf(n, 1)
		if sh < worst:
			worst = sh
			worst_d = d
	return [worst, worst_d]


## A way through the wall that is not one of the laid gaps: flood the plane
## at SHELL_LEAK_N cells (the map draws the same cells) with cloud and the
## gap corridors shut; returns the leak's cell nearest the band's middle, or
## Vector3.INF when the wall holds.
const SHELL_LEAK_N := 160
static func shell_leak(s: Dictionary) -> Vector3:
	var R := radius_of(s)
	var lo: float = float(s.lane.band[0]) * R
	var hi: float = float(s.lane.band[1]) * R
	if str(s.lane.get("shape", "")) == "disc":
		# Disc: the outer ring must hold from outside to the ring lane, the
		# inner ring from the ring lane to the middle.
		var rl: float = float(s.lane.ring) * R
		var w: float = float(s.lane.ring_w) * R
		var a := _leak(s, hi * 1.02, INF, rl, (hi + rl) * 0.5)
		if a != Vector3.INF or str(s.lane.get("kind", "")) in ["burn", "rock"]:
			return a   # a feeding hole has no inner wall
		return _leak(s, rl - w * 0.3, rl + w * 0.3, lo * 0.98, (lo + rl) * 0.5)
	return _leak(s, hi * 1.02, INF, lo * 0.98, (lo + hi) * 0.5)


## Flood from free cells with start_lo < rho < start_hi to rho < to_r, with
## cloud and the gap corridors shut; the leak's cell nearest mid, or INF.
static func _leak(s: Dictionary, start_lo: float, start_hi: float, to_r: float, mid: float) -> Vector3:
	var R := radius_of(s)
	var N := SHELL_LEAK_N
	var cell := 2.0 * R / float(N)
	var lo: float = float(s.lane.band[0]) * R
	var hi: float = float(s.lane.band[1]) * R
	var gsegs: Array = s.lane.get("gap_segs", [])
	var lane: Array = s.features.filter(func(f): return CloudShape.is_cloud(f) and str(f.get("region", "")) == "lane")
	var free := PackedByteArray()
	free.resize(N * N)
	for iz in N:
		for ix in N:
			var p := Vector3((float(ix) + 0.5) * cell - R, 0.0, (float(iz) + 0.5) * cell - R)
			var rho := Vector2(p.x, p.z).length()
			var fr := 1 if rho < R else 0
			if fr == 1 and not gsegs.is_empty():
				for sg in gsegs:
					if _seg_dist(sg[0], sg[1], p) < R * (SHELL_GAP + 0.02):
						fr = 0
			elif fr == 1 and rho > lo * 0.9 and rho < hi * 1.1:
				for ga in s.lane.gaps:
					var u := Vector3(cos(float(ga)), 0.0, sin(float(ga)))
					if p.dot(u) > 0.0 and absf(p.dot(Vector3(-u.z, 0.0, u.x))) < R * (SHELL_GAP + 0.02):
						fr = 0
			free[iz * N + ix] = fr
	# Clouds stamp their cells (cloud by cloud, lobes fetched once: the same
	# test as CloudShape.inside at the cloud's own height).
	for f in lane:
		var fp: Vector3 = f.pos
		var fr2: float = float(f.radius)
		var lbs: Array = CloudShape.lobes(f)
		var x0 := clampi(int((fp.x - fr2 + R) / cell), 0, N - 1)
		var x1 := clampi(int((fp.x + fr2 + R) / cell), 0, N - 1)
		var z0 := clampi(int((fp.z - fr2 + R) / cell), 0, N - 1)
		var z1 := clampi(int((fp.z + fr2 + R) / cell), 0, N - 1)
		for iz in range(z0, z1 + 1):
			for ix in range(x0, x1 + 1):
				var i := iz * N + ix
				if free[i] == 0:
					continue
				var rel := Vector3((float(ix) + 0.5) * cell - R - fp.x, 0.0, (float(iz) + 0.5) * cell - R - fp.z)
				if rel.length() > fr2:
					continue
				for l in lbs:
					if ((l.inv as Basis) * (rel - (l.c as Vector3))).length() < CloudShape.SOFT:
						free[i] = 0
						break
	for f in s.features:
		if BeltField.is_wall(f):
			_stamp_belt(f, free, N, cell, R, 0.0)
	# BFS from every free cell outside the band.
	var prev := PackedInt32Array()
	prev.resize(N * N)
	prev.fill(-2)
	var queue := PackedInt32Array()
	for i in N * N:
		if free[i] == 1:
			var px := (float(i % N) + 0.5) * cell - R
			var pz := (float(i / N) + 0.5) * cell - R
			var r0 := sqrt(px * px + pz * pz)
			if r0 > start_lo and r0 < start_hi:
				prev[i] = -1
				queue.append(i)
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		var cx := c % N
		var cz := c / N
		var px := (float(cx) + 0.5) * cell - R
		var pz := (float(cz) + 0.5) * cell - R
		if sqrt(px * px + pz * pz) < to_r and prev[c] != -1:
			# Walk back to the cell nearest the band's middle.
			var best := Vector3.INF
			var bd := INF
			var k := c
			while k >= 0:
				var qx := (float(k % N) + 0.5) * cell - R
				var qz := (float(k / N) + 0.5) * cell - R
				var dd := absf(sqrt(qx * qx + qz * qz) - mid)
				if dd < bd:
					bd = dd
					best = Vector3(qx, 0.0, qz)
				k = prev[k]
			return best
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cx + d.x
			var nz: int = cz + d.y
			if nx < 0 or nz < 0 or nx >= N or nz >= N:
				continue
			var j := nz * N + nx
			if free[j] == 1 and prev[j] == -2:
				prev[j] = c
				queue.append(j)
	return Vector3.INF


## One shell segment: an "arc" form turned so its chain runs along the
## shell's tangent at its bearing (CloudShape yaw: local x -> tangent).
static func _shell_cloud(kind: String, r: float, q: Vector3, ls: int) -> Dictionary:
	var a := atan2(q.z, q.x)
	return {"kind": kind, "radius": r, "pos": q, "region": "lane", "shape": "fill", "lobe_seed": ls, "shell": true, "form": "arc", "yaw": -(a + PI * 0.5)}


static func _shell_try(s: Dictionary, gates: Array, hubs: Array, reach: float, rng: RandomNumberGenerator) -> void:
	var R := radius_of(s)
	var kind: String = SHELL_TYPES[s.type]
	var st: Vector3 = s.get("station", Vector3.ZERO)
	var st_r := Vector2(st.x, st.z).length()
	var gate_r := INF
	for g in gates:
		gate_r = minf(gate_r, Vector2(g.x, g.z).length())
	var giant := is_giant(s.type)
	var lo_b := maxf(maxf(reach * 1.15 + 3000.0, st_r + 2500.0 + R * 0.04), R * (rng.randf_range(0.32, 0.38) if gates.size() <= 2 else rng.randf_range(0.29, 0.34)))
	var hi_b := gate_r - (ARRIVE_IN + ARRIVE_CLEAR + 400.0) - R * 0.04
	if giant:
		# The shell hugs the heat band; the exchange lives outside the shell.
		lo_b = reach * 1.06 + 2000.0
	var W := R * SHELL_GAP
	# Gaps: 2 (3 with 3+ gates), each well off every gate's bearing.
	var n_gap := 2 if gates.size() <= 2 else 3
	var gaps: Array = []
	for tries in 200:
		if gaps.size() >= n_gap:
			break
		var a := rng.randf_range(0.0, TAU)
		var ok := true
		for g in gates:
			if absf(wrapf(a - atan2(g.z, g.x), -PI, PI)) < SHELL_GAP_OFF:
				ok = false
		for b in gaps:
			if absf(wrapf(a - b, -PI, PI)) < TAU / float(n_gap) * 0.6:
				ok = false
		if ok:
			gaps.append(a)
	var segs: Array = []
	for a in gaps:
		var u := Vector3(cos(a), 0.0, sin(a))
		segs.append([u * (lo_b - R * 0.08), u * (hi_b + R * 0.08)])
	var hub: Vector3 = st if (s.has("station") and not giant) else Vector3(cos(gaps[0]), 0, sin(gaps[0])) * (lo_b * 0.7 if not giant else reach * 0.97)
	if giant and s.has("station"):
		# Exchange outside the shell, between it and the gates, off every
		# gate and gap bearing.
		var best_a := 0.0
		var best_off := -1.0
		for k in 72:
			var a := TAU * k / 72.0
			var off := INF
			for b in gaps:
				off = minf(off, absf(wrapf(a - b, -PI, PI)))
			for g in gates:
				off = minf(off, absf(wrapf(a - atan2(g.z, g.x), -PI, PI)))
			if off > best_off:
				best_off = off
				best_a = a
		var nst := Vector3(cos(best_a), 0, sin(best_a)) * (hi_b + (gate_r - hi_b) * 0.35)
		for hi_i in hubs.size():
			if (hubs[hi_i] as Vector3).distance_to(st) < 1.0:
				hubs[hi_i] = nst
		s["station"] = nst
		s.erase("station_planet")
	s["fill_tunnels"] = segs.map(func(sg): return [sg[0], sg[1]])
	s["fill_hub"] = hub
	# Greedy cover of the band, clouds fitted by their drawn lobes clear of
	# the gaps, of hubs/gates as whole discs, and inside the band's edges.
	var mid := (lo_b + hi_b) * 0.5
	var half := (hi_b - lo_b) * 0.5
	var G := 40
	var cell := R * 2.0 / float(G)
	var want := PackedByteArray()
	want.resize(G * G)
	for iz in G:
		for ix in G:
			var px := (float(ix) + 0.5) * cell - R
			var pz := (float(iz) + 0.5) * cell - R
			var rho0 := sqrt(px * px + pz * pz)
			want[iz * G + ix] = 1 if (rho0 > lo_b and rho0 < hi_b) else 0
	var cands: Array = []
	for k in 600:
		var a := rng.randf_range(0.0, TAU)
		var rho := mid + rng.randf_range(-0.6, 0.6) * half
		var q := Vector3(cos(a) * rho, 0.0, sin(a) * rho)
		var room := INF
		for sg in segs:
			room = minf(room, _seg_dist(sg[0], sg[1], q) - W)
		var room_o := INF
		for h in hubs:
			room_o = minf(room_o, Vector2(q.x - h.x, q.z - h.z).length() - 2500.0)
		for g in gates:
			room_o = minf(room_o, Vector2(q.x - g.x, q.z - g.z).length() - (ARRIVE_IN + ARRIVE_CLEAR + 400.0))
		room_o = minf(room_o, minf(rho - (reach * 1.15 + 3000.0), R - rho))
		var r := minf(half * rng.randf_range(1.15, 1.45), minf(room / 0.45, room_o / 0.9))
		var ls := hash([rng.seed, "shell", k]) % 1000000007
		var okc := false
		while r >= R * 0.06:
			if room >= r * 0.9 or _fill_clear_of(_shell_cloud(kind, r, q, ls), segs, W):
				okc = true
				break
			r *= 0.88
		if okc:
			cands.append([q, r, ls])
	var lane: Array = []
	for n in SHELL_MAX - SHELL_PLUGS:
		var best_g := 0
		var best_c: Array = []
		for c in cands:
			var q: Vector3 = c[0]
			var rr: float = float(c[1]) * 0.8
			var gain := 0
			var x0 := clampi(int((q.x - rr + R) / cell), 0, G - 1)
			var x1 := clampi(int((q.x + rr + R) / cell), 0, G - 1)
			var z0 := clampi(int((q.z - rr + R) / cell), 0, G - 1)
			var z1 := clampi(int((q.z + rr + R) / cell), 0, G - 1)
			for iz in range(z0, z1 + 1):
				var dz := (float(iz) + 0.5) * cell - R - q.z
				for ix in range(x0, x1 + 1):
					var dx := (float(ix) + 0.5) * cell - R - q.x
					if dx * dx + dz * dz < rr * rr:
						gain += want[iz * G + ix]
			if gain > best_g:
				best_g = gain
				best_c = c
		if best_g < 4:
			break
		var q2: Vector3 = best_c[0]
		var rr2: float = float(best_c[1]) * 0.8
		for iz in G:
			for ix in G:
				var dx := (float(ix) + 0.5) * cell - R - q2.x
				var dz := (float(iz) + 0.5) * cell - R - q2.z
				if dx * dx + dz * dz < rr2 * rr2:
					want[iz * G + ix] = 0
		q2.y = rng.randf_range(-0.05, 0.05) * float(best_c[1])
		lane.append(_shell_cloud(kind, best_c[1], q2, best_c[2]))
	var keep: Array = []
	for f in s.features:
		var swallowed := false
		if CloudShape.is_cloud(f) and f.has("pos") and str(f.kind) != "ion_storm":
			# The shell owns its band (vision: a stray cloud beside a gap
			# would plug or widen a way in): any other static cloud reaching
			# into the band goes.
			var frho := Vector2(f.pos.x, f.pos.z).length()
			if not f.has("orbit") and not f.has("motion") and frho + float(f.radius) > lo_b and frho - float(f.radius) < hi_b:
				swallowed = true
			for c in lane:
				if (f.pos as Vector3).distance_to(c.pos) < float(c.radius):
					swallowed = true
					break
		if not swallowed:
			keep.append(f)
	s.features = keep
	s.features.append_array(lane)
	s["lane"] = {"kind": kind, "shape": "shell", "band": [lo_b / R, hi_b / R], "gaps": gaps}
	# Close leaks: a way through the wall that is not a laid gap gets a plug.
	var pl := 0
	while lane.size() < SHELL_MAX:
		var lk := shell_leak(s)
		if lk == Vector3.INF:
			break
		var room := INF
		for sg in segs:
			room = minf(room, _seg_dist(sg[0], sg[1], lk) - W)
		var room_o := INF
		for h in hubs:
			room_o = minf(room_o, Vector2(lk.x - h.x, lk.z - h.z).length() - 2500.0)
		for g in gates:
			room_o = minf(room_o, Vector2(lk.x - g.x, lk.z - g.z).length() - (ARRIVE_IN + ARRIVE_CLEAR + 400.0))
		var r := minf(half * 0.8, minf(room / 0.45, room_o / 0.9))
		var ls := hash([rng.seed, "shellplug", pl]) % 1000000007
		while r >= R * 0.04:
			if room >= r * 0.9 or _fill_clear_of(_shell_cloud(kind, r, lk, ls), segs, W):
				break
			r *= 0.88
		if r < R * 0.04:
			break
		var plug := _shell_cloud(kind, r, lk, ls)
		lane.append(plug)
		s.features.append(plug)
		pl += 1
	s["lane"] = {"kind": kind, "shape": "shell", "cloud_r": half, "cover": region_coverage(s, 48), "clouds": lane.size(), "band": [snappedf(lo_b / R, 0.01), snappedf(hi_b / R, 0.01)], "gaps": gaps}


## Disc types (vision group "disc"): a young star's disc as rings, as in
## HL Tauri. Middle: a thick dust disc round the star with two gaps. Outside
## it a clear ring lane (a planet's gap) where the exchange sits. Outside the
## lane a rock belt (solid: cruise drops, boulders) opened only where the
## disc's gaps are laid, off the gates' bearings. Gate to gate the short way
## crosses the disc; in, out and across are routes through openings.
## Disc group ore (vision 19 Dec): ore inside the burn is the richer kind
## (the hull price buys something), and every system keeps at least one
## field that costs time only (in a rock ring or the clear lane, never in
## burn or a giant's zone). Returns how many pockets cost time only.
const BURN_ORE_MULT := 1.6
static func pocket_hurts(s: Dictionary, pos: Vector3) -> bool:
	var rho := Vector2(pos.x, pos.z).length()
	if rho < giant_zone(s):
		return true
	for f in s.features:
		if f.get("burn", false) and rho > float(f.inner) and rho < float(f.radius) and BeltField.arc_k(f, pos) > 0.0:
			return true
	return false
static func _group_ore(s: Dictionary) -> int:
	var safe: Array = []
	for pk in s.pockets.size():
		var p: Dictionary = s.pockets[pk]
		if not pocket_hurts(s, p.pos):
			safe.append(pk)
			continue
		var burn := false
		for f in s.features:
			if f.get("burn", false):
				burn = true
		if burn and not p.get("rich", false):
			p.rich = true
			for rk in s.rocks:
				if int(rk[5]) == pk:
					rk[3] = float(rk[3]) * BURN_ORE_MULT
	if safe.is_empty() and not s.pockets.is_empty():
		# Move the first pocket to a time-only spot: the ring lane (disc) or
		# just outside the giant's zone, on its own bearing.
		var p0: Dictionary = s.pockets[0]
		var R := radius_of(s)
		var to_r: float = float(s.lane.ring) * R if s.has("lane") and s.lane.has("ring") else giant_zone(s) * 1.12 + 2000.0
		var b := atan2((p0.pos as Vector3).z, (p0.pos as Vector3).x)
		var np := Vector3(cos(b) * to_r, (p0.pos as Vector3).y, sin(b) * to_r)
		var d: Vector3 = np - (p0.pos as Vector3)
		p0.pos = np
		for rk in s.rocks:
			if int(rk[5]) == 0:
				rk[0] = (rk[0] as Vector3) + d
		safe.append(0)
	return safe.size()


## Two suns with a disc of gas each (WindArm.make_twin). The second sun stands
## where the most of the straight ways between gates run through one of the two
## discs, as near as may be to the middle between the two gates farthest apart,
## and well clear of every gate. The long arm closes the far side.
const TWIN_TLDR := "Two suns in gas discs, an opening between"
const TWIN_DESC := "Two suns far apart, each in a wide disc of gas, and an opening between them. The gas slows your cruise and lets nobody see past 600 m, but harms nothing: go straight and it takes two to three times as long as by the opening. The first sun's disc winds in two long arms and holds the Ferrite; the second one's lies in broken rings and holds the Volatiles. An Exchange, if there is one, stands in the opening."
const TWIN_SUN := 2600.0       # m, its radius: a third of the first
const TWIN_CLEAR := 0.05       # system radii between a gate and gas
static func _make_twin(s: Dictionary) -> void:
	var R := radius_of(s)
	var rng := _srng(s, "twin")
	var gates: Array = s.jumps.values().map(func(g): return Vector2(g.x, g.z) / R)
	if gates.is_empty():
		return
	if gates.size() == 1:
		gates.append(-gates[0])
	var far := [gates[0], gates[1]]
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			if (gates[i] as Vector2).distance_to(gates[j]) > (far[0] as Vector2).distance_to(far[1]):
				far = [gates[i], gates[j]]
	var mid: Vector2 = (far[0] as Vector2).normalized() + (far[1] as Vector2).normalized()
	if mid.length() < 0.35:   # they face each other: either side of the line will do
		mid = ((far[1] as Vector2) - far[0]).orthogonal() * (1.0 if rng.randf() < 0.5 else -1.0)
	var out2: float = WindArm.TWIN_2[1]
	var at := Vector2.ZERO
	var most := -INF
	for k in 90:
		var c := Vector2.from_angle(TAU * k / 90.0) * WindArm.TWIN_AT
		if gates.any(func(g): return c.distance_to(g) < out2 + TWIN_CLEAR):
			continue
		var score := -absf(c.angle_to(mid)) * 0.12
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				var in_gas := 0
				for q in 40:
					var p: Vector2 = (gates[i] as Vector2).lerp(gates[j], (q + 0.5) / 40.0)
					in_gas += int(p.length() < WindArm.TWIN_OUT or p.distance_to(c) < out2)
				score += minf(in_gas / 40.0, 0.3)
		if score > most:
			most = score
			at = c
	if most == -INF:
		return
	# The arm: opposite the partner, as far out as the gates let it.
	var arm := {}
	var second := Vector3(at.x, 0.0, at.y) * R
	for end: float in [1.02, 0.85, 0.7, 0.55]:
		for k in 13:
			var from := (-at).angle() + PI * WindArm.TWIN_WIND + (k + 1) / 2 * (0.12 if k % 2 == 0 else -0.12)
			var f := WindArm.make_twin(s, second, from, end)
			var ok := gates.all(func(g): return range(8).all(func(q): return WindArm.at(f.arm, Vector3(g.x, 0.0, g.y) * R + Vector3.RIGHT.rotated(Vector3.UP, TAU * q / 8.0) * R * TWIN_CLEAR, 0.0) <= 0.0))
			# (it leaves the second disc and the street alone by itself: it lies opposite)
			if ok:
				arm = f
				break
		if not arm.is_empty():
			break
	if arm.is_empty():
		arm = WindArm.make_twin(s, second, (-at).angle() + 0.3, WindArm.TWIN_OUT)
	s["twin"] = second
	s["turns"] = true
	s.features.append(arm)
	s["_hold"] = [[Vector3.ZERO, R * WindArm.TWIN_OUT + 600.0], [second, R * out2 + 600.0]]
	for k in range(-5, 6):   # the street
		s._hold.append([second.normalized().rotated(Vector3.UP, k * 0.2) * R * (WindArm.TWIN_OUT + WindArm.TWIN_AT - out2) * 0.5, R * 0.06])


## Ferrite lies in the first sun's disc, Volatiles in the second's.
static func _twin_ore(s: Dictionary) -> void:
	var rng := _srng(s, "twin ore")
	var R := radius_of(s)
	for n in s.pockets.size():
		var second: bool = str(s.pockets[n].material) == "volatiles"
		for t in 60:
			var band: Array = WindArm.TWIN_2 if second else [WindArm.TWIN_IN, WindArm.TWIN_OUT]
			var rho := sqrt(lerpf(pow(float(band[0]) + 0.02, 2.0), pow(float(band[1]) - 0.015, 2.0), rng.randf())) * R
			var to := (s.twin as Vector3 if second else Vector3.ZERO) + Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * rho + Vector3.UP * rng.randf_range(-400.0, 400.0)
			if is_free(s, to, 900.0) and range(s.pockets.size()).all(func(m): return m == n or to.distance_to(s.pockets[m].pos) > 2200.0):
				_move_pocket(s, n, to - (s.pockets[n].pos as Vector3))
				break
	for g in s.gas:
		for t in 40:
			var to: Vector3 = s.twin + Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * R * rng.randf_range(float(WindArm.TWIN_2[0]) + 0.03, float(WindArm.TWIN_2[1]) - 0.03)
			if is_free(s, to, float(g[1]) + 500.0):
				g[0] = to
				break


const DISC_GATE_SEP := deg_to_rad(100.0)
const TANGLE_GATE_SEP := deg_to_rad(25.0)
const PLACED_GATE_SEP := deg_to_rad(12.0)   # two gates placed by hand never stand on each other
static func _spread_gates(s: Dictionary, at_least := DISC_GATE_SEP) -> void:
	var ids: Array = s.links.filter(func(t): return s.jumps.has(t))
	var n := ids.size()
	var sep := minf(at_least, TAU / n * 0.92)
	var ang: Array = ids.map(func(t): return atan2((s.jumps[t] as Vector3).z, (s.jumps[t] as Vector3).x))
	for it in 60:
		var moved := false
		for i in n:
			for j in range(i + 1, n):
				var d := angle_difference(float(ang[i]), float(ang[j]))   # j - i
				if absf(d) < sep:
					var push := (sep - absf(d)) * 0.5 + 0.001
					var sg := signf(d) if d != 0.0 else 1.0
					ang[i] = float(ang[i]) - sg * push
					ang[j] = float(ang[j]) + sg * push
					moved = true
		if not moved:
			break
	for i in n:
		var g: Vector3 = s.jumps[ids[i]]
		var h := Vector2(g.x, g.z).length()
		s.jumps[ids[i]] = Vector3(cos(float(ang[i])) * h, g.y, sin(float(ang[i])) * h)


const DISC_TYPES := {"protoplanetary": "dust", "blackhole": "burn", "binary_bh": "rock", "tzo": "rock"}
## Binary hole (vision disc group): the two turning wells are the centre,
## a rock ring (no inner dust) round them is the region.
## Feeding hole (vision disc group): the ring is the burning outer disc, its
## openings the infall streams, no rock and no inner dust; the companion
## keeps inside the clear lane (it orbits there, the exchange sits outside it).
const BURN_COMP_MAX := 0.24  # companion orbit cap, system radii
const DISC_LANE := 0.05      # ring lane half-width, system radii
const DISC_BELT_MIN := 0.08  # rock ring width at least this, system radii

static func _disc_try(s: Dictionary, gates: Array, hubs: Array, reach: float, rng: RandomNumberGenerator) -> void:
	var R := radius_of(s)
	var kind: String = DISC_TYPES[s.type]
	var gate_r := INF
	for g in gates:
		gate_r = minf(gate_r, Vector2(g.x, g.z).length())
	var lo_b := maxf(reach * 1.15 + 3000.0, R * rng.randf_range(0.12, 0.16))
	var hi_b := gate_r - (ARRIVE_IN + ARRIVE_CLEAR + 400.0) - R * 0.04
	var W := R * SHELL_GAP
	var WL := R * DISC_LANE
	# The lane right at the nearest orbit places may use (the exchange sits
	# in it), so the rock ring gets the play ring's width.
	var rl := maxf(lerpf(lo_b, hi_b, rng.randf_range(0.45, 0.52)), inner_orbit(s) + 1500.0)
	var burn := kind == "burn"
	if burn:
		# The companion orbits inside the lane's inner edge; the hole's drawn
		# disc follows it (PhenomenaArt.disc_radius_of clamps to its orbit).
		var comp_out := 0.0
		for f in s.features:
			if str(f.kind) == "companion":
				f.orbit = minf(float(f.orbit), R * BURN_COMP_MAX)
				comp_out = maxf(comp_out, float(f.orbit) + float(f.radius) * 3.0)
		rl = maxf(comp_out + WL + 1500.0, R * 0.26)   # a wide burning ring (cover), lane just past the companion
	var ring_only := burn or kind == "rock"
	if kind == "rock":
		rl = maxf(maxf(reach * 1.15 + 3000.0 + WL, R * 0.26), inner_orbit(s) + 1500.0)   # a wide rock ring round the centre (cover), lane where places may sit
	rl = minf(rl, hi_b - WL - R * DISC_BELT_MIN)
	if ring_only:
		lo_b = rl - WL
	var ri := rl - WL   # dust disc's outer edge
	var b_in := rl + WL # rock ring's inner edge
	var n_gap := 2 if gates.size() <= 2 else 3
	var out_g: Array = []
	var in_g: Array = []
	for tries in 400:
		if out_g.size() >= n_gap:
			break
		var a := rng.randf_range(0.0, TAU)
		var ok := true
		for g in gates:
			if absf(wrapf(a - atan2(g.z, g.x), -PI, PI)) < SHELL_GAP_OFF:
				ok = false
		for b in out_g:
			if absf(wrapf(a - b, -PI, PI)) < TAU / float(n_gap) * 0.6:
				ok = false
		if ok:
			out_g.append(a)
	for tries in (0 if ring_only else 400):
		if in_g.size() >= 2:
			break
		var a := rng.randf_range(0.0, TAU)
		var ok := true
		for b in out_g:
			if absf(wrapf(a - b, -PI, PI)) < 0.9:
				ok = false
		for b in in_g:
			if absf(wrapf(a - b, -PI, PI)) < PI * 0.6:
				ok = false
		if ok:
			in_g.append(a)
	var gsegs: Array = []
	for a in out_g:
		var u := Vector3(cos(a), 0.0, sin(a))
		gsegs.append([u * rl, u * (hi_b + R * 0.08)])
	for a in in_g:
		var u := Vector3(cos(a), 0.0, sin(a))
		gsegs.append([u * (lo_b - R * 0.08), u * rl])
	# The rock ring: one belt, its arcs leaving the openings.
	var b_mid := (b_in + hi_b) * 0.5
	var half_open := W / b_mid
	var sorted_g := out_g.duplicate()
	sorted_g.sort()
	var arcs: Array = []
	for k in sorted_g.size():
		var a0: float = float(sorted_g[k]) + half_open
		var a1: float = float(sorted_g[(k + 1) % sorted_g.size()]) - half_open
		var ln := fposmod(a1 - a0, TAU)
		if sorted_g.size() == 1:
			ln = TAU - 2.0 * half_open
		arcs.append([fposmod(a0, TAU), ln, 0.0])
	var belt := {"kind": "belt", "pos": Vector3.ZERO, "radius": hi_b, "inner": b_in, "mid": b_mid, "width": hi_b - b_in, "arcs": arcs, "disc_ring": true, "half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25}   # stands past the plane limit (vision: no way over)
	if s.type == "binary_bh":
		# Twice as wide as a young star's ring and as full, it threw a ship about
		# that flew straight on: 6 clear ways instead of 3 (flown 24 Dec).
		belt["thin"] = 0.4
	if burn:
		belt.kind = "burn_ring"   # no boulders: BeltField only takes "belt"
		belt["burn"] = true
	# The exchange in the lane, well off every opening.
	var hub := Vector3(cos(out_g[0] + PI), 0, sin(out_g[0] + PI)) * rl
	var best_off := -1.0
	for k in 72:
		var a := TAU * k / 72.0
		var off := INF
		for b in out_g + in_g:
			off = minf(off, absf(wrapf(a - b, -PI, PI)))
		if off > best_off:
			best_off = off
			hub = Vector3(cos(a), 0, sin(a)) * rl
	if s.has("station"):
		var old_st: Vector3 = s.station
		for hi_i in hubs.size():
			if (hubs[hi_i] as Vector3).distance_to(old_st) < 1.0:
				hubs[hi_i] = hub
		s["station"] = hub
		s.erase("station_planet")
	s["fill_tunnels"] = gsegs.map(func(sg): return [sg[0], sg[1]])
	s["fill_hub"] = hub
	# Lane edge as a chain (dust keeps clear of the lane).
	var ring: Array = []
	var nr := 64
	for k in nr:
		var a0 := TAU * k / nr
		var a1 := TAU * (k + 1) / nr
		ring.append([Vector3(cos(a0), 0, sin(a0)) * rl, Vector3(cos(a1), 0, sin(a1)) * rl])
	var segs: Array = gsegs + ring
	var G := 40
	var cell := R * 2.0 / float(G)
	var want := PackedByteArray()
	want.resize(G * G)
	for iz in G:
		for ix in G:
			var px := (float(ix) + 0.5) * cell - R
			var pz := (float(iz) + 0.5) * cell - R
			var rho0 := sqrt(px * px + pz * pz)
			want[iz * G + ix] = 1 if (rho0 > lo_b and rho0 < ri) else 0
	var cands: Array = []
	for k in (0 if ring_only else 900):
		var a := rng.randf_range(0.0, TAU)
		var rho := lerpf(lo_b, ri, rng.randf_range(0.25, 0.75))
		var q := Vector3(cos(a) * rho, 0.0, sin(a) * rho)
		var room := INF
		for sg in segs:
			room = minf(room, _seg_dist(sg[0], sg[1], q) - W)
		var room_o := INF
		for h in hubs:
			room_o = minf(room_o, Vector2(q.x - h.x, q.z - h.z).length() - 2500.0)
		room_o = minf(room_o, rho - (reach * 1.15 + 3000.0))
		var r := minf((ri - lo_b) * rng.randf_range(0.6, 0.8), minf(room / 0.45, room_o / 0.9))
		var ls := hash([rng.seed, "disc", k]) % 1000000007
		var okc := false
		while r >= R * 0.05:
			if room >= r * 0.9 or _fill_clear_of(_shell_cloud(kind, r, q, ls), segs, W):
				okc = true
				break
			r *= 0.88
		if okc:
			cands.append([q, r, ls])
	var lane: Array = []
	for n in SHELL_MAX - SHELL_PLUGS:
		var best_g := 0
		var best_c: Array = []
		for c in cands:
			var q: Vector3 = c[0]
			var rr: float = float(c[1]) * 0.8
			var gain := 0
			var x0 := clampi(int((q.x - rr + R) / cell), 0, G - 1)
			var x1 := clampi(int((q.x + rr + R) / cell), 0, G - 1)
			var z0 := clampi(int((q.z - rr + R) / cell), 0, G - 1)
			var z1 := clampi(int((q.z + rr + R) / cell), 0, G - 1)
			for iz in range(z0, z1 + 1):
				var dz := (float(iz) + 0.5) * cell - R - q.z
				for ix in range(x0, x1 + 1):
					var dx := (float(ix) + 0.5) * cell - R - q.x
					if dx * dx + dz * dz < rr * rr:
						gain += want[iz * G + ix]
			if gain > best_g:
				best_g = gain
				best_c = c
		if best_g < 2:
			break
		var q2: Vector3 = best_c[0]
		var rr2: float = float(best_c[1]) * 0.8
		for iz in G:
			for ix in G:
				var dx := (float(ix) + 0.5) * cell - R - q2.x
				var dz := (float(iz) + 0.5) * cell - R - q2.z
				if dx * dx + dz * dz < rr2 * rr2:
					want[iz * G + ix] = 0
		q2.y = rng.randf_range(-0.05, 0.05) * float(best_c[1])
		var cl := _shell_cloud(kind, best_c[1], q2, best_c[2])
		cl.erase("shell")
		cl["disc"] = true
		lane.append(cl)
	# The disc owns its band: other static clouds and belts in it go.
	var keep: Array = []
	for f in s.features:
		var swallowed := false
		if str(f.kind) == "belt":
			swallowed = true
		elif CloudShape.is_cloud(f) and f.has("pos") and str(f.kind) != "ion_storm":
			var frho := Vector2(f.pos.x, f.pos.z).length()
			if not f.has("orbit") and not f.has("motion") and frho - float(f.radius) < hi_b:
				swallowed = true
		if not swallowed:
			keep.append(f)
	s.features = keep
	s.features.append_array(lane)
	s.features.append(belt)
	s["lane"] = {"kind": kind, "shape": "disc", "band": [lo_b / R, hi_b / R], "gaps": out_g + in_g, "gap_segs": gsegs, "ring": rl / R, "ring_w": WL / R}
	var pl := 0
	while lane.size() < SHELL_MAX and not ring_only:
		var lk := shell_leak(s)
		if lk == Vector3.INF or Vector2(lk.x, lk.z).length() > rl:
			break   # the rock ring is laid exactly; only the dust gets plugs
		var room := INF
		for sg in segs:
			room = minf(room, _seg_dist(sg[0], sg[1], lk) - W)
		var room_o := INF
		for h in hubs:
			room_o = minf(room_o, Vector2(lk.x - h.x, lk.z - h.z).length() - 2500.0)
		var r := minf((ri - lo_b) * 0.5, minf(room / 0.45, room_o / 0.9))
		var ls := hash([rng.seed, "discplug", pl]) % 1000000007
		while r >= R * 0.03:
			if room >= r * 0.9 or _fill_clear_of(_shell_cloud(kind, r, lk, ls), segs, W):
				break
			r *= 0.88
		if r < R * 0.03:
			break
		var plug := _shell_cloud(kind, r, lk, ls)
		plug.erase("shell")
		plug["disc"] = true
		lane.append(plug)
		s.features.append(plug)
		pl += 1
	s["lane"] = {"kind": kind, "shape": "disc", "cloud_r": (ri - lo_b) * 0.5, "cover": region_coverage(s, 48), "clouds": lane.size(), "band": [snappedf(lo_b / R, 0.01), snappedf(hi_b / R, 0.01)], "gaps": out_g + in_g, "gap_segs": gsegs, "ring": rl / R, "ring_w": WL / R}


static func _fill_type_region(s: Dictionary, gates: Array, hubs: Array, reach: float, rng: RandomNumberGenerator) -> void:
	# Re-roll a layout that misses the rule (vision: mended by the generator,
	# never waved through); keep the best if every try misses.
	var feats0: Array = s.features.duplicate()
	var best_score := -1.0
	var best_state: Array = []
	for t in FILL_TRIES * 3:
		if t >= FILL_TRIES and best_state and float(best_state[3].cover) >= FILL_COVER_MIN:
			break   # only a fill that is still too thin gets the extra tries
		s.features = feats0.duplicate()
		_fill_try(s, gates, hubs, reach, rng)
		var sc := _fill_score(s, gates, reach)
		if OS.has_environment("FILL_DEBUG"):
			print("FILLTRY %s %s try %d score %.2f cover %.2f clouds %d" % [s.name, s.type, t, sc, float(s.lane.cover), s.features.filter(func(f): return str(f.get("shape", "")) == "fill").size()])
		if float(s.lane.cover) < FILL_COVER_MIN:
			sc = minf(sc, FILL_RATIO_MIN - 0.01 + float(s.lane.cover) * 0.01)   # a thin fill is a miss too (kept only if every try is)
		if sc > best_score:
			best_score = sc
			best_state = [s.features, s.fill_tunnels, s.fill_hub, s.lane]
		if sc >= FILL_RATIO_MIN:
			return
	s.features = best_state[0]
	s["fill_tunnels"] = best_state[1]
	s["fill_hub"] = best_state[2]
	s["lane"] = best_state[3]


## Best gate pair's clear-way ratio; 0 when a gate cannot reach the hub.
static func _fill_score(s: Dictionary, gates: Array, reach: float) -> float:
	var R := radius_of(s)
	var lo := reach / R
	var arr: Array = gates.map(func(g): return (g as Vector3) - (g as Vector3).normalized() * ARRIVE_IN)
	var hub: Vector3 = s.get("fill_hub", Vector3.ZERO)
	for a in arr:
		if route_len(s, a, hub, true, lo, 0.012 * R) == INF:
			return 0.0
	if arr.size() < 2:
		return 9.0
	var best := 0.0
	for i in arr.size():
		for j in range(i + 1, arr.size()):
			var w := route_len(s, arr[i], arr[j], true, lo, 0.012 * R)
			var wo := route_len(s, arr[i], arr[j], false, lo, 0.012 * R)
			if w != INF and wo > 0.0:
				best = maxf(best, w / wo)
	return best


static func _fill_try(s: Dictionary, gates: Array, hubs: Array, reach: float, rng: RandomNumberGenerator) -> void:
	var R := radius_of(s)
	var kind: String = FILL_TYPES[s.type]
	# Vision: no plaza. Clear only the star's own hazard and the tunnels.
	var plaza := reach * 1.15 + 3000.0
	var W := R * FILL_TUNNEL * (FOUR_WAYS if gates.size() >= 4 else 1.0)
	# Tunnels wind (a spiral arc) from each gate to the hub: the exchange, or
	# a meeting point off the middle. Gate to gate the clear way is clearly
	# longer than the straight line through cloud (vision).
	# The exchange is the meeting point when it sits in the inner disc; one far
	# out gets a short spur from the nearest tunnel instead (a hub near the
	# rim turns every tunnel into a rim road).
	var far_station: bool = s.has("station") and Vector2(s.station.x, s.station.z).length() > R * 0.45
	var hub: Vector3 = s.station if s.has("station") and not far_station else Vector3.ZERO
	if not s.has("station") or far_station:
		var ha := rng.randf_range(0.0, TAU)
		hub = Vector3(cos(ha), 0.0, sin(ha)) * maxf(plaza + W * 2.0, R * 0.3)
	var segs: Array = []
	var sgn := 1.0 if rng.randf() < 0.5 else -1.0
	var gi := -1
	for g in gates:
		gi += 1
		var first_seg := segs.size()
		var g2 := Vector3(g.x, 0.0, g.z)
		var h2 := Vector3(hub.x, 0.0, hub.z)
		var ag := atan2(g2.z, g2.x)
		var ah := atan2(h2.z, h2.x)
		# Curl away from the nearest other gate, so two tunnels never meet
		# halfway on the straight line between their gates.
		var near_d := INF
		for o in gates:
			if o != g:
				var da0 := wrapf(atan2(o.z, o.x) - ag, -PI, PI)
				if absf(da0) < near_d:
					near_d = absf(da0)
					sgn = -signf(da0) if da0 != 0.0 else sgn
		var bend := deg_to_rad(rng.randf_range(55.0, 80.0) * (0.5 if gates.size() >= 4 else 1.0)) * sgn   # four long ways leave no room for cloud
		var prev: Vector3 = g
		var steps := 10
		for k in range(1, steps + 1):
			var tt := float(k) / float(steps)
			# Angle sweeps gate -> gate + bend, then eases onto the hub's own.
			var da := wrapf(ah - (ag + bend), -PI, PI)
			var a_t := ag + bend * sin(tt * PI * 0.5) + da * tt * tt
			var r_t := lerpf(g2.length(), h2.length(), tt)
			var pt := Vector3(cos(a_t), 0.0, sin(a_t)) * r_t
			if k == steps:
				pt = hub
			# A third gate on (small systems drown in tunnels): its tunnel joins
			# the nearest earlier one once it comes near it, as a branch.
			if FILL_BRANCH and gi >= 2 and k >= 3 and k < steps:
				var jd := INF
				var jp := Vector3.ZERO
				for si in first_seg:
					var sa: Vector3 = segs[si][0]
					var sb: Vector3 = segs[si][1]
					var ab := sb - sa
					var tq := clampf((pt - sa).dot(ab) / maxf(ab.length_squared(), 1.0), 0.0, 1.0)
					var q := sa + ab * tq
					var dq := Vector2(pt.x - q.x, pt.z - q.z).length()
					if dq < jd:
						jd = dq
						jp = q
				if jd < W * 4.0:
					segs.append([prev, pt])
					segs.append([pt, jp])
					break
			segs.append([prev, pt])
			prev = pt
	if far_station:
		var st: Vector3 = s.station
		var best_p: Vector3 = hub
		var best_d := INF
		for sg in segs:
			var d := Vector2(st.x - sg[1].x, st.z - sg[1].z).length()
			if d < best_d:
				best_d = d
				best_p = sg[1]
		segs.append([st, best_p])
	s["fill_tunnels"] = segs.map(func(sg): return [sg[0], sg[1]])
	s["fill_hub"] = hub
	var cr := R * FILL_CLOUD
	# Greedy: up to FILL_MAX clouds, each where it covers the most ground
	# not yet covered (few big volumes: fill rate on Low, vision/perf).
	var G := 40
	var cell := R * 2.0 / float(G)
	var want := PackedByteArray()
	want.resize(G * G)
	for iz in G:
		for ix in G:
			var px := (float(ix) + 0.5) * cell - R
			var pz := (float(iz) + 0.5) * cell - R
			var rho0 := sqrt(px * px + pz * pz)
			# The middle counts double (vision: no clear plaza round the star).
			want[iz * G + ix] = (3 if rho0 < R * 0.45 else 2) if (rho0 < R * 0.95 and rho0 > plaza) else 0
	var cands: Array = []
	for k in 900:
		var a := rng.randf_range(0.0, TAU)
		var rho := rng.randf_range(plaza / R, 0.95) * R   # even in radius: the middle gets its share of tries
		var q := Vector3(cos(a) * rho, 0.0, sin(a) * rho)
		var room := INF   # tunnels
		for sg in segs:
			room = minf(room, _seg_dist(sg[0], sg[1], q) - W)
		var room_o := INF   # hubs, gates, plaza: kept as a whole disc
		for h in hubs:
			room_o = minf(room_o, Vector2(q.x - h.x, q.z - h.z).length() - 2500.0)
		for g in gates:
			room_o = minf(room_o, Vector2(q.x - g.x, q.z - g.z).length() - (ARRIVE_IN + ARRIVE_CLEAR + 400.0))
		room_o = minf(room_o, rho - plaza)
		# Start big (lobes leave gaps round the edge) and shrink until the
		# drawn lobes keep the tunnels clear (vision: cover back to ~2/3).
		var r := minf(cr * rng.randf_range(0.85, 1.15), minf(room / 0.45, room_o / 0.9))
		r = minf(r, (R - rho) / 0.3)
		var ls := hash([rng.seed, "fill", k]) % 1000000007
		var ok := false
		while r >= R * 0.08:
			if room >= r * 0.9 or _fill_clear_of({"kind": kind, "radius": r, "pos": q, "region": "lane", "shape": "fill", "lobe_seed": ls}, segs, W):
				ok = true
				break
			r *= 0.88
		if ok:
			cands.append([q, r, ls])
	var lane: Array = []
	for n in FILL_MAX:
		var best_g := 0
		var best_c: Array = []
		for c in cands:
			var q: Vector3 = c[0]
			var rr: float = float(c[1]) * 0.8
			var gain := 0
			var x0 := clampi(int((q.x - rr + R) / cell), 0, G - 1)
			var x1 := clampi(int((q.x + rr + R) / cell), 0, G - 1)
			var z0 := clampi(int((q.z - rr + R) / cell), 0, G - 1)
			var z1 := clampi(int((q.z + rr + R) / cell), 0, G - 1)
			for iz in range(z0, z1 + 1):
				var dz := (float(iz) + 0.5) * cell - R - q.z
				for ix in range(x0, x1 + 1):
					var dx := (float(ix) + 0.5) * cell - R - q.x
					if dx * dx + dz * dz < rr * rr:
						gain += want[iz * G + ix]
			if gain > best_g:
				best_g = gain
				best_c = c
		if best_g < 12:
			break
		var q2: Vector3 = best_c[0]
		var r2: float = best_c[1]
		var rr2 := r2 * 0.8
		for iz in G:
			for ix in G:
				var dx := (float(ix) + 0.5) * cell - R - q2.x
				var dz := (float(iz) + 0.5) * cell - R - q2.z
				if dx * dx + dz * dz < rr2 * rr2:
					want[iz * G + ix] = 0
		q2.y = rng.randf_range(-0.05, 0.05) * r2
		lane.append({"kind": kind, "radius": r2, "pos": q2, "region": "lane", "shape": "fill", "lobe_seed": best_c[2]})
	# The fill replaces the type's own scattered clouds of the same sort.
	var keep: Array = []
	for f in s.features:
		var swallowed := false
		if CloudShape.is_cloud(f) and f.has("pos") and str(f.kind) != "ion_storm":
			for c in lane:
				if (f.pos as Vector3).distance_to(c.pos) < float(c.radius):
					swallowed = true
					break
		if not swallowed:
			keep.append(f)
	s.features = keep
	s.features.append_array(lane)
	# Seal: wherever the clear way gate to gate slips between clouds instead
	# of keeping to the tunnels, a cloud closes the gap (vision: gate to gate,
	# the clear way is clearly longer than the line through cloud).
	var lo_f := reach / R
	var arr: Array = gates.map(func(g): return (g as Vector3) - (g as Vector3).normalized() * ARRIVE_IN)
	for it in mini(FILL_SEALS, FILL_TOTAL - lane.size()):
		var worst := INF
		var wpath: Array = []
		for i in arr.size():
			for j in range(i + 1, arr.size()):
				var pth: Array = []
				var w := route_len(s, arr[i], arr[j], true, lo_f, 0.012 * R, pth)
				var wo := route_len(s, arr[i], arr[j], false, lo_f, 0.012 * R)
				if w != INF and wo > 0.0 and w / wo < worst:
					worst = w / wo
					wpath = pth
		if worst >= FILL_RATIO or wpath.is_empty():
			break
		# The path point farthest from every tunnel: the gap to close.
		var best_q := Vector3.ZERO
		var best_room := 0.0
		for q0 in wpath:
			var q: Vector3 = q0
			q.y = 0.0
			var room := INF
			for sg in segs:
				room = minf(room, _seg_dist(sg[0], sg[1], q) - W)
			for g in gates:
				room = minf(room, Vector2(q.x - g.x, q.z - g.z).length() - (ARRIVE_IN + ARRIVE_CLEAR + 400.0))
			for h in hubs:
				room = minf(room, Vector2(q.x - h.x, q.z - h.z).length() - 2500.0)
			room = minf(room, q.length() - plaza)
			if room > best_room:
				best_room = room
				best_q = q
		var rs := minf(best_room / 0.9, cr * 0.7)
		if rs < R * 0.04:
			break
		var plug := {"kind": kind, "radius": rs, "pos": best_q, "region": "lane", "shape": "fill", "lobe_seed": hash([rng.seed, "seal", it]) % 1000000007}
		lane.append(plug)
		s.features.append(plug)
	s["lane"] = {"kind": kind, "shape": "fill", "cloud_r": cr, "cover": region_coverage(s), "tunnels": segs.size()}


## One region laid out for one home: shape centres from rng, each cloud
## pushed clear of the hubs and of these gates (never dropped unless it
## would leave the play ring or still touch one).
static func _lay_lane(rng: RandomNumberGenerator, shape: String, kind: String, R: float, lo: float, gates: Array, hubs: Array, gclear: float, mg: float, aseed: int, turn := 0.0, grow := 1.0) -> Array:
	var cr := R * rng.randf_range(0.26, 0.36) * grow * float(LANE_CLOUD.get(shape, 1.0))
	var centres := _shape_centres(shape, rng, R, lo, cr).map(func(v): return (v as Vector3).rotated(Vector3.UP, turn))
	var lane: Array = []
	var i := 0
	for p0 in centres:
		i += 1
		var p: Vector3 = p0
		var r := cr * rng.randf_range(0.85, 1.15)
		var py := rng.randf_range(-0.05, 0.05) * cr
		for k in 6:
			var push := Vector3.ZERO
			for h in hubs:
				var d := Vector3(p.x - h.x, 0, p.z - h.z)
				if d.length() < r + 2500.0 * mg:
					push += d.normalized() * (r + 2600.0 * mg - d.length())
			for g in gates:
				var d2 := Vector3(p.x - g.x, 0, p.z - g.z)
				if d2.length() < r + gclear:
					push += d2.normalized() * (r + gclear + 100.0 * mg - d2.length())
			if push == Vector3.ZERO:
				break
			p += push
		var rho := Vector2(p.x, p.z).length()
		if rho + r * 0.3 > R or rho - r * 0.6 < lo:
			continue
		var bad := false
		for h in hubs:
			if Vector2(p.x - h.x, p.z - h.z).length() < r + 2500.0 * mg:
				bad = true
		for g in gates:
			if Vector2(p.x - g.x, p.z - g.z).length() < r + gclear:
				bad = true
		if not bad:
			p.y = py
			lane.append({"kind": kind, "radius": r, "pos": p, "region": "lane", "shape": shape, "lobe_seed": hash([aseed, i]) % 1000000007})
	return lane


## A home's region detour: first gate's arrival -> its Outpost, clear route
## with the region minus without it, in system radii (the star keep-out is
## the home's own real hazard, s._home_lo, or lo_f when given).
static var _wo_cache := [{}, {}]
## The least detour among the kept ways that no cloud of this lane closes, INF
## when all are closed. Same cells and same reach as route_free's stamps.
static func _open_way(ways: Array, lane: Array, R: float) -> float:
	var cell := R * 2.2 / float(ROUTE_N)
	var o0 := R * 1.1 + cell * 0.37
	for w in ways:   # shortest first
		var open := true
		for f in lane:
			var fx: float = f.pos.x
			var fz: float = f.pos.z
			var rr: float = float(f.radius) * 0.9 + 0.012 * R
			for c: int in w[1]:
				var dx := (float(c % ROUTE_N) + 0.5) * cell - o0 - fx
				var dz := (float(c / ROUTE_N) + 0.5) * cell - o0 - fz
				if dx * dx + dz * dz < rr * rr:
					open = false
					break
			if not open:
				break
		if open:
			return float(w[0])
	return INF


static func _keep_way(ways: Array, walked: Array, detour: float, R: float) -> void:
	var cell := R * 2.2 / float(ROUTE_N)
	var o0 := R * 1.1 + cell * 0.37
	var cells := PackedInt32Array()
	for p in walked.slice(1):   # nobody asks whether the start is free
		cells.append(int((p.z + o0) / cell) * ROUTE_N + int((p.x + o0) / cell))
	ways.append([detour, cells])
	ways.sort_custom(func(a, b): return a[0] < b[0])
	if ways.size() > 12:
		ways.pop_back()


static func _home_detour(s: Dictionary, gates: Array, _unturn: Basis, lo_given := -1.0, walked = null) -> float:
	if gates.is_empty():
		return 0.0
	var R := radius_of(s)
	var g0: Vector3 = gates[0]
	var arr: Vector3 = g0 - g0.normalized() * ARRIVE_IN
	var op := Vector3(outpost_r(s), 0, 0)
	var lo_f := lo_given if lo_given >= 0.0 else float(s.get("_home_lo", inner_orbit(s) * 0.6 / R))
	var w := route_len(s, arr, op, true, lo_f, 0.012 * R, walked)
	var ck := "%.0f|%.0f|%.0f|%.4f|%.0f" % [arr.x, arr.z, op.x, lo_f, R]
	if not _own(_wo_cache).has(ck):
		if _own(_wo_cache).size() > 256:
			_own(_wo_cache).clear()
		_own(_wo_cache)[ck] = route_len(s, arr, op, false, lo_f, 0.012 * R)   # the empty route never changes
	var wo: float = _own(_wo_cache)[ck]
	return 9.0 if w == INF or wo == INF else (w - wo) / R


## The open ways from the Outpost to each of the home's gates, system radii
## (INF: shut). s and small as in _home_corners.
static func _home_ways(s: Dictionary, gates: Array, lo_f: float, turn: float, small := 1.0) -> Array:
	var un := Basis(Vector3.UP, turn)
	var t := s.duplicate()
	t.features = s.features.filter(func(f): return f.get("region", "") == "lane" or BeltField.is_wall(f)).map(func(f):
		var c: Dictionary = f.duplicate()
		if c.has("pos"):
			c.pos = un * (f.pos as Vector3)
		return c)
	var free := route_free(t, true, lo_f, 1500.0 * small)
	var from := un * Vector3(outpost_r(s), 0, 0)
	return gates.map(func(g):
		var goal := un * (g as Vector3)
		goal.y = 0.0
		var at := from
		var sum := 0.0
		for p in clear_way(t, from, goal, free):
			sum += at.distance_to(p)
			at = p
		return sum / radius_of(s) if sum > 0.0 else INF)


static func _same_ways(a: Array, b: Array) -> bool:
	for k in a.size():
		if absf(float(a[k]) - float(b[k])) > 0.05:   # (two shut ones: no difference)
			return false
	return true


## The most any gate's way differs between the homes that have such a gate.
## The check allows 0.3 (SystemCheck.HOME_WAY); the fill may add a little.
const HOME_WAYS_APART := 0.2
static func _ways_apart(s: Dictionary, sets: Array, lanes: Dictionary, before: Array, hz: float) -> float:
	var R := radius_of(s)
	var all: Array = []
	for hset in sets:
		s.features = before + (lanes[str(hset.name)] as Array)
		var gates: Array = (hset.gates as Array).map(func(v): return (v as Vector3) * R)
		all.append(_home_ways(s, gates, maxf(float(hset.get("lo", hz / R)), float(hset.io) * 0.6), float(hset.get("turn", 0.0)), R / float(hset.get("R", R))))
	s.features = before
	var most := 0.0
	for k in 3:
		var one: Array = all.filter(func(w): return w.size() > k).map(func(w): return w[k])
		if one.size() >= 2 and float(one.max()) > float(one.min()):
			most = maxf(most, float(one.max()) - float(one.min()))
	return most


## A home's own top-up (vision: every home >= 40 %). The shared copy keeps
## clear of EVERY home's gates, which leaves gaps where only other teams
## have a gate; each home fills its own gaps, but only with clouds that keep
## its first gate's detour where the copy put it (within HOME_FILL_TOL) and
## every route clear, so no team gains or loses a way in.
const HOME_FILL_TOL := 0.015


## Trims a home's clouds so the way out needs at most HOME_CORNERS turns: the
## walked way is redrawn with that many corners where it cuts least into
## clouds, and the clouds it cuts shrink by the cut (HOME_TRIM of their size
## at most, else the lane comes back unchanged). s.features holds the lane.
const HOME_TRIM := 0.22
static func _home_straighten(s: Dictionary, lane: Array, gates: Array, lo_f: float, small := 1.0) -> Array:
	var R := radius_of(s)
	var w := clear_way(s, Vector3(outpost_r(s), 0, 0), gates[0], route_free(s, true, lo_f, 1500.0 * small))
	if w.size() - 1 <= HOME_CORNERS:
		return lane
	# The way as even points, start and gate included.
	var pts: Array = [Vector3(outpost_r(s), 0, 0)]
	for p in w:
		var a: Vector3 = pts[-1]
		var n := maxi(1, int(round(a.distance_to(p) / (0.09 * R))))
		for k in range(1, n + 1):
			pts.append(a.lerp(p, float(k) / n))
	var room := 1500.0 * small + 1.1 * R * 2.2 / float(ROUTE_N)   # what the route grid keeps free, plus a cell
	var cut := func(a: Vector3, b: Vector3, f: Dictionary) -> float:
		var c := Vector3(f.pos.x, 0, f.pos.z)
		return maxf(0.0, float(f.radius) * 0.9 + room - c.distance_to(Geometry3D.get_closest_point_to_segment(c, a, b)))
	var n := pts.size()
	var segs := HOME_CORNERS + 1
	var cost: Array = []   # cost[legs][point]
	var from: Array = []
	for l in segs + 1:
		var row := PackedFloat32Array()
		row.resize(n)
		row.fill(INF)
		cost.append(row)
		var fr := PackedInt32Array()
		fr.resize(n)
		from.append(fr)
	cost[0][0] = 0.0
	for i in n - 1:
		for k in range(i + 1, n):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[k]
			var c := a.distance_to(b) * 0.05
			var near := lo_f * R * 1.02 - Geometry3D.get_closest_point_to_segment(Vector3.ZERO, a, b).length()
			if near > 0.0:
				c += near * 50.0
			for f in lane:
				c += cut.call(a, b, f)
			for l in segs:
				if cost[l][i] + c < cost[l + 1][k]:
					cost[l + 1][k] = cost[l][i] + c
					from[l + 1][k] = i
	var bl := 1
	for l in range(1, segs + 1):
		if cost[l][n - 1] < cost[bl][n - 1]:
			bl = l
	var line: Array = [pts[n - 1]]
	var at := n - 1
	for l in range(bl, 0, -1):
		at = from[l][at]
		line.push_front(pts[at])
	var out: Array = []
	for f in lane:
		var most := 0.0
		for i in line.size() - 1:
			most = maxf(most, cut.call(line[i], line[i + 1], f))
		var c: Dictionary = f.duplicate()
		c.radius = float(f.radius) - most / 0.9
		if float(c.radius) < float(f.radius) * (1.0 - HOME_TRIM):
			return lane
		out.append(c)
	return out


## How winding the way from the Outpost to the home's first gate is (vision:
## at most about HOME_CORNERS turns, a first trip must be easy to follow).
## s holds the clouds to judge, in the aligned frame. 99 = no way, 98 = the
## way is nearly straight (the region costs nothing).
## small: how much smaller the judged home is than s. The homes are built in
## one size, and the metres a ship keeps from a cloud weigh more in a small
## system: a gap open in a 320 km home was shut in an 85 km one.
static func _home_corners(s: Dictionary, gates: Array, lo_f: float, turn: float, small := 1.0) -> int:
	if gates.is_empty():
		return 0
	# Judged as the finished home lies on the route grid (turned back).
	var un := Basis(Vector3.UP, turn)
	var t := s.duplicate()
	t.features = s.features.filter(func(f): return f.get("region", "") == "lane" or BeltField.is_wall(f)).map(func(f):
		var c: Dictionary = f.duplicate()
		if c.has("pos"):
			c.pos = un * (f.pos as Vector3)
		return c)
	var at := un * Vector3(outpost_r(s), 0, 0)
	var goal := un * (gates[0] as Vector3)
	goal.y = 0.0
	var w := clear_way(t, at, goal, route_free(t, true, lo_f, 1500.0 * small))
	if w.is_empty():
		return 99
	var straight := at.distance_to(goal)
	var len := 0.0
	for p in w:
		len += at.distance_to(p)
		at = p
	# A gap one route cell wide that _home_detour's grid does not see.
	return 98 if len < straight * HOME_WAY_MIN else w.size() - 1


static func _home_fill(s: Dictionary, rng: RandomNumberGenerator, gates: Array, hubs: Array, tol := HOME_FILL_TOL, d_ref := NAN) -> void:
	var R := radius_of(s)
	var lane: Array = s.features.filter(func(f): return f.get("region", "") == "lane")
	if lane.is_empty() or gates.is_empty():
		return
	var cov := region_coverage(s, 48, float(s.get("_home_io", -1.0)))
	if cov >= LANE_COVER + 0.01:
		s.lane["cover"] = cov
		return
	var proto: Dictionary = lane[0]
	var lo := maxf(inner_orbit(s) * 0.6, float(s.lane.get("lo", 0.0)) * R)   # the build's inner edge (the star collar sits inside it)
	var gclear := ARRIVE_IN + ARRIVE_CLEAR + 400.0
	var d0 := _home_detour(s, gates, Basis()) if is_nan(d_ref) else d_ref
	var way_lo := maxf(inner_orbit(s) * 0.6, giant_zone(s) * 1.03) / R
	var turns := maxi(HOME_CORNERS, _home_corners(s, gates, way_lo, float(s.get("_turn", 0.0))))   # the fill never makes the way more winding
	var ways := _home_ways(s, gates, way_lo, float(s.get("_turn", 0.0)))   # nor any gate's way longer
	var frng := RandomNumberGenerator.new()
	frng.seed = hash([rng.seed, int(s.seed), "home_fill", tol])
	var G := 48
	for add in 24:
		if cov >= LANE_COVER + 0.01:
			break
		var mask := _cover_mask(s, G, float(s.get("_home_io", -1.0)))
		var cands: Array = []
		for k in 70:
			var r := float(proto.radius) * frng.randf_range(0.4, 1.0)
			var rr := frng.randf_range(maxf(lo, inner_orbit(s)) + r * 0.5, R * 0.92 - r * 0.5)
			var a := frng.randf_range(0.0, TAU)
			var p := Vector3(cos(a) * rr, frng.randf_range(-0.05, 0.05) * r, sin(a) * rr)
			var ok := true
			for h in hubs:
				if Vector2(p.x - h.x, p.z - h.z).length() < r + 2500.0:
					ok = false
			for g in gates:
				if Vector2(p.x - g.x, p.z - g.z).length() < r + gclear:
					ok = false
			if not ok:
				continue
			var f := {"kind": proto.kind, "radius": r, "pos": p, "region": "lane", "shape": proto.shape, "lobe_seed": hash([frng.seed, add, k]) % 1000000007}
			# New ground it would cover: ring cells inside 0.85 r not yet covered.
			var gain := 0
			for iz in G:
				for ix in G:
					if mask[iz * G + ix] != 1:
						continue
					var dx := ((ix + 0.5) / float(G) * 2.0 - 1.0) * R - p.x
					var dz := ((iz + 0.5) / float(G) * 2.0 - 1.0) * R - p.z
					if dx * dx + dz * dz < r * r * 0.72:
						gain += 1
			if gain >= 3:
				cands.append([gain, f])
		cands.sort_custom(func(x, y): return x[0] > y[0])
		var took := false
		for cand in cands.slice(0, 12):
			s.features.append(cand[1])
			var all_lane: Array = s.features.filter(func(f): return f.get("region", "") == "lane")
			if _routes_clear(all_lane, gates, hubs, R, lo) and absf(_home_detour(s, gates, Basis()) - d0) <= tol and _home_corners(s, gates, way_lo, float(s.get("_turn", 0.0))) <= turns \
					and _same_ways(ways, _home_ways(s, gates, way_lo, float(s.get("_turn", 0.0)))):
				var c := region_coverage(s, 48, float(s.get("_home_io", -1.0)))
				if c > cov + 0.005:
					cov = c
					took = true
					break
			s.features.pop_back()
		if not took:
			break
	s.lane["cover"] = cov


## Tops a region up to LANE_COVER: adds one cloud at a time where it covers
## the most new ground, clear of gates and hubs, keeping the clear routes
## (and, in homes, the equal detour).
static func _fill_region(s: Dictionary, rng: RandomNumberGenerator, gates: Array, hubs: Array, lo: float, mg: float, gclear: float, seed: int) -> void:
	var R := radius_of(s)
	var lane: Array = s.features.filter(func(f): return f.get("region", "") == "lane")
	if lane.is_empty():
		return
	var proto: Dictionary = lane[0]
	var cov := region_coverage(s)
	for add in 8:
		if cov >= LANE_COVER:
			break
		var best_f: Dictionary = {}
		var best_c := cov
		for k in 20:
			var rr := rng.randf_range(lo + float(proto.radius) * 0.7, R * 0.9 - float(proto.radius) * 0.5)
			var a := rng.randf_range(0.0, TAU)
			var p := Vector3(cos(a) * rr, rng.randf_range(-0.05, 0.05) * float(proto.radius), sin(a) * rr)
			var r := float(proto.radius) * rng.randf_range(0.85, 1.1)
			var ok := true
			for h in hubs:
				if Vector2(p.x - h.x, p.z - h.z).length() < r + 2500.0 * mg:
					ok = false
			for g in gates:
				if Vector2(p.x - g.x, p.z - g.z).length() < r + gclear * mg:
					ok = false
			if not ok:
				continue
			var f := {"kind": proto.kind, "radius": r, "pos": p, "region": "lane", "shape": proto.shape, "lobe_seed": hash([rng.seed, "fill", add, k]) % 1000000007}
			s.features.append(f)
			var c := region_coverage(s)
			s.features.pop_back()
			if c > best_c + 0.01:
				best_c = c
				best_f = f
		if best_f.is_empty():
			break
		s.features.append(best_f)
		var all_lane: Array = s.features.filter(func(f): return f.get("region", "") == "lane")
		if not _routes_clear(all_lane, gates, hubs, R, lo):
			s.features.pop_back()
			continue
		cov = best_c
	s.lane["cover"] = cov


## Cloud centres for a dominant region shape (system-local, plane y 0).
## arc: 230-280 deg round the star with one gap. wedge: a slice from the
## inner orbit to the rim, 120-160 deg wide. band: a broad strip across the
## system, open at one end. half: one side of the system. spiral: an arm
## winding out from the inner orbit to the rim.
static func _shape_centres(shape: String, rng: RandomNumberGenerator, R: float, lo: float, cr: float) -> Array:
	var out: Array = []
	var a0 := rng.randf_range(0.0, TAU)
	var rim := R * 0.9 - cr * 0.5
	var inner := lo + cr * 0.7
	match shape:
		"arc":
			var rr := clampf(R * rng.randf_range(0.5, 0.6), inner, rim)
			var span := rng.randf_range(deg_to_rad(230.0), deg_to_rad(280.0))
			var n := int(ceil(span / (cr * 1.25 / rr))) + 1
			for i in n:
				var a := a0 + span * float(i) / float(n - 1)
				out.append(Vector3(cos(a), 0, sin(a)) * (rr + rng.randf_range(-0.12, 0.12) * cr))
		"wedge", "half":
			var span := deg_to_rad(rng.randf_range(120.0, 160.0)) if shape == "wedge" else PI
			var rings := maxi(1, int(ceil((rim - inner) / (cr * 1.3))) + 1)
			for j in rings:
				var rr := lerpf(inner, rim, float(j) / maxf(rings - 1, 1))
				var n := maxi(1, int(ceil(span / (cr * 1.3 / rr))) + 1)
				for i in n:
					var a := a0 + span * (float(i) / maxf(n - 1, 1) - 0.5)
					out.append(Vector3(cos(a), 0, sin(a)) * rr)
		"twins":   # two masses across from each other, a pass between them
			var turn2 := rng.randf_range(deg_to_rad(140.0), deg_to_rad(220.0))
			for half in 2:
				var span := deg_to_rad(rng.randf_range(75.0, 115.0))
				var rings := maxi(1, int(ceil((rim - inner) / (cr * 1.3))) + 1)
				for j in rings:
					var rr := lerpf(inner, rim, float(j) / maxf(rings - 1, 1))
					var n := maxi(1, int(ceil(span / (cr * 1.3 / rr))) + 1)
					for i in n:
						var a := a0 + turn2 * half + span * (float(i) / maxf(n - 1, 1) - 0.5)
						out.append(Vector3(cos(a), 0, sin(a)) * rr)
		"islands":   # single clouds with ways between them all
			for t in 220:
				var a := rng.randf_range(0.0, TAU)
				var p := Vector3(cos(a), 0, sin(a)) * lerpf(inner, rim, sqrt(rng.randf()))
				if out.all(func(q): return (q as Vector3).distance_to(p) > cr * 1.75):
					out.append(p)
		"crescent":   # a bay: thick in its middle, thin at the horns
			var span := deg_to_rad(rng.randf_range(210.0, 260.0))
			var n := int(ceil(span * 0.6 * R / (cr * 1.1)))
			for i in n + 1:
				var u := float(i) / n * 2.0 - 1.0
				var a := a0 + span * 0.5 * u
				out.append(Vector3(cos(a), 0, sin(a)) * lerpf(inner, rim, 0.55 + 0.35 * u * u))
				if absf(u) < 0.6:
					out.append(Vector3(cos(a), 0, sin(a)) * lerpf(inner, rim, 0.95))
					out.append(Vector3(cos(a), 0, sin(a)) * inner)
		"band":
			var d := Vector3(cos(a0), 0, sin(a0))
			var side := d.cross(Vector3.UP)
			var off := rng.randf_range(-0.15, 0.15) * R
			var rows := 3 if rng.randf() < 0.5 else 2
			var open_end := rng.randf_range(0.45, 0.6) * R   # the band stops short here: the way round
			var t := -R
			while t < open_end:
				for row in rows:
					var p := d * t + side * (off + (float(row) - 0.5 * float(rows - 1)) * cr * 1.3)
					var rho := Vector2(p.x, p.z).length()
					if rho < rim and rho > inner:
						out.append(p)
				t += cr * 1.25
		"spiral":
			var turns := rng.randf_range(deg_to_rad(300.0), deg_to_rad(400.0))
			var sgn := 1.0 if rng.randf() < 0.5 else -1.0
			var a := 0.0
			while a < turns:
				var rr := lerpf(inner, rim, a / turns)
				out.append(Vector3(cos(a0 + sgn * a), 0, sin(a0 + sgn * a)) * rr)
				a += cr * 1.2 / rr
	return out


## Every gate can reach every hub without entering a region cloud (grid walk
## on the plane, 1.5 km clear of each cloud's drawn edge).
## _routes_clear for a home whose radius is Rh (the copy is scaled to it:
## the clearances in metres must hold there too).
static func _routes_clear_at(lane: Array, gates: Array, hubs: Array, R: float, lo: float, Rh: float) -> bool:
	if absf(Rh - R) < 1.0:
		return _routes_clear(lane, gates, hubs, R, lo)
	var k := Rh / R
	var l2: Array = lane.map(func(c):
		var c2: Dictionary = c.duplicate()
		c2.radius = float(c.radius) * k
		c2.pos = (c.pos as Vector3) * k
		return c2)
	return _routes_clear(l2, gates.map(func(g): return (g as Vector3) * k), hubs.map(func(h): return (h as Vector3) * k), Rh, lo * k)


static var _rc_ring := [{}, {}]
static func _routes_clear(lane: Array, gates: Array, hubs: Array, R: float, lo: float) -> bool:
	var N := 40
	var cell := R * 2.2 / float(N)
	var o0 := R * 1.1
	var rk := "%.0f|%.0f" % [R, lo]
	if not _own(_rc_ring).has(rk):
		if _own(_rc_ring).size() > 64:
			_own(_rc_ring).clear()
		var ring := PackedByteArray()
		ring.resize(N * N)
		for iz in N:
			for ix in N:
				var px := (float(ix) + 0.5) * cell - o0
				var pz := (float(iz) + 0.5) * cell - o0
				var rho := sqrt(px * px + pz * pz)
				ring[iz * N + ix] = 0 if (rho > R * 1.08 or rho < lo) else 1
		_own(_rc_ring)[rk] = ring
	var free: PackedByteArray = (_own(_rc_ring)[rk] as PackedByteArray).duplicate()
	for c in lane:
		var fx: float = c.pos.x
		var fz: float = c.pos.z
		var rr: float = float(c.radius) * 0.9 + 1500.0
		var x0 := clampi(int((fx - rr + o0) / cell) - 1, 0, N - 1)
		var x1 := clampi(int((fx + rr + o0) / cell) + 1, 0, N - 1)
		var z0 := clampi(int((fz - rr + o0) / cell) - 1, 0, N - 1)
		var z1 := clampi(int((fz + rr + o0) / cell) + 1, 0, N - 1)
		for iz in range(z0, z1 + 1):
			var dz := (float(iz) + 0.5) * cell - o0 - fz
			for ix in range(x0, x1 + 1):
				var dx := (float(ix) + 0.5) * cell - o0 - fx
				if dx * dx + dz * dz < rr * rr:
					free[iz * N + ix] = 0
	# One labelling of the free cells (4-neighbour components) serves every
	# gate: a gate reaches what its own cell or its free neighbours touch.
	var comp := PackedInt32Array()
	comp.resize(N * N)
	comp.fill(-1)
	var ncomp := 0
	var todo := PackedInt32Array()
	for i0 in N * N:
		if free[i0] == 0 or comp[i0] != -1:
			continue
		comp[i0] = ncomp
		todo.resize(0)
		todo.append(i0)
		while not todo.is_empty():
			var c: int = todo[todo.size() - 1]
			todo.resize(todo.size() - 1)
			var cx := c % N
			if cx + 1 < N and free[c + 1] == 1 and comp[c + 1] == -1:
				comp[c + 1] = ncomp
				todo.append(c + 1)
			if cx > 0 and free[c - 1] == 1 and comp[c - 1] == -1:
				comp[c - 1] = ncomp
				todo.append(c - 1)
			if c + N < N * N and free[c + N] == 1 and comp[c + N] == -1:
				comp[c + N] = ncomp
				todo.append(c + N)
			if c - N >= 0 and free[c - N] == 1 and comp[c - N] == -1:
				comp[c - N] = ncomp
				todo.append(c - N)
		ncomp += 1
	var DX := [0, 1, -1, 0, 0]
	var DZ := [0, 0, 0, 1, -1]
	for g in gates:
		var sx := clampi(int((g.x + o0) / cell), 0, N - 1)
		var sz := clampi(int((g.z + o0) / cell), 0, N - 1)
		var mine := {}
		for k in 5:
			var nx: int = sx + DX[k]
			var nz: int = sz + DZ[k]
			if nx >= 0 and nz >= 0 and nx < N and nz < N and comp[nz * N + nx] >= 0:
				mine[comp[nz * N + nx]] = true
		for h in hubs:
			var hx := clampi(int((h.x + o0) / cell), 0, N - 1)
			var hz := clampi(int((h.z + o0) / cell), 0, N - 1)
			var reached := hx == sx and hz == sz
			for k in 5:
				var nx: int = hx + DX[k]
				var nz: int = hz + DZ[k]
				if nx >= 0 and nz >= 0 and nx < N and nz < N:
					if (nx == sx and nz == sz) or mine.has(comp[nz * N + nx]):
						reached = true
			if not reached:
				return false
	return true


## Length (m) of the shortest clear way from a to b round the region clouds
## (grid walk, 8 neighbours); INF when there is none.
static var _ring_cache := [{}, {}]
## Fill clouds stamp their real footprint at plane height (their drawn
## lobes, not a 0.9 r disc): the fill's clouds reach right up to the
## tunnels, and the measure must see the tunnel the pilot sees (vision:
## drawn = measured). A cell is shut if the cloud covers its centre or a
## point `clear` + a third of a cell off it.
static func _stamp_lobes(f: Dictionary, free: PackedByteArray, N: int, cell: float, o0: float, clear: float) -> void:
	var fp: Vector3 = f.pos
	var rr: float = float(f.radius) + clear
	var x0 := clampi(int((fp.x - rr + o0) / cell) - 1, 0, N - 1)
	var x1 := clampi(int((fp.x + rr + o0) / cell) + 1, 0, N - 1)
	var z0 := clampi(int((fp.z - rr + o0) / cell) - 1, 0, N - 1)
	var z1 := clampi(int((fp.z + rr + o0) / cell) + 1, 0, N - 1)
	var e := clear + cell * 0.35
	var offs := [Vector3.ZERO, Vector3(e, 0, 0), Vector3(-e, 0, 0), Vector3(0, 0, e), Vector3(0, 0, -e)]
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var i := iz * N + ix
			if free[i] == 0:
				continue
			var rel := Vector3((float(ix) + 0.5) * cell - o0 - fp.x, 0.0, (float(iz) + 0.5) * cell - o0 - fp.z)
			if rel.length() > rr:
				continue
			for o in offs:
				if CloudShape.inside(f, rel + o):
					free[i] = 0
					break


## True when the cloud's drawn lobes (plane height) keep `w` clear of every
## tunnel segment: points along each segment's centre line and both edges.
static func _fill_clear_of(f: Dictionary, segs: Array, w: float) -> bool:
	var fp: Vector3 = f.pos
	var r: float = float(f.radius)
	for sg in segs:
		var a: Vector3 = sg[0]
		var b: Vector3 = sg[1]
		a.y = 0.0
		b.y = 0.0
		if _seg_dist(a, b, Vector3(fp.x, 0.0, fp.z)) > r + w:
			continue
		var d := b - a
		var L := d.length()
		if L < 1.0:
			continue
		var u := d / L
		var side := Vector3(-u.z, 0.0, u.x) * w
		var n := maxi(2, int(L / (w * 0.5)))
		for k in n + 1:
			var p := a + d * (float(k) / float(n))
			for q in [p, p + side, p - side]:
				var rel: Vector3 = q - fp
				rel.y = 0.0
				if rel.length() < r and CloudShape.inside(f, rel):
					return false
	return true


## A disc's rock ring blocks its cells (openings stay free).
static func _stamp_belt(f: Dictionary, free: PackedByteArray, N: int, cell: float, o0: float, clear: float) -> void:
	for iz in N:
		for ix in N:
			var i := iz * N + ix
			if free[i] == 0:
				continue
			var p := Vector3((float(ix) + 0.5) * cell - o0, 0.0, (float(iz) + 0.5) * cell - o0)
			var rho := Vector2(p.x, p.z).length() - (BeltField.arc_shift(f, p) if f.get("stand", false) else 0.0)
			if rho > float(f.inner) - clear and rho < float(f.radius) + clear and BeltField.arc_k(f, p, clear) > 0.5:
				free[i] = 0 if not (f.has("split") and _in_gorge(f, p, cell)) else 1


const WAY_CORNER := 0.05   # what one corner of a way costs, system radii
const WAY_TIGHT := 15   # extra step cost beside a region (clear_way)
const ROUTE_N := 48   # cells across the route grid (2.2 R wide)


## The route grid's free cells (N x N, ROUTE_N): the play ring minus the
## region's clouds and rock. Shared by route_len and clear_way.
static func route_free(s: Dictionary, with_region := true, lo_frac := -1.0, clear := 1500.0) -> PackedByteArray:
	var R := radius_of(s)
	var lane: Array = s.features.filter(func(f): return f.get("region", "") == "lane" or BeltField.is_wall(f)) if with_region else []
	var N := ROUTE_N
	var cell := R * 2.2 / float(N)
	# The grid is shifted by an odd share of a cell: Outposts (0.55 R) and
	# other round positions would otherwise sit on cell borders and snap to
	# either side from one home to the next (float noise).
	var o0 := R * 1.1 + cell * 0.37
	var lo := inner_orbit(s) * 0.6 if lo_frac < 0.0 else R * lo_frac
	# Free cells, once: ring first, then each cloud stamps its own cells.
	var rk := "%.1f|%.1f" % [R, lo]
	if not _own(_ring_cache).has(rk):
		var ring := PackedByteArray()
		ring.resize(N * N)
		for iz in N:
			for ix in N:
				var px := (float(ix) + 0.5) * cell - o0
				var pz := (float(iz) + 0.5) * cell - o0
				var rho := sqrt(px * px + pz * pz)
				ring[iz * N + ix] = 0 if (rho > R * 1.08 or rho < lo) else 1
		if _own(_ring_cache).size() > 64:
			_own(_ring_cache).clear()
		_own(_ring_cache)[rk] = ring
	var free: PackedByteArray = (_own(_ring_cache)[rk] as PackedByteArray).duplicate()
	if with_region and s.get("turns", false):
		var a: Dictionary = WindArm.of(s).get("arm", {})
		for i in (N * N if not a.is_empty() else 0):
			if free[i] == 1 and WindArm.at(a, Vector3((float(i % N) + 0.5) * cell - o0, 0.0, (float(i / N) + 0.5) * cell - o0), WindArm.clock) > 0.0:
				free[i] = 0
	var mag := MagField.of(s) if with_region else {}
	if not mag.is_empty():
		for i in N * N:
			if free[i] == 1 and Vector2((float(i % N) + 0.5) * cell - o0, (float(i / N) + 0.5) * cell - o0).length() < float(mag.radius) + clear:
				free[i] = 0
	for f in lane:
		var fx: float = f.pos.x
		var fz: float = f.pos.z
		if str(f.get("shape", "")) == "fill":
			_stamp_lobes(f, free, N, cell, o0, clear)
			continue
		if BeltField.is_wall(f):
			_stamp_belt(f, free, N, cell, o0, clear)
			continue
		var rr: float = float(f.radius) * 0.9 + clear
		var x0 := clampi(int((fx - rr + o0) / cell) - 1, 0, N - 1)
		var x1 := clampi(int((fx + rr + o0) / cell) + 1, 0, N - 1)
		var z0 := clampi(int((fz - rr + o0) / cell) - 1, 0, N - 1)
		var z1 := clampi(int((fz + rr + o0) / cell) + 1, 0, N - 1)
		for iz in range(z0, z1 + 1):
			var dz := (float(iz) + 0.5) * cell - o0 - fz
			for ix in range(x0, x1 + 1):
				var dx := (float(ix) + 0.5) * cell - o0 - fx
				if dx * dx + dz * dz < rr * rr:
					free[iz * N + ix] = 0
	return free


const ROUTE_DX: Array[int] = [1, -1, 0, 0, 1, -1, 1, -1]
const ROUTE_DZ: Array[int] = [0, 0, 1, -1, 1, 1, -1, -1]
static func route_len(s: Dictionary, a: Vector3, b: Vector3, with_region := true, lo_frac := -1.0, clear := 1500.0, path_out = null) -> float:
	var R := radius_of(s)
	var N := ROUTE_N
	var cell := R * 2.2 / float(N)
	var o0 := R * 1.1 + cell * 0.37   # same grid as route_free
	var free := route_free(s, with_region, lo_frac, clear)
	var sx := clampi(int((a.x + o0) / cell), 0, N - 1)
	var sz := clampi(int((a.z + o0) / cell), 0, N - 1)
	var gx := clampi(int((b.x + o0) / cell), 0, N - 1)
	var gz := clampi(int((b.z + o0) / cell), 0, N - 1)
	var start := sz * N + sx
	var goal := gz * N + gx
	free[goal] = 1
	# A* with a bucket queue (steps 10 straight, 14 diagonal; octile distance
	# to the goal cell: never over the true cost).
	var dist := PackedInt32Array()
	dist.resize(N * N)
	dist.fill(1 << 30)
	var prev := PackedInt32Array()
	prev.resize(N * N)
	prev.fill(-1)
	dist[start] = 0
	var ax := absi(sx - gx)
	var az := absi(sz - gz)
	var cur := 10 * maxi(ax, az) + 4 * mini(ax, az)
	var last := cur
	var buckets := {cur: PackedInt32Array([start])}
	while cur <= last:
		if not buckets.has(cur):
			cur += 1
			continue
		var bk: PackedInt32Array = buckets[cur]
		if bk.is_empty():
			cur += 1
			continue
		var c: int = bk[-1]
		bk.resize(bk.size() - 1)
		var gc: int = dist[c]
		var cx := c % N
		var cz := c / N
		ax = absi(cx - gx)
		az = absi(cz - gz)
		if gc + 10 * maxi(ax, az) + 4 * mini(ax, az) < cur:
			continue   # stale entry
		if ax * ax + az * az <= 2:
			if path_out is Array:
				var at := c
				while at != -1:
					(path_out as Array).push_front(Vector3((float(at % N) + 0.5) * cell - o0, 0, (float(at / N) + 0.5) * cell - o0))
					at = prev[at]
			return float(gc) / 10.0 * cell
		for k in 8:
			var nx := cx + ROUTE_DX[k]
			var nz := cz + ROUTE_DZ[k]
			if nx < 0 or nz < 0 or nx >= N or nz >= N:
				continue
			var ni := nz * N + nx
			if free[ni] == 0:
				continue
			var nd := gc + (14 if k >= 4 else 10)
			if dist[ni] <= nd:
				continue
			dist[ni] = nd
			prev[ni] = c
			ax = absi(nx - gx)
			az = absi(nz - gz)
			var fi := nd + 10 * maxi(ax, az) + 4 * mini(ax, az)
			if buckets.has(fi):
				buckets[fi].append(ni)
			else:
				buckets[fi] = PackedInt32Array([ni])
				last = maxi(last, fi)
	return INF


## The way round (vision: CLEAR WAY arrow and bots), for a pilot stopped at a region's edge (CLEAR WAY arrow):
## corner points from a to b (system-local, y 0) that keep to open space, the
## last one is b. [] when there is no clear way. A start inside the cloud or
## rock leads out by the nearest open cell first. Pass a kept `free`
## (clear_way_free) when asking often.
static func clear_way_free(s: Dictionary) -> PackedByteArray:
	return route_free(s, true, maxf(inner_orbit(s) * 0.6, maxf(giant_zone(s), strange_wind(s)) * 1.03) / radius_of(s))


## The same grid for a ship that flies by itself: also round a dust cloud
## standing alone (no lane region). The generator's own checks leave it out,
## so no map changes.
static func fly_free(s: Dictionary) -> PackedByteArray:
	var free := clear_way_free(s)
	var cell := radius_of(s) * 2.2 / float(ROUTE_N)
	var o0 := radius_of(s) * 1.1 + cell * 0.37
	for f in s.features:
		if f.has("radius") and str(f.get("region", "")) == "" and not f.get("shell", false) and Phenomena.grit_cloud(s, f):
			_stamp_lobes(f, free, ROUTE_N, cell, o0, 1500.0)
	return free


const WAY_STEP: Array[int] = [1, -1, ROUTE_N, -ROUTE_N, ROUTE_N + 1, ROUTE_N - 1, -ROUTE_N + 1, -ROUTE_N - 1]
static func clear_way(s: Dictionary, a: Vector3, b: Vector3, free := PackedByteArray()) -> Array:
	if free.is_empty():
		free = clear_way_free(s)
	var N := ROUTE_N
	var cell := radius_of(s) * 2.2 / float(N)
	var o0 := radius_of(s) * 1.1 + cell * 0.37
	var from := _nearest_free(free, a, cell, o0)
	var to := _nearest_free(free, b, cell, o0)
	if from < 0 or to < 0:
		return []
	# Cells touching a region cost extra: where there is room the way keeps a
	# cell clear, or the dust brake catches a ship on the corners (clarity).
	var wide := _wide_free(free)
	# Breadth first from the goal (steps 10 / 14), then walk down from the start.
	var dist := PackedInt32Array()
	dist.resize(N * N)
	dist.fill(1 << 30)
	dist[to] = 0
	# Done once the start is reached: every cell on the way down is nearer.
	var ring := {0: PackedInt32Array([to])}
	var last := 0
	var cur := 0
	while cur <= last and cur < dist[from]:
		if not ring.has(cur):
			cur += 1
			continue
		for c: int in ring[cur]:
			if dist[c] != cur:
				continue
			var cx := c % N
			for k in 8:
				var ni := c + WAY_STEP[k]
				# The grid's rim is never free (the ring ends inside it).
				if ni < 0 or ni >= N * N or free[ni] == 0 or absi(ni % N - cx) > 1:
					continue
				var nd: int = cur + (10 if k < 4 else 14) + (0 if wide[ni] == 1 else WAY_TIGHT)
				if nd < dist[ni]:
					dist[ni] = nd
					last = maxi(last, nd)
					if ring.has(nd):
						ring[nd].append(ni)
					else:
						ring[nd] = PackedInt32Array([ni])
		ring.erase(cur)
		cur += 1
	if dist[from] >= 1 << 30:
		return []
	var cells: Array = [from]
	while cells[-1] != to:
		var c: int = cells[-1]
		var best := c
		var bd := 1 << 30
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var nx: int = c % N + dx
				var nz: int = c / N + dz
				if (dx == 0 and dz == 0) or nx < 0 or nz < 0 or nx >= N or nz >= N:
					continue
				var nd: int = dist[nz * N + nx] + (14 if dx != 0 and dz != 0 else 10)
				if dist[nz * N + nx] < dist[c] and nd < bd:
					bd = nd
					best = nz * N + nx
		if best == c:
			return []
		cells.append(best)
	var pts: Array = cells.map(func(c): return _on_gorge_line(s, Vector3((float(c % N) + 0.5) * cell - o0, 0, (float(c / N) + 0.5) * cell - o0), cell))
	var out: Array = []
	var fa := Vector3(a.x, 0, a.z)
	if not _cell_free(free, a, cell, o0):
		out.append(pts[0])
		fa = pts[0]
	# Straighten: from each corner to the farthest cell in clear sight, never
	# hugging a region more than the walked way does.
	var walls: Array = s.features.filter(func(f): return BeltField.is_wall(f))
	var tight := PackedInt32Array([0])
	for c in cells:
		tight.append(tight[-1] + (1 - wide[c]))
	# Fewest corners first, then the shortest: every corner costs WAY_CORNER
	# system radii of extra way (vision: a way home must be easy to follow).
	var n := pts.size()
	var pen := WAY_CORNER * radius_of(s)
	var cost := PackedFloat32Array()
	cost.resize(n)
	cost.fill(INF)
	cost[0] = 0.0
	var prev := PackedInt32Array()
	prev.resize(n)
	for i in n - 1:
		var p0: Vector3 = fa if i == 0 else pts[i]
		for k in range(n - 1, i, -1):
			var c := cost[i] + pen + p0.distance_to(pts[k])
			if c >= cost[k] or c >= cost[n - 1]:
				continue
			if k == i + 1 or (_line_free(free, p0, pts[k], cell, o0) and not _line_in_wall(walls, p0, pts[k]) and _line_tight(wide, p0, pts[k], cell, o0) <= tight[k + 1] - tight[i] + 3):
				cost[k] = c
				prev[k] = i
	var back: Array = []
	var at := n - 1
	while at > 0:
		back.append(pts[at])
		at = prev[at]
	back.reverse()
	out.append_array(back)
	if not out.is_empty() and out[-1].distance_to(Vector3(b.x, 0, b.z)) < cell * 1.5:
		out.pop_back()
	out.append(Vector3(b.x, 0, b.z))
	for f in walls:
		if f.has("split"):
			out = _through_gorge(f, Vector3(a.x, 0, a.z), out)
	return out


## A way between the halves of a broken planet goes straight down the middle,
## from before them to behind them: cut slantwise it shaved one by 70 m.
static func _through_gorge(f: Dictionary, a: Vector3, way: Array) -> Array:
	var c: Dictionary = f.split
	# A cruising ship needs some 25 km to settle on a new course: it turns onto
	# the middle line before the bank, not between the halves.
	var on := func(p: Vector3) -> float: return (p - (c.at as Vector3)).dot(c.dir)
	var from: float = on.call(a)
	var to: float = on.call(way[-1])
	var least := float(c.body) + 3000.0
	if absf(from) < least or absf(to) < least or from * to > 0.0:
		return way
	# It meets the line as far out as it can: what the turn carries it past the
	# line it has made good again before the rock.
	var ends := []
	for e: Array in [[from, a], [to, way[-1]]]:
		var out_at := least
		var sharp := INF
		for far: float in [22000.0, 16000.0, 11000.0, 6000.0]:
			var deep := minf(float(f.width) * 0.5 + far, absf(e[0]) - 3000.0)
			var q: Vector3 = (c.at as Vector3) + c.dir * signf(e[0]) * deep
			if deep <= least or (far > 6000.0 and _line_in_wall([f], e[1], q)):
				continue
			# (Never back the way it came to get there.)
			var turn := ((q - (e[1] as Vector3)) * Vector3(1, 0, 1)).angle_to(c.dir * -signf(e[0]))
			if turn < sharp - 0.15 and (sharp == INF or sharp > PI / 3.0):
				out_at = deep
				sharp = turn
		ends.append(out_at)
	# (Off to one side the bank bends: only what lies in the opening itself.)
	var out: Array = []
	var done := false
	for p in way:
		var x: float = on.call(p)
		if not done and x * from < 0.0:
			out.append(c.at + c.dir * float(ends[0]) * signf(from))
			out.append(c.at - c.dir * float(ends[1]) * signf(from))
			done = true
		if absf(x) > float(ends[int(x * from < 0.0)]) + 4000.0 or p == way[-1]:
			out.append(p)
	# No corner just before the turn into the opening: one turn, from far off.
	var into := out.find_custom(func(p): return on_gorge_line(f, p))
	if into > 0 and (out[into - 1] as Vector3).distance_to(out[into]) < 20000.0 and not _line_in_wall([f], a if into == 1 else out[into - 2], out[into]):
		out.remove_at(into - 1)
	return out


## Is the straight line from a to b open (route grid)?
static func line_clear(s: Dictionary, a: Vector3, b: Vector3, free: PackedByteArray) -> bool:
	var cell := radius_of(s) * 2.2 / float(ROUTE_N)
	var o0 := radius_of(s) * 1.1 + cell * 0.37
	return _cell_free(free, a, cell, o0) and _line_free(free, a, b, cell, o0) and not _line_in_wall(s.features.filter(func(f): return BeltField.is_wall(f)), a, b)


## Does the line from a to b cut a standing belt or ring? The route grid's
## cells are 5-14 km, so a line beside a band could shave its edge.
static func _line_in_wall(walls: Array, a: Vector3, b: Vector3) -> bool:
	if walls.is_empty():
		return false
	var n := maxi(1, int(ceil(a.distance_to(b) / 1000.0)))
	for k in range(1, n):
		var p := a.lerp(b, float(k) / n)
		var d := Vector2(p.x, p.z).length()
		for f in walls:
			var q := d - BeltField.arc_shift(f, p)
			if q > float(f.inner) - 300.0 and q < float(f.radius) + 300.0 and BeltField.arc_k(f, p) > 0.2:
				return true
	return false


static func _cell_free(free: PackedByteArray, p: Vector3, cell: float, o0: float) -> bool:
	var ix := int(floor((p.x + o0) / cell))
	var iz := int(floor((p.z + o0) / cell))
	return ix >= 0 and iz >= 0 and ix < ROUTE_N and iz < ROUTE_N and free[iz * ROUTE_N + ix] == 1


static func _line_free(free: PackedByteArray, a: Vector3, b: Vector3, cell: float, o0: float) -> bool:
	var n := maxi(1, int(ceil(a.distance_to(b) / (cell * 0.4))))
	for k in range(1, n + 1):
		var p := a.lerp(b, float(k) / n)
		var ix := int(floor((p.x + o0) / cell))
		var iz := int(floor((p.z + o0) / cell))
		if ix < 0 or iz < 0 or ix >= ROUTE_N or iz >= ROUTE_N or free[iz * ROUTE_N + ix] == 0:
			return false
	return true


## Free cells whose eight neighbours are free too.
static func _wide_free(free: PackedByteArray) -> PackedByteArray:
	# Along the rows, then along the columns: the same as all eight at once.
	var N := ROUTE_N
	var rows := free.duplicate()
	for i in free.size():
		if free[i] == 0:
			var x := i % N
			if x > 0:
				rows[i - 1] = 0
			if x < N - 1:
				rows[i + 1] = 0
	var out := rows.duplicate()
	for i in rows.size():
		if rows[i] == 0:
			if i >= N:
				out[i - N] = 0
			if i + N < N * N:
				out[i + N] = 0
	return out


## Cells of the line from a to b that touch a region.
static func _line_tight(wide: PackedByteArray, a: Vector3, b: Vector3, cell: float, o0: float) -> int:
	var n := maxi(1, int(ceil(a.distance_to(b) / (cell * 0.4))))
	var hit := {}
	for k in range(0, n + 1):
		var p := a.lerp(b, float(k) / n)
		if not _cell_free(wide, p, cell, o0):
			hit[Vector2i(int(floor((p.x + o0) / cell)), int(floor((p.z + o0) / cell)))] = true
	return hit.size()


static func _nearest_free(free: PackedByteArray, p: Vector3, cell: float, o0: float) -> int:
	if _cell_free(free, p, cell, o0):   # its own cell's middle is the nearest
		return int(floor((p.z + o0) / cell)) * ROUTE_N + int(floor((p.x + o0) / cell))
	var best := -1
	var bd := INF
	for i in free.size():
		if free[i] == 1:
			var d := Vector2((float(i % ROUTE_N) + 0.5) * cell - o0 - p.x, (float(i / ROUTE_N) + 0.5) * cell - o0 - p.z).length_squared()
			if d < bd:
				bd = d
				best = i
	return best


## Share of the play disc (inner orbit .. system radius, seen from above)
## inside a cloud region or a belt band.
## region_coverage's cells as a mask (1 = in the play ring, 2 = covered).
static func _cover_mask(s: Dictionary, grid: int, lo_frac := -1.0) -> PackedByteArray:
	return _cover_cells(s, grid, inner_orbit(s) if lo_frac < 0.0 else radius_of(s) * lo_frac)


static var _cover_ring := [{}, {}]
static func _cover_cells(s: Dictionary, grid: int, lo: float) -> PackedByteArray:
	var R := radius_of(s)
	var rk := "%d|%f|%f" % [grid, R, lo]
	if not _own(_cover_ring).has(rk):
		var ring := PackedByteArray()
		ring.resize(grid * grid)
		for iz in grid:
			for ix in grid:
				var d := Vector2(((ix + 0.5) / float(grid) * 2.0 - 1.0) * R, ((iz + 0.5) / float(grid) * 2.0 - 1.0) * R).length()
				if d <= R and d >= lo:
					ring[iz * grid + ix] = 1
		if _own(_cover_ring).size() > 64:
			_own(_cover_ring).clear()
		_own(_cover_ring)[rk] = ring
	var m: PackedByteArray = (_own(_cover_ring)[rk] as PackedByteArray).duplicate()
	var step := 2.0 * R / float(grid)
	for f in s.features:
		if f.kind == "belt" or f.get("disc_ring", false):
			for i in grid * grid:
				if m[i] == 1:
					var p := Vector3((i % grid + 0.5) / float(grid) * 2.0 - 1.0, 0.0, (i / grid + 0.5) / float(grid) * 2.0 - 1.0) * R
					var d := Vector2(p.x, p.z).length() - (BeltField.arc_shift(f, p) if f.has("split") else 0.0)
					if d > float(f.inner) and d < float(f.radius) and BeltField.arc_k(f, p) > 0.5:
						m[i] = 2
		if f.has("arm"):
			for i in grid * grid:
				if m[i] == 1 and WindArm.at(f.arm, Vector3((i % grid + 0.5) / float(grid) * 2.0 - 1.0, 0.0, (i / grid + 0.5) / float(grid) * 2.0 - 1.0) * R, WindArm.clock) > 0.5:
					m[i] = 2
		if CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion") and str(f.kind) != "radiation_belt":
			# The same test as CloudShape.inside at the cloud's own height,
			# its lobes fetched once.
			var lobes: Array = CloudShape.lobes(f)
			var fr: float = f.radius
			var at := Vector3(f.pos.x, 0.0, f.pos.z)
			for iz in range(clampi(int((at.z - fr + R) / step) - 1, 0, grid), clampi(int((at.z + fr + R) / step) + 2, 0, grid)):
				for ix in range(clampi(int((at.x - fr + R) / step) - 1, 0, grid), clampi(int((at.x + fr + R) / step) + 2, 0, grid)):
					var i := iz * grid + ix
					if m[i] != 1:
						continue
					var rel := Vector3((ix + 0.5) / float(grid) * 2.0 - 1.0, 0.0, (iz + 0.5) / float(grid) * 2.0 - 1.0) * R - at
					if rel.length() > fr:
						continue
					for l in lobes:
						if ((l.inv as Basis) * (rel - (l.c as Vector3))).length() < CloudShape.SOFT:
							m[i] = 2
							break
	return m


## Fast stand-in for region_coverage (lane clouds as discs of 0.85 r) for
## screening many tries; the real measure decides afterwards.
static func _cover_quick(lane: Array, R: float, lo: float, grid: int) -> float:
	var m := _cover_cells({"radius": R, "features": []}, grid, lo)
	var n := m.count(1)
	var step := 2.0 * R / float(grid)
	for f in lane:
		var rr: float = float(f.radius) * 0.72
		for iz in range(clampi(int((f.pos.z - rr + R) / step) - 1, 0, grid), clampi(int((f.pos.z + rr + R) / step) + 2, 0, grid)):
			var dz: float = ((iz + 0.5) / float(grid) * 2.0 - 1.0) * R - f.pos.z
			for ix in range(clampi(int((f.pos.x - rr + R) / step) - 1, 0, grid), clampi(int((f.pos.x + rr + R) / step) + 2, 0, grid)):
				var dx: float = ((ix + 0.5) / float(grid) * 2.0 - 1.0) * R - f.pos.x
				if dx * dx + dz * dz < rr * rr:
					m[iz * grid + ix] = 0
	var hit := n - m.count(1)
	return float(hit) / maxf(n, 1)


static func region_coverage(s: Dictionary, grid := 32, lo_frac := -1.0) -> float:
	var R := radius_of(s)
	var lo := inner_orbit(s) if lo_frac < 0.0 else R * lo_frac
	var heat_r := 0.0
	if is_giant(str(s.get("type", ""))) and s.get("homes", []).is_empty():
		heat_r = giant_zone(s)
		if lo_frac < 0.0:
			lo = float(star_of(s).kill)   # the giant's zone is play (harvest behind a shield arc)
	var m := _cover_cells(s, grid, lo)
	if heat_r > 0.0:
		for i in m.size():
			if m[i] == 1 and Vector2((i % grid + 0.5) / float(grid) * 2.0 - 1.0, (i / grid + 0.5) / float(grid) * 2.0 - 1.0).length() * R < heat_r:
				m[i] = 2
	var hit := m.count(2)
	var n := hit + m.count(1)
	return float(hit) / maxf(n, 1)



static func _blocks_lines(f: Dictionary, gates: Array, targets: Array) -> bool:
	for gg in gates:
		if (f.pos as Vector3).distance_to(gg) < float(f.radius) + 3000.0:
			return true
		for tgt in targets:
			if _seg_dist(gg, tgt, f.pos) < float(f.radius) + 1500.0:
				return true
	return false


static func _add_feature(s: Dictionary, rng: RandomNumberGenerator, kind: String, settings: Dictionary, reach: float) -> void:
	var f := {"kind": kind}
	match kind:
		"nebula_emission", "nebula_dark", "nebula_ion":
			f.radius = rng.randf_range(0.12, 0.2) * radius_of(s) * Space.CLOUD_SHARE
			f.pos = _free_point(s, rng, maxf(reach, inner_orbit(s) * 0.6) + f.radius * 0.6, maxf(16000.0 * _k(s), radius_of(s) * 0.85) - f.radius * 0.3, 0.0, 0.7)
		"dust":
			f.radius = rng.randf_range(0.08, 0.15) * radius_of(s) * Space.CLOUD_SHARE
			f.pos = _free_point(s, rng, maxf(reach, inner_orbit(s) * 0.6) + f.radius * 0.6, maxf(16000.0 * _k(s), radius_of(s) * 0.85) - f.radius * 0.3, 200.0, 0.8)
		"radiation":
			f.radius = rng.randf_range(0.05, 0.1) * radius_of(s) * Space.CLOUD_SHARE
			f.pos = _free_point(s, rng, maxf(reach, inner_orbit(s) * 0.6) + f.radius * 0.6, maxf(16000.0 * _k(s), radius_of(s) * 0.85) - f.radius * 0.3, 400.0, 0.8)
		"ion_storm":
			# A storm cell drifting on a slow circle around the star.
			f.radius = rng.randf_range(0.06, 0.1) * radius_of(s) * Space.CLOUD_SHARE
			f.orbit = rng.randf_range(maxf(maxf(reach, inner_orbit(s) * 0.6) + f.radius, 5000.0), maxf(15000.0 * _k(s), radius_of(s) * 0.8))
			f.phase = rng.randf() * TAU
			f.w = rng.randf_range(4.0, 9.0) / f.orbit * (1.0 if rng.randf() < 0.5 else -1.0)
			f.y = rng.randf_range(-300.0, 300.0)
			f.pos = Vector3(cos(f.phase), 0, sin(f.phase)) * f.orbit + Vector3(0, f.y, 0)
		"comet":
			var d := rng.randf_range(maxf(reach + 2000.0, 5000.0), 14000.0 * _k(s))
			var a := rng.randf_range(0, TAU)
			var normal := Vector3(cos(a), 0, sin(a))
			var span := 2.0 * sqrt(maxf(1.0, (19500.0 * _k(s)) ** 2 - d * d))
			f.motion = {"line": true, "p0": normal * d + Vector3(0, rng.randf_range(-400, 400), 0), "dir": normal.cross(Vector3.UP).normalized() * (1.0 if rng.randf() < 0.5 else -1.0),
				"speed": rng.randf_range(110.0, 170.0), "span": span, "ph": rng.randf() * span}
			f.radius = rng.randf_range(50.0, 90.0)
			# Tail grows with the system (space-big: read from arrival). It
			# points away from the star (Gen.comet_back); drawn = harvestable.
			f.tail = radius_of(s) * COMET_TAIL
			f.tail_w = radius_of(s) * COMET_WIDE
			f.pos = line_pos(f.motion, 0.0)
		"antimatter":
			f.radius = 60.0
			f.blast = 450.0
			f.pos = _free_point(s, rng, reach + 2000.0, 15000.0 * _k(s), 600.0, 0.9)
		"dark_knot":
			f.radius = Phenomena.LENS_R
			f.pull = rng.randf_range(4.0, 7.0)
			f.pos = _free_point(s, rng, reach + Phenomena.LENS_R, 15000.0 * _k(s), Phenomena.LENS_R, 0.8)
		"cosmic_string":
			var d := rng.randf_range(maxf(reach + 2500.0, 4000.0), 12000.0 * _k(s))
			var a := rng.randf_range(0, TAU)
			var normal := Vector3(cos(a), 0, sin(a))
			var dir := normal.cross(Vector3.UP).normalized()
			var half := rng.randf_range(4000.0, 7000.0)
			var mid := normal * d + Vector3(0, rng.randf_range(-200, 200), 0)
			f.a = mid - dir * half
			f.b = mid + dir * half
			f.pos = mid
			f.radius = half
		"derelict":
			f.radius = rng.randf_range(250.0, 400.0)
			f.pos = _free_point(s, rng, reach + 1500.0, 16000.0 * _k(s), 500.0, 0.85)
			f.wrecks = rng.randi_range(3, 6)
			f.drones = rng.randf() < 0.4
			# Salvage: iron scraps around the hulks.
			_add_pocket(s, rng, f.pos, "ferrite", true, rng.randi_range(3, 6), settings, TYPES[s.type])
			s.pockets[-1].kind = "iron"
		"strangelet":
			f.radius = rng.randf_range(350.0, 650.0)
			f.orbit = rng.randf_range(reach + 1500.0, 14000.0 * _k(s))
			f.phase = rng.randf() * TAU
			f.w = rng.randf_range(3.0, 6.0) / f.orbit * (1.0 if rng.randf() < 0.5 else -1.0)
			f.y = rng.randf_range(-250.0, 250.0)
			f.pos = Vector3(cos(f.phase), 0, sin(f.phase)) * f.orbit + Vector3(0, f.y, 0)
		"lagrange":
			f.radius = 900.0
			f.pos = _free_point(s, rng, reach + 1500.0, reach + 5000.0, 600.0, 1.0)
			_add_pocket(s, rng, f.pos, "ferrite", true, 7, settings, TYPES[s.type])
			_add_pocket(s, rng, f.pos + Vector3(300, 0, 200), "lumen" if TYPES[s.type].mats.has("lumen") else "ferrite", true, 5, settings, TYPES[s.type])
		"dyson_plates":
			# Shell plates on a ring outside the heat band (solid cover).
			f.radius = reach + 2500.0
			f.pos = Vector3.ZERO
			f.plates = []
			var count := rng.randi_range(12, 18)
			for k in count:
				var a := TAU * k / count + rng.randf_range(-0.12, 0.12)
				var tilt := rng.randf_range(-0.25, 0.25)
				var pp: Vector3 = Vector3(cos(a), sin(tilt), sin(a)) * float(f.radius)
				f.plates.append({"pos": pp, "size": rng.randf_range(260.0, 420.0), "yaw": a})
			for pl in f.plates:
				if rng.randf() < 0.45:
					_add_pocket(s, rng, pl.pos * 1.06, "ferrite", true, rng.randi_range(3, 5), settings, TYPES[s.type])
		"gas_flash":
			f.pos = Vector3.ZERO
			f.radius = 0.0
		"companion":
			# A star orbiting the compact star, losing gas to it. Doomed ones
			# (black holes) spiral in and are torn apart.
			f.radius = rng.randf_range(450.0, 700.0)
			f.orbit = maxf(reach + f.radius * 2.6 + 1500.0, 5000.0)
			var st0 := star_of(s)
			if str(st0.kind) == "hole" and s.type != "wide_binary":
				# Space scale (art): the companion sits outside the hole's
				# drawn disc (x1.3), so a fed disc is not clamped to a ring;
				# its star scales like the worlds.
				f.radius *= Space.planet(str(s.type))
				var disc: float = PhenomenaArt.disc_radius(float(st0.heat), int(s.get("disc_seed", s.id)), str(s.type))
				f.orbit = minf(maxf(f.orbit + f.radius * 1.6, disc * 1.3 + f.radius * 2.0), radius_of(s) * 0.82)
			f.phase = rng.randf() * TAU
			f.w = rng.randf_range(10.0, 16.0) / f.orbit
			f.y = 0.0
			f.kill = f.radius * 1.15
			f.heat = f.radius * 2.0
			f.dps = 45.0
			f.t_end = rng.randf_range(1800.0, 2700.0)
			f.r_end = reach * 0.5
			f.pos = Vector3(cos(f.phase), 0, sin(f.phase)) * f.orbit
			if s.type == "wide_binary":
				# S-type binary: the second sun sits far out with its own
				# worlds; such pairs take thousands of years per orbit, so
				# it does not move in a match. A full star, no gas stream.
				f.wide = true
				f.radius = rng.randf_range(500.0, 800.0)
				f.kill = f.radius * 1.15
				f.heat = f.radius * 2.6
				f.dps = 60.0
				f.w = 0.0
				for attempt in 30:
					f.phase = rng.randf() * TAU
					f.orbit = radius_of(s) * rng.randf_range(0.5, 0.62)
					f.pos = Vector3(cos(f.phase), 0, sin(f.phase)) * f.orbit
					if is_free(s, f.pos, f.heat + 1500.0):
						break
				if s.has("twin"):
					var c: Vector3 = s.twin
					f.phase = atan2(c.z, c.x)
					f.orbit = c.length()
					f.pos = c
					f.radius = TWIN_SUN
					f.kill = f.radius * 1.15
					f.heat = f.radius * 2.2
				s.keep.append([f.pos, f.heat + 1500.0])
			else:
				s.keep.append([Vector3.ZERO, f.orbit + f.heat + 500.0])
		"primordial_bh":
			var d := rng.randf_range(maxf(reach + 2500.0, 5000.0), 14000.0 * _k(s))
			var a := rng.randf_range(0, TAU)
			var normal := Vector3(cos(a), 0, sin(a))
			var span := 2.0 * sqrt(maxf(1.0, (19500.0 * _k(s)) ** 2 - d * d))
			f.motion = {"line": true, "p0": normal * d + Vector3(0, rng.randf_range(-200, 200), 0), "dir": normal.cross(Vector3.UP).normalized(),
				"speed": rng.randf_range(12.0, 25.0), "span": span, "ph": rng.randf() * span}
			f.radius = 1600.0
			f.kill = 150.0
			f.pos = line_pos(f.motion, 0.0)
		"wandering_bh", "rogue_planet":
			# G: rare wanderers. A stellar-mass black hole or a world flung
			# out of its own system, crossing this one on a straight line.
			var d := rng.randf_range(maxf(reach + 3000.0, 6000.0), 14000.0 * _k(s))
			var a := rng.randf_range(0, TAU)
			var normal := Vector3(cos(a), 0, sin(a))
			var span := 2.0 * sqrt(maxf(1.0, (19500.0 * _k(s)) ** 2 - d * d))
			f.motion = {"line": true, "p0": normal * d + Vector3(0, rng.randf_range(-150, 150), 0), "dir": normal.cross(Vector3.UP).normalized(),
				"speed": rng.randf_range(6.0, 12.0), "span": span, "ph": rng.randf() * span}
			if kind == "wandering_bh":
				f.radius = 5000.0   # where its pull is felt
				f.kill = 450.0
			else:
				f.radius = rng.randf_range(700.0, 1400.0)
				f.seed = rng.randi()
			f.pos = line_pos(f.motion, 0.0)
		_:
			return
	s.features.append(f)


## A cosmic string is a road (vision 23 Dec: ride the string): it runs straight
## from near one gate to near another, through clouds but clear of stars,
## worlds and belts. It hangs STRING_Y over the line between them, so ships on
## that line are not cut. With no such pair it runs from a gate as far as it can.
const STRING_Y := 400.0
const STRING_GAP := 5000.0      # from the gate to the string's end
static func _lay_strings(s: Dictionary) -> void:
	for f in s.features:
		if str(f.kind) != "cosmic_string" or s.jumps.is_empty():
			continue
		var R := radius_of(s)
		var gates: Array = s.jumps.keys()
		var best := [0.0, Vector3.ZERO, Vector3.ZERO, []]
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				var a := _flat(s.jumps[gates[i]])
				var b := _flat(s.jumps[gates[j]])
				var along := (b - a).normalized()
				a += along * STRING_GAP
				b -= along * STRING_GAP
				if a.distance_to(b) > best[0] and _string_free(s, a, b):
					best = [a.distance_to(b), a, b, [int(gates[i]), int(gates[j])]]
		if best[0] <= 0.0:
			for gid in gates:
				var a := _flat(s.jumps[gid])
				for k in 72:
					var b := Vector3(cos(TAU * k / 72.0), 0.0, sin(TAU * k / 72.0)) * R * 0.9
					var from := a + (b - a).normalized() * STRING_GAP
					if from.distance_to(b) > best[0] and _string_free(s, from, b):
						best = [from.distance_to(b), from, b, [int(gid)]]
		if best[0] <= 0.0:
			continue
		# At the gates' own heights.
		var ya: float = (s.jumps[best[3][0]] as Vector3).y
		var yb: float = (s.jumps[best[3][1]] as Vector3).y if best[3].size() > 1 else 0.0
		f["a"] = best[1] + Vector3(0, ya + STRING_Y, 0)
		f["b"] = best[2] + Vector3(0, yb + STRING_Y, 0)
		f["pos"] = (f.a + f.b) * 0.5
		f["radius"] = best[0] * 0.5
		f["gates"] = best[3]
		# Beyond the ways people fly it is only scenery (_cool_usable).
		var near := INF
		for w in trips(s):
			for k in w.size() - 1:
				var q := Geometry3D.get_closest_points_between_segments(_flat(f.a), _flat(f.b), w[k], w[k + 1])
				near = minf(near, q[0].distance_to(q[1]))
		if near > NEAR_WAY[1]:
			f["gates"] = []


## A wandering black hole is a sling (vision 23 Dec): it stands beside a way
## that ships fly anyway, as near the middle between two gates as there is
## room, so passing it close is a choice on every trip.
const HOLE_K := 0.028            # its horizon, in system radii
const HOLE_KILL := [1800.0, 6000.0]
const HOLE_PULL_R := 8.0         # its pull is felt this many horizons out
const HOLE_SIDE := 3.6           # horizons beside the way: ships there graze its band, closer is a choice
static func _lay_holes(s: Dictionary) -> void:
	for f in s.features:
		if str(f.kind) != "wandering_bh" or s.jumps.is_empty():
			continue
		var R := radius_of(s)
		var kill := clampf(R * HOLE_K, HOLE_KILL[0], HOLE_KILL[1])
		var gates: Array = s.jumps.values()
		var ends: Array = []
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				ends.append([_flat(gates[i]), _flat(gates[j]), ((gates[i] as Vector3).y + (gates[j] as Vector3).y) * 0.5])
		if ends.is_empty():
			ends.append([_flat(gates[0]), -_flat(gates[0]) * 0.8, (gates[0] as Vector3).y * 0.5])
		var free := clear_way_free(s)
		var best := INF
		for e in ends:
			var at: Vector3 = e[0]
			for w in clear_way(s, e[0], e[1], free):
				var to := _flat(w)
				var n := int(at.distance_to(to) / (kill * 2.0)) + 1
				for k in n:
					var q := at.lerp(to, float(k) / n)
					var side := (to - at).normalized().cross(Vector3.UP) * kill * HOLE_SIDE
					for p: Vector3 in [q + side, q - side]:
						# How uneven its place is between the two gates.
						var off := absf(p.distance_to(e[0]) - p.distance_to(e[1])) / R
						if off < best and _hole_room(s, p, kill):
							best = off
							f["motion"]["p0"] = p + Vector3(0, e[2], 0)   # at the height ships pass there
							f["between"] = [e[0], e[1]]
				at = to
		if best == INF:
			f["motion"]["p0"] = (f.motion.p0 as Vector3).normalized() * R * 0.75
		# It drifts, but stays there for the match.
		f["motion"]["speed"] = 2.0
		f["motion"]["ph"] = float(f.motion.span) * 0.5
		f["kill"] = kill
		f["radius"] = kill * HOLE_PULL_R
		f["pos"] = f.motion.p0


## A rogue planet is a moving hiding place (vision 23 Dec): it crosses the
## whole system from beside one gate to beside another in ROGUE_CROSS s, and
## comes back in on the far side.
const ROGUE_K := 0.03            # its radius, in system radii
const ROGUE_R := [2000.0, 6500.0]
const ROGUE_CROSS := 480.0       # s from gate to gate
static func _lay_rogues(s: Dictionary) -> void:
	for f in s.features:
		if str(f.kind) != "rogue_planet" or s.jumps.is_empty():
			continue
		var R := radius_of(s)
		var r := clampf(R * ROGUE_K, ROGUE_R[0], ROGUE_R[1])
		var side := r * 2.0 + 3000.0   # clear of the gates themselves
		var ids: Array = s.jumps.keys()
		var best: Array = []
		var longest := 0.0
		for i in ids.size():
			for j in ids.size():
				if i == j:
					continue
				var a := _flat(s.jumps[ids[i]])
				var b := _flat(s.jumps[ids[j]])
				var across := (b - a).normalized().cross(Vector3.UP) * side
				if a.distance_to(b) > longest and _string_free(s, a + across, b + across, r + 1000.0):
					longest = a.distance_to(b)
					best = [a + across, b + across, [int(ids[i]), int(ids[j])]]
		if best.is_empty():
			# Not from gate to gate: past one gate, as far as there is room.
			var a := _flat(s.jumps[ids[0]])
			for k in 72:
				var b := Vector3(cos(TAU * k / 72.0), 0.0, sin(TAU * k / 72.0)) * R * 1.1
				var across := (b - a).normalized().cross(Vector3.UP) * side
				if a.distance_to(b) > longest and _string_free(s, a + across, b, r + 1000.0):
					longest = a.distance_to(b)
					best = [a + across, b, [int(ids[0])]]
		f["radius"] = r
		if best.is_empty():
			f["pos"] = line_pos(f.motion, 0.0)
			continue
		var dir: Vector3 = (best[1] - best[0]).normalized()
		var over := R * 0.5          # in from and out to the empty rim
		var span := longest + over * 2.0
		var y: float = ((s.jumps[best[2][0]] as Vector3).y + ((s.jumps[best[2][1]] as Vector3).y if best[2].size() > 1 else 0.0)) * 0.5
		f["motion"] = {"line": true, "p0": (best[0] + best[1]) * 0.5 + Vector3(0, y, 0), "dir": dir, "speed": longest / ROGUE_CROSS, "span": span, "ph": over * 0.8}
		f["gates"] = best[2]
		f["pos"] = line_pos(f.motion, 0.0)


## Small useful things lie beside the ways people fly (vision 24 Dec: on one
## galaxy in three nobody would ever have passed the only cool thing there is):
## NEAR_WAY from the nearest clear way, never on one, in open space, and as
## evenly between the gates as that allows. At home: as near HOME_NEAR from the
## Outpost as there is room, so it is as far for every team.
const NEAR_WAY := [8000.0, 20000.0]
const HOME_NEAR := 0.3           # system radii
const NEAR_ROOM := {"antimatter": 1500.0, "derelict": 1500.0}   # m round it that stay free
static func _lay_near(s: Dictionary) -> void:
	var taken: Array = []
	var ways: Array = []
	for f in s.features:
		if not NEAR_ROOM.has(str(f.kind)):
			continue
		if ways.is_empty():
			ways = trips(s)
		var p = near_trip(s, ways, NEAR_ROOM[str(f.kind)], taken)
		if p == null:
			continue
		var by: Vector3 = p - (f.pos as Vector3)
		for n in s.pockets.size():
			if (s.pockets[n].pos as Vector3).distance_to(f.pos) < 1.0:   # a wreck's own scrap
				_move_pocket(s, n, by)
		f.pos = p
		taken.append(p)


## Every way people fly here: gate to gate and Outpost to gate, each by the
## open way, as points from end to end.
static func trips(s: Dictionary) -> Array:
	var ends: Array = s.get("outposts", {}).values() + s.jumps.values()
	var free := clear_way_free(s)
	var out: Array = []
	for i in ends.size():
		for k in range(i + 1, ends.size()):
			out.append(([ends[i]] + clear_way(s, ends[i], ends[k], free) + [ends[k]]).map(func(q): return _flat(q)))
	return out


## m from p to the nearest of these ways.
static func off_trip(ways: Array, p: Vector3) -> float:
	var near := INF
	for w in ways:
		for k in w.size() - 1:
			near = minf(near, Geometry3D.get_closest_point_to_segment(p, w[k], w[k + 1]).distance_to(p))
	return near


## A free spot beside the ways (null: none), `room` clear all round and well
## away from `taken`.
static func near_trip(s: Dictionary, ways: Array, room: float, taken: Array) -> Variant:
	var home: Array = s.get("outposts", {}).values()
	for least in [NEAR_WAY[0], NEAR_WAY[0] * 0.5]:
		var best = null
		var score := INF
		for w in ways:
			for k in w.size() - 1:
				var a: Vector3 = w[k]
				var b: Vector3 = w[k + 1]
				if a.distance_to(b) < 100.0:
					continue
				var side := (b - a).normalized().cross(Vector3.UP)
				var n := clampi(int(a.distance_to(b) / 6000.0), 1, 16)
				for q in n:
					for off in [1.15, -1.15, 1.6, -1.6, 2.2, -2.2]:
						var p: Vector3 = a.lerp(b, (q + 0.5) / n) + side * least * off
						if p.length() > radius_of(s) * 0.92 or taken.any(func(o): return p.distance_to(o) < 12000.0):
							continue
						var far: Array = s.jumps.values().map(func(j): return _flat(j).distance_to(p))
						if far.is_empty() or far.min() < 7000.0:
							continue
						var sc: float = absf(home[0].distance_to(p) - radius_of(s) * HOME_NEAR) if not home.is_empty() else far.max() - far.min()
						if sc >= score or not _string_free(s, p, p, room + 1000.0) or not is_free(s, p, room) or off_trip(ways, p) < least:
							continue
						if LandingSites.in_cloud(s, p):
							continue
						score = sc
						best = p
		if best != null:
			return best
	return null


## One plate of a dead swarm still works (vision 23 Dec): a sheet far bigger
## than the torn ones, beside a way people fly (near_trip), else just outside
## their ring, as evenly between the gates as there is room. Ships that stay close to it get their batteries filled.
const PLATE_K := 0.012           # its width, in system radii
const PLATE_SIZE := [1200.0, 4000.0]
static func _lay_plates(s: Dictionary) -> void:
	for f in s.features:
		if str(f.kind) != "dyson_plates":
			continue
		f.plates = f.plates.filter(func(pl): return not pl.get("live", false))
		var size := clampf(radius_of(s) * PLATE_K, PLATE_SIZE[0], PLATE_SIZE[1])
		var best := {}
		var least := INF
		var spot = near_trip(s, trips(s), size + 500.0, [])
		if spot != null:
			best = {"pos": spot, "size": size, "yaw": atan2(spot.z, spot.x), "live": true}
		for ring in [1.0, 1.8, 3.0] if best.is_empty() else []:
			for k in 72:
				var a := TAU * k / 72.0
				var p: Vector3 = Vector3(cos(a), 0, sin(a)) * (float(f.radius) * ring + size)
				if p.length() > radius_of(s) * 0.85 or not _string_free(s, p, p, size + 1500.0):
					continue
				var far: Array = s.jumps.values().map(func(j): return _flat(j).distance_to(p))
				var apart: float = far.max() - far.min() if not far.is_empty() else 0.0
				if apart < least:
					least = apart
					best = {"pos": p, "size": size, "yaw": a, "live": true}
			if not best.is_empty():
				break
		if not best.is_empty():
			f.plates.append(best)


static func _hole_room(s: Dictionary, p: Vector3, kill: float) -> bool:
	if p.length() > radius_of(s) * 0.95 or p.length() < star_reach(s) * 1.1 + kill * 5.0:
		return false
	for g in s.jumps.values():
		if _flat(g).distance_to(p) < kill * HOLE_PULL_R + 6000.0:
			return false
	for w in s.planets:
		if _flat(w[0]).distance_to(p) < float(w[1]) * 1.3 + kill * 5.0:
			return false
	if s.has("station") and s.station is Vector3 and _flat(s.station).distance_to(p) < kill * HOLE_PULL_R:
		return false
	for f in s.features:
		if f.kind == "belt" or BeltField.is_wall(f):
			if absf(p.length() - (float(f.inner) + float(f.radius)) * 0.5) < (float(f.radius) - float(f.inner)) * 0.5 + kill * 4.0:
				return false
		elif CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit"):
			for k in 8:   # its sling band is seen, not flown blind
				if CloudShape.inside(f, p + Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0)) * kill * 3.0 - (f.pos as Vector3)):
					return false
	return true


static func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


## The dark matter lens lies in clear space, the sky behind it is what one sees
## of it: out of every cloud, belt and world, and as evenly between the gates
## as the system allows. No such place: no lens.
static func _lay_lens(s: Dictionary) -> void:
	var drop: Array = []
	var laid := false
	for f in s.features:
		if str(f.kind) != "dark_knot":
			continue
		if laid:
			drop.append(f)   # one is enough
			continue
		var clouds: Array = s.features.filter(func(o): return CloudShape.is_cloud(o) or o.has("arm"))
		var storms: Array = s.get("storms", [])
		var best := INF
		var ways := trips(s)
		for ring in [0.35, 0.45, 0.55, 0.65, 0.75, 0.85]:
			for k in 72:
				var p: Vector3 = Vector3(cos(TAU * k / 72.0), 0, sin(TAU * k / 72.0)) * radius_of(s) * ring
				var far: Array = s.jumps.values().map(func(j): return _flat(j).distance_to(p))
				if far.is_empty() or far.min() < 20000.0:
					continue
				var apart: float = far.max() - far.min()
				if apart >= best or not _string_free(s, p, p, Phenomena.LENS_R * 1.5) or not is_free(s, p, Phenomena.LENS_R):
					continue
				if storms.any(func(st): return p.distance_to(st.pos) < float(st.radius) + Phenomena.LENS_R):
					continue
				if clouds.any(func(o): return _cloud_near(o, p, Phenomena.LENS_R)):
					continue
				# Beside a way people fly where there is room (NEAR_WAY), never on it.
				var off := off_trip(ways, p)
				if off > NEAR_WAY[1] or off < Phenomena.LENS_R + 2000.0:
					apart += radius_of(s) * 4.0
					if apart >= best:
						continue
				best = apart
				f.pos = p
		laid = best < INF
		if not laid:
			drop.append(f)
	for f in drop:
		s.features.erase(f)


## Does a cloud reach within r of a point? (asked at the point and round it)
static func _cloud_near(f: Dictionary, p: Vector3, r: float) -> bool:
	for k in 9:
		var q := p if k == 8 else p + Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0)) * r
		if WindArm.at(f.arm, q, 0.0) > 0.0 if f.has("arm") else CloudShape.inside(f, q - feature_pos(f, 0.0)):
			return true
	return false


static func _string_free(s: Dictionary, a: Vector3, b: Vector3, room := 2000.0) -> bool:
	var solid: Array = [[Vector3.ZERO, star_reach(s) * 1.1 + room]]
	for p in s.planets:
		solid.append([_flat(p[0]), float(p[1]) * 1.3 + room])
	if room > 2000.0 and s.get("station") is Vector3:
		solid.append([_flat(s.station), room + 1500.0])
	var pad := maxf(500.0, room - 1500.0)
	for x in solid:
		if Geometry3D.get_closest_point_to_segment(x[0], a, b).distance_to(x[0]) < x[1]:
			return false
	var walls: Array = s.features.filter(func(f): return f.kind == "belt" or BeltField.is_wall(f))
	if walls.is_empty():
		return true
	var n := int(a.distance_to(b) / 500.0) + 1
	for k in n + 1:
		var q := a.lerp(b, float(k) / n)
		for f in walls:
			var rho := q.length() - BeltField.arc_shift(f, q)
			if rho > float(f.inner) - pad and rho < float(f.radius) + pad and BeltField.arc_k(f, q, pad) > 0.0:
				return false
	return true


## A point moving on a straight line that wraps (runners, comets).
static func line_pos(m: Dictionary, t: float) -> Vector3:
	var span: float = m.span
	var x := fposmod(float(m.ph) + float(m.speed) * t, span) - span * 0.5
	return m.p0 + m.dir * x


## Where a rock is at match time t (static rocks: where they were made).
static func rock_pos(rk: Array, t: float) -> Vector3:
	if rk.size() < 8 or (rk[7] as Dictionary).is_empty():
		return rk[0]
	var m: Dictionary = rk[7]
	if m.has("line"):
		return line_pos(m, t)
	return m.c + (m.off as Vector3).rotated(Vector3.UP, float(m.w) * t)


## Features that move: where they are at time t.
## A comet is seen from every gate (vision 24 Dec: G meant massive).
const COMET_TAIL := 0.3          # its length, in system radii
const COMET_WIDE := 0.016        # half its width at the end
const COMET_LAG := 0.9           # how far the tail trails behind the way it flies (0: straight from the star)
## A comet's tail direction at system-local position p: away from the star and
## behind it on its way, as real dust tails lie. Straight away it pointed right
## at the far gates' line of sight and was a dot from there (24 Dec). The art
## and the Volatiles skim both use this.
static func comet_back(f: Dictionary, p: Vector3) -> Vector3:
	if f.kind == "world_tail":   # behind the world on its orbit, and blown outward by its star
		var out := Vector3(p.x, 0.0, p.z).normalized()
		return (out.cross(Vector3.UP) * -signf(float(f.w)) * CHAIN_TAIL_BACK + out * CHAIN_TAIL_OUT).normalized()
	if p.length() > 1.0:
		return (p.normalized() - (f.motion.dir as Vector3) * COMET_LAG).normalized() if f.has("motion") else p.normalized()
	return -(f.motion.dir as Vector3)


## A red dwarf's chain of worlds (vision 28 Dec; after TRAPPIST-1, seven worlds
## close round a red dwarf, and GJ 436 b, whose star strips its air into a tail
## many times its own size). Seven worlds stand between two gates, each on its
## own orbit and each with its tail. Who cruises through the tails one after the
## other is slung on, faster each time (Phenomena._step_chain). They orbit, inner
## ones quicker: they line up best CHAIN_BEST s into the match and drift apart.
const CHAIN_TLDR := "A chain of worlds slings you from gate to gate"
const CHAIN_DESC := "A small red sun with seven worlds, strung out between two gates. Its wind strips their air into long tails. Cruise through the tails one after the other: each world slings you on to the next, faster every time, and the last throws you far enough to go on through the gate. In a tail, or close to a world, others hardly see you. The worlds move, but slowly: the chain holds for the whole match."
const CHAIN_WORLDS := 7
const CHAIN_SIZE := 1.9          # a neutral red dwarf's system is this much bigger than a home's
const CHAIN_R := [950.0, 1300.0] # m, radius of a world
const CHAIN_ENDS := 0.85         # how far along the way to a gate the outermost tails lie
const CHAIN_BOW := 0.32          # how far off the star the chain swings, system radii
const CHAIN_LEAST := 0.27        # and off the straight way at least, where that passes far from the star
const CHAIN_ROUND := 0.6         # the shape of its swing: the last two tails and the gate lie nearly in one line, and none on the straight way
const CHAIN_MARK := 0.5          # the part of a tail one steers for, share of its length
const CHAIN_TURN := 3.0          # degrees an hour, a world at 0.8 of the system (at 12 the end tails had drifted into the gates and out of reach within 20 minutes)
const CHAIN_BEST := 1800.0
const CHAIN_TAIL := 0.15         # a tail's length, system radii
const CHAIN_TAIL_W := 0.04       # half its width at the end
const CHAIN_TAIL_BACK := 0.75    # how it lies: this much behind the world ...
const CHAIN_TAIL_OUT := 0.66     # ... and this much away from the star
const CHAIN_TAIL_ROOT := 1.1     # half its width at the world, in the world's radii
static func _make_chain(s: Dictionary) -> void:
	var gates: Array = s.jumps.values()
	if gates.is_empty():
		return
	var rng := _srng(s, "chain")
	var R := radius_of(s)
	var a: Vector3 = gates[0]
	var b: Vector3 = -a   # (a system with one gate: to the far rim)
	var far := 0.0
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			if (gates[i] as Vector3).distance_to(gates[j]) > far:
				a = gates[i]
				b = gates[j]
				far = a.distance_to(b)
	var side := (b - a).cross(Vector3.UP).normalized()
	var mid := (a + b) * 0.5
	if mid.dot(side) < 0.0 or (absf(mid.dot(side)) < R * 0.02 and rng.randf() < 0.5):
		side = -side
	var turn := 1.0 if rng.randf() < 0.5 else -1.0
	s["chain"] = []
	for k in CHAIN_WORLDS:
		# (Pushed along a little, or two worlds would share each orbit.)
		var u := lerpf(-CHAIN_ENDS, CHAIN_ENDS, k / float(CHAIN_WORLDS - 1)) + 0.06 * cos(k * PI / 6.0 - PI / 2.0)
		# What stands on the bow is the part of a tail one steers for, not its world:
		# all tails lie one way round, and by the worlds one end of the chain lay in
		# its gate and the other 21 km from it (flown by a person's hand, 28 Dec).
		var q := mid + (b - a) * 0.5 * u + side * maxf(R * CHAIN_BOW - mid.dot(side), R * CHAIN_LEAST) * pow(cos(u * PI / 2.0), CHAIN_ROUND)
		var p := q
		for i in 8:
			p = q - comet_back({"kind": "world_tail", "w": turn}, p) * R * CHAIN_TAIL * CHAIN_MARK
		var close := inner_orbit(s) + float(CHAIN_R[1]) + 100.0
		if p.length() < close:   # no world in the star's glare
			p = p.normalized() * close
		var r := Vector2(p.x, p.z).length()
		var w := turn * deg_to_rad(CHAIN_TURN) / 3600.0 * pow(0.8 * R / r, 1.5)
		var size := rng.randf_range(CHAIN_R[0], CHAIN_R[1])
		var world := [p, size, rng.randi(), "ice" if r > R * 0.6 else ("lava" if r < R * 0.38 else "rock"),
			{"r0": r, "r_end": r, "a0": atan2(p.z, p.x) - w * CHAIN_BEST, "w": w, "y": p.y, "t_end": 1.0e9}]
		world[0] = planet_pos(world, 0.0)
		s.planets.append(world)
		s.chain.append(s.planets.size() - 1)
		for h in 9:   # its way for an hour and a half stays free
			s.keep.append([planet_pos(world, h * 675.0), size * 1.6 + 800.0])
		s.features.append({"kind": "world_tail", "pos": world[0], "radius": size, "planet": s.planets.size() - 1, "link": k,
			"orbit": r, "phase": float(world[4].a0), "w": w, "y": p.y, "tail": R * CHAIN_TAIL, "tail_w": R * CHAIN_TAIL_W})


## How wide a comet's tail is at share u (0 head .. 1 end) of its length.
static func comet_tail_r(f: Dictionary, u: float) -> float:
	if f.kind == "world_tail":
		return lerpf(float(f.radius) * CHAIN_TAIL_ROOT, float(f.tail_w), clampf(u, 0.0, 1.0))
	return float(f.get("tail_w", 160.0)) * lerpf(0.3, 1.0, clampf(u, 0.0, 1.0))


static func feature_pos(f: Dictionary, t: float) -> Vector3:
	if f.has("motion"):
		return line_pos(f.motion, t)
	if f.has("orbit"):
		if f.has("t_end") and f.get("doomed", false):
			# Spiralling in: the orbit shrinks, faster near the end.
			var k := clampf(t / float(f.t_end), 0.0, 1.0)
			var rr: float = lerpf(float(f.orbit), float(f.r_end), 1.0 - sqrt(1.0 - k))
			var aa: float = f.phase + f.w * t * (1.0 + 2.0 * k)
			return Vector3(cos(aa), 0, sin(aa)) * rr
		var a: float = f.phase + f.w * t
		return Vector3(cos(a), 0, sin(a)) * float(f.orbit) + Vector3(0, f.y, 0)
	return f.pos


## A world at time t: worlds around a black hole spiral in (G: holes eat
## planets and moons slowly). Returns its local position; consumed() says
## when it is gone.
static func planet_pos(p: Array, t: float) -> Vector3:
	if p.size() < 5:
		return p[0]
	var d: Dictionary = p[4]
	var k := clampf(t / float(d.t_end), 0.0, 1.0)
	var rr: float = lerpf(float(d.r0), float(d.r_end), 1.0 - sqrt(1.0 - k))
	var aa: float = float(d.a0) + float(d.w) * t * (1.0 + 3.0 * k)
	return Vector3(cos(aa) * rr, float(d.y) * (1.0 - k), sin(aa) * rr)


static func planet_consumed(p: Array, t: float) -> bool:
	return p.size() >= 5 and t >= float(p[4].t_end)


## The two stars of a binary at time t (local positions).
const BINARY_PERIOD := 1500.0
## How far two merging holes have turned (rad), merger at tc.
static func merger_phase(tc: float, t: float) -> float:
	return TAU * tc / BINARY_PERIOD * 1.6 * (1.0 - pow(1.0 - clampf(t / tc, 0.0, 1.0), 0.625))


const MERGED_K := 1.6   # two merged holes make one this much bigger (less than 2: mass radiated away)
static func binary_pos(s: Dictionary, t: float) -> Array:
	var st := star_of(s)
	if s.has("merge_at"):
		# Inspiral: separation shrinks as (1 - t/t_c)^(1/4); the orbit speeds
		# up (Kepler: period ~ a^1.5). After the merger: one kicked hole.
		var tc: float = float(s.merge_at)
		if t >= tc:
			var p: Vector3 = (s.kick as Vector3) * (t - tc)
			var R := radius_of(s) * 0.85
			if p.length() > R:
				p = p.normalized() * R   # it settles at the rim of the map
			return [p, p]
		var f := pow(1.0 - t / tc, 0.25)
		# phase = integral of omega: omega ~ f^-1.5 = (1 - t/tc)^(-3/8)
		var ph := merger_phase(tc, t) + float(s.get("id", 0))
		var dd: Vector3 = Vector3(cos(ph), 0, sin(ph)) * float(st.binary) * maxf(f, 0.05)
		return [dd, -dd]
	var a := TAU * t / BINARY_PERIOD + float(s.get("id", 0))
	var d: Vector3 = Vector3(cos(a), 0, sin(a)) * float(st.binary)
	return [d, -d]


static func _pick_solid_planet(s: Dictionary, rng: RandomNumberGenerator) -> int:
	var ok: Array = []
	for i in s.planets.size():
		var p: Array = s.planets[i]
		if ST.PLANETS[p[3]].solid and p[3] != "lava" and not s.has("chain"):   # (those of a chain move on)
			ok.append(i)
	if ok.is_empty():
		return -1
	return ok[rng.randi_range(0, ok.size() - 1)]


## A spot just above a planet's surface, on its sunlit side.
static func _surface_spot(s: Dictionary, i: int, rng: RandomNumberGenerator) -> Vector3:
	var p: Array = s.planets[i]
	var out: Vector3 = (p[0] as Vector3).normalized()
	var side := out.cross(Vector3.UP).normalized()
	# Sunlit half (toward the star), a little above the equator.
	var dir := (-out * 0.7 + side * rng.randf_range(-0.7, 0.7) + Vector3.UP * rng.randf_range(0.15, 0.5)).normalized()
	return p[0] + dir * (float(p[1]) + 90.0)


static func _abund(mat: String, settings: Dictionary) -> float:
	return ABUNDANCE.get(str(settings.get("abundance_" + mat, "normal")), 1.0)


const BELT_ODDS := 0.6
const BELT_OUT := 0.85         # a belt's outer edge at most, system radii (gates stand at 0.9)
const BELT_FIELD_W := 0.06     # narrower than this (system radii) = a ROCK FIELD: thin, flown over
const BELT_OPENS := [4, 6]     # openings of a standing belt (the rock ring has 2-3)
const BELT_OPEN_W := 0.08      # half width of one, system radii (the ring's is ~0.05)
const BELT_OPEN_OFF := 0.3     # openings at least this far (radians) from any gate's bearing
const BELT_TYPES := ["common", "rich", "shattered", "red_dwarf", "wide_binary", "flare", "protoplanetary", "nebula", "wolf_rayet"]

## A belt, or a cloud at least 12% of the system radius (a region that
## reads from the gates).
static func _has_region(s: Dictionary) -> bool:
	if s.has("chain"):
		return true
	for f in s.features:
		if f.kind == "belt" or (CloudShape.is_cloud(f) and float(f.get("radius", 0.0)) >= radius_of(s) * 0.12):
			return true
	return false


## A yellow star stays the calm system people learn on, but never an empty one
## (vision 24 Dec): when a straight way from gate to gate meets neither a cloud
## nor a belt that stands, it gets a wide belt; where none fits between its
## worlds, a great cloud on each side of the sun, but not over the exchange (one alone
## cost 1.6 times the clear way).
static func _cloud_the_way(s: Dictionary) -> void:
	var ways: Array = s.jumps.values()
	var mid: Vector3 = ((ways[0] as Vector3) + (ways[1] as Vector3)) * 0.5
	var before: Array = s.features
	for k: float in [0.22, 0.26, 0.19, 0.3]:   # (both at 0.3: straight 3.4 times the clear way)
		for off: float in [0.0, 0.12, -0.12, 0.2, -0.2]:
			s.features = before.duplicate()
			var r: float = radius_of(s) * k
			for w: Vector3 in ways.slice(0, 2):
				var side: Vector3 = (w - mid).normalized().cross(Vector3.UP) * radius_of(s) * off
				var at: Vector3 = (mid.lerp(w, 0.42) + side) * Vector3(1, 0, 1)
				if not s.has("station") or at.distance_to(s.station) > r + 2500.0:
					s.features.append({"kind": "nebula_emission", "radius": r, "pos": at, "region": "lane"})   # (a lane: the clear way leads round it)
			# Never at the price of the clear way: between its other clouds
			# there must still be one from every gate to every other.
			if not _empty_way(s, true) and _belt_open(s):
				return
	s.features = before


## A microquasar's lobes (vision 24 Dec): SS 433's jets have blown two great
## ears into the gas round it. The jets turn round the line between two gates,
## and the lobes they blew fill that line on both sides, wider farther out.
const JET_LOBES := [[0.34, 0.1], [0.5, 0.14], [0.67, 0.165]]   # [from the hole, radius], system radii
static func _jet_lobes(s: Dictionary) -> void:
	var ways: Array = s.jumps.values()
	if ways.size() < 2:
		return
	var R := radius_of(s)
	var rng := _srng(s, "jet lobes")
	var out: Vector3 = (((ways[0] as Vector3) - (ways[1] as Vector3)) * Vector3(1, 0, 1)).normalized()
	s["jet_axis"] = (out + Vector3.UP * 0.2).normalized()
	for w: Vector3 in ways.slice(0, 2):   # each lobe leans toward its gate
		for l in JET_LOBES:
			var f := _shell_cloud("jet_lobe", R * float(l[1]), w.normalized() * R * float(l[0]), rng.randi() % 1000000007)
			f.erase("shell")
			f.erase("form")
			s.features.append(f)
	s["lane"] = {"kind": "jet_lobe", "shape": "lobes"}


## The field a boson star is made of also fills the space round it, in lumps
## (vision 24 Dec): a halo of pale clouds that hold a ship and fill it. One
## stands on every gate's straight way, the others between them, a second row
## further in stands in the gaps; the clear way winds between.
const HALO_OUT := [0.55, 0.19]        # the outer row: middle, a lump's radius (system radii)
const HALO_IN := [0.24, 0.12]
const HALO_GAP := 0.95               # rad from lump to lump, about
static func _boson_halo(s: Dictionary) -> void:
	var R := radius_of(s)
	var rng := _srng(s, "boson halo")
	var at: Array = s.jumps.values().map(func(j): return atan2(j.z, j.x))
	at.sort()
	for k in at.size():
		var a: float = at[k]
		var gap: float = fposmod(float(at[(k + 1) % at.size()]) - a, TAU) if at.size() > 1 else TAU
		var n := maxi(1, roundi(gap / HALO_GAP))
		for i in n:
			for row in [HALO_OUT, HALO_IN]:
				if row == HALO_IN and (n < 2 or i % 2 == 1):
					continue
				var b := a + gap * (i + (0.5 if row == HALO_IN else 0.0)) / n
				var f := _shell_cloud("boson_cloud", R * float(row[1]) * rng.randf_range(0.94, 1.06), Vector3(cos(b), 0.0, sin(b)) * R * float(row[0]) * rng.randf_range(0.97, 1.03), rng.randi() % 1000000007)
				f.erase("shell")
				f.erase("form")
				s.features.append(f)
	s["lane"] = {"kind": "boson_cloud", "shape": "lobes"}


## A blue variable's two lobes (vision 24 Dec): Eta Carinae threw off two huge
## hollow shells with a waist between them. Each is a ring of glowing gas with
## clear space inside, on the straight way between two gates; the clear way
## leads round them, or through the waist, which lies in the star's heat and
## takes an eruption full on.
const LOBE_AT := 0.5         # of the way from the middle to the gate
const LOBE_R := 0.19          # system radii, to the middle of its wall
const LOBE_WALL := 0.155      # one cloud of it
const LOBE_CLOUDS := 5
const LOBE_WAY := 112000.0    # m of it crossed at plain pace (130 km: the same map gave 2.8 to 3.4, by where the eruption caught the ship)
static func _two_lobes(s: Dictionary) -> void:
	var R := radius_of(s)
	var ways: Array = s.jumps.values()
	if ways.size() < 2:
		return
	var rng := _srng(s, "lobes")
	var mid: Vector3 = ((ways[0] as Vector3) + (ways[1] as Vector3)) * 0.5
	for w: Vector3 in ways.slice(0, 2):
		var c: Vector3 = mid.lerp(w, LOBE_AT) * Vector3(1, 0, 1)
		var out := atan2(w.z - mid.z, w.x - mid.x)
		for k in LOBE_CLOUDS:
			var a := out + TAU * k / LOBE_CLOUDS
			var f := _shell_cloud("nebula_emission", R * LOBE_WALL * rng.randf_range(0.94, 1.06), c + Vector3(cos(a), 0.0, sin(a)) * R * LOBE_R, rng.randi() % 1000000007)
			f["yaw"] = -(a + PI * 0.5)   # bent round its lobe, not round the star
			f.erase("shell")
			f["lobe"] = true
			s.features.append(f)
	s["lane"] = {"kind": "nebula_emission", "shape": "lobes"}
	# 89 to 184 km of lobe lie on the straight way, by the map; with 181 it cost
	# 3.4 clear ways (flown 24 Dec). Where there is much, it lets ships through quicker.
	var n := 0
	for k in 400:
		var p: Vector3 = (ways[0] as Vector3).lerp(ways[1], (k + 0.5) / 400.0)
		n += int(s.features.any(func(f): return f.get("lobe", false) and CloudShape.inside(f, p - (f.pos as Vector3))))
	s["lobe_pace"] = clampf((ways[0] as Vector3).distance_to(ways[1]) * n / 400.0 / LOBE_WAY, 1.0, 1.7)


## A cepheid's two broken shells of soot (vision 24 Dec, RS Puppis): the straight
## way crosses both, on both sides of the star; the breaks are turned against
## each other. The ring of light runs out through them (LightEcho).
const ECHO_SHELLS := [[0.34, 0.15, 5], [0.62, 0.165, 9]]   # [radius, one cloud's, places round it], system radii
const ECHO_BREAKS := 2       # places left open in each
static func _echo_shells(s: Dictionary) -> void:
	var R := radius_of(s)
	var ways: Array = s.jumps.values()
	if ways.is_empty():
		return
	var rng := _srng(s, "echo")
	var broke := -10.0   # bearing of the inner shell's first break
	for sh in ECHO_SHELLS:
		var n := int(sh[2])
		var turn := atan2(ways[0].z, ways[0].x)
		# The breaks: the places farthest from every gate's bearing, and in the
		# outer shell from the inner one's break.
		var places: Array = []
		for k in n:
			var a := turn + TAU * k / n
			var off := INF
			for w: Vector3 in ways:
				off = minf(off, absf(wrapf(a - atan2(w.z, w.x), -PI, PI)))
			if broke > -9.0:
				off = minf(off, absf(wrapf(a - broke, -PI, PI)))
			places.append([off, a])
		places.sort_custom(func(x, y): return x[0] > y[0])
		if broke < -9.0:
			broke = places[0][1]
		for p in places.slice(ECHO_BREAKS):
			var r := R * float(sh[1]) * rng.randf_range(0.95, 1.05)
			var c := Vector3(cos(p[1]), 0.0, sin(p[1])) * R * float(sh[0])
			var keep: Array = [s.station] if s.has("station") else []
			for w: Vector3 in ways:
				keep.append(w)
			for h: Vector3 in keep:
				r = minf(r, h.distance_to(c) - 3000.0)
			if r < R * 0.06:
				continue
			var f := _shell_cloud("dust", r, c, rng.randi() % 1000000007)   # soot once all is laid (_dust_to_soot)
			f["echo"] = true
			s.features.append(f)
	s["lane"] = {"kind": "soot", "shape": "shells"}


## Dust stops a cruise, so no dust may lie across a straight way from gate to
## gate as a wall (vision 24 Dec): 330 s and still not there. A stray cloud is
## glowing gas instead, which only slows; the dust of a disc is a little smaller
## there, and its rock is what the straight way costs. A giant's shed shell is
## soot (_dust_to_soot), a wind's shell never stops anyone.
static func _thin_dust(s: Dictionary) -> void:
	if SOOT_COST.has(s.type):
		return
	var gates: Array = s.jumps.values()
	var round := star_reach(s) * STAR_ROUND
	var moved: Array = []   # [bank of a disc's wall, where it was, how big]
	for f in s.features.duplicate():
		if not Phenomena.grit_cloud(s, f) or f.has("orbit") or f.has("motion"):
			continue
		var tries := 0
		var was := [f, f.pos, float(f.radius)]
		while _across(f, gates, round):
			if f.get("region", "") != "lane":
				f.kind = "nebula_emission"
				break
			if tries == 0 and _dust_aside(s, f, gates):
				break
			tries += 1
			if tries > 8:
				s.features.erase(f)
				break
			f.radius = float(f.radius) * 0.9
		if f.get("region", "") == "lane" and (f.pos != was[1] or float(f.radius) != was[2]):
			moved.append(was)
	# A wall with a hole off its openings is no wall (4 of 200 maps, 24 Dec): the
	# bank stands where it was, as glowing gas, which slows and never stops.
	if str(s.get("lane", {}).get("shape", "")) != "disc":
		return
	for was in moved:
		if shell_leak(s) == Vector3.INF:
			return
		var f: Dictionary = was[0]
		f.pos = was[1]
		f.radius = was[2]
		f.kind = "nebula_emission"
		if not s.features.has(f):
			s.features.append(f)


## Shifts a bank of a disc's dust sideways off the straight ways, as big as it
## is, if there is room: not into an opening, a gate or the Exchange.
static func _dust_aside(s: Dictionary, f: Dictionary, gates: Array) -> bool:
	var was: Vector3 = f.pos
	var round := star_reach(s) * STAR_ROUND
	var ab: Vector3 = ((gates[1] as Vector3) - (gates[0] as Vector3)) * Vector3(1, 0, 1) if gates.size() > 1 else Vector3.RIGHT
	var side := ab.cross(Vector3.UP).normalized()
	if side.dot(was - (gates[0] as Vector3)) < 0.0:
		side = -side
	var keep: Array = gates.duplicate()
	if s.has("station"):
		keep.append(s.station)
	for km in range(2, 32, 2):
		for way in [1.0, -1.0]:
			f.pos = was + side * way * km * 1000.0
			if (f.pos as Vector3).length() + float(f.radius) * 0.5 > radius_of(s) * 0.62 or _across(f, gates, round):
				continue
			if keep.any(func(h): return (h as Vector3).distance_to(f.pos) < float(f.radius) + 2500.0) \
					or not _fill_clear_of(f, s.get("fill_tunnels", []), radius_of(s) * 0.03):
				continue
			return true
	f.pos = was
	return false


## Does this cloud lie across a straight way from gate to gate, or within
## ACROSS m beside it? (A rock or a turn carries a ship off the line, and cruise
## stops before dust: a Dart stood 3 km before a bank for 5 minutes, 24 Dec.)
## round: a ship that heads straight goes round the star this far out, on either
## side, and on to the gate from there.
const ACROSS := 6000.0
const STAR_ROUND := 1.65      # star_reach()es from the star's middle: where a Dart passed (24 Dec)
static func _across(f: Dictionary, gates: Array, round := 0.0) -> bool:
	var c: Vector3 = f.pos
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a: Vector3 = gates[i]
			var ab: Vector3 = (gates[j] as Vector3) - a
			if round > 0.0:
				var by := ab.cross(Vector3.UP).normalized() * round
				for at: Vector3 in [by, -by]:
					for gate: Vector3 in [a, gates[j]]:
						for n in 201:
							if CloudShape.inside(f, at.lerp(gate, n / 200.0) - c):
								return true
			if a.lerp(gates[j], clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1.0), 0.0, 1.0)).distance_to(c) > float(f.radius) * 1.3:
				continue
			var side := ab.cross(Vector3.UP).normalized() * ACROSS
			for k in 401:
				for off in [-1.0, 0.0, 1.0]:
					if CloudShape.inside(f, a + ab * (k / 400.0) + side * off - c):
						return true
	return false


## In the system people learn on, going straight costs at most about three times
## the clear way (vision 24 Dec). Dust stops a cruise, so dust that lies across a
## straight way is thinned to glowing gas, and its whole lane with it; clouds
## and a standing belt together were too much: then the belt is only a field.
const WAY_COST_MAX := 3.0
static func _ease_way(s: Dictionary) -> void:
	if way_cost(s) == INF:
		for f in s.features:
			if Phenomena.grit_cloud(s, f):
				f.kind = "nebula_emission"
		if s.has("lane") and str(s.lane.get("kind", "")) == "dust":
			s.lane.kind = "nebula_emission"
	if way_cost(s) > WAY_COST_MAX:
		for f in s.features:
			if f.get("stand", false):
				f.erase("arcs")
				_unstand(f)


## What the dearest straight way from gate to gate costs, in clear ways, for a
## Dart: INF where dust stops it. Reckoned from flights in yellow stars (24 Dec):
## 40 s of open space, 0.78 s for a km of cloud, 45 s each time through a belt;
## the clear way flies 6 km a second and takes 45 s at least.
static func way_cost(s: Dictionary) -> float:
	var gates: Array = s.jumps.values()
	var free := clear_way_free(s)
	var most := 0.0
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a: Vector3 = gates[i]
			var step: float = a.distance_to(gates[j]) / 400.0
			var t := 40.0
			var in_rock := false
			for k in 401:
				var p: Vector3 = a.lerp(gates[j], k / 400.0)
				if Phenomena.grit_at(s, p, 0.0):
					return INF
				var rho := Vector2(p.x, p.z).length()
				var cloud := false
				var rock := false
				for f in s.features:
					if f.get("stand", false):
						rock = rock or (rho > float(f.inner) and rho < float(f.radius) and BeltField.arc_k(f, p) > 0.0)
					elif not cloud and CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion"):
						cloud = CloudShape.inside(f, p - (f.pos as Vector3))
				t += 45.0 * int(rock and not in_rock) + 0.78 * step / 1000.0 * int(cloud)
				in_rock = rock
			var way := clear_way(s, a, gates[j], free)
			var far := 0.0
			for k in range(1, way.size()):
				far += (way[k - 1] as Vector3).distance_to(way[k])
			most = maxf(most, t / maxf(45.0, far / 6000.0))
	return most


## A standing belt costs a Dart 45 s each time through. Where the clear way is
## short that came to 3.8 clear ways (a flare star, flown 24 Dec); vision's
## limit is 3.3 on any map. There its rock lets ships through a little quicker.
static func _pace_belts(s: Dictionary) -> void:
	_pace_debris(s)
	for f in s.features:
		if f.has("split") or f.has("trio"):
			_pace_bank(s, f)
	var belts: Array = s.features.filter(func(f): return f.get("stand", false) and not f.get("torn", false) and not f.has("split") and not f.has("trio"))
	if belts.is_empty() or not s.homes.is_empty():
		return
	var gates: Array = s.jumps.values()
	var free := clear_way_free(s)
	var pace := 1.0
	var slow := 1.0
	# What one way through a band really takes: the crawl grows with the system,
	# so in the small ones of a map with five it is far more than 45 s.
	var once := BeltField.BELT_CRUISE_W / (BeltField.BELT_CRUISE * 820.0 * maxf(1.0, radius_of(s) / BeltField.RING_CRAWL_REF))
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			# Slantwise it is longer in the rock than straight through (4.0 clear ways
			# at a protoplanetary star, flown 24 Dec); gas on the way costs too.
			var n := 0.0
			var gas := 0.0
			var step := (gates[i] as Vector3).distance_to(gates[j]) / 400.0
			for k in 401:
				var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], k / 400.0)
				var rho := Vector2(p.x, p.z).length()
				for f in belts:
					if rho > float(f.inner) and rho < float(f.radius) and BeltField.arc_k(f, p) > 0.0:
						n += step / (float(f.radius) - float(f.inner))
				gas += 0.78 * step / 1000.0 * int(s.features.any(func(f): return CloudShape.is_cloud(f) and f.has("pos") and not f.has("orbit") and not f.has("motion") and CloudShape.inside(f, p - (f.pos as Vector3))))
			var way := clear_way(s, gates[i], gates[j], free)
			var far := 0.0
			for k in range(1, way.size()):
				far += (way[k - 1] as Vector3).distance_to(way[k])
			# A clear way takes a Dart 38 s at least, round a flare star 31 s.
			# Cruise is half as fast round a white hole: a band took 65 s there, and 4.8 clear ways both.
			pace = maxf(pace, (100.0 if s.type == RockRing.TYPE else 45.0) * n / maxf(30.0, 2.9 * maxf(31.0 if s.type == "flare" else 38.0, far / 5800.0) - 32.0 - gas))
			# An orange dwarf took 4 to 5 clear ways in such a map (flown 28 Dec: a
			# clear way of 220 km takes 33 s, one of 320 km 43 s; straight takes 50 s
			# beside the rock and the gas).
			var round_s := maxf(33.0, 33.0 + (far - 220000.0) / 10000.0)
			# On the long ways of a map with three the rock is cut through more
			# squarely and takes much less than reckoned (1.7 to 2.1 without this).
			var square := 1.0 + 1.3 * clampf((far - 235000.0) / 80000.0, 0.0, 1.0)
			slow = maxf(slow, once * n / (square * maxf(30.0, 2.8 * round_s - 50.0 - gas)))
	for f in belts:
		f["pace"] = minf(pace, 3.0)
		if s.type == "rich":
			f["pace"] = clampf(slow, float(f.pace), 8.0)
			# (Past 5 the boulders themselves hold a ship back: there the belt
			# is a little narrower instead, 3.3 to 3.4 clear ways before.)
			if slow > 5.0:
				f.radius = lerpf(float(f.radius), float(f.inner), clampf((slow - 5.0) * 0.06, 0.0, 0.18))


## A broken planet's bank is wide, and cut slantwise wider: the speed it lets
## ships fly at is set for each way, so that straight takes SPLIT_COST clear ways.
const SPLIT_COST := 2.6
const TRIO_COST := 2.45
const TRIO_CLEAR := 48.0
const SPLIT_COST_4 := 2.3   # between four gates (four teams): there the shown way is flown quicker than reckoned (3.5, flown 28 Dec)
static func _pace_bank(s: Dictionary, f: Dictionary) -> void:
	var gates: Array = s.jumps.values()
	var free := clear_way_free(s)
	var ways := []
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var a := Vector3(gates[i].x, 0.0, gates[i].z)
			var b := Vector3(gates[j].x, 0.0, gates[j].z)
			var rock := 0.0
			var walls := 0
			var was := false
			for k in 400:
				var here := BeltField.at(f, a.lerp(b, (k + 0.5) / 400.0))
				rock += a.distance_to(b) / 400.0 * float(here)
				walls += int(here and not was)
				was = here
			if rock < 5000.0:
				continue
			if f.has("trio"):
				# An orange dwarf's bands (a Dart's flights on ten ways, 29 Dec): the
				# clear way takes TRIO_CLEAR s from gate to gate across the system and
				# less where they stand nearer. Straight takes 43 s in the open and 7 s
				# more for each band it winds up again after; a band's first 5 km go by
				# in 4 s while it brakes.
				var clear := TRIO_CLEAR * a.distance_to(b) / (1.8 * radius_of(s))
				var way: Array = [a] + clear_way(s, a, b, free)
				if range(1, way.size() - 1).filter(func(k): return rad_to_deg((way[k] - way[k - 1]).angle_to(way[k + 1] - way[k])) > 50.0).size() > 1:
					clear += 7.0   # two sharp turns
				var cloud := 0.0
				for k in 400:
					cloud += a.distance_to(b) / 400000.0 * float(cloud_at(s, a.lerp(b, (k + 0.5) / 400.0)))
				var left := maxf(TRIO_COST * clear - 43.0 - 11.0 * walls - 0.7 * cloud, 10.0)
				ways.append([Vector2(a.x, a.z), Vector2(b.x, b.z), clampf((rock - 5000.0 * walls) / left, 200.0, 2600.0)])
				continue
			# Reckoned from a Dart's flights on eight ways (28 Dec): a clear way takes
			# 34 s and more for every sharp turn at full speed, straight 36 s in open
			# space beside what the rock costs. (In the first 30 km it still winds up.)
			var pts: Array = [a] + clear_way(s, a, b, free)
			if pts.size() < 2:
				continue
			var way := 34.0
			var gone := 0.0
			for k in range(1, pts.size() - 1):
				gone += (pts[k - 1] as Vector3).distance_to(pts[k])
				var turn := rad_to_deg((pts[k] - pts[k - 1]).angle_to(pts[k + 1] - pts[k]))
				if gone > 30000.0 and turn > 45.0:
					way += 2.0 + 10.0 * pow(minf((turn - 45.0) / 25.0, 1.0), 2.0)
			ways.append([Vector2(a.x, a.z), Vector2(b.x, b.z), clampf(rock / ((SPLIT_COST_4 if gates.size() > 3 else SPLIT_COST) * way - 36.0), 300.0, 1700.0)])
	(f.split if f.has("split") else f.trio)["ways"] = ways


## The same for what never opens on the straight way: a young star's rock ring
## crossed with thick gas between its two sides (3.6 to 3.7 clear ways on three
## of seven maps, flown 24 Dec), and a torn planet's debris where the way runs
## along it (3.5 with 74 km of it). Their pace is a factor on BeltField.crawl_at.
const DISC_GAS := [28.0, 38.0, 1.8]   # km of gas inside the ring: from here, to here, crossed this much faster
const TORN_KM := 50.0                 # km of debris on the way crossed at TORN_CRUISE; longer goes faster
static func _pace_debris(s: Dictionary) -> void:
	var gates: Array = s.jumps.values()
	for f in s.features:
		if f.kind != "belt" or not s.homes.is_empty() or not (f.get("torn", false) or (f.get("disc_ring", false) and s.type == "protoplanetary")):
			continue
		var pace := 1.0
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				var step := (gates[i] as Vector3).distance_to(gates[j]) / 400000.0
				var rock := 0.0
				var gas := 0.0
				for k in 401:
					var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], k / 400.0)
					var rho := Vector2(p.x, p.z).length()
					if rho > float(f.inner) and rho < float(f.radius):
						rock += step * float(BeltField.arc_k(f, p) > 0.0)
					elif rho < float(f.inner) and s.features.any(func(c): return CloudShape.is_cloud(c) and c.has("pos") and CloudShape.inside(c, p - (c.pos as Vector3))):
						gas += step
				pace = maxf(pace, clampf(rock / TORN_KM, 1.0, 1.6) if f.get("torn", false) else clampf(remap(gas, DISC_GAS[0], DISC_GAS[1], 1.0, DISC_GAS[2]), 1.0, DISC_GAS[2]))
		f["pace"] = pace


static func _empty_way(s: Dictionary, stood := false) -> bool:
	var gates: Array = s.jumps.values()
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var hit := 0
			for k in 200:
				var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], (k + 0.5) / 200.0)
				var rho := Vector2(p.x, p.z).length()
				for f in s.features:
					if f.kind == "belt":
						hit += 40 * int((f.get("stand", false) or not stood) and float(f.width) >= BELT_FIELD_W * radius_of(s) and rho > float(f.inner) and rho < float(f.radius))
					elif CloudShape.is_cloud(f) and f.has("pos") and CloudShape.inside(f, p - (f.pos as Vector3)):
						hit += 1
			if hit < 40:   # under a fifth of the way in cloud and no belt (with 13 % straight cost 1.1 times the clear way)
				return true
	return false


static func _make_belt(s: Dictionary, settings: Dictionary, mats: Dictionary, force := false, wide := false) -> void:
	if not (s.type in BELT_TYPES or s.type == RockRing.TYPE) or s.has("tangle") or s.has("twin") or s.has("chain"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s.seed), str(s.type), "belt", force])
	# An orange dwarf's name promises crowded fields: outside the homes it
	# always has its belt, wide enough to stand (vision 24 Dec), and its worlds
	# make room for it.
	# A flare star's rock is the shade its flares ask for: always there too. Two
	# stars far apart had nothing between them on two maps in seven.
	# What a white hole has thrown hangs round it as a shell: always.
	var must: bool = wide or s.type == RockRing.TYPE or (s.type in ["rich", "flare"] and s.homes.is_empty())
	if s.type != "shattered" and not force and not must and rng.randf() > BELT_ODDS:
		return
	var R := radius_of(s)
	# A belt stands to the plane limit (vision 23 Dec), so it ends short of the
	# gates' arrival ground like the rock ring does.
	var lo := inner_orbit(s) * 1.05
	var hi := R * BELT_OUT
	for attempt in (90 if must else 30):
		var w := rng.randf_range(0.04, 0.08) * R * (1.0 - minf(attempt, 29.0) / 45.0)
		if must:
			w = maxf(w, BELT_FIELD_W * R * 0.52)
		var mid := rng.randf_range(lo + w, maxf(hi - w, lo + w + 1.0))
		if s.type == RockRing.TYPE:   # what its eruptions have thrown so far, hanging as a broken shell
			w = R * RockRing.SHELL_W * (1.0 - minf(attempt, 80.0) / 160.0)
			mid = R * RockRing.SHELL_AT + rng.randf_range(-0.04, 0.04) * R
		var ok := true
		for pl in s.planets:
			var d := Vector2((pl[0] as Vector3).x, (pl[0] as Vector3).z).length()
			if absf(d - mid) < w + float(pl[1]) * 1.3 + 1000.0:
				ok = false
				break
		for to in s.get("jumps", {}):
			var jd := Vector2((s.jumps[to] as Vector3).x, (s.jumps[to] as Vector3).z).length()
			if absf(jd - mid) < w and absf((s.jumps[to] as Vector3).y) < 3000.0:
				ok = false
		if not ok:
			continue
		var bf := {"kind": "belt", "pos": Vector3.ZERO, "radius": mid + w, "inner": mid - w, "mid": mid, "width": w * 2.0}
		if s.type == "shattered":
			_shatter(s, bf, rng)
		if s.type == RockRing.TYPE:
			bf["thrown"] = true
		s.features.append(bf)
		# Mining pockets strung along the band.
		for k in rng.randi_range(5, 9):
			var a := rng.randf_range(0, TAU)
			var rr := mid + rng.randf_range(-0.7, 0.7) * w
			var c := Vector3(cos(a) * rr, rng.randf_range(-0.02, 0.02) * w, sin(a) * rr)
			if not is_free(s, c, 600.0) or BeltField.arc_k(bf, c) < 0.5:
				continue
			var mat := _pick_mat(rng, mats, settings)
			if mat == "":
				continue
			_add_pocket(s, rng, c, mat, rng.randf() < 0.25, rng.randi_range(3, 8), settings, TYPES[s.type])
		return


## Vision 23 Dec: a belt that counts as a region stands past the plane limit
## like the rock ring (no hopping over), a fence with wide openings off the
## gates' bearings; a small one stays thin (ROCK FIELD). Every gate must reach
## the exchange / Outposts / other gates by open space, else the belt goes.
static func _stand_belts(s: Dictionary) -> void:
	var R := radius_of(s)
	for f in s.features.duplicate():
		if str(f.kind) != "belt" or f.get("disc_ring", false) or f.get("hand", false) or f.get("torn", false):
			continue
		if f.has("split") or f.has("trio"):
			if not _belt_open(s):
				_unstand(f)
			continue
		# Inside a star's shell a tall belt would stand in the wall and across
		# its gaps: rock crawl and wind together held a Dart at 32 m/s for ten
		# minutes. The shell is the region there; the belt stays thin.
		var in_shell: bool = str(s.get("lane", {}).get("shape", "")) == "shell"
		if (in_shell or float(f.width) < BELT_FIELD_W * R) and not f.has("shards"):
			f["field"] = true
			continue
		f["stand"] = true
		f["half_h"] = R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25
		if f.has("shards"):
			if not _belt_open(s):
				_unstand(f)
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([int(s.seed), "belt openings"])
		var half: float = BELT_OPEN_W * R / float(f.mid)
		var ok := false
		var straight := _band_crossings(s, f)
		for t in 24:
			var opens: Array = []
			var st: Vector3 = s.get("station", Vector3.ZERO)
			var rs := Vector2(st.x, st.z).length()
			if s.has("station") and rs > float(f.inner) - 2500.0 and rs < float(f.radius) + 2500.0:
				opens.append(fposmod(atan2(st.z, st.x), TAU))   # an exchange in the band stands in an opening
			var n := rng.randi_range(BELT_OPENS[0], BELT_OPENS[1])
			for k in 60:
				if opens.size() >= n:
					break
				var a := rng.randf_range(0.0, TAU)
				var good := opens.all(func(o): return absf(angle_difference(a, o)) > half * 3.0)
				for to in s.jumps:
					var j: Vector3 = s.jumps[to]
					good = good and absf(angle_difference(a, atan2(j.z, j.x))) > BELT_OPEN_OFF
				if t < 16:   # never where the straight way crosses: going straight costs (vision 24 Dec)
					good = good and straight.all(func(c): return absf(angle_difference(a, c)) > half * 1.15)
				if good:
					opens.append(a)
			opens.sort()
			var arcs: Array = []
			for k in opens.size():
				var ln := fposmod(float(opens[(k + 1) % opens.size()]) - float(opens[k]), TAU) - 2.0 * half
				arcs.append([fposmod(float(opens[k]) + half, TAU), ln, 0.0])
			f["arcs"] = arcs
			if opens.size() >= BELT_OPENS[0] - 1 and _belt_open(s):
				ok = true
				break
		if not ok:
			f.erase("arcs")
			_unstand(f)


## The bearings at which the straight ways from gate to gate lie in this band.
static func _band_crossings(s: Dictionary, f: Dictionary) -> Array:
	var out: Array = []
	var gates: Array = s.jumps.values()
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			for k in 61:
				var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], k / 60.0)
				var rho := Vector2(p.x, p.z).length()
				if rho > float(f.inner) and rho < float(f.radius):
					out.append(atan2(p.z, p.x))
	return out


static func _unstand(f: Dictionary) -> void:
	f.erase("stand")
	f.erase("half_h")
	f["field"] = not f.has("shards")


## Does every gate reach every other gate, the exchange and the Outposts by
## open space (clear_way)?
static func _belt_open(s: Dictionary) -> bool:
	var free := clear_way_free(s)
	var goals: Array = s.jumps.values() + s.get("outposts", {}).values()
	if s.has("station"):
		goals.append(s.station)
	for g in goals.slice(1):
		if clear_way(s, goals[0], g, free).is_empty():
			return false
	# A belt inside a shell must not shut the way through the shell's gaps.
	return not SHELL_TYPES.has(str(s.type)) or not s.has("lane") or shell_score(s) >= 0.95


## A shattered belt (vision QA r11: a named exotic reads as its name from
## the gate): the band breaks into 3-4 arcs with wide empty gaps, each arc
## pushed a little in or out (the planet's pieces never settled into one
## ring), and big shards (120-450 m bodies) sit near the broken ends.
## bf.arcs = [[start angle, length, radial shift m]], bf.shards = [[local pos, r]].
## White dwarf (vision 24 Dec): a planet came too near and was torn apart
## (WD 1145+017). Its debris goes half round the star: a wide dense head that
## thins into a tail, the other half open. Turned so that the straight ways
## between the gates run into it, best into the head.
const CHARGED_IN := 0.35    # a brown dwarf's charged belt, system radii
const CHARGED_OUT := 0.6
const TORN_IN := 0.3        # system radii
const TORN_OUT := 0.7
const TORN_LONG := deg_to_rad(200.0)
const TORN_CORE := 4200.0   # m, the biggest piece's radius
const TORN_BESIDE := 0.25   # this far to either side of a straight way it still stands
const TORN_TAIL := 0.3      # the tail's end is this share of the head's width
static func _tear_planet(s: Dictionary) -> void:
	var R := radius_of(s)
	var rng := _srng(s, "torn planet")
	var f := {"kind": "belt", "torn": true, "stand": true, "pos": Vector3.ZERO, "radius": R * TORN_OUT, "inner": R * TORN_IN, "mid": R * (TORN_IN + TORN_OUT) * 0.5,
		"width": R * (TORN_OUT - TORN_IN), "half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25}
	var gates: Array = s.jumps.values()
	var from := rng.randf_range(0.0, TAU)
	var best := -1.0
	for k in 48:
		var start := fposmod(from + TAU * k / 48.0, TAU)
		f["arcs"] = [[start, TORN_LONG, 0.0, TORN_TAIL]]
		var score := 0.0
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				var most := 0.0
				for q in range(1, 40):
					var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], q / 40.0)
					if BeltField.at(f, p):
						most = maxf(most, BeltField.arc_wide(f, p))
				# Broadside, too: where it ends close beside the way, cruise steers a
				# ship past the debris for nothing (0.9 clear ways, flown 24 Dec).
				var side := ((gates[j] as Vector3) - (gates[i] as Vector3)).cross(Vector3.UP).normalized() * R * TORN_BESIDE
				var least := INF
				for o: float in [-1.0, 0.0, 1.0]:
					var n := 0.0
					for q in range(1, 40):
						var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], q / 40.0) + side * o
						n += BeltField.arc_wide(f, p) if BeltField.at(f, p) else 0.0
					least = minf(least, n)
				score += most + least / 5.0
		if score > best + 0.01:
			best = score
			f["best"] = start
	f.arcs = [[f.best, TORN_LONG, 0.0, TORN_TAIL]]
	f.erase("best")
	# What is left of its core leads, pieces of its crust follow, smaller and
	# smaller: seen from the gates, and solid like every shard.
	f["shards"] = []
	for k in 16:
		for t in 12:
			var u := 0.12 if k == 0 else rng.randf_range(0.03, 0.2 + 0.05 * k)
			var r := TORN_CORE if k == 0 else rng.randf_range(0.35, 0.8) * TORN_CORE * (1.0 - 0.85 * u) * 0.3
			var d := Vector3.RIGHT.rotated(Vector3.UP, -(float(f.arcs[0][0]) + TORN_LONG * u))
			var c := d * (float(f.mid) + (0.0 if k == 0 else rng.randf_range(-0.38, 0.38)) * float(f.width) * BeltField.arc_wide(f, d)) + Vector3.UP * (0.0 if k == 0 else rng.randfn(0.0, 0.05) * float(f.width))
			if is_free(s, c, r + 800.0) and f.shards.all(func(o): return c.distance_to(o[0]) > r + float(o[1]) + 1500.0):
				f.shards.append([c, r])
				break
	s.features.append(f)


## Orange dwarf (vision 28 Dec, specs/orange-dwarf-plan.md): the rock that a giant
## planet herds, as Jupiter does the Hilda asteroids: three great clusters at the
## corners of a triangle, thin bands from one to the next. All the rich ore lies in
## the clusters, no more in all than before. One stands near each gate, the third
## as far from both. The openings in the bands lie off the straight ways.
const TRIO_TLDR := "Three ore clusters hide whoever is in them, and hold the neutronium"
const TRIO_DESC := "An orange star whose rock is herded by a giant planet: three thick clusters, as far from each other as they can be, and thin bands between them. All the rich ore and all the neutronium lie in the clusters. Among their rocks others see you only within 1.5 km, a cruising ship within 2.5 km, and a shot or a mining laser shows you to everybody here for some seconds. Cruise crawls in the rock; each band has an opening."
const TRIO_AT := 0.62          # system radii, where a cluster stands
const TRIO_R := 0.15           # its radius
const TRIO_DIP := 0.43         # how far out a band's middle runs at least; where a straight
                               # way passes farther out, the band bends out across it
const TRIO_BAND := 0.045       # half a band's width
const TRIO_OPEN := 0.1         # half an opening's width
const TRIO_OFF := 0.6          # rad from the straight way to an opening
const TRIO_GIANT := 0.78       # how far out the planet that herds them goes round
const TRIO_ORE := 2600.0       # m between two rich fields
static func _make_trio(s: Dictionary, settings: Dictionary, mats: Dictionary) -> void:
	var R := radius_of(s)
	var rng := _srng(s, "trio")
	var gates: Array = s.jumps.values().map(func(g): return Vector3(g.x, 0.0, g.z))
	var f := {"kind": "belt", "stand": true, "pos": Vector3.ZERO, "radius": R * (TRIO_AT + TRIO_R), "inner": R * (TRIO_AT - TRIO_R), "mid": R * TRIO_AT,
		"width": R * TRIO_R * 2.0, "half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25,
		"trio": {"turn": 0.0, "at": R * TRIO_AT, "r": R * TRIO_R, "dip": [R * TRIO_DIP, R * TRIO_DIP, R * TRIO_DIP], "band": R * TRIO_BAND}}
	# Turned so that every gate has a cluster as near as the next gate has, the one
	# in the middle is as far from all, and no straight way leads through one.
	var from := rng.randf_range(0.0, TAU)
	var best := INF
	var turn := from
	for k in 60:
		f.trio.turn = from + TAU / 3.0 * k / 60.0
		var at := BeltField.trio_spots(f)
		var near: Array = gates.map(func(g): return at.map(func(c): return (c as Vector3).distance_to(g)).min())
		var bad: float = (near.max() - near.min()) / R
		bad += float(at.map(func(c): var d: Array = gates.map(func(g): return (c as Vector3).distance_to(g)); return d.max() - d.min()).min()) / R
		for i in gates.size():
			for j in range(i + 1, gates.size()):
				for c: Vector3 in at:
					var gap: float = Geometry3D.get_closest_point_to_segment(c, gates[i], gates[j]).distance_to(c)
					bad += 4.0 * maxf(0.0, TRIO_R + 0.02 - gap / R)
		if bad < best - 0.0001:
			best = bad
			turn = f.trio.turn
	f.trio.turn = fposmod(turn, TAU)
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			var c: Vector3 = Geometry3D.get_closest_point_to_segment(Vector3.ZERO, gates[i], gates[j])
			var on := fposmod(atan2(c.z, c.x) - float(f.trio.turn), TAU) / (TAU / 3.0)
			if c.length() > R * (TRIO_DIP - 0.1) and c.length() < R * 0.7:   # (farther out they are neighbours: that way stays free)
				f.trio.dip[int(on) % 3] = maxf(f.trio.dip[int(on) % 3], minf(c.length() + R * 0.09, R * TRIO_GIANT))
	# An opening in each band, where no straight way crosses it.
	var straight := []
	for i in gates.size():
		for j in range(i + 1, gates.size()):
			for k in 121:
				var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], k / 120.0)
				if BeltField.at(f, p):
					straight.append(atan2(p.z, p.x))
	var opens := []
	for k in 3:
		var most := -INF
		var where := 0.0
		var half: float = TRIO_OPEN * R / float(f.trio.dip[k])
		var edge := asin(TRIO_R / TRIO_AT) + half * 1.1   # it leaves the clusters whole
		for q in 21:
			var a: float = f.trio.turn + TAU / 3.0 * k + lerpf(edge, TAU / 3.0 - edge, q / 20.0)
			var off := PI
			for c: float in straight:
				off = minf(off, absf(angle_difference(a, c)))
			off = -absf(minf(off, TRIO_OFF + 0.5) - TRIO_OFF)
			if off > most + 0.001:
				most = off
				where = a
		opens.append([where, half])
	f["arcs"] = []
	for k in 3:
		var to: Array = opens[(k + 1) % 3]
		f.arcs.append([fposmod(float(opens[k][0]) + float(opens[k][1]), TAU), fposmod(float(to[0]) - float(opens[k][0]), TAU) - float(opens[k][1]) - float(to[1]), 0.0])
	s.features.append(f)
	# The planet that herds them: outside the band that has most room beside it.
	var pd: Dictionary = ST.PLANETS["gas"]
	var pr := minf(float(pd.r[1]) * Space.planet(str(s.type)), _planet_cap(s, pd.r[1]))
	var spots := range(3).filter(func(k): return float(f.trio.dip[k]) < R * (TRIO_GIANT - 0.2)).map(func(k): return Vector3.RIGHT.rotated(Vector3.UP, -(float(f.trio.turn) + TAU / 3.0 * (k + 0.5))) * R * TRIO_GIANT)
	spots.sort_custom(func(x, y): return gates.map(func(g): return (g as Vector3).distance_to(x)).min() > gates.map(func(g): return (g as Vector3).distance_to(y)).min())
	for p: Vector3 in spots:
		if is_free(s, p, pr + 1500.0):
			s.planets.append([p, pr, rng.randi(), "gas"])
			s.keep.append([p, pr * 1.25 + 200.0])
			s.features.append({"kind": "rings", "pos": p, "radius": pr * 2.1, "planet": s.planets.size() - 1})   # (bare: no ore more than before)
			break
	# The fields a belt has strung along it, as many as before.
	for k in rng.randi_range(5, 9):
		var mat := _pick_mat(rng, mats, settings)
		var a: float = f.trio.turn + TAU * rng.randf()
		if mat != "":
			_add_pocket(s, rng, Vector3(cos(a), 0.0, sin(a)) * BeltField.trio_line(f, a).x, mat, rng.randf() < 0.25, rng.randi_range(3, 8), settings, TYPES[s.type])


## Every rich field goes into the clusters, the fattest first and always into the
## one that holds least: the three are worth the same. What belongs to something
## else that people fly to (a wreck's scrap, a plate's) stays with it.
static func _rich_to_trio(s: Dictionary) -> void:
	var f: Dictionary = s.features.filter(func(x): return x.has("trio"))[0]
	var ore := {}
	for r in s.rocks:
		ore[int(r[5])] = float(ore.get(int(r[5]), 0.0)) + float(r[3])
	var own: Array = []
	for x in s.features:
		if x.kind != "belt" and x.kind != "rings":
			own.append(x.pos)
			own.append_array(x.get("plates", []).map(func(q): return q.pos * 1.06))
	var free: Array = range(s.pockets.size()).filter(func(n): return not own.any(func(q): return (q as Vector3).distance_to(s.pockets[n].pos) < 400.0))
	free.sort_custom(func(x, y): return ore.get(x, 0.0) > ore.get(y, 0.0) or (ore.get(x, 0.0) == ore.get(y, 0.0) and x < y))
	var go: Array = free.filter(func(n): return s.pockets[n].rich)
	go.append_array(free.filter(func(n): return not s.pockets[n].rich and str(s.pockets[n].material) != "strange_matter"))
	var rng := _srng(s, "trio ore")
	var at := BeltField.trio_spots(f)
	# A field worth more than all else goes to the cluster that is as far from every gate.
	var fair := {}
	for c: Vector3 in at:
		var d: Array = s.jumps.values().map(func(g): return c.distance_to(g))
		fair[c] = d.max() - d.min()
	at.sort_custom(func(x, y): return fair[x] < fair[y])
	var has := [0.0, 0.0, 0.0]
	var laid: Array = []
	for n: int in go:
		if not s.pockets[n].rich and has.min() > has.max() * 0.6:
			break   # (plain ore only where a map has too little of the rich)
		var k := has.find(has.min())
		has[k] += float(ore.get(n, 0.0)) + 1.0
		var best: Vector3 = at[k]
		var most := -INF
		for t in 24:
			var p: Vector3 = at[k] + Vector3.RIGHT.rotated(Vector3.UP, rng.randf_range(0.0, TAU)) * float(f.trio.r) * 0.82 * sqrt(rng.randf()) + Vector3.UP * rng.randf_range(-500.0, 500.0)
			var gap: float = laid.reduce(func(m, q): return minf(m, p.distance_to(q)), INF)
			if gap > most:
				most = gap
				best = p
			if gap > TRIO_ORE * 1.5:
				break
		laid.append(best)
		_move_pocket(s, n, best - (s.pockets[n].pos as Vector3))


## Shattered belt (vision 25 Dec, "the gorge"): a planet broke in two. Its two
## halves still stand side by side, glowing where they broke, and what flew off
## lies along the orbit it had, from rim to rim: there is no way round. The
## clear way leads between the halves; through the rock costs 2 to 3 times that.
const SPLIT_BODY := 7000.0        # m, the planet's radius
const SPLIT_OPEN := 4000.0        # half the gap between the halves
const SPLIT_W := [0.26, 0.24, 0.22, 0.19, 0.16]   # half the bank's width, system radii: the widest that leaves the gates free
const SPLIT_OFF := [0.36, 0.42, 0.48, 0.5, 0.52, 0.54]  # its middle's distance from the star
const SPLIT_BOW := 0.22           # how much nearer the star its ends lie, at one system radius
const SPLIT_STAR := 0.14          # system radii: the line through the gap passes the star at least this far off
const SPLIT_ROCK := 0.6           # a straight way lies in rock for at least this much of the bank: it must cost
static func _split_planet(s: Dictionary) -> bool:
	var R := radius_of(s)
	var rng := _srng(s, "split planet")
	var gates: Array = s.jumps.values().map(func(g): return Vector3(g.x, 0.0, g.z))
	var from := rng.randf_range(0.0, TAU)
	var near_star := maxf(star_reach(s) * 1.5, inner_orbit(s) * 0.5) + 3000.0
	var best := {}
	var best_score := -INF
	for w: float in SPLIT_W:
		for o: float in SPLIT_OFF:
			if (o - w) * R < near_star:
				continue
			for k in 48:
				var a := from + TAU * k / 48.0
				var f := {"kind": "belt", "stand": true, "pos": Vector3.ZERO, "radius": R, "inner": R * (1.0 - 2.0 * w), "mid": R * (1.0 - w), "width": 2.0 * R * w,
					"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25,
					"split": {"dir": Vector3(cos(a), 0.0, sin(a)), "side": Vector3(-sin(a), 0.0, cos(a)), "off": o * R, "bow": SPLIT_BOW / R, "along": 0.0, "at": Vector3.ZERO, "open": SPLIT_OPEN, "body": SPLIT_BODY, "speed": 750.0}}
				if gates.any(func(g): return absf(BeltField.split_across(f, g)) < w * R + 4000.0):
					continue
				# Which straight ways it cuts, and where.
				var cut: Array = []
				var pairs: Array = []
				for i in gates.size():
					for j in range(i + 1, gates.size()):
						var u := BeltField.split_across(f, gates[i])
						if u * BeltField.split_across(f, gates[j]) > 0.0:
							continue
						pairs.append([gates[i], gates[j]])
						var line: Array = []
						for q in range(1, 60):
							var p: Vector3 = (gates[i] as Vector3).lerp(gates[j], q / 60.0)
							var x := BeltField.split_across(f, p)
							if absf(x) < w * R:
								line.append(Vector2(p.dot(f.split.side), absf(x)))
						cut.append(line)
				if pairs.is_empty() and gates.size() > 1:
					continue
				for q in range(-24, 25):
					var t := q * 0.025 * R
					if absf(t) < SPLIT_STAR * R:
						continue
					var at: Vector3 = f.split.side * t + f.split.dir * (float(f.split.off) - float(f.split.bow) * t * t)
					# Every pair it parts counts most, then rock, then a short way through.
					var score := pairs.size() * 10.0 + w * 20.0
					for p in pairs:
						var e := signf(BeltField.split_across(f, p[0]))
						var mouth: Vector3 = f.split.dir * (w * R + 6000.0) * e
						score -= ((p[0] as Vector3).distance_to(at + mouth) + mouth.length() * 2.0 + (at - mouth).distance_to(p[1])) / (p[0] as Vector3).distance_to(p[1]) * 12.0
					# The straight ways miss the halves and lie in rock most of the bank through.
					if score > best_score and cut.all(func(line): return line.all(func(c): return c.y > SPLIT_BODY or absf(c.x - t) > SPLIT_OPEN + SPLIT_BODY + 2500.0) \
							and line.filter(func(c): return absf(c.x - t) > SPLIT_OPEN + maxf(0.0, c.y - SPLIT_BODY * 0.85) * BeltField.SPLIT_FUNNEL).size() >= line.size() * SPLIT_ROCK):
						best_score = score
						best = f.duplicate(true)
						best.split.along = t
						best.split.at = at
	if best.is_empty():
		return false
	var c: Dictionary = best.split
	best["halves"] = []
	for e: float in [-1.0, 1.0]:
		best.halves.append_array(_half_world(rng, (c.at as Vector3) + c.side * e * SPLIT_OPEN, c.side * e, SPLIT_BODY))
		s.keep.append([(c.at as Vector3) + c.side * e * (SPLIT_OPEN + SPLIT_BODY * 0.37), SPLIT_BODY * 1.06])
	# What broke off floats round them, thinner farther out along the bank.
	best["shards"] = []
	for k in 26:
		for t in 12:
			var r := rng.randf_range(180.0, 1500.0) * (1.0 if k < 8 else 0.5)
			var d := (SPLIT_OPEN + SPLIT_BODY * (rng.randf_range(1.0, 2.4) if k < 14 else rng.randf_range(2.4, 7.0))) * (1.0 if k % 2 == 0 else -1.0)
			var tt := float(c.along) + d
			var p: Vector3 = c.side * tt + c.dir * (float(c.off) - float(c.bow) * tt * tt + rng.randfn(0.0, 0.3) * float(best.width) * 0.5) + Vector3.UP * rng.randfn(0.0, 2600.0)
			if p.length() < R * 0.97 and BeltField.at(best, p) and is_free(s, p, r + 800.0) and best.shards.all(func(o): return p.distance_to(o[0]) > r + float(o[1]) + 800.0):
				best.shards.append([p, r])
				break
	s.features.append(best)
	return true


## Half a planet of radius r as solid balls, its broken face through `c`
## looking away from `out`: [[pos, radius, which half (0/1)], ...]. The picture
## (PhenomenaArt.half_world) is drawn round exactly these.
static func _half_world(rng: RandomNumberGenerator, c: Vector3, out: Vector3, r: float) -> Array:
	var balls: Array = []
	var up := Vector3.UP
	var on := out.cross(up).normalized()
	# Rows of [ball radius, distance from the middle of the face, how many], in
	# halves' radii: the big ones make the body, the small ones its broken rim.
	for row in [[0.5, 0.0, 1], [0.43, 0.36, 7], [0.29, 0.2, 5], [0.29, 0.62, 14], [0.17, 0.78, 24], [0.1, 0.87, 34]]:
		var turn := rng.randf() * TAU
		for k: int in row[2]:
			var a := turn + TAU * (k + rng.randf_range(-0.2, 0.2)) / float(row[2])
			var br: float = r * float(row[0]) * (1.0 if row[2] == 1 else rng.randf_range(0.86, 1.0))
			# No flat cut: the face stands out here and is broken in there, up to 5 %.
			var deep := br + r * 0.05 * rng.randf()
			balls.append([c + out * deep + (on * cos(a) + up * sin(a)) * r * float(row[1]), br])
	return balls


## The best ore lies bare on the broken faces, most of the other Ferrite in the
## rock beside the opening.
static func _ore_on_faces(s: Dictionary, f: Dictionary) -> void:
	var rng := _srng(s, "ore on faces")
	var c: Dictionary = f.split
	var worth := {}
	for r in s.rocks:
		if int(r[5]) >= 0:
			worth[int(r[5])] = float(worth.get(int(r[5]), 0.0)) + float(r[3])
	var order: Array = range(s.pockets.size()).filter(func(n): return str(s.pockets[n].material) == "ferrite")
	order.sort_custom(func(x, y): return float(worth.get(x, 0.0)) > float(worth.get(y, 0.0)))
	for i in order.size():
		var n: int = order[i]
		for t in 60:
			var e := 1.0 if (i + t / 30) % 2 == 0 else -1.0
			var to: Vector3
			if i < 8:
				var a := rng.randf() * TAU
				var d := float(c.body) * sqrt(rng.randf()) * 0.8
				to = (c.at as Vector3) + c.side * e * (float(c.open) - 650.0) + c.dir * cos(a) * d + Vector3.UP * sin(a) * d * 0.75
			elif i < order.size() * 0.75:
				var x := rng.randf_range(-0.85, 0.85) * float(f.width) * 0.5
				to = (c.at as Vector3) + c.dir * x + c.side * e * (float(c.open) + maxf(0.0, absf(x) - float(c.body) * 0.85) * BeltField.SPLIT_FUNNEL + rng.randf_range(500.0, 9000.0)) + Vector3.UP * rng.randfn(0.0, 900.0)
			else:
				break
			var room := 1300.0 if i < 8 else 1800.0
			if to.length() < radius_of(s) * 0.95 and range(s.pockets.size()).all(func(m): return m == n or to.distance_to(s.pockets[m].pos) > room) and f.halves.all(func(o): return to.distance_to(o[0]) > float(o[1]) + (500.0 if i < 8 else 900.0)) and f.shards.all(func(o): return to.distance_to(o[0]) > float(o[1]) + 900.0):
				_move_pocket(s, n, to - (s.pockets[n].pos as Vector3))
				break


## Where to steer for from `a` to stay on the middle line through the gap, with
## `next` the way's next corner: INF when that leg does not lead through it.
static func gorge_lead(f: Dictionary, a: Vector3, next: Vector3, speed: float) -> Vector3:
	var c: Dictionary = f.split
	var here := (a - (c.at as Vector3)).dot(c.dir)
	var there := (next - (c.at as Vector3)).dot(c.dir)
	if not on_gorge_line(f, next) or absf(here) > float(f.width) * 0.5 + 15000.0 or absf(a.dot(c.side) - float(c.along)) > float(c.open) + 12000.0:
		return Vector3.INF
	var ahead := here + signf(there - here) * clampf(speed * 1.5, 8000.0, 18000.0)
	if absf(ahead - here) > absf(there - here):
		return Vector3.INF
	return (c.at as Vector3) + c.dir * ahead


static func on_gorge_line(f: Dictionary, p: Vector3) -> bool:
	return absf(p.dot(f.split.side) - float(f.split.along)) < 100.0


## The route grid's cells are 5 km and more, the opening is 8: the cells along
## its middle are open, and count as lying on that line.
static func _in_gorge(f: Dictionary, p: Vector3, cell: float) -> bool:
	return absf(p.dot(f.split.side) - float(f.split.along)) < cell * 0.75 and absf((p - (f.split.at as Vector3)).dot(f.split.dir)) < float(f.width) * 0.5 + cell


static func _on_gorge_line(s: Dictionary, p: Vector3, cell: float) -> Vector3:
	for f in s.features:
		if f.has("split") and _in_gorge(f, p, cell):
			return p + (f.split.side as Vector3) * (float(f.split.along) - p.dot(f.split.side))
	return p


## The metal of the torn planet lies in its debris, most of it in the head.
static func _ore_in_debris(s: Dictionary) -> void:
	var rng := _srng(s, "ore in debris")
	var f: Dictionary = s.features.filter(func(x): return x.get("torn", false))[0]
	for n in s.pockets.size():
		if str(s.pockets[n].material) != "ferrite":
			continue
		for t in 40:
			var a: float = float(f.arcs[0][0]) + float(f.arcs[0][1]) * (0.04 + 0.9 * rng.randf() * rng.randf())
			var d := Vector3(cos(a), 0.0, sin(a))
			var to: Vector3 = d * (float(f.mid) + rng.randf_range(-0.4, 0.4) * float(f.width) * BeltField.arc_wide(f, d * float(f.mid)))
			if range(s.pockets.size()).all(func(m): return m == n or to.distance_to(s.pockets[m].pos) > 1800.0) and f.shards.all(func(o): return to.distance_to(o[0]) > float(o[1]) + 900.0):
				_move_pocket(s, n, to - (s.pockets[n].pos as Vector3))
				break


static func _shatter(s: Dictionary, bf: Dictionary, rng: RandomNumberGenerator) -> void:
	# Vision 23 Dec: crossing it must matter, so three quarters of the ring
	# are rock and every gate faces rock, with a broken end in view beside it.
	var n := rng.randi_range(4, 5)
	var gap_total := rng.randf_range(0.22, 0.28) * TAU
	var cuts: Array = []
	for k in n:
		cuts.append(rng.randf_range(0.6, 1.4))
	var cut_sum: float = cuts.reduce(func(a, b): return a + b, 0.0)
	var gaps: Array = []
	var g_sum := 0.0
	for k in n:
		gaps.append(rng.randf_range(0.6, 1.4))
		g_sum += gaps[k]
	var a := rng.randf_range(0, TAU)
	var w: float = float(bf.width) * 0.5
	var arcs: Array = []
	for k in n:
		var ln: float = (TAU - gap_total) * cuts[k] / cut_sum
		arcs.append([fposmod(a, TAU), ln, rng.randf_range(-0.45, 0.45) * w])
		a += ln + gap_total * gaps[k] / g_sum
	var best_t := 0.0
	var best_m := -INF
	for k in 72:
		var m := INF   # the worst gate: how far inside its arc (radians, enough at BELT_OPEN_OFF)
		for to in s.jumps:
			var ja := atan2(s.jumps[to].z, s.jumps[to].x)
			var gm := -1.0
			for arc in arcs:
				var into := fposmod(ja - float(arc[0]) - k * TAU / 72.0, TAU)
				if into < float(arc[1]):
					gm = minf(minf(into, float(arc[1]) - into), BELT_OPEN_OFF)
			m = minf(m, gm)
		if m > best_m + 0.001:
			best_m = m
			best_t = k * TAU / 72.0
	for arc in arcs:
		arc[0] = fposmod(float(arc[0]) + best_t, TAU)
	bf.arcs = arcs
	var shards: Array = []
	for arc in arcs:
		for k in rng.randi_range(2, 4):
			# Near a broken end, else anywhere along the arc.
			var t := rng.randf_range(0.0, 0.18) if k == 0 else (1.0 - rng.randf_range(0.0, 0.18) if k == 1 else rng.randf())
			var ang: float = arc[0] + arc[1] * t
			var rr: float = float(bf.mid) + float(arc[2]) + rng.randf_range(-0.5, 0.5) * w
			var r := rng.randf_range(120.0, 450.0)
			var c := Vector3(cos(ang) * rr, rng.randf_range(-0.02, 0.02) * w, sin(ang) * rr)
			if is_free(s, c, r + 800.0):
				shards.append([c, r])
	bf.shards = shards


static func _pick_mat(rng: RandomNumberGenerator, mats: Dictionary, settings: Dictionary) -> String:
	var total := 0.0
	for m in mats:
		total += mats[m] * minf(_abund(m, settings), 1.0)
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for m in mats:
		r -= mats[m] * minf(_abund(m, settings), 1.0)
		if r <= 0.0:
			return m
	return mats.keys()[0]


## Material in a rock: grows with its size (amount in raw units).
static func _amount(rad: float, rich: bool, mat: String, settings: Dictionary) -> float:
	var base := rad * rad * 0.9 * (1.6 if rich else 1.0)
	return roundf(base * _abund(mat, settings))


static func _turn_content(s: Dictionary, a: float) -> void:
	var b := Basis(Vector3.UP, a)
	for p in s.pockets:
		p.pos = b * p.pos
	for r in s.rocks:
		r[0] = b * r[0]
		var m: Dictionary = r[7]
		if m.has("c"):
			m.c = b * m.c
			m.off = b * m.off
		if m.has("p0"):
			m.p0 = b * m.p0
			m.dir = b * m.dir
	for g in s.gas:
		g[0] = b * g[0]
	for p in s.planets:
		p[0] = b * p[0]
		if p.size() >= 5:
			p[4].a0 -= a
	for k in s.keep:
		k[0] = b * k[0]
	for f in s.features:
		f.pos = b * f.pos
		if f.has("lobe_seed"):
			f.yaw = float(f.get("yaw", 0.0)) + a   # its puffs turn with the home
		if f.has("phase"):
			f.phase -= a
		if f.has("motion"):
			f.motion.p0 = b * f.motion.p0
			f.motion.dir = b * f.motion.dir
		if f.has("a"):
			f.a = b * f.a
			f.b = b * f.b
		for pl in f.get("plates", []):
			pl.pos = b * pl.pos
			pl.yaw -= a
		for arc in f.get("arcs", []):
			arc[0] = fposmod(float(arc[0]) - a, TAU)
		if f.has("trio"):
			f.trio.turn = fposmod(float(f.trio.turn) - a, TAU)
		if f.has("split"):
			for k in ["dir", "side", "at"]:
				f.split[k] = b * f.split[k]
			for h in f.halves:
				h[0] = b * h[0]
		for sh in f.get("shards", []):
			sh[0] = b * sh[0]
	s["outpost_dir"] = b * Vector3(1, 0, 0)


## How far out a home Outpost sits: OUTPOST_RADIUS, or further out when a
## big star's heat reaches past it (red giants, carbon stars, TZOs).
static func outpost_r(s: Dictionary) -> float:
	if s.has("home_outpost_frac"):
		return radius_of(s) * float(s.home_outpost_frac)   # fair homes: same share of the system for every team
	return minf(maxf(maxf(OUTPOST_RADIUS, star_reach(s) + 3000.0), inner_orbit(s)), radius_of(s) * 0.75)


## Nothing settles nearer the centre than this (Space.INNER_ORBIT star
## radii, plus a binary's orbit): the star never fills the view from a world.
static func inner_orbit(s: Dictionary) -> float:
	var st := star_of(s)
	if not st.kind in ["star", "gas"]:
		return 0.0
	return minf(float(st.r) * Space.INNER_ORBIT + float(st.binary), radius_of(s) * Space.INNER_SHARE)


## Outposts: one per home team, at outpost_r next to the home field.
## Teams sharing a home system get spots on opposite sides.
static func _place_outposts(s: Dictionary, _rng: RandomNumberGenerator) -> void:
	s["outposts"] = {}
	var k := 0
	for t in s.homes:
		var dir: Vector3 = Basis(Vector3.UP, PI * k) * s.outpost_dir
		s.outposts[t] = dir * outpost_r(s)
		k += 1
	# Keep the home field clear right at the Outpost.
	for r in s.rocks:
		for t in s.outposts:
			var o: Vector3 = s.outposts[t]
			if r[0].distance_to(o) < 220.0 + r[1]:
				r[0] = o + (r[0] - o).normalized() * (220.0 + r[1])
				if r[7].has("off"):
					r[7].off = r[0] - r[7].c


# --- Wormholes ------------------------------------------------------------------
# G: rare (well below 15% of matches), same-system or system-to-system, and
# three kinds: "permanent" (open all match), "announced" (a 60 s warning to
# everyone, then open a few minutes) and "random" (opens without warning).
# Real basis: a traversable (Morris-Thorne) wormhole needs exotic matter to
# hold its throat open; unstable ones pinch off. The whole schedule comes
# from the seed, so every machine agrees.
const WORM_WARN := 60.0

static func _make_wormholes(g: Dictionary, rng: RandomNumberGenerator, settings: Dictionary) -> void:
	var chance := float(settings.get("wormholes", 0.08))
	if rng.randf() >= chance:
		return
	var n: int = g.systems.size()
	var roll := rng.randf()
	var kind := "permanent" if roll < 0.35 else ("announced" if roll < 0.75 else "random")
	var forced: String = str(settings.get("wormhole_kind", ""))
	if forced in ["permanent", "announced", "random"]:
		kind = forced
	var t := rng.randf_range(300.0, 720.0)
	var count := 1 if kind == "permanent" else 4
	for k in count:
		# A quarter join two far points of one system (a shortcut across it).
		var pair: Array = []
		if rng.randf() < 0.25 or n < 2:
			var sid := rng.randi_range(0, n - 1)
			pair = [sid, sid]
		else:
			var pairs: Array = []
			for a in n:
				for b in range(a + 1, n):
					if not b in g.systems[a].links:
						pairs.append([a, b])
			if pairs.is_empty():
				for a in n:
					for b in range(a + 1, n):
						pairs.append([a, b])
			pair = pairs[rng.randi_range(0, pairs.size() - 1)]
		var ends: Array = []
		for sid in pair:
			var sy: Dictionary = g.systems[sid]
			# Vision (space-big): mouths in open space, outside the nearest
			# orbit and well clear of worlds and gates.
			var w0 := maxf(8000.0 * _k(sy), inner_orbit(sy) * 1.1)
			var w1 := minf(maxf(15000.0 * _k(sy), w0 + 20000.0), radius_of(sy) * 0.85)
			var e := _free_point(sy, rng, w0, w1, WORM_CLEAR, 0.9)
			if sy.has("tangle"):
				# Tangled space: a mouth inside one of its hollows (never the void).
				var hs: Array = sy.tangle.hollows
				var h: Dictionary = hs[rng.randi_range(0, hs.size() - 1)]
				e = h.pos + _rand_dir(rng) * float(h.r) * 0.35
				ends.append(e)
				continue
			if ends.size() == 1 and pair[0] == pair[1]:
				# The other end: across the system, never next to the first.
				for attempt in 20:
					if e.distance_to(ends[0]) > 12000.0 * _k(sy):
						break
					e = _free_point(sy, rng, w0, w1, WORM_CLEAR, 0.9)
			ends.append(e)
		var w := {"a": pair[0], "b": pair[1], "pos_a": ends[0], "pos_b": ends[1], "kind": kind}
		if kind == "permanent":
			w.open = 0.0
			w.close = 1.0e9
		else:
			var open := rng.randf_range(240.0, 480.0)
			w.open = t
			w.close = t + open
			w.warn = t - WORM_WARN if kind == "announced" else t
			t += open + rng.randf_range(300.0, 600.0)
		g.wormholes.append(w)


# --- System notes (tooltip) --------------------------------------------------------
# TL;DR + Shift detail, from the same numbers the generator used.

const AMOUNT_WORDS := ["None", "Low", "Medium", "High", "Huge"]

static func _info(g: Dictionary, s: Dictionary) -> Dictionary:
	var t: Dictionary = TYPES[s.type]
	var by_mat := {}
	var total := 0.0
	var rare_here := {}
	for r in s.rocks:
		if Items.is_rare(str(r[2])):
			rare_here[str(r[2])] = true
		if not EconDefs.MATERIALS.has(r[2]):
			continue   # plain or rare matter (a line of its own)
		by_mat[r[2]] = float(by_mat.get(r[2], 0.0)) + float(r[3])
		total += float(r[3])
	for gc in s.gas:
		by_mat["volatiles"] = float(by_mat.get("volatiles", 0.0)) + float(gc[3]) * 0.3
		total += float(gc[3]) * 0.3
	var mats := by_mat.keys()
	mats.sort_custom(func(a, b): return by_mat[a] > by_mat[b])
	var common: Array = []
	var uncommon: Array = []
	var rare: Array = []
	for m in mats:
		var share: float = by_mat[m] / maxf(total, 1.0)
		if share >= 0.3:
			common.append(m)
		elif share >= 0.07:
			uncommon.append(m)
		else:
			rare.append(m)
	var amount_lv := 0
	if total > 0.0:
		amount_lv = clampi(int(total / 9000.0) + 1, 1, 4)
	var rock_kinds := {}
	for r in s.rocks:
		rock_kinds[r[6]] = int(rock_kinds.get(r[6], 0)) + 1
	var hazards: Array = []
	var st := star_of(s)
	if st.kind == "star" and st.kill > 0.0:
		hazards.append(["Corona", "Instant death within %.1f km of the star." % (st.kill / 1000.0)])
		hazards.append(["Heat band", "Burns shields, then the star-facing side, out to %.1f km. Harvestable with collectors, shields, power and fire crews." % (st.heat / 1000.0)])
	elif st.kind == "gas":
		hazards.append(["Gas ball", "The %.1f km ball of gas: drag, then crushing damage deeper in. Skim the top for Volatiles." % (st.r / 1000.0)])
	elif st.kind == "hole":
		hazards.append(["Event horizon", "Lost for good within %.1f km." % (st.kill / 1000.0)])
		hazards.append(["Accretion disc", "Burns in the plane out to %.1f km; skimmers get ore." % (st.heat / 1000.0)])
	elif st.kind == "white_hole":
		hazards.append(["Centre", "Instant death within %.1f km." % (st.kill / 1000.0)])
	var base_hazards := hazards.size()   # star-level ones, shown before a system is scouted
	for e: String in t.effects:
		var k := "radiation_zone" if e == "radiation" and GIANT_RAD.has(str(s.type)) else e
		hazards.append([ST.EFFECTS[k].name, ST.EFFECTS[k].line])
	if s.has("devour_at"):
		hazards.append(["Devoured", "Everything here falls in within about %d min; then the pull reaches across the whole system (lone black hole)." % int(float(s.devour_at) / 60.0)])
	if (not s.planets.is_empty() or st.g > 0.0) and not "pull" in t.effects:   # one hazard, one name, once (vision, 28 Dec)
		hazards.append([ST.EFFECTS.gravity.name, ST.EFFECTS.gravity.line])
	var feats: Array = []
	var seen := {}
	for f in s.features:
		if seen.has(f.kind):
			continue
		seen[f.kind] = true
		var fd: Dictionary = ST.FEATURES[f.kind]
		if f.get("wide", false):
			fd = {"name": "Second sun", "line": "A full star far out with its own heat band; it does not move."}
		if f.has("arm") and f.arm.has("disc"):
			fd = {"name": "Gas discs", "line": ST.FEATURES.nebula_emission.line}
		var cnt := 0
		for o in s.features:
			if o.kind == f.kind:
				cnt += 1
		feats.append([fd.name + (" x%d" % cnt if cnt > 1 and f.kind != "world_tail" else ""), fd.line])
	if s.get("retrograde", false):
		feats.append([ST.EFFECTS.retrograde.name, ST.EFFECTS.retrograde.line])
	if not s.get("storms", []).is_empty():
		feats.append(["Meteor field x%d" % s.storms.size() if s.storms.size() > 1 else "Meteor field", ST.FEATURES.meteor_field.line])
	for w in g.get("wormholes", []):
		# Only the permanent kind is known from the start; the others are news.
		if w.get("kind", "") == "permanent" and (w.a == s.id or w.b == s.id):
			var other: String = "the far side of this system" if w.a == w.b else g.systems[w.b if w.a == s.id else w.a].name
			feats.append([ST.FEATURES.wormhole.name, "Open all match: a shortcut to %s." % other])
			break
	var planets: Array = []
	for p in s.planets:
		planets.append(ST.PLANETS[p[3]].name)
	var traders := "None"
	if s.get("merchant", false):
		traders = "Exchange%s, %s haulers" % [" on a planet" if s.has("station_planet") else "", ["no", "few", "some", "many"][clampi(int(s.get("haulers", 0)), 0, 3)]]
	elif not s.homes.is_empty():
		traders = "Home: no Exchange"
	var pir := float(s.get("pirate_odds", 0.0))
	var nests: int = s.get("nests", []).size()
	var pirates := "None"
	if not s.homes.is_empty():
		pirates = "Raids possible"
	elif nests > 0 or pir > 0.0:
		pirates = "%s (%d nest%s)" % [level(pir * 2.0, ["None", "Low", "Medium", "High", "Very high"]), nests, "" if nests == 1 else "s"]
	var rare_lines: Array = []
	for m in Items.RARE:
		if rare_here.has(m):
			rare_lines.append([ST.RARE_MATTER[m].name, ST.RARE_MATTER[m].line])
	var lv := int(s.get("level", ST.hostility(s.type)))
	var trio: bool = s.features.any(func(f): return f.has("trio"))
	return {"tldr": CHAIN_TLDR if s.has("chain") else TWIN_TLDR if s.has("twin") else TRIO_TLDR if trio else str(t.tldr), "level": lv, "base_hazards": base_hazards, "rarity": str(ST.RARITY_WORD[ST.rarity(s.type)]),
		"size_km": int(round(radius_of(s) * 2.0 / 1000.0)), "home_boost": float(s.get("home_boost", 0.0)),
		"type_name": str(t.name), "desc": CHAIN_DESC if s.has("chain") else TWIN_DESC if s.has("twin") else TRIO_DESC if trio else str(t.desc),
		"real": str(t.get("real", "")), "rare_matter": rare_lines,
		"common": common, "uncommon": uncommon, "rare": rare, "amount": AMOUNT_WORDS[amount_lv],
		"rock_kinds": rock_kinds, "hazards": hazards, "features": feats, "planets": planets,
		"traders": traders, "pirates": pirates}


static func level(v: float, words: Array) -> String:
	return words[clampi(int(roundf(v)), 0, words.size() - 1)]

# --- Tangled space (G 2026-12-10: an anomalous, non-Euclidean system) ---------------
## Our own design: separate fog hollows that wrap (leave one edge, come back
## in at the opposite one), joined by throats whose ends ignore geometry. In
## every hollow the throat on the shortest way to each jump gate is lit
## (s.tangle.next). All fixed per match: learnable, never worth mapping.
const TANGLE_GATE_R := 2300.0      # room for the 850 m arrival plus throats
const TANGLE_HUB_R := 2500.0
const TANGLE_HEART_R := 3000.0
const TANGLE_GAP := 2500.0         # void between two hollows
const TANGLE_SEED_R := 35.0        # the tiny throat into the heart


static func _fill_tangle(s: Dictionary, rng: RandomNumberGenerator, settings: Dictionary) -> void:
	var t: Dictionary = TYPES[s.type]
	var R := radius_of(s)
	var unturn := Basis(Vector3.UP, float(s.get("_turn", 0.0))).inverse()
	var hollows: Array = []
	for to in s.get("jumps", {}):
		hollows.append({"pos": unturn * (s.jumps[to] as Vector3), "r": TANGLE_GATE_R, "gate": int(to), "heart": false})
	var gates := hollows.size()
	var sizes: Array = [TANGLE_HUB_R]
	for k in rng.randi_range(2, 4):
		sizes.append(rng.randf_range(1500.0, 2400.0))
	sizes.append(TANGLE_HEART_R)
	for i in sizes.size():
		var r: float = sizes[i]
		var best := Vector3.ZERO
		var best_gap := -INF
		for attempt in 300:
			var p := _disc_point(rng, 2000.0, R * 0.8, 0.3)
			p.y = clampf(p.y, -2500.0, 2500.0)
			var gap := INF
			for h in hollows:
				gap = minf(gap, p.distance_to(h.pos) - r - float(h.r))
			if gap >= TANGLE_GAP:
				best = p
				best_gap = gap
				break
			if gap > best_gap:
				best_gap = gap
				best = p
		hollows.append({"pos": best, "r": r, "gate": -1, "heart": i == sizes.size() - 1})
	var heart := hollows.size() - 1
	var hub := gates
	# Links: a random tree over the hub and maze hollows, every gate hangs
	# off one of them, then a few loops (and sometimes a throat back into
	# its own hollow). The heart has one way in: the tiny seed throat.
	var inner: Array = range(hub, heart)
	var edges: Array = []
	for i in range(1, inner.size()):
		edges.append([inner[i], inner[rng.randi_range(0, i - 1)]])
	for g in gates:
		edges.append([g, inner[rng.randi_range(0, inner.size() - 1)]])
	for k in rng.randi_range(1, 2):
		var a := int(inner[rng.randi_range(0, inner.size() - 1)])
		var b := rng.randi_range(0, heart - 1)
		if a != b and not _has_edge(edges, a, b):
			edges.append([a, b])
	if rng.randf() < 0.5:
		var a: int = inner[rng.randi_range(0, inner.size() - 1)]
		edges.append([a, a])
	var throats: Array = []
	for e in edges:
		var ta := _tangle_throat(hollows, throats, rng, e[0], rng.randf_range(90.0, 160.0))
		var tb := _tangle_throat(hollows, throats, rng, e[1], rng.randf_range(90.0, 160.0))
		throats[ta]["to"] = tb
		throats[tb]["to"] = ta
	# Funnels (G 13:15): several angled entrances in one hollow all lead into
	# the same room, each down its own tunnel to its own exit, so a group
	# arrives spread out. Exits only let you in: fly back into one and you
	# come straight out of it again (the endless stairs).
	var plain: Array = edges.filter(func(e): return e[0] != e[1])
	_shuffle(rng, plain)
	for k in mini(rng.randi_range(1, 2), plain.size()):
		var e: Array = plain[k]
		for sib in 2:
			var ta := _tangle_throat(hollows, throats, rng, e[0], rng.randf_range(70.0, 110.0))
			var tb := _tangle_throat(hollows, throats, rng, e[1], rng.randf_range(70.0, 110.0))
			throats[ta]["to"] = tb
			throats[ta]["funnel"] = true
			throats[tb]["to"] = tb
			throats[tb]["exit_only"] = true
	var seed_from: int = inner[rng.randi_range(1, inner.size() - 1)] if inner.size() > 1 else hub
	var sa := _tangle_throat(hollows, throats, rng, seed_from, TANGLE_SEED_R)
	var sb := _tangle_throat(hollows, throats, rng, heart, rng.randf_range(120.0, 160.0))
	throats[sa]["to"] = sb
	throats[sb]["to"] = sa
	throats[sa]["seed"] = true
	# Shortest way to every gate, per hollow: the throat to take (-1 = here).
	var next := {}
	for g in gates:
		next[hollows[g].gate] = _tangle_next(hollows, throats, g)
	# Thorn vines: straight capsules wall to wall (local to the hollow),
	# clear of throats, gates and arrival lanes. The seed throat sits on one.
	for hi in hollows.size():
		var h: Dictionary = hollows[hi]
		var vines: Array = []
		var keep: Array = []
		for th in throats:
			if th.h == hi:
				keep.append([th.pos - h.pos, float(th.r) + 160.0])
		if h.gate >= 0:
			keep.append([Vector3.ZERO, 650.0])
			keep.append([-h.pos.normalized() * Gen_ARRIVE, 450.0])
		var want := rng.randi_range(4, 7) + (2 if h.heart else 0)
		for attempt in want * 12:
			if vines.size() >= want:
				break
			var a: Vector3 = _rand_dir(rng) * float(h.r) * 0.98
			var b: Vector3 = _rand_dir(rng) * float(h.r) * 0.98
			if a.distance_to(b) < h.r * 0.9:
				continue
			var vr := rng.randf_range(25.0, 60.0)
			var ok := true
			for k in keep:
				if _seg_dist(a, b, k[0]) < k[1] + vr:
					ok = false
					break
			if ok:
				vines.append([a, b, vr])
		h["vines"] = vines
		h["tint_seed"] = rng.randi() % 1000
		# Curved rooms (G 13:15): hyperbolic ones hold more space than their
		# size (you crawl toward the edge), spherical ones less (you race to
		# it and come back in from the far side). The hidden heart is
		# hyperbolic: a huge room behind a tiny door.
		var roll := rng.randf()
		h["curve"] = "flat" if h.gate >= 0 else ("hyperbolic" if h.heart or roll < 0.35 else ("spherical" if roll < 0.7 else "flat"))
		# Echoes: sensors here see every ship in the system, each as 0-8
		# copies turned about an axis through its hollow (G: "the same one
		# 0-8x on the radar"). Gate hollows stay honest.
		h["echo"] = 1 if h.gate >= 0 else [0, 1, 1, 2, 2, 3, 3, 4, 5, 6, 8][rng.randi_range(0, 10)]
		h["echo_axis"] = _rand_dir(rng)
	# Rocks: a few pockets per hollow, rich exotic geodes and lumen in the heart.
	s["pockets"] = []
	s["rocks"] = []
	s["gas"] = []
	s["planets"] = []
	s["landmarks"] = []
	s["features"] = []
	s["keep"] = []
	for hi in hollows.size():
		var h: Dictionary = hollows[hi]
		var n := 6 if h.heart else rng.randi_range(1, 3)
		for k in n:
			var c := Vector3.ZERO
			for attempt in 30:
				c = _rand_dir(rng) * rng.randf_range(0.2, 0.6) * h.r
				var ok: bool = int(h.gate) < 0 or c.length() > 700.0
				for th in throats:
					if th.h == hi and c.distance_to(th.pos - h.pos) < float(th.r) + 350.0:
						ok = false
				for vn in h.vines:
					if _seg_dist(vn[0], vn[1], c) < float(vn[2]) + 250.0:
						ok = false
				if ok:
					break
			var mat := "exotics" if h.heart and k % 2 == 0 else ("lumen" if h.heart else _pick_mat(rng, t.mats, settings))
			if mat == "":
				continue
			_add_pocket(s, rng, h.pos + c, mat, h.heart, rng.randi_range(3, 8), settings, t)
		s.keep.append([h.pos, float(h.r)])
	s["tangle"] = {"hollows": hollows, "throats": throats, "next": next}


const Gen_ARRIVE := 850.0          # Galaxy.JUMP_ARRIVE_IN


static func _has_edge(edges: Array, a: int, b: int) -> bool:
	for e in edges:
		if (e[0] == a and e[1] == b) or (e[0] == b and e[1] == a):
			return true
	return false


static func _rand_dir(rng: RandomNumberGenerator) -> Vector3:
	for k in 20:
		var v := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if v.length() > 0.1 and v.length() <= 1.0:
			return v.normalized()
	return Vector3.FORWARD


static func _seg_dist(a: Vector3, b: Vector3, p: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## A throat in hollow hi: 0.55-0.8 of the way out, apart from its others.
static func _tangle_throat(hollows: Array, throats: Array, rng: RandomNumberGenerator, hi: int, r: float) -> int:
	var h: Dictionary = hollows[hi]
	var p := Vector3.ZERO
	for attempt in 60:
		p = h.pos + _rand_dir(rng) * rng.randf_range(0.55, 0.8) * float(h.r)
		var ok := true
		for th in throats:
			if th.h == hi and p.distance_to(th.pos) < float(th.r) + r + 500.0:
				ok = false
				break
		if h.gate >= 0 and (p.distance_to(h.pos) < 900.0 or p.distance_to(h.pos - (h.pos as Vector3).normalized() * Gen_ARRIVE) < r + 600.0):
			ok = false
		if ok:
			break
	throats.append({"h": hi, "pos": p, "r": r, "to": -1})
	return throats.size() - 1


## Per hollow: the throat that starts the shortest way to hollow `goal`.
static func _tangle_next(hollows: Array, throats: Array, goal: int) -> Array:
	var dist: Array = []
	dist.resize(hollows.size())
	dist.fill(-1)
	dist[goal] = 0
	var queue: Array = [goal]
	var out: Array = []
	out.resize(hollows.size())
	out.fill(-1)
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		for ti in throats.size():
			var th: Dictionary = throats[ti]
			if th.to < 0 or int(throats[th.to].h) != cur:
				continue
			var from: int = th.h
			if dist[from] < 0:
				dist[from] = dist[cur] + 1
				out[from] = ti
				queue.append(from)
	return out
