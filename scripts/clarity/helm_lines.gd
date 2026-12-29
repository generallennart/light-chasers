class_name HelmLines
extends RefCounted
## What a ship says while nobody sits at its helm (specs/no-automation-screen-
## plan.md, section 4; vision 24 Dec): what it does by itself, how long the
## cockpit's battery lasts, and what goes off because nobody is there. The
## numbers are the rule's own (Autopilot); states only, the one order is the
## battery at the end.

const SOON := 60.0        # s: the time turns amber
const FIRST := ["THRUSTER", "GUN", "PILOT GUN", "POINT DEFENCE", "SHIELD"]   # from the last to the first
const OFF_BY := 0.15      # share: farther off than this, today's distance is said too
const KINDS := 2          # so many kinds of part are named, the rest counted
const BIG := 3            # Command Points: a part that dear is never one of the MORE


static func clock(secs: float) -> String:
	var n := ceili(secs)
	return "%d:%02d" % [n / 60, n % 60]


## The helm's row on the ship bar: "AUTOPILOT 4:10"; "" = nothing flies it.
static func row(s: Node) -> String:
	return "AUTOPILOT " + clock(Autopilot.left(s)) if Autopilot.state(s) in ["distance", "course"] else ""


static func soon(s: Node) -> bool:
	return Autopilot.state(s) in ["distance", "course"] and Autopilot.left(s) < SOON


## The distance it holds (that of the moment the pilot stood up), and today's
## when it cannot keep it: a heavy ship lets a fast one in (controls, 25 Dec: a
## Citadel held 236 m while a Ranger came to 147 m).
static func held(s: Node, to: Node) -> String:
	var holds := "HOLDS %s" % Clarity.metres(s.hold_range)
	if to == null:
		return holds
	var dist := CrewLine.gap(s, to)
	holds += " TO " + CrewLine.called(to).to_upper()
	return holds if absf(dist - s.hold_range) < s.hold_range * OFF_BY else "%s, NOW %s" % [holds, Clarity.metres(dist)]


## [[words, amber], ...] for who walks about aboard ship s. `quiet`: another
## plate has an order already, so none is given here.
static func lines(arena: Node, s: Node, quiet: bool) -> Array:
	var out := []
	if no_command(s):
		# Whoever walks about can do something: amber, with the sign of it (vision, 29 Dec).
		return [[goes_off(s), true, "do"], ["A gun you sit at fires", true, "do"]] if goes_off(s) != "" else out
	var place: String = SeatSwap.place(s, "helm").to_lower()
	match Autopilot.state(s):
		"distance":
			var to = arena.ships.get(s.target_id)
			out.append(["AUTOPILOT %s: %s of energy" % [held(s, to), clock(Autopilot.left(s))], soon(s)])
		"course":
			out.append(["AUTOPILOT KEEPS COURSE: %s of energy" % clock(Autopilot.left(s)), soon(s)])
		"waits":
			var who: Array = Outside.crew_of(arena, s)
			out.append(["THE SHIP WAITS FOR %s" % (who[0].name if who.size() == 1 else "%d OUTSIDE" % who.size() if who.size() > 1 else "WHO IS OUTSIDE"), false])
		"drifts":
			out.append(["NO ENERGY: the ship drifts" + ("" if quiet else ". Bring a battery to the " + place), true])
		"":
			return out
	var soon_off := goes_off(s)
	if soon_off != "":
		out.append([soon_off, false])
	elif Autopilot.off_in(s) <= 0.0:
		var off := off_now(s)
		if not off.is_empty():
			out.append([parts(s, off) + " OFF: nobody at the helm", false])
	return out


## "SHIELD OFF IN 9 s: nobody at the helm"; "" = nothing goes off. For every seat.
static func goes_off(s: Node) -> String:
	var next: Array = Autopilot.off_next(s) if CrewDrones.on(s) or no_command(s) else []
	if not next.is_empty() and no_command(s):
		var stay := staying(s)
		# The two that matter in a siege; the rows name the rest.
		var guns: int = next.filter(func(i): return Defs.MODULES[s.types[i]].has("weapon") and Defs.family(s.types[i]) != "pd").size()
		var bits := ["SHIELDS"] if next.any(func(i): return Defs.family(s.types[i]) == "shield") else []
		if guns > 0:
			bits.append("%d GUN%s" % [guns, "" if guns == 1 else "S"])
		if bits.is_empty():
			bits = [parts(s, next)]
		return "%s OFF IN %d s" % [" AND ".join(bits), ceili(Autopilot.off_in(s))] + (" · %s" % stay if stay != "" else "")
	return "" if next.is_empty() else "%s OFF IN %d s: nobody at the helm" % [parts(s, next), ceili(Autopilot.off_in(s))]


## In the seat, the cockpit's battery empty (vision 25 Dec).
static func dry(s: Node) -> String:
	return "NO ENERGY IN THE %s: turns slowly" % Clarity.brain_word(s) if Supply.helm_dry(s) else ""


## Back at the helm: why the ship is not as you left it; "" = it is (vision).
static func back(s: Node) -> String:
	var name := Autopilot.lost_name(s)
	name = name if name != "" else "your target"
	match Autopilot.why_changed(s):
		"target lost":
			return "LOCK LOST: %s destroyed" % name
		"target hidden":
			return "LOCK LOST: %s out of sight" % name
		"no energy":
			return "THE SHIP DRIFTED: the %s had no energy" % SeatSwap.place(s, "helm").to_lower()
	return ""


## Why a part stands still with people aboard, for every place that says so
## (vision, 25 Dec: one cause, one name): NO PILOT when somebody at the helm
## would turn it on, TOO FEW CREW when somebody flies and it is still too few.
static func short_of(s: Node, i: int) -> String:
	if no_command(s):
		return "NO COMMAND"
	if SeatFirst.why_dark(s, i) != "":
		return SeatFirst.why_dark(s, i)
	if SeatFirst.taken(s, i) != "":
		return SeatFirst.taken(s, i)
	if s.helm_manned:   # a lost bridge is the cause, as on the ship bar: no crew stands in for it
		return "TOO FEW CREW" if s.lost_brain() < 0 else "NO " + ShipInterior.module_label(s.types[s.lost_brain()])
	var at := [s.get_instance_id(), Engine.get_process_frames()]   # one plan a frame for all rows
	if _manned_at != at:
		_manned_at = at
		_manned = s.online_plan(true)
	return "NO PILOT" if _manned[i] == 1 else "TOO FEW CREW"


## An Outpost without its command deck: two guns run on from the gun control
## place, the rest goes off (galaxy's plan outpost-true-rooms; words: vision, 29
## Dec). No pilot and no crew would help, so nothing asks for them.
static func no_command(s: Node) -> bool:
	return s.no_command()


## "LOST" or, while a hand can mend it, "BROKEN".
static func command_state(s: Node) -> String:
	return "BROKEN" if range(s.types.size()).any(func(i): return s.types[i] in Defs.BRAINS and not s.part_gone(i)) else "LOST"


## The guns that run on without the command deck, read from the game's own plan.
static func staying_guns(s: Node) -> Array:
	var then: PackedByteArray = s.online_plan(false)
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and then[i] == 1 and Defs.MODULES[s.types[i]].has("weapon") and Defs.family(s.types[i]) != "pd")


## "one at GUN 1 and one at GUN 2 stay"; "GUN 2 stays" where that is all of a seat's guns; "" = none.
static func staying(s: Node) -> String:
	var n := {}
	var guns := staying_guns(s)
	for i: int in guns:
		n[s.seat_of[i]] = int(n.get(s.seat_of[i], 0)) + 1
	var seats := n.keys()
	seats.sort()
	var bits := []
	for seat: String in seats:
		var name: String = str(DesignLib.SEAT_NAMES.get(seat, "GUNS")).replace("GUNNER", "GUN")
		var all: int = range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon")).size()
		bits.append(name if n[seat] == all else "%s at %s" % [["none", "one", "two", "three"][mini(n[seat], 3)], name])
	if bits.is_empty():
		return ""
	return (bits[0] if bits.size() == 1 else ", ".join(bits.slice(0, -1)) + " and " + bits[-1]) + (" stays" if guns.size() == 1 else " stay")


## Beside a gun seat of an Outpost without its command deck, behind MAN GUN 1: its
## guns that are off fire for whoever sits down (Defs.SOLO_STATION_STAYS_ON, the
## rule of every ship); "" = all of them fire already.
static func fires_by_hand(s: Node, seat: String) -> String:
	if not no_command(s) or not Defs.SOLO_STATION_STAYS_ON or Autopilot.off_in(s) > 0.0:
		return ""   # until they go off the count at the top has it
	var guns: Array = range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
	if guns.all(func(i): return s.is_online(i)):
		return ""
	return ", it fires while you sit at it" if guns.size() == 1 else ", all %d guns fire while you sit there" % guns.size()


static var _manned_at := []
static var _manned := PackedByteArray()


## What would run with somebody at the helm and does not.
static func off_now(s: Node) -> Array:
	var then: PackedByteArray = s.online_plan(true)
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and not s.is_online(i) and then[i] == 1 \
		and not s.types[i] in Defs.BRAINS and not ShipSystems.disabled(s, i) and CrewDrones.worked(s, i))


## What goes off once the pilot who sits there now stands up.
static func off_then(s: Node) -> Array:
	var then: PackedByteArray = s.online_plan(false)
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and s.is_online(i) and then[i] != 1 \
		and not s.types[i] in Defs.BRAINS and CrewDrones.worked(s, i) and s.seat_of[i] != "helm")


## "SHIELD", "2 SHIELDS AND 1 POINT DEFENCE", "2 SHIELDS, 1 GUN AND 3 MORE".
## `price`: what a seat takes from others (SeatFirst; vision, 29 Dec): the dearest
## first, shields always named, and only small things are counted as MORE.
static func parts(s: Node, which: Array, price := false) -> String:
	var n := {}
	var cost := {}    # Command Points of each kind, and of its dearest part
	var one_of := {}
	for i: int in which:
		var f := Defs.family(s.types[i])
		var one: String = {"shield": "SHIELD", "pd": "POINT DEFENCE", "thruster": "THRUSTER", "medbay": "MEDBAY"}.get(f, ("PILOT GUN" if s.seat_of[i] == "helm" else "GUN") if Defs.MODULES[s.types[i]].has("weapon") else ShipInterior.part_name(s.types[i]))
		n[one] = int(n.get(one, 0)) + 1
		var c := int(Defs.MODULES[s.types[i]].get("cp", 0))
		cost[one] = int(cost.get(one, 0)) + c
		one_of[one] = maxi(int(one_of.get(one, 0)), c)
	var said := n.keys()
	said.sort_custom(func(a, b): return FIRST.find(a) > FIRST.find(b))   # what saves you first
	var named := KINDS
	if price:
		var safe := said.duplicate()   # the same price: what saves you first
		said.sort_custom(func(a, b): return [one_of[a], cost[a], -safe.find(a)] > [one_of[b], cost[b], -safe.find(b)])
		var must := said.filter(func(k): return said.find(k) < KINDS or k == "SHIELD" or one_of[k] >= BIG)
		named = must.size()
		said = must + said.filter(func(k): return not k in must)
	if said.size() == 1 and n[said[0]] == 1:
		return said[0]
	var bits: Array = said.slice(0, named).map(func(k): return "%d %s%s" % [n[k], k, "" if n[k] == 1 or k == "POINT DEFENCE" or k.ends_with("S") else "S"])
	var more := 0
	for k: String in said.slice(named):
		more += n[k]
	if more > 0:
		bits.append("%d MORE" % more)
	return bits[0] if bits.size() == 1 else ", ".join(bits.slice(0, -1)) + " AND " + bits[-1]
