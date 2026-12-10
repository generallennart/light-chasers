class_name Merchants
extends RefCounted
## NPC merchant stations (G via vision, 2026-12-09, Q20 A: "NPC trade and
## quests"). One station in some neutral systems (galaxy_gen "merchant").
##
## Fly within DOCK_RANGE of a station and press Y: sell what your ship
## carries for Scrip, buy materials and ammo into your ship's storage (it
## still has to be flown home: traders are raid targets). Each station wants
## one material (pays more) and has one it sells cheap, so trade routes
## exist. Prices drift with what teams sell and buy there.
##
## Contracts (quests): each station offers up to MAX_QUESTS at a time.
##   deliver: bring N of its wanted material, first team to dock with it wins
##   bounty:  destroy N pirate ships in its system
## Scrip is the one abstract currency (bible); it lives per team.
##
## Host-authoritative. Clients see stations, prices and contracts in the
## economy snapshot ("merchants") and trade through Economy RPCs.

const RARE_PREMIUM := 1.8         # rare matter sells far above its value (G: pays off hugely)
const DOCK_RANGE := 260.0          # metres from the station centre
const SELL_SHARE := 0.75           # a station pays 75% of value...
const BUY_MARKUP := 1.30           # ...and charges 130%
const ORE_SHARE := 0.6             # ore sells for 60% of the refined price
const WANT_FACTOR := 1.40          # its wanted material: pays 40% more
const CHEAP_FACTOR := 0.80         # its cheap material: sells 20% cheaper
const DEMAND_PER_VALUE := 1.0 / 3000.0   # demand moves this much per value traded
const DEMAND_RECOVER_PER_MIN := 0.04
const MAX_QUESTS := 2
const QUEST_LIFE := 480.0          # seconds a contract stays open
const QUEST_GAP := 90.0            # seconds before a new contract replaces a done one
const BOUNTY_PER_PIRATE := 120.0
const BOUNTY_RANGE := 1500.0       # nearest team ship this close gets the credit

## What stations trade, and in what step (one button press).
const GOODS := ["ferrite", "volatiles", "ferrite_ore", "volatiles_ore", "shell", "rocket", "heavy_metals", "neutronium", "exotics", "axion_condensate", "antimatter", "strange_matter"]
const MATERIALS := ["ferrite", "volatiles"]

var econ: Node
var stations: Array = []    # [{sys, name, pos, want, cheap, demand {kind: d}, quests [..], next_quest}]
var scrip: Dictionary = {}  # team -> Scrip
var _next_quest_id := 1
var _rng := RandomNumberGenerator.new()


func _init(the_econ: Node) -> void:
	econ = the_econ


## Builds the stations once the galaxy exists (host).
func setup(galaxy: Node, seed_value: int) -> void:
	stations.clear()
	_rng.seed = seed_value * 7 + 11
	for k in galaxy.system_count():
		var s: Dictionary = galaxy.system(k)
		if not s.get("merchant", false) or not s.has("station"):
			continue
		var want: String = MATERIALS[_rng.randi_range(0, 1)]
		var cheap: String = MATERIALS[1 - MATERIALS.find(want)]
		var st := {"sys": k, "name": "%s Exchange" % s.name, "pos": galaxy.to_world(k, s.station),
			"want": want, "cheap": cheap, "demand": {}, "quests": [], "next_quest": 0.0}
		for g in GOODS:
			st.demand[g] = 1.0
		stations.append(st)


func team_scrip(team: int) -> float:
	return float(scrip.get(team, 0.0))


func add_scrip(team: int, n: float) -> void:
	scrip[team] = team_scrip(team) + n


## The station a ship is docked at, or -1.
func docked(ship: Node) -> int:
	for k in stations.size():
		if ship.global_position.distance_to(stations[k].pos) <= DOCK_RANGE:
			return k
	return -1


func _factor(st: Dictionary, kind: String) -> float:
	var m := Items.material(kind)
	var f := 1.0
	if m == st.want:
		f = WANT_FACTOR
	elif m == st.cheap:
		f = CHEAP_FACTOR
	if Items.is_ore(kind):
		f *= ORE_SHARE
	if Items.is_rare(kind):
		f *= RARE_PREMIUM
	return f


func _base_value(kind: String) -> float:
	var m := Items.material(kind)
	if m != "":
		return float(EconDefs.MATERIALS[m].value)
	if kind == "shell":
		return EconDefs.value_of(EconDefs.AMMO.cannon.cost)
	if kind == "rocket":
		return EconDefs.value_of(EconDefs.AMMO.rocket.cost)
	return float(Items.KINDS.get(kind, {}).get("value", 0.0))


## Scrip a station pays for one unit.
func sell_price(k: int, kind: String) -> float:
	var st: Dictionary = stations[k]
	return _base_value(kind) * _factor(st, kind) * SELL_SHARE * st.demand.get(kind, 1.0)


## Scrip a station charges for one unit (no ore for sale).
func buy_price(k: int, kind: String) -> float:
	if Items.is_ore(kind) or Items.is_rare(kind):
		return 0.0   # no ore and no rare matter for sale: you find it
	var st: Dictionary = stations[k]
	var f := _factor(st, kind)
	# Its wanted material is scarce there: it sells it dear, the cheap one cheap.
	return _base_value(kind) * f * BUY_MARKUP * (2.0 - st.demand.get(kind, 1.0))


## Sells up to n of a kind from the ship's storage. Returns Scrip earned.
func sell(ship: Node, kind: String, n: float) -> float:
	var k := docked(ship)
	if k < 0 or not kind in GOODS:
		return 0.0
	var got: float = econ.store().take(ship, kind, n)
	if got <= 0.0:
		return 0.0
	var pay := got * sell_price(k, kind)
	add_scrip(ship.team, pay)
	_move_demand(k, kind, -got)
	econ._count(ship.team, "sold", pay)
	_turn_in(ship)
	return pay


## Buys up to n of a kind into the ship's storage, as far as Scrip and room
## allow. Returns units bought.
func buy(ship: Node, kind: String, n: float) -> float:
	var k := docked(ship)
	if k < 0 or not kind in GOODS or Items.is_ore(kind) or Items.is_rare(kind):
		return 0.0
	var price := buy_price(k, kind)
	if price <= 0.0:
		return 0.0
	var can: float = minf(n, floorf(team_scrip(ship.team) / price + 0.0001))
	can = minf(can, econ.store().room_for(ship, kind))
	if can <= 0.0:
		return 0.0
	var got: float = econ.store().put(ship, kind, can)
	add_scrip(ship.team, -got * price)
	_move_demand(k, kind, got)
	econ._count(ship.team, "bought", got * price)
	return got


## Bot teams only (TeamBot): a hauler run to the Exchange in the base's own
## system, abstracted. Sells `n` of one kind from the base store and buys
## another with the Scrip, losing BOT_HAUL_LOSS on the way (the trip a
## human team would fly). Returns units bought.
const BOT_HAUL_LOSS := 0.15
const BOT_HAUL_LOSS_PER_JUMP := 0.08

func bot_trade(base: Node, sell_kind: String, n: float, buy_kind: String) -> float:
	var g = econ.arena.get("galaxy")
	if g == null:
		return 0.0
	# The nearest Exchange by jumps; each jump on the way costs more of the
	# load (a longer, riskier haul).
	var here: int = g.system_of(base.global_position)
	var k := -1
	var hops := 99
	for i in stations.size():
		var h: int = 0 if int(stations[i].sys) == here else g.route(here, int(stations[i].sys)).size()
		if int(stations[i].sys) != here and h == 0:
			continue   # unreachable
		if h < hops:
			hops = h
			k = i
	if k < 0:
		return 0.0
	var got: float = econ.store().take(base, sell_kind, n)
	if got <= 0.0:
		return 0.0
	var loss := minf(0.6, BOT_HAUL_LOSS + BOT_HAUL_LOSS_PER_JUMP * hops)
	var pay := got * sell_price(k, sell_kind) * (1.0 - loss)
	_move_demand(k, sell_kind, -got)
	econ._count(base.team, "sold", pay)
	var price := buy_price(k, buy_kind)
	var can: float = minf(floorf(pay / price), econ.store().room_for(base, buy_kind))
	var bought: float = econ.store().put(base, buy_kind, can) if can > 0.0 else 0.0
	add_scrip(base.team, pay - bought * price)
	_move_demand(k, buy_kind, bought)
	econ._count(base.team, "bought", bought * price)
	return bought


func _move_demand(k: int, kind: String, units: float) -> void:
	var d: float = stations[k].demand.get(kind, 1.0)
	d += units * _base_value(kind) * DEMAND_PER_VALUE
	stations[k].demand[kind] = clampf(d, 0.4, 1.6)


# --- Contracts ---------------------------------------------------------------------

func _new_quest(k: int, now: float) -> Dictionary:
	var st: Dictionary = stations[k]
	var id := _next_quest_id
	_next_quest_id += 1
	if _rng.randf() < 0.6:
		var n: float = [45.0, 90.0, 135.0][_rng.randi_range(0, 2)]
		var reward := roundf(n * _base_value(st.want) * 2.2)
		return {"id": id, "kind": "deliver", "item": st.want, "n": n, "reward": reward, "until": now + QUEST_LIFE,
			"text": "Deliver %d %s here" % [int(n), Items.label(st.want)]}
	var count := _rng.randi_range(2, 3)
	return {"id": id, "kind": "bounty", "n": float(count), "done": {}, "reward": BOUNTY_PER_PIRATE * count, "until": now + QUEST_LIFE,
		"text": "Destroy %d pirate ships in %s" % [count, econ.arena.galaxy.system(st.sys).name]}


func step(delta: float, now: float) -> void:
	for k in stations.size():
		var st: Dictionary = stations[k]
		for g in st.demand:
			st.demand[g] = move_toward(st.demand[g], 1.0, DEMAND_RECOVER_PER_MIN / 60.0 * delta)
		st.quests = st.quests.filter(func(q): return q.until > now)
		if st.quests.size() < MAX_QUESTS and now >= st.next_quest:
			st.quests.append(_new_quest(k, now))
			st.next_quest = now + QUEST_GAP


## A docked ship carrying a delivery contract's goods hands them in.
func _turn_in(ship: Node) -> void:
	var k := docked(ship)
	if k < 0:
		return
	for q in stations[k].quests.duplicate():
		if q.kind == "deliver" and econ.store().count(ship, q.item) + 0.001 >= q.n:
			econ.store().take(ship, q.item, q.n)
			add_scrip(ship.team, q.reward)
			econ._count(ship.team, "contracts", 1)
			stations[k].quests.erase(q)
			stations[k].next_quest = econ.time + QUEST_GAP
			econ._tell_team(ship.team, "CONTRACT DONE: %s  +%d Scrip" % [q.text, int(q.reward)])


## Docked ships hand in deliveries on their own (host, each tick).
func auto_turn_in() -> void:
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		if s.alive and not econ.is_base(s) and docked(s) >= 0:
			_turn_in(s)


## A pirate died: the nearest team ship in range earns bounty progress.
func on_pirate_killed(p: Node) -> void:
	var sys: int = econ.arena.galaxy.system_of(p.global_position)
	var best = null
	var best_d := BOUNTY_RANGE
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		if s.alive and s.team != p.team and s.team < 8 and not econ.is_base(s):
			var d: float = s.global_position.distance_to(p.global_position)
			if d < best_d:
				best_d = d
				best = s
	if best == null:
		return
	for st in stations:
		if st.sys != sys:
			continue
		for q in st.quests.duplicate():
			if q.kind != "bounty":
				continue
			q.done[best.team] = q.done.get(best.team, 0) + 1
			if q.done[best.team] >= q.n:
				add_scrip(best.team, q.reward)
				econ._count(best.team, "contracts", 1)
				st.quests.erase(q)
				st.next_quest = econ.time + QUEST_GAP
				econ._tell_team(best.team, "CONTRACT DONE: %s  +%d Scrip" % [q.text, int(q.reward)])


## For the economy snapshot.
func snapshot() -> Dictionary:
	var out := []
	for k in stations.size():
		var st: Dictionary = stations[k]
		var prices := {}
		for g in GOODS:
			prices[g] = [snappedf(buy_price(k, g), 0.01), snappedf(sell_price(k, g), 0.01)]
		var qs := []
		for q in st.quests:
			qs.append([q.id, q.kind, q.text, q.reward, q.until, q.get("done", {})])
		out.append([st.name, st.pos, st.want, st.cheap, prices, qs, st.sys, st.next_quest if st.quests.size() < MAX_QUESTS else -1.0])
	return {"stations": out, "scrip": scrip.duplicate()}
