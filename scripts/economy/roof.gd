class_name Roof
extends RefCounted
## What a team adds to its Outpost (plan: specs/outpost-additions-plan.md, passed
## by vision 25 Dec 2026). The parts are in the Outpost's design from the start,
## as planned parts nobody sees; buying one makes them grow on the roof, paid
## from the team's store like a print.
##
## THE RULE: an addition makes the base do more, it never makes the vault harder
## to open. No guns, no shields, no armour here (tools/outpost_guard.sh).
##
## Off unless Net.settings.outpost_additions or --outpost-additions. An Outpost
## without it has none of these parts at all.

const PLACES := 3                  # additions a team may have at a time
## name, line, price; mends = how many parts the dock mends at a time.
const ADDITIONS := {
	"mend": {"name": "Repair dock", "line": "Mends three parts at once, not one", "price": 450.0},
	"storage": {"name": "Storage", "line": "Two more storage rooms", "price": 130.0},
}
const MENDS := 3
## [addition, part, x, y, z, storage room]. On deck 1, clear of what the Outpost
## has there: the dock's arms over the front edge, the rooms at the back edge
## between its two corner lasers.
const PARTS := [
	["mend", "mender", -1, 1, -4, ""],
	["storage", "cargo", 2, 1, 4, "zra"], ["storage", "cargo", 3, 1, 4, "zra"],
	["storage", "cargo", 2, 1, 5, "zra"], ["storage", "cargo", 3, 1, 5, "zra"],
	["storage", "cargo", -3, 1, 4, "zrb"], ["storage", "cargo", -2, 1, 4, "zrb"],
	["storage", "cargo", -3, 1, 5, "zrb"], ["storage", "cargo", -2, 1, 5, "zrb"],
]

var econ: Node
var arena: Node
var _full := "--roof-full" in OS.get_cmdline_user_args()   # dev: everything stands from the start


func _init(the_econ: Node) -> void:
	econ = the_econ
	arena = econ.arena


static func switched_on() -> bool:
	return bool(Net.settings.get("outpost_additions", false)) or "--outpost-additions" in OS.get_cmdline_user_args()


## The Outpost's design with a roof to build on: design.roof = the addition each
## part belongs to, "" = the Outpost itself.
static func on(design: Dictionary) -> Dictionary:
	if not switched_on():
		return design
	var roof := []
	for c in design.cells:
		roof.append("")
	for p in PARTS:
		design.cells.append([p[1], p[2], p[3], p[4], p[5], "", 0, true])
		roof.append(p[0])
	design["roof"] = roof
	return design


static func has(b: Node) -> bool:
	return b.design.has("roof")


## Does this match have roofs? Read from the bases, so a player who joined knows.
static func here(the_arena: Node) -> bool:
	return the_arena.ships.values().any(func(s): return is_instance_valid(s) and has(s))


static func parts_of(b: Node, what: String) -> Array:
	return range(b.design.roof.size()).filter(func(i): return b.design.roof[i] == what)


## Nobody bought this part (every peer): not drawn, not mended, not counted.
static func planned(b: Node, i: int) -> bool:
	return has(b) and b.design.roof[i] != "" and b.ghost[i] == 1 and not b.part_gone(i)


static func hidden(b: Node, i: int) -> bool:
	return b.design.roof[i] != "" and not b.design.roof[i] in b.get_meta("roof_own", [])


## How many parts this base's dock mends at a time.
static func mends(b: Node) -> int:
	return MENDS if has(b) and b.count_alive("mender") > 0 else 1


## Host: additions bought and not shot away completely.
func own(b: Node) -> Array:
	var j: Dictionary = b.get_meta("roof", {})
	return j.get("own", []).filter(func(w): return parts_of(b, w).any(func(i): return i in j.todo or not b.ghost[i]))


## Host: why this cannot be bought now, "" = it can.
func refusal(b: Node, what: String) -> String:
	if b == null or not b.alive or not has(b) or not ADDITIONS.has(what):
		return "not here"
	var mine := own(b)
	if what in mine:
		return "it stands already"
	if mine.size() >= PLACES:
		return "all %d places are used" % PLACES
	return ""


func buy(b: Node, what: String) -> bool:
	if refusal(b, what) != "":
		return false
	var parts := parts_of(b, what)
	var j: Dictionary = b.get_meta("roof", {"own": [], "todo": [], "work": 0.0, "costs": {}})
	for i in parts:
		j.costs[i] = float(ADDITIONS[what].price) / parts.size()
		j.todo.append(i)
	if not what in j.own:
		j.own.append(what)
	b.set_meta("roof", j)
	b.set_meta("roof_own", j.own.duplicate())
	econ._count(b.team, "additions", 1.0)
	arena.log_event("addition", {"team": b.team, "what": what})
	return true


## Host: one part after the other, each paid when it is done, at a print's pace.
func step(delta: float) -> void:
	if _full:
		_full = false
		for b in arena.ships.values().filter(func(v): return has(v)):
			for what in ADDITIONS:
				if buy(b, what):
					for i in parts_of(b, what):
						b.set_module_hp.rpc(i, b.max_hp[i])
			b.get_meta("roof").todo = []
			print("ROOF full: ", own(b))
	for id in arena.ships.keys():
		var b = arena.ships[id]
		if not b.alive or not b.has_meta("roof"):
			continue
		var j: Dictionary = b.get_meta("roof")
		if j.todo.is_empty():
			continue
		j.work += EconDefs.print_rate() * delta
		while not j.todo.is_empty() and j.work >= j.costs[j.todo[0]]:
			var i: int = j.todo[0]
			var cost := FieldPost.cost_of(j.costs[i])
			if not econ.team_can_pay(b.team, cost):
				j.work = j.costs[i]
				break
			econ.team_pay(b.team, cost)
			j.work -= j.costs[i]
			j.todo.erase(i)
			b.set_module_hp.rpc(i, b.max_hp[i])
			var what: String = b.design.roof[i]
			if not j.todo.any(func(k): return b.design.roof[k] == what):
				econ._tell_team(b.team, "%s ready at your Outpost: %s" % [str(ADDITIONS[what].name).to_upper(), str(ADDITIONS[what].line).to_lower()])
		if j.todo.is_empty():
			j.work = 0.0


## Additions still growing: name -> seconds until it stands (while it can be paid).
static func _left(b: Node) -> Dictionary:
	var out := {}
	var j: Dictionary = b.get_meta("roof", {})
	var sum := -float(j.get("work", 0.0))
	for i in j.get("todo", []):
		sum += j.costs[i]
		out[b.design.roof[i]] = ceili(sum / EconDefs.print_rate())
	return out


## For everybody: base id -> {own, todo: what still grows}.
func snapshot() -> Dictionary:
	var out := {}
	for id in arena.ships:
		var b = arena.ships[id]
		if b.alive and has(b):
			out[id] = {"own": own(b), "todo": _left(b)}
	return out


## Clients: what the snapshot says; repaints what was bought or lost.
static func receive(ships: Dictionary, snap: Dictionary) -> void:
	for id in snap.get("roofs", {}):
		var b = ships.get(id)
		if b == null or not is_instance_valid(b) or not has(b):
			continue
		var mine: Array = snap.roofs[id].own
		if b.get_meta("roof_seen", []) == mine:
			continue
		b.set_meta("roof_seen", mine.duplicate())
		b.set_meta("roof_own", mine.duplicate())
		for i in b._mats.size():
			if b.design.roof[i] != "":
				b._paint(i)
