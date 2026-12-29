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
## A bot team buys an antimatter warhead (vision 24 Dec): never before this minute,
## only from a store this full, one at a time as people do, so it costs no ship.
## Whom it fires at: Warhead.bot_wants. Dev: --bots-warhead-minute=N.
const WARHEAD_MINUTE := 20.0
const WARHEAD_STORE := 0.8
const WARHEAD_TRIP := 360.0   # so long it keeps the money while the ship flies to the dock and it trades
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


## corvette: no shuttles, which count half in a raid.
static func cheapest_armed(econ: Node, t: int, corvette := false) -> String:
	var best := ""
	var least := INF
	for cat in WAR_CATEGORIES:
		for n in Designs.CATEGORIES.get(cat, []):
			if corvette and DesignLib.class_of(DesignLib.get_design(n).cells) in ["Shuttle", DesignLib.CLASS_BELOW]:
				continue
			var v: float = econ.quote(t, n).value
			if v < least and _lives(econ, t, n) and _shoots(DesignLib.get_design(n).cells.map(func(c): return c[0])):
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
	_watch_stock(econ, t)
	if econ.yard_of(t) == null:
		_note(econ, t, "no yard")
		return
	if GrowBench.on() and GrowBench.think(econ, t):
		return
	var kept := _think_warhead(econ, t)
	# One paid print at a time; a stalled one launches with ghosts.
	for j in econ.prints:
		if j.team != t or j.free:
			continue
		if int(j.get("bot_next", -1)) != int(j.next):
			j["bot_next"] = j.next
			j["bot_since"] = econ.time
		if j.started and j.next >= j.get("core", 0) and not j.get("launch", false):
			# (Not into a wind that eats it: its shield is built first.)
			if econ.time - float(j.get("bot_since", econ.time)) > LAUNCH_AFTER and not _eaten_so_far(econ, t, j):
				econ.launch_now(t, j.design)
		if str(j.get("short", "")) != "":
			var left := {}   # what the rest of it costs
			for c in j.costs.slice(j.next):
				EconDefs.add_to(left, c)
			_balance_stock(econ, t, left)
		_note(econ, t, "printing " + str(j.design))
		return
	if kept:
		_note(econ, t, "a warhead for %s" % econ.arena.ships[econ.get_meta("bot_war")[t].ship].display_name())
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
	var rules = econ.arena.get("match_rules")
	if armed > 0 and farmers > 0 and rules != null and rules.saves_up(t):
		# Too poor for a raid: corvettes, one after the other, until it is one.
		var next := cheapest_armed(econ, t, true)
		var price: Dictionary = econ.quote(t, next).cost
		_note(econ, t, "saving up for a raid: " + next)
		if _try(econ, t, next, not _store_full(econ, t, price)):
			return
		_balance_stock(econ, t, price)
		if _stuck(econ, t):   # what is left of the store never holds a corvette's reactor
			_try(econ, t, cheapest_armed(econ, t), false)
		return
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
		var turned := StrangeWarn.eats_print(econ.arena, econ.yard_of(t), {"cells": []})
		_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), turned)
		if not turned:
			return
		# Only the dearest miner has a shield: a cheap shielded warship comes before it.
		if econ.prints.any(func(j): return j.team == t and not j.free):
			return
	var tier := 0
	for wt in WAR_TIERS:
		if minute >= wt[0]:
			tier = wt[1]
	# Bank for the tier's ship; only a team with almost no warships settles
	# for a smaller one. A rich team with a full fleet adds a farmer.
	var bought := _bought(econ)
	var cat := war_category(int(bought.get(t, 0)) + _start(econ), tier)
	var list: Array = Designs.CATEGORIES.get(cat, [])
	if _warheads_now(econ) and tier == 2 and war >= MIN_WARSHIPS and (war + _start(econ)) % 2 == 0 and launcher_ship(econ, t) == null:
		list = Designs.CATEGORIES["Scouting"]   # one ship that can carry a warhead (Watchtower)
	list = _living(econ, t, list)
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
			list = _living(econ, t, Designs.CATEGORIES["Allrounder"])   # a smaller boarding ship boards nobody
		for k in range(top - 1, -1, -1):
			if _try(econ, t, list[k], true):
				if stalled:   # its turn is over; a ship bought because the fleet is gone does not end it
					bought[t] = int(bought.get(t, 0)) + 1
				return
	elif farmers < FARMERS_RICH and war >= MIN_WARSHIPS + 2:
		_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), true)


## Where the bots' shopping list begins: another place in every galaxy, the same for
## all teams in it (BLUE always began with another ship than RED, 29 Dec).
static func _start(econ: Node) -> int:
	var g = econ.arena.get("galaxy")
	return posmod(hash([int(g.data.get("seed", 0)), "list"]), 12) if g != null and g.built else 0


static func _warheads_now(econ: Node) -> bool:
	var from := WARHEAD_MINUTE
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bots-warhead-minute="):
			from = float(a.trim_prefix("--bots-warhead-minute="))
	return WarheadDock.on() and econ.time >= from * 60.0


## A flying ship of the team with an empty large launcher nothing stands over.
static func launcher_ship(econ: Node, t: int) -> Node:
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		if s.alive and s.team == t and not econ.is_base(s) and not econ.is_parked(id) and _launcher_seat(s) != "":
			return s
	return null


static func _launcher_seat(s: Node) -> String:
	for i in s.types.size():
		if Warhead.fits(s, i) and WarheadDock.launcher(s, s.seat_of[i]) == i:
			return s.seat_of[i]
	return ""


## How full the team's stores are, all bases together.
static func store_share(econ: Node, t: int) -> float:
	var used := 0.0
	var all := 0.0
	for b in econ.team_bases(t):
		used += econ.store().fill(b)
		all += econ.store().squares_total(b)
	return used / maxf(1.0, all)


## Is this ship on its way to the dock for a warhead, or waiting there for it?
static func loads_warhead(econ: Node, s: Node) -> bool:
	return int(econ.get_meta("bot_war", {}).get(s.team, {}).get("ship", 0)) == s.ship_id


## Sends one ship to the dock when the store is that full, and buys there. True
## while the team keeps the money for it.
static func _think_warhead(econ: Node, t: int) -> bool:
	var all: Dictionary = econ.get_meta("bot_war", {})
	econ.set_meta("bot_war", all)
	if econ.war.orders.has(t):
		return false   # paid: the ship waits at the dock until it is loaded
	var rest: Dictionary = econ.get_meta("bot_war_rest", {})
	econ.set_meta("bot_war_rest", rest)
	var s: Node = null
	if not econ.war.sold.has(t):
		if all.has(t):
			s = econ.arena.ships.get(all[t].ship)
			if s == null or not s.alive or _launcher_seat(s) == "" or econ.time - all[t].since > WARHEAD_TRIP:
				s = null
				rest[t] = econ.time + WARHEAD_TRIP   # it did not work out: ships first
		elif _warheads_now(econ) and econ.time >= float(rest.get(t, 0.0)) and store_share(econ, t) >= WARHEAD_STORE \
				and not econ.prints.any(func(j): return j.team == t and not j.free):   # a print eats what is traded for (matches of 24 Dec)
			s = launcher_ship(econ, t)
	if s == null:
		all.erase(t)
		return false
	if not all.has(t):
		all[t] = {"ship": s.ship_id, "since": econ.time}
	# A store full of Ferrite alone pays for none (whole matches of 24 Dec: 100 %
	# full with a launcher at hand for 20 min, and not one was bought).
	if not econ.team_can_pay(t, WarheadDock.cost()):
		_balance_stock(econ, t, WarheadDock.cost())
		return true
	econ.war.press(s, _launcher_seat(s), 0)   # does nothing away from the dock
	return not econ.war.orders.has(t)


## Scrip a team of bots keeps for the deep survey it wants: its home market
## bought ore with that money as fast as it came in (28 Dec).
static func scrip_kept(econ: Node, t: int) -> float:
	var saves: Array = econ.get_meta("bot_survey", {}).get(t, [0.0, 0.0])
	return saves[0] if econ.time - saves[1] < SAVES_FOR else 0.0


## An enemy is beaten or in hiding and the deep survey is open: sell cargo for
## the Scrip it costs. True while the team saves for it.
static func _fund_survey(econ: Node, t: int) -> bool:
	var rules = econ.arena.get("match_rules")
	if rules == null or rules.get("survey") == null or econ.merchants == null:
		return false
	var saves: Dictionary = econ.get_meta("bot_survey", {})
	saves[t] = [rules.survey.bot_price(t), econ.time]
	econ.set_meta("bot_survey", saves)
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
const SAVES_FOR := 60.0     # s a team keeps its Scrip after it last wanted a survey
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
## Nothing has come in or gone out for this long: waiting for more is waiting for
## ever (map 8 of 29 Dec: refinery gone, ore in the rooms, 240 Ferrite and 160
## Volatiles for 33 minutes, two miners with full holds and the income lost). So
## the ship is started with what there is, or the smallest armed one instead,
## and the income pays the rest.
## Only a good deal more than there was is hope: the team's own trips take jump fuel out
## and 20 Volatiles come in again, up and down for ever (v0.23, seed 4), or 20 Ferrite
## every minute and a half kept a team without one armed ship waiting for seven minutes.
const STUCK := 90.0   # s
const HOPE := 50.0    # so much more of one material within that time
const SPENT := 100.0  # gone at one look: something was paid, not a jump tank filled
static func _stuck(econ: Node, t: int) -> bool:
	var seen: Dictionary = econ.get_meta("team_bot_stock", {})
	return seen.has(t) and econ.time - float(seen[t][1]) > STUCK


## At every thought: [the stock to beat, since when, the stock at the last look].
static func _watch_stock(econ: Node, t: int) -> void:
	var seen: Dictionary = econ.get_meta("team_bot_stock", {})
	econ.set_meta("team_bot_stock", seen)
	var have: Dictionary = econ.team_refined(t)
	# A ship being paid for takes all that comes in: the clock starts after it.
	if not seen.has(t) or econ.prints.any(func(j): return j.team == t and not j.free) \
			or have.keys().any(func(k): return float(have[k]) - float(seen[t][0].get(k, 0.0)) >= HOPE) \
			or seen[t][2].keys().any(func(k): return float(seen[t][2][k]) - float(have.get(k, 0.0)) > SPENT):
		seen[t] = [have.duplicate(), econ.time, have.duplicate()]
	seen[t][2] = have.duplicate()


static func _store_full(econ: Node, t: int, need: Dictionary) -> bool:
	if _stuck(econ, t):
		return true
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
		# At least one full load: ever smaller trades left a team three Ferrite
		# short of its first warship for minutes.
		var n: float = minf(spare, maxf(short * ratio, SELL_LEAST / float(EconDefs.MATERIALS[sell].value)))
		var got: float = econ.merchants.bot_trade(base, sell, n, want)
		if got > 0.0:
			_note(econ, t, "traded %d %s for %d %s" % [int(n), sell, int(got), want])
		return


## Farming: the biggest farmer the team can pay in full, else the smallest
## whose flying core it can pay (prints grow as income arrives).
static func _order_best(econ: Node, t: int, list: Array, full_only: bool) -> void:
	list = _living(econ, t, list)
	for k in range(list.size() - 1, -1, -1):
		if _try(econ, t, list[k], true):
			return
	if not full_only and not list.is_empty():
		_try(econ, t, list[0], false)


## In a home whose wind eats ships (strange matter) a bot buys only what has a shield
## (vision, 29 Dec).
static func _lives(econ: Node, t: int, design: String) -> bool:
	return not StrangeWarn.eats_print(econ.arena, econ.yard_of(t), DesignLib.get_design(design), float(econ.quote(t, design).time))


## A print as far as it is built would leave the yard without a shield, into that wind.
static func _eaten_so_far(econ: Node, t: int, j: Dictionary) -> bool:
	var built: Array = []
	for i in j.order.slice(0, j.next):
		if i >= 0:
			built.append(j.data.cells[i])
	return StrangeWarn.eats_print(econ.arena, econ.yard_of(t), {"cells": built})


static func _living(econ: Node, t: int, list: Array) -> Array:
	return list.filter(func(n): return _lives(econ, t, n))


static var _stopped := {}   # design -> has a must-fix fault; presets never change


static func stopped(design: String) -> bool:
	if not _stopped.has(design):
		_stopped[design] = DesignLib.check(DesignLib.get_design(design)).issues.any(func(it): return it.sev == DesignLib.STOP)
	return _stopped[design]


static func _try(econ: Node, t: int, design: String, need_full: bool) -> bool:
	# Ready-made ships only, and never through a STOP: a person may say "Print
	# anyway", a bot has nobody to say it (vision 29 Dec).
	if not DesignLib.is_preset(design) or stopped(design) or not _lives(econ, t, design):
		return false
	var q: Dictionary = econ.quote(t, design)
	if not q.ok or (need_full and not q.full):
		return false
	if econ.order_print(t, design, -1):
		econ.prints[-1]["bot"] = true
		econ.prints[-1]["bot_since"] = econ.time
		return true
	return false
