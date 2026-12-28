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


## How much a battery is wanted at system i, in metres of way: a dry one before
## one that is only low, whatever lies nearer.
static func pull(s: Node, i: int) -> float:
	return EMPTY_FIRST * clampf(s.store[i] / maxf(s.store_max[i], 0.001), 0.0, 1.0)


## Where the arrow leads whoever carries a battery at `from`, -1 = nowhere.
static func goal(s: Node, from: Vector3, over: Control) -> int:
	var reach := ShipInterior.reachable(s, ShipInterior.tile_of(from))
	var best := -1
	var best_d := INF
	for i in s.types.size():
		if i >= s.store_max.size() or s.store_max[i] <= 0.0 or not Supply.wants_battery(s, i) or not over._can_reach(s, i, reach):
			continue
		var d: float = ShipInterior.tile_center(s.cells[i]).distance_to(from) + pull(s, i) + (0.0 if over._used(s, i) else 1000.0)
		if d < best_d:
			best_d = d
			best = i
	return best


## "NO BATTERY: Ben brings one", "NO BATTERY: Ben goes for one · [F] go
## yourself", or "" when nobody does. mine: the dry systems of my guns.
func line(arena: Node, s: Node, me: int, mine: Array, over: Control) -> String:
	var now := Defs.game_time()
	if now - _at >= LOOK or now < _at:
		_at = now
		_said = _look(arena, s, me, mine, over)
	return _said


static func _look(arena: Node, s: Node, me: int, mine: Array, over: Control) -> String:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if p == me or c.team != s.team or int(c.get("walk", 0)) != s.ship_id or c.get("seat", "") != "" or c.get("dead", 0.0) > 0.0 \
				or c.get("away", false) or int(c.get("carry", 0)) <= 0 or not arena.avatar_pos.has(p) or arena.person_stun(p) > 0.0:
			continue
		if goal(s, arena.avatar_pos[p][1], over) in mine:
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
			if goal(s, arena.avatar_pos[p][1], over) in mine:
				return Keybinds.fmt("NO BATTERY: %s goes for one · [{man}] go yourself" % _name(p))
	return ""


## A machine lies broken, which the arrow puts before a battery.
static func broken(s: Node) -> bool:
	return range(s.types.size()).any(func(i): return s.hp[i] <= 0.0 and not s.ghost[i] and not s.part_gone(i) \
		and not ShipInterior.is_structure(s.types[i]) and not Defs.family(s.types[i]) in ["hull", "armor"])


static func _name(p: int) -> String:
	return str(Net.players.get(p, "a friend"))


## An enemy aboard your crew knows of.
static func boarded(arena: Node, s: Node) -> bool:
	return arena.crew.keys().any(func(p): return arena.crew[p].team != s.team and int(arena.crew[p].get("walk", 0)) == s.ship_id and arena.crew[p].get("dead", 0.0) <= 0.0 \
		and PeopleSeen.level(arena, s, s.team, p) == PeopleSeen.SPOT)
