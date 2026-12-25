class_name MateSound
extends RefCounted
## A crewmate at work, for who is on foot in its ship (specs/sound-v021-plan.md, 4):
## its own small hard steps, quicker than a person's, what it takes and puts in,
## and the seat it sits down at. All softer than a person, so nobody takes it for
## a boarder (vision 25 Dec). Not past HEAR, and a wall takes most of it.

const STRIDE := 0.7      # m; a person's is longer
const HEAR := 25.0
const WALL := 8.0        # m a wall adds
const SOFTER := -6.0     # than the same thing in a person's hands


static func step(s: Node, f: Node3D, d: Dictionary, made: float) -> void:
	var walked: float = f.get_meta("strode", 0.0) + made
	if walked > STRIDE:
		walked = 0.0 if made < 2.0 * STRIDE else STRIDE * 0.5   # it was set down elsewhere: no step
		_play(s, "mate_step", f.global_position, d.at, 0.0)
	f.set_meta("strode", walked)
	var has: int = d.get("has", 0)
	var had: int = f.get_meta("has", has)
	f.set_meta("has", has)
	if has != had:
		_play(s, "pickup" if has > 0 else ("plug_in" if had == 1 else "put_down"), f.global_position, d.at, SOFTER)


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
