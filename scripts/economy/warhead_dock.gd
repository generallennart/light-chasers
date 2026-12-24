class_name WarheadDock
extends RefCounted
## The antimatter warhead's economy half (specs/antimatter-warhead-page.md;
## what it does in a fight is scripts/combat/warhead.gd, class Warhead).
##
##   MADE   2 Antimatter and 40 Ferrite in a fabricator (Fabricator.RECIPES),
##          then carried by hand into a large rocket launcher.
##   BOUGHT docked at a base of yours with a yard: the gunner of an empty large
##          launcher presses "shells". TIME s docked later it is in the launcher.
##          Pressing again or leaving the dock gives the money back. A team has
##          one bought warhead at a time: the next is sold once the first has
##          flown or is lost.
##
## DANGER OF OWNING: a storage room or a fabricator destroyed with one inside
## goes off (the launcher does so by itself, Warhead.on_part_destroyed).
##
## SOLD at the dock from v0.20 on (vision, 24 Dec); --no-warhead or the match
## setting "warhead" = false takes it away. MADE only with the fabricator's own
## switch, and no word a player sees names that way while it is off.
##
## Host state: orders and sold here; meta "war_rooms" on a ship: the storage
## parts that hold one. Clients read orders and sold from the economy snapshot.

const ITEM := "antimatter_warhead"
const MATTER := "antimatter"
const FERRITE_SHARE := 0.6   # of the price, the rest Volatiles
const TIME := 60.0
const DANGER := "If this room is destroyed, it goes off."
const ROOF := "Something is built over this launcher: it can't fire an antimatter warhead."
const CARD := "One shot, all within 40 m, friends too. Point defence always stops it:"
const CARD2 := "first break their point defence or get their shield down, then fire."

var econ: Node
var orders := {}   # team -> {"ship", "part", "left"}
var sold := {}     # team -> {"ship", "part"}: the bought one, until it has flown or is lost


func _init(the_econ: Node) -> void:
	econ = the_econ
	told = ""


## A client goes by its host's snapshot: "on", "off", or "" before the first one.
static var told := ""

## The price is that of the cheapest corvette among our ships in the shipyard
## (G: a nuke costs about a corvette; vision, 24 Dec), in whole hundreds, times
## the knob warhead_price. Today the Ranger, 1,027: 600 Ferrite, 200 Volatiles.
static var _corvette := 0.0

static func cost() -> Dictionary:
	if _corvette <= 0.0:
		_corvette = INF
		for cat in Designs.CATEGORIES:
			for n in DesignLib.group(cat):
				var d := DesignLib.get_design(n)
				if DesignLib.is_preset(n) and DesignLib.class_of(d.cells) == "Corvette":
					_corvette = minf(_corvette, EconDefs.design_value(d))
	var v := roundf(_corvette * float(EconDefs.knob("warhead_price", 1.0)) / 100.0) * 100.0
	return {"ferrite": v * FERRITE_SHARE / EconDefs.MATERIALS.ferrite.value, "volatiles": v * (1.0 - FERRITE_SHARE) / EconDefs.MATERIALS.volatiles.value}


static func on() -> bool:
	if told != "":
		return told == "on"
	return bool(Net.settings.get("warhead", true)) and not "--no-warhead" in OS.get_cmdline_user_args()


## The empty large launcher this seat fires, or -1. A gun with other special
## rounds keeps the key for those.
static func launcher(s: Node, seat: String) -> int:
	if range(s.types.size()).any(func(i): return s.seat_of[i] == seat and FabGear.dense(s, i) > 0):
		return -1
	for i in s.types.size():
		if s.seat_of[i] == seat and Warhead.fits(s, i):
			return i
	return -1


## This seat has large launchers, and a roof stands over each.
static func under_roof(s: Node, seat: String) -> bool:
	var mine := range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and s.types[i] == Warhead.LAUNCHER and s.hp[i] > 0.0)
	return not mine.is_empty() and mine.all(func(i): return Warhead.roofed(s, i))


## The base that would sell this ship one now, or null.
func _shop(s: Node) -> Node:
	var b: Node = econ.docked_base(s) if on() else null
	return b if b != null and b.count_alive("yard") > 0 else null


## Host: the gunner pressed the key. True = it was about buying one.
func press(s: Node, seat: String, peer: int) -> bool:
	var i := launcher(s, seat)
	if i < 0 or _shop(s) == null:
		return false
	var o: Dictionary = orders.get(s.team, {})
	if not o.is_empty() and o.ship == s.ship_id:
		_give_back(s.team)
		econ.arena.notify_peer(peer, "Antimatter warhead stopped: money back")
		return true
	if not o.is_empty() or sold.has(s.team):
		econ.arena.notify_peer(peer, "Your team has a bought warhead: the next one after it has flown or is lost")
		return true
	var price := cost()
	if not econ.team_can_pay(s.team, price):
		econ.arena.notify_peer(peer, "Antimatter warhead: %s short" % Items.num(short_of(price, econ.team_refined(s.team))))
		return true
	econ.team_pay(s.team, price)
	orders[s.team] = {"ship": s.ship_id, "part": i, "left": TIME, "paid": price}
	return true


## What is missing of the price, in value.
static func short_of(price: Dictionary, have: Dictionary) -> float:
	var n := 0.0
	for m in price:
		n += maxf(0.0, price[m] - float(have.get(m, 0.0))) * float(EconDefs.MATERIALS[m].value)
	return ceilf(n)


func _give_back(team: int) -> void:
	var left: Dictionary = orders[team].paid.duplicate()
	orders.erase(team)
	for b in econ.team_bases(team):
		for m in left:
			left[m] -= econ.store().put(b, m, left[m])


## Host, every 0.1 s.
func step(delta: float) -> void:
	for team in orders.keys():
		var o: Dictionary = orders[team]
		var s = econ.arena.ships.get(o.ship)
		if s == null or not s.alive or not Warhead.fits(s, o.part) or _shop(s) == null:
			_give_back(team)
			continue
		o.left -= delta
		if o.left <= 0.0:
			orders.erase(team)
			if Warhead.load_one(s, o.part):
				sold[team] = {"ship": o.ship, "part": o.part}
				econ._count(team, "warheads", 1.0)
				econ.arena.log_event("warhead_bought", {"team": team, "ship": s.display_name()})
	for team in sold.keys():
		var s = econ.arena.ships.get(sold[team].ship)
		if s == null or not s.alive or not Warhead.loaded(s, sold[team].part):
			sold.erase(team)


func snapshot() -> Dictionary:
	return {"on": on(), "orders": orders.duplicate(true), "sold": sold.keys(), "cost": cost()}


# --- Where one lies -----------------------------------------------------------------

## Host, every 0.1 s, for each living ship and base: the storage part that held
## one is destroyed, so it goes off there.
static func watch(s: Node, arena: Node) -> void:
	var st := Storage.current
	if st.count(s, ITEM) < 1.0 and not s.has_meta("war_rooms"):
		return
	for i in s.get_meta("war_rooms", []):
		if s.hp[i] <= 0.0:
			if st.count(s, ITEM) >= 1.0:
				st.take(s, ITEM, 1.0)
			boom(s, i, arena)
	_note_rooms(s)


static var went_off := 0   # for the test

static func boom(s: Node, i: int, arena: Node) -> void:
	went_off += 1
	Warhead.go_off_aboard(s, i, arena)


static func _note_rooms(s: Node) -> void:
	var rooms := []
	if Storage.current.count(s, ITEM) >= 1.0:
		for sq in Storage.current.squares(s):
			if sq.kind == ITEM and not sq.module in rooms:
				rooms.append(sq.module)
	if rooms.is_empty():
		s.remove_meta("war_rooms")
	else:
		s.set_meta("war_rooms", rooms)


## A whole ship or base is gone with some in its storage: each goes off.
static func ship_gone(s: Node, arena: Node) -> void:
	var rooms: Array = s.get_meta("war_rooms", [])
	var n := int(Storage.current.take(s, ITEM, 99.0))
	for k in n:
		if not rooms.is_empty():
			boom(s, rooms[k % rooms.size()], arena)
	s.remove_meta("war_rooms")


# --- Words --------------------------------------------------------------------------

## The lines for the gunner of a docked ship: [[words, {material: price} to
## show behind them, trouble?], ...], [] when there is nothing to sell him.
## snap = the economy snapshot's "war", have = the team's store.
static func lines(s: Node, seat: String, snap: Dictionary, have: Dictionary) -> Array:
	if not on():
		return []
	if launcher(s, seat) < 0:
		return [[ROOF, {}, false]] if under_roof(s, seat) else []
	var o: Dictionary = snap.get("orders", {}).get(s.team, {})
	if not o.is_empty() and o.ship == s.ship_id:
		return [[Keybinds.fmt("ANTIMATTER WARHEAD in %d s: stay docked   [{shells}] stop, money back" % ceili(o.left)), {}, false]]
	if not o.is_empty() or s.team in snap.get("sold", []):
		return [["ANTIMATTER WARHEAD: your team has one. The next after it has flown", {}, false]]
	var price: Dictionary = snap.get("cost", cost())
	var out := [[Keybinds.fmt("[{shells}] buy ANTIMATTER WARHEAD"), price, false]]
	var n := short_of(price, have)
	if n > 0.0:
		out[0] = ["ANTIMATTER WARHEAD: %s short" % Items.num(n), price, true]
	return out


## What it does, for the card behind [HOLD TAB]; [] = nothing on sale here.
static func card(s: Node, seat: String, snap: Dictionary) -> Array:
	if not on() or launcher(s, seat) < 0 or snap.get("orders", {}).has(s.team) or s.team in snap.get("sold", []):
		return []
	return ["ANTIMATTER WARHEAD", CARD, CARD2, "If its launcher is destroyed, it goes off there."]
