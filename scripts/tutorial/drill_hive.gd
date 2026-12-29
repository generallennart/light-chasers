extends "res://scripts/tutorial/drill_bombs.gd"
## TRAINING: DRONES OUTSIDE (vision 24 Dec 2026, specs/training-outside-drones-plan.md).
## The Hive's two kinds of bay. You start its guard drone with a battery, sit
## down and watch it shoot missiles. Your lock sends the fighting drone, a ship
## beyond its reach makes it wait until you fly closer. Last an enemy Hive
## sends one at you: you shoot it down from your own turret. About three minutes.

const MISSILES_FROM := 330.0   # m
const NEAR := 380.0            # m the ship you send it at is away
const FAR := 260.0             # m beyond its reach the next one waits
const THEIRS := 300.0          # m the enemy Hive is away
const EVERY := 4.0             # s between two missiles at you
const STOPS := 3               # missiles it has to stop

var _gone := {}             # their missiles in flight: id -> last place
var _stops := 0
var _fire_t := 0.0
var _shots := 0
var _hit_it := false        # your drone fired at the ship you locked
var _waited := false        # it said that ship is too far
var _went := false          # and went once you were closer
var _their_drone := -1      # the bay it came from, -1 = none out yet
var _downed := false


func setup_host() -> void:
	_held = false
	_take_ship("Hive", "crew")   # on foot


# --- Stage --------------------------------------------------------------------

func _bay(s: Node, what: String) -> int:
	return Array(s.types).find(what) if s else -1


func _drone(s: Node, what: String) -> Dictionary:
	return s.house_drones.get(_bay(s, what), {}) if s else {}


func _out(s: Node, what: String) -> Variant:
	var d := _drone(s, what)
	return OutDrones.world(s, d) if not d.is_empty() else null


## Steps skipped with F10: the guard drone flies and you sit all the same.
func _at_helm() -> void:
	var s := my_ship()
	if _drone(s, "drones_guard").is_empty():
		BayDrones.start(arena, s, _bay(s, "drones_guard"))
	if not seated("helm"):
		arena.request_seat(s.ship_id, "helm")


## A boat that only fires missiles at you.
func _put_boat() -> void:
	_at_helm()
	_send_off()
	var p := _clear_spot(MISSILES_FROM, 0.0)
	var e := _spawn_pirate("foe", boat("Kp", "Practice missile boat"), p, _face_me(p), 1.0)
	if e:
		e.set_meta("tutorial_safe", true)
		e.set_meta("lesson_target", true)
	_fire_t = 2.0
	_stops = 0


## The ship to lock, `dist` ahead. Your gunner starts the fighting drone.
func _put_prey(dist: float) -> void:
	_at_helm()
	_send_off()
	var p := _clear_spot(dist, 0.0)
	var d := _spawn_pirate("drone", boat("h ", "Practice ship"), p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("lesson_target", true)
	var s := my_ship()
	if _drone(s, "drones_fight").is_empty():
		BayDrones.start(arena, s, _bay(s, "drones_fight"))


## Your racks are empty and an enemy Hive sends its drone. You sit at the turret.
func _put_theirs() -> void:
	_send_off()
	var s := my_ship()
	for i in s.house_drones.keys():
		BayDrones._drop(s, i)
	arena.request_seat(s.ship_id, SEAT)
	var p := _clear_spot(THEIRS, 0.0)
	var e := _spawn_pirate("foe", Designs.HIVE, p, _face_me(p), 1.0)
	if e == null:
		return
	e.set_meta("tutorial_safe", true)
	e.set_meta("lesson_target", true)
	e.target_id = s.ship_id
	await until(func(): return BayDrones.running(e, _bay(e, "drones_fight")), 5.0)
	_send_theirs()


func _send_theirs() -> void:
	var e := ship_of("foe")
	var i := _bay(e, "drones_fight")
	e.drone_rack = {}
	if BayDrones.start(arena, e, i):
		_their_drone = i


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship():
		# Your gunner looks on: what is hit here, your drones hit.
		if arena.crew.get(multiplayer.get_unique_id(), {}).get("seat", "") == seat:
			return false
		s.inputs[seat] = {}
		return true
	if s == ship_of("foe") and seat == "helm" and not s.has_meta("lesson_done"):
		s.inputs[seat] = {"volley": _shots}
		return true
	s.inputs[seat] = {}
	return true


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var me := my_ship()
	if s != me:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		if s == ship_of("foe") and me and not s.has_meta("lesson_done"):
			s.target_id = me.ship_id
			s.look_at(me.global_position)
	elif not tut.step().get("id", "") in ["send", "far"]:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	match tut.step().get("id", ""):
		"guard":
			_watch_missiles(delta)
		"send":
			var d := _drone(my_ship(), "drones_fight")
			if d.get("job", "") == "shoot" and _locked_on("drone"):
				_hit_it = true
		"far":
			var line := OutDrones.line(arena, my_ship())
			if line.contains("waits") and line.contains(" away"):
				_waited = true
			elif _waited and int(_drone(my_ship(), "drones_fight").get("foe", 0)) == my_ship().target_id and _locked_on("drone"):
				_went = true
		"beat":
			var e := ship_of("foe")
			if _their_drone >= 0 and e and not e.house_drones.has(_their_drone):
				_downed = true


## Missiles that end well away from your hull while the guard drone fires.
func _watch_missiles(delta: float) -> void:
	var s := my_ship()
	var e := ship_of("foe")
	if s == null or e == null:
		return
	var now := {}
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.owner == e.ship_id:
			now[id] = p.pos
	for id in _gone:
		if not now.has(id):
			var off: float = (_gone[id] as Vector3).distance_to(s.global_position) - s.radius
			if off > 8.0 and off < 150.0:
				_stops += 1
			print("[hive] a missile ended %.0f m from the hull" % off)
	_gone = now
	_fire_t -= delta
	if _fire_t <= 0.0:
		_fire_t = EVERY
		_shots += 1
		for i in e.types.size():
			e.cooldown[i] = 0.0


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if _stops < STOPS:
		out.append("end/the guard drone stopped %d missiles, not %d" % [_stops, STOPS])
	if not _hit_it:
		out.append("end/the fighting drone did not fire at the ship you locked")
	if not _waited or not _went:
		out.append("end/it did not wait for the far ship and then go")
	if not _downed:
		out.append("end/you shot no enemy drone down")
	return out


# --- Sheet stills ----------------------------------------------------------------

## The guard drone just out of its bay's open side, seen from behind the stern.
func _pose_way() -> void:
	_posing = true   # you are still on foot: the rooms are open, the bay with its rack shows too
	var s := my_ship()
	var i := _bay(s, "drones_guard")
	BayDrones._drop(s, i)
	s.drone_rack = {}
	BayDrones.start(arena, s, i)
	await until(func(): return _out(s, "drones_guard") != null and _out(s, "drones_guard").distance_to(s.global_transform * OutDrones.gate(s, i)) > 3.0, 5.0)
	_freeze()
	var gate: Vector3 = s.global_transform * OutDrones.gate(s, i)
	await sheet_cam(gate, gate + s.global_basis.z * 10.0 + s.global_basis.x * 5.0, 26.0)


func _pose_start() -> void:
	var s := my_ship()
	await until(func(): return ctl()._hold_t > 1.0 and _has_battery(), 60.0)
	var x: Transform3D = s.interior.global_transform
	var at: Vector3 = s.cell_pos(_bay(s, "drones_guard"))
	await sheet_cam(x * (at + Vector3(0, 0.8, 0)), x * (at + Vector3(1, 0, -0.4)), 6.0)


func _pose_guard() -> void:
	var s := my_ship()
	await until(func(): return _drone(s, "drones_guard").get("job", "") == "shoot" and _gone.values().any(func(p): return p.distance_to(_out(s, "drones_guard")) < 50.0), 60.0)
	_freeze()
	var hot: Vector3 = _gone.values()[0]
	var at: Vector3 = _out(s, "drones_guard")
	var way: Vector3 = (hot - at).normalized()
	# Over its shoulder: the drone, its beam and the missile coming in.
	await sheet_cam(at, at - way, 10.0)
	_sheet_pin.xf = Transform3D(Basis.IDENTITY, at - way * 9.0 + Vector3.UP * 5.0 + way.cross(Vector3.UP) * 6.0).looking_at(at.lerp(hot, 0.35), Vector3.UP)
	await frames(2)


## What flies would be gone when the still is taken: nearly no time passes.
func _freeze() -> void:
	Engine.time_scale = 0.02


func _thaw() -> void:
	Engine.time_scale = 1.0
	_posing = false
	sheet_cam_off()


## From behind your drone while it fires at the ship you locked.
func _pose_send() -> void:
	_posing = true
	await until(func(): return _drone(my_ship(), "drones_fight").get("job", "") == "shoot", 90.0)
	_freeze()
	var at: Vector3 = _out(my_ship(), "drones_fight")
	var foe: Vector3 = _mark("drone")
	var out := (at - foe).normalized()
	await sheet_cam(at, at + out, 10.0)
	_sheet_pin.xf = Transform3D(Basis.IDENTITY, at + out * 11.0 + Vector3.UP * 4.0 + out.cross(Vector3.UP) * 4.0).looking_at(at.lerp(foe, 0.3), Vector3.UP)
	await frames(2)


## Their drone from beside it, the moment your bolts reach it.
func _pose_beat() -> void:
	_posing = true
	await until(func(): return _bolt_at_it() != null, 90.0)
	_freeze()
	var at = _out(ship_of("foe"), "drones_fight")
	if at == null:
		return
	var way: Vector3 = (at - _turret()).normalized()   # the way your bolts fly
	await sheet_cam(at, at - way, 10.0)
	_sheet_pin.xf = Transform3D(Basis.IDENTITY, at - way * 7.0 + way.cross(Vector3.UP) * 10.0 + Vector3.UP * 5.0).looking_at(at - way * 3.0, Vector3.UP)
	await frames(2)


## The place of a bolt of yours just before their drone, or null.
func _bolt_at_it() -> Variant:
	var at = _out(ship_of("foe"), "drones_fight")
	if at == null or _their_drone < 0:
		return null
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.owner == my_ship().ship_id and p.pos.distance_to(at) < 9.0:
			return p.pos
	return null

var _posing := false


# --- Autoplay -------------------------------------------------------------------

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


## Where your turret has to point to meet their drone.
func _meet() -> Vector3:
	var e := ship_of("foe")
	var s := my_ship()
	if e == null or not e.house_drones.has(_their_drone):
		return s.global_position - s.global_basis.z * 100.0
	return OutDrones.meet(e, _their_drone, s, _turret(), Clarity.speed(Defs.WEAPONS[Defs.MODULES[s.types[_gun1()]].weapon]))


func _gun1() -> int:
	return Array(my_ship().seat_of).find(SEAT)


func _turret() -> Vector3:
	var p = part_world(my_ship(), _gun1())
	return p if p != null else my_ship().global_position


func _still(step: Dictionary, to: String, box: Array, pose: Callable, keep := []) -> Dictionary:
	step.merge({"sheet": 0.0, "sheet_out": [{"to": "hive/" + to, "box": box}], "sheet_pre": pose, "sheet_post": _thaw, "sheet_keep": keep})
	return step


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "DRONES OUTSIDE",
			"text": "The **Hive** carries drones that fly outside: a **point defence drone** for your own ship and **fighting drones** for theirs. Each needs a battery to start."},
		{"id": "battery", "text": "Take a battery: walk to the **reactor** and hold {USE}.",
			"check": _has_battery,
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "reactor")), "label": "REACTOR: BATTERIES",
			"solve": func(): await _use_until(first_part(my_ship(), "reactor"), _has_battery), "limit": 60.0},
		_still({"id": "start", "text": "Carry it to the **point defence drone bay** at the stern and hold {USE} for %d s." % int(BayDrones.START),
			"check": func(): return not _drone(my_ship(), "drones_guard").is_empty(),
			"marker": func(): return part_world(my_ship(), _bay(my_ship(), "drones_guard")), "label": "POINT DEFENCE DRONE BAY",
			"hint": "No battery in your hands? The reactor has more.",
			"solve": func(): await _use_until(_bay(my_ship(), "drones_guard"), func(): return not _drone(my_ship(), "drones_guard").is_empty()), "limit": 60.0},
			"start", [440, 265, 1240, 715], _pose_start, ["keys"]),
		_still({"id": "sit", "text": "It flies out at the stern. Go to the **cockpit** and sit down ({MAN}).",
			"check": func(): return seated("helm") and not _posing,
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "helm")), "label": "COCKPIT",
			"solve": func():
				await walk_to(my_ship(), first_part(my_ship(), "helm"), 30.0)
				await tap(Keybinds.key("man")), "limit": 60.0},
			"way", [360, 170, 1080, 575], _pose_way),
		_still({"id": "guard", "enter": _put_boat,
			"text": "A boat fires **missiles** at you. Hands off: the point defence drone flies to that side and shoots them down. It never shoots at ships.",
			"check": func(): return _stops >= STOPS,
			"marker": func(): return _out(my_ship(), "drones_guard"), "label": "POINT DEFENCE DRONE",
			"solve": func(): await until(func(): return _stops >= STOPS, 60.0), "limit": 90.0},
			"guard", [296, 280, 790, 626], _pose_guard),
		_still({"id": "send", "enter": func(): _put_prey(NEAR),
			"text": "{RIGHT CLICK} locks on to the practice ship: that sends your **fighting drone**. Without a lock it goes for a ship that fired at you.",
			"check": func(): return _hit_it and not _posing,
			"marker": func(): return _mark("drone"), "label": "PRACTICE SHIP",
			"hint": "It is started already: in a match one of you does that while another flies. The line under your weapon bar says what it is doing.",
			"solve": func():
				await _lock_solve("drone")
				await until(func(): return _hit_it, 60.0), "limit": 90.0},
			"fight", [480, 304, 980, 585], _pose_send),
		_still({"id": "far", "enter": func(): _put_prey(OutDrones.REACH + FAR),
			"text": "This one is **over %d m** away. Lock on ({RIGHT CLICK}): the drone waits at your ship. Hold {W} and fly closer until it goes." % int(OutDrones.REACH),
			"check": func(): return _went,
			"marker": func(): return _mark("drone"), "label": "PRACTICE SHIP",
			"hint": "Lock on first, then fly straight at it.",
			"solve": func():
				await _lock_solve("drone")
				await until(func(): return _waited, 10.0)
				key(KEY_W, true)
				await until(func(): return _went, 60.0)
				key(KEY_W, false), "limit": 120.0},
			"far", [310, 225, 1040, 636], func(): await until(func(): return _waited, 60.0), ["volley"]),
		_still({"id": "beat", "enter": _put_theirs,
			"text": "Your drones are gone and an enemy Hive sends one at **you**. You sit at the turret: aim at the ring beside it and fire ({CLICK}).",
			"check": func(): return _downed and not _posing,
			"marker": func(): return _out(ship_of("foe"), "drones_fight"), "label": "ENEMY DRONE",
			"hint": "It circles you. OUT OF ARC: wait, it comes round again. Point defence would do it alone.",
			"solve": func():
				await until(func(): return _their_drone >= 0, 10.0)
				await until(func(): return _downed or _out(ship_of("foe"), "drones_fight") != null and _turret().distance_to(_out(ship_of("foe"), "drones_fight")) < 160.0, 30.0)
				await _fire_until(func(): return _downed, _meet, 60.0)
				my_ship().fires = {my_ship().cells[0]: 1.0},   # guard: the end puts it out
			"limit": 120.0},
			"beat", [420, 172, 1156, 586], _pose_beat),
		{"id": "end", "enter": func(): my_ship().fires = {},   # their drone's shots can light one
			"card": true, "title": "DRONES OUTSIDE",
			"text": "Stay behind a rock and send drones by locking on. A drone that is shot down stays gone: start the next one, and at a dock new ones cost material."},
	]
