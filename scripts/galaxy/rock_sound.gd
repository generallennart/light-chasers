class_name RockSound
extends Node
## Rock you fly through and the broken planet (vision 28 Dec,
## specs/sound-places-plan.md). Client only, places and no dangers: SpaceSound's bus and
## its step back under a fight.
##   - a standing belt: single small stones on the hull, for whoever flies, closer
##     together the faster you are; the first rough second is the rock taking your speed
##   - the broken planet: a dull crack from the nearer half now and then (its grinding
##     is one of SpaceSound's beds)

const SLOW := 20.0           # m/s: under it nothing knocks
const RATE := [0.6, 5.0]     # stones a second, just moving / at the speed the rock allows
const RUSH := 14.0           # ... while it still brakes you
const RUSH_DB := 3.0
const SINK := -8.0           # dB: you know by now that this is rock
const SINK_AFTER := 6.0      # s
const FRESH := 10.0          # s outside before it all starts afresh
const CRACK_GAP := [10.0, 25.0]
const EVERY := 0.1

var galaxy: Node
var _t := 0.0
var _next := 0.0             # s until the next stone
var _in := 0.0               # s in rock
var _out := FRESH            # s out of it
var _crack := 6.0
var _rock := false


func _init(g: Node = null) -> void:
	galaxy = g
	name = "RockSound"


## The ship this person flies, or null: on foot a knock on the hull is damage and nothing else (vision).
static func flown(arena: Node, me: int) -> Node:
	var c: Dictionary = arena.crew.get(me, {})
	var s = arena.ships.get(int(c.get("ship", 0))) if c.get("seat", "") == "helm" and int(c.get("walk", 0)) == 0 else null
	return s if s != null and s.alive else null


func _process(delta: float) -> void:
	if galaxy == null or not galaxy.get("built") or not Sfx.enabled or galaxy.phenomena == null:
		return
	_t -= delta
	if _t <= 0.0:
		_t = EVERY
		_rock = _in_rock()
		_planet(EVERY)
	if not _rock:
		_out += delta
		if _out >= FRESH:
			_in = 0.0
		return
	_out = 0.0
	_in += delta
	_next -= delta
	if _next > 0.0:
		return
	var ship := flown(galaxy.arena, multiplayer.get_unique_id())
	var v: float = ship.velocity.length() if ship != null else 0.0
	if v < SLOW:
		_next = 0.0
		return
	var rush := v > BeltField.ROCK_SPEED * 1.1
	_next = randf_range(0.4, 1.6) / (RUSH if rush else lerpf(RATE[0], RATE[1], sqrt(minf(v / BeltField.ROCK_SPEED, 1.0))))
	# From ahead, a little to every side.
	var from: Vector3 = ship.velocity.normalized() + Vector3(randf_range(-0.8, 0.8), randf_range(-0.8, 0.8), randf_range(-0.8, 0.8))
	SpaceSound.near_you("sp_hull_stone", from, (RUSH_DB if rush else 0.0) + randf_range(-6.0, 0.0) + (0.0 if _in < SINK_AFTER else SINK), randf_range(0.85, 1.1))


func _in_rock() -> bool:
	var ship := flown(galaxy.arena, multiplayer.get_unique_id())
	if ship == null or galaxy.belts == null or galaxy.phenomena.carried(ship):
		return false
	var s: Dictionary = galaxy.system(galaxy.ship_system(ship))
	var f: Dictionary = {} if s.is_empty() else galaxy.belts.stand_at(int(s.id), ship.global_position - s.offset)
	return not f.is_empty() and not f.get("torn", false)   # a torn ring lets you run: nothing knocks


## The middle of the nearer half of a broken planet, and how loud its place is there (0 = none).
static func half_at(s: Dictionary, local: Vector3) -> Array:
	for f in s.get("features", []):
		if f.has("split"):
			var c: Dictionary = f.split
			var e := 1.0 if (local - (c.at as Vector3)).dot(c.side) > 0.0 else -1.0
			var mid: Vector3 = c.at + c.side * e * (float(c.open) + float(c.body) * 0.4)
			var full := float(c.open) + float(c.body) * 0.5   # between the halves
			return [mid, SpaceSound.near(local.distance_to(mid), full, full + float(c.body) * 2.0)]
	return [Vector3.ZERO, 0.0]


func _planet(dt: float) -> void:
	var L = SpaceSound.ear()
	if L == null:
		return
	var s: Dictionary = galaxy.system(SpaceSound._inst._sys_at(L))
	var h := half_at(s, (L as Vector3) - s.offset) if not s.is_empty() else [Vector3.ZERO, 0.0]
	if float(h[1]) < 0.05:
		return
	_crack -= dt
	if _crack <= 0.0:
		_crack = randf_range(CRACK_GAP[0], CRACK_GAP[1])
		SpaceSound.near_you("sp_broken_crack", s.offset + h[0] - (L as Vector3), linear_to_db(float(h[1])), randf_range(0.9, 1.05))
