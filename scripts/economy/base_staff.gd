class_name BaseStaff
## A bot team's Outpost gets its broken parts back (vision 24 Dec). People
## rebuild them on foot and pay the recipe from the store; bots never did, so a
## raid that broke dock, storage and vault froze a team for the rest of the
## match: miners at home with full holds, nothing printed, the Core in a parked
## frigate's hold (soak 24 Dec, seed 3, 42 minutes).
## One part at a time, first what lets the team act, then what defends it, paid
## when it is done. Stops while the base is in a fight or has an enemy aboard,
## and the part in progress starts anew after that.

const ORDER := ["dock", "cargo", "refinery", "yard", "vault"]
const GUNS := ["laser", "cannon", "rocket", "pd"]
const RATE := 0.33   # of the yard's print rate; knob "bot_base_rebuild", 0 = off

## On the base: meta "staff_work" = [part, value worked].


static func step(econ: Node, b: Node, delta: float) -> void:
	var rate: float = float(Net.settings.get("bot_base_rebuild", RATE)) * EconDefs.print_rate()
	if rate <= 0.0 or not broken(b) or not TeamBot._is_bot_team(econ.arena, b.team) \
			or ShipSystems.in_fight(b, econ.arena) or econ._enemy_aboard(b) or _dark(econ, b):
		if b.has_meta("staff_work"):
			b.remove_meta("staff_work")
		return
	var on: Array = b.get_meta("staff_work", [-1, 0.0])
	if on[0] < 0 or b.hp[on[0]] > 0.0 or not _can_pay(econ, b, EconDefs.part_cost(b.types[on[0]])):
		on = [_next(econ, b), 0.0]
		b.set_meta("staff_work", on)
		if on[0] < 0:
			return
	on[1] += rate * delta
	var cost := EconDefs.part_cost(b.types[on[0]])
	if on[1] < EconDefs.value_of(cost):
		return
	b.remove_meta("staff_work")
	_pay(econ, b, cost)
	b.set_module_hp.rpc(on[0], b.max_hp[on[0]])
	econ.arena.log_event("base_part_rebuilt", {"team": b.team, "part": b.types[on[0]]})


## No power and no ship left: that team is going out (match rules, dark_out_secs),
## and its staff do not bring it back.
static func _dark(econ: Node, b: Node) -> bool:
	return not b.has_power() and not econ.arena.ships.values().any(func(s): return s.alive and s.team == b.team and not econ.is_base(s))


static func _is_broken(b: Node, i: int) -> bool:
	return b.hp[i] <= 0.0 and not b.ghost[i] and not FieldPosts.planned(b, i)


static func broken(b: Node) -> bool:
	for i in b.hp.size():
		if _is_broken(b, i):
			return true
	return false


## The first part in ORDER that can be paid. While one of those is broken and
## too dear, nothing is spent on guns or hull; nor on hull while a gun waits.
static func _next(econ: Node, b: Node) -> int:
	var steps := {}   # step -> [parts]
	for i in b.types.size():
		if _is_broken(b, i):
			var kind := Defs.family(b.types[i])
			var at := ORDER.find(kind)
			if kind in ["reactor", "reactor_l"] and not b.has_power():
				at = -1   # without power neither dock nor yard is worth anything
			elif at < 0:
				at = ORDER.size() + (0 if kind in GUNS else 1)
			steps.get_or_add(at, []).append(i)
	var keys := steps.keys()
	keys.sort()
	for k in keys:
		if k >= ORDER.size() and k != keys[0]:
			return -1
		for i in steps[k]:
			if _can_pay(econ, b, EconDefs.part_cost(b.types[i])):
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
