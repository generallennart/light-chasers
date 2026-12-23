class_name TeamBot
## The commander of a team with no human aboard (workstream 6): plays the
## macro loop the way a sensible team would, so bot teams farm, build and
## grow instead of sitting on their starting bank.
##
##   1. Farm first: keep FARMERS farming ships (Gleaner, then Prospector).
##   2. Then warships, bigger as the match goes on (S, M, L by minute),
##      only when the team can pay the whole ship.
##   3. A paid print that has been waiting for parts too long launches with
##      ghosts (the dock fills them in), like a player would.
## Ships it orders are flown by seat bots (not parked). Pirate and NPC teams
## are not touched. Combat and raids stay with Bot / match_rules.

const THINK_EVERY := 5.0
const FARMERS := 3
const FARMERS_RICH := 3          # with lots of rocks and no threat: more farmers
const WAR_TIERS := [[0.0, 0], [9.0, 1], [22.0, 2]]   # [minute, size index S/M/L]
const WAR_CATEGORIES := ["Offensive", "Allrounder", "Defensive", "Offensive", "Boarding"]
const LAUNCH_AFTER := 75.0       # seconds a stalled print waits before launching with ghosts
const MIN_WARSHIPS := 2
const SAVE_PATIENCE := 180.0    # seconds saving for one ship before buying smaller         # below this, buy a smaller ship rather than bank


static func step(econ: Node, delta: float) -> void:
	econ.team_bot_clock += delta
	if econ.team_bot_clock < THINK_EVERY:
		return
	econ.team_bot_clock = 0.0
	var arena: Node = econ.arena
	var teams: int = arena.team_count() if arena.has_method("team_count") else 2
	for t in teams:
		if _is_bot_team(arena, t):
			_think(econ, t)


static func _is_bot_team(arena: Node, t: int) -> bool:
	if not arena._bots_allowed(t):
		return false
	var rules = arena.get("match_rules")
	if rules != null and rules.out.has(t):
		return false
	for p in arena.crew:
		if arena.crew[p].team == t:
			return false
	return true


static func _note(econ: Node, t: int, text: String) -> void:
	var n: Dictionary = econ.get_meta("team_bot_note", {})
	n[t] = text
	econ.set_meta("team_bot_note", n)


## Teams that once had MIN_WARSHIPS armed ships.
static func _had(econ: Node) -> Dictionary:
	if not econ.has_meta("team_bot_had"):
		econ.set_meta("team_bot_had", {})
	return econ.get_meta("team_bot_had")


static func _shoots(types: Array) -> bool:
	return types.any(func(ty): return Defs.family(ty) in ["laser", "cannon", "rocket"])


static func cheapest_armed(econ: Node, t: int) -> String:
	var best := ""
	var least := INF
	for cat in WAR_CATEGORIES:
		for n in Designs.CATEGORIES.get(cat, []):
			var v: float = econ.quote(t, n).value
			if v < least and _shoots(DesignLib.get_design(n).cells.map(func(c): return c[0])):
				least = v
				best = n
	return best


static func _think(econ: Node, t: int) -> void:
	if econ.yard_of(t) == null:
		_note(econ, t, "no yard")
		return
	# One paid print at a time; a stalled one launches with ghosts.
	for j in econ.prints:
		if j.team != t or j.free:
			continue
		if j.started and j.next >= j.get("core", 0) and not j.get("launch", false):
			if econ.time - float(j.get("bot_since", econ.time)) > LAUNCH_AFTER:
				econ.launch_now(t, j.design)
		_note(econ, t, "printing " + str(j.design))
		return
	var farmers := 0
	var war := 0
	var armed := 0
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		if not s.alive or s.team != t or econ.is_base(s):
			continue
		if FarmBot.wants(s, econ):
			farmers += 1
		else:
			war += 1
			if not econ.is_parked(id) and _shoots(s.types):
				armed += 1
	var minute: float = econ.time / 60.0
	# Beaten: it had warships and is down to fewer than two that shoot. The
	# cheapest armed ship comes before every other plan, and the store is
	# traded for that one (a team sat on 1,500 for 8 minutes, saving for a
	# big ship, until its Outpost fell; vision 23 Dec).
	if armed >= MIN_WARSHIPS:
		_had(econ)[t] = true
	elif _had(econ).has(t) and farmers > 0:
		var small := cheapest_armed(econ, t)
		_note(econ, t, "rebuilding: " + small)
		if small != "" and not _try(econ, t, small, true):
			_balance_stock(econ, t, small)
		return
	if armed >= MIN_WARSHIPS and _fund_survey(econ, t):
		return   # a beaten or hiding enemy: find it before the next big ship
	if farmers < FARMERS:
		_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), false)
		return
	var tier := 0
	for wt in WAR_TIERS:
		if minute >= wt[0]:
			tier = wt[1]
	# Bank for the tier's ship; only a team with almost no warships settles
	# for a smaller one. A rich team with a full fleet adds a farmer.
	var cat: String = WAR_CATEGORIES[(war + t) % WAR_CATEGORIES.size()]
	var list: Array = Designs.CATEGORIES.get(cat, [])
	if list.is_empty():
		return
	var top: int = mini(tier, list.size() - 1)
	_note(econ, t, "saving for " + str(list[top]) + " (" + str(int(econ.quote(t, list[top]).value)) + ")")
	if _try(econ, t, list[top], true):
		return
	_balance_stock(econ, t, list[top])
	# Saving too long (the material mix is wrong or income is thin): settle
	# for the next size down rather than sit on the bank.
	var since: Dictionary = econ.get_meta("team_bot_saving", {})
	if str(since.get(t, [""])[0]) != list[top]:
		since[t] = [list[top], econ.time]
		econ.set_meta("team_bot_saving", since)
	var stalled: bool = econ.time - float(since[t][1]) > SAVE_PATIENCE
	if war < MIN_WARSHIPS or stalled:
		for k in range(top - 1, -1, -1):
			if _try(econ, t, list[k], true):
				return
	elif farmers < FARMERS_RICH and war >= MIN_WARSHIPS + 2:
		_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), true)


## An enemy is beaten or in hiding and the deep survey is open: sell cargo for
## the Scrip it costs. True while the team saves for it.
static func _fund_survey(econ: Node, t: int) -> bool:
	var rules = econ.arena.get("match_rules")
	if rules == null or rules.get("survey") == null or econ.merchants == null:
		return false
	var short: float = rules.survey.bot_short(t)
	if short <= 0.0:
		return false
	_note(econ, t, "saving for a deep survey (%d Scrip short)" % ceili(short))
	var last: Dictionary = econ.get_meta("team_bot_trade", {})
	if econ.time - float(last.get(t, -99.0)) < TRADE_EVERY:
		return true
	for kind in ["ferrite", "volatiles"]:
		for b in econ.team_bases(t):
			var have: float = econ.store().count(b, kind)
			if have < 30.0:
				continue
			last[t] = econ.time
			econ.set_meta("team_bot_trade", last)
			# At least one full load: ever smaller sales never reach the price.
			var n: float = minf(have, maxf(SELL_LEAST, short * 1.6) / float(EconDefs.MATERIALS[kind].value))
			if econ.merchants.bot_trade(b, kind, n, "") > 0.0:
				return true
	return true


## Home systems are mostly Ferrite; recipes want about a third Volatiles by
## value. A bot team short of Volatiles trades surplus Ferrite at its home
## Exchange (merchants.bot_trade), like a human team hauling it there.
const TRADE_EVERY := 30.0
const SELL_LEAST := 100.0   # value of the smallest sale for a survey

static func _balance_stock(econ: Node, t: int, design: String) -> void:
	if econ.merchants == null:
		return
	var last: Dictionary = econ.get_meta("team_bot_trade", {})
	if econ.time - float(last.get(t, -99.0)) < TRADE_EVERY:
		return
	var need: Dictionary = econ.quote(t, design).cost
	var have: Dictionary = econ.team_refined(t)
	# Trade whichever way the next design is short (soak 2026-12-10: a team
	# sat on 700 Volatiles with no Ferrite for 30 min and never rebuilt).
	for pair in [["ferrite", "volatiles"], ["volatiles", "ferrite"]]:
		var sell: String = pair[0]
		var want: String = pair[1]
		var short: float = need.get(want, 0.0) - have.get(want, 0.0)
		var spare: float = have.get(sell, 0.0) - need.get(sell, 0.0)
		if short <= 0.0 or spare < 30.0:
			continue
		var base = null
		for b in econ.team_bases(t):
			if econ.store().count(b, sell) > 30.0:
				base = b
				break
		if base == null:
			continue
		last[t] = econ.time
		econ.set_meta("team_bot_trade", last)
		# Value ratio (Volatiles 2, Ferrite 1) plus the haul loss and margins.
		var ratio: float = float(EconDefs.MATERIALS[want].value) / float(EconDefs.MATERIALS[sell].value) * 1.6
		var n: float = minf(spare, short * ratio)
		var got: float = econ.merchants.bot_trade(base, sell, n, want)
		if got > 0.0:
			_note(econ, t, "traded %d %s for %d %s" % [int(n), sell, int(got), want])
		return


## Farming: the biggest farmer the team can pay in full, else the smallest
## whose flying core it can pay (prints grow as income arrives).
static func _order_best(econ: Node, t: int, list: Array, full_only: bool) -> void:
	for k in range(list.size() - 1, -1, -1):
		if _try(econ, t, list[k], true):
			return
	if not full_only and not list.is_empty():
		_try(econ, t, list[0], false)


static func _try(econ: Node, t: int, design: String, need_full: bool) -> bool:
	if not DesignLib.names().has(design):
		return false
	var q: Dictionary = econ.quote(t, design)
	if not q.ok or (need_full and not q.full):
		return false
	if econ.order_print(t, design, -1):
		econ.prints[-1]["bot"] = true
		econ.prints[-1]["bot_since"] = econ.time
		return true
	return false
