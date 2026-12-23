class_name RoomAlarm
extends RefCounted
## What the ship bar says about a fight aboard your own ship
## (specs/hud-doors-shots-hold-xp-plan.md, passed by vision 23 Dec): the door
## boarders are breaking, with the room behind it, and the rooms where shots
## fall. A door swells with its sound; a shot leaves a still mark.

const BROKEN_SAYS := 4.0   # s the row says DOOR BROKEN
const SHOT_SHOWS := 4.0    # s a shot's mark stays

## How loud door_pry_loop.wav is, one value each 0.1 s, smoothed: seven swells
## in 7.6 s. Made from the recording, so make it again when that changes.
const LOUD: Array[float] = [0.09, 0.04, 0.00, 0.00, 0.03, 0.11, 0.27, 0.47, 0.63, 0.72, 0.75, 0.77, 0.77, 0.75, 0.72, 0.69, 0.66, 0.63, 0.61,
	0.60, 0.60, 0.59, 0.57, 0.54, 0.54, 0.55, 0.57, 0.59, 0.59, 0.55, 0.48, 0.44, 0.53, 0.73, 0.92, 1.00, 0.96, 0.84, 0.73, 0.66, 0.63, 0.58,
	0.48, 0.41, 0.45, 0.59, 0.72, 0.78, 0.77, 0.75, 0.70, 0.62, 0.54, 0.47, 0.42, 0.33, 0.19, 0.05, 0.04, 0.20, 0.45, 0.63, 0.65, 0.56, 0.45,
	0.41, 0.50, 0.68, 0.80, 0.77, 0.60, 0.41, 0.25, 0.17, 0.14, 0.12]


## The curve at a second of the recording, 0..1.
static func loud(t: float) -> float:
	var at := fposmod(t * 10.0, LOUD.size())
	var i := int(at)
	return lerpf(LOUD[i], LOUD[(i + 1) % LOUD.size()], at - i)


## How bright everything about door k is now, 0.35..1: the loudness of the
## loop you hear, or the same curve by the clock when it does not play.
static func swell(arena: Node, k: Vector4i) -> float:
	var t := Time.get_ticks_msec() / 1000.0
	var lp = arena._pry_loops.get(k)
	if is_instance_valid(lp) and lp.playing:
		t = lp.get_playback_position() + AudioServer.get_time_since_last_mix()
	return 0.35 + 0.65 * loud(t)


## Whole seconds until door k gives, as its ring says it.
static func secs(s: Node, k: Vector4i) -> int:
	var w: Array = s.door_work.get(k, [0, false])
	var need: float = Defs.LOCK_BREAK if s.door_locked(k) else Defs.DOOR_HP / Defs.SABOTAGE_RATE
	return ceili(need * (1.0 - float(w[0]) / 100.0) / maxf(float(w[1]), 1.0))


## The tile boarders get into through door k: away from the one at the door.
static func behind(arena: Node, s: Node, k: Vector4i) -> Vector3i:
	var ts: Array = ShipInterior.door_tiles(k)
	var best := INF
	var out: Vector3i = ts[1]
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team == s.team or c.get("dead", 0.0) > 0.0 or c.get("walk", 0) != s.ship_id or not arena.avatar_pos.has(p):
			continue
		var at: Vector3 = arena.avatar_pos[p][1]
		var a: float = at.distance_to(ShipInterior.tile_center(ts[0]))
		var b: float = at.distance_to(ShipInterior.tile_center(ts[1]))
		if minf(a, b) < best:
			best = minf(a, b)
			out = ts[1] if a < b else ts[0]
	return out


## Does anybody of ship s see a body at `local` aboard it (vision 23 Dec: the
## BOARDER chip names the room only then)? The cameras of a manned control
## room, crew and drones with a clear line on the same deck.
static func seen(arena: Node, s: Node, local: Vector3) -> bool:
	if s.control_manned("cameras"):
		return true
	var eyes := []
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team or c.get("dead", 0.0) > 0.0:
			continue
		if c.get("walk", 0) == s.ship_id and arena.avatar_pos.has(p):
			eyes.append(arena.avatar_pos[p][1])
		elif c.get("walk", 0) == 0 and c.get("ship", 0) == s.ship_id and str(c.get("seat", "")) != "":
			eyes.append(ShipInterior.tile_center(ShipInterior.seat_tile(s, c.seat)))
	for seat in arena.drone_seats(s):
		eyes.append(ShipInterior.tile_center(ShipInterior.seat_tile(s, seat)))
	return eyes.any(func(e): return ShipInterior.line_of_sight(s, e, local))


## Every door the bar has to tell of: {k, tile, secs, broken}. `seen` is the
## caller's memory of the doors under attack: k -> [tile, broken since or -1].
static func doors(arena: Node, s: Node, seen: Dictionary) -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	var out := []
	for k: Vector4i in s.door_work:
		if s.door_work[k][1]:
			seen[k] = [behind(arena, s, k), -1.0]
			out.append({"k": k, "tile": seen[k][0], "secs": secs(s, k), "broken": false})
	for k: Vector4i in seen.keys():
		if s.door_work.get(k, [0, false])[1]:
			continue
		if s.doors.get(k, ShipInterior.DOOR_OPEN) != ShipInterior.DOOR_BROKEN:
			seen.erase(k)   # they let go
			continue
		if seen[k][1] < 0.0:
			seen[k][1] = now
		if now - seen[k][1] > BROKEN_SAYS:
			seen.erase(k)
		else:
			out.append({"k": k, "tile": seen[k][0], "secs": 0, "broken": true})
	return out


## Tiles of ship s where a hand weapon was fired in the last seconds, newest first.
static func shots(arena: Node, s: Node) -> Array:
	var now := Time.get_ticks_msec() / 1000.0
	var of_ship: Dictionary = arena.room_shots.get(s.ship_id, {})
	for t in of_ship.keys():
		if now - of_ship[t] > SHOT_SHOWS:
			of_ship.erase(t)
	var out := of_ship.keys()
	out.sort_custom(func(a, b): return of_ship[a] > of_ship[b])
	return out


static func note_shot(arena: Node, ship_id: int, local: Vector3) -> void:
	if not arena.room_shots.has(ship_id):
		arena.room_shots[ship_id] = {}
	arena.room_shots[ship_id][ShipInterior.tile_of(local)] = Time.get_ticks_msec() / 1000.0


## A shot's mark: a white burst of eight points on black.
static func burst(on: CanvasItem, c: Vector2, r: float) -> void:
	for grow: float in [1.6, 0.0]:
		var pts := PackedVector2Array()
		for i in 16:
			var q := (r if i % 2 == 0 else r * 0.45) + grow
			pts.append(c + Vector2.from_angle(TAU * i / 16.0) * q)
		on.draw_colored_polygon(pts, Color.BLACK if grow > 0.0 else Color.WHITE)
