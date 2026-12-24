class_name DronesLeft
extends RefCounted
## What a boarder is told about the drones still aboard: how many, and the way
## to the nearest (vision, 24 Dec). Only the drones that keep a ship from
## being taken (arena.capture_block): at the stations, walking about to mend,
## and the ones that stand watch.
## NEVER a person nor a person's place: while anybody lives aboard there is no
## count, no deck and no arrow. Where people are is the Slug's gift.


## Places (in the ship) of the living drones, [] = none, or a person is there.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if s == null or not s.alive or s.wreck >= 0.0 or s.design.get("base", false) or arena.crew_aboard_of(s) > 0:
		return out
	for seat: String in arena.drone_seats(s):
		out.append(BotFix.spot(s, seat))
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "watch" and BayDrones.running(s, i):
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
		return ""
	var deck: int = ShipInterior.tile_of(nearest(all, here)).y
	var decks := ShipInterior.deck_range(s)
	var where := ""
	if decks.x != decks.y:
		where = ", %son %s" % ["nearest " if all.size() > 1 else "", "this deck" if deck == ShipInterior.tile_of(here).y else "DECK %d" % (deck - decks.x + 1)]
	return "%s LEFT%s: shoot %s, then take the %s" % ["1 DRONE" if all.size() == 1 else "%d DRONES" % all.size(), where, "it" if all.size() == 1 else "them", Clarity.brain_word(s)]
