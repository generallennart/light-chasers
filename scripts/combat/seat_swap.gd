class_name SeatSwap
extends RefCounted
## Asking a friend for the station they hold (specs/seat-swap-plan.md, vision
## 24 Dec). F at it asks, their F gives it in one step. Somebody away (60 s
## without any input) or designing gives it up at once, but only to a friend
## who stands there. Nobody is ever moved out of a seat they use.
##   crew[peer].away    true after 60 s without input (every peer)
##   crew[peer].asked   {by, seat}: that friend wants my station (every peer)
## The host thinks; clients only say that somebody is there (still_here).

const AWAY := 60.0      # s without key, button or mouse movement
const ASK := 10.0       # s a question stands
const AGAIN := 20.0     # s before the same person may ask the same friend again


## The station of your own ship you stand at that a friend holds: {seat,
## peer}, or {} (a free one within reach always comes first).
static func near(arena: Node, me: int, s: Node, local: Vector3) -> Dictionary:
	var c: Dictionary = arena.crew.get(me, {})
	if s == null or not s.alive or s.wreck >= 0.0 or c.get("team", -1) != s.team or arena.nearest_free_seat(s, local) != "":
		return {}
	var out := {}
	var best := ShipInterior.REACH
	for p in arena.crew:
		var o: Dictionary = arena.crew[p]
		if p == me or o.get("ship", 0) != s.ship_id or o.get("seat", "") == "" or o.get("dead", 0.0) > 0.0 or o.team != s.team or not o.seat in s.seats():
			continue
		var t := ShipInterior.seat_tile(s, o.seat)
		var at := ShipInterior.tile_center(t)
		var d := Vector2(at.x - local.x, at.z - local.z).length()
		if t.y == ShipInterior.tile_of(local).y and d <= best:
			best = d
			out = {"seat": str(o.seat), "peer": int(p)}
	return out


static func gone(c: Dictionary) -> bool:
	return c.get("away", false) or c.get("designing", false)


static func who(peer: int) -> String:
	return str(Net.players.get(peer, "Crew"))


static func place(s: Node, seat: String) -> String:
	return Clarity.brain_word(s) if seat == "helm" else str(DesignLib.SEAT_NAMES.get(seat, seat)).replace("GUNNER", "GUN").replace(" ROOM", "")


## The key row at that station ("" = none).
static func row(arena: Node, me: int, s: Node, local: Vector3) -> String:
	var n := near(arena, me, s, local)
	if n.is_empty():
		return ""
	var o: Dictionary = arena.crew[n.peer]
	if arena.person_stun(n.peer) > 0.0:   # F would do nothing: say why
		return "%s is stunned" % who(n.peer)
	if gone(o):
		return "{man}: take %s, %s is %s" % [place(s, n.seat), who(n.peer), "designing" if o.get("designing", false) else "away"]
	if o.get("asked", {}).get("by", 0) == me:
		return "ASKED %s for %s" % [who(n.peer), place(s, n.seat)]
	return "{man}: ask %s for %s" % [who(n.peer), place(s, n.seat)]


## What the friend who was asked reads ("" = nobody asks).
static func asked_line(arena: Node, me: int) -> String:
	var a: Dictionary = arena.crew.get(me, {}).get("asked", {})
	return "" if a.is_empty() else "%s wants your station: {man} gives it to them" % who(a.by)


# --- Host -------------------------------------------------------------------------

## F at a station a friend holds.
static func ask(arena: Node, me: int, s: Node, local: Vector3) -> void:
	var n := near(arena, me, s, local)
	if n.is_empty() or arena.person_stun(n.peer) > 0.0:
		return
	var o: Dictionary = arena.crew[n.peer]
	if gone(o):
		var why := "designed" if o.get("designing", false) else "were away"
		_give(arena, n.peer, me)
		arena.notify_peer(n.peer, "%s took %s while you %s" % [who(me), place(s, n.seat), why])
		return
	if o.has("asked"):
		if o.asked.by != me:
			arena.notify_peer(me, "%s has already asked %s" % [who(o.asked.by), who(n.peer)])
		return
	var again: float = AGAIN - (arena._time - float(arena.seat_asks.get([me, n.peer], -AGAIN)))
	if again > 0.0:
		arena.notify_peer(me, "%s keeps %s. Ask again in %d s" % [who(n.peer), place(s, n.seat), ceili(again)])
		return
	arena.seat_asks[[me, n.peer]] = arena._time
	o["asked"] = {"by": me, "seat": n.seat}
	arena.log_event("seat_asked", {"seat": n.seat, "by": me, "of": n.peer})
	arena._sync_crew.rpc(arena.crew)


## F of the one who was asked. False = nobody asks (they just stand up).
static func answer(arena: Node, peer: int) -> bool:
	var a: Dictionary = arena.crew[peer].get("asked", {})
	if a.is_empty() or not _holds(arena, peer, a):
		return false
	_give(arena, peer, a.by)
	return true


## One step: no moment in which a bot or a third person gets the seat.
static func _give(arena: Node, from: int, to: int) -> void:
	var c: Dictionary = arena.crew[from]
	var sid: int = c.ship
	var seat: String = c.seat
	c.erase("asked")
	arena.stand_beside(from)
	arena._put_in_seat(to, sid, seat)
	arena.log_event("seat_given", {"seat": seat, "from": from, "to": to})
	arena._sync_crew.rpc(arena.crew)


## Is the question still good: same station, both there and awake.
static func _holds(arena: Node, peer: int, a: Dictionary) -> bool:
	var o: Dictionary = arena.crew[peer]
	var c: Dictionary = arena.crew.get(a.by, {})
	var s = arena.ships.get(o.get("ship", 0))
	if s == null or o.seat != a.seat or c.get("walk", 0) != s.ship_id or c.get("dead", 0.0) > 0.0 or not arena.avatar_pos.has(a.by) \
			or arena.person_stun(a.by) > 0.0 or arena.person_stun(peer) > 0.0:
		return false
	return near(arena, a.by, s, arena.avatar_pos[a.by][1]).get("peer", 0) == peer


static func step(arena: Node) -> void:
	var told := false
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if not arena.last_input.has(p):
			arena.last_input[p] = arena._time
		var away: bool = arena._time - float(arena.last_input[p]) >= AWAY
		if away != c.get("away", false):
			told = true
			if away:
				c["away"] = true
			else:
				c.erase("away")
		if c.has("asked"):
			var a: Dictionary = c.asked
			var late: bool = arena._time - float(arena.seat_asks.get([a.by, p], -AGAIN)) >= ASK
			if late and _holds(arena, p, a):
				arena.notify_peer(a.by, "%s keeps %s" % [who(p), place(arena.ships[c.ship], a.seat)])
			if late or not _holds(arena, p, a):
				c.erase("asked")
				told = true
	if told:
		arena._sync_crew.rpc(arena.crew)
