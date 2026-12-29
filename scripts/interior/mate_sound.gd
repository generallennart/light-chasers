class_name MateSound
extends RefCounted
## A crewmate at work, for who is on foot in its ship (specs/sound-v021-plan.md, 4):
## their steps in boots, what they take and put in, and the seat they sit down at.
## People (G, 29 Dec), but softer than a player, so nobody takes one for a
## boarder (vision 25 Dec). Not past HEAR, and a wall takes most of it.

const STRIDE := 0.7      # m; a person's is longer
const HEAR := 25.0
const WALL := 5.0        # m a wall adds
const SOFTER := -6.0     # than the same thing in a player's hands
const STEP_WALL := -18.0 # dB: behind a wall or a deck away steps go under the room's hum
const STEP_WALL_HEAR := 6.0   # m; past it nothing is left of them there


static func step(s: Node, f: Node3D, d: Dictionary, made: float) -> void:
	var walked: float = f.get_meta("strode", 0.0) + made
	if walked > STRIDE:
		walked = 0.0 if made < 2.0 * STRIDE else STRIDE * 0.5   # they were set down elsewhere: no step
		foot(s, "mate_step", f.global_position, d.at)
	f.set_meta("strode", walked)
	var has: int = d.get("has", 0)
	var had: int = f.get_meta("has", has)
	f.set_meta("has", has)
	if has != had:
		_play(s, "pickup" if has > 0 else ("plug_in" if had == 1 else "put_down"), f.global_position, d.at, SOFTER)


## Somebody else's step, one rule for all, friend and enemy, player and crewmate: clear
## beside you, nothing behind a wall or a deck away (vision, 29 Dec). A player's
## ("player_step") is a little louder than a crewmate's. Never at a seat.
static func foot(s: Node, name: String, pos: Vector3, at: Vector3) -> void:
	var db := foot_db(s, at)
	if db > HandSound.OFF:
		Sfx.play(name, pos, db, 0.05)


static func foot_db(s: Node, at: Vector3) -> float:
	var arena: Node = s.arena_node
	if DisplayServer.get_name() == "headless" or arena == null \
			or int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("walk", 0)) != s.ship_id:
		return HandSound.OFF
	var ear: Vector3 = arena._ear_in(s)
	var far := ear.distance_to(at)
	var wall: bool = not ShipInterior.line_of_sight(s, ear, at)
	if far >= (STEP_WALL_HEAR if wall else HEAR):
		return HandSound.OFF
	return -far * HandSound.PER_M + (STEP_WALL if wall else 0.0)


## A watch or mending drone drives by on its wheels: heard only while it rolls. An
## enemy's, to a boarder, in full: it shoots.
static func rolls(s: Node, f: Node3D, d: Dictionary, made: float, delta: float) -> void:
	var arena: Node = s.arena_node
	if delta <= 0.0 or arena == null or DisplayServer.get_name() == "headless":
		return
	var pace := minf(made / delta, 3.0) if made < 3.0 else 0.0   # set down elsewhere: no drive
	pace = lerpf(f.get_meta("pace", 0.0), pace, 1.0 - exp(-8.0 * delta))
	f.set_meta("pace", pace)
	var ours: bool = int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("team", s.team)) == s.team
	var db := HandSound.others(arena, s, d.at, "drone_roll_loop") if pace > 0.15 else HandSound.OFF
	var p: AudioStreamPlayer3D = f.get_node_or_null("Roll")
	if db <= HandSound.OFF:
		if p != null:
			p.queue_free()
			p.name = "RollOld"
		return
	if p == null:
		p = Sfx.loop("drone_roll_loop", f)
		if p == null:
			return
		p.name = "Roll"
	p.volume_db = Sfx.level("drone_roll_loop") + db - (0.0 if ours else SOFTER) + linear_to_db(clampf(pace / 1.2, 0.1, 1.0))
	p.pitch_scale = clampf(0.85 + 0.12 * pace, 0.85, 1.15)


static func sits(s: Node, seat: String) -> void:
	var at := ShipInterior.tile_center(ShipInterior.seat_tile(s, seat))
	_play(s, "man_station", s.interior.global_transform * at if s.interior and s.interior.is_inside_tree() else s.to_global(at), at, SOFTER)


static func _play(s: Node, name: String, pos: Vector3, at: Vector3, db: float) -> void:
	var arena: Node = s.arena_node
	if DisplayServer.get_name() == "headless" or arena == null or arena._aboard() != s.ship_id \
			or int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("walk", 0)) != s.ship_id:
		return
	var ear: Vector3 = arena._ear_in(s)
	var dist := ear.distance_to(at)
	var far := dist + (0.0 if ShipInterior.line_of_sight(s, ear, at) else WALL)
	if far < HEAR:
		Sfx.play(name, pos, db - (far - dist) * 1.0, 0.05)
