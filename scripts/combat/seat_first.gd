class_name SeatFirst
extends RefCounted
## A gun a PERSON sits at always fires, also with a pilot flying (vision, 29 Dec).
## It is first in line for the Command Points; what stands last in P's order is
## given up for it (CombatShip.control_plan). OFF until weapons has measured a giant
## whose bridge is broken: `--seat-first` turns it on, with its words.
## The pilot's own guns, crewmates' guns, shields and pods wait their turn as before.

static var on := "--seat-first" in OS.get_cmdline_user_args()


## The parts that come first: guns with a person at them.
static func hands(s: Node) -> Array:
	if not on:
		return []
	var sat: Array = Array(s.manned_seats) + s.get_meta("dev_people", [])   # the bench's bots play people
	return range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("cp") and s.cp_group(s.types[i]) == "guns" \
		and s.seat_of[i] != "helm" and s.seat_of[i] in sat)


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
	s.manned_seats = without + PackedStringArray([seat])
	var paid := hands(s).any(func(i): return s.seat_of[i] == seat)
	var after: Dictionary = _plan(s)
	s.manned_seats = was
	var off: Array = after.keys().filter(func(i): return not before.has(i) and CrewDrones.worked(s, i)) if paid else []
	off.sort()
	return off


static func _plan(s: Node) -> Dictionary:
	return s.control_plan(s.cp_mode, s.helm_manned or s.helm_empty_for < Defs.CP_HOLD_SECONDS)[1]


## The row at a gun: "MAN GUN 3 · switches off 2 SHIELDS", "" = nothing.
static func row(s: Node, seat: String) -> String:
	var off := price(s, seat)
	return "" if off.is_empty() else " · switches off " + HelmLines.parts(s, off, true)


## The rooms aboard leave a part that pays for a seat to the news: its own crew hears one
## winding down in every seat. A boarder has only the machine beside them that goes dark.
static func says_off(s: Node, i: int) -> bool:
	return on and _crew_of == s.ship_id and i in toll(s).off


## P's choice, said only while a seat really takes from it.
static func choice(s: Node) -> String:
	return "" if toll(s).off.is_empty() else "%s, after the guns people sit at" % Defs.CP_MODES[clampi(s.cp_mode, 0, Defs.CP_MODES.size() - 1)].name


var _of := 0            # the ship last looked at
var _sat := PackedStringArray()
var _mode := -1
var _sig := []
var _paid := false
var dark: Array = []       # what went off just now because somebody sat down: heard aboard, once (SelfSound.wind_down)
static var _crew_of := 0   # the ship of ours we are aboard

## Every peer, for whoever is aboard s: the line when a seat begins to take from
## others, and the pilot's when P's choice changes. "" = nothing new.
func news(s: Node, seat: String) -> String:
	dark = []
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
				dark = price(s, q)
				line = _line(s, [q], dark)
		if line == "" and _mode != s.cp_mode and seat == "helm":
			line = choice(s)
		if line == "" and not _paid:   # the bridge went, or P chose: the guns stay, others pay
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
