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
const WAR_CATEGORIES := ["Offensive", "Allrounder", "Defensive", "Offensive", "Allrounder"]
# Boarding ships are weak in a gunfight (soak 24 Dec: a team printed 8 Needles
# and lost them all), so a team buys only those its bots board with
# (BotBoard.SHIPS; at size S none): one warship in six (vision 24 Dec). Dev:
# --bots-buy-boarders=first buys them before all else. Whoever changes this or
# the boarders' aim runs tools/boarding_count.py: under a third of the ships
# lost may be lost to boarding.
static var BOARDING := true
const LAUNCH_AFTER := 75.0       # seconds without a new part before a stalled print launches with ghosts
const STORE_FULL := 0.8          # of what the store can hold of a material: enough to start a ship that costs more
const BOARD_PATIENCE := 600.0   # the same for a boarding ship: there is no smaller one that boards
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
		if arena.crew[p].team == t and BotBoard.person(arena.crew[p]) and not arena.RIDE:
			return false
	return true


static func _note(econ: Node, t: int, text: String) -> void:
	var n: Dictionary = econ.get_meta("team_bot_note", {})
	n[t] = text
	econ.set_meta("team_bot_note", n)


## Warships each team has bought by plan.
static func _bought(econ: Node) -> Dictionary:
	if not econ.has_meta("team_bot_bought"):
		econ.set_meta("team_bot_bought", {})
	return econ.get_meta("team_bot_bought")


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


## The kind of warship a team buys as its nth, at this size (0 S, 1 M, 2 L).
## n counts what it has bought, never what is alive: with that every ship lost
## or built changed the plan, and no boarding ship was ever finished (two whole
## matches of 24 Dec).
const BOARDS_AS := 3   # the boarding ship's place in each round of six
static func war_category(n: int, tier: int) -> String:
	var boards: Array = Designs.CATEGORIES["Boarding"]
	if BOARDING and boards[mini(tier, boards.size() - 1)] in BotBoard.SHIPS:
		if "--bots-buy-boarders=first" in OS.get_cmdline_user_args():
			return "Boarding" if n % 2 == 0 else WAR_CATEGORIES[(n / 2) % WAR_CATEGORIES.size()]
		n %= WAR_CATEGORIES.size() + 1
		if n == BOARDS_AS:
			return "Boarding"
		n -= int(n > BOARDS_AS)
	return WAR_CATEGORIES[n % WAR_CATEGORIES.size()]


static func _think(econ: Node, t: int) -> void:
	if econ.yard_of(t) == null:
		_note(econ, t, "no yard")
		return
	# One paid print at a time; a stalled one launches with ghosts.
	for j in econ.prints:
		if j.team != t or j.free:
			continue
		if int(j.get("bot_next", -1)) != int(j.next):
			j["bot_next"] = j.next
			j["bot_since"] = econ.time
		if j.started and j.next >= j.get("core", 0) and not j.get("launch", false):
			if econ.time - float(j.get("bot_since", econ.time)) > LAUNCH_AFTER:
				econ.launch_now(t, j.design)
		if str(j.get("short", "")) != "":
			var left := {}   # what the rest of it costs
			for c in j.costs.slice(j.next):
				EconDefs.add_to(left, c)
			_balance_stock(econ, t, left)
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
		if small != "":
			# In a shot-up Outpost it may not even hold that much: 240 Ferrite and
			# not a print more till the end (matches of 24 Dec).
			var cost: Dictionary = econ.quote(t, small).cost
			if not _try(econ, t, small, not _store_full(econ, t, cost)):
				_balance_stock(econ, t, cost)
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
	var bought := _bought(econ)
	var cat := war_category(int(bought.get(t, 0)) + t, tier)
	var list: Array = Designs.CATEGORIES.get(cat, [])
	if list.is_empty():
		return
	var top: int = mini(tier, list.size() - 1)
	_note(econ, t, "saving for " + str(list[top]) + " (" + str(int(econ.quote(t, list[top]).value)) + ")")
	var price: Dictionary = econ.quote(t, list[top]).cost
	if _try(econ, t, list[top], not _store_full(econ, t, price)):
		bought[t] = int(bought.get(t, 0)) + 1
		return
	_balance_stock(econ, t, price)
	# Saving too long (the material mix is wrong or income is thin): settle
	# for the next size down rather than sit on the bank.
	var since: Dictionary = econ.get_meta("team_bot_saving", {})
	if str(since.get(t, [""])[0]) != list[top]:
		since[t] = [list[top], econ.time]
		econ.set_meta("team_bot_saving", since)
	var stalled: bool = econ.time - float(since[t][1]) > (BOARD_PATIENCE if cat == "Boarding" else SAVE_PATIENCE)
	if war < MIN_WARSHIPS or stalled:
		if cat == "Boarding":
			list = Designs.CATEGORIES["Allrounder"]   # a smaller boarding ship boards nobody
		for k in range(top - 1, -1, -1):
			if _try(econ, t, list[k], true):
				if stalled:   # its turn is over; a ship bought because the fleet is gone does not end it
					bought[t] = int(bought.get(t, 0)) + 1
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

## What the store should hold for something that costs `need`: all of it, or,
## when it costs more than the store takes, the same mix as far as it fits (a
## frigate needs 1,600 to 2,100 Ferrite and an Outpost holds about 1,000: bot
## teams saved for one till the end of the match, soak 23 Dec).
static func _target(econ: Node, t: int, need: Dictionary) -> Dictionary:
	# All storages these materials could share, not the room left right now: with
	# Ferrite in every one of them no Volatiles fitted, the target shrank to what
	# was there, and nothing was traded or printed again (matches of 24 Dec).
	var zones := []
	for b in econ.team_bases(t):
		zones.append_array(econ.store().zones_for(b, need.keys()))
	zones.sort()
	zones.reverse()
	var share := 1.0
	while share > 0.05 and not _fits(zones, need, share):
		share -= 0.05
	if share < 1.0:
		share *= STORE_FULL
	var out := {}
	for k in need:
		out[k] = float(need[k]) * share
	return out


static func _fits(zones: Array, need: Dictionary, share: float) -> bool:
	var k := 0
	for kind in need:
		var left: int = Items.squares_for(kind, float(need[kind]) * share)
		while left > 0:
			if k >= zones.size():
				return false
			left -= int(zones[k])
			k += 1
	return true


## The price does not fit the store, and the store holds its share of it: time
## to start the print, which is paid part by part as income comes in.
static func _store_full(econ: Node, t: int, need: Dictionary) -> bool:
	var target := _target(econ, t, need)
	var have: Dictionary = econ.team_refined(t)
	return need.keys().any(func(k): return target[k] < float(need[k]) - 0.5) \
			and need.keys().all(func(k): return float(have.get(k, 0.0)) >= target[k])


static func _balance_stock(econ: Node, t: int, price: Dictionary) -> void:
	if econ.merchants == null:
		return
	var last: Dictionary = econ.get_meta("team_bot_trade", {})
	if econ.time - float(last.get(t, -99.0)) < TRADE_EVERY:
		return
	var need := _target(econ, t, price)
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
