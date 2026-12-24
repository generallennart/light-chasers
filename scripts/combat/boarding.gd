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


## "" if part i on ship s may beam into t now, else why not.
static func teleport_block(s: Node, i: int, t: Node) -> String:
	var tp: Dictionary = Defs.MODULES[s.types[i]].teleport
	if not Hulk.boardable(t, s.team) or (Gunnery.arena and not Gunnery.arena.same_system(s, t)):
		return "No enemy locked: the pilot must lock a target"
	var origin: Vector3 = s.global_transform * s.cell_pos(i)
	if origin.distance_to(t.global_position) > float(tp.range):
		return "Out of range (%d m max)" % int(tp.range)
	if not s.is_online(i):
		return "No Command Points for the teleporter"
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
					arena._tile_notice_to(peer, "CRYSTAL WALL", "nobody gets in for %d s" % ceili(other.seal_left.get(other.sealed[Vector3i(d[side[3]])], 0.0)))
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
			arena._tile_notice_to(peer, "TELEPORTER", why)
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


static func _fire_spike(arena: Node, peer: int, s: Node, i: int, t) -> void:
	var sp: Dictionary = Defs.MODULES[s.types[i]].spike
	if arena._time < s.get_meta("spike_ready_at", 0.0):
		arena._tile_notice_to(peer, "DOCKING SPIKE", "Reloading the spike")
		return
	if not Hulk.boardable(t, s.team) or not arena.same_system(s, t):
		arena._tile_notice_to(peer, "DOCKING SPIKE", "No enemy locked: the pilot must lock a target")
		return
	for d in arena.docks:
		if d.a == s.ship_id or d.b == s.ship_id:
			return
	var origin: Vector3 = s.global_transform * s.cell_pos(i)
	var fwd: Vector3 = s.global_basis * Gunnery.gun_dir(s, i)
	var to_t: Vector3 = t.global_position - origin
	if to_t.length() > float(sp.range) + t.radius:
		arena._tile_notice_to(peer, "DOCKING SPIKE", "Too far: get within %d m of the hull" % int(sp.range))
		return
	if rad_to_deg(fwd.angle_to(to_t)) > SPIKE_CONE:
		arena._tile_notice_to(peer, "DOCKING SPIKE", "Point the spike at the enemy")
		return
	if not s.is_online(i):
		arena._tile_notice_to(peer, "DOCKING SPIKE", "No Command Points for the spike")
		return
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
		arena._tile_notice_to(peer, "STRANGE SEED", "Only works in a galaxy: there is no system here to seed")
		return
	if FabGear.seedless(s, i):
		arena._tile_notice_to(peer, "SEEDER EMPTY", "Needs a Strange seed: a fabricator makes one from 6 Strange matter")
		return
	if s.seed_part == i:
		_seed_off(s)
		arena._warn_team(s.team, "STRANGE SEED", "Seed disarmed")
		return
	var secs: float = float(Defs.MODULES[s.types[i]].seeder.arm)
	s.seed_part = i
	s.seed_t = secs
	arena._warn_team(s.team, "STRANGE SEED", "ARMED: in %d s this whole system starts turning to strange matter. Use again to disarm" % int(secs))
	arena.log_event("seed_armed", {"ship": s.display_name()})


## Every peer: seconds until the armed strange seed in part i goes off, -1 = it is
## not armed (never was, called off, broken or spent).
static func seed_left(s: Node, i: int) -> float:
	if i < 0 or s.seed_part != i or not s.alive or i >= s.hp.size() or s.hp[i] <= 0.0:
		return -1.0
	return s.seed_t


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
		arena._warn_team(s.team, "STRANGE SEED", "Seed released: this system is turning into strange matter. Leave within minutes")


static func step(arena: Node, delta: float) -> void:
	_step_seeders(arena, delta)
	if arena.docks.is_empty():
		return
	var keep := []
	for d in arena.docks:
		var a = arena.ships.get(d.a)
		var b = arena.ships.get(d.b)
		if a == null or b == null or not a.alive or not b.alive or not arena.same_system(a, b):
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
