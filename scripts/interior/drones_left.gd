class_name DronesLeft
extends RefCounted
## What a boarder is told about the crew without people still aboard: how many,
## and the way to the nearest (vision, 24 Dec). Only those that keep a ship
## from being taken (arena.capture_block). A watch drone is counted, never
## placed: where it is stays hidden until you see it (vision, 24 Dec).
## NEVER a person nor a person's place: while anybody lives aboard there is no
## count, no deck and no arrow. Where people are is the Slug's gift.


## What the machines on their feet are called, for "ENEMY WATCH DRONES ABOARD".
static func guard_word(s: Node) -> String:
	var kinds := {}
	for i: int in s.house_drones:
		if s.house_drones[i].kind in GUARDS and BayDrones.running(s, i):
			kinds[s.house_drones[i].kind] = true
	return BayDrones.NAMES[kinds.keys()[0]] if kinds.size() == 1 else "DRONE"


const GUARDS := ["watch", "crew"]   # as BayDrones.guards counts them

## [place in the ship, its name] of its living bots or crew drones, [] = none, or
## a person is there. A bay's watch drone hunts by itself: counted in the row,
## its place is not told.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return out
	for seat: String in arena.drone_seats(s):
		out.append([BotFix.spot(s, seat), CrewDrones.word(s)])
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "crew" and BayDrones.running(s, i):
			out.append([s.house_drones[i].at, BayDrones.NAMES.crew])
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
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return ""
	var all := places(arena, s)
	# "3 BOTS" or, with a bay's machine among them, "3 BOTS, 1 WATCH DRONE".
	var n := {}
	for one: Array in all:
		n[one[1]] = int(n.get(one[1], 0)) + 1
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "watch" and BayDrones.running(s, i):
			n[BayDrones.NAMES.watch] = int(n.get(BayDrones.NAMES.watch, 0)) + 1
	if n.is_empty():
		return ""
	var sum := 0
	for w in n:
		sum += n[w]
	var where := ""
	var decks := ShipInterior.deck_range(s)
	if not all.is_empty() and decks.x != decks.y:
		var deck: int = ShipInterior.tile_of(nearest(all, here)[0]).y
		where = ", %son %s" % ["nearest " if sum > 1 else "", "this deck" if deck == ShipInterior.tile_of(here).y else "DECK %d" % (deck - decks.x + 1)]
	var who := ", ".join(n.keys().map(func(w): return "%d %s%s" % [n[w], w, "" if n[w] == 1 else "S"]))
	return "%s LEFT%s: shoot %s, then take the %s" % [who, where, "it" if sum == 1 else "them", Clarity.brain_word(s)]
