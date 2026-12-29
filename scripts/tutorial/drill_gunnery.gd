extends "res://scripts/tutorial/act_fight.gd"
## TRAINING: GUNNERY (G 2026-12-18, aspect list with vision).
## You sit at the cannon turret of a Ranger (the Gleaner has no gunner
## station); nobody flies, so the ship holds still. A practice drone: aim
## with the mouse, fire, then it starts to move: T locks it and shows where
## to lead, hold RMB to zoom, Z swaps gun view and target window, and when it
## goes behind the hull or out of the turret's arc the sight says so. Last a real
## ship that lies still: mark its engine and see every gun break that one part.
## About two minutes (reading pace).

const SHIP := "Ranger"
const SEAT := "gun1"
const DRONE := {
	"name": "Practice drone", "category": "Pirates", "size": "S",
	"note": "Training: a target with no guns and no engines.",
	"layers": {0: [
		"# h H h # ",
		"# h * h # ",
		"# h h h # ",
	]},
}
const DRONE_DIST := 160.0
const DRONE_SPEED := 14.0   # m/s sideways once it moves (the drill moves it)

var _moving := false
var _held := true      # nobody flies your ship (a lesson at the helm turns it off)
var _alive_at_kill := false
var _drift := Vector3.ZERO
var _z0 := false
var _aside := false   # sheet still: the gun turned past its arc


## Your own Ranger by the Exchange, you at its cannon (gun1). The Gleaner
## from Flight School's acts is parked out of the way.
func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	# 150 m ahead of the Gleaner: the drone goes further ahead, so the
	# parked Gleaner never sits in the line of fire.
	var p: Vector3 = old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y)
	var yaw: float = old.rotation.y
	var s := spawn("me", old.team, SHIP, tut.world(Vector3.ZERO), yaw, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	arena.request_seat(s.ship_id, SEAT)


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if s == my_ship() and _joined > 0 and arena.crew.has(FRIEND):
		s.inputs["helm"] = {"volley": _joined}   # Anna fires along (she holds a seat: seat_input never asks for it)
	var d := ship_of("drone")
	if s == d and _moving and d != null:
		# Slides side to side across the cannon's front so leading matters.
		var t := Time.get_ticks_msec() / 1000.0
		d.velocity = _drift * DRONE_SPEED * signf(sin(t * 0.35))
	elif s == my_ship() and _held:
		s.velocity = s.velocity.move_toward(Vector3.ZERO, 2.0)   # nobody flies: hold still


func _drone_at() -> Variant:
	var d := ship_of("drone")
	return d.global_position if d else null


func _turret() -> Vector3:
	var s := my_ship()
	var i := first_part(s, "cannon") if s else -1
	var p = part_world(s, i) if i >= 0 else null
	return p if p != null else (s.global_position if s else Vector3.ZERO)


func _aim() -> Vector3:
	var s := my_ship()
	if s == null:
		return Vector3.FORWARD
	var inp: Dictionary = s.inputs.get(SEAT, {})
	return inp.get("aim", -s.global_basis.z)


func _on_drone() -> float:
	var d := ship_of("drone")
	if d == null:
		return PI
	return _aim().angle_to(d.global_position - _turret())


func _target_locked() -> bool:
	var d := ship_of("drone")
	var s := my_ship()
	return d != null and s != null and int(s.target_id) == d.ship_id


## The drone where you can see it: ahead of the Ranger, a little up, so the
## turret on top has a clear line.
func _spawn_drone() -> void:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	var p: Vector3 = s.global_position + f.normalized() * DRONE_DIST + Vector3.UP * 25.0
	var d := _spawn_pirate("drone", DRONE, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
	_drift = f.normalized().cross(Vector3.UP).normalized()


func _start_moving() -> void:
	_mend_drone()   # whole again: the moving part is the practice
	_moving = true


func _mend_drone() -> void:
	var d := ship_of("drone")
	if d:
		for i in d.types.size():
			if d.max_hp[i] > 0.0:
				d.set_module_hp.rpc(i, d.max_hp[i])


func _part_marked() -> bool:
	var s := my_ship()
	var d := ship_of("drone")
	return s != null and d != null and s.target_id == d.ship_id and s.target_module >= 0


func _mark_one(role := "drone", spot := _drone_at, done := _part_marked) -> void:
	if Clarity.gun_pov:
		await tap(KEY_Z)
	var split: Control = ctl()._split
	await until(func(): return not Clarity.gun_pov and split.cursor_aims("gun1"), 5.0)
	for _k in 4:
		await until(func():
			var at = split._project(1, spot.call())
			if at != null:
				get_viewport().warp_mouse(at)
			return split.hover_ship == ship_of(role), 5.0)
		free_button(MOUSE_BUTTON_RIGHT, true)
		await wait(0.2)
		free_button(MOUSE_BUTTON_RIGHT, false)
		if await until(done, 2.0):
			return


## Now it may break. Until here it could not: your pilot shoots what you lock,
## and had it dead in 8 s while you were still reading about the views.
func _drone_breaks() -> void:
	_alive_at_kill = ship_of("drone") != null and not _dead("drone")
	var d := ship_of("drone")
	if _alive_at_kill:
		_mend_drone()
		d.remove_meta("tutorial_safe")


## The last target is a real ship: a Lancer lies still, its tail to you, and does
## not fire. One of its engines goes in two shots (weapons' bench: 9 s; at the
## ship's middle not in 90 s). Until it is marked nothing breaks it.
const HULL := "Lancer"
const PUSH := ["thruster", "booster"]
var _engine := -1
var _marked_engine := false
var _named_so := false              # the news named the part you marked
const FRIEND := 9600             # at your helm for the last target, as in a match
const HULL_UP := 6.0            # m over you: before the pilot's fixed guns too
var _joined := 0
var _fired := 0                 # your volleys before the mark
var _nose_shots := 0            # shots of the pilot's guns that followed the mark

var _range_clear := false       # your team's other ships wait far behind you

## Nobody but the target stands in the line of fire: your team's shuttle came to
## look, and its name lay over the drone's.
func _clear_range() -> void:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	for o in arena.ships.values():
		if o != s and not o.design.get("base", false) and arena.same_space(s, o) and o.global_position.distance_to(s.global_position) < 2000.0:
			place(o, o.global_position - f.normalized() * 6000.0)
	_range_clear = true


func _spawn_hull() -> void:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	_clear_range()   # what is left of the drone leaves the line of fire
	s.target_id = 0
	s.target_module = -1
	Net.players[FRIEND] = "Anna"
	arena.crew[FRIEND] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)
	var p: Vector3 = s.global_position + f.normalized() * DRONE_DIST + Vector3.UP * HULL_UP
	var d := spawn("hull", PIRATE, HULL, p, _face_me(p) + PI, true)
	if d == null:
		return
	d.velocity = Vector3.ZERO
	d.set_meta("lesson_target", true)   # your team's shuttle leaves it to you
	d.drones_down = PackedStringArray(d.seats())
	for i in d.shield_arc_hp.size():
		d.shield_arc_hp[i] = 0.0
	_engine = tail_engine(d)
	_marked_engine = false
	_named_so = false


func _exit_tree() -> void:
	if arena.crew.erase(FRIEND):
		Net.players.erase(FRIEND)


## The living engine at a ship's tail, the one nearest its middle line.
static func tail_engine(d: Node) -> int:
	var best := -1
	for i in d.types.size():
		if d.types[i] == "thruster" and d.hp[i] > 0.0 and (best < 0 or d.cell_pos(i).z - absf(d.cell_pos(i).x) * 0.1 > d.cell_pos(best).z - absf(d.cell_pos(best).x) * 0.1):
			best = i
	return best


func _engine_at() -> Variant:
	return part_world(ship_of("hull"), _engine)


## The part that is truly marked, in the same word as the news and the bar.
func _engine_name() -> String:
	var d := ship_of("hull")
	return Clarity.part_name(d.types[_engine]).to_upper() if d != null and _engine >= 0 else "THRUSTER"


func _engine_gone() -> bool:
	var d := ship_of("hull")
	return d == null or not d.alive or (_engine >= 0 and d.hp[_engine] <= 0.0)


func seat_input(s: Node, seat: String) -> bool:
	if my_ship() != null and s != my_ship() and s.team == my_ship().team and tut.lesson == self and not tut.free_play and _range_clear:
		s.inputs[seat] = {}
		s.velocity = Vector3.ZERO   # your team's other ships wait where they are
		return true
	return super.seat_input(s, seat)


func tick(delta: float) -> void:
	super.tick(delta)
	var d := ship_of("hull")
	var s := my_ship()
	if d == null or s == null or tut.lesson != self or tut.step().get("id", "") != "part":
		return
	d.velocity = Vector3.ZERO
	# Any of them will do: a booster sits right before each thruster.
	if s.target_id == d.ship_id and s.target_module >= 0 and d.hp[s.target_module] > 0.0 and Defs.family(d.types[s.target_module]) in PUSH:
		_engine = s.target_module
		_marked_engine = true
	if _marked_engine and str(ctl().plates.now.get("text", "")).to_upper().contains(("%s %s" % [d.design.name, _engine_name()]).to_upper()):
		_named_so = true
	if not _marked_engine:
		for i in d.types.size():
			if Defs.family(d.types[i]) in PUSH:
				d.hp[i] = d.max_hp[i]
		_fired = ctl()._volley
	elif s.target_module == _engine and (_joined > 0 or ctl()._volley > _fired):
		_joined = int(Defs.game_time())   # from your first shot on Anna fires too, as fast as her guns charge
	for i in s.types.size():
		if s.seat_of[i] == "helm" and Defs.MODULES.get(s.types[i], {}).has("weapon") and _joined > 0 and s.cooldown[i] > 0.0:
			_nose_shots += 1


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if not _alive_at_kill:
		out.append("end/the drone was dead before you were asked to break it")
	if not _marked_engine or not _engine_gone():
		out.append("end/the marked engine did not go")
	if not _named_so:
		out.append("end/the news did not name the part you marked: %s" % _engine_name())
	if _nose_shots == 0:
		out.append("end/the pilot's guns did not follow the mark")
	return out


## Autoplay: turn the gun onto `p` (the cursor when it aims, else the
## gun's view angles, as mouse motion sets them).
func _aim_at(p: Vector3) -> void:
	var c := ctl()
	var s := my_ship()
	if c == null or s == null:
		return
	if _aside:
		# The AIM picture: the gun swung hard aside, so the sight shows its
		# dashed edge and OUT OF ARC (never sitting on the drone's label).
		if c._cursor_aims():
			var vs := get_viewport().get_visible_rect().size
			get_viewport().warp_mouse(Vector2(vs.x * 0.93, vs.y * 0.5))
		else:
			var ld: Vector3 = (s.global_basis.inverse() * (p - _turret())).normalized()
			c._aim_yaw = atan2(-ld.x, -ld.z) - 2.0
			c._aim_pitch = 0.0
		return
	if c._cursor_aims():
		# No mouse capture (a free cursor, or xvfb in tests): the gun aims
		# where the cursor points, so put the cursor on the target.
		var cam := get_viewport().get_camera_3d()
		if cam and not cam.is_position_behind(p):
			get_viewport().warp_mouse(cam.unproject_position(p))
		elif cam:   # behind you: turn to the side it lies on
			var vs := get_viewport().get_visible_rect().size
			get_viewport().warp_mouse(Vector2(vs.x * (0.93 if cam.global_basis.x.dot(p - cam.global_position) > 0.0 else 0.07), vs.y * 0.5))
		return
	var local_d: Vector3 = (s.global_basis.inverse() * (p - _turret())).normalized()
	var yaw := atan2(-local_d.x, -local_d.z)
	var pitch := asin(clampf(local_d.y, -1.0, 1.0))
	# Synthetic mouse motion stacks up between frames under a slow test
	# display and overshoots; the test turns the gun the way the mouse would.
	c._aim_yaw = yaw
	c._aim_pitch = pitch


func _lead_point() -> Vector3:
	var d := ship_of("drone")
	if d == null:
		return Vector3.ZERO
	var t: float = _turret().distance_to(d.global_position) / 300.0   # rough shell flight time
	return d.global_position + d.velocity * t


func _fire_until(cond: Callable, aim: Callable, limit: float) -> void:
	button(MOUSE_BUTTON_LEFT, true)
	var v0: int = ctl()._volley
	await until(func(): _aim_at(aim.call()); return cond.call() or ctl()._volley > v0, 4.0)
	if not cond.call() and ctl()._volley == v0:
		ctl()._autofire[SEAT] = true   # xvfb may never capture the mouse
	await until(func(): _aim_at(aim.call()); return cond.call(), limit)
	ctl()._autofire.erase(SEAT)
	button(MOUSE_BUTTON_LEFT, false)


func steps() -> Array:
	return _steps_all().filter(func(st): return not st.get("sheet_only", false) or tut.sheet_shots != "")


## Sheet still only (finding's SCANNERS card): you take the helm of a
## Pathfinder (a scout with a real scanner) and lock a fresh drone; the
## target window then shows its inside.
var _scan_ready := false


func _scan_pose() -> void:
	_scan_ready = false
	var old := my_ship()
	if old == null:
		_scan_ready = true
		return
	var f: Vector3 = -old.global_basis.z
	f.y = 0.0
	f = f.normalized()
	var at: Vector3 = old.global_position + f.cross(Vector3.UP) * 90.0
	var sc := spawn("me", old.team, "Pathfinder", tut.world(Vector3.ZERO), old.rotation.y, true)
	if sc == null:
		_scan_ready = true
		return
	place(sc, at)
	sc.velocity = Vector3.ZERO
	sc.set_meta("lesson_target", true)   # the Ranger you scan has a crew: it leaves you whole
	# A crewed ship with rooms: the scan opens its roof (rooms, crew, damage).
	var dp: Vector3 = at + f * 70.0
	var d := spawn("drone2", PIRATE, "Ranger", dp, _face_me(dp), true)
	if d:
		d.velocity = Vector3.ZERO
		for i in parts(d, "thruster").slice(0, 1):
			d.hp[i] *= 0.3   # one cracked part, so "damage" shows too
	arena.request_seat(sc.ship_id, "helm")
	await wait(1.5)
	if d:
		sc.target_id = d.ship_id
		sheet_cam(d.global_position, sc.global_position, 34.0)
	await wait(2.0)
	_scan_ready = true


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "GUNNERY",
			"text": "You sit at the cannon on top of a Ranger. In a match a friend flies it; here it holds still. You aim and fire at a practice drone ahead. Nothing here can hurt you."},
		# QA r18: AIM tight on the X and its words, so they read big.
		{"id": "aim", "sheet_out": [{"box": [445, 328, 835, 422]}], "sheet": 0.1, "sheet_pre": func(): await wait(1.2),
			"sheet_post": func():
				_aside = false
				# back toward the drone: a gun POV swung past its arc can leave
				# the drone behind the camera, where the cursor can't find it
				var c := ctl()
				if c and c._cursor_aims():
					var vs := get_viewport().get_visible_rect().size
					get_viewport().warp_mouse(Vector2(vs.x * 0.07, vs.y * 0.5))
				elif c:
					var s := my_ship()
					var ld: Vector3 = (s.global_basis.inverse() * (_drone_at() - _turret())).normalized()
					c._aim_yaw = atan2(-ld.x, -ld.z),
			"text": "Move the {MOUSE} to aim the cannon. Put the crosshair on the drone.",
			"enter": func(): _clear_range(); _spawn_drone(); _aside = tut.sheet_shots != "",
			"check": func(): return not _aside and _on_drone() < 0.06,
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "The dashed edge is how far the turret can turn.",
			"solve": func():
				await until(func(): _aim_at(ship_of("drone").global_position); return not _aside, 60.0)   # the still is slow to take
				await until(func(): _aim_at(ship_of("drone").global_position); return _on_drone() < 0.03, 20.0),
			"limit": 90.0},
		{"id": "fire", "sheet": 1.5, "sheet_keep": ["volley"], "sheet_focus": func(): return [Rect2(474.0, 574.0, 332.0, 130.0)], "text": "{CLICK} to fire. Hit the drone.",
			"check": func(): return _health("drone") < 0.97,
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "The bar at the bottom fills while the gun charges: it fires when full.",
			"solve": func(): await _fire_until(func(): return _health("drone") < 0.97, func(): return ship_of("drone").global_position, 20.0)},
		{"id": "lock", "sheet_out": [], "sheet": 0.2, "sheet_focus": func(): return [[_lead_point(), 22.0], [_drone_at(), -40.0]], "text": "Now it moves. {T} locks the nearest enemy and marks where to lead; {T} again picks the next one.",
			"enter": func(): _start_moving(); my_ship().target_id = 0,
			"check": _target_locked,
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "Shells take time to fly: aim at the lead mark, not the ship.",
			"solve": func():
				for _k in 6:
					await tap(KEY_T)
					if await until(_target_locked, 2.0):
						break},
		{"id": "zoom", "sheet_out": [{"to": "gunnery/lock", "box": [565, 285, 885, 465]}, {"to": "gunnery/zoom", "box": [565, 285, 885, 465], "pair": ["view", [565, 285, 885, 465]], "captions": ["normal", "holding RIGHT CLICK"]}], "sheet": 0.1, "sheet_keep": ["window"], "enter": beat_arm,
			"sheet_pre": func(): await beat_pre(); await wait(1.2), "sheet_post": beat_post,
			"text": "Hold {RIGHT CLICK} to zoom in.",
			"check": func(): return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and (tut.sheet_shots == "" or _beat_go),
			"solve": func(): button(MOUSE_BUTTON_RIGHT, true); await beat(); await wait(1.5); button(MOUSE_BUTTON_RIGHT, false)},
		{"id": "view", "sheet_out": [], "sheet": 0.1, "sheet_keep": ["window"], "enter": func(): _z0 = Clarity.gun_pov; beat_arm(),
			"sheet_pre": beat_pre, "sheet_post": beat_post,
			"text": "{Z} swaps the gun view and the target window. Try it.",
			"check": func(): return Clarity.gun_pov != _z0,
			"hint": "Gun view aims where the gun points. The target window shows the enemy up close.",
			"solve": func(): await beat(); await tap(KEY_Z)},
		{"id": "view2", "sheet_out": [{"to": "gunnery/view", "box": [744, 0, 1280, 460], "pair": ["view", [565, 285, 885, 465]], "height": 230, "captions": ["gun view", "target window"], "caption_size": 26}], "sheet_only": true, "sheet": 0.5, "sheet_keep": ["window"], "text": "",
			# The still waits for the target window to be fully up (a still
			# taken while it fades in left the HUD flag flickering).
			"sheet_pre": func():
				await until(func(): return Clarity.card_windows.any(func(r): return r.position.x >= 700.0), 3.0)
				await wait(0.6),
			"check": func(): return tut._t_step > 5.0,
			"solve": func(): await until(func(): return tut._t_step > 5.0, 10.0)},
		{"id": "mark", "text": "Shots go to the part you point at. **Mark one**: {RIGHT CLICK} in the target window.",
			"enter": func(): my_ship().target_module = -1,
			"check": _part_marked,
			"hint": "Marked, every gun's shots go to it. {Z} opens the target window.",
			"solve": _mark_one, "limit": 40.0},
		{"id": "kill", "enter": _drone_breaks, "sheet_out": [{"box": [470, 270, 810, 460], "ring": [640, 366, 44]}], "sheet": 0.3,
			"sheet_pre": func(): await until(func(): return _health("drone") < 0.55 or _dead("drone"), 30.0), "sheet_focus": func(): return [[_lead_point(), 22.0], [_drone_at(), -40.0]], "text": "Lead it and break the drone.",
			"check": func(): return _dead("drone"),
			"progress": func(): return 1.0 - _health("drone"),
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "Put the crosshair on the lead mark ahead of the drone and hold {CLICK}.",
			"solve": func():
				if Clarity.gun_pov != _z0:
					await tap(KEY_Z)   # back to the view you started in
				await _fire_until(func(): return _dead("drone"), _lead_point, 80.0),
			"limit": 100.0},
		{"id": "part", "enter": _spawn_hull,
			"text": "A real ship, and Anna flies. **Mark a thruster**: {RIGHT CLICK} in the target window. Then fire: every gun follows the mark.",
			"check": _engine_gone,
			"progress": func(): return 1.0 - ship_of("hull").hp[_engine] / ship_of("hull").max_hp[_engine] if ship_of("hull") != null and _engine >= 0 else 1.0,
			"marker": _engine_at, "label": _engine_name,
			"hint": "{T} takes the ship as your target, {Z} opens the target window.",
			"solve": func():
				await until(func(): return ship_of("hull") != null and _engine >= 0, 5.0)
				await beat()
				await tap(KEY_T)
				await _mark_one("hull", _engine_at, func(): return _marked_engine)
				await _fire_until(_engine_gone, _engine_at, 60.0),
			"limit": 90.0},
		{"id": "scan", "sheet_only": true, "sheet": 0.1, "text": "",
			"sheet_out": _scan_box,
			"sheet_pre": func():
				await until(func(): return _scan_ready, 30.0)
				# Pin the view on the scanned ship right before the still (it
				# drifts meanwhile; a still taken anywhere else moved the crop).
				var d := ship_of("drone2")
				if d and my_ship():
					sheet_cam(d.global_position, my_ship().global_position, 34.0)
				await wait(0.4),
			"sheet_post": sheet_cam_off,
			"enter": _scan_pose,
			"check": func(): return _scan_ready and tut._t_step > 36.0,
			"solve": func(): await until(func(): return _scan_ready and tut._t_step > 36.0, 48.0), "limit": 50.0},
		# QA 24 Dec: a Ranger flown alone won 0 of 6 from the helm, 3 of 6 like this.
		{"id": "alone", "card": true, "title": "ALONE IN A SHIP FOR TWO?",
			"text": "In the cockpit, lock on to the enemy ({RIGHT CLICK}), then stand up ({MAN}). The **autopilot** holds the distance while you sit here and fire the big gun yourself."},
	]


## The SCANNERS picture: the scanned ship, its roof off, kept clear of the
## ship panel at the left (vision: no cut HUD).
func _scan_box() -> Array:
	var d := ship_of("drone2")
	var b := screen_box(d.global_position if d else null, 520.0, 380.0, 0.0, "finding/scanners")
	b["slide"] = true
	return [b]
