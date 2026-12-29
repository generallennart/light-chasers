class_name StrangeWarn
extends RefCounted
## A strange seed went off: from STAR_TURNS of its time on the wind of this system
## eats every ship without a shield (vision, 29 Dec; specs/strange-warning-plan.md).
## One source for the count, the seed itself (Phenomena.seeds): the large plate, the
## YOU plate, the map and the system's card all read left() and count() here.

const LAST := 60.0      # s: once more, large, for whoever is still out there without a shield
const STAY := 8.0       # s the large plate stands
const LOOK := 0.25      # s between two looks
const NAME := "STRANGE MATTER IN "
const ORDER := " · leave this system"
const SAFE := "safe: in the hangar, behind a shield"
const HOME := "move your ships; " + BASE_SAFE
const HELD := " · your shield holds it off"
const LOW := "SHIELD LOW IN THE WIND · bring it a battery"
const BURST := "STRANGELET BURST in %d s · out of the wind or behind a planet"
const LOW_SECS := 45.0  # s of shield and battery left: time enough to fetch one
const LOW_PART := 0.25  # or the shots of a fight have left this little of it
const EATEN := "strange matter eats it outside without a shield"
const ONE := "one shield: lose it and the ship is lost"   # on the YOU plate, in the yard, in the builder (vision, 29 Dec)
const BASE_SAFE := "the Outpost and the vault are safe"

const UNHELD := "NO SHIELD ROUND YOUR STRANGE MATTER · eaten in "   # in or out of the wind
const JUMP := "hold [{jump}]: jump out"
const NAKED := "NO SHIELD IN THE WIND · eaten in "   # the wind's clock, from its first second

const BITTEN := "YOUR SHIP IS BEING EATEN: "
const OFF := "get off it"
const NO_WAY := "nothing stops it"      # with nowhere to go: only the fact, in white
const CREEPS := "strange matter spreads from part to part, repair can't stop it"
const CORE_STAYS := "the Core survives and drifts loose here: fetch it with another ship"
const NEAR := 3000.0    # m: a ship or base of yours that somebody in a suit or a new seat may reach

## The large plate stands: the YOU plate leaves it the word.
static var large := false

var line := ""          # as it stands now, "" = none
var was := ""           # what it read before a "turn", or when it was "over"
var _told := {}         # sys -> 1 the first plate was said in this stay, 2 the last one too
var _sys := -1
var _t := 0.0
var _next := 0.0


## Seconds until the wind blows in this system, -1 = no seed, or it blows already.
static func left(ph: Node, sys: int) -> float:
	var sd: Dictionary = ph.seeds.get(sys, {}) if ph != null else {}
	if sd.is_empty():
		return -1.0
	var secs: float = float(sd.at) + float(sd.dur) * Phenomena.STAR_TURNS - ph.clock()
	return secs if secs > 0.0 else -1.0


## Its wind blows `ahead` seconds from now (0 = already).
static func blows(ph: Node, sys: int, ahead := 0.0) -> bool:
	return ph != null and ph.seeds.has(sys) and left(ph, sys) <= ahead


## Whole minutes down to one, never more than there are, then seconds.
static func count(secs: float) -> String:
	return "%d min" % int(secs / 60.0) if secs >= 60.0 else "%d s" % maxi(1, ceili(secs))


static func head(secs: float) -> String:
	return NAME + count(secs)


static func is_line(text: String) -> bool:
	return text.begins_with(NAME)


## No shield of it is up: what the wind asks (Phenomena.rots).
static func bare(ship: Node) -> bool:
	for hp in ship.shield_arc_hp:
		if hp > 0.0:
			return false
	return true


## A drawing no built shield of which could hold the wind off.
static func bare_design(d: Dictionary) -> bool:
	return not d.cells.any(func(c): return Defs.family(c[0]) == "shield" and not (c.size() > 7 and c[7]))


## Only one shield part: once that is shot away, nothing holds the wind off again.
static func one_shield(d: Dictionary) -> bool:
	return d.cells.filter(func(c): return Defs.family(c[0]) == "shield" and not (c.size() > 7 and c[7])).size() == 1


## The same for a print, where the wind blows once it is done.
static func one_print(arena: Node, base: Node, d: Dictionary, secs := 0.0) -> bool:
	return one_shield(d) and eats_print(arena, base, {"cells": []}, secs)


## Would this drawing be eaten when it leaves this team's yard, built in `secs`?
static func eats_print(arena: Node, base: Node, d: Dictionary, secs := 0.0) -> bool:
	var g = arena.get("galaxy")
	return g != null and base != null and g.phenomena != null and not g.phenomena.seeds.is_empty() and blows(g.phenomena, g.ship_system(base), secs) and bare_design(d)


## The YOU plate's line, small, as long as it runs.
static func you(ph: Node, sys: int, ship: Node) -> String:
	var secs := left(ph, sys)
	return "" if secs < 0.0 else head(secs) + (ORDER if bare(ship) else HELD)


## The last minute, and this ship out in it has no shield: as bad as a wind that blows.
static func last(ph: Node, sys: int, ship: Node) -> bool:
	var secs := left(ph, sys)
	return secs >= 0.0 and secs <= LAST and bare(ship)


## The ship or base I am aboard; in my suit the one I left.
static func mine(arena: Node, me: Dictionary) -> Node:
	if me.is_empty() or float(me.get("dead", 0.0)) > 0.0:
		return null
	for k: String in ["ship", "walk", "out_of"]:
		var s: Node = arena.ships.get(int(me.get(k, 0)))
		if s != null and s.alive:
			return s
	return null


static func words(secs: float, home: bool, fight: bool) -> String:
	return head(secs) + ORDER + "\n" + SAFE + ("\n" + HOME if home and not fight else "")


## Every frame, with whether my team has a base in this system. "" = nothing changed,
## "new" = `line` is to be said, "turn" = it reads otherwise now, "over" = it goes.
func step(arena: Node, s: Node, home: bool, fight: bool, stands: bool, delta: float) -> String:
	_t += delta
	if _t < _next:
		return ""
	_next = _t + LOOK
	var g = arena.get("galaxy")
	if g == null or s == null:
		return _end()
	var sys: int = g.ship_system(s)
	if sys != _sys:   # who comes back reads it again
		_told.erase(sys)
		_sys = sys
	var secs := left(g.phenomena, sys)
	if secs < 0.0:
		return _end()
	var out_there: bool = not s.design.get("base", false) and not s.stowed and bare(s)
	var stage := 2 if secs <= LAST and out_there else 1
	if line == "":
		if int(_told.get(sys, 0)) >= stage:
			return ""
		_told[sys] = 2 if secs <= LAST else 1
		line = words(secs, home, fight)
		return "new"
	if not stands:   # it had its time, or something worse took its place
		return _end()
	was = line
	line = words(secs, home, fight)
	return "turn" if line != was else ""


func _end() -> String:
	if line == "":
		return ""
	was = line
	line = ""
	return "over"


## A part of it is strange matter: from then on it is lost, with a shield and in any
## other system too (G; vision, 29 Dec). For everybody aboard, as long as it is so.
static func bitten(arena: Node, s: Node) -> String:
	var g = arena.get("galaxy")
	if g == null or g.phenomena == null or s == null or not s.alive or s.design.get("base", false):
		return ""
	if not g.phenomena.eaten.has(s.ship_id):
		var secs: float = g.phenomena.bite_in(s.ship_id)
		if secs < 0.0:
			return ""
		# An order only where this ship can follow it (vision, 29 Dec).
		var jump: bool = s.jump_charge <= 0.0 and arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("seat", "") == "helm" \
			and ShipSystems.can_jump_size(s) == "" and g.emergency_allowed(s) == "" and ShipSystems.emergency_secs(s, arena) < secs
		return (UNHELD if g.phenomena.hold_first(s.ship_id) else NAKED) + "%d s" % maxi(1, ceili(secs)) + ("\n" + JUMP if jump else "")
	var rules = arena.get("match_rules")
	if rules != null and rules.cores_for(s.team).values().any(func(c): return str(c.state) == "carried" and int(c.carrier) == s.ship_id):
		return BITTEN + OFF + "\n" + CORE_STAYS
	var way: bool = s.pod_loaded or arena.ships.values().any(func(o: Node) -> bool: return o != s and o.alive and o.team == s.team and not o.stowed \
		and not g.phenomena.eaten.has(o.ship_id) and arena.same_system(o, s) and o.global_position.distance_to(s.global_position) < NEAR)
	return BITTEN + (OFF + "\n" + CREEPS if way else NO_WAY)


## What stands under the first line is in smaller type.
static func two_sizes(text: String) -> bool:
	return is_line(text) or text.begins_with(NAKED) or text.begins_with(UNHELD) or text.begins_with(BITTEN) or text.begins_with(StrangeField.HEAD)


static func amber(text: String) -> bool:
	return is_line(text) or text.begins_with(StrangeField.HEAD) or text.begins_with(NAKED) or text.begins_with(UNHELD) or text.begins_with(BITTEN) and not text.contains(NO_WAY)


static func low(ship: Node) -> bool:
	var up := 0.0
	var full := 0.0
	for a in ship.shield_arc_hp.size():
		up += ship.shield_arc_hp[a]
		full += ship.arc_max(a)
	return up < full * LOW_PART or Phenomena.wind_secs(ship) < LOW_SECS


## The YOU plate in a wind that blows: what still helps before the first bite.
static func wind_line(ph: Node, ship: Node) -> String:
	if ph.eaten.has(ship.ship_id):
		return PhenomenaArt.STRANGE_WIND_LINE
	# A burst is announced once; who flies in later reads it here, and "holds it off" is
	# not true of it (QA, 29 Dec).
	var burst: Dictionary = ph.alert(ph.galaxy.ship_system(ship))
	if str(burst.get("kind", "")) == "sburst" and float(burst.until) > Defs.game_time():
		return BURST % maxi(1, ceili(float(burst.until) - Defs.game_time()))
	if not bare(ship):
		return LOW if low(ship) else PhenomenaArt.STRANGE_WIND_NAME + HELD + (" · " + ONE if one_shield(ship.design) else "")
	return PhenomenaArt.STRANGE_WIND_NAME + (" · leave, you have no shield" if bare_design(ship.design) else " · raise shields or leave")
