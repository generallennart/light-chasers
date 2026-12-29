extends "res://scripts/tutorial/drill_beams.gd"
## TRAINING: DISRUPT (vision 25 Dec 2026, specs/next-lessons-plan.md).
## The guns that stop a ship instead of breaking it. At the ion pulser you take
## a shield layer and switch a part off, silence a gun that fires at you, and
## see that a part holds out for a while. Then the EMP: a whole ring goes dark,
## one hits you too and everything comes back by itself. Last the stun EMP.
## Nothing here breaks. About four minutes.

const PREY := {
	"name": "Practice ship", "category": "Training", "size": "S",
	"note": "Training: a scout corvette with a front shield and one gun.",
	"layers": {0: [
		". TbLp^f# Tb. ",
		". + + H + + . ",
		"Trh Sf+ m h Tl",
		"+ h + + QaQa+ ",
		"~ h + + QaQa# ",
		"# h R + i h # ",
		"T T + + J T T ",
		"+ + . . . + + ",
	]},
}
const ION_AT := 130.0       # m: the turret's shots land where you point
const EMP_AT := 200.0
const READ := 4.0           # s before the ship across from you starts to shoot
const RING_PARTS := 3        # this many parts dark at once: the ring was seen, wherever it hit

var _shell := false         # the hull wears one shield layer whenever your gun is ready
var _shoots := false        # the practice ship fires at you
var _held_out := false      # a second hit on the same part did nothing
var _first := -1            # the part you switched off first in "again"
var _volleys := 0
var _comes := 0             # EMPs the ship across still may fire
var _dark := false          # one of yours went dark
var _back := false          # and all of it came back by itself
var _touched := false       # somebody mended by hand: then it proves nothing
var _seen := {}             # what the lesson has really shown (end_faults)
var _bolts := {}            # your shots in flight


## The real Ionizer without the gunner's heavy laser (hull in its place): its
## shots would take the layer the pulser is there to take, and break the parts
## you are to switch off (systems test).
static func ionizer() -> Dictionary:
	var d: Dictionary = load("res://scripts/combat/designs.gd").IONIZER.duplicate(true)
	for z in range(5, 8):
		d.layers[1][z] = str(d.layers[1][z]).replace("w1", "# ").replace("+ ", "# ")
	return d


static func boat(front: String, title: String) -> Dictionary:
	return load("res://scripts/tutorial/drill_bombs.gd").boat(front, title)


func setup_host() -> void:
	_take_ship(ionizer(), SEAT)


func _gun() -> int:
	var s := my_ship()
	for i in (s.types.size() if s else 0):
		if s.types[i] in ["ion", "emp", "stunner", "probe"]:
			return i
	return -1


func _turret() -> Vector3:
	return part_world(my_ship(), _gun()) if _gun() >= 0 else Vector3.ZERO


# --- Stage --------------------------------------------------------------------

func _put_prey(dist: float) -> void:
	if ctl().pilot_locked():
		ctl()._pilot_toggle_lock()
	for role in ["drone", "foe"]:
		var old := ship_of(role)
		if old:
			place(old, old.global_position + Vector3(0, 0, AWAY).rotated(Vector3.UP, my_ship().rotation.y))
			old.set_meta("lesson_done", true)
	var p := _clear_spot(dist, 0.0)
	var d := _spawn_pirate("drone", PREY, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("lesson_target", true)
	_ready_gun()


func _ready_gun() -> void:
	if _gun() >= 0:
		my_ship().cooldown[_gun()] = 0.0


## Off: whoever was switched off comes back at once, and holds out no longer.
func _fresh(s: Node) -> void:
	if s == null:
		return
	s.ion_t.fill(0.0)
	s.ion_free.fill(0.0)
	s.stun = {}


func _part(t: String) -> int:
	return first_part(ship_of("drone"), t)


func _part_at(i: int) -> Variant:
	var d := ship_of("drone")
	return part_world(d, i) if d and i >= 0 else null


func _off(s: Node) -> Array:
	return range(s.types.size()).filter(func(i): return ShipSystems.off_secs(s, i) > 0) if s else []


func _put_thrower() -> void:
	_put_prey(THROWN_FROM)
	place(ship_of("drone"), ship_of("drone").global_position + Vector3(0, 0, -AWAY))
	var p := _clear_spot(THROWN_FROM, 0.0)
	var e := _spawn_pirate("foe", boat("Ep", "Practice launcher"), p, _face_me(p), 1.0)
	if e:
		e.set_meta("tutorial_safe", true)
		e.set_meta("lesson_target", true)
	_comes = 1
	_dark = false
	_back = false

const THROWN_FROM := 260.0


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship():
		if seated(seat):
			return false
		s.inputs[seat] = {}
		return true
	if not s.has_meta("lesson_done") and seat == "helm" and (s == ship_of("drone") and _shoots or s == ship_of("foe") and _comes > 0):
		s.inputs[seat] = {"volley": _volleys}
		return true
	return super.seat_input(s, seat)


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.free_play or tut.lesson != self:
		return
	var me := my_ship()
	if s == me and me:
		s.velocity = Vector3.ZERO
		if tut.step().get("id", "") == "hit":
			s.ang_velocity = Vector3.ZERO
		if tut.step().get("id", "") in ["ring", "stun"] and _locked_on("drone") and me.target_module < 0:
			me.target_module = Array(ship_of("drone").types).find("nose")   # its gun on one side of it, the cockpit behind it
	if s != ship_of("drone") and s != ship_of("foe") or s.has_meta("lesson_done") or me == null:
		return
	if s == ship_of("drone"):
		var ready: bool = _shell and _gun() >= 0 and me.cooldown[_gun()] <= 0.05
		for k in s.shield_arc_hp.size():
			# A hair under the full layer: one frame of recharge on top makes it two.
			s.shield_arc_hp[k] = Defs.SHIELD_LAYER - 5.0 if ready else minf(s.shield_arc_hp[k], Defs.SHIELD_LAYER - 5.0) if _shell else 0.0
	s.target_id = me.ship_id
	s.target_module = Array(me.types).find("nose")
	for i in mini(s.types.size(), s.store.size()):
		if s.store_max[i] > 0.0:
			s.store[i] = s.store_max[i]


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	_watch_bolts()
	var id: String = tut.step().get("id", "")
	if _shoots and tut._t_step > READ:
		_volleys = int(Defs.game_time())
	if id == "hit" and _comes > 0 and tut._t_step > READ:
		_volleys = int(Defs.game_time())
		if not _shots_of(ship_of("foe")).is_empty():
			_comes = 0
	var me := my_ship()
	if id == "hit" and me:
		if not _off(me).is_empty():
			_dark = true
		elif _dark:
			_back = true
		if walking():
			_touched = true


func _shots_of(s: Node) -> Array:
	return arena._projectiles.keys().filter(func(k): return arena._projectiles[k].owner == s.ship_id) if s else []


## "again": did a shot of yours land on the part that holds out?
func _watch_bolts() -> void:
	var now := {}
	for k in _shots_of(my_ship()):
		now[k] = true
	var d := ship_of("drone")
	if d and tut.step().get("id", "") == "again" and _first >= 0 and not _held_out:
		if ShipSystems.holds_out(d, _first) > 0 and d.last_hit > _back_t and _back_t > 0.0:
			_held_out = true
			_say("It **holds out**: a part that was off can't be switched off again for a while. Go for **another part**: one of its **thrusters**.")
	_bolts = now

var _back_t := 0.0    # when the first part had come back


## The card says something new in the same step.
func _say(text: String) -> void:
	var st: Dictionary = tut.step().duplicate()
	st["text"] = text
	tut.hud.show_step(tut.step_i, st)


## Step "again": the gun goes off, comes back, holds out; then another part.
func _another() -> bool:
	var d := ship_of("drone")
	if d == null:
		return false
	var gun := _part("laser")
	if _first < 0:
		if ShipSystems.off_secs(d, gun) > 0:
			_first = gun
		return false
	if _back_t <= 0.0:
		if ShipSystems.off_secs(d, gun) == 0:
			_back_t = Defs.game_time()
			_ready_gun()
		return false
	return _held_out and _off(d).any(func(i): return i != gun)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	for k in {"layer": "the pulser took no layer", "silent": "the gun was never switched off", "ring": "the EMP did not switch off several parts at once", "stun": "nobody was stunned"}:
		if not _seen.has(k):
			out.append("end/" + k)
	if not _held_out:
		out.append("end/no part held out")
	if not _back or _touched:
		out.append("end/what the EMP switched off did not come back by itself")
	return out


func _saw(k: String, yes: bool) -> bool:
	if yes:
		_seen[k] = true
	return yes


# --- Autoplay -------------------------------------------------------------------

func _ion_solve(part: Callable, done: Callable, limit: float) -> void:
	await _fire_until(done, func(): return _part_at(part.call()) if _part_at(part.call()) != null else Vector3.ZERO, limit)


var _told: Array = []

func _emp_solve(done: Callable) -> void:
	for k in 6:
		if done.call():
			return
		if not _locked_on("drone"):
			await _lock_solve("drone")
		await until(func(): return nose_off(ship_of("drone").global_position) < 0.03 or done.call(), 12.0)
		await _hold_fire_until(func(): return done.call() or not _shots_of(my_ship()).is_empty(), 20.0)
		await until(func(): return done.call() or _shots_of(my_ship()).is_empty(), 10.0)


## Enough of it dark at once. Which parts is up to the hit: a player who gets
## the engines instead of the gun has learnt the same.
func _ring_dark() -> bool:
	var d := ship_of("drone")
	var dark := _off(d).map(func(i): return str(d.types[i]))
	if dark != _told:
		_told = dark
		print("[disrupt] dark: %s" % [dark])
	return dark.size() >= RING_PARTS


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "DISRUPT",
			"text": "Three guns that don't break a ship but **stop it from working**. You sit at the ion pulser first. Nothing here can kill you."},
		{"id": "layer", "enter": func(): _put_prey(ION_AT); _shell = true,
			"text": "Aim at the ship's **cockpit** and {CLICK}. The first of its two shots takes the shield's layer, the second **switches a part off**.",
			"check": func(): return _saw("layer", _off(ship_of("drone")).any(func(i): return Defs.family(ship_of("drone").types[i]) != "shield")),
			"marker": func(): return _part_at(_part("helm")), "label": "COCKPIT",
			"hint": "Wait until the bar at the bottom is full: one click is two shots.",
			"solve": func(): await _ion_solve(func(): return _part("helm"), func(): return _seen.has("layer"), 40.0), "limit": 60.0},
		{"id": "silent", "enter": func():
				_shell = false
				_fresh(ship_of("drone"))
				_shoots = true
				_ready_gun(),
			"text": "Now it shoots at you. Put a shot on its **gun**: dark, with a white edge, it does nothing for %d s." % int(Defs.ION_TIME),
			"check": func(): return tut._t_step > 2.0 and _saw("silent", ShipSystems.off_secs(ship_of("drone"), _part("laser")) > 0),
			"marker": func(): return _part_at(_part("laser")), "label": "ITS GUN",
			"solve": func(): await wait(6.0); await _ion_solve(func(): return _part("laser"), func(): return _seen.has("silent"), 40.0), "limit": 60.0},
		{"id": "again", "enter": func(): _first = -1; _back_t = 0.0; _held_out = false,
			"text": "Wait until the gun works again, then shoot **the same gun** once more.",
			"check": _another,
			"marker": func():
				var d := ship_of("drone")
				return _part_at(_part("thruster") if _held_out else _part("laser")) if d else null,
			"label": func(): return "ANOTHER PART" if _held_out else "ITS GUN",
			"solve": func():
				await until(func(): return _back_t > 0.0, 20.0)
				await _ion_solve(func(): return _part("thruster") if _held_out else _part("laser"), _another, 60.0), "limit": 90.0},
		{"id": "ring", "enter": func():
				_shoots = false
				_take_ship(boat("Ep", "EMP Trainer"), "helm")
				await wait(0.5)
				_put_prey(EMP_AT)
				_shoots = true,
			"text": "The **EMP**, from the cockpit. {RIGHT CLICK} locks on, {CLICK} fires. It is slow, but **everything in its ring** goes dark for %d s: close in, or get away." % int(Defs.EMP_TIME),
			"check": func(): return _saw("ring", _ring_dark()),
			"marker": func(): return _mark("drone"), "label": "PRACTICE SHIP",
			"solve": func(): await _emp_solve(func(): return _seen.has("ring")), "limit": 90.0},
		{"id": "hit", "enter": func(): _shoots = false; _put_thrower(),
			"text": "Now one hits **you**. What goes dark **comes back by itself**: don't run to mend it. Stay in your seat and watch.",
			"check": func(): return _back,
			"marker": func(): return _mark("foe"), "label": "LAUNCHER",
			"solve": func(): await until(func(): return _back, 40.0), "limit": 60.0},
		{"id": "stun", "enter": func():
				_take_ship(boat("Up", "Stun Trainer"), "helm")
				await wait(0.5)
				_put_prey(EMP_AT)
				_shoots = true,
			"text": "The **stun EMP**. Lock on and fire: everyone in the ring can't move for %d s." % int(Defs.STUN_TIME),
			"check": func(): return _saw("stun", ship_of("drone") != null and float(ship_of("drone").stun.get("helm", 0.0)) > 0.0),
			"marker": func(): return _mark("drone"), "label": "PRACTICE SHIP",
			"solve": func(): await _emp_solve(func(): return _seen.has("stun")), "limit": 90.0},
		{"id": "end", "enter": func(): _shoots = false,
			"card": true, "title": "DISRUPT",
			"text": "The stun holds **your own boarders** too: fire first, then board. Point defence shoots both EMPs down, a big shield wears the pulser out."},
	]
