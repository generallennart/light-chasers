class_name Finds
extends RefCounted
## Rare finds in the galaxy (G 2026-12-10: positive luck for newcomers, not
## overdone; "a new player may randomly find a half done ship. fix it and then
## be the mvp off that alone"). Galaxy-variety places them (s.finds), galaxy
## spawns them when a team first scouts one; this file owns what is inside and
## how they are claimed. All numbers are knobs (vision, provisional).
##
##   derelict:  an old broken-up hull, salvaged like a wreck by anyone at
##              EconDefs.SALVAGE_DERELICT ("lost ships are simply lost")
##   cache:     loose loot drifting there: refined goods plus rare matter;
##              it still needs collectors / EVA and storage to bank
##   half_ship: an abandoned preset with many parts unbuilt (ghosts), no crew.
##              Walk aboard (EVA, hatch, dock spike) and sit in its cockpit:
##              it joins your team. Finish it at a dock at normal prices.

const TEAM := 10                      # abandoned ships belong to nobody
const DERELICT_VALUE := [300.0, 800.0, 2000.0]     # by tier 1..3
const CACHE_VALUE := [250.0, 600.0, 1400.0]
const CACHE_RARE := [["heavy_metals"], ["neutronium", "exotics"], ["axion_condensate", "antimatter", "strange_matter"]]
const CACHE_RARE_SHARE := 0.5         # share of a cache's value that is rare matter
## Half ships by tier: small, mid, up to a Frigate (vision: tier sets the class).
const HALF_SHIPS := [["Wayfarer", "Dart", "Mosquito"], ["Ranger", "Lancer", "Pathfinder"], ["Vanguard", "Ravager", "Redoubt"]]
const HALF_GHOST := Vector2(0.4, 0.7) # share of the other parts left unbuilt
## Kept built so a lone newcomer can fly it home: cockpit, one power source,
## a few thrusters, the jump drive, hatches.
const KEEP_THRUSTERS := 3
const CACHE_ROUND := Vector2(10.0, 14.0)   # m from its middle the pieces float
const CACHE_NEAR := 400.0             # a cache is gone when nothing floats this close to its place
const WORDS := {"cache": "a cache of drifting goods", "derelict": "a derelict to salvage", "half_ship": "an abandoned ship"}

var econ: Node
var arena: Node
var placed: Array = []                # {kind, pos, sys, id} of the galaxy's finds still there
var _opened := {}                     # system id -> true: its finds are out
var ships := {}                       # half ship id -> find dict (until claimed)


func _init(the_econ: Node) -> void:
	econ = the_econ
	arena = the_econ.arena


## Host, once a second: the galaxy's finds (GalaxyGen s.finds) appear when the
## first team scouts their system, and leave the map when they are used up.
func step() -> void:
	var g = arena.get("galaxy")
	if g == null or not g.built:
		return
	for sys in g.system_count():
		var s: Dictionary = g.system(sys)
		if s.get("finds", []).is_empty() or _opened.has(sys):
			continue
		for team in g.known:
			if int(g.known[team][sys]) == 1:
				_opened[sys] = true
				for f in s.finds:
					open(f, s, team)
				break
	placed = placed.filter(_still_there)


func open(f: Dictionary, s: Dictionary, team: int) -> void:
	var find := f.duplicate()
	find.pos = arena.galaxy.to_world(int(s.id), f.pos)
	var id := spawn_find(find)
	if id == 0:
		return
	var piece := _strange_piece(find, int(s.id)) if int(find.get("strange", 0)) > 0 else 0
	placed.append({"kind": f.kind, "pos": find.pos, "sys": int(s.id), "id": id, "piece": piece})
	econ._tell_team(team, "FOUND in %s: %s%s. Fly there and have a look" % [s.name, WORDS[f.kind], ", Strange matter beside it" if piece != 0 else ""])
	arena.log_event("find_placed", {"kind": f.kind, "system": s.name, "tier": f.tier})


## One piece of strange matter (GalaxyGen.STRANGE_MATCH) floats beside the find.
## Unlike other pickups it stays until somebody takes it.
func _strange_piece(find: Dictionary, sys: int) -> int:
	var id: int = econ.drift.spawn("strange_matter", float(find.strange), find.pos + Vector3(0, 60, 0), Vector3.ZERO, sys)
	if id != 0:
		econ.drift.items[id].born = INF
	return id


func _still_there(p: Dictionary) -> bool:
	if econ.drift.items.has(p.get("piece", 0)):
		return true
	match p.kind:
		"derelict":
			return econ.wrecks.has(p.id)
		"half_ship":
			return ships.has(p.id) and arena.ships.has(p.id) and arena.ships[p.id].alive
	for id in econ.drift.items:
		var it: Dictionary = econ.drift.items[id]
		if Economy.same_sys(int(it.get("sys", -1)), p.sys) and it.pos.distance_to(p.pos) < CACHE_NEAR:
			return true
	return false


## For the map: [[kind, world position, system id]] of the finds still there.
func snapshot() -> Array:
	return placed.map(func(p): return [p.kind, p.pos, p.sys])


static func _tier(find: Dictionary) -> int:
	return clampi(int(find.get("tier", 1)), 1, 3) - 1


## Puts a find into the world. find = {kind, pos, tier, seed, sys} (sys = the
## system id it lies in; pos is in that system's frame). Returns the wreck id (derelict), the number of
## pickups (cache) or the ship id (half ship); 0 if nothing was made.
func spawn_find(find: Dictionary) -> int:
	if not econ.multiplayer.is_server():
		return 0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(find.get("seed", 1))
	var pos: Vector3 = find.get("pos", Vector3.ZERO)
	var t := _tier(find)
	match str(find.get("kind", "")):
		"derelict":
			return _derelict(pos, t, rng, int(find.get("sys", -1)))
		"cache":
			return _cache(pos, t, rng, int(find.get("sys", -1)))
		"half_ship":
			return _half_ship(find, pos, t, rng)
	return 0


func _derelict(pos: Vector3, t: int, rng: RandomNumberGenerator, sys := -1) -> int:
	var v: float = DERELICT_VALUE[t]
	var pool := {"ferrite": roundf(v * 0.6), "volatiles": roundf(v * 0.4 / 2.0)}
	# Its look: a preset, a corvette at least, broken in two (BrokenHull).
	var names: Array = HALF_SHIPS[maxi(t, 1)]   # half a shuttle would be too small to see
	var was: String = names[rng.randi_range(0, names.size() - 1)]
	var radius := 10.0 + 8.0 * t
	var id: int = econ.add_wreck(pos, radius, pool, -1, null, true, [],
		Basis.from_euler(Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))), sys, was)
	if econ.wrecks.has(id):
		econ.wrecks[id].born = INF   # it has lain here for ages, as a cache: it stays until it is salvaged (vision, 29 Dec)
	return id


func _cache(pos: Vector3, t: int, rng: RandomNumberGenerator, sys := -1) -> int:
	var v: float = CACHE_VALUE[t]
	var goods := {"ferrite": roundf(v * (1.0 - CACHE_RARE_SHARE) * 0.5), "volatiles": roundf(v * (1.0 - CACHE_RARE_SHARE) * 0.25)}
	var rare_kinds: Array = CACHE_RARE[t]
	var rk: String = rare_kinds[rng.randi_range(0, rare_kinds.size() - 1)]
	goods[rk] = maxf(1.0, roundf(v * CACHE_RARE_SHARE / float(Items.KINDS[rk].value)))
	var n := 0
	for kind in goods:
		# Split into hand-sized pieces so it reads as a scattered stash.
		var left: float = goods[kind]
		var piece: float = maxf(1.0, float(Items.KINDS[kind].per_square))
		while left > 0.001 and n < 24:
			var take := minf(left, piece)
			left -= take
			# Round the rack it came from (CacheRack), near enough to read as one thing.
			var way := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.8, 0.8), rng.randf_range(-1, 1))
			var off := (way.normalized() if way.length() > 0.05 else Vector3.RIGHT) * rng.randf_range(CACHE_ROUND.x, CACHE_ROUND.y)
			var piece_id: int = econ.drift.spawn(kind, take, pos + off, Vector3.ZERO, sys)
			if piece_id != 0:
				# It has lain here for ages: still there for whoever comes, not
				# gone minutes after the first look like fresh loot.
				econ.drift.items[piece_id].born = INF
				n += 1
	return n


func _half_ship(find: Dictionary, pos: Vector3, t: int, rng: RandomNumberGenerator) -> int:
	var names: Array = HALF_SHIPS[t].filter(func(n): return DesignLib.has(n))
	if names.is_empty():
		return 0
	var name: String = names[rng.randi_range(0, names.size() - 1)]
	var data := MatchRules.with_jump_drive(DesignLib.get_design(name))
	var share := rng.randf_range(HALF_GHOST.x, HALF_GHOST.y)
	var power_kept := false
	var thrusters := 0
	for e in data.cells:
		var fam := Defs.family(e[0])
		var keep := false
		if fam in ["helm", "bridge", "command", "jump", "hatch", "door"] or e[0] == "jump_l":
			keep = true
		elif fam == "reactor" and not power_kept:
			keep = true
			power_kept = true
		elif fam == "thruster" and thrusters < KEEP_THRUSTERS:
			keep = true
			thrusters += 1
		if not keep and rng.randf() < share:
			while e.size() < 8:
				e.append(0 if e.size() == 6 else false)
			e[7] = true
	# Space-local: galaxy passes the find's system as "sys" (s.finds belong to
	# one system); -1 only for old callers (stage A derives it, counted).
	var id: int = arena.spawn_ship_at(TEAM, name, data, pos, rng.randf() * TAU, int(find.get("sys", -1)))
	ships[id] = find
	return id


## Is this an unclaimed abandoned ship?
func is_find(s: Node) -> bool:
	return s != null and s.team == TEAM


## Host: a crew member sat down in an abandoned ship's cockpit.
func claim(s: Node, team: int) -> void:
	if not is_find(s):
		return
	ships.erase(s.ship_id)
	econ.capture(s, team, "find")   # nobody loses it (team 10 is not counted)
	arena.log_event("find_claimed", {"ship": s.display_name(), "team": team})
	econ._tell_team(team, "SHIP CLAIMED: %s is yours. Fly it home and finish the unbuilt parts at your Outpost's dock" % s.design.get("name", "it"))
