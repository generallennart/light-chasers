class_name HomeMarket
extends RefCounted
## Money by itself, and more for everyone who is home (G, 23 Dec 2026: "Each
## team has a passive generation and you can sell stuff for it or buy stuff
## with it (with limits and always at quite a loss). You passively generate
## more when not out and about."). Plan: specs/passive-money-plan.md.
##
## Replaces the material trickle (EconDefs.BASE_INCOME_PER_MIN): a team with a
## working dock earns Scrip, plus some for each person at home. Its base trades
## Ferrite and Volatiles for Scrip at a loss, a limited amount per minute; an
## Exchange (merchants.gd) is always the better price: while this is on, it
## asks EXCHANGE_MAX of value at most and pays between
## EXCHANGE_MIN and EXCHANGE_PAYS_MAX.
##
## On since v0.21 (G 28 Dec 2026); Net.settings.passive_money = false or
## --off=passive_money switch it off. Only in
## matches with Exchanges (the Scrip purse lives in Merchants).
## Host-authoritative; clients read the snapshot ("home").

const TEAM_PER_MIN := 60.0      # Scrip per team: 110 was twice what two miners bring home (QA with 2 and 4 people, 28 Dec)
const HOME_PER_MIN := 25.0      # Scrip per person at home: 75 to 80 % of a miner (QA, 28 Dec)
const HOME_AFTER := 10.0        # seconds at home before it counts
const BUY_AT := 1.5             # the base charges 150 % of value...
const SELL_AT := 0.5            # ...and pays 50 %
const EXCHANGE_MAX := 1.4       # one rule to remember (vision, 23 Dec): home is handy,
const EXCHANGE_MIN := 0.55      # the Exchange is the better deal, whatever it wants or has too much of
const EXCHANGE_PAYS_MAX := 1.3  # ...but never so much that base goods sell there at a profit
const FLOW_PER_MIN := 120.0     # value the market takes in and hands out per minute, each way
const FLOW_MAX := 600.0         # ...and saves up at most
const GOODS := ["ferrite", "volatiles"]
const STEP := 50.0              # units per click

var econ: Node
var home_for := {}              # peer -> seconds at home so far
var can_sell := {}              # team -> value the market can still hand out
var can_take := {}              # team -> value it can still take in
var extra_home := {}            # soak only: team -> this many more people at home
var soak_rate := HOME_PER_MIN   # soak only: try another rate per person
var _greeted := {}              # peer -> true


static func switched_on() -> bool:
	return bool(Net.settings.get("passive_money", true))


func _init(the_econ: Node) -> void:
	econ = the_econ
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--soak-home-rate="):
			soak_rate = float(a.get_slice("=", 1))
		if a.begins_with("--soak-home="):
			for t in 8:
				extra_home[t] = int(a.trim_prefix("--soak-home="))


static func price(kind: String, buy: bool) -> float:
	return float(EconDefs.MATERIALS[kind].value) * (BUY_AT if buy else SELL_AT)


## The base that earns and trades: the team's first one with a working dock.
func base_of(team: int) -> Node:
	for b in econ.team_bases(team):
		if b.count_alive("dock") > 0:
			return b
	return null


## Home = on foot in your base, sitting or walking in a ship docked at it, or
## waiting to wake up. Nothing in a fight counts. What you do there makes no
## difference (designing earns the same).
func is_home(peer: int) -> bool:
	var c: Dictionary = econ.arena.crew.get(peer, {})
	if c.is_empty():
		return false
	var b := base_of(c.team)
	if b == null or b.battle_left > 0.0:
		return false
	if float(c.get("dead", 0.0)) > 0.0:
		return true
	var id := int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0))
	var s = econ.arena.ships.get(id)
	if s == null or not s.alive or s.team != c.team or bool(c.get("eva", false)):
		return false
	if econ.is_base(s):
		return s.battle_left <= 0.0
	return s.battle_left <= 0.0 and econ.docked_base(s) != null


## Peers of a team that earn right now.
func at_home(team: int) -> Array:
	var out := []
	for p in home_for:
		if home_for[p] >= HOME_AFTER and int(econ.arena.crew.get(p, {}).get("team", -1)) == team:
			out.append(p)
	out.sort()
	return out


func per_min(team: int) -> float:
	return TEAM_PER_MIN + soak_rate * (at_home(team).size() + int(extra_home.get(team, 0))) if base_of(team) != null else 0.0


func _fights(peer: int) -> bool:
	var c: Dictionary = econ.arena.crew.get(peer, {})
	var s = econ.arena.ships.get(int(c.get("ship", 0)), econ.arena.ships.get(int(c.get("walk", 0))))
	if s == null and float(c.get("dead", 0.0)) > 0.0:   # dead: the ship they wait for (vision, 29 Dec)
		s = econ.arena.ships.get(int(c.get("last_ship", 0)))
	return s != null and ShipSystems.in_fight(s, econ.arena)


func step(delta: float) -> void:
	for p in home_for.keys():
		if not econ.arena.crew.has(p):
			home_for.erase(p)
	for p in econ.arena.crew:
		if not is_home(p):
			home_for.erase(p)
			continue
		home_for[p] = float(home_for.get(p, 0.0)) + delta
		if home_for[p] >= HOME_AFTER and not _greeted.has(p) and not _fights(p):   # not into a raid (vision, 28 Dec)
			_greeted[p] = true
			econ._tell(p, "HOME: you earn %d Scrip a minute for your team" % int(HOME_PER_MIN))
	for t in econ.players_seen.size():
		can_sell[t] = minf(FLOW_MAX, left_to_buy(t) + FLOW_PER_MIN / 60.0 * delta)
		can_take[t] = minf(FLOW_MAX, left_to_sell(t) + FLOW_PER_MIN / 60.0 * delta)
		var got := per_min(t) / 60.0 * delta
		if got > 0.0:
			econ.merchants.add_scrip(t, got)
			econ._count(t, "home_scrip", got)
			if econ.team_bots_on and TeamBot._is_bot_team(econ.arena, t):
				_bot_buy(t)


func left_to_buy(team: int) -> float:
	return float(can_sell.get(team, FLOW_MAX))


func left_to_sell(team: int) -> float:
	return float(can_take.get(team, FLOW_MAX))


## Buys up to n units into the base, as far as Scrip, the market and the room
## allow. Returns units bought.
func buy(team: int, kind: String, n: float) -> float:
	var b := base_of(team)
	if b == null or not kind in GOODS or not n > 0.0:
		return 0.0
	var worth: float = EconDefs.MATERIALS[kind].value
	n = minf(n, minf(econ.merchants.team_scrip(team) / price(kind, true), left_to_buy(team) / worth))
	n = floorf(minf(n, econ.store().room_for(b, kind)) + 0.001)
	if n <= 0.0:
		return 0.0
	var got: float = econ.store().put(b, kind, n)
	econ.merchants.add_scrip(team, -got * price(kind, true))
	can_sell[team] = left_to_buy(team) - got * worth
	econ._count(team, "home_bought", got * worth)
	return got


## Sells up to n units out of the team's bases. Returns Scrip earned.
func sell(team: int, kind: String, n: float) -> float:
	if base_of(team) == null or not kind in GOODS or not n > 0.0:
		return 0.0
	var worth: float = EconDefs.MATERIALS[kind].value
	n = floorf(minf(n, left_to_sell(team) / worth) + 0.001)
	var got := 0.0
	for b in econ.team_bases(team):
		if got < n:
			got += econ.store().take(b, kind, n - got)
	var pay := got * price(kind, false)
	econ.merchants.add_scrip(team, pay)
	can_take[team] = left_to_sell(team) - got * worth
	econ._count(team, "home_sold", got * worth)
	return pay


## What the store lacks for a cost, and what that costs here:
## {units: {kind: n}, value, scrip}.
static func rest_of(have: Dictionary, cost: Dictionary) -> Dictionary:
	var out := {"units": {}, "value": 0.0, "scrip": 0.0}
	for m in cost:
		var n := ceilf(float(cost[m]) - float(have.get(m, 0.0)) - 0.001)
		if n > 0.0 and m in GOODS:
			out.units[m] = n
			out.value += n * float(EconDefs.MATERIALS[m].value)
			out.scrip += n * price(m, true)
	return out


## How much of `lack` ({kind: units}) can be had now: `first` (what the yard
## stands still for) before the rest, or an even share of each with "".
## {units, scrip, why}. `room` = units of a kind the store still takes. `why` is
## said when nothing can be had at all.
static func to_be_had(lack: Dictionary, first: String, scrip: float, market: float, room: Callable) -> Dictionary:
	var out := {"units": {}, "scrip": 0.0, "why": ""}
	var kinds: Array = lack.keys().filter(func(k): return k in GOODS and lack[k] > 0.0)
	kinds.sort_custom(func(a, b): return a == first and b != first)
	var worth_all := 0.0
	for m in kinds:
		worth_all += float(lack[m]) * EconDefs.MATERIALS[m].value
	var share := 1.0 if first != "" else clampf(minf(market, scrip / BUY_AT) / maxf(worth_all, 0.01), 0.0, 1.0)
	for m in kinds:
		var worth: float = EconDefs.MATERIALS[m].value
		var n := floorf(minf(minf(float(lack[m]) * share, room.call(m)), minf((scrip - out.scrip) / price(m, true), market / worth)) + 0.001)
		if n >= 1.0:
			out.units[m] = n
			out.scrip += n * price(m, true)
			market -= n * worth
		elif out.why == "":
			out.why = "store is full: sell some" if room.call(m) < 1.0 else "too little Scrip: mine or sell" if scrip - out.scrip < price(m, true) else "market is empty: mine it"
	if not out.units.is_empty():
		out.why = ""
	return out


## Said in flight behind "waits for 180 Volatiles", only while the team can pay
## and the market holds it: a fact, nothing is bought by itself (vision 28 Dec).
static func offer_words(kind: String, units: float, scrip: float, home: Array) -> String:
	var asks := ceilf(units * price(kind, true)) if kind in GOODS else 0.0
	if asks <= 0.0 or home.is_empty() or float(home[0]) <= 0.0 or scrip < asks or float(home[2]) < units * EconDefs.MATERIALS[kind].value:
		return ""
	return "  ·  the yard sells %s for %s Scrip" % ["them" if Items.label(kind).ends_with("s") else "it", Items.num(asks)]


## Buys what a frame in the yard still lacks, as far as it can be had. Returns the units.
func buy_lack(team: int, lack: Dictionary, first: String) -> Dictionary:
	var b := base_of(team)
	if b == null:
		return {}
	var got := {}
	var can := to_be_had(lack, first, econ.merchants.team_scrip(team), left_to_buy(team), func(m): return econ.store().room_for(b, m))
	for m in can.units:
		var n := buy(team, m, can.units[m])
		if n > 0.0:
			got[m] = n
	return got


## BUY THE REST: everything a ship still needs, or as much as can be had.
## Returns the value bought.
func buy_rest(team: int, design: String) -> float:
	var rest := rest_of(econ.team_refined(team), econ.quote(team, design).cost)
	var got := 0.0
	for m in rest.units:
		got += buy(team, m, rest.units[m]) * float(EconDefs.MATERIALS[m].value)
	return got


## A team of bots spends its Scrip as it comes, on what its store is shorter
## of; the split is that of the starting bank. (Its Exchange trade evens out
## the rest, TeamBot._balance_stock.)
func _bot_buy(team: int) -> void:
	if econ.merchants.team_scrip(team) - TeamBot.scrip_kept(econ, team) < 60.0:
		return
	var have: Dictionary = econ.team_refined(team)
	var f: float = have.get("ferrite", 0.0) / EconDefs.START_FERRITE_SHARE
	var v: float = have.get("volatiles", 0.0) * EconDefs.MATERIALS.volatiles.value / (1.0 - EconDefs.START_FERRITE_SHARE)
	var first := "ferrite" if f <= v else "volatiles"
	if buy(team, first, 20.0) <= 0.0:
		buy(team, "volatiles" if first == "ferrite" else "ferrite", 20.0)


## For the economy snapshot: per team [Scrip a minute from the base, peers at
## home, value the market can still sell, value it can still take].
func snapshot() -> Dictionary:
	var out := {}
	for t in econ.players_seen.size():
		out[t] = [TEAM_PER_MIN if base_of(t) != null else 0.0, at_home(t), floorf(left_to_buy(t)), floorf(left_to_sell(t))]
	return out
