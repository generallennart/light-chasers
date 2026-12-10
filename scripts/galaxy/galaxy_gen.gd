class_name GalaxyGen
## Builds a match map as plain data, the same on every machine for the same
## seed and settings. Rules from the design bible ("Galaxy and system
## generation"):
##   - one system per two players, 3 to 5, joined by jump lanes a few
##     light-years long; every system has 2 or 3 lanes, no long dead ends;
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

const SPACING := 40000.0          # metres between system centres in the world
const RADIUS := 6000.0            # disc radius, metres
const JUMP_RADIUS := 5400.0       # jump points sit this far out
const PLANE_BAND := 300.0         # "near the plane"
const NEAR_PLANE_SHARE := 0.6     # share of content inside the band
const OUTPOST_RADIUS := 2600.0    # where the home Outpost sits

## type -> look and content. weights only matter for neutral systems.
const TYPES := {
	"common":    {"name": "Common", "weight": 30, "pockets": [22, 32], "mats": {"ferrite": 6, "volatiles": 3, "biomass": 1},
		"star": Color("fff4e0"), "sky": Color("070a14"), "ambient": Color("3a4258"), "star_size": 260.0,
		"note": "steady mining"},
	"rich":      {"name": "Rich vein", "weight": 20, "pockets": [26, 36], "mats": {"ferrite": 6, "lumen": 4, "volatiles": 1},
		"star": Color("ffe58a"), "sky": Color("0a0a10"), "ambient": Color("4a4636"), "star_size": 300.0,
		"note": "Ferrite and Lumen 2x; crowded fields slow big ships"},
	"verdant":   {"name": "Verdant", "weight": 12, "pockets": [18, 26], "mats": {"biomass": 6, "ferrite": 2, "volatiles": 1},
		"star": Color("eef0d8"), "sky": Color("0a0e0a"), "ambient": Color("3e4636"), "star_size": 220.0,
		"note": "Biomass 3x; flora hides small ships"},
	"nebula":    {"name": "Nebula", "weight": 12, "pockets": [16, 24], "mats": {"volatiles": 6, "ferrite": 3},
		"star": Color("c08a40"), "sky": Color("1a1208"), "ambient": Color("4a3a24"), "star_size": 0.0,
		"note": "vision cut to 400 m; Volatiles 3x"},
	"dwarf":     {"name": "White dwarf", "weight": 10, "pockets": [12, 18], "mats": {"lumen": 5, "ferrite": 2},
		"star": Color("cfe6ff"), "sky": Color("020306"), "ambient": Color("1a1e2a"), "star_size": 60.0,
		"note": "low light, cold: thrusters 20% weaker; Lumen rings"},
	"shattered": {"name": "Shattered belt", "weight": 10, "pockets": [30, 40], "mats": {"ferrite": 8, "volatiles": 1},
		"star": Color("ffb070"), "sky": Color("0c0806"), "ambient": Color("4a3a30"), "star_size": 420.0,
		"note": "Ferrite 3x in a dense belt; tight lanes"},
	"pulsar":    {"name": "Pulsar", "weight": 3, "pockets": [14, 20], "mats": {"lumen": 4, "exotics": 1, "ferrite": 2},
		"star": Color("ffffff"), "sky": Color("04040a"), "ambient": Color("30344a"), "star_size": 90.0,
		"note": "a sweeping beam every 40 s ions shields; Exotics", "rare": true},
	"blackhole": {"name": "Black hole", "weight": 3, "pockets": [14, 20], "mats": {"exotics": 1, "ferrite": 3, "volatiles": 1},
		"star": Color("ffc890"), "sky": Color("020204"), "ambient": Color("24202a"), "star_size": 180.0,
		"note": "gravity pull; past the pale ring a ship is lost; Exotics", "rare": true},
	"derelict":  {"name": "Derelict graveyard", "weight": 3, "pockets": [16, 24], "mats": {"ferrite": 4, "exotics": 1, "volatiles": 1},
		"star": Color("c0603c"), "sky": Color("0a0504"), "ambient": Color("3a2a26"), "star_size": 240.0,
		"note": "old wrecks with salvage; dormant drones wake when disturbed", "rare": true},
}
const HOME_TYPES := ["common", "rich"]
## Bible abundance knob: absent / scarce / normal / rich.
const ABUNDANCE := {"absent": 0.0, "scarce": 0.5, "normal": 1.0, "rich": 1.8}

const SYLLABLES := ["ka", "ve", "lo", "ri", "sen", "tal", "mor", "ae", "qu", "dra", "ni", "os", "tir", "ul", "zan", "pe", "cor", "vas", "il", "ny"]


## settings: Net.settings. players: humans at match start (bots don't count).
static func system_count(settings: Dictionary, players: int) -> int:
	var n := int(settings.get("systems", 0))
	if n <= 0:
		n = ceili(maxi(players, 1) / 2.0)
	var teams := team_count(settings)
	return clampi(maxi(n, teams), 3, 5)


static func team_count(settings: Dictionary) -> int:
	return clampi(int(settings.get("teams", 2)), 2, 4)


static func generate(seed_value: int, settings: Dictionary, players: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n := system_count(settings, players)
	var teams := team_count(settings)
	var g := {"seed": seed_value, "teams": teams, "systems": [], "lanes": []}

	# --- Layout: a ring (no dead ends), a line for 3 systems with 2 teams so
	# a neutral system sits between the homes. 5 systems get one chord.
	var lanes: Array = []
	if n == 3 and teams == 2:
		lanes = [[0, 1], [1, 2]]
	else:
		for i in n:
			lanes.append([i, (i + 1) % n])
		if n == 5:
			lanes.append([1, 3])
	# Homes: as far apart in lane hops as possible.
	var homes := _pick_homes(n, lanes, teams, settings.get("separate_starts", false))

	# Galaxy-map positions (light-years): around a circle, jittered.
	var ly: Array = []
	for i in n:
		var a := TAU * i / n + rng.randf_range(-0.25, 0.25) + PI * 0.5
		var r := 5.0 + rng.randf_range(-0.8, 0.8) + (1.0 if n == 5 else 0.0)
		if n == 3 and teams == 2:   # a line: home, middle, home
			ly.append(Vector2((i - 1) * 6.0 + rng.randf_range(-0.6, 0.6), rng.randf_range(-1.5, 1.5)))
		else:
			ly.append(Vector2(cos(a), sin(a)) * r)

	# Types: homes share one type (fair start), neutrals roll.
	var home_type: String = HOME_TYPES[rng.randi_range(0, 1)]
	var names_used := {}
	for i in n:
		var home_of := []
		for t in teams:
			if homes[t] == i:
				home_of.append(t)
		var type := home_type if not home_of.is_empty() else _roll_type(rng)
		var nm := _name(rng, names_used)
		g.systems.append({
			"id": i, "name": nm, "type": type, "ly": ly[i], "homes": home_of,
			"offset": Vector3((i - (n - 1) * 0.5) * SPACING, 0, 0),
			"links": [], "jumps": {},
		})
	for l in lanes:
		var a: int = l[0]
		var b: int = l[1]
		g.systems[a].links.append(b)
		g.systems[b].links.append(a)
		g.lanes.append([a, b, snappedf(ly[a].distance_to(ly[b]), 0.1)])
	# Jump points face the system they lead to, as on the galaxy map.
	for s in g.systems:
		for to in s.links:
			var d: Vector2 = (ly[to] - s.ly).normalized()
			s.jumps[to] = Vector3(d.x, rng.randf_range(-0.03, 0.03), -d.y) * JUMP_RADIUS
	# Merchants: one per two systems (lobby knob), never in a home.
	var merchants := int(settings.get("merchants", -1))
	if merchants < 0:
		merchants = n / 2
	var neutral: Array = []
	for s in g.systems:
		s["merchant"] = false
		if s.homes.is_empty():
			neutral.append(s.id)
	_shuffle(rng, neutral)
	for k in mini(merchants, neutral.size()):
		g.systems[neutral[k]].merchant = true

	# Content. Home template generated once and turned for each home.
	var home_seed := rng.randi()
	for s in g.systems:
		var srng := RandomNumberGenerator.new()
		srng.seed = home_seed if not s.homes.is_empty() else rng.randi()
		_fill_system(s, srng, settings, not s.homes.is_empty())
		if not s.homes.is_empty():
			# Turn the shared layout so homes look different but hold the same.
			var turn := rng.randf_range(0, TAU)
			_turn_content(s, turn)
			_place_outposts(s, rng)
		else:
			# Pirates live in neutral systems.
			var nests := srng.randi_range(0, 2) if int(settings.get("pirates", 1)) > 0 else 0
			s["nests"] = []
			for k in nests:
				s.nests.append(_disc_point(srng, 1800.0, 5000.0, 0.8))
			if s.merchant:
				s["station"] = _disc_point(srng, 1500.0, 3500.0, 1.0)
	# Meteor fields (G 2026-12-10: FTL-style constant bombardment, distinct
	# from single asteroids). Own rng per system, so the rest stays the same.
	for s in g.systems:
		var mrng := RandomNumberGenerator.new()
		mrng.seed = hash([seed_value, s.id, "storms"])
		_make_storms(s, mrng, settings)
	return g


## Meteor fields: [{pos (local), radius, rate (meteors per minute per ship)}].
## Clear of the star, the Outposts, jump points and stations. Lobby
## "meteor_fields" (true) turns them off.
const STORM_COUNT := {"shattered": [2, 3], "rich": [1, 2], "common": [1, 1], "nebula": [0, 1], "derelict": [1, 2]}
const STORM_RATE := 24.0          # meteors per minute per ship inside a field
const STORM_RADIUS := [650.0, 1100.0]


static func _make_storms(s: Dictionary, rng: RandomNumberGenerator, settings: Dictionary) -> void:
	s["storms"] = []
	if not bool(settings.get("meteor_fields", true)):
		return
	var range_n: Array = STORM_COUNT.get(s.type, [0, 1])
	var n := rng.randi_range(range_n[0], range_n[1])
	var keep_clear: Array = []
	for t in s.get("outposts", {}):
		keep_clear.append([s.outposts[t], 2600.0])
	for to in s.get("jumps", {}):
		keep_clear.append([s.jumps[to], 1300.0])
	if s.has("station"):
		keep_clear.append([s.station, 1500.0])
	var tries := 0
	while s.storms.size() < n and tries < 60:
		tries += 1
		var r := rng.randf_range(STORM_RADIUS[0], STORM_RADIUS[1])
		var p := _disc_point(rng, 1800.0 + r, 5600.0 - r * 0.5, 0.8)
		var ok := true
		for kc in keep_clear:
			if p.distance_to(kc[0]) < kc[1] + r:
				ok = false
				break
		for st in s.storms:
			if p.distance_to(st.pos) < st.radius + r + 600.0:
				ok = false
		if ok:
			var rate := STORM_RATE * rng.randf_range(0.7, 1.4) * float(settings.get("meteor_rate", 1.0))
			s.storms.append({"pos": p, "radius": r, "rate": rate, "drift": rng.randf_range(0.0, TAU)})


static func _pick_homes(n: int, lanes: Array, teams: int, separate: bool) -> Array:
	var dist := _hops(n, lanes)
	# Try every combination of distinct systems (n <= 5, teams <= 4: tiny).
	var best: Array = []
	var best_score := -1.0
	for combo in _combos(n, mini(teams, n)):
		var mn := 99
		var sum := 0
		for a in combo:
			for b in combo:
				if a < b:
					mn = mini(mn, dist[a][b])
					sum += dist[a][b]
		var score := mn * 100.0 + sum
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


static func _roll_type(rng: RandomNumberGenerator) -> String:
	var total := 0
	for t in TYPES:
		total += TYPES[t].weight
	var r := rng.randi_range(0, total - 1)
	for t in TYPES:
		r -= TYPES[t].weight
		if r < 0:
			return t
	return "common"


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
	var y := rng.randf_range(-PLANE_BAND, PLANE_BAND) if rng.randf() < plane_share else rng.randf_range(-1400.0, 1400.0)
	return Vector3(cos(a) * r, y, sin(a) * r)


## Pockets of rocks, gas clouds, planets. Rocks: [local pos, radius,
## material, amount, size class, pocket index].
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
	# Planets first (scenery, anchors), clear of the star and jump points.
	for k in rng.randi_range(2, 4):
		var p := _disc_point(rng, 1600.0, 5000.0, 0.9)
		s.planets.append([p, rng.randf_range(220.0, 600.0), rng.randi()])
	for k in n_pockets:
		var mat := _pick_mat(rng, mats, settings)
		if mat == "":
			continue
		# Homes: a few rich pockets close to the Outpost spot (+X side before
		# turning), the rest spread out.
		var centre: Vector3
		if home and k < 6:
			centre = Vector3(OUTPOST_RADIUS, 0, 0) + Vector3(rng.randf_range(-900, 900), rng.randf_range(-150, 150), rng.randf_range(-900, 900))
			if centre.distance_to(Vector3(OUTPOST_RADIUS, 0, 0)) < 350.0:
				centre += Vector3(0, 0, 500)
		else:
			centre = _disc_point(rng, 900.0, 5600.0)
		if s.type == "shattered" and rng.randf() < 0.6:
			# The dense belt: a ring at about 3.5 km.
			var a := rng.randf_range(0, TAU)
			centre = Vector3(cos(a) * 3500.0, rng.randf_range(-80, 80), sin(a) * 3500.0)
		var count := rng.randi_range(2, 8)
		var rich := rng.randf() < 0.3
		s.pockets.append({"pos": centre, "material": mat, "rich": rich, "count": count})
		var pk: int = s.pockets.size() - 1
		for r in count:
			var big := rng.randf() < 0.25
			var rad := rng.randf_range(10.0, 20.0) if big else rng.randf_range(2.5, 5.0)
			var size := "medium" if big else "small"
			if r == 0 and not big:
				rad = rng.randf_range(10.0, 20.0)
				size = "medium"
			var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.4), rng.randf_range(-1, 1)) * (40.0 + count * 12.0)
			var amount := _amount(rad, rich, mat, settings)
			s.rocks.append([centre + off, rad, mat, amount, size, pk])
	# Landmarks: large rocks (80-200 m), where forward outposts anchor.
	for k in rng.randi_range(2, 4):
		var p := _disc_point(rng, 1200.0, 5200.0, 0.8)
		var rad := rng.randf_range(40.0, 100.0)
		s.rocks.append([p, rad, "ferrite", _amount(rad, false, "ferrite", settings) * 0.5, "large", -1])
	# Gas clouds (Volatiles), no collision.
	var clouds := rng.randi_range(1, 2) + (2 if s.type == "nebula" else 0)
	for k in clouds:
		var p := _disc_point(rng, 1200.0, 5200.0, 0.8)
		var amt := 2000.0 * _abund("volatiles", settings) * (3.0 if s.type == "nebula" else 1.0)
		if amt > 0.0:
			s.gas.append([p, rng.randf_range(150.0, 320.0), "volatiles", amt])


static func _abund(mat: String, settings: Dictionary) -> float:
	return ABUNDANCE.get(str(settings.get("abundance_" + mat, "normal")), 1.0)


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
	for g in s.gas:
		g[0] = b * g[0]
	for p in s.planets:
		p[0] = b * p[0]
	s["outpost_dir"] = b * Vector3(1, 0, 0)


## Outposts: one per home team, at OUTPOST_RADIUS next to the home field.
## Teams sharing a home system get spots on opposite sides.
static func _place_outposts(s: Dictionary, _rng: RandomNumberGenerator) -> void:
	s["outposts"] = {}
	var k := 0
	for t in s.homes:
		var dir: Vector3 = Basis(Vector3.UP, PI * k).rotated(Vector3.UP, 0.0) * s.outpost_dir
		dir = Basis(Vector3.UP, PI * k) * s.outpost_dir
		s.outposts[t] = dir * OUTPOST_RADIUS
		k += 1
	# Keep the home field clear right at the Outpost.
	for r in s.rocks:
		for t in s.outposts:
			var o: Vector3 = s.outposts[t]
			if r[0].distance_to(o) < 220.0 + r[1]:
				r[0] = o + (r[0] - o).normalized() * (220.0 + r[1])
