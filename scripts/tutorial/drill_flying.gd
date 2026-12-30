extends "res://scripts/tutorial/act_fight.gd"
## TRAINING: FLYING AND FIGHTING (G 2026-12-18, aspect list with vision).
## You start seated in your Gleaner (Flight School's acts set it up silently,
## laser built). Speed up, steer with the stick, stop, climb, then a practice
## drone: lock on, circle it, boost, break it. About three minutes.
##
## The drone is a pirate (team 8) so the game treats it as a real foe (lock,
## boost, aim help), but it has no guns and no thrusters: it can't hurt you.

const DRONE := {
	"name": "Practice drone", "category": "Pirates", "size": "S",
	"note": "Training: a target with no guns and no engines.",
	"layers": {0: [
		"h h H h h ",
		"h h * h h ",
		"h h h h h ",
	]},
}

var _y0 := 0.0
var _calm_box: Array = []   # the still "locked": its box round the pirate
var _turn_to := Vector3.ZERO


## Out into open space first: 1.2 km past the Exchange, away from the star,
## so the station doesn't fill the view while you practise.
func setup_host() -> void:
	var s := my_ship()
	if s == null:
		return
	var star: Vector3 = tut.world(Vector3.ZERO)
	var out: Vector3 = s.global_position - star
	out.y = 0.0
	var p: Vector3 = s.global_position + out.normalized() * 1200.0
	for k in 8:
		var clear := true
		for r in arena.rocks:
			if (r[0] as Vector3).distance_to(p) < float(r[1]) + 300.0:
				clear = false
				break
		if clear:
			break
		p += out.normalized().rotated(Vector3.UP, 1.2) * 400.0
	place(s, p)
	s.velocity = Vector3.ZERO


func skip_to_here() -> void:
	pass


var _drone_at = null   # last place the drone was (the FIRE picture: it may be wreckage by then)

func before_simulate(s: Node) -> void:
	if s == ship_of("drone"):
		_drone_at = s.global_position
	if s == ship_of("lone"):   # its guns and engines last: only its hands stop them
		for i in s.types.size():
			if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * FLOOR:
				s.set_module_hp.rpc(i, s.max_hp[i] * FLOOR)
	if s == ship_of("chaser") and _dist_to("chaser") < CHASER_AT - 80.0:
		# It never comes as near as the words warn of: there you would be held.
		var to_you: Vector3 = (my_ship().global_position - s.global_position).normalized()
		s.velocity = my_ship().velocity + Vector3(s.velocity - my_ship().velocity) - to_you * maxf(0.0, Vector3(s.velocity - my_ship().velocity).dot(to_you))
	if s == ship_of("shooter"):   # it stays put, so both pictures show it the same size
		s.velocity = Vector3.ZERO
	if s != my_ship() or tut.free_play:
		return
	# Nothing of yours breaks or runs dry while you practise.
	for i in s.types.size():
		# A lucky shot would stop the jump again and again (25 s each time).
		if tut.step().get("id", "") == "leave" and int(Defs.MODULES[s.types[i]].get("jump", 0)) > 0 and s.hp[i] < s.max_hp[i]:
			s.set_module_hp.rpc(i, s.max_hp[i])
		if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * FLOOR:
			s.set_module_hp.rpc(i, s.max_hp[i] * FLOOR)


func _speed() -> float:
	var s := my_ship()
	return s.velocity.length() if s else 0.0


func _top() -> float:
	var s := my_ship()
	var t: float = float(s.get("normal_top")) if s and s.get("normal_top") != null else 0.0
	return t if t > 1.0 else 30.0


func _nose_to(p: Variant) -> float:
	var s := my_ship()
	if s == null or p == null:
		return PI
	return (-s.global_basis.z).angle_to((p as Vector3) - s.global_position)


## A point to turn to: `angle` off your nose, level, 500 m out.
func _set_turn(angle: float) -> void:
	_turn_to = _ahead(500.0, angle)


## A point to turn to, 500 m out, `angle` off the direction AWAY from the
## star (never toward it; the drill stays in calm space).
func _set_turn_out(angle: float) -> void:
	var s := my_ship()
	var star: Vector3 = tut.world(Vector3.ZERO)
	var out: Vector3 = s.global_position - star
	out.y = 0.0
	out = out.normalized().rotated(Vector3.UP, angle)
	_turn_to = s.global_position + out * 500.0


func _spawn_drone() -> void:
	var p := _clear_spot(140.0, 0.0)
	var d := _spawn_pirate("drone", DRONE, p, _face_me(p), 0.5)
	if d:
		d.set_meta("tutorial_safe", true)   # whole until you've circled it


func _open_drone() -> void:
	var d := ship_of("drone")
	if d:
		d.remove_meta("tutorial_safe")
		for i in d.types.size():
			d.set_module_hp.rpc(i, minf(d.hp[i], d.max_hp[i] * 0.3))
	_aim_at_part("drone", "reactor")


## The thrusters' glow at the back of your ship (the speed picture).
func _exhaust() -> Vector3:
	var s := my_ship()
	var best := Vector3.ZERO
	var found := false
	for i in s.types.size():
		if Defs.family(s.types[i]) != "thruster" or s.hp[i] <= 0.0:
			continue
		var p: Vector3 = s.cell_pos(i)
		if not found or p.z > best.z:
			best = p
			found = true
	if not found:
		return s.global_position + s.global_basis.z * float(s.get("radius")) * 0.75
	return s.global_transform * (best + Vector3(0.0, 0.0, s.CELL * 0.5))


## The boost picture: the flare on your ship and the SHIFT line that names it.
func _boost_focus() -> Array:
	var out: Array = [[my_ship().global_position, 70.0]]
	if Clarity.travel_row_on() and Clarity.travel_row_rect.size.x > 0.0:
		out.append(Clarity.travel_row_rect)
	return out


## The fire picture: the volley bar with its title line above it, one box
## round both (a box never crosses a label).
func _fire_focus() -> Array:
	var r = hud_rect("_volley_bar")
	if r == null:
		return []
	var b: Rect2 = r
	return [Rect2(b.position - Vector2(0.0, 30.0), b.size + Vector2(0.0, 30.0))]


## The circle round the drone you fly with A/D, for the sheet picture:
## from your ship onward in the way you are moving, about 3/4 of a turn.
## FIRE picture (QA r18: a bar box alone read as small print): the
## volley bar with its CHARGING line, and above it, at the
## same width, the drone your shots are breaking.
func _fire_out() -> Array:
	var r = hud_rect("_volley_bar")
	if r == null:
		return []
	var b: Rect2 = r
	var w := b.size.x + 16.0
	# Wide and low (about 2:1, the sheet's card shape) so the words stay big:
	# the CHARGING line and the bar; the drone in a strip above.
	var out := {"box": [int(b.position.x - 8.0), int(b.position.y - 30.0), int(b.end.x + 8.0), int(minf(b.end.y + 8.0, b.position.y + 54.0))]}   # the bar control runs on down to LAST VOLLEY: stop under the bar
	if _drone_at != null:
		var top: Array = screen_box(_drone_at, w, 150.0).box
		# Never a cut globe (top left, ~250 px): slide right of it.
		var dx := maxi(0, 258 - int(top[0])) if int(top[1]) < 258 else 0
		out["above"] = [int(top[0]) + dx, top[1], int(top[2]) + dx, top[3]]
	return [out]


func _orbit_path() -> Array:
	var d := ship_of("drone")
	var s := my_ship()
	if d == null or s == null:
		return []
	var c: Vector3 = d.global_position
	var rel: Vector3 = s.global_position - c
	var r := Vector2(rel.x, rel.z).length()
	var a0 := atan2(rel.z, rel.x)
	var side := Vector3(-sin(a0), 0.0, cos(a0))   # + angle direction
	var dir := 1.0 if s.velocity.dot(side) >= 0.0 else -1.0
	var out := []
	# Only the next stretch, from your ship on: the whole circle is far
	# bigger than the screen at fighting distance.
	for k in 7:
		var a := a0 + dir * (0.05 + k * 0.08)
		out.append(c + Vector3(cos(a) * r, rel.y, sin(a) * r))
	return out


func _boosting() -> bool:
	var s := my_ship()
	return s != null and bool(s.get("boosting"))


## LOCK ON's two pictures: a real pirate that shoots, once with nothing in the
## air and once with its shots on the way (its corners thick, at their widest).
func _spawn_shooter() -> void:
	await wait(3.0)   # FIRE's picture may still be on its way: this ship is not in it
	var p := _clear_spot(74.0, 0.0)
	var d := spawn("shooter", PIRATE, "Dart", p, _face_me(p), true)
	if d:
		d.set_meta("tutorial_pirate", true)


func _until_fires(on: bool) -> void:
	await until(func():
		var d := ship_of("shooter")
		if d == null or not _locked_on("shooter") or ctl()._fx.shooters.has(d.ship_id) != on:
			return false
		return not on or sin(Defs.game_time() * TAU * 0.9) > 0.7, 24.0)
	if on:
		ctl()._incoming.modulate.a = 0.0   # its plate reaches over the ship's corner
		Engine.time_scale = 0.02   # the shots must still be in the air when the still is taken


func _shooter_box() -> Array:
	var c: Array = screen_box(_mark("shooter"), 290.0, 184.0).box
	return [int(c[0]) + 65, int(c[1]) + 12, int(c[2]) + 65, int(c[3]) + 12]   # with TARGET below and FIRING AT YOU on the right


## THE PAUSE (G: an NPC is "leagues worse than a player"; NpcHands): a pirate
## alone aboard leaves its helm for every load. It has a match's own hands here,
## so its pause is the real one: 6 s about every 28.
func _spawn_lone() -> void:
	_send_off("shooter")   # only there for LOCK ON's picture
	var p := _clear_spot(260.0, 0.0)
	var d := _spawn_pirate("lone", DesignLib.get_design("Dart"), p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("npc_hands", true)
		d.set_meta("bot_haul_t", CrewDrones.CARRY_EVERY - LONE_FIRST)


func _lone_away() -> bool:
	var d := ship_of("lone")
	return d != null and NpcHands.busy(d)


## One more pirate comes: this time you leave.
func _spawn_chaser() -> void:
	tut.ejump_ok = true
	_home = arena.galaxy.ship_system(my_ship())
	var p := _clear_spot(CHASER_AT, 0.0)
	var d := _spawn_pirate("chaser", DesignLib.get_design("Dart"), p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)


func _got_away() -> bool:
	return my_ship() != null and arena.galaxy.ship_system(my_ship()) != _home


func _solve_leave() -> void:
	await _lock_solve("chaser")
	key(KEY_S, true)
	key(Keybinds.key("cruise"), true)
	for tries in 3:
		key(Keybinds.key("jump"), true)
		await until(func(): return _got_away() or int(my_ship().jump_kind) == 2, 5.0)
		key(Keybinds.key("jump"), false)
		await until(func(): return _got_away() or int(my_ship().jump_kind) != 2, Defs.EMERGENCY_CHARGE + 10.0)
		if _got_away():
			break
	key(Keybinds.key("cruise"), false)
	key(KEY_S, false)


const CHASER_AT := 500.0   # m: far enough to leave, near enough to be a fight
var _home := -1

const LONE_FIRST := 18.0   # s until its first load: time to lock on and see it shoot
const AWAY := "**It stopped shooting.** Its pilot left the cockpit to fetch a battery. Close in and fire now: you have about 6 seconds."
const BACK := "It is back in its cockpit. The next pause comes in about 20 seconds: stay close, and fire when its shots stop."
var _was_away := true

## One hit while its pilot is away. Too late: the card says so, and it comes again.
func _struck() -> bool:
	var d := ship_of("lone")
	if d == null:
		return false
	var away := _lone_away()
	if away and d.last_hit > float(d.get_meta("npc_busy")) - NpcHands.CARRY:
		return true
	if away != _was_away:
		_was_away = away
		var st: Dictionary = tut.step().duplicate()
		st["text"] = AWAY if away else BACK
		tut.hud.show_step(tut.step_i, st)
	return false


## Far behind you, out of your lock: the lesson ends in quiet.
func _send_lone_off() -> void:
	_send_off("lone")


func _send_off(who: String) -> void:
	var d := ship_of(who)
	if d == null:
		return
	key(KEY_D, false)
	if ctl().pilot_locked():
		ctl()._pilot_toggle_lock()
	place(d, d.global_position + Vector3(0, 0, 9000).rotated(Vector3.UP, my_ship().rotation.y))
	d.set_meta("lesson_done", true)


func steps() -> Array:
	return _steps_all().filter(func(st): return not st.get("sheet_only", false) or tut.sheet_shots != "")


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "FLYING AND FIGHTING",
			"text": "Four minutes in your own cockpit: speed, steering, stopping, then a practice drone to lock on to, circle and break, and a pirate that is alone aboard. Nothing here can break your ship."},
		{"id": "speed", "sheet": 2.5, "sheet_focus": func(): return [[_exhaust(), 34.0], [my_ship().global_position, -1.0]], "text": "Hold {W} to speed up.",
			"check": func(): return _speed() > _top() * 0.6,
			"progress": func(): return _speed() / (_top() * 0.6),
			"hint": "W pushes you forward, S slows you down. Ships keep drifting when you let go.",
			"solve": func(): key(KEY_W, true); await until(func(): return _speed() > _top() * 0.6, 20.0)},
		{"id": "stop", "text": "Let go of {W} and hold {S} until you stop.",
			"check": func(): return _speed() < 3.0,
			"progress": func(): return clampf(1.0 - _speed() / _top(), 0.0, 1.0),
			"hint": "In space nothing slows you for you: S brakes.",
			"solve": func(): key(KEY_W, false); key(KEY_S, true); await until(func(): return _speed() < 2.0, 25.0); key(KEY_S, false)},
		{"id": "turn", "sheet": 0.1, "sheet_focus": func(): return [[Vector2(0.5, 0.41), 60.0]], "text": "Move the {MOUSE} to turn: point your nose at the marker.",
			"enter": func(): _set_turn_out(1.0),
			"check": func(): return _nose_to(_turn_to) < 0.15,
			"marker": func(): return _turn_to, "label": "TURN HERE",
			"hint": "Move the mouse the way you want to turn and hold it there. Bring it back to the middle to stop turning.",
			"solve": func(): await until(func(): aim_step(_turn_to); return _nose_to(_turn_to) < 0.1, 20.0)},
		{"id": "turn2", "text": "Now the other way: nose on the new marker.",
			"enter": func(): _set_turn_out(-1.0),
			"check": func(): return _nose_to(_turn_to) < 0.15,
			"marker": func(): return _turn_to, "label": "TURN HERE",
			"hint": "The further you move it, the harder you turn. The pull eases off by itself.",
			"solve": func(): await until(func(): aim_step(_turn_to); return _nose_to(_turn_to) < 0.1, 20.0)},
		{"id": "climb", "text": "Climb 20 m. {Q} only drifts you up slowly: no thruster here pushes up. Faster: move the {MOUSE} to point your nose up, then {W}.",
			"enter": func(): _y0 = my_ship().global_position.y,
			"check": func(): return my_ship().global_position.y - _y0 > 20.0,
			"progress": func(): return (my_ship().global_position.y - _y0) / 20.0,
			"hint": "Ships push only the ways their thrusters face. Most face back, so you climb by pointing the nose up and flying.",
			"solve": func():
				var s := my_ship()
				var flat: Vector3 = -s.global_basis.z
				flat.y = 0.0
				var up_to: Vector3 = s.global_position + flat.normalized() * 100.0 + Vector3.UP * 70.0
				await until(func():
					aim_step(up_to)
					key(KEY_W, _nose_to(up_to) < 0.3 and _speed() < 15.0)
					return my_ship().global_position.y - _y0 > 20.0, 40.0)
				key(KEY_W, false)},
		{"id": "lock", "text": "A practice drone. **Lock on to choose what you hit**: {RIGHT CLICK}, and your nose stays on it.",
			"enter": _spawn_drone,
			"check": func(): return _locked_on("drone"),
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "Point roughly at it with the mouse and right-click. Right-click again lets go.",
			"solve": func(): await _lock_solve("drone"), "limit": 40.0},
		{"id": "circle", "sheet": 3.0, "sheet_scale": 1.6, "sheet_focus": func(): return [{"path": _orbit_path()}, [_mark("drone"), 30.0], [my_ship().global_position, -60.0]], "text": "Locked on, {A} and {D} fly you round it. Circle round to its side.",
			"check": func(): return _off_nose("drone") > 95.0,
			"progress": func(): return _off_nose("drone") / 95.0,
			"marker": func(): return _mark("drone"), "label": "DRONE",
			"hint": "Hold A or D. Shields and guns often face one way: their back is the weak side.",
			"solve": func(): key(KEY_D, true); await until(func(): return _off_nose("drone") > 100.0, 40.0); key(KEY_D, false),
			"limit": 50.0},
		{"id": "boost", "sheet": 0.8, "sheet_focus": _boost_focus, "text": "In a fight {CRUISE} boosts: hold it for a burst of speed.",
			"check": _boosting,
			"hint": "Boost dodges and closes in fast, but burns thruster power. Outside a fight the same key cruises.",
			"solve": func(): key(Keybinds.key("cruise"), true); await until(_boosting, 8.0); await wait(1.0); key(Keybinds.key("cruise"), false)},
		{"id": "fire", "sheet": 0.8, "sheet_keep": ["volley"], "sheet_out": _fire_out, "text": "**Point your nose and fire**: {CLICK}, or hold it. Break the drone.",
			"enter": _open_drone,
			"check": func(): return _dead("drone"),
			"progress": func(): return 1.0 - _health("drone"),
			"marker": func(): return _part_mark("drone"), "label": "DRONE",
			"hint": "Your guns fire where your nose points. The bar at the bottom fills until the next volley is ready.",
			"solve": func(): await _hold_fire_until(func(): return _dead("drone"), 50.0), "limit": 60.0},
		{"id": "locked", "sheet_only": true, "text": "", "sheet": 7.0, "sheet_hide": ["aim"], "sheet_keep": ["window"],
			"enter": _spawn_shooter, "sheet_out": [],
			"sheet_moment": func(): await _until_fires(false); _calm_box = _shooter_box(),
			"check": func(): return tut._t_step > 14.0,
			"solve": func(): await until(func(): return ship_of("shooter") != null, 10.0); await _lock_solve("shooter"); await until(func(): return tut._t_step > 14.0, 30.0)},
		{"id": "fired", "sheet_only": true, "text": "", "sheet": 0.5, "sheet_hide": ["aim"], "sheet_keep": ["window"],
			"sheet_moment": func(): await _until_fires(true),
			"sheet_post": func(): Engine.time_scale = 1.0; ctl()._incoming.modulate.a = 1.0,
			"sheet_out": func(): return [{"to": "flying/lock", "box": _shooter_box(), "pair": ["locked", _calm_box], "captions": ["locked on", "it fires at you"], "caption_size": 20}],
			"check": func(): return tut._t_step > 26.0,
			"solve": func(): await until(func(): return tut._t_step > 26.0, 40.0), "limit": 60.0},
		{"id": "alone", "text": "One pirate, alone aboard. It shoots, so lock on ({RIGHT CLICK}), keep circling and watch it.",
			"enter": _spawn_lone,
			"check": func(): return tut._t_step > 6.0 and _lone_away(),
			"marker": func(): return _mark("lone"), "label": "PIRATE",
			"hint": "Watch its engine flames and its shots: both will stop at once.",
			"solve": func(): await _lock_solve("lone"); key(KEY_D, true); await until(_lone_away, 60.0), "limit": 80.0},
		{"id": "strike", "text": AWAY,
			"enter": func(): _was_away = true,
			"check": _struck,
			"marker": func(): return _mark("lone"), "label": "PIRATE",
			"solve": func(): await _hold_fire_until(_struck, 70.0), "limit": 90.0},
		{"id": "gap", "card": true, "title": "THE SAME GAP IS YOURS",
			"enter": _send_lone_off,
			"text": "Alone aboard, you leave the same gap. Get away first, then fetch."},
		# Vision's words (28 Dec), the same as in F1; never a hull number: ships
		# were lost with 90 % on the screen.
		{"id": "leave", "enter": _spawn_chaser,
			"text": "**Losing?** Leave when your first system breaks, with fuel in the tank: hold {JUMP}, lock on and back away with {S} and {CRUISE}. Inside %d m their tractor stops the jump." % int(Defs.WEAPONS.tractor.range),
			"check": _got_away,
			"progress": func(): return float(my_ship().jump_charge) if my_ship() != null else 0.0,
			"hint": "It takes %d s and goes toward the gate your nose points at. A hit on your jump drive stops it: hold {JUMP} again." % int(Defs.EMERGENCY_CHARGE),
			"solve": _solve_leave, "limit": 90.0},
	]
