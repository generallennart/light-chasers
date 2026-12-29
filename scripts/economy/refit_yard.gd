class_name RefitYard
extends RefCounted
## The yard's side of a changed drawing for a docked ship (plan and vision's
## answers: specs/refit-at-dock-plan.md): what it costs, whose turn it is, where
## the goods and the people of a room go that is taken off. The change of the
## ship itself is Refit.swap.
##
## A change is a print like any other, with "refit": the ship's number. Until
## its turn comes, and until the store can pay for what stands in the place of
## the rooms that go, the ship stays as it is. Then all old rooms go at once and
## the new ones stand there as planned parts, paid and built one after the other.
## Nothing comes back for what goes (G: no refund).

const Interior := preload("res://scripts/interior/interior.gd")
const MIN_TIME := 5.0        # s, the quickest change
const SMALL := 200.0         # value (10 s of the yard): goes next, before ships that wait
const PLAIN := ["hull", "armor", "spikes"]
const STATIONS := ["medbay", "medbay_s"]


## The drawing as it would fly: [design, number of parts somebody drew]. What the
## yard fits by itself (the jump drive) costs nothing, as in a print.
static func drawing(econ: Node, d: Dictionary) -> Array:
	var out := DesignLib.normalize(DesignLib.flying(d))
	var drawn: int = out.cells.size()
	if econ.arena.get("galaxy") != null:
		out = DesignLib.normalize(MatchRules.with_jump_drive(out))
	return [out, drawn]


## {goes: [part of the ship], comes: [part of the drawing], moved, doors}. The same kind
## of part on the same cells stays, whichever way it looks (as Refit.places). moved =
## {part: where it comes again}: taken off and set up elsewhere, for the yard's
## time only (vision, 29 Dec). They stand in goes and comes as well.
static func diff(s: Node, d: Dictionary) -> Dictionary:
	var kept := {}
	var comes := []
	for j in d.cells.size():
		var c: Array = d.cells[j]
		var at := Vector3i(c[1], c[2], c[3])
		var i: int = s.cell_owner.get(at, -1)
		if i >= 0 and s.cells[i] == at and s.types[i] == c[0] and s.sizes[i] == DesignLib.footprint(c[0], c[6]):
			kept[i] = j
		else:
			comes.append(j)
	var goes := range(s.types.size()).filter(func(i): return not kept.has(i))
	var moved := {}
	var free := {}
	for j in comes:
		free.get_or_add(d.cells[j][0], []).append(j)
	for i in goes:   # what is broken or gone is made new, and paid
		if s.hp[i] > 0.0 and not free.get(s.types[i], []).is_empty():
			moved[i] = free[s.types[i]].pop_front()
	var had: Array = Doorways.of_design(s.design)
	return {"goes": goes, "comes": comes, "kept": kept, "moved": moved,
		"doors": Doorways.of_design(d).filter(func(k): return not k in had).size()}


## What the change costs and how long the yard is at it: {cost, value, time,
## goes, words, order, costs, class = what it will be, becomes = the class if it is
## another one than now, else "", crew, keeps = how many of the ship's `of` parts
## stay where they are; `moved` ones only cost the yard's time), parts = of the drawing}. Readable on every peer (the builder's button).
static func quote(econ: Node, s: Node, design: Dictionary) -> Dictionary:
	var made := drawing(econ, design)
	var d: Dictionary = made[0]
	var x := diff(s, d)
	# As a print: what it flies by, then air before guns.
	var order: Array = EconDefs.print_order(d)[0].filter(func(j): return j >= 0 and j in x.comes)
	order.append_array(x.comes.filter(func(j): return not j in order))
	for n in x.doors:
		order.push_front(-1 - n)
	var costs: Array = order.map(func(j): return EconDefs.part_cost("door") if j < 0 else ({} if j >= made[1] else econ._part_cost_full(d.cells[j][0])))
	var cls := DesignLib.class_of(d.cells)
	var more := 1.0 + float(EconDefs.knob("refit_class_more", 0.0))   # off (vision, 29 Dec): a share on top for growing into a bigger class
	if more > 1.0 and bigger(cls, str(s.design.get("class", ""))):
		costs = costs.map(func(c): return _times(c, more))
	var works: Array = costs.map(func(c): return EconDefs.value_of(c))   # what the yard has to do, paid or not
	for k in order.size():
		if order[k] in x.moved.values():
			costs[k] = {}
	var cost := {}
	for c in costs:
		EconDefs.add_to(cost, c)
	var value := 0.0
	for w in works:
		value += w
	var gone: Array = x.goes.filter(func(i): return not x.moved.has(i))
	return {"class": cls, "keeps": x.kept.size(), "moved": x.moved, "works": works, "gone": gone, "of": s.types.size(), "parts": d.cells.size(), "becomes": cls if cls != str(s.design.get("class", "")) else "", "crew": CrewNeed.of(d.cells).n, "design": d, "goes": x.goes, "kept": x.kept, "order": order, "costs": costs, "cost": cost, "value": value,
		"time": maxf(MIN_TIME, EconDefs.print_time(value)) if not order.is_empty() else 0.0, "words": " ".join([goes_words(s, gone), moved_words(s, x.moved.keys())]).strip_edges(),
		"same": x.goes.is_empty() and order.is_empty()}


static func _times(c: Dictionary, n: float) -> Dictionary:
	var out := {}
	EconDefs.add_to(out, c, n)
	return out


static func bigger(a: String, than: String) -> bool:
	var names: Array = DesignLib.CLASSES.map(func(k): return k[0]) + [DesignLib.CLASS_BELOW]   # biggest first
	return a in names and than in names and names.find(a) < names.find(than)


## "Goes: Medbay, 2 Cannons. Nothing back for it." Hull is only named if nothing else goes;
## more kinds of rooms than `most` are counted.
static func goes_words(s: Node, goes: Array, most := 99) -> String:
	var n := {}
	var plain := 0
	for i in goes:
		if Defs.family(s.types[i]) in PLAIN:
			plain += 1
		else:
			var w := Clarity.part_name(s.types[i])
			n[w] = int(n.get(w, 0)) + 1
	# Storage is drawn as one room and taken off by the cell.
	var cells: int = goes.filter(func(i): return s.types[i] == "cargo").size()
	var all: int = Array(s.types).count("cargo")
	if cells > 0 and all > 1:
		var w := Clarity.part_name("cargo")
		n[w] -= cells
		if n[w] == 0:
			n.erase(w)
		n["%d of %d %s cells" % [cells, all, w]] = 1
	if n.is_empty():
		return "" if plain == 0 else "Goes: %d hull block%s. Nothing back for %s." % [plain, "" if plain == 1 else "s", "it" if plain == 1 else "them"]
	var list: Array = n.keys().map(func(w): return w if n[w] == 1 else "%d x %s" % [n[w], w])
	if list.size() > most + 1:
		list = list.slice(0, most) + ["%d more kinds" % (list.size() - most)]
	return "Goes: %s. Nothing back for %s." % [", ".join(list), "it" if goes.size() == 1 else "them"]


## "Moved: Cheap cannon, yard's time only." Hull is not named.
static func moved_words(s: Node, moved: Array, most := 99) -> String:
	var n := {}
	for i in moved:
		if not Defs.family(s.types[i]) in PLAIN:
			var w := Clarity.part_name(s.types[i])
			n[w] = int(n.get(w, 0)) + 1
	if n.is_empty():
		return ""
	var list: Array = n.keys().map(func(w): return w if n[w] == 1 else "%d x %s" % [n[w], w])
	if list.size() > most + 1:
		list = list.slice(0, most) + ["%d more kinds" % (list.size() - most)]
	return "Moved: %s, yard's time only." % ", ".join(list)


## Why this ship cannot be changed at all right now, "" = it can.
static func refusal(econ: Node, peer: int, s: Node, q: Dictionary) -> String:
	var c: Dictionary = econ.arena.crew.get(peer, {})
	if s == null or not s.alive or c.is_empty() or s.team != c.team or int(c.get("ship", 0)) != s.ship_id or c.get("seat", "") != "helm":
		return "Only the pilot in the cockpit can change this ship."
	var b: Node = econ.docked_base(s)
	if b == null or FieldPost.is_post(b) or b.count_alive("yard") == 0:
		return "Dock at a base of yours with a working yard first."
	if Respawn.fighting(econ.arena, s) or Respawn.fighting(econ.arena, b):
		return "Not in a fight."
	if job_of(econ, s.ship_id) != null:
		return "The yard is changing this ship already."
	if q.same:
		return "This is the ship as it is: nothing to change."
	if econ.base_design(q.design):
		return econ.NO_BASES
	if core_goes(econ, s, q.goes):
		return "The Core lies in a room that goes. Bring it to the vault first."
	return ""


static func core_goes(econ: Node, s: Node, goes: Array) -> bool:
	var m = econ.arena.get("match_rules")
	return m != null and m.has_method("carried_core") and m.carried_core(s.ship_id) >= 0 \
		and goes.any(func(i): return Defs.family(s.types[i]) == "cargo")


static func job_of(econ: Node, ship_id: int):
	for j in econ.prints:
		if int(j.get("refit", 0)) == ship_id:
			return j
	return null


## The yard builds on this ship: the dock leaves the planned parts to it.
static func at_work(econ: Node, ship_id: int) -> bool:
	var j = job_of(econ, ship_id)
	return j != null and j.swapped


## The yard is building on this ship right now. Readable on every peer.
static func in_yard(s: Node) -> bool:
	if Economy.current == null or Economy.current.view == null:
		return false
	for j in Economy.current.view.snap.get("jobs", []):
		if j.size() > 13 and not j[13].is_empty() and j[6] and int(j[13][0]) == s.ship_id:
			return true
	return false


## A room that never stood and is not whole yet, on a ship in the yard: it is
## being built, not broken. No smoke, no red, no sign (vision, 29 Dec).
static func unmade(s: Node, i: int) -> bool:
	return s.ghost[i] == 1 and not s.part_gone(i) or s.raising.has(i) and in_yard(s)


## How much faster a hand builds a room of the new drawing in the yard than it mends
## (vision, 29 Dec: worth choosing, one person 95 to 100 s where the yard alone takes
## 145, three 70 to 75). First for one person, then for each of several. QA with a real
## walk: 1.0 gave 119 and 94 s, 2.5 gave 113 and 66. In a fight it only mends.
const HAND := [4.0, 2.1]
## No change is done sooner than this share of the yard's own time, however fast the
## hands (an Engi mends for two): one person, more than one. Ahead of it a hand is slow.
const SOONEST := [0.5, 0.42]
const AHEAD := 0.1

## Host: for `peer` who builds part i of s now.
static func hand(s: Node, i: int, peer: int) -> float:
	if s.battle_left > 0.0 or not (s.ghost[i] == 1 and not s.part_gone(i) or s.raising.has(i)):
		return 1.0
	var j = job_of(Economy.current, s.ship_id) if Economy.current != null else null
	if j == null or not j.swapped or j.total <= 0.0:
		return 1.0
	j.hands[peer] = true
	var n := 0 if j.hands.size() == 1 else 1
	return AHEAD if j.done > 0.08 + 0.92 * j.clock / (j.total * SOONEST[n]) else HAND[n]


## The share of a change that stands, by whoever.
static func _done(j: Dictionary, s: Node) -> float:
	var n: float = j.paid + clampf(j.work, 0.0, j.works[j.next] if j.next < j.works.size() else 0.0)
	for k in range(j.next, j.order.size()):
		var i: int = j.order[k]
		if i >= 0:
			n += j.works[k] * clampf(s.hp[i] / s.max_hp[i], 0.0, 1.0)
	return n / maxf(j.value, 0.01)


## Host: "" = it is in the queue, else why not.
## all = the ship stays whole until everything lies there; renamed = the drawing is a
## whole one from the list, and the ship takes its name (vision, 29 Dec).
static func order(econ: Node, peer: int, ship_id: int, design: Dictionary, all := false, renamed := false) -> String:
	var s = econ.arena.ships.get(ship_id)
	if s == null:
		return "That ship is gone."
	var q := quote(econ, s, design)
	var why := refusal(econ, peer, s, q)
	if why != "":
		return why
	if not renamed or str(design.get("name", "")) == "":
		q.design.name = s.design.name   # a changed ship keeps its name; a saved drawing has its own
	var j := {"refit": ship_id, "all": all, "works": q.works, "moves": q.moved.values(), "back": {}, "stood": {}, "mates": {}, "swapped": false, "clock": 0.0, "done": 0.0, "hands": {}, "wait": "", "team": s.team, "yard": econ.docked_base(s).ship_id, "design": s.design_name,
		"data": q.design, "peer": peer, "free": false, "order": q.order, "costs": q.costs, "core": q.order.size() + 1, "next": 0,
		"work": 0.0, "paid": 0.0, "value": q.value, "launch": false, "left": q.time, "total": q.time, "started": false, "fuel": 0.0, "short": "", "aside": {}, "held": {}}
	var at: int = econ.prints.size()
	if q.value <= SMALL:
		at = 0
		for k in econ.prints.size():
			var o: Dictionary = econ.prints[k]
			if o.team == s.team and (o.free or o.started or o.has("refit") and o.value <= SMALL):
				at = k + 1
	econ.prints.insert(at, j)
	var who := str(Net.players.get(peer, Net.NAMELESS))
	for p in aboard(econ.arena, ship_id):
		if p != peer:
			econ._tell(p, "%s ordered a change to this ship. It stays as it is until the yard begins." % who)
	return ""


static func aboard(arena: Node, ship_id: int) -> Array:
	return arena.crew.keys().filter(func(p): return int(arena.crew[p].get("ship", 0)) == ship_id or int(arena.crew[p].get("walk", 0)) == ship_id)


## Host, the change whose turn it is. true = the yard is busy with it; false = it
## waits (or is over) and the yard may take the next.
static func step(econ: Node, j: Dictionary, yard: Node, delta: float) -> bool:
	var s = econ.arena.ships.get(j.refit)
	if s == null or not s.alive or s.team != j.team:
		give_back(econ, j, yard)
		_held_back(econ, j, null, yard)
		econ.prints.erase(j)
		return false
	j.wait = ""
	j.short = ""
	if econ.docked_base(s) != yard:
		if j.swapped:   # planned parts are left: any dock builds them, as with a ship launched early
			_held_back(econ, j, null, yard)
			econ.prints.erase(j)
			econ._tell(j.peer, "%s left the yard: the dock builds the rest when you come back." % j.design)
		else:
			give_back(econ, j, yard)   # the team can use it meanwhile
			j.wait = "waits until the ship is docked"
		return false
	if Respawn.fighting(econ.arena, s) or Respawn.fighting(econ.arena, yard):
		j.wait = "waits for the fight to end"
		return false
	if not j.swapped:
		j.wait = _not_yet(econ, j, s, yard)
		if j.wait != "":
			return false
		s = _swap(econ, j, s, yard)
	j.clock += delta
	j.done = _done(j, s)
	j.work = minf(j.work + maxf(j.value, 0.01) / maxf(j.total, 0.01) * delta, EconDefs.print_rate() * 2.0 + econ._next_value(j))
	while j.next < j.order.size():
		var i: int = j.order[j.next]
		var c: Dictionary = j.costs[j.next]
		var v: float = j.works[j.next]
		var begun: bool = i >= 0 and s.hp[i] > 0.0   # somebody aboard builds it by hand: paid with the first touch
		var there: bool = begun and s.hp[i] >= s.max_hp[i] * 0.98   # and done. One touch in each room is not a built ship.
		if not there:
			if j.work < v:
				break
			if not (j.all or begun or i >= 0 and econ._rebuild_paid.has(Vector2i(s.ship_id, i))):
				if not econ.team_can_pay(j.team, c):
					j.short = econ._short_of(j.team, c)
					break
				econ.team_pay(j.team, c)
			j.work -= v
			if i >= 0:
				var was: Array = j.back.get(i, [s.max_hp[i], -1.0])   # a moved part comes back as it was
				s.set_module_hp.rpc(i, maxf(s.hp[i], minf(was[0], s.max_hp[i])))
				if was[1] >= 0.0:
					s.store[i] = was[1]
				econ._dock_works(s, "mend")
		j.paid += v
		j.next += 1
		j.started = true
	_seats_back(econ, j, s)
	_mates_back(econ, j, s)
	j.left = maxf(0.0, j.total * (1.0 - (j.paid + clampf(j.work, 0.0, econ._next_value(j))) / maxf(j.value, 0.01))) if j.value > 0.0 else 0.0
	if j.next >= j.order.size():
		_held_back(econ, j, s, yard)
		econ.prints.erase(j)
		econ.yards_at.get_or_add(yard.ship_id, [false, 0, 0])[1] += 1   # finished, as a print is: its last stroke is heard (DockSound)
		_bell(econ, j, s, yard)
		econ.arena.log_event("refitted", {"team": j.team, "design": j.design, "value": snappedf(j.value, 1.0)})
		econ._tell(j.peer, "%s is changed." % j.design)
	return true


## The change is done and whoever ordered it is neither aboard nor near enough to hear the
## last stroke: the bell of a printed ship, in the same system only. Farther away the
## line alone says it (vision, 29 Dec).
static func _bell(econ: Node, j: Dictionary, s: Node, yard: Node) -> void:
	var c: Dictionary = econ.arena.crew.get(j.peer, {})
	var at: Node = null
	for id in [int(c.get("walk", 0)), int(c.get("ship", 0))]:
		if at == null:
			at = econ.arena.ships.get(id)
	if at == null or at == s or at == yard or int(at.system) != int(yard.system) or at.global_position.distance_to(yard.global_position) < DockSound.YARD_HEAR + yard.radius:
		return
	econ.arena.ready_bell(j.peer)


## What still keeps the old rooms where they are, "" = nothing.
static func _not_yet(econ: Node, j: Dictionary, s: Node, yard: Node) -> String:
	var x := diff(s, j.data)   # it may have lost a part or been mended since
	for k in j.order.size():   # shot by now: made new, and paid; mended by now: it moves, free
		if j.order[k] in x.moved.values():
			j.costs[k] = {}
			if not j.order[k] in j.moves:
				j.moves.append(j.order[k])
		elif j.order[k] in j.moves:
			j.costs[k] = econ._part_cost_full(j.data.cells[j.order[k]][0])
	if core_goes(econ, s, x.goes):
		return "waits: the Core lies in a room that goes"
	if s.health_fraction() < 0.5:   # under work every lost room counts (CombatShip._hull)
		return "waits: the dock first rebuilds what was shot off"
	for i in x.goes:
		if s.types[i] in STATIONS and not x.kept.keys().any(func(k): return s.types[k] in STATIONS and s.hp[k] > 0.0):
			for p in econ.arena.crew:
				var c: Dictionary = econ.arena.crew[p]
				if float(c.get("dead", 0.0)) > 0.0 and int(c.get("rs", {}).get("to", 0)) == s.ship_id:
					return "waits: somebody wakes up in the medbay"
	# Nothing goes before the goods for all that takes its place lie there (vision,
	# 29 Dec). They are set aside as they come: a store may hold less than a
	# frigate needs, and nobody else spends them under the yard's hands.
	var need := {}
	j["ready"] = []   # the new parts it pays
	var gone := {}
	for i in x.goes:
		for cell in s.cells_of(i):
			gone[cell] = true
	for k in j.order.size():
		var new: Array = j.data.cells[j.order[k]] if j.order[k] >= 0 else []
		# A cockpit or a reactor that goes counts wherever the new one stands: no
		# ship lies there without one because the store ran dry.
		if j.all or not new.is_empty() and (DesignLib.covered(new).any(func(p): return gone.has(p)) or x.goes.any(func(i): return heart(s.types[i]) != "" and heart(s.types[i]) == heart(new[0]))):
			EconDefs.add_to(need, j.costs[k])
			j.ready.append(j.order[k])
	var there: Dictionary = econ.team_refined(j.team)
	var lack := 0.0
	for m in need:
		var more: float = minf(float(need[m]) - float(j.aside.get(m, 0.0)), float(there.get(m, 0.0)))
		if more > 0.0:
			econ.team_pay(j.team, {m: more})
			j.aside[m] = float(j.aside.get(m, 0.0)) + more
		if float(need[m]) - float(j.aside.get(m, 0.0)) > maxf(lack, 0.01):
			lack = float(need[m]) - float(j.aside.get(m, 0.0))
			j.short = m
	if j.short != "":
		var has: float = j.aside.get(j.short, 0.0)
		return "waits for %s %s, %s" % [Items.num(ceilf(lack)), Items.label(j.short), "stays as it is until then" if has < 1.0 else "%s set aside" % Items.num(floorf(has))]
	var over := homeless(econ, s, x.goes)
	for kind in over:
		if over[kind] > float(econ.store().count(s, kind)) - econ._along(s, kind) + 0.01:
			return "waits: goods of a contract lie in a room that goes"
	return ""


static func heart(type: String) -> String:
	return "brain" if type in Defs.BRAINS else ("reactor" if Defs.family(type) == "reactor" else "")


## Host: "" = the change is off. Only while the ship still stands as it was.
static func call_off(econ: Node, peer: int, ship_id: int) -> String:
	var j = job_of(econ, ship_id)
	var c: Dictionary = econ.arena.crew.get(peer, {})
	if j == null or c.is_empty() or int(c.team) != j.team:
		return "There is no change to call off."
	if j.swapped:
		return "Too late: the old rooms are gone."
	econ.prints.erase(j)
	give_back(econ, j, econ.yard_for(j))
	for p in aboard(econ.arena, ship_id):
		if p != peer:
			econ._tell(p, "%s called the change off: this ship stays as it is." % Net.players.get(peer, Net.NAMELESS))
	return ""


## What a change still lacks: neither set aside nor paid.
static func rest(econ: Node, j: Dictionary) -> Dictionary:
	var out := {}
	var s = econ.arena.ships.get(j.refit)
	for k in range(j.next, j.order.size()):
		var i: int = j.order[k]
		if j.swapped and s != null and i >= 0 and s.hp[i] > 0.0:
			continue   # begun by hand, so it is paid
		# Before it begins only what it waits for: the new parts in an old one's place.
		if (not econ._rebuild_paid.has(Vector2i(j.refit, i))) if j.swapped else (not j.has("ready") or i in j.ready):
			EconDefs.add_to(out, j.costs[k])
	for m in j.aside:
		out[m] = maxf(0.0, float(out.get(m, 0.0)) - float(j.aside[m]))
	return out


## Goods set aside for a change that waits, back into the store; what finds no
## room there is owed, as with the start money.
static func give_back(econ: Node, j: Dictionary, yard: Node) -> void:
	for m in j.aside:
		var n := float(j.aside[m])
		if n < 0.01:
			continue
		var got: float = econ.store().put(yard, m, n) if yard != null else 0.0
		if n - got > 0.01:
			econ.bank_owed[j.team] = float(econ.bank_owed.get(j.team, 0.0)) + EconDefs.value_of({m: n - got})
	j.aside = {}


## What found no room when the old rooms went: into the ship (null = it left or is
## lost), then into the store. The rest is owed to the team by its kind and comes
## in as soon as there is room: nothing the yard holds is ever lost (vision, 29 Dec).
static func _held_back(econ: Node, j: Dictionary, s: Node, yard: Node) -> void:
	for kind in j.held:
		var n := float(j.held[kind])
		for to in [s, yard]:
			if to != null and n > 0.0:
				n -= econ.store().put(to, kind, n)
		if n > 0.0001:
			var owed: Dictionary = econ.held_owed.get_or_add(j.team, {})
			owed[kind] = float(owed.get(kind, 0.0)) + n
	j.held = {}


## Host, once a second: what is still owed of it, into the team's bases.
static func pay_held(econ: Node) -> void:
	for team in econ.held_owed.keys():
		var owed: Dictionary = econ.held_owed[team]
		for kind in owed.keys():
			for b in econ.team_bases(team):
				if owed[kind] > 0.0:
					owed[kind] -= econ.store().put(b, kind, owed[kind])
			if owed[kind] <= 0.0001:
				owed.erase(kind)
		if owed.is_empty():
			econ.held_owed.erase(team)


## {kind: units} that have no place aboard once these rooms are gone. The new
## rooms do not count: they are not built yet.
static func homeless(econ: Node, s: Node, goes: Array) -> Dictionary:
	var st: Dictionary = econ.store().store(s.ship_id)
	var zs := []
	for z in econ.store().zones(s):
		var cells := []
		for i in z.modules:
			if not i in goes:
				cells.append_array(s.cells_of(i))
		if not cells.is_empty():
			zs.append({"cells": cells, "squares": cells.size() * Items.SQUARES_PER_CELL})
	zs.sort_custom(func(a, b): return a.squares > b.squares)
	return Storage.lay_out(zs, st, econ.store().lies.get(s.ship_id, {})).short


static func _swap(econ: Node, j: Dictionary, s: Node, yard: Node) -> Node:
	var arena: Node = econ.arena
	var x := diff(s, j.data)
	var d: Dictionary = j.data.duplicate(true)
	for k in x.comes:
		d.cells[k][7] = true   # planned: the yard builds it now
	# Where everybody sits, before the seats get their new names.
	var sat := {}
	for p in aboard(arena, s.ship_id):
		var seat := str(arena.crew[p].get("seat", ""))
		if int(arena.crew[p].get("ship", 0)) == s.ship_id and seat != "":
			var part: int = Interior.seat_part(s, seat)
			sat[p] = [s.cells[part] if part >= 0 else Vector3i.ZERO, x.kept.get(part, -1), Clarity.part_name(s.types[part]) if part >= 0 else "seat"]
	var words := " ".join([goes_words(s, x.goes.filter(func(i): return not x.moved.has(i))), moved_words(s, x.moved.keys())]).strip_edges()
	for p in aboard(arena, s.ship_id):   # before the lines about their own seat and room
		if p != j.peer and words != "":
			econ._tell(p, "The yard begins on this ship. %s" % words)
	var over := homeless(econ, s, x.goes)
	for kind in over:
		var n: float = econ.store().take(s, kind, over[kind])
		n -= econ.store().put(yard, kind, n)
		if n > 0.0001:   # a storage holds one kind: a store with free squares may still take no rockets (cold run, 29 Dec)
			j.held[kind] = n
			econ._tell(j.peer, "The yard keeps %s %s from the old hold for you." % [Items.num(ceilf(n)), Items.label(kind)])
	var paid := []
	for k in econ._rebuild_paid.keys():
		if k.x == s.ship_id:
			econ._rebuild_paid.erase(k)
			if x.kept.has(k.y):
				paid.append(Vector2i(k.x, x.kept[k.y]))
	for k in paid:
		econ._rebuild_paid[k] = true
	# What was set aside has paid these; what is over (a part was mended since) comes back.
	for k in j.order.size():
		if j.order[k] in j.ready:
			econ._rebuild_paid[Vector2i(s.ship_id, j.order[k])] = true
			for m in j.costs[k]:
				j.aside[m] = float(j.aside.get(m, 0.0)) - float(j.costs[k][m])
	give_back(econ, j, yard)
	for i in x.moved:
		j.back[x.moved[i]] = [s.hp[i], s.store[i] if i < s.store.size() else -1.0]
		econ._rebuild_paid[Vector2i(s.ship_id, x.moved[i])] = true
	econ._dock_work.erase(s.ship_id)
	for n in s.crew_jobs.size():   # which gun each hired crewmate was told to man
		var job: String = s.crew_jobs[n].trim_prefix(CrewDrones.GONE)
		var part: int = s.types.size() if job == CrewDrones.CARRY else Interior.seat_part(s, job)
		if part >= 0 and part < s.types.size():
			j.mates[n] = [s.cells[part], s.types[part], x.kept.get(part, -1), job]
	var now := Refit.swap(arena, s.ship_id, d)
	econ.store()._zone_cache.erase(now.ship_id)
	now.set_meta("design_value", EconDefs.design_value(now.design))
	_people(econ, now, sat, j)
	_mates(now, j)
	j.swapped = true
	j.started = true
	j.design = now.design.name   # a ship that took a whole one from the list is called so in the row too
	if not x.goes.is_empty():
		econ.yards_at.get_or_add(yard.ship_id, [false, 0, 0])[2] += 1   # heard once: they go all at once (DockSound)
	arena.log_event("refit_started", {"team": j.team, "design": j.design, "value": snappedf(j.value, 1.0), "goes": x.goes.size(), "comes": x.comes.size()})
	return now


## Whoever sat at a part that stays keeps his place, under its new name if the
## drawing gave it one; the others stand up, and nobody stands in a room that is gone.
static func _people(econ: Node, now: Node, sat: Dictionary, j: Dictionary) -> void:
	var arena: Node = econ.arena
	var moved := false
	for p in sat:
		var part: int = sat[p][1]
		var seat := str(arena.crew[p].seat)
		var name: String = now.seat_of[part] if part >= 0 else ""
		if part >= 0 and seat in now.seats() and (name == seat or name == ""):
			continue
		moved = true
		if part >= 0 and name in now.seats() and not sat.keys().any(func(q): return q != p and str(arena.crew[q].seat) == name):
			arena.crew[p].seat = name
			continue
		arena._put_on_foot(p, now.ship_id, _spot(now, sat[p][0]))
		j.stood[p] = [seat, arena.avatar_pos[p][1]]
		econ._tell(p, "Your %s is gone: you stand %s." % [sat[p][2], _where(now, arena.avatar_pos[p][1])])
	for p in arena.crew:
		if int(arena.crew[p].get("walk", 0)) != now.ship_id or not arena.avatar_pos.has(p) or sat.has(p):
			continue
		var at: Vector3 = arena.avatar_pos[p][1]
		if Interior.can_stand(now, at):
			continue
		moved = true
		var to := _spot(now, Interior.tile_of(at))
		arena.avatar_pos[p] = [now.ship_id, to, 0.0]
		arena._place_avatar.rpc(p, now.ship_id, to)
		econ._tell(p, "The room is gone: you stand %s." % _where(now, to))
	if moved:
		arena._sync_crew.rpc(arena.crew)


## Host: a hired crewmate keeps its gun through the change, under the name the new
## drawing gives it. One whose gun goes, or is still to be built, stands up and
## carries until _mates_back finds it that gun, or one like it (QA, 29 Dec).
static func _mates(now: Node, j: Dictionary) -> void:
	var jobs: PackedStringArray = now.crew_jobs.duplicate()
	for n in j.mates.keys():
		var part: int = j.mates[n][2]
		var seat: String = now.seat_of[part] if part >= 0 and now.hp[part] > 0.0 else ""
		var gone := CrewDrones.GONE if jobs[n].begins_with(CrewDrones.GONE) else ""
		var sat: bool = n < now.crew_sits.size() and now.crew_sits[n] != ""
		if seat.begins_with("gun"):
			jobs[n] = gone + seat
			if sat:
				now.crew_sits[n] = seat
			j.mates.erase(n)
			continue
		jobs[n] = gone + CrewDrones.CARRY
		if sat:
			CrewDrones._stand(now, -1 - n, _spot(now, j.mates[n][0]))
			now.crew_sits[n] = ""
	if jobs != now.crew_jobs:
		now.crew_jobs = jobs


## Host, while the yard builds: the same gun or the nearest of its kind that nobody
## has, else the seat that has its gun's name now. When the change is over
## whoever found none carries on.
static func _mates_back(econ: Node, j: Dictionary, s: Node) -> void:
	for n in j.mates.keys():
		if n >= s.crew_jobs.size() or s.crew_jobs[n].trim_prefix(CrewDrones.GONE) != CrewDrones.CARRY:
			j.mates.erase(n)   # somebody gave it another gun meanwhile
			continue
		var at: Vector3i = j.mates[n][0]
		var like := range(s.types.size()).filter(func(i): return s.types[i] == j.mates[n][1] and s.seat_of[i].begins_with("gun"))
		like.sort_custom(func(a, b): return (s.cells[a] - at).length_squared() < (s.cells[b] - at).length_squared())
		like.append_array(range(s.types.size()).filter(func(i): return s.seat_of[i] == j.mates[n][3] and Defs.MODULES[s.types[i]].has("weapon") and not i in like))
		for i: int in like:
			var seat: String = s.seat_of[i]
			if Array(s.crew_jobs).any(func(q): return q.trim_prefix(CrewDrones.GONE) == seat) or econ.arena.seat_taken(s.ship_id, seat):
				continue
			if s.hp[i] > 0.0:
				var jobs: PackedStringArray = s.crew_jobs.duplicate()
				jobs[n] = (CrewDrones.GONE if jobs[n].begins_with(CrewDrones.GONE) else "") + seat
				s.crew_jobs = jobs
				j.mates.erase(n)
			break   # the nearest is still being built: it waits for that one


## Whoever stood up for the yard sits again when the seat stands and they have not
## moved since; the others only hear that it stands (crew, 29 Dec).
static func _seats_back(econ: Node, j: Dictionary, s: Node) -> void:
	var arena: Node = econ.arena
	for p in j.stood.keys():
		var seat: String = j.stood[p][0]
		var part: int = Interior.seat_part(s, seat)
		if part < 0 or s.hp[part] < minf(j.back.get(part, [s.max_hp[part]])[0], s.max_hp[part]) * 0.98:   # one touch of R is no bridge (QA, 29 Dec)
			continue
		var c: Dictionary = arena.crew.get(p, {})
		var here: bool = int(c.get("walk", 0)) == s.ship_id and float(c.get("dead", 0.0)) <= 0.0 and arena.avatar_pos.has(p) and arena.avatar_pos[p][0] == s.ship_id
		var still: bool = here and arena.avatar_pos[p][1].distance_to(j.stood[p][1]) < 0.6 and seat in s.seats() and not arena.seat_taken(s.ship_id, seat)
		j.stood.erase(p)
		var name := Clarity.part_name(s.types[part])
		if still:
			arena._put_in_seat(p, s.ship_id, seat)
			arena._sync_crew.rpc(arena.crew)
			econ._tell(p, "The %s stands: you sit in it again." % name)
		elif here:
			econ._tell(p, "The %s stands again." % name)


static func _where(s: Node, at: Vector3) -> String:
	return "in the " + Interior.room_here(s, at).to_lower()


static func _spot(s: Node, tile: Vector3i) -> Vector3:
	var n := Interior.nearest_walkable(s, tile)
	return Interior.open_spot(s, n, Interior.tile_center(n))
