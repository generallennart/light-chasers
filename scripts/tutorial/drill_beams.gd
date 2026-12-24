extends "res://scripts/tutorial/drill_gunnery.gd"
## TRAINING: BEAMS (vision 24 Dec 2026, specs/training-weapons-v018-plan.md).
## One lesson for the Halberd and the beam array. You fire a Halberd: 3 s of
## wind-up, one cut across a line of rooms; one shield layer halves it, two
## stop it. Then one aims at you and you turn your shield to it. Then a beam
## array: switch it on, off before it is full, and cool it once it shut down.
## Nothing here hurts you for good. About four minutes (reading pace).

const CUTTER := "Halberdier"
const ARRAY := "Prism"
const SHIELDED := {
	"name": "Training Corvette", "category": "Training", "size": "S",
	"note": "Training: a scout corvette with a front shield and point defence.",
	"layers": {0: [
		". TbLp^fLpTb. ",
		". + + H + + . ",
		"Tr+ Sfh h m Tl",
		"+ + + h QaQa+ ",
		"~ + + h QaQa# ",
		"# h R + i h # ",
		"T T + + J T T ",
		"+ + . . . + + ",
	]},
}
## Rooms in rows, a shield on its front, no guns, no engines.
const HULK := {
	"name": "Practice hull", "category": "Pirates", "size": "S",
	"note": "Training: a hull to cut, a shield on its front.",
	"layers": {0: [
		". . Sf. . ",
		"h h H h h ",
		"h h * h h ",
		"# h h h # ",
	]},
}
const DIST := 170.0
const SIDE := 55.0          # degrees off your nose the Halberd waits at
const AWAY := 1500.0         # m behind you: ships the lesson is done with

var _layers := -1.0         # shield health the hull is held at, -1 = leave it
var _cuts := 0              # cuts that landed on the hull since the step began
var _hull0 := 0.0
var _winding := false
var _foe_cuts := 0
var _saved := 0             # cuts your shield took
var _my0 := [0.0, 0.0]      # your shield and hull when the wind-up began
var _burned := 0.0
var _overheated := false
var _off_ok := false
var _was_on := false
var _seen_wind := false


# --- Stage --------------------------------------------------------------------

func setup_host() -> void:
	_take_ship(CUTTER, SEAT)


## You aboard a fresh `design`, where you were: the place you started at is
## clear, a step aside ended in dust. What the last part used waits far behind.
func _take_ship(design: Variant, seat: String) -> void:
	var old := my_ship()
	if old == null:
		return
	var p: Vector3 = old.global_position
	var back: Vector3 = Vector3(0, 0, 1).rotated(Vector3.UP, old.rotation.y)
	var k := 0
	for s0 in [old, ship_of("foe"), ship_of("drone")]:
		if s0:
			place(s0, p + back * (AWAY + 200.0 * k))
			s0.velocity = Vector3.ZERO
			k += 1
	var s := spawn("me", old.team, design, tut.world(Vector3.ZERO), old.rotation.y, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	arena.request_seat(s.ship_id, seat)


func _put_hull() -> void:
	var p := _clear_spot(DIST, 0.0)
	var d := _spawn_pirate("drone", HULK, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("lesson_target", true)


func _gun() -> int:
	return first_part(my_ship(), "halberd")


func _turret() -> Vector3:
	var s := my_ship()
	if s == null:
		return Vector3.ZERO
	for t in ["halberd", "aperture"]:
		var i: int = Array(s.types).find(t)
		if i >= 0:
			return part_world(s, i)
	return s.global_position


func _hull_hp(s: Node) -> float:
	var v := 0.0
	for i in s.types.size():
		if Defs.family(s.types[i]) != "shield":
			v += s.hp[i]
	return v


func _shield_hp(s: Node) -> float:
	var v := 0.0
	for a in s.shield_arc_hp:
		v += a
	return v


## The next shot at the hull: whole again, its shield at `layers` layers, and
## your gun charged.
func _next_cut(layers: float) -> void:
	# A hair under the full layer: one frame of recharge on top makes it two.
	_layers = maxf(layers * Defs.SHIELD_LAYER - 5.0, 0.0)
	_mend_drone()
	_cuts = 0
	var s := my_ship()
	var i := _gun()
	if s and i >= 0:
		s.cooldown[i] = 0.0


## A Halberd to one side of you, aimed at you. It never flies.
func _put_foe() -> void:
	_take_ship(SHIELDED, "helm")
	await wait(0.5)
	var p := _clear_spot(DIST, -deg_to_rad(SIDE))
	var e := _spawn_pirate("foe", _foe_design(), p, _face_me(p), 1.0)
	if e:
		e.set_meta("tutorial_safe", true)
		e.set_meta("lesson_target", true)
		var g: int = Array(e.types).find("halberd")
		if g >= 0:
			e.cooldown[g] = 5.0
	_foe_cuts = 0
	_saved = 0


func _foe_design() -> Dictionary:
	return load("res://scripts/combat/designs.gd").HALBERDIER


func _put_array() -> void:
	_layers = 0.0
	_burned = 0.0
	_off_ok = false
	_overheated = false
	var foe := ship_of("foe")
	if foe:
		foe.set_meta("lesson_done", true)
	_take_ship(ARRAY, SEAT)
	await wait(0.5)
	_put_hull()


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == ship_of("foe") and not s.has_meta("lesson_done"):
		if seat == SEAT:
			# It holds its fire until you had time to read, then keeps at it.
			var at := my_ship()
			var g: int = Array(s.types).find("halberd")
			var inp := {}
			if at and g >= 0:
				inp = {"aim": (at.global_position - part_world(s, g)).normalized(), "volley": int(tut._t_step - 3.0) if tut.step().get("id", "") == "aimed" and tut._t_step > 4.0 else 0}
				s.target_id = at.ship_id
			s.inputs[seat] = inp
		else:
			s.inputs[seat] = {}
		return true
	if s == ship_of("foe") or s == ship_of("drone"):
		s.inputs[seat] = {}
		return true
	if s == my_ship() and seat == "helm":
		s.inputs[seat] = {}
		return true
	# The ships you left and friends flying by stop and stay: one rammed the
	# practice Halberd. The match's bot strategy must not pick goals for them.
	if my_ship() and s != my_ship() and s.team == my_ship().team and not s.design.get("base", false):
		var r = arena.get("match_rules")
		if r and r.get("_bot_state") != null:
			r._bot_state[s.ship_id] = {"goal": "guard", "at": r.clock + 5.0, "dest": s.global_position, "sys": arena.galaxy.ship_system(s) if arena.galaxy else 0}
		s.inputs[seat] = {"auto": 1, "hold_vel": Vector3.ZERO} if seat == "helm" else {}
		return true
	return false


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.free_play or tut.lesson != self:
		return
	if s == ship_of("drone") or s == ship_of("foe"):
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		if s == ship_of("drone") and _layers >= 0.0:
			# Held to the layer until the cut: recharge during the 3 s of wind-up
			# made one layer into two. What the cut took stays gone.
			var me := my_ship()
			var just_cut: bool = me != null and _gun() >= 0 and me.cooldown[_gun()] > 5.0
			for k in s.shield_arc_hp.size():
				s.shield_arc_hp[k] = minf(s.shield_arc_hp[k], _layers) if just_cut else _layers
	if s == my_ship() or s == ship_of("foe"):
		for i in mini(s.types.size(), s.store.size()):
			if Supply.kind(s.types[i]) == "energy" and s.store_max[i] > 0.0:
				s.store[i] = s.store_max[i]


func _winding_any(s: Node) -> bool:
	return s != null and not s.wind.is_empty()


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	_watch_mine()
	_watch_foe()
	if Engine.get_physics_frames() % 60 == 0 and my_ship() and my_ship().array_mod >= 0:   # DEBUG
		var q := my_ship()
		print("[arr] on %s heat %.0f locked %s cd %.1f online %s bear '%s' burned %.1f" % [q.array_on, q.array_heat, q.array_locked, q.cooldown[q.array_mod], q.is_online(q.array_mod), Gunnery.can_bear(q, q.array_mod, q._aim_for(SEAT).normalized()), _burned])
	var s := my_ship()
	if s and s.array_on:
		_burned += delta
	if s and s.array_locked:
		_overheated = true
	if s and _was_on and not s.array_on and not s.array_locked and tut.step().get("id", "") == "off":
		_off_ok = true
	_was_on = s != null and s.array_on
	# Missed the moment in "off": it cools by itself here and you try again.
	if s and s.array_locked and tut.step().get("id", "") == "off":
		s.array_heat = 0.0
		s.array_locked = false


## Your Halberd: when the wind-up ends in a cut, what did it do?
func _watch_mine() -> void:
	var s := my_ship()
	var d := ship_of("drone")
	if s == null or d == null or _gun() < 0:
		return
	var now := _winding_any(s)
	if now and not _winding:
		_hull0 = _hull_hp(d)
	elif _winding and not now and s.cooldown[_gun()] > 5.0:
		if _layers > 1.5 * Defs.SHIELD_LAYER or _hull_hp(d) < _hull0 - 1.0:
			_cuts += 1
			print("[beams] cut: hull %.0f -> %.0f at %.0f shield" % [_hull0, _hull_hp(d), _layers])
	_winding = now


var _foe_winding := false

func _watch_foe() -> void:
	var e := ship_of("foe")
	var s := my_ship()
	if e == null or s == null or e.has_meta("lesson_done"):
		return
	var now := _winding_any(e)
	if now and not _foe_winding:
		_seen_wind = true
		for i in s.types.size():   # whole again for each try
			if s.max_hp[i] > 0.0:
				s.set_module_hp.rpc(i, s.max_hp[i])
		for k in s.shield_arc_hp.size():
			s.shield_arc_hp[k] = 2.0 * Defs.SHIELD_LAYER
		_my0 = [_shield_hp(s), _hull_hp(s)]
	elif _foe_winding and not now:
		var g: int = Array(e.types).find("halberd")
		if e.cooldown[g] > 5.0:
			_foe_cuts += 1
			var took: float = _my0[0] - _shield_hp(s)
			var hurt: float = _my0[1] - _hull_hp(s)
			print("[beams] cut at you: shield -%.0f, hull -%.0f, nose %.0f deg off" % [took, hurt, rad_to_deg(nose_off(e.global_position))])
			if took > 50.0 and hurt < 20.0:
				_saved += 1
	_foe_winding = now


func _array_parts() -> Array:
	var s := my_ship()
	var out := []
	for i in s.types.size():
		if Defs.MODULES[s.types[i]].get("array", false):
			out.append(i)
	return out


func _array_part() -> int:
	var a := _array_parts()
	for i in a:
		if my_ship().types[i] == "emitter":
			return i
	return a[0] if not a.is_empty() else -1


func _cool() -> bool:
	var s := my_ship()
	return s != null and not s.array_locked and s.array_heat <= 30.0


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if not _seen_wind:
		out.append("end/the Halberd never wound up at you")
	if _saved < 1:
		out.append("end/your shield never took a cut")
	if not _off_ok:
		out.append("end/the beam array was never switched off in time")
	if not _overheated:
		out.append("end/the beam array never overheated")
	return out


# --- Autoplay -------------------------------------------------------------------

func _cut_solve() -> void:
	var n := _cuts
	await _fire_until(func(): return _cuts > n, func(): return _drone_at() if _drone_at() != null else Vector3.ZERO, 30.0)


func _click_at_hull(cond: Callable, limit: float) -> void:
	for k in 4:
		_aim_at(_drone_at())
		await wait(0.4)
		# Down and up in one frame: held over a slow frame it is a second
		# shot, and that switches the array off again.
		button(MOUSE_BUTTON_LEFT, true)
		button(MOUSE_BUTTON_LEFT, false)
		if await until(func(): _aim_at(_drone_at()); return cond.call(), limit):
			return


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "BEAMS",
			"text": "Two guns that burn along a line. The **Halberd** cuts once and you see it coming. The **beam array** burns on and gets hot. You sit at a Halberd; nothing here can hurt you."},
		{"id": "stroke", "sheet": 0.0, "enter": func(): _put_hull(); _next_cut(0.0),
			"text": "Aim at the hull and click {LMB}. It winds up for 3 s, then cuts through a line of rooms.",
			"sheet_pre": func(): await until(func(): return _winding_any(my_ship()), 30.0),
			"sheet_moment": func(): await until(func(): return not _winding_any(my_ship()), 12.0); await frames(3),
			"check": func(): return _cuts > 0,
			"marker": _drone_at, "label": "HULL",
			"hint": "Keep the crosshair on it until the cut: it goes where the gun points at the end.",
			"solve": _cut_solve, "limit": 60.0},
		{"id": "one", "enter": func(): _next_cut(1.0),
			"text": "Now its shield is up, one layer. That **halves** the cut. Fire again.",
			"check": func(): return _cuts > 0,
			"marker": _drone_at, "label": "SHIELD: 1 LAYER",
			"solve": _cut_solve, "limit": 60.0},
		{"id": "two", "enter": func(): _next_cut(2.0),
			"text": "Two layers **stop** it: no room is hurt, and one layer is gone. Fire once more.",
			"check": func(): return _cuts > 0,
			"marker": _drone_at, "label": "SHIELD: 2 LAYERS",
			"solve": _cut_solve, "limit": 60.0},
		{"id": "aimed", "enter": _put_foe, "sheet": 0.0,
			"text": "Now one aims at **you**. Its line shows for 3 s before the cut: turn your nose to it, your shield is in front.",
			"sheet_pre": func(): await until(func(): return _winding_any(ship_of("foe")), 40.0); await wait(0.8),
			"check": func(): return _saved > 0,
			"marker": func(): return _mark("foe"), "label": "HALBERD",
			"hint": "Turn first, then wait there: it winds up again every 10 s.",
			"solve": func():
				await until(func():
					aim_step(_mark("foe"))
					return _saved > 0, 60.0),
			"limit": 90.0},
		{"id": "on", "enter": _put_array,
			"text": "This is a **beam array**, built from pieces. Aim at the hull and {LMB}: it burns until you click again.",
			"check": func(): return _burned > 1.0,
			"marker": _drone_at, "label": "HULL",
			"solve": func(): await _click_at_hull(func(): return my_ship().array_on, 3.0), "limit": 40.0},
		{"id": "off", "sheet": 0.0,
			"text": "The heat climbs while it burns. Click again before it is full.",
			"sheet_pre": func(): await until(func(): return my_ship().array_heat > 45.0, 20.0),
			"check": func(): return _off_ok,
			"progress": func(): return my_ship().array_heat / 100.0,
			"hint": "The bar of the gun shows the heat and the seconds left. Too late? It cools here and you try again.",
			"solve": func():
				for k in 5:
					if _off_ok:
						return
					if not my_ship().array_on:
						await _click_at_hull(func(): return my_ship().array_on, 6.0)
					await until(func(): _aim_at(_drone_at()); return my_ship().array_heat > 40.0 or not my_ship().array_on, 20.0)
					if my_ship().array_on:
						await _click_at_hull(func(): return not my_ship().array_on, 6.0),
			"limit": 60.0},
		{"id": "hot", "text": "Now let it get too hot: click and leave it on.",
			"check": func(): return my_ship().array_locked,
			"progress": func(): return my_ship().array_heat / 100.0,
			"solve": func():
				await _click_at_hull(func(): return my_ship().array_on or my_ship().array_locked, 3.0)
				await until(func(): return my_ship().array_locked, 25.0),
			"limit": 60.0},
		{"id": "cool", "text": "It shut down. Stand up ({MAN}), walk to the **array** and hold {FIX} until it is cool.",
			"check": _cool,
			"progress": func(): return 1.0 - my_ship().array_heat / 100.0,
			"marker": func(): return part_world(my_ship(), _array_part()), "label": "BEAM ARRAY",
			"hint": "It stays off until somebody cools it by hand.",
			"solve": func():
				if seated():
					await tap(Keybinds.key("man"))
					await until(walking, 5.0)
				await walk_to(my_ship(), _array_part())
				key(Keybinds.key("fix"), true)
				await until(_cool, 12.0)
				key(Keybinds.key("fix"), false),
			"limit": 60.0},
		{"id": "end", "card": true, "title": "WHICH ONE?",
			"text": "Halberd: one cut you can see coming, and two shield layers stop it. Beam array: burns through one spot for as long as you keep it cool. Lose a piece of it while it is hot and the whole array blows up."},
	]
