class_name DronesLeft
extends RefCounted
## What a boarder is told about the drones still aboard: how many, and the way
## to the nearest (vision, 24 Dec). Only the drones that keep a ship from
## being taken (arena.capture_block): at the stations, walking about to mend,
## and the ones that stand watch.
## NEVER a person nor a person's place: while anybody lives aboard there is no
## count, no deck and no arrow. Where people are is the Slug's gift.


## Free crew is a BOT, bought crew a CREW DRONE, a bay's machine has its own
## name (vision, 24 Dec). One word for the figure's label, the arrow and the row.
static func crew_word(s: Node) -> String:
	var bought = s.get("crew_drones") if s != null else null
	return "CREW DRONE" if bought != null and int(bought) >= 0 else "BOT"


const SHOOTING := "S ARE SHOOTING YOU"

## Told once a boarding.
static func shooting(s: Node) -> String:
	var w := crew_word(s)
	return "%s%s: the marked %s. Click it, 2 hits or more" % [w, SHOOTING, w]


## [place in the ship, its name] of each one alive, [] = none, or a person is there.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return out
	for seat: String in arena.drone_seats(s):
		out.append([BotFix.spot(s, seat), crew_word(s)])
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "watch" and BayDrones.running(s, i):
			out.append([s.house_drones[i].at, BayDrones.NAMES.watch])
	return out


## The nearest of them from `here`: one on your deck goes before any other.
static func nearest(all: Array, here: Vector3) -> Variant:
	var deck := ShipInterior.tile_of(here).y
	var out = null
	var best := INF
	for one: Array in all:
		var at: Vector3 = one[0]
		var t := ShipInterior.tile_of(at)
		var d := absi(t.y - deck) * 1000.0 + at.distance_to(here)
		if d < best:
			best = d
			out = one
	return out


## The row at the bottom, "" = no drones to tell of.
static func row(arena: Node, s: Node, here: Vector3) -> String:
	var all := places(arena, s)
	if all.is_empty():
		return ""
	var deck: int = ShipInterior.tile_of(nearest(all, here)[0]).y
	var decks := ShipInterior.deck_range(s)
	var where := ""
	if decks.x != decks.y:
		where = ", %son %s" % ["nearest " if all.size() > 1 else "", "this deck" if deck == ShipInterior.tile_of(here).y else "DECK %d" % (deck - decks.x + 1)]
	# "3 BOTS" or, with a bay's machines among them, "3 BOTS, 1 WATCH DRONE".
	var n := {}
	for one: Array in all:
		n[one[1]] = int(n.get(one[1], 0)) + 1
	var who := ", ".join(n.keys().map(func(w): return "%d %s%s" % [n[w], w, "" if n[w] == 1 else "S"]))
	return "%s LEFT%s: shoot %s, then take the %s" % [who, where, "it" if all.size() == 1 else "them", Clarity.brain_word(s)]
