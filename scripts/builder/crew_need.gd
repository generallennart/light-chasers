class_name CrewNeed
extends RefCounted
## How many people a design asks for (vision, 24 Dec 2026): one flies, one
## sits at every gunner seat that has a gun, and one carries when there is too
## much to carry in between. Advice only, nothing is refused because of it.
## Plan and table: specs/crew-needed-plan.md.

## Loads a minute the others still carry between their own jobs. Knob: one
## person who does nothing else walks 12 (Vanguard) to 19 (Lancer) with full
## arms (scripts/dev/feed_walk.gd). A load = a battery, 5 shells or a missile.
const LOADS_BY_HAND := 12.0
## A hard fight: guns fire whenever they are charged, engines burn half of the
## time and shields mend half of the time.
const HARD_FIGHT := 0.5


## {n, flies, guns: [seats], room: guns one person in the control room runs,
## mines: whether that room also cuts, carry: bool, loads: a minute}.
## n = 0: nobody flies it (a base).
static func of(cells: Array) -> Dictionary:
	var built := cells.filter(func(c): return not DesignLib.is_ghost(c))
	var out := {"n": 0, "guns": [], "room": 0, "mines": false, "carry": false, "loads": loads(built)}
	if DesignLib.class_of(built) == "Base":
		return out
	var guns := {}   # seat -> its guns
	for c in built:
		if DesignLib.is_weapon(c[0]) and c[4] != "" and c[4] != "helm":
			guns[c[4]] = guns.get(c[4], []) + [c]
	for s in DesignLib.SEAT_ORDER:
		if not guns.has(s):
			continue
		if guns[s].all(func(c): return _linked(built, c, "guns")):
			out.room += guns[s].size()
		else:
			out.guns.append(s)
	out.mines = built.any(func(c): return Defs.family(c[0]) == "mining" and not _by_pilot(built, c) and _linked(built, c, "mining"))
	out.n = 1 + out.guns.size() + (1 if out.room > 0 or out.mines else 0)
	out.carry = out.loads > LOADS_BY_HAND
	out.n += 1 if out.carry else 0
	return out


## Loads a minute somebody has to walk in a hard fight, no more batteries
## than the reactors make.
static func loads(cells: Array) -> float:
	var batteries := 0.0
	var made := 0.0
	var rounds := 0.0
	var pilots := []   # charge times of the guns that share the cockpit's battery
	var cockpit := 0.0
	for c in cells:
		var t := str(c[0])
		var m: Dictionary = Defs.MODULES[t]
		made += float(m.get("power_out", 0.0)) * 60.0
		if m.has("cp_supply"):
			cockpit = maxf(cockpit, Supply.capacity(t))
		var cap := Supply.capacity(t)
		var w: Dictionary = Defs.WEAPONS.get(m.get("weapon", ""), {})
		if not w.is_empty():
			var charge := maxf(float(w.get("charge", 1.0)), 0.1)
			if c[4] == "helm" and Supply.kind(t) == "energy":
				pilots.append(charge)
			elif Supply.kind(t) == "energy":
				batteries += 60.0 / charge / cap
			elif Supply.ammo_kind(t) != "":
				rounds += 60.0 / charge / float(Supply.HAND_ROUNDS[Supply.ammo_kind(t)])
		elif cap > 0.0 and Defs.family(t) == "thruster":
			batteries += Supply.THRUST_DRAIN * 60.0 * HARD_FIGHT / cap
		elif cap > 0.0 and Defs.family(t) == "shield":
			batteries += float(m.regen) * 60.0 * HARD_FIGHT / float(m.seg_hp) / cap
	if cockpit > 0.0:
		for charge in pilots:   # one volley of all of them costs one segment
			batteries += 60.0 / charge / pilots.size() * Supply.PILOT_VOLLEY_COST / cockpit
	return minf(batteries, made) + rounds


static func _mid(c: Array) -> Vector3:
	var at := Vector3.ZERO
	var own := DesignLib.covered(c)
	for p in own:
		at += Vector3(p)
	return at / own.size()


## Whether a control room that runs `kind` reaches this part (ControlLinks).
static func _linked(cells: Array, part: Array, kind: String) -> bool:
	for c in cells:
		var m: Dictionary = Defs.MODULES[c[0]]
		if Defs.family(c[0]) == "control" and kind in m.get("controls", []):
			var reach := float(m.get("link_range", 0)) * (ControlLinks.MINING_LINK_MULT if kind == "mining" else 1.0)
			if _mid(c).distance_to(_mid(part)) <= reach:
				return true
	return false


static func _by_pilot(cells: Array, part: Array) -> bool:
	return cells.any(func(c): return c[0] in Defs.BRAINS and _mid(c).distance_to(_mid(part)) <= ControlLinks.HELM_MINING_LINK)


## Neither the pilot nor a control room reaches this mining laser.
static func nobody_mines(cells: Array, part: Array) -> bool:
	return not _by_pilot(cells, part) and not _linked(cells, part, "mining")


## "CREW NEEDED: 3", "" for a base.
static func head(need: Dictionary) -> String:
	return "CREW NEEDED: %d" % need.n if need.n > 0 else ""


## Who does what: "1 flies, 1 at GUN 1, 1 carries batteries and shells."
static func jobs(need: Dictionary) -> String:
	var say := ["1 flies"]
	for s in need.guns:
		say.append("1 at %s" % str(DesignLib.SEAT_NAMES[s]).replace("GUNNER", "GUN"))
	if need.room > 0:
		say.append("1 in the control room runs %d gun%s" % [need.room, "" if need.room == 1 else "s"])
	elif need.mines:
		say.append("1 in the control room runs the mining lasers")
	if need.carry:
		say.append("1 carries batteries and shells")
	return ", ".join(PackedStringArray(say)) + "."


## In a match: "CREW NEEDED: 4. Your team is 2." when it is too many, else "".
static func too_many(need: Dictionary, people: int) -> String:
	return "%s. Your team is %d." % [head(need), people] if people > 0 and need.n > people else ""


## People (not bots) on a team, wherever they are; 0 outside a match, and in a
## lesson, which names a ship that one can fly there (QA, 29 Dec: newcomers
## stopped at "Your team is 1").
static func people(arena: Node, team: int) -> int:
	return 0 if arena == null or (arena.get("controller") != null and arena.controller.in_lesson()) else arena.crew.values().filter(func(c): return c.team == team and BotBoard.person(c)).size()
