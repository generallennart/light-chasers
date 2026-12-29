class_name BatteryRun
extends RefCounted
## Your guns are dry and somebody aboard already brings a battery: the pilot was
## told to stand up and fetch one too (two people on one ship, 28 Dec;
## specs/two-aboard-plan.md, passed by vision). Every screen works it out from
## where the others stand and what they carry; nothing goes over the network.

const LOOK := 0.25         # s between two looks
const EMPTY_FIRST := 40.0  # m of way a dry system is worth more than a full one

var _at := -1.0
var _said := ""
var who := 0               # the friend the line names, 0 = nobody


## How much a battery is wanted at system i, in metres of way: a dry one before
## one that is only low, whatever lies nearer.
static func pull(s: Node, i: int) -> float:
	return EMPTY_FIRST * clampf(s.store[i] / maxf(s.store_max[i], 0.001), 0.0, 1.0)


## The part the arrow leads whoever carries a battery at `from` to, -1 = none.
## The arrow itself asks here too, so the plate never says another thing.
static func goal(s: Node, from: Vector3, over: Control) -> int:
	var at := ShipInterior.tile_of(from)
	var reach := ShipInterior.reachable(s, at) if not ShipInterior.severed_tiles(s).is_empty() else {}
	var clear: Dictionary = over.clear_from(s, at)
	var best := -1
	var best_d := INF
	var dry := all_dry(s, over)
	for i in s.types.size():
		var d: float = ShipInterior.tile_center(s.cells[i]).distance_to(from)
		if s.types[i] == "pod" and s.hp[i] > 0.0 and not s.pod_ready(i):
			pass   # its launch charge
		elif Supply.kind(s.types[i]) == "energy" and i < s.store_max.size() and s.store_max[i] > 0.0 and Supply.wants_battery(s, i):
			d += pull(s, i) + (0.0 if over._used(s, i) else 1000.0) - (500.0 if dry and s.types[i] in Defs.BRAINS else 0.0)
		else:
			continue
		if d < best_d and over._can_reach(s, i, reach) and over._can_reach(s, i, clear):
			best_d = d
			best = i
	return best


## Not one part somebody uses has energy left: the cockpit gets the first battery (vision, 30 Dec).
static func all_dry(s: Node, over: Control) -> bool:
	var some := false
	for i in s.types.size():
		if Supply.kind(s.types[i]) == "energy" and i < s.store_max.size() and s.store_max[i] > 0.0 and s.hp[i] > 0.0 and over._used(s, i):
			some = true
			if s.store[i] > 0.05:
				return false
	return some


## A fire or a boarder in the room at `from`: it goes before what is carried.
static func _held_up(arena: Node, s: Node, from: Vector3) -> bool:
	var at := ShipInterior.tile_of(from)
	return s.fires.keys().any(func(t: Vector3i) -> bool: return Hazards.same_room(s, at, t)) \
		or arena.crew.keys().any(func(p: int) -> bool: return arena.crew[p].team != s.team and int(arena.crew[p].get("walk", 0)) == s.ship_id \
			and arena.crew[p].get("dead", 0.0) <= 0.0 and arena.avatar_pos.has(p) and Hazards.same_room(s, at, ShipInterior.tile_of(arena.avatar_pos[p][1])))


## "NO BATTERY: Ben brings one", "NO BATTERY: Ben goes for one · [F] go
## yourself", or "" when nobody does. mine: the dry systems of my guns.
func line(arena: Node, s: Node, me: int, mine: Array, over: Control) -> String:
	var now := Defs.game_time()
	if now - _at >= LOOK or now < _at:
		_at = now
		_said = _look(arena, s, me, mine, over)
	return _said


func _look(arena: Node, s: Node, me: int, mine: Array, over: Control) -> String:
	who = 0
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if p == me or c.team != s.team or int(c.get("walk", 0)) != s.ship_id or c.get("seat", "") != "" or c.get("dead", 0.0) > 0.0 \
				or c.get("away", false) or int(c.get("carry", 0)) <= 0 or not arena.avatar_pos.has(p) or arena.person_stun(p) > 0.0:
			continue
		if not _held_up(arena, s, arena.avatar_pos[p][1]) and goal(s, arena.avatar_pos[p][1], over) in mine:
			who = p
			return "NO BATTERY: %s brings one" % _name(p)
	for d in s.house_drones.values():
		if d.kind == "crew" and int(d.get("has", 0)) == 1 and Supply._emptiest(s) in mine:
			return "NO BATTERY: a crewmate brings one"
	if s.get("reactor_store") == null or float(s.reactor_store) < 1.0:
		return ""
	# On foot, hands free, and nothing aboard that claims them first.
	var free: Array = JobShare.hands(arena, s, me).filter(func(p): return not BotBoard.is_bot(arena, p))
	if free.is_empty() or boarded(arena, s) or broken(s):
		return ""
	free.sort()
	var at: Vector3 = arena.avatar_pos[free[0]][1]
	var found := IdleGun.jobs(s, ShipInterior.tile_of(at), over)
	var share := JobShare.new()
	share.look(arena, s, free[0], at, found, 0.0, over.DECK_WAY, 0.0)
	for p in free:
		if found.is_empty() or found.size() < free.size() and not share.has_job(p):
			if goal(s, _reactor(s, arena.avatar_pos[p][1]), over) in mine:   # with the battery in hand
				who = p
				return Keybinds.fmt("NO BATTERY: %s goes for one · [{man}] go yourself" % _name(p))
	return ""


## A machine lies broken, which the arrow puts before a battery.
static func broken(s: Node) -> bool:
	return range(s.types.size()).any(func(i): return s.hp[i] <= 0.0 and not s.ghost[i] and not s.part_gone(i) \
		and not ShipInterior.is_structure(s.types[i]) and not Defs.family(s.types[i]) in ["hull", "armor"])


static func _reactor(s: Node, from: Vector3) -> Vector3:
	var best := from
	var best_d := INF
	for i in s.types.size():
		if Defs.family(s.types[i]) == "reactor" and s.hp[i] > 0.0:
			var at := ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[i]))
			if at.distance_to(from) < best_d:
				best_d = at.distance_to(from)
				best = at
	return best


static func _name(p: int) -> String:
	return str(Net.players.get(p, "a friend"))


## An enemy aboard your crew knows of.
static func boarded(arena: Node, s: Node) -> bool:
	return arena.crew.keys().any(func(p): return arena.crew[p].team != s.team and int(arena.crew[p].get("walk", 0)) == s.ship_id and arena.crew[p].get("dead", 0.0) <= 0.0 \
		and PeopleSeen.level(arena, s, s.team, p) == PeopleSeen.SPOT)
