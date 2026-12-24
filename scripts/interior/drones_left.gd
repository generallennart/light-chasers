class_name DronesLeft
extends RefCounted
## What a boarder is told about the crew without people still aboard: how many,
## and the way to the nearest (vision, 24 Dec). Only those that keep a ship
## from being taken (arena.capture_block). A watch drone is counted, never
## placed: where it is stays hidden until you see it (vision, 24 Dec).
## NEVER a person nor a person's place: while anybody lives aboard there is no
## count, no deck and no arrow. Where people are is the Slug's gift.


## Places (in the ship) of its living bots or crew drones, [] = none, or a
## person is there.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return out
	for seat: String in arena.drone_seats(s):
		out.append(BotFix.spot(s, seat))
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "crew" and BayDrones.running(s, i):
			out.append(s.house_drones[i].at)
	return out


## The nearest of them from `here`: one on your deck goes before any other.
static func nearest(all: Array, here: Vector3) -> Variant:
	var deck := ShipInterior.tile_of(here).y
	var out = null
	var best := INF
	for at: Vector3 in all:
		var t := ShipInterior.tile_of(at)
		var d := absi(t.y - deck) * 1000.0 + at.distance_to(here)
		if d < best:
			best = d
			out = at
	return out


## The row at the bottom, "" = no drones to tell of.
static func row(arena: Node, s: Node, here: Vector3) -> String:
	var all := places(arena, s)
	if all.is_empty():
		var n := BayDrones.guards(s) if s != null and s.alive and s.wreck < 0.0 and not s.design.get("base", false) and arena.crew_aboard_of(s) == 0 else 0
		return "" if n == 0 else "%s LEFT: shoot %s, then take the %s" % ["1 WATCH DRONE" if n == 1 else "%d WATCH DRONES" % n, "it" if n == 1 else "them", Clarity.brain_word(s)]
	var deck: int = ShipInterior.tile_of(nearest(all, here)).y
	var decks := ShipInterior.deck_range(s)
	var where := ""
	if decks.x != decks.y:
		where = ", %son %s" % ["nearest " if all.size() > 1 else "", "this deck" if deck == ShipInterior.tile_of(here).y else "DECK %d" % (deck - decks.x + 1)]
	return "%s LEFT%s: shoot %s, then take the %s" % ["1 %s" % CrewDrones.word(s) if all.size() == 1 else "%d %sS" % [all.size(), CrewDrones.word(s)], where, "it" if all.size() == 1 else "them", Clarity.brain_word(s)]
