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
## Net.settings.outpost_additions = false or --off=outpost_additions switches them off. An Outpost
## without them has none of these parts at all.

const PLACES := 3                  # additions a team may have at a time
## name, line, price. The Lookout is thin on purpose: the first shuttle can shoot it
## off, and then the team is told nothing (vision, 28 Dec, outpost-first-addition-plan.md).
const ADDITIONS := {
	"lookout": {"name": "Lookout", "line": "Tells you of raiders the moment they\ncome through a gate: how many,\nand which gate", "price": 350.0},
	"storage": {"name": "Storage", "line": "Two more storage rooms", "price": 130.0},
}
const LOOK_EVERY := 0.5      # s between two looks
const LOOK_COUNTS := 3.0     # s it goes on counting after the first raider came in
const RAID_OVER := 60.0      # s without any of them in the system: the next one is a new raid
const AT_GATE := 5000.0      # m from a gate that still count as coming through it
## [addition, part, x, y, z, storage room]. On deck 1, clear of what the Outpost
## has there: the Lookout at the front edge, the rooms at the back edge
## between its two corner lasers.
const PARTS := [
	["lookout", "lookout", 4, 1, -4, ""],
	["storage", "cargo", 2, 1, 4, "zra"], ["storage", "cargo", 3, 1, 4, "zra"],
	["storage", "cargo", 2, 1, 5, "zra"], ["storage", "cargo", 3, 1, 5, "zra"],
	["storage", "cargo", -2, 1, 4, "zrb"], ["storage", "cargo", -1, 1, 4, "zrb"],
	["storage", "cargo", -2, 1, 5, "zrb"], ["storage", "cargo", -1, 1, 5, "zrb"],
]

var econ: Node
var arena: Node
## Dev: --roof-full = everything stands from the start, --roof-full=lookout only that.
var _full: bool = Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--roof-full"))


func _init(the_econ: Node) -> void:
	econ = the_econ
	arena = econ.arena


static func switched_on() -> bool:
	return bool(Net.settings.get("outpost_additions", true))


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
	Outpost.lay_ways(design)   # new rooms, new doors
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
				if "--roof-full" in OS.get_cmdline_user_args() or "--roof-full=" + what in OS.get_cmdline_user_args():
					buy(b, what)
					for i in parts_of(b, what):
						b.set_module_hp.rpc(i, b.max_hp[i])
			b.get_meta("roof", {}).todo = []
			print("ROOF full: ", own(b))
	_look(delta)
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
				econ._tell_team(b.team, "%s ready at your Outpost: %s" % [str(ADDITIONS[what].name).to_upper(), str(ADDITIONS[what].line).replace("\n", " ").to_lower()])
		if j.todo.is_empty():
			j.work = 0.0


var _look_t := 0.0
var _raids := {}   # base id -> {known: ids seen in the system, first, last, came: ids, gate, told}


## Host: the Lookout. Its team hears once a raid how many ships of another team came
## into the home system, and through which gate. No types, no team, no mark. Not told:
## pirates and traders, who is cloaked, who sits in dust or cloud that hides from every
## sensor (when it comes out it counts), and who was there before the Lookout stood.
func _look(delta: float) -> void:
	_look_t += delta
	if _look_t < LOOK_EVERY:
		return
	_look_t = 0.0
	var now: float = econ.time
	for id in arena.ships:
		var b = arena.ships[id]
		if not b.alive or not has(b):
			continue
		if b.count_alive("lookout") <= 0:
			_raids.erase(id)
			continue
		var here := raiders(b)
		if not _raids.has(id):
			_raids[id] = {"known": here, "first": -1.0, "last": now, "came": [], "gate": "", "told": not here.is_empty(), "words": "", "hits": 0}
		var w: Dictionary = _raids[id]
		if here.is_empty():
			if now - w.last > RAID_OVER:
				w.merge({"known": [], "first": -1.0, "came": [], "gate": "", "told": false}, true)
		else:
			w.last = now
		for e in here:
			if e in w.known:
				continue
			w.known.append(e)
			if w.told:
				continue
			w.came.append(e)
			if w.first < 0.0:
				w.first = now
				w.gate = _gate(b, arena.ships[e])
		# Old news by now: the first shot says more, or they are gone (HUD, 28 Dec).
		if w.words != "" and (here.is_empty() or int(b.get_meta("foe_hit_n", 0)) != w.hits):
			econ.drop_notice(b.team, w.words)
			w.words = ""
		if w.first >= 0.0 and not w.told and now - w.first >= LOOK_COUNTS:
			w.told = true
			w.words = raid_words(w.came.size(), w.gate)
			w.hits = int(b.get_meta("foe_hit_n", 0))
			econ._tell_team(b.team, w.words)
			arena.news_to(b.team, "gate_seen")   # softer than the first shot at the Outpost, and no dip of the gunfire
			arena.log_event("lookout", {"team": b.team, "ships": w.came.size(), "gate": w.gate})


## Ids of other teams' ships that this base's Lookout can see in its system.
func raiders(b: Node) -> Array:
	var g = arena.galaxy
	var out := []
	for e in arena.ships.values():
		if not e.alive or e.stowed or e.team == b.team or e.team < 0 or e.team > 3 or econ.is_base(e) or arena.team_out(e.team) \
				or g.ship_system(e) != g.ship_system(b) or Cloak.hides(e, b.team):
			continue
		if g.phenomena != null and g.phenomena.sight_limit(e.global_position, g.ship_system(e)) < INF:
			continue
		out.append(e.ship_id)
	return out


## The name of the system whose gate this ship came through, "" = by no gate.
func _gate(b: Node, e: Node) -> String:
	var g = arena.galaxy
	var near: Array = g.nearest_jump(e.global_position, g.ship_system(b))
	return str(g.system(near[0]).name) if int(near[0]) >= 0 and float(near[1]) < AT_GATE else ""


const RAIDERS := "RAIDERS AT HOME: "
static func raid_words(n: int, gate: String) -> String:
	return RAIDERS + ("1 ship" if n == 1 else "%d ships" % n) + ("" if gate == "" else " at the %s gate" % gate)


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
