class_name NextShip
## The next ship worth saving for, and how far the team's store is from it: one count
## for the quiet line (lessons, HUD) and for the picture at unloading. The ship is the
## cheapest that fights and jumps, has armour before its cockpit and no more crew than the
## team has people: a corvette for two and more, a shuttle for one. It says what the store looks like, it
## promises nothing: once a friend spends, it is silent until the next empty hold.

const MOST := 5            # loads: beyond that a number is no help
const INCOME_FOR := 8.0    # min: a longer pause between two loads is no part of a load

static var Yard: GDScript = load("res://scripts/economy/shipyard_panel.gd")
static var _all := [[], 0]


## Every ship that fights and jumps and does not only board, the cheapest first:
## [name, value, people it needs, corvette or more, armour before the cockpit].
static func fighters() -> Array:
	var names := []
	for cat: String in Designs.CATEGORIES:
		if not cat in ["Frame", "Farming", "Boarding"]:
			names.append_array(Designs.CATEGORIES[cat])
	var mark := hash(names)
	if _all[1] != mark:
		var out := []
		for n: String in names:
			var d := MatchRules.with_jump_drive(DesignLib.get_design(n))
			if Yard.has_guns(d) and Yard.lacks(d, true).is_empty():
				out.append([n, EconDefs.design_value(d), int(DesignLib.stats(d).crew.n), DesignLib.class_of(d.cells) != "Shuttle", _armoured(d)])
		out.sort_custom(func(x: Array, y: Array) -> bool: return x[1] < y[1])
		_all = [out, mark]
	return _all[0]


## Plates on the line before the cockpit; a nose cone alone is none (vision, 30 Dec).
static func _armoured(d: Dictionary) -> bool:
	var at := {}
	var helm := Vector3i.ZERO
	for c in d.cells:
		for p: Vector3i in DesignLib.covered(c):
			at[p] = Defs.family(c[0])
		if Defs.family(c[0]) == "helm":
			helm = DesignLib.covered(c)[0]
	return at.keys().any(func(p: Vector3i) -> bool: return at[p] == "armor" and p.x == helm.x and p.y == helm.y and p.z < helm.z)


static func people(econ: Node, team: int) -> int:
	return econ.arena.crew.values().filter(func(c: Dictionary) -> bool: return int(c.get("team", -1)) == team and BotBoard.person(c)).size()


## The next ship for a team of so many people, "" = none.
static func ship(crew := 2) -> String:
	for f: Array in fighters():
		if f[4] and f[2] <= maxi(crew, 1) and (f[3] or crew < 2):
			return f[0]
	return ""


## Host: what the team can spend, less what its running prints still take.
static func _free(econ: Node, team: int, raw: bool) -> Dictionary:
	var have: Dictionary = econ.team_refined(team)
	if raw:
		EconDefs.add_to(have, econ.team_raw(team))
	for j in econ.prints:
		if j.team == team and not j.free and j.has("costs"):
			for c: Dictionary in j.costs.slice(j.next):
				for m in c:
					have[m] = have.get(m, 0.0) - c[m]
	return have


## Host: a hold is empty. brought = what it held, by material.
static func unloaded(econ: Node, team: int, brought: Dictionary) -> void:
	var now: float = econ.time
	var mins := minf((now - float(econ.next_seen.get(team, 0.0))) / 60.0, INCOME_FOR)
	econ.next_seen[team] = now
	econ.next_for.erase(team)
	var next := ship(people(econ, team))
	if next == "":
		return
	var income: float = float(EconDefs.knob("econ_base_income", EconDefs.BASE_INCOME_PER_MIN)) * mins
	var gain := {"ferrite": income * EconDefs.START_FERRITE_SHARE, "volatiles": income * (1.0 - EconDefs.START_FERRITE_SHARE) / EconDefs.MATERIALS.volatiles.value}
	var out := count(econ.bill_of(DesignLib.get_design(next)).cost, _free(econ, team, true), brought, gain)
	if not out.is_empty():
		econ.next_for[team] = out + [econ.team_refined(team)]


## [loads, the kind that is short]: loads 0 = no number to give. [] = nothing is short.
static func count(cost: Dictionary, have: Dictionary, brought: Dictionary, income: Dictionary) -> Array:
	var loads := 0
	var short := ""
	var none := ""
	for m in cost:
		var lack: float = cost[m] - have.get(m, 0.0)
		if lack <= 0.01:
			continue
		if brought.get(m, 0.0) < 1.0:
			none = m
			continue
		var n := ceili(lack / (brought[m] + income.get(m, 0.0)))
		if n > loads:
			loads = n
			short = m
	if none != "":
		return [0, none]
	return [] if short == "" else [loads if loads <= MOST else 0, short]


## Host, for every peer's snapshot: team -> [ship, pays, loads, short kind].
static func snapshot(econ: Node) -> Dictionary:
	var out := {}
	if econ.arena.get("galaxy") == null:
		return out
	for t in econ.players_seen.size():
		if econ.arena.team_out(t) or econ.team_bases(t).is_empty():
			continue
		var next := ship(people(econ, t))
		if next == "":
			continue
		if not econ.next_costs.has(next):
			econ.next_costs[next] = econ.bill_of(DesignLib.get_design(next)).cost
		var cost: Dictionary = econ.next_costs[next]
		if econ.can_pay(_free(econ, t, false), cost):
			out[t] = [next, true, 0, ""]
			continue
		var is_now: Array = econ.next_for.get(t, [])
		if is_now.is_empty():
			continue
		var have: Dictionary = econ.team_refined(t)
		if have.keys().any(func(m): return have[m] < is_now[2].get(m, 0.0) - 1.0):
			econ.next_for.erase(t)   # somebody spent: the number is no longer true
			continue
		out[t] = [next, false, is_now[0], is_now[1]]
	return out


## Every peer: {} or {"ship", "pays", "loads", "short"}; short = the material's name.
static func told(snap: Dictionary, team: int) -> Dictionary:
	var e: Array = snap.get("next", {}).get(team, [])
	return {} if e.size() < 4 else {"ship": e[0], "pays": e[1], "loads": e[2], "short": EconDefs.MATERIALS[e[3]].name if e[3] != "" else ""}


## Host, a hold is empty: [ship, share paid before this load, share paid now], [] = no
## ship to show. The ship in print that still waits for goods, else the next one.
static func paid(econ: Node, team: int, brought: Dictionary) -> Array:
	var have: Dictionary = econ.team_refined(team)
	EconDefs.add_to(have, econ.team_raw(team))
	var cost := {}
	var spent := 0.0
	var n := ""
	for j in econ.prints:
		if j.team == team and not j.free and j.has("costs") and j.next < j.costs.size():
			n = j.design
			for c: Dictionary in j.costs.slice(j.next):
				EconDefs.add_to(cost, c)
			for c: Dictionary in j.costs.slice(0, j.next):
				spent += EconDefs.value_of(c)
			break
	if n == "":
		# The next ship; once the store paid for it before this load, the one after it: the
		# picture is no order, it shows what the ore grows into.
		var first := ship(people(econ, team))
		var before := {}
		for m in have:
			before[m] = have[m] - brought.get(m, 0.0)
		var from := fighters().filter(func(f: Array) -> bool: return f[0] == first or f[4] and f[3])
		for f: Array in from:
			n = f[0]
			cost = econ.bill_of(DesignLib.get_design(n)).cost
			if not econ.can_pay(before, cost):
				break
		if n == "":
			return []
	var whole := spent + EconDefs.value_of(cost)
	var share := func(less: Dictionary) -> float:
		var got := {}
		for m in cost:
			got[m] = clampf(have.get(m, 0.0) - less.get(m, 0.0), 0.0, cost[m])
		return (spent + EconDefs.value_of(got)) / maxf(whole, 1.0)
	return [n, share.call(brought), share.call({})]
