class_name NextShip
## The next ship worth saving for, and how far the team's store is from it: one count
## for the quiet line (lessons, HUD) and for the picture at unloading. The ship is the
## cheapest corvette that fights and jumps. It says what the store looks like, it
## promises nothing: once a friend spends, it is silent until the next empty hold.

const MOST := 5            # loads: beyond that a number is no help
const INCOME_FOR := 8.0    # min: a longer pause between two loads is no part of a load

static var Yard: GDScript = load("res://scripts/economy/shipyard_panel.gd")
static var _ship := ["", 0]


static func ship() -> String:
	var all := []
	for cat: String in Designs.CATEGORIES:
		if cat != "Frame":
			all.append_array(Designs.CATEGORIES[cat])
	var mark := hash([all, Net.settings.get("mode", "")])
	if _ship[1] != mark:
		var best := ""
		var least := INF
		for n: String in all:
			var d := MatchRules.with_jump_drive(DesignLib.get_design(n))
			if DesignLib.class_of(d.cells) != "Corvette" or not Yard.has_guns(d) or not Yard.lacks(d, true).is_empty():
				continue
			var v := EconDefs.design_value(d)
			if v < least:
				least = v
				best = n
		_ship = [best, mark]
	return _ship[0]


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
	if ship() == "":
		return
	var income: float = float(EconDefs.knob("econ_base_income", EconDefs.BASE_INCOME_PER_MIN)) * mins
	var gain := {"ferrite": income * EconDefs.START_FERRITE_SHARE, "volatiles": income * (1.0 - EconDefs.START_FERRITE_SHARE) / EconDefs.MATERIALS.volatiles.value}
	var out := count(econ.bill_of(DesignLib.get_design(ship())).cost, _free(econ, team, true), brought, gain)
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
	if econ.arena.get("galaxy") == null or ship() == "":
		return out
	var cost: Dictionary = econ.bill_of(DesignLib.get_design(ship())).cost
	for t in econ.players_seen.size():
		if econ.arena.team_out(t) or econ.team_bases(t).is_empty():
			continue
		if econ.can_pay(_free(econ, t, false), cost):
			out[t] = [ship(), true, 0, ""]
			continue
		var is_now: Array = econ.next_for.get(t, [])
		if is_now.is_empty():
			continue
		var have: Dictionary = econ.team_refined(t)
		if have.keys().any(func(m): return have[m] < is_now[2].get(m, 0.0) - 1.0):
			econ.next_for.erase(t)   # somebody spent: the number is no longer true
			continue
		out[t] = [ship(), false, is_now[0], is_now[1]]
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
		n = ship()
		if n == "":
			return []
		cost = econ.bill_of(DesignLib.get_design(n)).cost
	var whole := spent + EconDefs.value_of(cost)
	var share := func(less: Dictionary) -> float:
		var got := {}
		for m in cost:
			got[m] = clampf(have.get(m, 0.0) - less.get(m, 0.0), 0.0, cost[m])
		return (spent + EconDefs.value_of(got)) / maxf(whole, 1.0)
	return [n, share.call(brought), share.call({})]
