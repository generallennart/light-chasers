class_name PeopleSeen
extends RefCounted
## Whom a ship plan may show (vision, 23 Dec). Your own people always. An
## enemy aboard only while one of yours has them in view, a manned control
## room has its cameras on them (your ship only), or a Slug senses the room.

const NOT := 0
const ROOM := 1    # a Slug: the room, not the spot
const SPOT := 2


static func level(arena: Node, s: Node, team: int, peer: int) -> int:
	var c: Dictionary = arena.crew.get(peer, {})
	if c.get("team", -1) == team:
		return SPOT
	var w: Array = Skill.at(arena, peer) if not c.is_empty() else []
	if w.is_empty() or w[0] != s.ship_id:
		return NOT
	if s.team == team and s.control_manned("cameras"):
		return SPOT
	if arena.avatar_pos.has(peer):
		var there: Vector3 = arena.avatar_pos[peer][1]
		for p in arena.crew:
			var o: Dictionary = arena.crew[p]
			if o.team != team or float(o.get("dead", 0.0)) > 0.0:
				continue
			var at := Skill.at(arena, p)
			if at.is_empty() or at[0] != s.ship_id or at[1].y != w[1].y:
				continue
			var eye: Vector3 = arena.avatar_pos[p][1] if int(o.get("walk", 0)) != 0 and arena.avatar_pos.has(p) else ShipInterior.tile_center(at[1])
			if ShipInterior.line_of_sight(s, eye, there):
				return SPOT
	for part: int in arena.sensed.get(s.ship_id, {}):
		if part in ShipInterior.tiles(s).get(w[1], []):
			return ROOM
	return NOT


## Why the plan shows less than the bar's BOARDER chips say, "" = nothing
## hidden. Your own ship only.
static func gap(arena: Node, s: Node, team: int) -> String:
	if s.team != team:
		return ""
	var n := 0
	for p in arena.crew:
		if arena.crew[p].team != team and int(arena.crew[p].get("walk", 0)) == s.ship_id and level(arena, s, team, p) == NOT:
			n += 1
	if n == 0:
		return ""
	var why := "no control room"
	for i in s.types.size():
		if Defs.family(s.types[i]) == "control" and not s.ghost[i]:
			why = "control room empty"
			if s.hp[i] <= 0.0:
				why = "control room broken"
			elif arena.seat_taken(s.ship_id, "control"):
				why = "control room has no power"
			break
	return "%s UNSEEN · no cameras: %s" % ["1 BOARDER" if n == 1 else "%d BOARDERS" % n, why]
