class_name BaseRaid
extends RefCounted
## Inside your own Outpost while it is shot at (vision, 29 Dec,
## specs/lone-defender-plan.md): about one part breaks every two seconds and one
## person needs five for one, so who mends alone loses. So: the broken reactor, then
## a gun that reaches a raider; the armed ship at the dock when no gun reaches any;
## holes, fires elsewhere and broken parts are orders only from the third person on.

const LOST := 3.0        # s a raider must be out of a gun's reach before the arrow gives it up
const LOOK := 0.25
const SHIP_FIRST := false   # true: the ship before reactor and gun, for one person at a time
const MENDERS_FROM := 3
const ROOF_FIRST := 80.0   # m a roof gun may be farther off: only a person aims those at a small ship
const REACTOR := "REACTOR BROKEN: mend it, the guns need it"

static var _good := {}   # [ship id, seat] -> when that gun last reached a raider
static var _at := {}     # ship id -> last look


static func on(arena: Node, s: Node, team: int) -> bool:
	return s != null and s.team == team and s.design.get("base", false) and arena.get("economy") != null and ShipSystems.in_fight(s, arena)


## The guns' seats that reach a raider now and that no person holds.
static func guns(arena: Node, s: Node) -> Array:
	var now := Defs.game_time()
	if absf(now - float(_at.get(s.ship_id, -9.0))) >= LOOK:
		_at[s.ship_id] = now
		for seat: String in s.seats():
			if seat.begins_with("gun") and IdleGun.bears(arena, s, seat) == 1:
				_good[[s.ship_id, seat]] = now
	return s.seats().filter(func(q: String) -> bool:
		var i := ShipInterior.seat_part(s, q)
		return q.begins_with("gun") and i >= 0 and s.hp[i] > 0.0 and absf(now - float(_good.get([s.ship_id, q], -99.0))) < LOST and not arena.seat_taken(s.ship_id, q))


## The dearest armed ship that may be taken here, a parked spare or one that lies at
## the dock with nobody at its helm, null = none.
## With an enemy aboard it may not (Respawn.change, crew's rule).
static func ship(arena: Node, s: Node) -> Node:
	var econ: Node = arena.economy
	var parked: Array = econ.view.snap.get("parked", []) if not arena.multiplayer.is_server() and econ.view else []
	var best: Node = null
	for id: int in arena.ships:
		var o: Node = arena.ships[id]
		if not o.alive or o.team != s.team or Respawn.is_base(o) or not (econ.is_parked(id) or id in parked or Respawn.at_dock(arena, o, s)) \
				or arena.seat_taken(id, "helm") or not armed(o) or Respawn.boarded(arena, o):
			continue
		if best == null or [worth(o), id] > [worth(best), best.ship_id]:
			best = o
	return best


static var _worth := {}   # instance -> value: counted once, asked every frame

static func worth(s: Node) -> float:
	if not _worth.has(s.get_instance_id()):
		_worth[s.get_instance_id()] = EconDefs.design_value(s.design)
	return _worth[s.get_instance_id()]


static func armed(s: Node) -> bool:
	return s.design.cells.any(func(c: Array) -> bool: return DesignLib.is_weapon(c[0]) and not c[0] in ["tractor", "hook", "probe", "probe2"])


## The first row of whoever is sent there: [words, ship id, may it be pressed].
## The press is the change of ship the yard's page asks for, nothing more.
static func row(arena: Node, s: Node, me: int) -> Array:
	var o := ship(arena, s)
	if o == null:
		return []
	var may: Dictionary = Respawn.change(arena, me, o)
	if not may.st in ["ready", "cool"]:
		return []
	return ["take the %s at the dock%s" % [o.design.name, " " + Respawn.change_word(may) if may.st == "cool" else ""], o.ship_id, may.st == "ready"]


## Who is sent to that ship, 0 = nobody: one at a time, the same on every screen.
static func flier(arena: Node, s: Node) -> int:
	if not SHIP_FIRST or ship(arena, s) == null:
		return 0
	var who := inside(arena, s)
	return who.min() if not who.is_empty() else 0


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
	if flier(arena, s) == me:   # the ship: no arrow, its key is the first row
		for i in found.keys():
			if i in mend or found[i][1] in ["BROKEN", "COCKPIT"] and not (not cure.is_empty() and cure[1] == i):
				found.erase(i)
		return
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
