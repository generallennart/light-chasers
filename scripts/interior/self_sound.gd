class_name SelfSound
extends RefCounted
## Three things only the people they concern hear (specs/sound-silent-plan.md, group C):
##   - LOW AIR: the suit's own two soft notes, once when the air you breathe
##     runs low and once more when it starts to hurt. For you alone. A ship that
##     blows up in that moment covers them: then they are said again after the bang.
##   - systems go off because nobody took the helm, or an Outpost's command deck fell: the nearest of them winds
##     down, once, in every seat (specs/sound-v021-plan.md, 1).
##   - a hired crewmate comes aboard: their kit, two steps. For its ship.

const LOOK := 0.2
const AGAIN := 10.0        # s of good air before it may warn anew
const DEADLY_DB := 3.0     # the second time, louder; still under a hit on your hull (vision)

static var _next := 0.0
static var _stage := 0     # 0 = said nothing, 1 = low, 2 = it hurts
const BANG := 1.0          # s a ship's death covers them
const AFTER_BANG := 1.6    # s after it they are said again
static var _clock := 0.0
static var _said := -INF
static var _bams := 0
static var _bang := -INF
static var _good := 0.0    # s of good air
static var _ship := 0
static var _drones := -1
static var _sits := PackedStringArray()
static var _off: Array = []      # parts that go off when the helm's count ends
static var _off_ship := 0        # whose count runs, 0 = none


static func step(arena: Node, delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_next -= delta
	_helm_off(arena, _next <= 0.0)
	if _next > 0.0:
		return
	_next = LOOK
	_air(arena)
	_drone(arena)


## The count is over: what went off is heard from the nearest of it. Somebody
## back at the helm in time: nothing. `look` = time to ask anew what would go.
static func _helm_off(arena: Node, look: bool) -> void:
	var s = arena.ships.get(arena._aboard())
	if s == null or not s.alive or s.helm_manned or not (CrewDrones.on(s) or _deck_lost(arena, s)) or (_off_ship != 0 and _off_ship != s.ship_id):
		_off_ship = 0
		return
	if Autopilot.off_in(s) > 0.0:
		if look or _off_ship == 0:
			_off_ship = s.ship_id
			_off = Autopilot.off_next(s)
		return
	if _off_ship == 0:
		return
	_off_ship = 0
	wind_down(arena, s, _off)


## These parts go off: heard from the nearest of them, once, in every seat.
static func wind_down(arena: Node, s: Node, off: Array) -> void:
	var gone := off.filter(func(i): return i < s.types.size() and s.hp[i] > 0.0)
	if gone.is_empty():
		return
	var ear: Vector3 = arena._ear_in(s)
	var near: Vector3 = s.cell_pos(gone[0])
	for i: int in gone:
		if s.cell_pos(i).distance_to(ear) < near.distance_to(ear):
			near = s.cell_pos(i)
	Sfx.power_off(s.to_global(near), s, near.distance_to(ear))


## An Outpost whose command deck fell: its guns go off as a ship's do whose helm stays
## empty, and its own team hears it in every seat (specs/sound-v024-plan.md, 2). A boarder
## has only the machine beside them that goes dark.
static func _deck_lost(arena: Node, s: Node) -> bool:
	return s.no_command() and int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("team", -1)) == s.team


## The rooms aboard leave this one to _helm_off: they do not know which is near.
static func says_off(s: Node) -> bool:
	return _off_ship == s.ship_id


## With the words LOW AIR, or at a seat NO AIR HERE IN n s (WalkHud._air_plate).
static func _air(arena: Node) -> void:
	var me: int = arena.multiplayer.get_unique_id()
	if not arena.crew.has(me):
		return
	var c: Dictionary = arena.crew[me]
	var w: Array = Skill.at(arena, me)
	var s = arena.ships.get(w[0]) if not w.is_empty() else null
	if s == null or Skill.race(c).has("airless") or (s.wreck >= 0.0 and Hulk.suit(c) > 0.0):
		_stage = 0
		_said = -INF
		return
	var b := Hazards.breath(s, w[1], c)
	var told: bool = b.left >= 0.0 or (int(c.get("walk", 0)) == 0 and Hazards.air_ends(s, w[1], c) > 0.0)   # as WalkHud._air_plate
	var now := 2 if b.hurts else (1 if told else 0)
	_clock += LOOK
	if Sfx.bams != _bams:
		_bams = Sfx.bams
		_bang = _clock
	_good = 0.0 if now > 0 else _good + LOOK
	if now == 0:
		_said = -INF   # the air is back: nothing left to say again
	if _good > AGAIN:
		_stage = 0
	if now > _stage:
		_stage = now
		_said = _clock
		_say(now)
	elif now > 0 and _said > _bang - 0.5 and _said < _bang + BANG and _clock > _bang + AFTER_BANG:
		_said = -INF
		_say(now)


static func _say(now: int) -> void:
	Sfx.ui("low_air", Sfx.level("low_air") + 4.0 + (DEADLY_DB if now == 2 else 0.0))   # ui() takes 4 off


static func _drone(arena: Node) -> void:
	var s = arena.ships.get(arena._aboard())
	var n: int = s.crew_drones if s != null and s.alive else -1
	if s != null and s.ship_id == _ship and _drones >= 0 and n > _drones:
		var at: Vector3 = arena._ear_in(s)
		if not s.hand_seats.is_empty():
			at = ShipInterior.tile_center(ShipInterior.seat_tile(s, s.hand_seats[-1]))
		Sfx.through_hull("mate_aboard", s.to_global(at), arena._ear_in(s).distance_to(at), s)
	if s != null and s.ship_id == _ship:
		for seat: String in s.hand_seats:
			if not seat in _sits:
				MateSound.sits(s, seat)
	_sits = s.hand_seats if s != null else PackedStringArray()
	_ship = s.ship_id if s != null else 0
	_drones = n
