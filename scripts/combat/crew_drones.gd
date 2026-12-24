class_name CrewDrones
extends RefCounted
## Crew you buy (G, 9 Dec: "npc crew shouldnt be cheap and should be leagues
## worse than a player"; plan specs/hired-crew-plan.md, passed by vision 24
## Dec). Where the rule holds, an empty station stays empty unless your team
## has paid for a CREW DRONE that mans it. A crew drone mans a gun; with no gun
## free it carries batteries and rounds. It never flies the ship.
##
## The host's setting Net.settings.crew_mode, for ships of teams with people in
## matches with an economy (bot teams, bases and test fights stay as they are):
##   "free"    a bot at every empty station, for nothing (default until QA has
##             played both ways)
##   "bought"  crew drones only; starting ships and spares come with one
##   "one"     every ship comes with one, more for money
## In both, bots still fly the empty mining ships of a team of fewer than four.
##
## On the ship, for every peer:
##   crew_drones  bodies the team owns on it, the dead ones too; -1 = the rule
##                does not hold here
##   drones_lost  how many of them are dead (a medbay brings them back)
##   hand_seats   the guns they sit at. The others are house_drones of kind
##                "crew" under keys below 0: they walk and can be shot
##   hand_foe     the ship they shoot at (0 = none)

const MODES := ["free", "bought", "one"]
const MODE_NAMES := ["Free bots", "Crew drones you buy", "One crew drone, buy more"]
const SMALL_TEAM := 4
const COST := {"ferrite": 90, "volatiles": 45}   # value 180: economy's bench, 24 Dec (specs/hired-crew-plan.md)
const CARD := "Shoots at the nearest plate, after waiting two reloads. Never flies."
static var AIM_ERROR := 0.14   # a free bot: 0.035 (a variable, so that duel_sim can try others)
static var PATIENCE := 2.0        # it lets a full gun wait this many reloads before it fires
const CARRY_EVERY := 28.0    # s a load, a free bot 14
const HANDLE := 1.0          # s to take a load, and to put it in
const PACE := 3.0            # m/s
const ROOM := 6              # spots of 0.67 m: it leaves its gun for a fire or a hole this near only


static func mode() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crew-mode="):
			return a.get_slice("=", 1)
	return str(Net.settings.get("crew_mode", "free"))


## Host: does the rule hold for this ship? Meta "crew_rule" forces it (tests).
static func rules(arena: Node, s: Node) -> bool:
	if s.has_meta("crew_rule"):
		return bool(s.get_meta("crew_rule")) and not lent(arena, s)
	return arena.match_rules != null and arena.economy != null and mode() != "free" and s.team >= 0 and s.team < 4 \
		and not s.design.get("base", false) and not s.has_meta("lab_crew") and arena.tutorial == null and arena._team_has_humans(s.team) \
		and not lent(arena, s)


## An empty mining ship of a small team: free bots fly it as ever (vision 24
## Dec; economy measured that two people would lose half their ore, four next
## to nothing). Somebody aboard, or a fourth person in the team, and the rule holds.
static func lent(arena: Node, s: Node) -> bool:
	return arena.economy != null and FarmBot.wants(s, arena.economy) and not arena._has_human(s.ship_id) and not arena.crew_outside(s.ship_id) \
		and arena.crew.values().filter(func(c): return c.team == s.team and BotBoard.person(c)).size() < SMALL_TEAM


static func on(s: Node) -> bool:
	return s.crew_drones >= 0


## What everybody calls the crew at its stations (vision 24 Dec): free ones
## are BOTs, bought ones CREW DRONEs. A machine out of a bay has its own name.
static func word(s: Node) -> String:
	return "CREW DRONE" if on(s) else "BOT"


static func alive(s: Node) -> int:
	return maxi(0, s.crew_drones - s.drones_lost)


## Stations a ship has for them: every one but the helm.
static func room(s: Node) -> int:
	return s.seats().filter(func(q): return q != "helm").size()


## Guns one of them can man, the lowest number first.
static func guns(s: Node) -> Array:
	var out: Array = []
	for seat: String in s.seats():
		if not seat.begins_with("gun"):
			continue
		for i in s.types.size():
			if s.seat_of[i] == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"):
				out.append(seat)
				break
	out.sort()
	return out


# --- Host, every tick --------------------------------------------------------------

static func step(arena: Node, s: Node, delta: float) -> void:
	if not rules(arena, s):
		if on(s):
			_clear(s)
			s.set_meta("crew_kept", [s.crew_drones, s.drones_lost])   # paid for: they are back when somebody boards
			s.crew_drones = -1
			s.drones_lost = 0
		return
	if not on(s) and s.has_meta("crew_kept"):
		s.drones_lost = s.get_meta("crew_kept")[1]
		s.crew_drones = s.get_meta("crew_kept")[0]
		s.remove_meta("crew_kept")
	if not on(s):
		s.crew_drones = mini(room(s), int(s.get_meta("crew_start", 0 if s.has_meta("crew_paid") and mode() == "bought" else 1)))
	if not s.alive or s.wreck >= 0.0:
		_clear(s)
		return
	# Guns people took or that broke off; then the free guns, lowest first.
	var free: Array = guns(s).filter(func(q): return not arena.seat_taken(s.ship_id, q) and not q in s.get_meta("dev_people", []))
	var seats: Array = Array(s.hand_seats).filter(func(q): return q in free)
	for q: String in s.hand_seats:
		if not q in seats and arena.seat_taken(s.ship_id, q) and seats.size() + _walkers(s).size() < alive(s):
			_stand(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, q)))
	var walkers := _walkers(s)
	while seats.size() + walkers.size() > alive(s) and not walkers.is_empty():
		BayDrones._drop(s, walkers.pop_back())
	while seats.size() > alive(s):
		seats.pop_back()
	free = free.filter(func(q): return not q in seats)
	# New aboard: straight to a gun, else on its feet.
	while seats.size() + walkers.size() < alive(s):
		if free.size() > walkers.size():
			seats.append(free.pop_front())
		else:
			_stand(s, _door(s))
			walkers = _walkers(s)
	# One that carried walks to a gun that is free now.
	var minds := BayDrones._minds(s)
	for i: int in walkers:
		var m: Dictionary = minds.get_or_add(i, BayDrones.new_mind())
		if not str(m.get("gun", "")) in free:
			if m.get("gun", "") != "":
				m.path = []
			m["gun"] = ""
		if m.gun == "":
			var open: Array = free.filter(func(q): return not walkers.any(func(j): return minds.get(j, {}).get("gun", "") == q))
			if not open.is_empty():
				m.gun = open[0]
				m["load"] = {}
				m.think = 0.0
		if m.gun != "" and ShipInterior.tile_of(s.house_drones[i].at) == ShipInterior.seat_tile(s, m.gun):
			seats.append(m.gun)
			BayDrones._drop(s, i)
	seats.sort()
	if PackedStringArray(seats) != s.hand_seats:
		s.hand_seats = PackedStringArray(seats)
	# A gun manned again has no husk at it.
	if Array(s.drones_down).any(func(q): return q in seats):
		s.drones_down = PackedStringArray(Array(s.drones_down).filter(func(q): return not q in seats))
	var foe := OutDrones.prey(arena, s) if not seats.is_empty() else null
	var id: int = foe.ship_id if foe != null else 0
	if id != s.hand_foe:
		s.hand_foe = id


static func _clear(s: Node) -> void:
	for i in _walkers(s):
		BayDrones._drop(s, i)
	if not s.hand_seats.is_empty():
		s.hand_seats = PackedStringArray()
	if s.hand_foe != 0:
		s.hand_foe = 0


static func _walkers(s: Node) -> Array:
	return s.house_drones.keys().filter(func(i): return i < 0)


static func _stand(s: Node, at: Vector3) -> void:
	var i := -1
	while s.house_drones.has(i):
		i -= 1
	BayDrones._put(s, i, {"kind": "crew", "hp": BayDrones.HP.crew, "at": ShipInterior.open_spot(s, ShipInterior.tile_of(at), at), "yaw": 0.0, "job": ""})


## Where one that comes aboard with no gun to man stands first.
static func _door(s: Node) -> Vector3:
	for f in ["reactor", "cargo", "medbay"]:
		for i in s.types.size():
			if Defs.family(s.types[i]) == f and s.hp[i] > 0.0:
				return ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[i]))
	return ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[0]))


## Host: one of them died at its gun (arena.drone_down) or on its feet
## (BayDrones.hurt).
static func died(s: Node, seat := "") -> void:
	if not on(s):
		return
	s.drones_lost = mini(s.crew_drones, s.drones_lost + 1)
	if seat != "":
		s.hand_seats = PackedStringArray(Array(s.hand_seats).filter(func(q): return q != seat))


## Somebody else owns the ship now: what they get has no crew aboard.
static func taken(s: Node) -> void:
	if on(s):
		_clear(s)
	s.crew_drones = -1
	s.drones_lost = 0
	s.set_meta("crew_start", 0)
	s.remove_meta("crew_bought")
	s.remove_meta("crew_kept")


# --- One on its feet: to a gun, or batteries and rounds to where they are short -------

static func work(arena: Node, s: Node, i: int, d: Dictionary, m: Dictionary, delta: float) -> void:
	d["pace"] = PACE
	var burn: float = Hazards.crew_damage(s, d.at, false)
	if burn > 0.0:
		d.hp = float(d.hp) - burn * Defs.DRONE_HP / Defs.CREW_HP * delta
	var load: Dictionary = m.get("load", {})
	d.job = "carry" if not load.is_empty() else ""
	if BayDrones._walk(s, d, m, delta):
		return
	if m.get("gun", "") != "":
		if m.think <= 0.0:
			m.think = BayDrones.RETHINK
			var goal := ShipInterior.seat_tile(s, m.gun)
			var w = BayDrones.way(s, d.at, func(_p, t): return t == goal)
			m.path = w if w != null else []
		return
	m["rest"] = float(m.get("rest", 0.0)) - delta
	if load.is_empty():
		if m.rest > 0.0 or m.think > 0.0:
			return
		m.think = BayDrones.THINK
		var to := Supply._emptiest(s, true)
		if to < 0:
			return
		var energy := Supply.kind(s.types[to]) == "energy"
		var from := range(s.types.size()).filter(func(j): return Supply.battery_ready(s, j) if energy else Defs.family(s.types[j]) == "cargo" and s.hp[j] > 0.0)
		if not _go(s, d, m, from):
			return
		m["load"] = {"to": to, "energy": energy, "have": 0, "t": HANDLE}
		m.rest = CARRY_EVERY
		return
	load.t -= delta
	if load.t > 0.0:
		return
	if s.hp[load.to] <= 0.0:
		m["load"] = {}
		return
	if int(load.have) == 0:
		if load.energy:
			if s.reactor_store >= 1.0:
				s.reactor_store -= 1.0
				load.have = 1
		else:
			var k := Supply.ammo_kind(s.types[load.to])
			var st := Supply.storage()
			load.have = 0 if st == null else int(st.take(s, k, mini(int(Supply.HAND_ROUNDS.get(k, 1)), Supply.ammo_room(s, load.to))))
		load.t = HANDLE
		if int(load.have) == 0 or not _go(s, d, m, [load.to]):
			m["load"] = {}
		return
	if load.energy:
		s.store[load.to] = s.store_max[load.to]
	else:
		s.store[load.to] = minf(s.store_max[load.to], s.store[load.to] + int(load.have))
	m["load"] = {}


## The way to the nearest of these parts. False = none.
static func _go(s: Node, d: Dictionary, m: Dictionary, parts: Array) -> bool:
	if parts.is_empty():
		return false
	var w = BayDrones.way(s, d.at, func(p, _t): return parts.any(func(j): return ShipInterior.in_reach(s, p, j)))
	if w == null:
		return false
	m.path = w
	return true


# --- Buying ----------------------------------------------------------------------

## Why no crew drone can be bought for this ship now ("" = it can). Every peer.
static func refusal(s: Node) -> String:
	if s == null or not on(s):
		return "no"
	if s.crew_drones >= room(s):
		return "every station has its crew drone" if room(s) > 0 else "no station but the helm"
	return ""


## So many keep a boarder off a ship with no player aboard: one holds no
## landing, two hold a quarter, three hold all, on every size of ship
## (--board-bench --board-who=hired --board-paid=N).
const HOLD := 3


## What a buyer should know before leaving the ship to its crew drones ([] =
## they hold it), a line each. A watch drone that stands runs on without
## crew and keeps boarders off (held 20 of 20, crew's bench). Free bots fly the empty miner of a small team and defend it.
static func alone(arena: Node, s: Node) -> Array:
	if not on(s) or alive(s) >= HOLD or s.house_drones.keys().any(func(i): return s.house_drones[i].kind == "watch" and BayDrones.running(s, i)):
		return []
	if FarmBot.wants(s, arena.economy) and arena.crew.values().filter(func(c): return c.team == s.team).size() < SMALL_TEAM:
		return []
	var cure := ["Three crew drones defend it."] if room(s) >= HOLD else ["A watch drone you start before leaving guards it."]
	if room(s) < HOLD and Defs.MODULES.drones_watch.get("hidden", false):
		cure = []   # no cure is named that nobody can build
	return ["Boarders can take this ship while no player is aboard."] + cure


# --- Words, for every screen ----------------------------------------------------------

## Whom they shoot at, in one line for the crew ("" = none at a gun).
static func line(arena: Node, s: Node) -> String:
	if not on(s) or s.hand_seats.is_empty():
		return ""
	var foe = arena.ships.get(s.hand_foe)
	var who := "CREW DRONE" if s.hand_seats.size() == 1 else "CREW DRONES"
	if foe == null:
		return who + ": waits: nobody locked, nobody has hit us" if s.hand_seats.size() == 1 else who + ": wait: nobody locked, nobody has hit us"
	return "%s: %s %s" % [who, "shoots at" if s.hand_seats.size() == 1 else "shoot at", foe.display_name()]


## What the bar says of an empty station a crew drone could man ("" = none could).
static func empty_line(s: Node, seat: String) -> String:
	if not on(s) or not seat.begins_with("gun"):
		return ""
	if s.drones_lost > 0:
		return "Its crew drone is dead: a working medbay brings it back after the fight"
	if s.crew_drones < room(s):
		return "A crew drone can man it: buy one at your base's shipyard"
	return ""
