class_name RaceSound
extends RefCounted
## What the races do to a room, heard aboard and near by (specs/sound-silent-plan.md, group B):
##   - a Crystal closes a room, and it opens again
##   - a Lanius draws a room's air out: heard in that room and next door only,
##     thinner as the air goes, silent when it stops falling

const NEXT_DOOR := 6.0     # m from a door of the room
const NEXT_DB := -6.0      # through that door
const GONE := 4.0          # % of air: nothing left to hear
const LOOK := 0.2          # s between two looks round
const FALLING := 1.0       # % of air a second: a room that holds its level says nothing
const HOLD := 1.0          # s the air may stand still in between

static var _air: Node = null
static var _air_db := 0.0   # where its level goes ...
static var _air_now := 0.0  # ... and is
static var _next := 0.0
static var _was := {}      # room (part) -> [air at the last look, when it last fell], of _ship
static var _ship := 0


## At the way into the room that is nearest to the listener.
static func room(s: Node, part: int, snd: String) -> void:
	var arena: Node = s.arena_node
	if DisplayServer.get_name() == "headless" or arena == null or arena._aboard() != s.ship_id:
		return
	var ear: Vector3 = arena._ear_in(s)
	var at := Vector3.INF
	for w in RoomSeal.ways(s, part) + RoomSeal.ladders(s, part):
		for t: Vector3i in w:
			var c := ShipInterior.tile_center(t)
			if ear.distance_to(c) < ear.distance_to(at):
				at = c
	if at != Vector3.INF:
		arena._floor_heard(snd, s.ship_id, at)


static func step(arena: Node, delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_next -= delta
	if _next <= 0.0:
		_next = LOOK
		_look(arena)
	if is_instance_valid(_air):
		_air_now = move_toward(_air_now, _air_db, delta * 40.0)
		Sfx.set_hull(_air, _air_now, 0.0)   # by the ear aboard, not by the camera outside


static func _look(arena: Node) -> void:
	var s = arena.ships.get(arena._aboard())
	var found := {}
	if s != null and s.alive and s.interior != null:
		found = _loudest(arena, s)
	if found.is_empty():
		if is_instance_valid(_air):
			Sfx._fade_out(_air, 0.3)
		_air = null
		return
	if not is_instance_valid(_air) or _air.get_parent() != s:
		if is_instance_valid(_air):
			_air.queue_free()
		_air = Sfx.loop("airless_loop", s, -30.0)
		if _air == null:
			return
		_air_now = Sfx.level("airless_loop") - 30.0
	_air.position = found.at   # the side it comes from
	_air.pitch_scale = lerpf(1.35, 1.0, found.air / 100.0)
	_air_db = Sfx.level("airless_loop") + found.db


## Of the rooms a Lanius stands in, the one heard best here: {at, air, db}.
static func _loudest(arena: Node, s: Node) -> Dictionary:
	var ear: Vector3 = arena._ear_in(s)
	var here := ShipInterior.tile_of(ear)
	var now := Defs.game_time()
	if _ship != s.ship_id:
		_ship = s.ship_id
		_was.clear()
	var best := {}
	for p in arena.crew:
		if not Skill.race(arena.crew[p]).has("airless") or float(arena.crew[p].get("dead", 0.0)) > 0.0:
			continue
		var w: Array = Skill.at(arena, p)
		if w.is_empty() or w[0] != s.ship_id:
			continue
		var part := RoomSeal.room_at(s, w[1])
		if part < 0 or Defs.family(s.types[part]) == "medbay":
			continue
		var tiles: Array = ShipInterior.tiles(s).keys().filter(func(t): return part in ShipInterior.tiles(s)[t])
		var air := 0.0
		for t in tiles:
			air += float(s.air.get(t, 100.0)) / tiles.size()
		var was: Array = _was.get_or_add(part, [air, -100.0])
		if was[0] - air > FALLING * LOOK:
			was[1] = now
		was[0] = air
		if air < GONE or now - was[1] > HOLD:
			continue
		var db := linear_to_db(clampf(air / 60.0, 0.05, 1.0))
		var at := ShipInterior.tile_center(w[1])
		if not here in tiles:
			at = Vector3.INF
			for way in RoomSeal.ways(s, part):
				var c := ShipInterior.tile_center(way[1])
				if ear.distance_to(c) < NEXT_DOOR and ear.distance_to(c) < ear.distance_to(at) and ShipInterior.line_of_sight(s, ear, c):
					at = c
			if at == Vector3.INF:
				continue
			db += NEXT_DB
		if best.is_empty() or db > best.db:
			best = {"at": at, "air": air, "db": db}
	return best
