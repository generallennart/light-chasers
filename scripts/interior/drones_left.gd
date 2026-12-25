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

## [place in the ship, its name] of each one alive, [] = none, or a person is there.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return out
	for seat: String in arena.drone_seats(s):
		out.append([BotFix.spot(s, seat), CrewDrones.word(s)])
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "crew" and BayDrones.running(s, i):
			out.append([s.house_drones[i].at, BayDrones.NAMES[s.house_drones[i].kind]])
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
	var watch := _watching(arena, s)
	if all.is_empty():
		return "" if watch == 0 else "%s LEFT: shoot %s, then take the %s" % [_count(watch, "WATCH DRONE"), "it" if watch == 1 else "them", Clarity.brain_word(s)]
	var deck: int = ShipInterior.tile_of(nearest(all, here)[0]).y
	var decks := ShipInterior.deck_range(s)
	var where := ""
	if decks.x != decks.y:
		# Beside a watch drone the place says whose it is: never the drone's.
		var whose: String = str(nearest(all, here)[1]).to_lower() + " " if watch > 0 else ""
		where = ", %son %s" % [("nearest " if all.size() > 1 else ("the " if watch > 0 else "")) + whose, "this deck" if deck == ShipInterior.tile_of(here).y else "DECK %d" % (deck - decks.x + 1)]
	# "3 ENEMY CREW LEFT, nearest on DECK 3"; a watch drone only by its number:
	# "3 ENEMY CREW and 1 WATCH DRONE LEFT, nearest crew on DECK 3".
	var n := {}
	for one: Array in all:
		n[one[1]] = int(n.get(one[1], 0)) + 1
	var who := ", ".join(n.keys().map(func(w): return _count(n[w], w)))
	return "%s%s LEFT%s: shoot %s, then take the %s" % [who, " and " + _count(watch, "WATCH DRONE") if watch > 0 else "", where, "it" if all.size() + watch == 1 else "them", Clarity.brain_word(s)]


static func _count(n: int, word: String) -> String:
	return "%d %s" % [n, "ENEMY CREW" if word == "CREW" else word if n == 1 else CrewDrones.several(word)]


static func _watching(arena: Node, s: Node) -> int:
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return 0
	return s.house_drones.keys().filter(func(i): return s.house_drones[i].kind == "watch" and BayDrones.running(s, i)).size()
