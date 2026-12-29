class_name Boarding
## Boarding beyond pods (G 2026-12-09, Q27):
## - TELEPORTER: stand on it and press use. You are beamed into the room your
##   ship has targeted on the locked enemy, if no shield lies in the line of
##   sight. The big teleporter gets through one small shield, but not a big
##   shield or two shields. Each beam costs one segment of the part's battery.
## - DOCKING SPIKE: a forward-facing harpoon. Pointed at a close enemy, use
##   fires it: it pierces the struck part (damage), and for SPIKE_OPEN
##   seconds the ships are locked together with a passage between the spike
##   and the struck room. Crew of either side standing at either end cross
##   with use. Then it tears loose and the ships part.
## Host logic only; the arena calls use() and step().

const Interior := preload("res://scripts/interior/interior.gd")

## Seconds a docking spike holds the passage open (G: "around 3 s").
const SPIKE_OPEN := 3.0
## Gap the spike keeps between the hulls while docked (m).
const SPIKE_GAP := 2.0
## A spike only fires when the enemy is within its cone (degrees).
const SPIKE_CONE := 25.0
## Push apart when the spike tears loose (m/s).
const SPIKE_PART_SPEED := 4.0


static func is_teleporter(type: String) -> bool:
	return Defs.MODULES.get(type, {}).has("teleport")


static func is_seeder(type: String) -> bool:
	return Defs.MODULES.get(type, {}).has("seeder")


static func is_spike(type: String) -> bool:
	return Defs.MODULES.get(type, {}).has("spike")


## The boarding part (teleporter or spike) under a tile of ship s, or -1.
static func part_at(s: Node, tile: Vector3i) -> int:
	for i in Interior.tiles(s).get(tile, []):
		if s.hp[i] > 0.0 and (is_teleporter(s.types[i]) or is_spike(s.types[i]) or is_seeder(s.types[i])):
			return i
	return -1


## Shield surfaces of t that the straight line from a world point to the
## target spot crosses (physical shields, like Cosmoteer).
static func covering_arcs(t: Node, world: Vector3, to = null) -> Array:
	var out := []
	for b in t.shield_blocks(world, t.global_position if to == null else to):
		if not out.has(b.arc):
			out.append(b.arc)
	return out


## Why a boarding part is switched off, in the ship bar's words. Whoever asks
## stands at it, so it is never "NO CREW".
static func off_why(s: Node, i: int) -> String:
	return ShipSystems.off_word(s, i) if ShipSystems.disabled(s, i) else HelmLines.short_of(s, i)


## "" if part i on ship s may beam into t now, else why not.
static func teleport_block(s: Node, i: int, t: Node) -> String:
	var tp: Dictionary = Defs.MODULES[s.types[i]].teleport
	if not s.is_online(i):
		return off_why(s, i)   # first: the row at the pad says the same
	if not Hulk.boardable(t, s.team) or (Gunnery.arena and not Gunnery.arena.same_space(s, t)):
		return "No enemy locked: the pilot must lock a target"
	var origin: Vector3 = s.global_transform * s.cell_pos(i)
	if origin.distance_to(t.global_position) > float(tp.range):
		return "Out of range (%d m max)" % int(tp.range)
	if s.store_max[i] > 0.0 and s.store[i] < 1.0:
		return "Teleporter battery empty: bring a battery"
	var aim = null
	var tm: int = s.target_module
	if tm >= 0 and tm < t.hp.size():
		aim = t.global_transform * t.cell_pos(tm)
	var arcs := covering_arcs(t, origin, aim)
	var big := false
	for a in arcs:
		if t.types[t.shield_mods[a]] == "shield_l":
			big = true
	var passes: int = int(tp.get("shield_pass", 0))
	if arcs.size() > passes or (big and passes > 0):
		return "A shield blocks the beam: get round it or break it"
	return ""


static func _target_tile(t: Node, module: int) -> Vector3i:
	var m := module
	if m < 0 or m >= t.hp.size() or t.hp[m] <= 0.0:
		var alive := []
		for k in t.hp.size():
			if t.hp[k] > 0.0:
				alive.append(k)
		m = alive.pick_random() if alive else 0
	return Interior.nearest_walkable(t, t.cells_of(m)[0])


## Use pressed by peer standing on a tile of ship s (host).
static func use(arena: Node, peer: int, s: Node, tile: Vector3i) -> void:
	# Crossing an open docking passage, from either end.
	for d in arena.docks:
		for side in [["a", "a_tile", "b", "b_tile"], ["b", "b_tile", "a", "a_tile"]]:
			if d[side[0]] == s.ship_id and Vector3i(d[side[1]]) == tile and arena.ships.has(d[side[2]]):
				var other: Node = arena.ships[d[side[2]]]
				if other.sealed.has(Vector3i(d[side[3]])):
					arena.refuse_peer(peer, "CRYSTAL WALL", "nobody gets in for %d s" % ceili(other.seal_left.get(other.sealed[Vector3i(d[side[3]])], 0.0)))
					return
				arena._put_on_foot(peer, other.ship_id, Interior.tile_center(Vector3i(d[side[3]])))
				if other.team != s.team:
					arena._warn_team(other.team, "BOARDERS ABOARD", "in through the docking spike")
				arena._sync_crew.rpc(arena.crew)
				return
	var i := part_at(s, tile)
	if i < 0 or s.team != arena.crew[peer].team:
		return
	if is_seeder(s.types[i]):
		_arm_seeder(arena, peer, s, i)
		return
	var t = arena.ships.get(s.target_id)
	if is_teleporter(s.types[i]):
		var why := teleport_block(s, i, t)
		if why != "":
			arena.refuse_peer(peer, "TELEPORTER", why)
			return
		if s.store_max[i] > 0.0:
			s.store[i] -= 1.0
		Cloak.end(s, arena, "a boarding beam")
		var to := RoomSeal.beside(t, _target_tile(t, s.target_module))
		arena.board_heard.rpc("tele_out", s.ship_id, s.cell_pos(i), peer, 0.0)
		arena.board_heard.rpc("tele_in", t.ship_id, Interior.tile_center(to), peer, 0.3)
		arena._put_on_foot(peer, t.ship_id, Interior.tile_center(to))
		arena.beam_fx.rpc(t.global_transform * Interior.tile_center(to))
		arena.log_event("teleported", {"peer": peer, "on": t.display_name()})
		arena._warn_team(t.team, "BOARDERS ABOARD", "beamed in")
		arena._sync_crew.rpc(arena.crew)
	elif is_spike(s.types[i]):
		_fire_spike(arena, peer, s, i, t)


## "" if the docking spike i on ship s may fire at t now, else why not.
static func spike_block(arena: Node, s: Node, i: int, t) -> String:
	var sp: Dictionary = Defs.MODULES[s.types[i]].spike
	if not s.is_online(i):
		return off_why(s, i)
	if not Hulk.boardable(t, s.team) or not arena.same_space(s, t):
		return "No enemy locked: the pilot must lock a target"
	var to_t: Vector3 = t.global_position - s.global_transform * s.cell_pos(i)
	if to_t.length() > float(sp.range) + t.radius:
		return "Too far: get within %d m of the hull" % int(sp.range)
	if rad_to_deg((s.global_basis * Gunnery.gun_dir(s, i)).angle_to(to_t)) > SPIKE_CONE:
		return "Point the spike at the enemy"
	return ""


## The key row of the boarding spot at a tile: what {use} does there, or why it
## does nothing. It goes before a door or a battery in reach, like the key.
static func spot_line(arena: Node, s: Node, tile: Vector3i, team: int) -> String:
	for e in arena.docks_view:
		if e[0] == s.ship_id and Vector3i(e[1]) == tile:
			return "{use}: cross into the enemy ship" if s.team == team else "{use}: cross back to your ship"
	var i := part_at(s, tile)
	if i < 0 or s.team != team:
		return ""
	if is_seeder(s.types[i]):
		if s.seed_part == i:
			return "{use}: call the strange seed off"
		if arena.get("galaxy") == null or arena.galaxy.get("phenomena") == null or FabGear.seedless(s, i):
			return ""
		return "{use}: arm the strange seed (%d s, then this whole system turns)" % int(Defs.MODULES[s.types[i]].seeder.arm)
	var t = arena.ships.get(s.target_id)
	var tele := is_teleporter(s.types[i])
	var why := teleport_block(s, i, t) if tele else spike_block(arena, s, i, t)
	if why != "":
		return ("TELEPORTER: " if tele else "DOCKING SPIKE: ") + why
	return "{use}: beam into the enemy ship" if tele else "{use}: fire the docking spike into the enemy ship"


static func _fire_spike(arena: Node, peer: int, s: Node, i: int, t) -> void:
	var sp: Dictionary = Defs.MODULES[s.types[i]].spike
	if arena._time < s.get_meta("spike_ready_at", 0.0):
		arena.refuse_peer(peer, "DOCKING SPIKE", "Reloading the spike", arena.EMPTY)
		return
	for d in arena.docks:
		if d.a == s.ship_id or d.b == s.ship_id:
			return
	var why := spike_block(arena, s, i, t)
	if why != "":
		arena.refuse_peer(peer, "DOCKING SPIKE", why)
		return
	var origin: Vector3 = s.global_transform * s.cell_pos(i)
	var to_t: Vector3 = t.global_position - origin
	var m: int = t.raycast_module(origin, origin + to_t.normalized() * (to_t.length() + t.radius))
	if m < 0:
		arena._tile_notice_to(peer, "DOCKING SPIKE", "Missed the hull")
		return
	s.set_meta("spike_ready_at", arena._time + float(sp.cooldown))
	Cloak.end(s, arena, "a docking spike")
	Cloak.hull_hit(t, arena)
	var cell: Vector3i = t.last_ray_cell
	t.damage_module(m, float(sp.damage), 0.0, arena)
	ShipSystems.mark_foe_hit(t, s.team)
	if not t.alive and t.wreck < 0.0:
		return
	var b_tile: Vector3i = Interior.nearest_walkable(t, cell)
	var a_tile: Vector3i = Interior.tile_of(s.cell_pos(i))
	var bre: Dictionary = t.breaches.duplicate()
	bre[b_tile] = 0.0
	t.breaches = bre
	# Lock: t holds its place in s's frame, pulled in to a short gap.
	var rel: Vector3 = t.global_position - s.global_position
	var hit_world: Vector3 = t.global_transform * t.cell_pos(m)
	var pull: float = maxf(0.0, origin.distance_to(hit_world) - SPIKE_GAP)
	rel -= to_t.normalized() * pull
	arena.docks.append({"a": s.ship_id, "b": t.ship_id, "a_tile": a_tile, "b_tile": b_tile,
		"until": arena._time + SPIKE_OPEN, "rel": s.global_basis.inverse() * rel,
		"rot": s.global_basis.inverse() * t.global_basis})
	arena._explode.rpc(hit_world, 0.9, true)
	arena.board_heard.rpc("spike_hit", t.ship_id, t.cell_pos(m), peer, 0.0)
	arena.log_event("spike_docked", {"ship": s.display_name(), "on": t.display_name()})
	arena._warn_team(t.team, "BOARDERS CAN CROSS", "a docking spike holds your hull for %d s" % int(SPIKE_OPEN))
	arena._warn_team(s.team, "SPIKE", "Docked! Cross at the spike for %d s" % int(SPIKE_OPEN))
	arena.sync_docks()


## Host, every tick: keep docked ships locked, part them when time is up.
## Strange seed: use arms it (use again cancels); after "arm" seconds the
## system the ship is in starts converting, and the seed is spent.
static func _arm_seeder(arena: Node, peer: int, s: Node, i: int) -> void:
	var g = arena.get("galaxy")
	if g == null or g.get("phenomena") == null:
		arena.refuse_peer(peer, "STRANGE SEED", "Only works in a galaxy: there is no system here to seed")
		return
	if FabGear.seedless(s, i):
		arena.refuse_peer(peer, "SEEDER EMPTY", "Needs a Strange seed: a fabricator makes one from 6 Strange matter", arena.EMPTY)
		return
	if s.seed_part == i:
		_seed_off(s)
		arena._warn_team(s.team, "STRANGE SEED", "called off")
		return
	var secs: float = float(Defs.MODULES[s.types[i]].seeder.arm)
	s.seed_part = i
	s.seed_t = secs
	arena._warn_team(s.team, "STRANGE SEED ARMED", SEED_LINE % int(secs))
	arena.log_event("seed_armed", {"ship": s.display_name()})


## Every peer: seconds until the armed strange seed in part i goes off, -1 = it is
## not armed (never was, called off, broken or spent).
static func seed_left(s: Node, i: int) -> float:
	if i < 0 or s.seed_part != i or not s.alive or i >= s.hp.size() or s.hp[i] <= 0.0:
		return -1.0
	return s.seed_t


## What every one of the team reads when it is armed; its seconds run (player_controller).
const SEED_LINE := "in %d s this whole system starts turning to strange matter"


## The soonest seed armed on a ship of this team, in seconds, -1 = none.
static func team_seed(arena: Node, team: int) -> float:
	var best := -1.0
	for s in arena.ships.values():
		if s.team == team and s.seed_part >= 0:
			var t := seed_left(s, s.seed_part)
			if t >= 0.0 and (best < 0.0 or t < best):
				best = t
	return best


static func _seed_off(s: Node) -> void:
	s.seed_part = -1
	s.seed_t = 0.0


static func _step_seeders(arena: Node, delta: float) -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		var i: int = s.seed_part
		if i < 0:
			continue
		if seed_left(s, i) < 0.0:   # broken, or the ship is lost
			_seed_off(s)
			continue
		s.seed_t = maxf(0.0, s.seed_t - delta)
		if s.seed_t > 0.0:
			continue
		_seed_off(s)
		var g = arena.galaxy
		var sys: int = g.ship_system(s) if g else -1
		if sys < 0:
			arena._warn_team(s.team, "STRANGE SEED", "Not inside a system: the seed fizzled. It is still aboard")
			continue
		g.phenomena.seed_system(sys, s.team)
		if Fabricator.on():
			FabGear.set_seedless(s, i, true)   # a new seed can be carried in
		else:
			s._destroy_part.rpc(i)   # the seed is spent
		arena._warn_team(s.team, "STRANGE SEED", "Seed released: %s is turning into strange matter" % g.system(sys).name,
			g.phenomena.away_from.bind(sys))   # who is there reads the count (StrangeWarn)


static func step(arena: Node, delta: float) -> void:
	_step_seeders(arena, delta)
	if arena.docks.is_empty():
		return
	var keep := []
	for d in arena.docks:
		var a = arena.ships.get(d.a)
		var b = arena.ships.get(d.b)
		if a == null or b == null or not a.alive or not b.alive or not arena.same_space(a, b):
			continue
		if arena._time >= d.until:
			var away: Vector3 = (b.global_position - a.global_position).normalized()
			b.velocity = a.velocity + away * SPIKE_PART_SPEED
			continue
		b.global_basis = a.global_basis * d.rot
		b.global_position = a.global_position + a.global_basis * Vector3(d.rel)
		b.velocity = a.velocity
		keep.append(d)
	if keep.size() != arena.docks.size():
		arena.docks = keep
		arena.sync_docks()
