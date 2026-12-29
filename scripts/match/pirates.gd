extends Node
## Pirates: NPC raiders, one of the main income sources (G). Design bible,
## "Gathering": pirates roam neutral systems in small groups and live in
## nests (0-3 per neutral system) with their guards.
##
## No raid timers (G 2026-12-09, Q38: "make it random. truly random. A
## dynamic world where NPCs do stuff and this sometimes happens"). Each
## roaming group goes about its own business: now and then, at a random
## moment (mean lobby "pirates_wander_minutes", 6; heavy x0.6), it picks a
## new place anywhere in the galaxy (home systems too, unless lobby
## "pirates_in_homes" is off: G says they attack at will) and travels
## there through the jump lanes. Whoever it meets on the way it attacks;
## nobody is singled out. Entering a home system shows a jump flash and
## tells that team, as news, not as a countdown.
##
## Pirates are team PIRATE_TEAM, flown by the normal bots for fighting; this
## node moves them between fights. Lobby "pirates": 0 off, 1 normal, 2 heavy.

const MatchRules := preload("res://scripts/match/match_rules.gd")
const PIRATE_TEAM := 8
const CHASE_RANGE := 2500.0     # a roaming group goes after ships it meets this close
const GATE_REACH := 150.0
const ROAM_RESPAWN := 300.0
const LEASH := 2200.0            # guards turn back this far from their nest
const NEST_NAME := "Pirate Nest"
## A nest's storage rooms take this many times what a ship's do. From behind nothing
## stands in front of them: at 1 two Rangers had them open 17 to 22 s after the first hit.
const NEST_STORE_HP := 8.0
const SHIPS := ["Dart", "Mosquito"]
## The hard group (vision 25 Dec, specs/npc-hands-plan.md): one in every four is
## led by one Mallet, never more. Its rocket steers itself, whoever fires it, so
## who sees the name on its label knows. Guards of a nest have none.
const LEADER := "Mallet"
const LEADER_EVERY := 4

var arena: Node
var galaxy: Node
var _info: Dictionary = {}       # ship_id -> {"mode", "home", "dest", "system", "group"}
var _groups: Dictionary = {}     # group id -> {"next": clock, "sys": goal system, "goal": world pos}
var _next_group := 1
var _roam_respawn: Array = []    # [{at, system}]
var _started := false
var _roam_clock := 0.0


func level() -> int:
	# Test lab (QA r7): "no enemies" or never-shooting enemies means no
	# pirates either.
	if int(Net.settings.get("lab_enemy_count", -1)) == 0:
		return 0
	if int(Net.settings.get("bots", 1)) in [Net.BOTS_MOVING_DUMMIES, Net.BOTS_DUMMIES]:
		return 0
	return int(Net.settings.get("pirates", 1))


func step(delta: float) -> void:
	if level() <= 0 or not galaxy.built:
		return
	var clock: float = arena.match_rules.clock
	if not _started:
		_started = true
		_spawn_world()
	for r in _roam_respawn.duplicate():
		if clock >= r.at:
			_roam_respawn.erase(r)
			_spawn_group(r.system, "roam", galaxy.to_world(r.system, GalaxyGen._disc_point(_rng(), GalaxyGen.radius_of(galaxy.system(r.system)) * 0.25, GalaxyGen.radius_of(galaxy.system(r.system)) * 0.83)))
	_roam_clock -= delta
	if _roam_clock <= 0.0:
		_roam_clock = 6.0
		_pick_roam_dests()


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


## Time until a group's next change of plan: exponential, so it can be
## seconds or half an hour (truly random, no beat to learn).
func _wander_gap() -> float:
	var mean := float(Net.settings.get("pirates_wander_minutes", 6.0)) * 60.0
	if level() >= 2:
		mean *= 0.6
	return -log(maxf(randf(), 1e-4)) * mean


# --- Nests and roaming groups -----------------------------------------------------

static func nest_design() -> Dictionary:
	var rows := [
		"# h D h # ",
		"h h h h h ",
		"D h X h D ",
		"h G R G h ",
		"# G S G # ",   # two storage rooms of two cells: what a nest is worth
	]
	var codes := {"h": "hull", "#": "armor", "X": "command", "R": "reactor", "S": "shield",
		"D": "pd", "G": "cargo"}
	var cells: Array = []
	for r in rows.size():
		for col in 5:
			var code: String = rows[r].substr(col * 2, 2)
			var part: String = codes.get(code[0], "")
			if part == "":
				continue
			if not Defs.MODULES.has(part):
				part = "hull"
			cells.append([part, col - 2, 0, r - 2, "", ""])
	# Three heavy guns look out over the bow, two on the roof and one under the
	# hull, and one looks back, where its goods lie: which side you come from is
	# up to you, but nobody leaves unhurt (vision, 28 and 29 Dec; specs/nest-danger-plan.md,
	# nest-hurts-plan.md: a lone Ranger with three aboard goes home with about 82 % hull). On the
	# roof, not in the hull: walled in they never bore on a ship level with it.
	var guns := [["laser_m", 0, 0, 1, "front"], ["laser_m", 3, 0, 1, "front"], ["laser_m", 2, 3, 1, "back"], ["laser_m", 1, 0, -1, "front"]]   # part, column, row, deck, where it looks
	for n in guns.size():
		var g: Array = guns[n]
		cells.append([g[0], g[1] - 2, g[3], g[2] - 2, "gun%d" % (n + 1), g[4]])
	return {"name": NEST_NAME, "note": "Pirate nest: a small base with its guards.", "cells": cells, "base": true, "pirate": true, "store_hp": NEST_STORE_HP}


func _spawn_world() -> void:
	for s in galaxy.data.systems:
		if not s.homes.is_empty() or galaxy.no_entry(s.id):
			continue
		for n in s.get("nests", []):
			var pos: Vector3 = galaxy.to_world(s.id, n)
			var id: int = arena.spawn_ship_at(PIRATE_TEAM, NEST_NAME, nest_design(), pos, NestRock.turn_of(n), s.id)
			_info[id] = {"mode": "nest", "home": pos, "dest": pos, "system": s.id}
			_fill(arena.ships[id], int(galaxy.data.get("seed", 0)), s.id, n)
			var guards := 2 + (1 if level() >= 2 else 0)
			for k in guards:
				var g := _spawn(s.id, galaxy.to_world(s.id, NestRock.clear(s, n + Vector3(randf_range(-150, 150), randf_range(-30, 30), randf_range(-150, 150)), 25.0)), "guard")
				_info[g].home = pos
		# pirate_odds (set per system type by GalaxyGen): 0 = no roamers start here,
		# 1 = one group, 2+ = that many groups.
		for k in int(round(float(s.get("pirate_odds", 1.0)))):
			_spawn_group(s.id, "roam", galaxy.to_world(s.id, GalaxyGen._disc_point(_rng(), GalaxyGen.radius_of(galaxy.system(s.id)) * 0.25, GalaxyGen.radius_of(galaxy.system(s.id)) * 0.83)))


## Its two storage rooms are full (vision, 25 Dec 2026; specs/nest-worth-plan.md):
## one of Volatiles, one of one kind of rare matter, drawn with the map. Once
## only. When the nest dies it drifts out like any hold (Economy.let_out).
const NEST_VOLATILES := 160.0
## What a whole nest leaves as scrap, whatever its guns cost: three heavy lasers
## make it a danger, not a better prize (vision, 28 Dec).
const NEST_SCRAP := {"ferrite": 614.0, "volatiles": 145.0}
const NEST_RARE := [["heavy_metals", 20.0], ["heavy_metals", 20.0], ["neutronium", 16.0], ["exotics", 16.0]]   # value 240, 240, 320, 480

func _fill(nest: Node, map_seed: int, sys: int, spot: Vector3) -> void:
	if arena.economy == null:
		return
	var whole := {}
	for t in nest.types:
		EconDefs.add_to(whole, EconDefs.part_cost(t))
	var scrap := {}
	for m in whole:
		scrap[m] = NEST_SCRAP.get(m, 0.0) / whole[m]
	nest.set_meta("scrap_share", scrap)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([map_seed, sys, spot.snapped(Vector3.ONE)])
	var rare: Array = NEST_RARE[rng.randi() % NEST_RARE.size()]
	var share := float(EconDefs.knob("nest_stash", 1.0))
	arena.economy.store().put(nest, "volatiles", NEST_VOLATILES * share)
	arena.economy.store().put(nest, rare[0], roundf(rare[1] * share))


## Host, for every peer's map (econ view snap "nests"): [system, place, hold,
## guards alive] of each nest that stands. True or absent: it changes at once
## when a guard dies, and the nest is out of the list when it dies itself.
func nests() -> Array:
	var out := []
	for id in _info:
		var i: Dictionary = _info[id]
		var s = arena.ships.get(id)
		if i.mode != "nest" or s == null or not s.alive:
			continue
		var guards := 0
		for g in _info:
			var gs = arena.ships.get(g)
			if _info[g].mode == "guard" and _info[g].home == i.home and gs != null and gs.alive:
				guards += 1
		out.append([i.system, i.home, arena.economy.store().store(id).duplicate(), guards])
	return out


## "Holds 160 Volatiles, 16 Neutronium. Heavy guns: three to the front, one behind. Two guards.", for who points at it on
## the map and has scouted its system.
static func nest_words(n: Array) -> String:
	var goods := PackedStringArray()
	for kind: String in n[2]:
		if n[2][kind] >= 1.0:
			goods.append("%d %s" % [int(n[2][kind]), Items.KINDS[kind].name])
	return ("Holds %s. " % ", ".join(goods) if not goods.is_empty() else "") \
		+ "Heavy guns: three to the front, one behind. " + ["No guards.", "One guard.", "Two guards.", "Three guards."][clampi(n[3], 0, 3)]


## Where in this run of four groups the led one comes: by chance, so that
## nobody can count them.
var _led_in := []

func _led() -> bool:
	if _led_in.is_empty():
		_led_in = range(LEADER_EVERY).map(func(k): return k == 0)
		_led_in.shuffle()
	return _led_in.pop_back()


## The ships of a new group, its leader first.
func group_ships(n: int) -> Array:
	var out := range(n).map(func(_k): return SHIPS[randi() % SHIPS.size()])
	if _led():
		out[0] = LEADER
	return out


func _spawn(sys: int, pos: Vector3, mode: String, design := "") -> int:
	if design == "":
		design = SHIPS[randi() % SHIPS.size()]
	# Never inside a player's reach, nor with a player inside its own (vision 12-19).
	pos = arena.clear_spawn(PIRATE_TEAM, DesignLib.get_design(design), pos, sys)
	var id: int = arena.spawn_ship_at(PIRATE_TEAM, design, {}, pos, randf() * TAU, sys)
	_info[id] = {"mode": mode, "home": pos, "dest": pos, "system": sys}
	return id


func _spawn_group(sys: int, mode: String, pos: Vector3, n := -1, only := "") -> Array:
	if galaxy.no_entry(sys):
		return []   # a lone black hole (maybe devoured mid-match): nobody spawns there
	if n < 0:
		n = randi_range(2, 3) + (1 if level() >= 2 else 0)
	var gid := _next_group
	_next_group += 1
	_groups[gid] = {"next": arena.match_rules.clock + _wander_gap(), "sys": sys, "goal": pos}
	var ids := []
	var ships := group_ships(n) if only == "" else [only]
	for k in n:
		var id := _spawn(sys, pos + Vector3(k * 40.0, 0, randf_range(-20, 20)), mode, ships[k])
		_info[id].group = gid
		ids.append(id)
	if ships[0] == LEADER:
		for id in ids:
			_info[id].leader = ids[0]
	return ids


## One pirate by itself that stays about pos: the first bounty of a match is a
## fight one person can win (vision 28 Dec). All others come in twos and threes.
func spawn_lone(sys: int, pos: Vector3) -> bool:
	if level() == 0 or galaxy.no_entry(sys):
		return false
	var ids := _spawn_group(sys, "roam", pos, 1, "Dart")
	if ids.is_empty():
		return false
	_groups[_info[ids[0]].group].next = INF
	return true


func _pick_roam_dests() -> void:
	var clock: float = arena.match_rules.clock
	var alive := {}
	for id in _info:
		var i: Dictionary = _info[id]
		if i.mode != "roam" or arena.ships.get(id) == null:
			continue
		alive[i.get("group", 0)] = true
	for gid in _groups.keys():
		if not alive.has(gid):
			_groups.erase(gid)
			continue
		var g: Dictionary = _groups[gid]
		if clock >= g.next:
			g.next = clock + _wander_gap()
			_new_plan(g)
	for id in _info:
		var i: Dictionary = _info[id]
		if i.mode != "roam":
			continue
		var s = arena.ships.get(id)
		var g: Dictionary = _groups.get(i.get("group", 0), {})
		if s == null or g.is_empty():
			continue
		var here: int = galaxy.ship_system(s)
		if here != g.sys:
			# On the way: the jump point toward the next system of the route.
			var path: Array = galaxy.route(here, g.sys, s)
			i.dest = galaxy.jump_point(here, path[0]) if not path.is_empty() else s.global_position
			i.dest_sys = here
			i.hop = path[0] if not path.is_empty() else -1
		else:
			i.hop = -1
			# dest_sys: stacked systems share coordinates, so a destination
			# names its system (a gate in the last system is stale here).
			if s.global_position.distance_to(i.dest) < 200.0 or int(i.get("dest_sys", -1)) != here or randf() < 0.05:
				# Drift around the goal: a pocket nearby is where farmers are.
				i.dest = g.goal + Vector3(randf_range(-400, 400), randf_range(-60, 60), randf_range(-400, 400))
				i.dest_sys = here


## A new place to go: any system (homes too unless "pirates_in_homes" is
## off), at a pocket, a jump point, open space, or near an Outpost.
func _new_plan(g: Dictionary) -> void:
	var homes_ok: bool = Net.settings.get("pirates_in_homes", true)
	var systems := []
	var here: int = g.get("sys", -1)
	for sy in galaxy.data.systems:
		if galaxy.no_entry(sy.id) or GalaxyGen.strange_wind(sy) > 0.0:
			continue
		if here >= 0 and sy.id != here and galaxy.route(here, sy.id).is_empty():
			continue
		if homes_ok or sy.homes.is_empty():
			systems.append(sy)
	if systems.is_empty():
		return
	var sy: Dictionary = _weighted_system(systems)
	var local: Vector3
	var roll := randf()
	if roll < 0.45 and not sy.pockets.is_empty():
		local = sy.pockets[randi() % sy.pockets.size()].pos
	elif roll < 0.65 and not sy.links.is_empty():
		local = sy.jumps[sy.links[randi() % sy.links.size()]] * 0.85
	elif roll < 0.85 and not sy.homes.is_empty():
		var t: int = sy.homes[randi() % sy.homes.size()]
		local = galaxy.local_of(galaxy.outpost_pos(t)) + GalaxyGen._disc_point(_rng(), 900.0, 2500.0)
	elif roll < 0.92 and sy.get("merchant", false) and sy.has("station"):
		local = sy.station + GalaxyGen._disc_point(_rng(), 600.0, 1500.0)   # prey on traffic at the Exchange
	else:
		# Open space, but never inside the star's own orbit (big systems).
		var r0: float = maxf(GalaxyGen.radius_of(sy) * 0.17, GalaxyGen.inner_orbit(sy) * 1.1)
		local = GalaxyGen._disc_point(_rng(), r0, maxf(r0 + 1000.0, GalaxyGen.radius_of(sy) * 0.83))
	g.sys = sy.id
	g.goal = galaxy.inside(sy.id, galaxy.to_world(sy.id, local))   # never past the system's edge


## A roaming pirate at its jump point: through the lane, like anyone else.
func _hop(s: Node, i: Dictionary) -> void:
	var from: int = galaxy.ship_system(s)
	var to: int = i.get("hop", -1)
	if to < 0:
		return
	galaxy.on_jump(s, to)
	i.system = to
	i.hop = -1
	var sy: Dictionary = galaxy.system(to)
	if sy.homes.is_empty():
		return
	# News for the teams living there (once per group and arrival).
	var key := "%d:%d" % [i.get("group", 0), to]
	if _told.has(key) and arena.match_rules.clock - float(_told[key]) < 120.0:
		return
	_told[key] = arena.match_rules.clock
	for peer in arena.crew:
		if arena.crew[peer].team in sy.homes:
			arena._tile_notice_to(peer, "PIRATES", "Pirate ships jumped into %s from %s" % [sy.name, galaxy.system(from).name])
	arena.log_event("pirates_entered", {"system": sy.name, "group": i.get("group", 0)})


var _told: Dictionary = {}


func on_destroyed(s: Node) -> void:
	var i: Dictionary = _info.get(s.ship_id, {})
	_info.erase(s.ship_id)
	arena.log_event("pirate_killed", {"ship": s.display_name(), "mode": i.get("mode", "")})
	if i.get("mode", "") == "roam":
		# Replace the group once all of it is gone.
		var left := 0
		for id in _info:
			if _info[id].mode == "roam" and _info[id].get("system", -1) == i.get("system", -2):
				left += 1
		if left == 0:
			_roam_respawn.append({"at": arena.match_rules.clock + ROAM_RESPAWN, "system": i.get("system", 0)})
	var eco = arena.get_node_or_null("Economy")
	if eco and eco.has_method("on_pirate_killed"):
		eco.on_pirate_killed(s)


# --- Flying between fights ---------------------------------------------------------

## Called for pirate ships before flight; Bot.think already set fight inputs.
func navigate(s: Node) -> void:
	var goal = _navigate(s)
	if goal != null and waits_for_leader(s, goal):
		var helm: Dictionary = s.inputs.get("helm", {})
		helm["move"] = Vector3.ZERO
		helm["boost"] = false
		helm["cruise"] = false
		s.inputs["helm"] = helm


## A Mallet's group arrives as one. Its shuttles are twice as fast: they were in
## the fight before the name of the hard ship was in sight (QA, 25 Dec). One that
## is ahead of its leader coasts, until JOINED m from the goal.
const JOINED := 600.0
const STRAGGLER := 4000.0        # m, a leader further behind is not waited for
const AHEAD := 60.0
const STUNG := 20.0              # s after a hit on any of them they all come, leader or not

func waits_for_leader(s: Node, goal: Vector3) -> bool:
	var i: Dictionary = _info.get(s.ship_id, {})
	var led = arena.ships.get(i.get("leader", 0))
	if led == null or led == s or not led.alive or not arena.same_system(led, s) or "--pirates-run-ahead" in OS.get_cmdline_user_args():
		return false
	for id in _info:   # never picked apart from afar while it waits (vision)
		var m = arena.ships.get(id)
		if m != null and _info[id].get("leader", 0) == i.leader and Defs.game_time() - m.last_hit < STUNG:
			return false
	var d: float = s.global_position.distance_to(goal)
	return d > JOINED and d < STRAGGLER and led.global_position.distance_to(s.global_position) < STRAGGLER \
		and led.global_position.distance_to(goal) > d + AHEAD


## The helm's step; where the ship is bound for, or null.
func _navigate(s: Node):
	var i: Dictionary = _info.get(s.ship_id, {})
	if i.is_empty() or i.mode == "nest":
		return null
	var t = arena.ships.get(s.target_id)
	var fighting: bool = t != null and t.alive
	if fighting and i.mode == "guard" and s.global_position.distance_to(i.home) > LEASH:
		s.target_id = 0
		fighting = false
	if fighting:
		return t.global_position
	var dest: Vector3 = i.dest
	if i.mode == "guard":
		var a: float = float(s.ship_id) + arena.match_rules.clock * 0.05
		dest = i.home + Vector3(cos(a), 0.05, sin(a)) * 260.0
	elif i.mode == "roam":
		# Whoever is close gets chased (any team, farmers too); nobody is
		# hunted across the map.
		var best = null
		var best_d := CHASE_RANGE
		for id in arena.ships:
			var e = arena.ships[id]
			if e.team == PIRATE_TEAM or not e.alive or e.stowed or MatchRules.is_base(e) or not arena.same_system(e, s):
				continue
			var d: float = e.global_position.distance_to(s.global_position)
			if d < best_d:
				best_d = d
				best = e
		if best:
			dest = best.global_position
		elif i.get("hop", -1) >= 0 and s.global_position.distance_to(i.dest) < GATE_REACH:
			# Slow, line up out through the lane, then hop (G: no odd turns).
			var dep: Array = galaxy.depart_helm(s, i.hop)
			if dep[1]:
				_hop(s, i)
			else:
				s.inputs["helm"] = dep[0]
			return null
	arena.match_rules._steer(s, dest, 60.0)
	return dest


# Systems weighted by their pirate_odds (default 1): pirates favour lawless
# systems and avoid ones whose odds are 0.
func _weighted_system(systems: Array) -> Dictionary:
	var total := 0.0
	for sy in systems:
		total += maxf(0.0, float(sy.get("pirate_odds", 1.0)))
	if total <= 0.0:
		return systems[randi() % systems.size()]
	var pick := randf() * total
	for sy in systems:
		pick -= maxf(0.0, float(sy.get("pirate_odds", 1.0)))
		if pick <= 0.0:
			return sy
	return systems[systems.size() - 1]
