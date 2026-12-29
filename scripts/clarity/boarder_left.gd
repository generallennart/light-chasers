class_name BoarderLeft
extends RefCounted
## A boarder who climbs out alive is not dead (vision, 29 Dec): the crew of that
## ship reads who left and by which way, and the boarder's chip says OUTSIDE for
## STAY s. Where outside nobody is told. There are three ways out alive: a hatch, a
## hole, the open docking passage; pods and beams only go to the enemy.

const Interior := preload("res://scripts/interior/interior.gd")
const STAY := 4.0

static var _log := {}   # host: ship_id -> [[peer, time]]


const SPIKE := "back through the docking spike"

## Host, before they are outside: tells everyone aboard ship s. `peer` = the boarder.
static func tell(arena: Node, peer: int, s: Node, way := "") -> void:
	var c: Dictionary = arena.crew[peer]
	if s == null or s.wreck >= 0.0 or s.team == c.team or int(c.get("walk", 0)) != s.ship_id or float(c.get("dead", 0.0)) > 0.0:
		return
	var h: Array = c.get("hatch_at", [])
	var hatch: bool = h.size() == 3 and h[0] == s.ship_id and arena._time - float(h[2]) < 0.1
	var at: Vector3i = Interior.tile_of(arena.avatar_pos[peer][1]) if arena.avatar_pos.has(peer) else Vector3i.ZERO
	var log: Array = _log.get(s.ship_id, []).filter(func(q): return q[0] != peer and arena._time - q[1] < STAY and arena._time >= q[1])
	log.append([peer, arena._time])
	_log[s.ship_id] = log
	var stay: int = aboard(arena, s).filter(func(p): return p != peer).size()
	var line := words(log.size(), stay)
	if way == "":
		way = "out through the hatch" if hatch else hole(s, at)
	for q in arena.crew:
		if arena.crew[q].team != s.team or not s.ship_id in [int(arena.crew[q].get("walk", 0)), int(arena.crew[q].get("ship", 0))]:
			continue
		if q == arena.multiplayer.get_unique_id():
			arena._boarder_left(peer, s.ship_id, line, way)
		elif arena.multiplayer.get_peers().has(q):   # not dev/test stand-ins
			arena._boarder_left.rpc_id(q, peer, s.ship_id, line, way)


## The living boarders on foot in ship s.
static func aboard(arena: Node, s: Node) -> Array:
	return arena.crew.keys().filter(func(p): return arena.crew[p].team != s.team and int(arena.crew[p].get("walk", 0)) == s.ship_id and float(arena.crew[p].get("dead", 0.0)) <= 0.0)


## `out` left just now, `stay` are still aboard.
static func words(out: int, stay: int) -> String:
	if stay > 0:
		return "%d OF %d BOARDERS LEFT" % [out, out + stay]
	return "THE BOARDER LEFT" if out == 1 else "%d BOARDERS LEFT" % out


## The hole by its nearest room: a corridor says nothing.
static func hole(s: Node, at: Vector3i) -> String:
	var best := ""
	var least := INF
	for t: Vector3i in Interior.tiles(s):
		var name := Interior.alarm_room(s, t)
		if name == "CORRIDOR" or Vector3(t - at).length_squared() >= least:
			continue
		least = Vector3(t - at).length_squared()
		best = name
	if best == "":
		return "out through a hole"
	return "out through the hole by the %s" % (best.trim_suffix(" ROOM") + " room" if best.ends_with(" ROOM") else best)


## The chips of those who left ship s a moment ago. `left` = the controller's
## peer -> {ship, until}.
static func chips(arena: Node, left: Dictionary, s: Node, now: float) -> Array:
	var out := []
	for p in left.keys():
		if now > left[p].until or not arena.crew.has(p):
			left.erase(p)
			continue
		if left[p].ship == s.ship_id and int(arena.crew[p].get("walk", 0)) != s.ship_id:
			out.append({"peer": p, "name": "BOARDER", "you": false, "hp": clampf(float(arena.crew[p].get("hp", Defs.CREW_HP)) / Defs.CREW_HP, 0.0, 1.0),
				"where": "OUTSIDE" if bool(arena.crew[p].get("eva", false)) else "LEFT", "tile": null, "job": "", "kind": "", "bot": false, "foe": true, "left": true, "seat": "", "carry": 0})
	return out
