class_name BaseStaff
## A bot team's Outpost gets its broken parts back (vision 24 Dec). People
## rebuild them on foot and pay the recipe from the store; bots never did, so a
## raid that broke dock, storage and vault froze a team for the rest of the
## match: miners at home with full holds, nothing printed, the Core in a parked
## frigate's hold (soak 24 Dec, seed 3, 42 minutes).
## One part at a time, first what lets the team act, then what defends it. As for
## people, a broken part costs work only and one shot off costs its recipe, paid
## when it is done. Stops while the base is in a fight or has an enemy aboard,
## and the part in progress starts anew after that.

## Only what lets the team act again: dock, storage and vault (and a reactor when
## there is no power). With refinery, yard, guns and hull rebuilt too, raids no
## longer ended an Outpost (vision's rule for that case, 80-minute matches 24 Dec).
## Knob "bot_base_rebuild_all" = the whole list in ORDER, guns and the rest.
const FEW := ["dock", "cargo", "vault"]
const ORDER := ["dock", "cargo", "refinery", "yard", "vault"]
const GUNS := ["laser", "cannon", "rocket", "pd"]
const RATE := 0.33   # of the yard's print rate; knob "bot_base_rebuild", 0 = off

const LOOK := 2.0    # s between looks while nothing can be paid

## On the base: meta "staff_work" = [part, value worked], or [-1, s waited].


static func step(econ: Node, b: Node, delta: float) -> void:
	var rate: float = float(Net.settings.get("bot_base_rebuild", RATE)) * EconDefs.print_rate()
	if rate <= 0.0 or not broken(b) or not TeamBot._is_bot_team(econ.arena, b.team) \
			or ShipSystems.in_fight(b, econ.arena) or econ._enemy_aboard(b) or _dark(econ, b):
		if b.has_meta("staff_work"):
			b.remove_meta("staff_work")
		return
	var on: Array = b.get_meta("staff_work", [-1, LOOK])
	if on[0] < 0 and on[1] < LOOK:   # nothing can be paid: look again in a while
		on[1] += delta
		b.set_meta("staff_work", on)
		return
	if on[0] < 0 or b.hp[on[0]] > 0.0 or not _can_pay(econ, b, _cost(b, on[0])):
		on = [_next(econ, b), 0.0]
		b.set_meta("staff_work", on)
		if on[0] < 0:
			return
	on[1] += rate * delta
	if on[1] < EconDefs.value_of(EconDefs.part_cost(b.types[on[0]])):
		return
	var cost := _cost(b, on[0])
	b.remove_meta("staff_work")
	_pay(econ, b, cost)
	b.set_module_hp.rpc(on[0], b.max_hp[on[0]])
	econ._count(b.team, "rebuilt", 1.0)
	econ.arena.log_event("base_part_rebuilt", {"team": b.team, "part": b.types[on[0]]})


## No power and no ship left: that team is going out (match rules, dark_out_secs),
## and its staff do not bring it back.
static func _dark(econ: Node, b: Node) -> bool:
	return not b.has_power() and not econ.arena.ships.values().any(func(s): return s.alive and s.team == b.team and not econ.is_base(s))


static func _is_broken(b: Node, i: int) -> bool:
	return _gone(b, i) and _wanted(b, i)


static func _gone(b: Node, i: int) -> bool:
	return b.hp[i] <= 0.0 and not FieldPosts.planned(b, i)


static func _all() -> bool:
	return bool(Net.settings.get("bot_base_rebuild_all", false))


static func _wanted(b: Node, i: int) -> bool:
	var kind := Defs.family(b.types[i])
	return _all() or kind in FEW or (kind in ["reactor", "reactor_l"] and not b.has_power())


static func _cost(b: Node, i: int) -> Dictionary:
	return EconDefs.part_cost(b.types[i]) if b.ghost[i] else {}


## The main body: the biggest group of standing parts with a command room, as in
## CombatShip.break_off_loose.
static func _body(b: Node) -> Dictionary:
	var body := {}
	for g in b.part_groups():
		if g.size() > body.size() and g.any(func(j): return Defs.family(b.types[j]) in Defs.BRAINS):
			body.clear()
			for j in g:
				body[j] = true
	return body


## The lost part to build next so that part i is joined to the main body: i
## itself, or the one on the way that touches the body (hanging free, i would
## drift off at the next hit). -1: nothing is missing between.
static func _link(b: Node, i: int, body: Dictionary) -> int:
	var queue := [i]
	var from := {i: i}
	while not queue.is_empty():
		var at: int = queue.pop_front()
		if body.is_empty() or b.touching(at).any(func(j): return body.has(j)):
			while not b.ghost[at] and at != i:   # an island that still stands: on from there
				at = from[at]
			return at if b.ghost[at] else -1
		for p in b.cells_of(at):
			for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK]:
				var j: int = b.cell_owner.get(p + dv, -1)
				if j >= 0 and not from.has(j):
					from[j] = at
					queue.append(j)
	return -1


## Something the staff would rebuild is gone.
static func due(b: Node) -> bool:
	return range(b.hp.size()).any(func(i): return _is_broken(b, i))


## Anything at all: whether there is work for the staff in it, _next decides.
static func broken(b: Node) -> bool:
	for i in b.hp.size():
		if _gone(b, i):
			return true
	return false


## The first part in ORDER that can be paid (a lost part between it and the main
## body comes first); with the knob for everything on, then what joins sections that hang
## free, then guns, then the rest. While a step has broken parts and none can be
## paid, nothing goes into guns or hull.
static func _next(econ: Node, b: Node) -> int:
	var body := _body(b)
	var free := ORDER.size()   # the step for loose sections; guns and the rest follow
	var steps := {}   # step -> [parts to build]
	for i in b.types.size():
		var at := free
		var build := -1
		if _is_broken(b, i):
			var kind := Defs.family(b.types[i])
			at = ORDER.find(kind)
			if kind in ["reactor", "reactor_l"] and not b.has_power():
				at = -1   # without power neither dock nor yard is worth anything
			elif at < 0:
				at = free + (1 if kind in GUNS else 2)
			build = i if not b.ghost[i] else _link(b, i, body)
		elif not b.ghost[i] and not body.has(i) and (_all() or Defs.family(b.types[i]) in FEW):
			build = _link(b, i, body)
		if build >= 0:
			steps.get_or_add(at, []).append(build)
	var keys := steps.keys()
	keys.sort()
	for k in keys:
		if k >= free and k != keys[0]:
			return -1
		for i in steps[k]:
			if _can_pay(econ, b, _cost(b, i)):
				return i
	return -1


## Pays when the refined goods of the store do not reach: the base's own ore (no
## refinery works, and ore on every square lets nothing else in), then the holds
## of its ships beside it. A miner with a full hold and no dock to unload at
## waits here, and its load pays for the dock.
static func _holds(econ: Node, b: Node) -> Array:
	return [b] + econ.arena.ships.values().filter(func(s): return s.alive and s.team == b.team and not econ.is_base(s) and econ.arena.same_system(s, b) \
			and s.global_position.distance_to(b.global_position) < b.radius + EconDefs.DOCK_RANGE)


static func _can_pay(econ: Node, b: Node, cost: Dictionary) -> bool:
	var have: Dictionary = econ.team_refined(b.team)
	if econ.can_pay(have, cost):
		return true
	have = have.duplicate()
	for s in _holds(econ, b):
		var h: Dictionary = econ.hold(s.ship_id)
		if s != b:   # in team_refined already
			EconDefs.add_to(have, h.ref)
		EconDefs.add_to(have, h.raw)
	return econ.can_pay(have, cost)


static func _pay(econ: Node, b: Node, cost: Dictionary) -> void:
	var left := cost.duplicate()
	var have: Dictionary = econ.team_refined(b.team)
	for m in cost:
		left[m] = maxf(0.0, float(cost[m]) - float(have.get(m, 0.0)))
	var from_store := {}
	for m in cost:
		from_store[m] = float(cost[m]) - left[m]
	econ.team_pay(b.team, from_store)
	econ._count(b.team, "spent", EconDefs.value_of(left))
	for s in _holds(econ, b):
		for m in left:
			for kind in [m, Items.ore(m)]:
				if left[m] > 0.0:
					left[m] -= econ.store().take(s, kind, left[m])
		s.remove_meta("hold_full")
