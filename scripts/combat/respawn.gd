class_name Respawn
extends RefCounted
## Respawn stations (G 17 Dec 2026, rules sheet passed by vision 23 Dec:
## specs/respawn-stations-rules.md).
##  - A ship in a fight takes back only those who were in or with it when
##    they died, one at a time, through its station: 30 s at a medbay, 60 s
##    at the clone cockpit (a ship designed without a medbay).
##  - Out of a fight it is a personal cooldown from your own death (10 s, or
##    30 s into a clone-cockpit ship), then any own-team ship or the base.
##  - You always wake on foot AT the station. A broken station takes nobody.
##  - The base takes the whole team; attacked, it has its own queue.
## The host steps this (`step`); every peer may ask `offers` and `plate`
## (hp, batteries and crew are synced), so the HUD needs no copy of the rules.
##
## In crew[peer] while dead: "last_ship" (what you were in or with), "pick"
## (your own choice, 0 = the default), "cool" (game s since death), and "rs"
## {to, st, n, eta}: where you are headed and how it stands.

## The part families that are a medbay (medbay, medbay_s).
const STATIONS := ["medbay"]
const Interior := preload("res://scripts/interior/interior.gd")
const SOONER := 3.0   # s: another place is worth naming from here on
const REBUILD := -1   # rs.to while your own destroyed ship is being rebuilt


# --- The ship's side ---------------------------------------------------------

static func boarded(arena: Node, s: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.get("walk", 0) == s.ship_id and c.team != s.team and c.get("dead", 0.0) <= 0.0:
			return true
	return false


## In a fight: the one shared test (Shift, HUD, room lights), or boarders.
static func fighting(arena: Node, s: Node) -> bool:
	return ShipSystems.in_fight(s, arena) or boarded(arena, s)


static func is_base(s: Node) -> bool:
	return Outpost.is_base(s)


## Designed without a medbay. Broken medbays never make a ship one of these.
static func clone_cockpit(s: Node) -> bool:
	if is_base(s):
		return false
	for i in s.types.size():
		# A medbay only planned (a design ghost) is none until crew build it.
		if Defs.family(s.types[i]) in STATIONS and not (i < s.design.cells.size() and s.design.cells[i][7]):
			return false
	return true


## Battery segments per second the clone tank takes from the cockpit, on duty
## or not; 0 on a ship with a medbay, and while the yard works on the ship: its
## medbay may come last, and the bridge was nearly empty by then (cold run, 29 Dec).
static func drain(s: Node) -> float:
	if not clone_cockpit(s) or Economy.current != null and RefitYard.at_work(Economy.current, s.ship_id):
		return 0.0
	if not s.has_meta("clone_cells"):
		s.set_meta("clone_cells", DesignLib.owners(s.design.cells).size())
	return Defs.CLONE_DRAIN + Defs.CLONE_DRAIN_PER_CELL * float(s.get_meta("clone_cells"))


## The station that takes people in now: {part (-1 = none), why}. why is "",
## "broken" or "unpowered" (a clone cockpit whose battery is empty).
static func station(s: Node) -> Dictionary:
	if clone_cockpit(s):
		# The cockpit whose battery the tank drains, else any that still works.
		var at := Supply.cockpit_of(s)
		for i in ([at] if at >= 0 else range(s.types.size())):
			if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0 and not s.ghost[i]:
				if i < s.store.size() and i < s.store_max.size() and s.store_max[i] > 0.0 and s.store[i] <= 0.0:
					return {"part": -1, "why": "unpowered"}
				return {"part": i, "why": ""}
		return {"part": -1, "why": "broken"}
	for i in s.types.size():
		if Defs.family(s.types[i]) in STATIONS and s.hp[i] > 0.0 and not s.ghost[i]:
			return {"part": i, "why": ""}
	return {"part": -1, "why": "broken"}


static func queue_time(s: Node) -> float:
	return Defs.RESPAWN_QUEUE_CLONE if clone_cockpit(s) else Defs.RESPAWN_QUEUE


static func enter_time(s: Node) -> float:
	return Defs.RESPAWN_TIME_CLONE if clone_cockpit(s) else Defs.RESPAWN_TIME


# --- The player's side -------------------------------------------------------

## How ship s stands for a dead player: {id, st, eta, n}. st:
##  "ready" / "cool" (out of a fight, eta s to go), "queue" (n-th in line, eta
##  s), "closed" (in a fight, you were not with it), "broken", "unpowered".
static func offer(arena: Node, peer: int, s: Node) -> Dictionary:
	var c: Dictionary = arena.crew[peer]
	var out := {"id": s.ship_id, "st": "", "eta": 0.0, "n": 0}
	# Clients don't see every shot, so the host says which ships are fighting.
	var fight: bool = fighting(arena, s) if arena.multiplayer.is_server() else s.ship_id in c.get("rs", {}).get("fights", [])
	if fight and not is_base(s) and int(c.get("last_ship", 0)) != s.ship_id:
		out.st = "closed"
		return out
	var why: String = station(s).why
	var mine: Dictionary = c.get("rs", {})
	if fight:
		if int(mine.get("to", 0)) == s.ship_id and int(mine.get("n", 0)) > 0:
			out.n = mine.n
			out.eta = mine.eta
		else:
			# Not in this line yet: last in it, if you joined now.
			out.n = 1
			var head := 0.0
			for p in arena.crew:
				var r: Dictionary = arena.crew[p].get("rs", {})
				if int(r.get("to", 0)) == s.ship_id and int(r.get("n", 0)) > 0:
					out.n += 1
					if int(r.n) == 1:
						head = float(r.eta)
			out.eta = queue_time(s) if out.n == 1 else head + queue_time(s) * (out.n - 1)
		out.st = why if why != "" else "queue"
		return out
	if why != "":
		out.st = why
		return out
	out.eta = maxf(0.0, enter_time(s) - float(c.get("cool", 0.0)))
	out.st = "cool" if out.eta > 0.0 else "ready"
	return out


## Every place a dead player could go: their last ship, the base(s), the
## team's other ships, nearest first. Spares parked in the hangar are taken with Y at the
## base, not woken into.
static func places(arena: Node, peer: int) -> Array:
	var c: Dictionary = arena.crew[peer]
	var last := []
	var bases := []
	var rest := []
	for id in arena._sorted_ship_ids():
		var s = arena.ships[id]
		if not s.alive or s.team != c.team:
			continue
		if is_base(s):
			bases.append(s)
		elif bool(s.get("stowed")) or (arena.economy and arena.economy.is_parked(id)):
			continue
		elif id == int(c.get("last_ship", 0)):
			last.append(s)
		else:
			rest.append(s)
	# The nearest one first, from where you died (vision, 23 Dec, after QA was
	# woken 17 km from its own ship): your system before any other.
	var from: Array = c.get("died_at", [])
	if not from.is_empty():
		var far := func(s: Node) -> float:
			return s.global_position.distance_to(from[1]) + (0.0 if arena.galaxy_system_of(s) == int(from[0]) else 1.0e9)
		bases.sort_custom(func(a, b): return far.call(a) < far.call(b))
		rest.sort_custom(func(a, b): return far.call(a) < far.call(b))
	return last + bases + rest


static func offers(arena: Node, peer: int) -> Array:
	return places(arena, peer).map(func(s): return offer(arena, peer, s))


static func _open(st: String) -> bool:
	return st in ["ready", "cool", "queue"]


static func _friend_aboard(arena: Node, s: Node) -> bool:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team == s.team and c.get("dead", 0.0) <= 0.0 and s.ship_id in [c.get("ship", 0), c.get("walk", 0)]:
			return true
	return false


## Your last ship is all but lost and nobody aboard can mend it, while the base
## takes you sooner (specs/respawn-why.md, vision 25 Dec). Once told it stands:
## the place never changes back by itself.
static func _gives_up(arena: Node, peer: int, s: Node, all: Array) -> bool:
	var c: Dictionary = arena.crew[peer]
	if c.get("gave_up", false):
		return true
	if is_base(s) or not NearEnd.weak(s) or _friend_aboard(arena, s) or CrewDrones.alive(s) > 0 or arena._bots_allowed(s.team, s):
		return false
	var eta := INF
	for o in all:
		if o.id == s.ship_id and _open(o.st):
			eta = o.eta
	c["gave_up"] = all.any(func(o): return is_base(arena.ships[o.id]) and _open(o.st) and float(o.eta) + SOONER < eta)
	return c.gave_up


## What you get at ship s, so that a longer wait has its reason on the screen:
## {"lines": the whole line first, shorter ones after it for long names,
## "half": for a place in line or a row of the list}.
static func why(arena: Node, peer: int, s: Node) -> Dictionary:
	var own: Node = Clarity.my_ship(arena, arena.crew[peer])
	var mine: String = str(own.design.name) if own != null else ""
	if is_base(s):
		if own == null:
			return {"lines": ["at home"], "half": "at home"}
		var without := "at home, without your ship"
		if arena.crew[peer].get("gave_up", false):
			return {"lines": ["at home: your %s is nearly lost" % mine, "at home: your ship is nearly lost"], "half": without}
		return {"lines": [without], "half": without}
	if s == own:
		var pilot := Clarity.seat_player(arena, s.ship_id, "helm")
		var then := ", %s flies it" % pilot if pilot != "" else ""   # nobody flies it: the head of the death view says so (HUD, 29 Dec)
		return {"lines": ["back aboard your " + mine + then, "back aboard your ship" + then, "back aboard your ship"], "half": "back aboard your ship"}
	if own == null:
		return {"lines": ["aboard the " + str(s.design.name), "aboard another ship"], "half": ""}
	return {"lines": ["aboard the %s, without your ship" % s.design.name, "without your ship"], "half": "without your ship"}


## Where a player who picks nothing goes: their last ship (also its line),
## the ship being rebuilt for them (skirmish), the base, any other ship out of
## a fight. A last ship whose station is broken is waited for only while a
## crewmate is aboard to repair it. {} = nowhere yet.
static func default_offer(arena: Node, peer: int) -> Dictionary:
	var c: Dictionary = arena.crew[peer]
	var all := offers(arena, peer)
	var last := int(c.get("last_ship", 0))
	var held := {}
	for o in all:
		if o.id == last:
			if _gives_up(arena, peer, arena.ships[last], all):
				continue
			if _open(o.st) or _friend_aboard(arena, arena.ships[o.id]):
				return o
			held = o
	var wait: float = arena._home_rebuild_wait(peer)
	if wait > 0.0:
		return {"id": REBUILD, "st": "rebuild", "eta": wait, "n": 0}
	for o in all:
		if _open(o.st) and not (o.id == last and c.get("gave_up", false)):
			return o
	# Nothing takes you in anywhere. Nobody may be stuck for good (vision,
	# call 6): out of a fight you still come round by the cockpit, slowly.
	for o in all:
		var s = arena.ships[o.id]
		if o.st in ["broken", "unpowered"] and not fighting(arena, s):
			return slow_way(arena, peer, s)
	return held


## In by the controls of a ship whose station is out, a long time after your
## own death. Only out of a fight.
static func slow_way(arena: Node, peer: int, s: Node) -> Dictionary:
	var left := maxf(0.0, Defs.RESPAWN_QUEUE_CLONE - float(arena.crew[peer].get("cool", 0.0)))
	return {"id": s.ship_id, "st": "cool" if left > 0.0 else "ready", "eta": left, "n": 0, "slow": true}


## Host, from _kill, before the crew entry forgets where you were.
static func died(arena: Node, peer: int) -> void:
	var c: Dictionary = arena.crew[peer]
	var with = arena.ships.get(int(c.get("ship", 0)))
	if with == null:
		var w = arena.ships.get(int(c.get("walk", 0)))
		if w != null and w.team == c.team:
			with = w
	if with == null and arena.evas.has(peer):
		with = arena.ships.get(int(arena.evas[peer].get("from", 0)))
	if with != null and with.team == c.team:
		c["last_ship"] = with.ship_id   # else what _put_in_seat / _put_on_foot noted last (pods, boarders)
	var near = arena.ships.get(int(c.get("walk", 0)))
	if near == null:
		near = with
	if arena.evas.has(peer):
		c["died_at"] = [int(arena.evas[peer].get("sys", -1)), arena.evas[peer].pos]
	elif near != null:
		c["died_at"] = [arena.galaxy_system_of(near), near.global_position]
	else:
		c.erase("died_at")
	c["cool"] = 0.0
	c.erase("pick")
	c.erase("rs")


static func step(arena: Node, delta: float) -> void:
	var changed := _step_change(arena, delta)
	var lines := {}   # ship id -> peers headed into its line
	for peer in arena.crew.keys():
		var c: Dictionary = arena.crew[peer]
		if c.has("bot"):
			continue
		if float(c.get("dead", 0.0)) <= 0.0:
			if c.has("rs"):
				_clear(c)   # seated some other way (a printed ship, the lab)
				changed = true
			continue
		c["cool"] = float(c.get("cool", 0.0)) + delta
		var o := {}
		var pick := int(c.get("pick", 0))
		if pick != 0:
			var ps = arena.ships.get(pick)
			if ps != null and ps.alive and ps.team == c.team:
				o = offer(arena, peer, ps)
			if o.is_empty() or o.st == "closed":
				c.erase("pick")   # gone, or it got into a fight without you
				o = {}
		if o.is_empty():
			o = default_offer(arena, peer)
		if o.is_empty() or o.st == "rebuild" or o.st == "closed":
			var old: String = c.get("rs", {}).get("st", "")
			c["rs"] = {"to": o.get("id", 0), "st": o.get("st", "none"), "n": 0, "eta": o.get("eta", 0.0)}
			changed = changed or old != c.rs.st
			c.dead = maxf(0.05, float(c.rs.eta))
			continue
		var s = arena.ships[o.id]
		if fighting(arena, s):
			if not lines.has(o.id):
				lines[o.id] = []
			lines[o.id].append(peer)
			continue
		if o.st in ["broken", "unpowered"] and _mend(arena, o.id) < 0.0:
			# Also with a crewmate aboard, who may be unable to mend it (a
			# medbay that broke off); a repair still brings the short wait.
			o = slow_way(arena, peer, s)
		if o.st == "ready":
			wake(arena, peer, s)
			changed = true
			continue
		var was: Dictionary = c.get("rs", {})
		c["rs"] = {"to": o.id, "st": o.st, "n": 0, "eta": o.eta}
		changed = changed or was.get("to", 0) != o.id or was.get("st", "") != o.st
		c.dead = maxf(0.05, float(o.eta))
	changed = _step_lines(arena, lines, delta) or changed
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if c.has("rs"):
			var f := []
			for s in places(arena, peer):
				if fighting(arena, s):
					f.append(s.ship_id)
			c.rs["fights"] = f
	arena._respawn_sync_t += delta
	if changed or (arena._respawn_sync_t >= 0.5 and arena.crew.values().any(func(c): return float(c.get("dead", 0.0)) > 0.0)):
		arena._respawn_sync_t = 0.0
		arena._sync_crew.rpc(arena.crew)


## The lines of ships in a fight: only the head's time runs, and a broken
## station starts it over (vision, call 7).
static func _step_lines(arena: Node, lines: Dictionary, delta: float) -> bool:
	var changed := false
	var q: Dictionary = arena._respawn_lines   # ship id -> {order, left}
	for id in q.keys():
		if not lines.has(id):
			q.erase(id)
	for id in lines:
		var s = arena.ships[id]
		var full := queue_time(s)
		if not q.has(id):
			q[id] = {"order": [], "left": full}
		var line: Dictionary = q[id]
		var head: int = line.order[0] if not line.order.is_empty() else 0
		line.order = line.order.filter(func(p): return p in lines[id])
		var fresh: Array = lines[id].filter(func(p): return not p in line.order)
		# Order of death (several can join on one tick).
		fresh.sort_custom(func(a, b): return float(arena.crew[a].cool) > float(arena.crew[b].cool))
		line.order.append_array(fresh)
		if line.order[0] != head:
			line.left = full
		var why: String = station(s).why
		if why != "":
			line.left = full
		else:
			line.left -= delta
			if line.left <= 0.0:
				wake(arena, line.order.pop_front(), s)
				line.left = full
				changed = true
		for k in line.order.size():
			var c: Dictionary = arena.crew[line.order[k]]
			var was: Dictionary = c.get("rs", {})
			c["rs"] = {"to": id, "st": why if why != "" else "queue", "n": k + 1, "eta": float(line.left) + full * k}
			changed = changed or was.get("to", 0) != id or was.get("st", "") != c.rs.st or was.get("n", 0) != k + 1
			c.dead = maxf(0.05, float(c.rs.eta))
	return changed


static func _clear(c: Dictionary) -> void:
	for k in ["rs", "pick", "cool", "gave_up", "hold"]:
		c.erase(k)


## Nobody loses health where they woke before they can see it (vision, 29 Dec; QA: three
## times dead in a room without air): the black lifts for 0.8 s, and a friend's screen
## is a little behind. Counted down by CombatArena._hurt_crew_inside.
const EYES := 2.0   # s. Knob

## On foot at the station, whole.
static func wake(arena: Node, peer: int, s: Node) -> void:
	var c: Dictionary = arena.crew[peer]
	var i: int = station(s).part
	var at := wake_spot(s, i, _people(arena, s))
	c.dead = 0.0
	c.hp = Skill.top_hp(c)
	_clear(c)
	c["eyes"] = EYES
	arena._put_on_foot(peer, s.ship_id, at)
	arena.log_event("respawned", {"peer": peer, "ship": s.display_name(), "part": s.types[i] if i >= 0 else "none"})


## A place to stand: the marked frame by the respawn bed, else a free spot in
## the station's room, else the nearest one outside it. Never inside somebody
## (`people` = where the living stand, ship-local).
static func wake_spot(s: Node, part: int, people: Array = []) -> Vector3:
	var home: Vector3i = s.cells[part] if part >= 0 else Interior.seat_tile(s, "helm")
	var fallback := Vector3.INF
	if part >= 0:
		var bed := RoomArt.wake_spot(s, part)
		if bed != Vector3.INF and Interior.can_stand(s, bed):
			if _clear_of(bed, people):
				return bed
			fallback = bed
	var room: Array = s.cells_of(part) if part >= 0 else [home]
	var near: Array = Interior.tiles(s).keys()
	near = near.filter(func(t): return not t in room and t.y == home.y and Vector3(t - home).length() < 6.0)
	near.sort_custom(func(x, y): return Vector3(x - home).length_squared() < Vector3(y - home).length_squared())
	for t: Vector3i in room + near:
		if not Interior.walkable(s, t):
			continue
		var c := Interior.tile_center(t)
		for off in [Vector3.ZERO, Vector3(0.6, 0, 0), Vector3(-0.6, 0, 0), Vector3(0, 0, 0.6), Vector3(0, 0, -0.6)]:
			var p := Interior.open_spot(s, t, c + off)
			if Interior.can_stand(s, p):
				if _clear_of(p, people):
					return p
				if fallback == Vector3.INF:
					fallback = p
	if fallback != Vector3.INF:
		return fallback
	var n := Interior.nearest_walkable(s, home)
	return Interior.open_spot(s, n, Interior.tile_center(n))


static func _clear_of(at: Vector3, people: Array) -> bool:
	return people.all(func(p: Vector3): return absf(p.y - at.y) > 1.0 or Vector2(p.x - at.x, p.z - at.z).length() > 0.9)


## Where living people stand aboard s (ship-local).
static func _people(arena: Node, s: Node) -> Array:
	var out := []
	for p in arena.avatar_pos:
		if arena.avatar_pos[p][0] == s.ship_id and arena.crew.has(p) and float(arena.crew[p].get("dead", 0.0)) <= 0.0 \
				and arena.crew[p].get("walk", 0) == s.ship_id:
			out.append(arena.avatar_pos[p][1])
	return out


# --- Changing ships (specs/change-ship-plan.md, vision 28 Dec) ----------------
## Not out of a fight, not into one, and CHANGE_COOL s between two changes; the
## end of a fight starts them too. Every seat of the ship you are aboard, your
## Outpost, hatches and pods stay free: those are ways you walk. So do lessons and
## the Test lab.
## In crew[peer] while alive: "hold" (s until the next change), "fights" (ships
## of your team in a fight; OUTSIDE = you yourself, where no ship of yours holds you).
## In a fight one way stays open (vision, 29 Dec): from a ship at your Outpost's
## dock into another at the same dock, on foot through the Outpost, CHANGE_COOL s
## in which you sit in neither ("over": [ship, seat]); never with a boarder aboard
## one of them. The ship you leave stands there and can be shot. Walk away, take a
## station or step out, and it is called off.

const CHANGE_COOL := 10.0
const OUTSIDE := -1
const WALK_OFF := 3.0   # m on foot that call off the way to the other ship
const LOOK := 0.5   # s between two looks at who fights


## Whether this living player is in a fight, wherever they are.
static func you_fight(arena: Node, peer: int) -> bool:
	var c: Dictionary = arena.crew[peer]
	if arena.evas.has(peer):
		var e: Dictionary = arena.evas[peer]
		for id in arena.ships:
			var o = arena.ships[id]
			if o.alive and o.team != c.team and ShipSystems.fight_foe_team(c.team, o) and not Cloak.hides(o, c.team) \
					and arena.galaxy_system_of(o) == int(e.get("sys", -1)) and o.global_position.distance_to(e.pos) < Defs.FIGHT_RANGE:
				return true
		return false
	var s := aboard(arena, peer)
	return c.has("pod") or s != null and s.alive and (s.team != c.team or fighting(arena, s))


## The ship you sit in or walk in, null = none.
static func aboard(arena: Node, peer: int) -> Node:
	var c: Dictionary = arena.crew[peer]
	var s = arena.ships.get(int(c.get("ship", 0)))
	return s if s != null else arena.ships.get(int(c.get("walk", 0)))


## How ship s stands for a living player who wants to change to it: {st, eta}.
##  "you_fight", "it_fights", "cool" (eta s to go), "ready". Every peer may ask:
##  the host's look at the fights is what all of them go by. In a fight at your
##  dock also "walk" (eta s on foot), "boarder_here", "boarder_there".
static func change(arena: Node, peer: int, s: Node) -> Dictionary:
	var c: Dictionary = arena.crew.get(peer, {})
	var from: Node = null if c.is_empty() else aboard(arena, peer)
	if arena.tutorial or Net.settings.has("lab_seat") or c.is_empty() or s == from or is_base(s):
		return {"st": "ready", "eta": 0.0}
	var fights: Array = c.get("fights", [])
	var home: bool = from != null and is_base(from) and from.team == c.team
	if not home:
		var mine: bool = OUTSIDE in fights or from != null and from.ship_id in fights
		if (mine or s.ship_id in fights) and not OUTSIDE in fights and same_dock(arena, from, s, int(c.team)) != null:
			if boarded(arena, from):
				return {"st": "boarder_here", "eta": 0.0}
			return {"st": "boarder_there", "eta": 0.0} if boarded(arena, s) else {"st": "walk", "eta": CHANGE_COOL}
		if mine:
			return {"st": "you_fight", "eta": 0.0}
	# From your own Outpost you walk over the dock into a ship that lies there:
	# whoever defends the base must be able to put to sea. Never into a ship with
	# a boarder aboard (vision 29 Dec).
	if s.ship_id in fights and (boarded(arena, s) or not (home and at_dock(arena, s, from))):
		return {"st": "it_fights", "eta": 0.0}
	# A joined computer counts by its own clock, but only the host says "ready":
	# a host under load is the slower of the two.
	var hold := float(c.get("hold", 0.0))
	var eta := maxf(0.1, hold - arena.crew_age()) if hold > 0.0 else 0.0
	return {"st": "cool" if eta > 0.0 else "ready", "eta": eta}


static func at_dock(arena: Node, s: Node, base: Node) -> bool:
	return arena.economy != null and arena.economy.docked_base(s) == base


## The Outpost of `team` at whose dock both lie, null = none.
static func same_dock(arena: Node, one: Node, two: Node, team: int) -> Node:
	if arena.economy == null or one == null or two == null or not one.alive or not two.alive or one.team != team or two.team != team:
		return null
	var base = arena.economy.docked_base(one)
	return base if base != null and base.alive and base.team == team and arena.economy.docked_base(two) == base else null


## Does s lie at the dock where you are: in the Outpost, or in a ship docked at it?
static func at_my_dock(arena: Node, from: Node, s: Node) -> bool:
	if from == null or s == null:
		return false
	return at_dock(arena, s, from) if is_base(from) else same_dock(arena, from, s, from.team) != null


## Host: out of your ship and into the Outpost, on the way to seat `seat` of s.
static func go_over(arena: Node, peer: int, s: Node, seat: String) -> void:
	var base := same_dock(arena, aboard(arena, peer), s, int(arena.crew[peer].team))
	var t: Vector3i = Interior.seat_tile(base, "helm")
	arena._put_on_foot(peer, base.ship_id, Interior.open_spot(base, t, Interior.tile_center(t)))
	arena.crew[peer]["over"] = [s.ship_id, seat]
	arena.crew[peer]["hold"] = CHANGE_COOL
	arena.log_event("goes_over", {"peer": peer, "ship": s.display_name()})


## Host: those on the way. Whoever takes a station of the Outpost, steps out or
## dies has thought better of it. True = somebody's record changed.
static func _step_over(arena: Node) -> bool:
	var changed := false
	for peer in arena.crew.keys():
		var c: Dictionary = arena.crew[peer]
		if not c.has("over"):
			continue
		var base := aboard(arena, peer)
		var s = arena.ships.get(int(c.over[0]))
		var no := ""
		if float(c.get("dead", 0.0)) > 0.0 or arena.evas.has(peer) or int(c.get("walk", 0)) == 0 or base == null or not is_base(base):
			c.erase("over")
			changed = true
			continue
		if s == null or not s.alive or s.team != c.team:
			no = "NOT NOW: that ship is lost"
		elif not at_dock(arena, s, base):
			no = "NOT NOW: %s has left the dock" % s.display_name()
		elif boarded(arena, s):
			no = change_line({"st": "boarder_there"}, s)
		elif _walked_off(arena, peer, c):
			no = "CALLED OFF: you stay in the Outpost"
		elif float(c.get("hold", 0.0)) > 0.0:
			continue
		var seat: String = c.over[1]
		c.erase("over")
		changed = true
		if no != "":
			arena.refuse_peer(peer, no)
			continue
		if seat != "crew" and arena.seat_taken(s.ship_id, seat):
			var free: Array = Array(s.seats()).filter(func(q): return not arena.seat_taken(s.ship_id, q))
			seat = "crew" if free.is_empty() else str(free[0])
		arena.take_place(peer, s, seat)
	return changed


## Whoever walks somewhere else stays (vision, 29 Dec). The first second does not
## count: their computer may still tell of the ship they left.
static func _walked_off(arena: Node, peer: int, c: Dictionary) -> bool:
	var at: Array = arena.avatar_pos.get(peer, [])
	if at.is_empty() or int(at[0]) != int(c.walk) or float(c.get("hold", 0.0)) > CHANGE_COOL - 1.0:
		return false
	if c.over.size() < 3:
		c.over.append(at[1])
	return (at[1] as Vector3).distance_to(c.over[2]) > WALK_OFF


## The words of an answer, "" = ready.
static func change_word(o: Dictionary) -> String:
	match o.st:
		"you_fight": return "YOU ARE IN A FIGHT"
		"it_fights": return "IT IS IN A FIGHT"
		"walk": return "%d s ON FOOT" % _secs(o.eta)
		"boarder_here": return "A BOARDER IS ABOARD YOUR SHIP"
		"boarder_there": return "A BOARDER IS ABOARD IT"
		"cool": return "IN %d s" % _secs(o.eta)
	return ""


## The same as a sentence, for whoever asked and was refused: why, and what works.
static func change_line(o: Dictionary, s: Node) -> String:
	match o.st:
		"you_fight": return "NOT NOW: you are in a fight. Dock where that ship lies, then change"
		"it_fights": return "NOT NOW: %s is in a fight. Dock beside it, then change" % s.display_name()
		"boarder_here": return "NOT NOW: a boarder is aboard your ship. Shoot them, then change"
		"boarder_there": return "NOT NOW: a boarder is aboard %s. Shoot them, then change" % s.display_name()
		"cool": return "Next change of ship in %d s" % _secs(o.eta)
	return ""


## Host: they changed to another ship now.
static func changed_ship(arena: Node, peer: int) -> void:
	arena.crew[peer]["hold"] = CHANGE_COOL


## Host: who fights, twice a second, and the seconds until the next change.
static func _step_change(arena: Node, delta: float) -> bool:
	arena._change_t += delta
	if arena._change_t < LOOK:
		return false
	var past: float = arena._change_t
	arena._change_t = 0.0
	var went := look(arena, past)
	return _step_over(arena) or went


static func look(arena: Node, past := 0.0) -> bool:
	var changed := false
	var teams := {}   # team -> its ships in a fight
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if c.has("bot") or float(c.get("dead", 0.0)) > 0.0:
			continue
		if not teams.has(c.team):
			teams[c.team] = arena._sorted_ship_ids().filter(func(id): return arena.ships[id].alive and arena.ships[id].team == c.team and fighting(arena, arena.ships[id]))
		var f: Array = teams[c.team].duplicate()
		var s := aboard(arena, peer)
		if (s == null or s.team != c.team or arena.evas.has(peer)) and you_fight(arena, peer):
			f.push_front(OUTSIDE)
		if f != c.get("fights", []):
			c["fights"] = f
			changed = true
		var in_it: bool = OUTSIDE in f or s != null and not is_base(s) and s.ship_id in f
		var hold := float(c.get("hold", 0.0))
		c["hold"] = CHANGE_COOL if in_it else maxf(0.0, hold - past)
		changed = changed or hold > 0.0 and c.hold <= 0.0
	return changed


## "" when you may leave your body and wake elsewhere, else why not. Only out
## of a fight: in one it would be a free way off a losing ship.
static func leave_block(arena: Node, peer: int) -> String:
	var c: Dictionary = arena.crew.get(peer, {})
	if c.is_empty() or float(c.get("dead", 0.0)) > 0.0:
		return "you are not aboard anything"
	if arena.tutorial:
		return "not in a lesson"
	if c.has("pod"):
		return "not in a boarding pod"
	if not arena.evas.has(peer):
		var s := aboard(arena, peer)
		if s == null or not s.alive:
			return "you are not aboard anything"
	return "not during a fight" if you_fight(arena, peer) else ""


## What a ship's station shows (art, ship bar), the same on every peer:
## {kind ("medbay"/"clone"), part, why ("" = working), progress (0..1 of the
## person forming now), left (s until they wake, -1 = nobody forming),
## waiting (how many are headed here)}.
static func station_state(arena: Node, s: Node) -> Dictionary:
	var st := station(s)
	var out := {"kind": "clone" if clone_cockpit(s) else "medbay", "part": st.part, "why": st.why, "progress": 0.0, "left": -1.0, "waiting": 0}
	for p in arena.crew:
		var r: Dictionary = arena.crew[p].get("rs", {})
		if int(r.get("to", 0)) != s.ship_id:
			continue
		out.waiting += 1
		if st.why == "" and int(r.n) <= 1:
			var full := queue_time(s) if int(r.n) == 1 else enter_time(s)
			if out.left < 0.0 or float(r.eta) < out.left:
				out.left = float(r.eta)
				out.progress = clampf(1.0 - out.left / full, 0.0, 1.0)
	return out


# --- Words (clarity's list: specs/respawn-words.md; the HUD places them) ------

static func _name(arena: Node, id: int) -> String:
	var s = arena.ships.get(id)
	return str(s.design_name).to_upper() if s != null else "SHIP"


## Seconds until the base's staff have its medbay working again, else -1.
static func _mend(arena: Node, id: int) -> float:
	return arena.economy.medbay_mend_left(id) if arena.economy else -1.0


static func station_word(s: Node) -> String:
	return "CLONE COCKPIT" if clone_cockpit(s) else "MEDBAY"


static func nth(n: int) -> String:
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n, "th")]


static func _secs(eta: float) -> int:
	return maxi(1, ceili(eta))


## The death view's lines: where you respawn and when; then the quicker place
## when there is one, and the key.
static func plate(arena: Node, peer: int) -> Array:
	var c: Dictionary = arena.crew.get(peer, {})
	var r: Dictionary = c.get("rs", {})
	var st := str(r.get("st", ""))
	var to := int(r.get("to", 0))
	var s = arena.ships.get(to)
	var at := "%s %s" % [_name(arena, to), station_word(s)] if s != null else ""
	var eta := _secs(float(r.get("eta", 0.0)))
	var out := []
	var stuck := false   # only a repair or another pick helps
	if st == "rebuild":
		return ["YOUR SHIP IS BEING REBUILT  ·  %d s" % eta]
	if s == null:
		out.append("NO RESPAWN YET  ·  every ship of your team is in a fight")
	elif st == "queue" and int(r.n) == 1:
		out.append("RESPAWN  ·  %s  ·  %s  ·  %d s" % [at, why(arena, peer, s).lines[0], eta])
	elif st == "queue":
		out.append("RESPAWN  ·  %s  ·  %s in line  ·  about %d s" % [at, nth(int(r.n)), eta])
	elif st == "broken" and _mend(arena, to) >= 0.0:
		out.append("NO RESPAWN  ·  %s back in %d s" % [at, _secs(_mend(arena, to))])
	elif st == "broken":
		out.append("NO RESPAWN  ·  %s is broken" % at)
		stuck = true
	elif st == "unpowered":
		out.append("NO RESPAWN  ·  %s has no energy" % at)
		stuck = true
	else:
		out.append("RESPAWN  ·  %s  ·  %s  ·  %d s" % [at, why(arena, peer, s).lines[0], eta])
	var best := {}
	for o in offers(arena, peer):
		if o.id != to and _open(o.st) and (best.is_empty() or o.eta < best.eta):
			best = o
	if best.is_empty():
		if stuck:
			out.append("repair it aboard: no other place can take you now")
		return out
	if st != "cool" and (stuck or s == null or float(best.eta) + SOONER < float(r.get("eta", 0.0))):
		var when := "now" if float(best.eta) <= 0.0 else "in %d s" % _secs(best.eta)
		out.append("or %s %s  ·  R  pick another place" % [_name(arena, best.id), when])
	else:
		out.append("R  pick another place" + ("  (you lose your place)" if st == "queue" else ""))
	return out


## What a dead owner reads while boarders take their ship: whether someone
## wakes aboard in time, since any owner waking there stops the take.
static func take_race(arena: Node, s: Node, take_left: float) -> String:
	var st := station_state(arena, s)
	if st.why != "":
		return "Nobody can wake aboard: the %s is %s" % [station_word(s), {"broken": "broken", "unpowered": "without energy"}.get(st.why, "out")]
	if st.left < 0.0:
		return "No owner is waking aboard"
	return "An owner wakes in the %s in %d s: %s" % [station_word(s), _secs(st.left), "that stops them" if st.left < take_left else "too late to stop them"]


## One picker row: [ship name, what it means for you, can be picked]. A row
## that cannot be picked always says why (vision, call 9).
static func row(arena: Node, peer: int, o: Dictionary) -> Array:
	var s = arena.ships[o.id]
	var word := ""
	var get_: String = why(arena, peer, s).half
	if get_ != "":
		get_ += "  ·  "
	match str(o.st):
		"ready": word = get_ + "ready now"
		"cool": word = get_ + "%d s" % _secs(o.eta)
		"queue": word = "%s%s in line  ·  %s%d s" % [get_, nth(int(o.n)), "about " if int(o.n) > 1 else "", _secs(o.eta)] if int(o.n) > 1 else get_ + "%d s" % _secs(o.eta)
		"closed": word = "in a fight, you were not aboard"
		"broken" when _mend(arena, o.id) >= 0.0: word = "medbay back in %d s" % _secs(_mend(arena, o.id))
		"broken": word = station_word(s).to_lower() + " broken"
		"unpowered": word = "clone cockpit has no energy"
	return [_name(arena, o.id), word, _open(o.st)]
