class_name HandSound
extends RefCounted
## What hands do aboard, for who is on foot in the same ship (vision, 29 Dec): the
## power tool always means that something is mended, the prying of the doors that
## something is broken, the hiss a fire being put out. Your own at full level; a
## friend's work softer; a boarder's prying as your own. Others' hands only near, a
## wall takes most of it, and never at a seat. A door being broken has a sound of its
## own that the whole ship hears (arena._door_pry_sound).

const PRY_DB := 3.0      # measured: a boarder 3 m away is then a little louder than a friend who mends there
const PRY_SIZE := 8.0    # m; like the power tool, not like the door's
const PER_M := 0.6       # dB a metre between you and them takes
const WALL_DB := 5.0     # and a wall between
const OFF := -60.0


## The loop for the job `act` ("" = none). `works` = R does something here.
static func loop_of(s: Node, tile: Vector3i, act: Dictionary, works: bool) -> String:
	if not works:
		return ""
	var label := str(act.get("label", ""))
	if label == "":   # the door just gave way: no tool for the blink before the next job
		return ""
	if label.begins_with("BREAKING "):   # a door also "THE LOCKED DOOR", "A DOOR" (bots)
		return "" if label.ends_with("DOOR") else "door_pry_loop"
	if s.fires.has(tile) or ShipInterior.FLAT.any(func(d): return s.fires.has(tile + d)):
		return "extinguish_loop"
	return "repair_loop"


## dB for somebody else's hands at `at` (the ship's own space), OFF = not heard.
static func others(arena: Node, s: Node, at: Vector3, snd: String) -> float:
	if int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("walk", 0)) != s.ship_id:
		return OFF
	var ear: Vector3 = arena._ear_in(s)
	var wall: bool = not ShipInterior.line_of_sight(s, ear, at)
	var far := ear.distance_to(at)
	if far + (MateSound.WALL if wall else 0.0) >= MateSound.HEAR:
		return OFF
	return (0.0 if snd == "door_pry_loop" else MateSound.SOFTER) - far * PER_M - (WALL_DB if wall else 0.0)


## Each frame for the body `a` of `peer`: starts, changes and ends its loop.
static func step(arena: Node, s: Node, peer: int, a: Node3D, tile: Vector3i, act: Dictionary, works: bool) -> void:
	var own: bool = peer == arena.multiplayer.get_unique_id()
	var snd := loop_of(s, tile, act, works)
	var db := 0.0 if own or snd == "" else others(arena, s, arena.avatar_pos[peer][1], snd)
	_ring(a, snd, db, 1.0 if own else Sfx.LEAN)


## A bot of the ship's crew that puts out a fire or seals a hole (BotFix), body `f`: the
## same work, softer than a person's by the step a crewmate is softer everywhere (vision,
## 29 Dec). Hired crewmates never mend.
static func mate(s: Node, f: Node3D, d: Dictionary) -> void:
	var snd: String = {"seal": "repair_loop", "fire": "extinguish_loop"}.get(d.get("job", ""), "")
	var arena: Node = s.arena_node
	var db: float = others(arena, s, d.at, snd) if snd != "" and arena != null else OFF
	_ring(f, snd, db + MateSound.SOFTER if db > OFF else OFF, Sfx.LEAN)


static func _ring(a: Node3D, snd: String, db: float, lean: float) -> void:
	if db <= OFF:
		snd = ""
	var tool: AudioStreamPlayer3D = a.get_node_or_null("WorkLoop")
	if tool != null and str(tool.get_meta("name", "")) != snd:
		tool.name = "WorkLoopOld"
		tool.queue_free()
		tool = null
	if snd == "":
		return
	if tool == null:
		tool = Sfx.loop(snd, a)
		if tool == null:
			return
		tool.name = "WorkLoop"
		tool.set_meta("name", snd)
		if snd == "door_pry_loop":
			tool.unit_size = PRY_SIZE
			tool.volume_db += PRY_DB
		tool.set_meta("db", tool.volume_db)
		tool.panning_strength = lean
	tool.volume_db = float(tool.get_meta("db")) + db
