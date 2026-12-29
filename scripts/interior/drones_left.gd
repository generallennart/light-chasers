class_name DronesLeft
extends RefCounted
## What a boarder is told about the crew that are not players (NPCs, hired
## crewmates): how many, and the way to the last one (vision, 29 Dec). Only those
## that keep a ship from being taken (arena.capture_block). A watch drone is
## counted, never placed: where it is stays hidden until you see it.
## NEVER where a PLAYER is, nor whether one is aboard: nothing here may change when
## a player comes aboard, leaves or dies. Before 29 Dec all of this was silent
## while a player was there, which told it.


## Is there a crew to be counted on this ship?
static func _counts(s: Node) -> bool:
	return s != null and s.alive and s.wreck < 0.0 and not s.design.get("base", false)


## Their stations as if no player sat at any: where a bot gave up its seat to a
## player the number would else drop by one, and tell (vision, 30 Dec).
static func _seats(arena: Node, s: Node) -> Array:
	if not arena._bots_allowed(s.team, s):
		return []
	return Array(s.seats()).filter(func(q): return arena.bot_at(s, q) and (q != "helm" or s.has_family("thruster")))


## [place in the ship, whose crew: "RED CREW", "PIRATE"] of each one alive.
static func places(arena: Node, s: Node) -> Array:
	var out := []
	if not _counts(s):
		return out
	var who := CrewDrones.tag(s, int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("team", -1)))
	for seat: String in _seats(arena, s):
		out.append([BotFix.spot(s, seat), who])
	for i: int in s.house_drones:
		if s.house_drones[i].kind == "crew" and BayDrones.running(s, i):
			out.append([s.house_drones[i].at, who])
	for p: int in arena.crew:   # one of theirs who was out boarding and is back on their feet
		var c: Dictionary = arena.crew[p]
		if not BotBoard.person(c) and c.team == s.team and int(c.get("walk", 0)) == s.ship_id and float(c.get("dead", 0.0)) <= 0.0 and arena.avatar_pos.has(p):
			out.append([arena.avatar_pos[p][1], who])
	return out


## The way to the last of them, "" = more than one is left, or none.
## Short: the row names the deck, and beside your own figure at the ladder there is
## room for no more (foot guard _below, 29 Dec).
static func last(arena: Node, s: Node, here: Vector3) -> String:
	var all := places(arena, s)
	if all.size() != 1:
		return ""
	var deck: int = ShipInterior.tile_of(all[0][0]).y
	var mine := ShipInterior.tile_of(here).y
	return LAST if deck == mine else "%s, %s" % [LAST, "up" if deck > mine else "down"]


const LAST := "LAST OF THE CREW"


## The row at the bottom, "" = nobody to tell of: "RED CREW ABOARD: 3. Shoot them,
## then take the BRIDGE", "LAST OF THE CREW: DECK +1. Shoot them, ...", a watch
## drone only by its number: "RED CREW ABOARD: 3, WATCH DRONE: 1. Shoot them, ...".
static func row(arena: Node, s: Node, here: Vector3) -> String:
	var all := places(arena, s)
	var watch := _watching(s)
	if all.is_empty() and watch == 0:
		return ""
	var said := []
	if all.size() == 1:
		var deck: int = ShipInterior.tile_of(all[0][0]).y
		said.append("%s: %s" % [LAST, "this deck" if deck == ShipInterior.tile_of(here).y else DesignLib.deck_name(deck)])
	elif all.size() > 1:
		said.append("%s ABOARD: %d" % ["PIRATES" if all[0][1] == "PIRATE" else all[0][1], all.size()])
	if watch > 0:
		said.append("WATCH DRONE%s: %d" % ["" if watch == 1 else "S", watch])
	return "%s. Shoot %s, then take the %s" % [", ".join(said), "it" if all.is_empty() and watch == 1 else "them", Clarity.brain_word(s)]


static func _watching(s: Node) -> int:
	return s.house_drones.keys().filter(func(i): return s.house_drones[i].kind == "watch" and BayDrones.running(s, i)).size() if _counts(s) else 0
