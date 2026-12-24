extends "res://scripts/tutorial/drill_take.gd"
## TRAINING: DRONE BAYS (vision 24 Dec 2026, specs/training-inside-drones-plan.md).
## The two bays that work inside a ship. A bay does nothing by itself: carry
## it a battery and start a drone. The mending drone puts out a fire and closes
## a hole while you keep your hands off, the watch drone shoots a boarder.
## Last you are the boarder: you see its watch drone turn to you, then beat it.
## The Hive's two bays join when the Hive shows. About three minutes.

## A corvette with both bays on its corridor.
const TENDER := {
	"name": "Training Tender", "category": "Training", "size": "S",
	"note": "Training: a small corvette with a mending and a watch bay.",
	"layers": {0: [
		". Tbh h ^fh h Tb. ",
		". + h h H h h + . ",
		"TrSf+ h h h m h Tl",
		"+ + + h h h QaQa+ ",
		"~ + + d + h QaQa# ",
		"Trh h + + h 5 + Tl",
		"+ h R + h h + + + ",
		"T T + + J h T T . ",
		"+ + . . . . + + . ",
	]},
}
const SEEN_FOR := 3.5       # s its first shot waits: you see it turn, then it is real
const MEND_FLOOR := 25.0    # air the burning room keeps

var _started := 0           # drones you started
var _mended := false
var _boarder_by := ""       # who shot the boarder
var _seen_t := -1.0
var _beaten := ""           # shot, or its bay
var _downs := 0
var _back_t := -1.0


func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	var p: Vector3 = old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y)
	var s := spawn("me", old.team, TENDER, tut.world(Vector3.ZERO), old.rotation.y, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	s.set_meta("bots_sit", true)
	old.set_meta("slot", -1)
	arena.request_seat(s.ship_id, "crew")


func real_respawns() -> bool:
	return false


# --- Stage --------------------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s in [my_ship(), them()]:
		s.inputs[seat] = {}
		return true
	if my_ship() and s.team == my_ship().team and not s.design.get("base", false):
		# Friends stay where they are: one rammed the enemy ship you stand in.
		var r = arena.get("match_rules")
		if r and r.get("_bot_state") != null:
			r._bot_state[s.ship_id] = {"goal": "guard", "at": r.clock + 5.0, "dest": s.global_position, "sys": arena.galaxy.ship_system(s) if arena.galaxy else 0}
		s.inputs[seat] = {"auto": 1, "hold_vel": Vector3.ZERO} if seat == "helm" else {}
		return true
	return false


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if s == my_ship() or s == them():
		s.velocity = Vector3.ZERO
		s.cruise = false


func _bay(s: Node, what: String) -> int:
	return first_part(s, what) if s else -1


func _drone(s: Node, what: String) -> Dictionary:
	return s.house_drones.get(_bay(s, what), {}) if s else {}


func _mind() -> Dictionary:
	return BayDrones._minds(them()).get(_bay(them(), "drones_watch"), {}) if them() else {}


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var s := my_ship()
	var step: String = tut.step().get("id", "")
	if s and not s.fires.is_empty():
		s.fire_clock = 0.0   # it waits for the drone: it never spreads
		for t in s.fires.keys():
			if float(s.air.get(t, 100.0)) < MEND_FLOOR:
				var a: Dictionary = s.air.duplicate()
				a[t] = MEND_FLOOR
				s.air = a
	if arena.crew.has(OWNER) and float(arena.crew[OWNER].dead) > 0.0 and _boarder_by == "":
		_boarder_by = str(arena.crew[OWNER].get("cause", "?"))
		print("[bays] the boarder is down: %s" % _boarder_by)
	if step == "watch" and _boarder_by == "":
		_boarder_walks(s, delta)
	if step == "turn":
		var m := _mind()
		if not BayDrones.hunts(them(), multiplayer.get_unique_id()).is_empty():
			if _seen_t < 0.0:
				_seen_t = Defs.game_time()
				print("[bays] it has seen you")
			m["shot"] = BayDrones.AIM   # it takes aim, and only that
	if step == "beat":
		_watch_beat(delta)


func _watch_beat(_delta: float) -> void:
	if _beaten == "":
		if _drone(them(), "drones_watch").is_empty():
			_beaten = "shot"
		elif not BayDrones.running(them(), _bay(them(), "drones_watch")):
			_beaten = "its bay"
		if _beaten != "":
			print("[bays] beaten: %s" % _beaten)
	if float(me().get("dead", 0.0)) > 0.0:
		# It won: whole again, and once more from the start.
		if _back_t < 0.0:
			_back_t = Defs.game_time() + 2.0
			_downs += 1
			print("[bays] it shot you, once more")
		elif Defs.game_time() > _back_t:
			_back_t = -1.0
			me()["dead"] = 0.0
			me()["hp"] = Defs.CREW_HP
			_start_theirs()
			_stand_aboard()


## A fire in the storage room and a hole in a hull room: said beforehand.
func _trouble() -> void:
	_have_one("drones")
	var s := my_ship()
	s.fires = {Vector3i(s.cells[first_part(s, "cargo")]): 1.0}
	for i in parts(s, "hull"):
		var t := Vector3i(s.cells[i])
		var there := func(p: Vector3, q: Vector3i) -> bool: return BayDrones._near(p, q, t) and (q == t or Interior.connected(s, q, t))
		if BayDrones.way(s, _drone(s, "drones").at, there) != null:   # one the drone gets to
			s.breaches = {t: 0.0}
			break
	print("[bays] fire %s, hole %s" % [s.fires.keys(), s.breaches.keys()])


## A step skipped with F10: its drone flies all the same.
func _have_one(what: String) -> void:
	var s := my_ship()
	if _drone(s, what).is_empty():
		BayDrones.start(arena, s, _bay(s, what))


func _exit_tree() -> void:
	Net.players.erase(OWNER)


func _all_well() -> bool:
	var s := my_ship()
	return s != null and s.fires.is_empty() and s.breaches.values().all(func(v): return float(v) >= 1.0)


## A stand-in enemy at your hatch.
func _let_boarder_in() -> void:
	_have_one("drones_watch")
	var s := my_ship()
	Net.players[OWNER] = "Boarder"   # the name over its head
	arena.crew[OWNER] = {"team": FOE, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0,
		"carry": 0, "item": {}, "last_ship": 0, "cool": 0.0, "home": -1}
	for k in s.doors:
		if Interior.is_hatch(k):
			arena._put_on_foot(OWNER, s.ship_id, Interior.tile_center(Vector3i(k.x, k.y, k.z)))
			break
	arena._sync_crew.rpc(arena.crew)


## It heads for your cockpit, through your doors, as a boarder would.
func _boarder_walks(s: Node, delta: float) -> void:
	var at: Array = arena.avatar_pos.get(OWNER, [])
	if at.is_empty():
		return
	var p: Vector3 = at[1]
	var path := tile_path(s, Interior.tile_of(p), Interior.seat_tile(s, "helm"))
	if path.size() < 3:
		return
	var k: Vector4i = Doorways.key(path[0], path[1])
	if s.doors.get(k, Interior.DOOR_OPEN) == Interior.DOOR_CLOSED:
		arena._set_door(s, k, Interior.DOOR_OPEN)
	var goal: Vector3 = Interior.tile_center(path[1])
	var dir := goal - p
	arena.avatar_pos[OWNER] = [s.ship_id, p.move_toward(Vector3(goal.x, p.y, goal.z), OWNER_SPEED * delta), atan2(-dir.x, -dir.z), ""]


func _start_theirs() -> void:
	var t := them()
	var i := _bay(t, "drones_watch")
	if t.house_drones.has(i):
		BayDrones._drop(t, i)
	t.drone_rack = {}
	BayDrones.start(arena, t, i)


## Aboard an enemy ship, as far from its cockpit as it goes.
func _put_theirs() -> void:
	arena.crew.erase(OWNER)
	Net.players.erase(OWNER)
	var s := my_ship()
	var p: Vector3 = s.global_position + s.global_basis.x * 120.0
	var t := spawn("them", FOE, TENDER, tut.world(Vector3.ZERO), s.rotation.y, true)
	if t == null:
		return
	place(t, p)
	t.velocity = Vector3.ZERO
	t.set_meta("tutorial_pirate", true)
	t.set_meta("lesson_target", true)
	# Its bots are another lesson (TAKE A SHIP), but one stays in the cockpit:
	# without crew the bay is off.
	t.drones_down = PackedStringArray(Array(t.seats()).filter(func(q): return q != "helm"))
	for i in t.types.size():
		if Defs.MODULES[t.types[i]].has("weapon"):
			t.set_module_hp.rpc(i, 0.0)
	await until(func(): return BayDrones.running(t, _bay(t, "drones_watch")), 5.0)
	_seen_t = -1.0
	_start_theirs()
	_stand_aboard()


## As far from its watch drone as it can still come and see you: not behind a
## thruster's shut door.
func _stand_aboard() -> void:
	var t := them()
	var from: Vector3 = _drone(t, "drones_watch").at
	var best := Interior.tile_of(from)
	var far := 0
	for q in Interior.tiles(t):
		if not Interior.walkable(t, q) or Defs.family(t.types[Interior.tiles(t)[q][0]]) in ["thruster", "reactor", "helm", "shield"]:
			continue
		var c := Interior.tile_center(q)
		var n := tile_path(t, Interior.tile_of(from), q).size()
		var sees := func(p: Vector3, _q: Vector3i) -> bool:
			return p.distance_to(c) >= BayDrones.ELBOW and p.distance_to(c) <= BayDrones.STOP_AT + 0.4 and Interior.line_of_sight(t, p, c)
		if n > far and BayDrones.way(t, from, sees) != null:
			far = n
			best = q
	print("[bays] you stand at %s, %d tiles from their drone" % [best, far])
	arena._put_on_foot(multiplayer.get_unique_id(), t.ship_id, Interior.tile_center(best))
	ctl().teleport(Interior.tile_center(best))
	arena._sync_crew.rpc(arena.crew)


func _drone_world(s: Node, what: String) -> Variant:
	var d := _drone(s, what)
	return s.interior.global_transform * ((d.at as Vector3) + Vector3(0, 0.9, 0)) if not d.is_empty() and s.interior else null


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if _started < 2:
		out.append("end/you started %d drones, not two" % _started)
	if not _mended:
		out.append("end/the drone did not mend")
	if _boarder_by == "":
		out.append("end/the watch drone did not stop the boarder")
	if _seen_t < 0.0:
		out.append("end/their watch drone never saw you")
	if _beaten == "":
		out.append("end/their watch drone was not beaten")
	return out


# --- Sheet stills ----------------------------------------------------------------

## The camera beside `at` (ship-local) inside ship s, `from` its side.
func _cam_in(s: Node, at: Vector3, from: Vector3, dist: float) -> void:
	var x: Transform3D = s.interior.global_transform
	await sheet_cam(x * (at + Vector3(0, 0.8, 0)), x * (at + from), dist)


func _pose_bay() -> void:
	var s := my_ship()
	await _look_down(s, s.cell_pos(_bay(s, "drones")), Vector3(1.8, 3.6, 1.0))


func _pose_start() -> void:
	var s := my_ship()
	await until(func(): return ctl()._hold_t > 1.0 and _has_battery(), 60.0)
	var at: Vector3 = s.cell_pos(_bay(s, "drones"))
	ctl().teleport(at + Vector3(1.5, -0.1, 0.6))   # beside its rack, not beyond the wall
	await _cam_in(s, at, Vector3(1.0, 0, -0.4), 5.0)


## Until s's drone does `job`, then close to it (and to `other`).
func _pose_mend() -> void:
	var s := my_ship()
	await until(func(): return str(_drone(s, "drones").get("job", "")) == "fire", 60.0)
	var a: Vector3 = _drone(s, "drones").get("at", Vector3.ZERO)
	var b: Vector3 = Interior.tile_center(s.fires.keys()[0]) if not s.fires.is_empty() else a
	await _look_down(s, a.lerp(b, 0.5), Vector3(2.4, 3.4, 0).rotated(Vector3.UP, TAU / 3.0))   # from the corridor


func _pose_watch() -> void:
	var s := my_ship()
	# The moment a shot lands, and then nearly no time: the
	# camera moves in and that same shot's line is drawn once more, to stay.
	var hp := [Defs.CREW_HP]
	await until(func(): return arena.crew.has(OWNER) and float(arena.crew[OWNER].hp) < hp[0] - 1.0, 60.0)
	Engine.time_scale = 0.02
	var a: Vector3 = _drone(s, "drones_watch").get("at", Vector3.ZERO)
	var b: Vector3 = arena.avatar_pos[OWNER][1]
	await _look_down(s, a.lerp(b, 0.5), (a - b).normalized().rotated(Vector3.UP, -1.1) * maxf(a.distance_to(b), 3.0) * 1.35 + Vector3.UP * 3.8)
	arena._hand_shot_fx(s.ship_id, a + Vector3(0, 0.4, 0), b + Vector3(0, 1.0, 0), s.team, OWNER)
	await frames(1)


## Steeper than sheet_cam: over a room's walls onto what stands in it.
func _look_down(s: Node, at: Vector3, off: Vector3) -> void:
	await _cam_in(s, at, off, 4.0)
	var x: Transform3D = s.interior.global_transform
	_sheet_pin.xf = Transform3D(Basis.IDENTITY, x * (at + off)).looking_at(x * at, Vector3.UP)
	await frames(3)


func _pose_drone(s: Node, what: String, job: String, other: Callable, dist: float) -> void:
	await until(func(): return str(_drone(s, what).get("job", "")) == job, 60.0)
	var a: Vector3 = _drone(s, what).get("at", Vector3.ZERO)
	var b: Vector3 = other.call()
	var side := (b - a).cross(Vector3.UP).normalized() if a.distance_to(b) > 0.3 else Vector3(1, 0, 1)
	await _cam_in(s, (a + b) * 0.5, side, dist)


# --- Steps ----------------------------------------------------------------------

func _has_battery() -> bool:
	return int(me().get("carry", 0)) >= 1


func _use_until(i: int, done: Callable) -> void:
	for k in 3:
		await walk_to(my_ship(), i, 25.0)
		key(Keybinds.key("use"), true)
		await until(done, 8.0)
		key(Keybinds.key("use"), false)
		if done.call():
			return


func _battery_step(id: String, text: String) -> Dictionary:
	return {"id": id, "text": text,
		"check": _has_battery,
		"marker": func(): return part_world(my_ship(), first_part(my_ship(), "reactor")), "label": "REACTOR: BATTERIES",
		"solve": func(): await _use_until(first_part(my_ship(), "reactor"), _has_battery), "limit": 60.0}


func _start_step(id: String, what: String, label: String, text: String) -> Dictionary:
	return {"id": id, "text": text,
		"check": func():
			var on: bool = not _drone(my_ship(), what).is_empty()
			if on:
				_started += 1
			return on,
		"marker": func(): return part_world(my_ship(), _bay(my_ship(), what)), "label": label,
		"hint": "No battery in your hands? The reactor has more.",
		"solve": func(): await _use_until(_bay(my_ship(), what), func(): return not _drone(my_ship(), what).is_empty()), "limit": 60.0}


## The two first steps of the mending bay are pictures of the sheet too.
func _with_still(step: Dictionary, to: String, box: Array, pose: Callable, keep: Array) -> Dictionary:
	step.merge({"sheet": 0.0, "sheet_out": [{"to": to, "box": box}], "sheet_pre": pose, "sheet_post": sheet_cam_off, "sheet_keep": keep})
	return step


## No "TO THE COCKPIT: take over from the BOT" while the lesson sends you
## elsewhere: one instruction at a time.
func steps() -> Array:
	var all := _steps_all()
	for st: Dictionary in all:
		var quiet: Array = st.get("quiet", [])
		if not "job_seat" in quiet:
			st["quiet"] = quiet + ["job_seat"]
	return all


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "DRONE BAYS",
			"text": "A drone bay holds %d drones on racks and does nothing by itself. Somebody carries it a **battery** and starts one. One drone at a time." % BayDrones.BODIES},
		_with_still(_battery_step("battery", "Walk to the **reactor** and hold {USE} to take a battery."),
			"bays/bay", [300, 60, 1100, 510], _pose_bay, []),
		_with_still(_start_step("start", "drones", "MENDING DRONE BAY", "Carry it to the **mending bay** and hold {USE} for %d s." % int(BayDrones.START)),
			"bays/start", [296, 200, 1106, 656], _pose_start, ["keys"]),
		{"id": "mend", "enter": _trouble, "sheet": 0.0, "sheet_out": [{"to": "bays/mend", "box": [296, 100, 1106, 556]}], "sheet_post": sheet_cam_off,
			"sheet_pre": _pose_mend, "quiet": ["job_fire"],
			"text": "A room now burns and another has a hole. **Hands off**: the drone puts out the fire, then closes the hole. Half as fast as you, but you are free to fight.",
			"check": func():
				if _all_well():
					_mended = true
				return _mended,
			"marker": func(): return _drone_world(my_ship(), "drones"), "label": "MENDING DRONE",
			"solve": func(): await until(_all_well, 100.0), "limit": 120.0},
		_battery_step("battery2", "Now the other bay. It needs a battery too: back to the **reactor**, hold {USE}."),
		_start_step("start2", "drones_watch", "WATCH DRONE BAY", "Carry it to the **watch bay** and hold {USE}."),
		{"id": "watch", "enter": _let_boarder_in, "sheet": 0.0, "sheet_out": [{"to": "bays/watch", "box": [400, 170, 896, 448]}], "sheet_post": func(): Engine.time_scale = 1.0; sheet_cam_off(),
			"sheet_pre": _pose_watch,
			"text": "A boarder came in at your hatch and heads for the cockpit. The **watch drone** goes there and shoots.",
			"check": func(): return _boarder_by != "",
			"marker": func(): return _drone_world(my_ship(), "drones_watch"), "label": "WATCH DRONE",
			"solve": func(): await until(func(): return _boarder_by != "", 40.0), "limit": 60.0},
		{"id": "turn", "enter": _put_theirs, "sheet": 0.0, "sheet_out": [{"to": "bays/turn", "box": [360, 220, 980, 569]}], "sheet_post": sheet_cam_off,
			"sheet_pre": func(): await _pose_drone(them(), "drones_watch", "aim", func(): return my_local(), 6.0),
			"text": "Now **you** are the boarder and this is their ship. Its watch drone comes, sees you and turns to you: from then on you have **%d s** before it shoots." % int(BayDrones.AIM),
			"check": func(): return _seen_t > 0.0 and Defs.game_time() - _seen_t > SEEN_FOR,
			"marker": func(): return _drone_world(them(), "drones_watch"), "label": "WATCH DRONE",
			"solve": func(): await until(func(): return _seen_t > 0.0 and Defs.game_time() - _seen_t > SEEN_FOR, 40.0), "limit": 60.0},
		{"id": "beat", "sheet": 0.0, "sheet_out": [{"to": "bays/beat", "box": [296, 262, 1110, 720]}], "sheet_keep": ["keys"], "sheet_post": func(): Engine.time_scale = 1.0; sheet_cam_off(),
			"sheet_pre": func():
				await until(func(): return float(_drone(them(), "drones_watch").get("hp", 999.0)) < BayDrones.HP.watch * 0.7, 60.0)
				await until(func(): return str(_drone(them(), "drones_watch").get("job", "")) == "shoot", 10.0)
				Engine.time_scale = 0.02   # one more second and it is beaten
				await _pose_drone(them(), "drones_watch", "shoot", func(): return my_local(), 5.0),
			"text": "Now it is real. Click to shoot it, **%d hits**, or break its bay. Don't run past it: it is faster than you." % ceili(float(BayDrones.HP.watch) / Defs.PISTOL_DAMAGE),
			"check": func(): return _beaten != "",
			"marker": func(): return _drone_world(them(), "drones_watch"), "label": "WATCH DRONE",
			"hint": "Two people beat it easily. A closed door stops its shots, and yours.",
			"solve": func():
				for k in 4:
					await until(_aboard, 10.0)
					await _shoot_at(func(): return _drone_world(them(), "drones_watch"), func(): return _beaten != "", 30.0)
					if _beaten != "":
						return,
			"limit": 90.0},
		{"id": "end", "card": true, "title": "DRONE BAYS",
			"text": "Start them before you need them. A drone that is destroyed stays gone: start the next one, and a dock fills the racks again."},
	]
