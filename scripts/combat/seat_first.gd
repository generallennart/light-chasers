class_name SeatFirst
extends RefCounted
## A gun a PERSON sits at fires before the pilot's guns, point defence and pods, also
## with a pilot flying. The shields pay for it only when P stands on GUNS FIRST
## (vision, 29 Dec; weapons measured a Beacon without its bridge). A gun the shields
## leave nothing for stays dark and says so before you sit down. What stands last in
## P's order is given up first (CombatShip.control_plan). `--no-seat-first`: as before.
## The pilot's own guns, crewmates' guns, shields and pods wait their turn.

static var on := not "--no-seat-first" in OS.get_cmdline_user_args()


## The parts that come first: guns with a person at them, whoever sat down first first.
static func hands(s: Node) -> Array:
	if not on:
		return []
	var sat: Array = Array(s.manned_seats) + s.get_meta("dev_people", [])   # the bench's bots play people
	var out := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("cp") and s.cp_group(s.types[i]) == "guns" \
		and s.seat_of[i] != "helm" and s.seat_of[i] in sat)
	out.sort_custom(func(a, b): return [sat.find(s.seat_of[a]), a] < [sat.find(s.seat_of[b]), b])
	return out


## What the seats people sit at cost right now: {guns: [seats that would be dark
## without this rule], off: [parts that stand still for them]}. Every peer.
static func toll(s: Node) -> Dictionary:
	var mine := hands(s)
	if mine.is_empty():
		return {"guns": [], "off": []}
	var now: Dictionary = _plan(s)
	on = false
	var plain: Dictionary = _plan(s)
	on = true
	var guns := []
	for i in mine:
		if plain.has(i) and not s.seat_of[i] in guns:
			guns.append(s.seat_of[i])
	return {"guns": guns, "off": now.keys().filter(func(i): return not plain.has(i) and CrewDrones.worked(s, i))}


## The parts that go off when somebody sits down at `seat`.
static func price(s: Node, seat: String) -> Array:
	if not on or seat == "helm" or s.get_meta("dev_people", []).has(seat):
		return []
	var was: PackedStringArray = s.manned_seats
	var without := PackedStringArray(Array(was).filter(func(q): return q != seat))
	s.manned_seats = without
	var before: Dictionary = _plan(s)
	s.manned_seats = was if seat in was else without + PackedStringArray([seat])
	var mine := hands(s)
	var paid := mine.any(func(i): return s.seat_of[i] == seat)
	var after: Dictionary = _plan(s)
	s.manned_seats = was
	# (Several who sit down at once: another person's gun is never the price.)
	var off: Array = after.keys().filter(func(i): return not before.has(i) and not i in mine and CrewDrones.worked(s, i)) if paid else []
	off.sort()
	return off


## {part that is off: true}. The bars and rows ask every frame: worked out once for
## the same parts, people and choice (as CombatShip._ctl_key). Read only.
static func _plan(s: Node) -> Dictionary:
	var key := _key(s)
	if not _plans.has(key):
		if _plans.size() > 60:
			_plans.clear()
		_plans[key] = s.control_plan(s.cp_mode, key[2])[1]
	return _plans[key]

static var _plans := {}


static func _key(s: Node) -> Array:
	var helm: bool = s.helm_manned or s.helm_empty_for < Defs.CP_HOLD_SECONDS
	return [s.get_instance_id(), on, helm, s.cp_mode, s.alive_sig(), s.crew_aboard, s.manned_seats, s.types.size(), CrewDrones.points(s), s.hand_seats,
		CrewDrones.on(s), s.get_meta("dev_people", []), s.house_drones.values().filter(func(d): return d.kind == "watch").size()]


## Would the guns at `seat` stay dark with somebody there? With nobody at the helm
## they always run.
static func dark(s: Node, seat: String) -> bool:
	if not on or not s.helm_manned or not seat.begins_with("gun"):
		return false
	var was: PackedStringArray = s.manned_seats
	if not seat in was:
		s.manned_seats = was + PackedStringArray([seat])
	var mine := hands(s).filter(func(i): return s.seat_of[i] == seat)
	var off: Dictionary = _plan(s)
	s.manned_seats = was
	return not mine.is_empty() and mine.all(func(i): return off.has(i))


const WAY_OUT := ", the pilot's P changes it"

## The row at a gun: "{man}: MAN GUN 3 · switches off 2 PILOT GUNS", amber where it
## would not fire: "{man}: MAN GUN 3 · stays off: SHIELDS FIRST, ..." (F still seats you).
static func row(s: Node, seat: String) -> String:
	var man := "MAN " + SeatSwap.place(s, seat)
	if dark(s, seat):
		return "{man}: " + man + DARK + StaysOn.name_of(s) + WAY_OUT
	var hand := HelmLines.fires_by_hand(s, seat)   # no command room: that line says it all
	var off := price(s, seat) if hand == "" else []
	return "{man}: " + man + hand + ("" if off.is_empty() else " · switches off " + HelmLines.parts(s, off, true))

const DARK := " · stays off: "
## At the seat itself (vision, 29 Dec: "GUNS OFF: BALANCED" told nobody anything who had
## never pressed P). True on every order that leaves a gun dark: on GUNS FIRST none is.
const OFF_BY := "OFF · "   # on the gun's tile: "GUN 3  BALANCED" read like a state of the gun (vision, 29 Dec)
const HELPS := " · the pilot's P puts guns first"


## The rooms aboard leave a part that pays for a seat to the news: its own crew hears one
## winding down in every seat. A boarder has only the machine beside them that goes dark.
static func says_off(s: Node, i: int) -> bool:
	return on and _crew_of == s.ship_id and i in toll(s).off


## Why a gun with a person at it stands still: P's choice keeps the shields. "" = not that.
static func why_dark(s: Node, i: int) -> String:
	return StaysOn.name_of(s) if on and s.helm_manned and s.seat_of[i] in s.manned_seats and s.seat_of[i] != "helm" and i in hands(s) and _plan(s).has(i) else ""


## Why part i stands still, if it does only for a gun somebody sits at: "GUN 1
## FIRST", for several seats "MANNED GUNS FIRST" (QA: a pilot who missed the news read
## NO COMMAND DECK, and P would have given the guns back). "" = not that.
static func taken(s: Node, i: int) -> String:
	if not on or s.manned_seats.is_empty():
		return ""
	var key := _key(s)
	if key != _toll_key:
		_toll_key = key
		_toll = toll(s)
	if not i in _toll.off:
		return ""
	return (SeatSwap.place(s, _toll.guns[0]) if _toll.guns.size() == 1 else "MANNED GUNS") + TAKEN

const TAKEN := " FIRST"

## Is that word one of why_dark or taken?
static func is_reason(word: String) -> bool:
	return word.ends_with(TAKEN) or StaysOn.WHAT.has(word.trim_prefix(OFF_BY))

static var _toll_key := []
static var _toll := {}


## Shields that P's choice `mode` leaves on, with everybody where they sit now.
static func shields_on(s: Node, mode: int) -> int:
	var was: int = s.cp_mode
	s.cp_mode = mode
	var off: Dictionary = _plan(s)
	s.cp_mode = was
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and Defs.family(s.types[i]) == "shield" and Defs.MODULES[s.types[i]].has("cp") and not off.has(i)).size()


## The seats come before what P put first: BOARDING gives up pods for them. Else
## P's own words are true as they are (StaysOn).
static func choice(s: Node) -> String:
	if Defs.CP_MODES[clampi(s.cp_mode, 0, Defs.CP_MODES.size() - 1)].order[0] != "pod" or not toll(s).off.any(func(i): return s.types[i] == "pod"):
		return ""
	return StaysOn.name_of(s) + ", after the guns people sit at"


var _of := 0            # the ship last looked at
var _sat := PackedStringArray()
var _mode := -1
var _sig := []
var _paid := false
var gone_dark: Array = []       # what went off just now because somebody sat down: heard aboard, once (SelfSound.wind_down)
static var _crew_of := 0   # the ship of ours we are aboard

## Every peer, for whoever is aboard s: the line when a seat begins to take from
## others. Who pressed P has P's answer instead. "" = nothing new.
func news(s: Node, seat: String) -> String:
	gone_dark = []
	_crew_of = s.ship_id if s != null else 0
	if not on or s == null or not s.alive:
		_of = 0
		return ""
	var sig := [s.manned_seats, s.cp_mode, s.alive_sig(), s.crew_aboard, s.helm_manned]
	if _of == s.ship_id and sig == _sig:
		return ""
	var t := toll(s)
	var line := ""
	if _of == s.ship_id:
		for q: String in s.manned_seats:
			if line == "" and not q in _sat:
				gone_dark = price(s, q)
				line = _line(s, [q], gone_dark)
		if line == "" and not _paid and not (_mode != s.cp_mode and seat == "helm"):   # the bridge went, or P chose: the guns stay, others pay
			line = _line(s, t.guns, t.off)
	_of = s.ship_id
	_sat = s.manned_seats.duplicate()
	_mode = s.cp_mode
	_sig = sig.duplicate(true)
	_paid = not t.off.is_empty()
	return line


static func _line(s: Node, guns: Array, off: Array) -> String:
	if guns.is_empty() or off.is_empty():
		return ""
	return "%s ON · %s OFF to pay for it" % [" AND ".join(guns.map(func(q): return SeatSwap.place(s, q))), HelmLines.parts(s, off, true)]
