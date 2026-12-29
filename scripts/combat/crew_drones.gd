class_name CrewDrones
extends RefCounted
## Nobody mans a station for free (G, 24 Dec: "generally there is simply NO
## AUTOMATION"; specs/no-automation-crew-plan.md, passed by vision 24 Dec). On
## a ship of a team with people an empty station stays empty: no gun fires,
## nobody carries, mends or flies. A team may pay for a CREWMATE, dear and
## "leagues worse than a player": it carries, or sits at the gun you give it.
## It never flies the ship. Bases, bot teams and pirates stay as they are.
##
## On the ship, for every peer:
##   crew_drones  crewmates the team owns on it, the dead ones too; -1 = the
##                rule does not hold here (a ship of NPCs)
##   drones_lost  how many of them are dead (a medbay brings them back)
##   crew_jobs    what each of them was told to do: "carry" or "gun1", "-"
##                before it while that one is dead
##   hand_seats   the guns they sit at. The others are house_drones of kind
##                "crew", number n under key -1 - n: they walk and can be shot
##   hand_foe     the ship they shoot at (0 = none)

## Dev: figures at every empty station as before, for pictures and old scenes
## (QA: "placed crew", never a played fight).
static var PLACED := "--placed-crew" in OS.get_cmdline_user_args()
const CARD := "Carries batteries, or sits at the gun you choose. Slow, a bad shot. Never flies or mends."
static var AIM_ERROR := 0.14   # a free bot: 0.035 (a variable, so that duel_sim can try others)
static var PATIENCE := 2.0        # it lets a full gun wait this many reloads before it fires
const CARRY_EVERY := 28.0    # s a load, a free bot 14
const HANDLE := 1.0          # s to take a load, and to put it in
const PACE := 3.0            # m/s
const CARRY := "carry"       # the two jobs: this, or a gun's seat ("gun1")
const GONE := "-"             # before the job of one that is dead
const HEAL := 1.0             # health/s out of a fight, on a ship with a working medbay
const CP := 2                # Command Points one brings; a person 4 (economy and vision, 24 Dec)


## What one costs: a shuttle's price (the Dart, 574), in whole hundreds, times
## the knob crewmate_price. Dear on purpose (G, 24 Dec: "highly overpriced";
## specs/crewmate-price-plan.md, passed by vision). Never paid back.
static var _dart := 0.0

static func cost() -> Dictionary:
	if _dart <= 0.0:
		_dart = EconDefs.design_value(DesignLib.get_design("Dart"))
	var v := roundf(_dart * float(EconDefs.knob("crewmate_price", 1.0)) / 100.0) * 100.0
	return {"ferrite": v * 0.5 / EconDefs.MATERIALS.ferrite.value, "volatiles": v * 0.5 / EconDefs.MATERIALS.volatiles.value}


## Host: does the rule hold for this ship? Meta "crew_rule" forces it (tests).
static func rules(arena: Node, s: Node) -> bool:
	if s.has_meta("crew_rule"):
		return bool(s.get_meta("crew_rule"))
	if PLACED or s.team < 0 or s.team >= 4 or s.design.get("base", false) or s.has_meta("lab_crew") \
			or int(Net.settings.get("bots", 1)) in [Net.BOTS_DUMMIES, Net.BOTS_MOVING_DUMMIES] or not arena._team_has_humans(s.team):
		return false
	if arena._has_human(s.ship_id):
		s.set_meta("peopled", true)
	# A test fight with a set fleet: the ships beside yours are NPC ships until
	# somebody of you goes aboard. A lesson the same: it shows what a match does.
	if arena.tutorial != null:
		return s.has_meta("peopled")
	return arena.match_rules != null or arena.economy != null or s.has_meta("peopled")


static func on(s: Node) -> bool:
	return s.crew_drones >= 0


## What everybody calls the crew at its stations (vision 24 Dec): NPCs are
## CREW, bought ones CREWMATEs. A machine out of a bay has its own name.
static func word(s: Node) -> String:
	return "CREWMATE" if on(s) else "CREW"


## The word over the head of somebody without a player, for a reader of team
## `mine` (vision, 29 Dec): CREWMATE or CREW on your own ship, on an enemy's its
## team's name and CREW, or PIRATE. Whether they were hired is not told.
static func tag(s: Node, mine: int) -> String:
	if s.team == mine or s.team < 0:
		return word(s)
	if s.team == MatchRules.PIRATE_TEAM:
		return "PIRATE"
	return "%s CREW" % Clarity.TEAM_NAMES[s.team] if s.team < Clarity.TEAM_NAMES.size() else "CREW"


## The body of somebody without a player (vision, 29 Dec): "mate", the small one
## with the cap, for hired crewmates, an Outpost's staff, pirates and traders;
## "human", as a player's, for the crews of bot teams, who play as players do.
static func body(s: Node) -> String:
	return "mate" if on(s) or s.design.get("base", false) or s.team > 3 else "human"


static func several(one: String) -> String:
	return one if one == "CREW" else one + "S"


## Command Points they bring, whatever their job (a person: Defs.CP_PER_PLAYER).
static func points(s: Node) -> int:
	return alive(s) * CP if on(s) else 0


## Would anybody fire gun i now? Its own seat, or a large control room linked
## to it. A control room: does somebody sit in it? A ship of NPCs, and what
## works alone: always.
static func worked(s: Node, i: int) -> bool:
	if not on(s):
		return true
	if Defs.family(s.types[i]) == "control":
		return "control" in s.manned_seats
	if not Defs.MODULES[s.types[i]].has("weapon"):
		return true
	var seat: String = s.seat_of[i]
	return seat in s.manned_seats or seat in s.hand_seats or seat in s.get_meta("dev_people", []) \
		or seat != "helm" and "control" in s.manned_seats and ControlLinks.in_link(s, i, "guns")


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
	if arena.team_out(s.team):
		if alive(s) > 0 or s.has_meta("crew_kept"):   # hired by a team that is no more: nobody has them now
			taken(s)
			s.crew_drones = 0
		return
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
		s.crew_drones = mini(room(s), int(s.get_meta("crew_start", 0)))
	if not s.alive or s.wreck >= 0.0:
		_clear(s)
		return
	_keep_jobs(arena, s)
	var minds := BayDrones._minds(s)
	var walkers := _walkers(s)
	for i: int in walkers:
		if -1 - i >= s.crew_jobs.size() or s.crew_jobs[-1 - i].begins_with(GONE):
			BayDrones._drop(s, i)
	var seats: Array = []
	for n in s.crew_jobs.size():
		var job: String = s.crew_jobs[n]
		if job.begins_with(GONE):
			continue
		var i: int = -1 - n
		var sat: String = s.crew_sits[n]
		if sat == job and not _hot(s, sat):
			seats.append(job)   # at its gun
			continue
		if not s.house_drones.has(i):   # it gets up, or it is new aboard
			_stand(s, i, ShipInterior.tile_center(ShipInterior.seat_tile(s, sat)) if sat != "" else _door(s))
			s.crew_sits[n] = ""
		var m: Dictionary = minds.get_or_add(i, BayDrones.new_mind())
		var gun := job if job != CARRY else ""
		if str(m.get("gun", "")) != gun:
			m["gun"] = gun
			m["load"] = {}
			m.path = []
			m.think = 0.0
		if gun != "" and ShipInterior.tile_of(s.house_drones[i].at) == ShipInterior.seat_tile(s, gun) and not _hot(s, gun):
			s.crew_sits[n] = gun
			arena.seat_health(s, gun, s.house_drones[i].hp)
			seats.append(gun)
			BayDrones._drop(s, i)
	seats.sort()
	if PackedStringArray(seats) != s.hand_seats:
		s.hand_seats = PackedStringArray(seats)
	_tell_health(arena, s)
	# A gun manned again has no husk at it.
	if Array(s.drones_down).any(func(q): return q in seats):
		s.drones_down = PackedStringArray(Array(s.drones_down).filter(func(q): return not q in seats))
	# It shoots at what the pilot has locked, at nobody else (vision, 24 Dec).
	var id: int = s.target_id if not seats.is_empty() and OutDrones.locked(arena, s) else 0
	if id != s.hand_foe:
		s.hand_foe = id


## One job for each they own; the dead keep theirs behind GONE. A gun a person
## sits down at, or one that broke off, leaves its crewmate to carry.
static func _keep_jobs(arena: Node, s: Node) -> void:
	var jobs := Array(s.crew_jobs).slice(0, s.crew_drones)
	while jobs.size() < s.crew_drones:
		jobs.append(CARRY)
	var there := guns(s)
	for n in jobs.size():
		var job: String = jobs[n].trim_prefix(GONE)
		if job != CARRY and (not job in there or arena.seat_taken(s.ship_id, job)):
			jobs[n] = (GONE if jobs[n].begins_with(GONE) else "") + CARRY
	# drones_lost is counted by who kills and who brings back (arena).
	var gone := jobs.filter(func(j): return j.begins_with(GONE)).size()
	for n in jobs.size():
		if gone > s.drones_lost and jobs[n].begins_with(GONE):
			jobs[n] = jobs[n].trim_prefix(GONE)
			gone -= 1
	for n in range(jobs.size() - 1, -1, -1):
		if gone < s.drones_lost and not jobs[n].begins_with(GONE):
			jobs[n] = GONE + jobs[n]
			gone += 1
	if PackedStringArray(jobs) != s.crew_jobs:
		s.crew_jobs = PackedStringArray(jobs)
	while s.crew_sits.size() > jobs.size():
		s.crew_sits.pop_back()
	while s.crew_sits.size() < jobs.size():
		s.crew_sits.append("")
	for n in jobs.size():
		if jobs[n].begins_with(GONE):
			s.crew_sits[n] = ""


## Health of crewmate n, 0 (dead) to 1, at its gun or on its feet. Every peer.
static func health(s: Node, n: int) -> float:
	return s.crew_hp[n] / 100.0 if n >= 0 and n < s.crew_hp.size() else 0.0


## Seconds until the medbay has the next dead one back; -1 = nothing counts
## (nobody is dead, a fight, no working medbay). Every peer.
static func back_in(s: Node) -> int:
	return s.crew_back


static func _tell_health(arena: Node, s: Node) -> void:
	var now := PackedByteArray()
	for n in s.crew_jobs.size():
		var hp: float = 0.0
		if s.house_drones.has(-1 - n):
			hp = float(s.house_drones[-1 - n].hp) / BayDrones.HP.crew
		elif s.crew_sits[n] != "":
			hp = arena.drone_health(s, s.crew_sits[n]) / Defs.DRONE_HP
		now.append(clampi(ceili(hp * 100.0), 0, 100))
	if now != s.crew_hp:
		s.crew_hp = now


## What crewmate n may be told to do, CARRY first. Every peer.
static func choices(arena: Node, s: Node) -> Array:
	return [CARRY] + guns(s).filter(func(q): return not arena.seat_taken(s.ship_id, q))


## Host: a person gives crewmate n its job (arena.crewmate_job). Who had that
## gun carries. "" = done, else why not.
static func give(arena: Node, s: Node, n: int, job: String) -> String:
	if not on(s) or n < 0 or n >= s.crew_jobs.size():
		return "no such crewmate"
	if s.crew_jobs[n].begins_with(GONE):
		return "not back yet"
	if not job in choices(arena, s):
		return "somebody sits there" if job in guns(s) else "no such station"
	var jobs := Array(s.crew_jobs)
	for k in jobs.size():
		if job != CARRY and jobs[k].trim_prefix(GONE) == job:
			jobs[k] = (GONE if jobs[k].begins_with(GONE) else "") + CARRY
	jobs[n] = job
	s.crew_jobs = PackedStringArray(jobs)
	return ""


## The room of that seat burns or has no air: nobody stays.
static func _hot(s: Node, seat: String) -> bool:
	return Hazards.crew_damage(s, ShipInterior.tile_center(ShipInterior.seat_tile(s, seat)), false) > 0.0


static func _clear(s: Node) -> void:
	for i in _walkers(s):
		BayDrones._drop(s, i)
	s.crew_sits.fill("")
	if not s.hand_seats.is_empty():
		s.hand_seats = PackedStringArray()
	if s.hand_foe != 0:
		s.hand_foe = 0


static func _walkers(s: Node) -> Array:
	return s.house_drones.keys().filter(func(i): return i < 0)


static func _stand(s: Node, i: int, at: Vector3) -> void:
	BayDrones._put(s, i, {"kind": "crew", "hp": s.arena_node.drone_health(s, s.crew_sits[-1 - i]) if s.arena_node != null and s.crew_sits[-1 - i] != "" else BayDrones.HP.crew, "at": ShipInterior.open_spot(s, ShipInterior.tile_of(at), at), "yaw": 0.0, "job": ""})


## Where one that comes aboard with no gun to man stands first.
static func _door(s: Node) -> Vector3:
	for f in ["reactor", "cargo", "medbay"]:
		for i in s.types.size():
			if Defs.family(s.types[i]) == f and s.hp[i] > 0.0:
				return ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[i]))
	return ShipInterior.tile_center(ShipInterior.nearest_walkable(s, s.cells[0]))


## Host: one of them died at its gun (arena.drone_down) or on its feet
## (BayDrones.hurt, body i).
static func died(s: Node, seat := "", i := 0) -> void:
	if not on(s):
		return
	var n: int = s.crew_sits.find(seat) if seat != "" else -1 - i
	if n < 0 or n >= s.crew_jobs.size() or s.crew_jobs[n].begins_with(GONE):
		return
	var jobs: PackedStringArray = s.crew_jobs.duplicate()
	jobs[n] = GONE + jobs[n]
	s.crew_jobs = jobs
	s.crew_sits[n] = ""
	s.drones_lost = mini(s.crew_drones, s.drones_lost + 1)
	if seat != "":
		s.hand_seats = PackedStringArray(Array(s.hand_seats).filter(func(q): return q != seat))


## Somebody else owns the ship now: what they get has no crew aboard.
static func taken(s: Node) -> void:
	if on(s):
		_clear(s)
	s.crew_drones = -1
	s.drones_lost = 0
	s.crew_jobs = PackedStringArray()
	s.set_meta("crew_start", 0)
	s.remove_meta("crew_kept")


# --- One on its feet: to a gun, or batteries and rounds to where they are short -------

static func work(arena: Node, s: Node, i: int, d: Dictionary, m: Dictionary, delta: float) -> void:
	d["pace"] = PACE
	var burn: float = Hazards.crew_damage(s, d.at, false)
	if burn > 0.0:
		d.hp = float(d.hp) - burn * Defs.DRONE_HP / Defs.CREW_HP * delta
		if m.path.is_empty() or not m.get("out", false):   # no hero: out of there first
			var safe = BayDrones.way(s, d.at, func(p, _t): return Hazards.crew_damage(s, p, false) <= 0.0)
			m.path = safe if safe != null else m.path
			m["out"] = true
	elif not ShipSystems.in_fight(s, arena) and Respawn.station(s).why == "":
		d.hp = minf(BayDrones.HP.crew, float(d.hp) + HEAL * delta)
	var load: Dictionary = m.get("load", {})
	d.job = "carry" if not load.is_empty() else ""
	d["has"] = 0 if int(load.get("have", 0)) == 0 else (1 if load.energy else 2)   # in its hands: 1 a battery, 2 rounds
	if BayDrones._walk(s, d, m, delta):
		return
	m["out"] = false
	if m.get("gun", "") != "":
		if m.think <= 0.0:
			m.think = BayDrones.RETHINK
			if _hot(s, m.gun):
				return   # it waits outside until the room is fit again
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

## Why no crewmate can be hired for this ship now ("" = it can). Every peer.
static func refusal(s: Node) -> String:
	if s == null or not on(s):
		return "no"
	if s.crew_drones >= room(s):
		return "every station has its crewmate" if room(s) > 0 else "no station but the helm"
	return ""


## So many keep a boarder off a ship with no player aboard: one holds no
## landing, two hold a quarter, three hold all, on every size of ship
## (--board-bench --board-who=hired --board-paid=N).
const HOLD := 3


## What a buyer should know before leaving the ship to its crew drones ([] =
## they hold it): the danger, then the cure. A watch drone that stands runs on without
## crew and keeps boarders off (held 20 of 20, crew's bench).
static func alone(arena: Node, s: Node) -> Array:
	if not on(s) or alive(s) >= HOLD or s.house_drones.keys().any(func(i): return s.house_drones[i].kind == "watch" and BayDrones.running(s, i)):
		return []
	var cure := ["Three crewmates defend it."] if room(s) >= HOLD else ["A watch drone guards it."]
	if room(s) < HOLD and Defs.MODULES.drones_watch.get("hidden", false):
		cure = []   # no cure is named that nobody can build
	return ["Boarders can take a ship with no player aboard."] + cure


# --- Words, for every screen ----------------------------------------------------------

## Whom they shoot at, in one line for the crew ("" = none at a gun).
static func line(arena: Node, s: Node) -> String:
	if not on(s) or s.hand_seats.is_empty():
		return ""
	var foe = arena.ships.get(s.hand_foe)
	var who := "CREWMATE" if s.hand_seats.size() == 1 else "CREWMATES"
	if foe == null:
		return who + (": waits, nobody locked" if s.hand_seats.size() == 1 else ": wait, nobody locked")
	return "%s: %s %s" % [who, "shoots at" if s.hand_seats.size() == 1 else "shoot at", foe.display_name()]


## What the bar says of an empty station a crew drone could man ("" = none could).
static func empty_line(s: Node, seat: String) -> String:
	if not on(s) or not seat.begins_with("gun"):
		return ""
	if GONE + seat in s.crew_jobs:
		return "Its crewmate is dead: a working medbay brings them back after the fight"
	if s.crew_drones > 0:
		return "One of your crewmates can sit here: click on it and choose"
	if s.crew_drones < room(s):
		return "A crewmate can man it: hire one at your base's shipyard"
	return ""
