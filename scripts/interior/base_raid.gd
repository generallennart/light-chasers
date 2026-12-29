class_name BaseRaid
extends RefCounted
## Inside your own Outpost while it is shot at (vision, 29 Dec,
## specs/lone-defender-plan.md): about one part breaks every two seconds and one
## person needs five for one, so who mends alone loses. So: the broken reactor, then
## a gun that reaches a raider; holes, fires elsewhere and broken parts are orders
## only from the third person on. When no gun reaches anybody a row says so. The ship
## at the dock is never an order: alone it is lost within 10 to 83 s (weapons, 29 Dec).

const LOST := 3.0        # s a raider must be out of a gun's reach before the arrow gives it up
const LOOK := 0.25
const GONE := 1.05       # ... of its reach: a raider beyond that is out for good, the arrow goes at once (vision, 29 Dec)
const MENDERS_FROM := 3
const NEAR := 3000.0     # m: a raider that has flown past turns round and comes back from there
const ROOF_FIRST := 80.0   # m a roof gun may be farther off: only a person aims those at a small ship
const REACTOR := "REACTOR BROKEN: mend it, the guns need it"
const NO_GUN := "NO GUN REACHES THEM NOW"

static var _good := {}   # [ship id, seat] -> when that gun last reached a raider
static var _at := {}     # ship id -> last look
static var _far := {}    # ship id -> m to the nearest raider at that look


static func on(arena: Node, s: Node, team: int) -> bool:
	return s != null and s.team == team and s.design.get("base", false) and arena.get("economy") != null and ShipSystems.in_fight(s, arena)


## The guns' seats that reach a raider now and that no person holds.
static func guns(arena: Node, s: Node) -> Array:
	return reaching(arena, s).filter(func(q: String) -> bool: return not arena.seat_taken(s.ship_id, q))


## ... whoever sits there.
static func reaching(arena: Node, s: Node) -> Array:
	var now := Defs.game_time()
	if absf(now - float(_at.get(s.ship_id, -9.0))) >= LOOK:
		_at[s.ship_id] = now
		_far[s.ship_id] = arena.ships.values().filter(func(o: Node) -> bool: return _raider(arena, s, o)) \
				.reduce(func(d: float, o: Node) -> float: return minf(d, o.global_position.distance_to(s.global_position)), INF)
		for seat: String in s.seats():
			if seat.begins_with("gun") and IdleGun.bears(arena, s, seat) == 1:
				_good[[s.ship_id, seat]] = now
	return s.seats().filter(func(q: String) -> bool:
		var i := ShipInterior.seat_part(s, q)
		return q.begins_with("gun") and i >= 0 and s.hp[i] > 0.0 and absf(now - float(_good.get([s.ship_id, q], -99.0))) < LOST \
				and float(_far.get(s.ship_id, INF)) <= Defs.part_reach(s.types[i]) * GONE)


## Somebody is out there: the fight goes on for a while after the last raider is
## gone, and then NO GUN REACHES THEM speaks of nobody.
static func raided(arena: Node, s: Node) -> bool:
	return arena.ships.values().any(func(o: Node) -> bool:
		return _raider(arena, s, o) and o.global_position.distance_to(s.global_position) < NEAR)


static func _raider(arena: Node, s: Node, o: Node) -> bool:
	return o.alive and o.team != s.team and ShipSystems.fight_foe(s, o) and arena.same_space(s, o) and not Cloak.hides(o, s.team)


static func armed(s: Node) -> bool:
	return s.design.cells.any(func(c: Array) -> bool: return DesignLib.is_weapon(c[0]) and not c[0] in ["tractor", "hook", "probe", "probe2"])


static func people(arena: Node, s: Node) -> int:
	return inside(arena, s).size()


static func inside(arena: Node, s: Node) -> Array:
	return arena.crew.keys().filter(func(p): return arena.crew[p].team == s.team and s.ship_id in [int(arena.crew[p].get("ship", 0)), int(arena.crew[p].get("walk", 0))] \
		and float(arena.crew[p].get("dead", 0.0)) <= 0.0 and not arena.crew[p].get("away", false) and not BotBoard.is_bot(arena, p))


## Takes out of `found` (the arrow's jobs) what is no order now, and puts the guns
## in. mine: what is wrong in my own room, it stays. The same on every screen but
## for that, so JobShare shares the rest.
static func sort_jobs(arena: Node, s: Node, me: int, found: Dictionary, here: Vector3, deck_way: float, reach: Dictionary, cure: Array) -> void:
	var at := ShipInterior.tile_of(here)
	var mend := []
	for i in found.keys():
		var f: Array = found[i]
		var t: Vector3i = f[3] if f[3] is Vector3i else ShipInterior.tile_of(f[3])
		if f[1] == "BOARDER" or f[1] in ["FIRE", "HULL BREACH"] and Hazards.same_room(s, at, t) or not cure.is_empty() and cure[1] == i:
			continue
		if f[1] == "BROKEN" and Defs.family(s.types[i]) == "reactor":
			continue
		mend.append(i)
	# The first of them on every screen alike: by what they are, not by my way there.
	mend.sort_custom(func(a, b): return [["FIRE", "HULL BREACH"].find(found[a][1]) & 3, a] < [["FIRE", "HULL BREACH"].find(found[b][1]) & 3, b])
	for i in mend.slice(maxi(people(arena, s) - MENDERS_FROM + 1, 0)):
		found.erase(i)
	for i in mend:
		if found.has(i):
			found[i][0] += 200.0
	for seat: String in guns(arena, s):
		var i := ShipInterior.seat_part(s, seat)
		if found.has(i) or not reach.is_empty() and not reach.has(s.cells[i]):
			continue
		var c := ShipInterior.tile_center(s.cells[i])
		found[i] = [c.distance_to(here) + absf(s.cells[i].y - at.y) * deck_way + 100.0 - (ROOF_FIRST if BattleStations.is_roof(s, i) else 0.0), "GUN", s.cells[i].y, s.cells[i]]
