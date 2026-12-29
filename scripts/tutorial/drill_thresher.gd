extends "res://scripts/tutorial/drill_ram.gd"
## TRAINING: THRESHER (plan specs/v021-new-things-plan.md, passed by vision 28
## Dec 2026). You fly one: a wreck is too hot at first, you wait until it blows,
## then hold the bow against what is left and see it run into the hold. Last you
## are the one in a suit on their line, and cut it. About two minutes.

const NEAR := 62.0         # m to the hot wreck: the game's own line about it shows
const HOT := 14.0          # s until it blows here, a match has Hulk.MELT
const BITE := 0.2          # share of the wreck you grind: about 15 s
const LINE := 130.0        # m from their mouth when the harpoon has you: over 4 s
const TOO_LATE := 9.0      # m from their mouth: the lesson takes you back
const AGAIN_IN := 2.0      # s until the next harpoon

var _prey := 0             # ship id of the wreck
var _prey_at := Vector3.ZERO
var _before := []          # wrecks that lay about already
var _whole := 0.0          # what its scrap was worth
var _cut := false
var _caught := 0           # times the line pulled you in
var _next_line := -1.0


func setup_host() -> void:
	_held = false
	_take_ship("Thresher", "helm")


# --- Stage --------------------------------------------------------------------

func _put_prey() -> void:
	Economy.current.clear_materials(my_ship())
	var p := _clear_spot(NEAR, 0.0)
	var d := spawn("drone", PIRATE, "Ranger", p, _face_me(p) + 0.7, false)
	if d == null:
		return
	_prey = d.ship_id
	_prey_at = p
	_before = Economy.current.wrecks.keys()
	d.set_meta("tutorial_pirate", true)
	d.set_meta("drill_wreck", true)   # Hulk.stays lets this one stay
	d.set_meta("lesson_scrap", true)   # and falls into two pieces, as in a match
	var brain := Hulk.brain(d)
	for i in d.types.size():   # as a fight leaves it: shot open at the bow
		if d.cells[i].z < d.cells[brain].z and absi(d.cells[i].x) <= 2:
			d._destroy_part.rpc(i)
	d._hurt(brain, 99999.0, arena)
	d._check_destroyed(arena)
	d.wreck = HOT


## What is left of it, once it has blown: the economy's wrecks, one or two.
func _left() -> Array:
	var all: Dictionary = Economy.current.wrecks
	return all.keys().filter(func(id): return not id in _before and (all[id].pos as Vector3).distance_to(_prey_at) < 400.0) if _prey_at != Vector3.ZERO else []


## The nearest solid piece of it: its middle and its radius.
func _piece() -> Array:
	var bodies := []
	for id in _left():
		var w: Dictionary = Economy.current.wrecks[id]
		var own: Array = arena.scraps.filter(func(p): return p.wid == id)
		bodies.append_array(own[0].world if not own.is_empty() else [[w.pos, float(w.radius)]])
	var best := []
	var near := INF
	for b in bodies:
		var d: float = (b[0] as Vector3).distance_to(my_ship().global_position) - b[1]
		if d < near:
			near = d
			best = b
	return best


func _eaten() -> float:
	var v := 0.0
	for id in _left():
		v += EconDefs.value_of(Economy.current.wrecks[id].pool)
	_whole = maxf(_whole, v)
	return 1.0 - v / _whole if _whole > 0.0 else 0.0


func _put_catcher() -> void:
	var p := _clear_spot(LINE + 60.0, 0.0)
	var e := spawn("foe", PIRATE, "Thresher", p, _face_me(p), true)
	if e == null:
		return
	e.set_meta("lesson_target", true)
	_cut = false
	_outside_again()
	_next_line = arena._time + 1.0


## In your suit, out in front of their mouth.
func _outside_again() -> void:
	var e := ship_of("foe")
	arena.eva_start(multiplayer.get_unique_id(), _mouth(e) - e.global_basis.z * LINE, Vector3.ZERO, my_ship())
	# You look at them: the line comes from there.
	var fs: Node = Eva.frame_ship(arena, _suit().pos, arena.my_outside_system())
	var frame: Basis = fs.global_basis.orthonormalized() if fs != null else Basis.IDENTITY
	var to: Vector3 = (frame.inverse() * (_mouth(e) - (_suit().pos as Vector3))).normalized()
	ctl()._walk_yaw = atan2(-to.x, -to.z)
	ctl()._look_pitch = asin(clampf(to.y, -1.0, 1.0))


func _mouth(s: Node) -> Vector3:
	return s.global_transform * Grinder.mouth(s, Grinder.mouths(s)[0])


func _suit() -> Dictionary:
	return arena.evas.get(multiplayer.get_unique_id(), {})


func _back_aboard() -> void:
	_send_off()
	arena.evas.erase(multiplayer.get_unique_id())
	me().erase("eva")
	arena._put_in_seat(multiplayer.get_unique_id(), my_ship().ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self or (s == my_ship() and seated(seat)):
		return false
	s.inputs[seat] = {}
	return true


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if s == ship_of("foe") or (s == my_ship() and not seated()):
		s.velocity = Vector3.ZERO
		s.online.fill(1)


func tick(_delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var t = arena.ships.get(_prey)
	if t != null and Hulk.is_wreck(t):
		t.velocity = Vector3.ZERO
	var e := ship_of("foe")
	if str(tut.step().get("id", "")) != "line" or _cut or e == null:
		return
	var suit := _suit()
	if suit.has("free_until"):
		_cut = true
	elif suit.has("hook"):
		if (suit.pos as Vector3).distance_to(_mouth(e)) < TOO_LATE:
			ShipSystems.hook_release(e, arena, "the lesson starts again")
			suit.erase("hook")
			_caught += 1
			_outside_again()
			_next_line = arena._time + AGAIN_IN
	elif not suit.is_empty() and arena._time >= _next_line:
		Grinder.latch(e, "", multiplayer.get_unique_id(), arena)


# --- Autoplay --------------------------------------------------------------------

## Bow first onto the nearest piece, slowly, and lean on it.
func _solve_grind() -> void:
	await until(func():
		var b := _piece()
		if b.is_empty():
			return _eaten() >= BITE
		aim_step(b[0])
		var s := my_ship()
		var gap: float = _mouth(s).distance_to(b[0]) - b[1]
		var fast: bool = s.velocity.length() > clampf(gap * 0.3, 1.5, 12.0)
		key(KEY_W, not fast and gap > 1.5 and nose_off(b[0]) < 0.3)
		key(KEY_S, fast)
		return _eaten() >= BITE * 0.5, 80.0)
	await tut._shot("grinding")
	await until(func(): return _eaten() >= BITE, 30.0)
	key(KEY_W, false)
	key(KEY_S, false)


func _solve_line() -> void:
	await until(func(): return _suit().has("hook"), 10.0)
	await wait(0.6)
	await tut._shot("on_the_line")
	key(Keybinds.key("fix"), true)
	await until(func(): return _cut, 5.0)
	key(Keybinds.key("fix"), false)


func end_faults() -> PackedStringArray:
	return PackedStringArray(["end/the line pulled you in %d times" % _caught] if _caught > 0 else [])


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "THRESHER",
			"text": "Two rollers with teeth sit in its bow. They eat wrecks, not ships that still fly: a Thresher comes after the fight and takes home what is left."},
		{"id": "hot", "enter": _put_prey, "text": "That Ranger is a wreck, but **TOO HOT**: its reactor is about to blow. Wait until it has.",
			"check": func(): return not _left().is_empty(),
			"progress": func(): var t = arena.ships.get(_prey); return 1.0 - t.wreck / HOT if t != null and t.wreck > 0.0 else 1.0,
			"hint": "In a match it takes %d s from the moment the ship dies. Somebody aboard can shut the reactor down and take the ship instead." % int(Hulk.MELT),
			"solve": func(): await until(func(): return not _left().is_empty(), HOT + 10.0), "limit": 40.0},
		{"id": "grind", "text": "Now hold your **bow** against it, slowly ({W}, {S}): its scrap runs into your hold.",
			"check": func(): return _eaten() >= BITE,
			"progress": func(): return clampf(_eaten() / BITE, 0.0, 1.0),
			"marker": func(): var b := _piece(); return b[0] if not b.is_empty() else null, "label": "SCRAP",
			"hint": "The rollers are in the very front. Touch it with the bow and stay: a whole Ranger takes about a minute.",
			"solve": _solve_grind, "limit": 90.0},
		{"id": "warn", "card": true, "title": "ON THE HOOK",
			"text": "Its harpoon also catches people in suits and pulls them to the rollers, which kill at a touch. Next it is you out there. When the line has you, hold {FIX} at once."},
		{"id": "line", "enter": _put_catcher, "text": "The line has you: hold {FIX} for %d s to **cut it**!" % int(Grinder.CUT),
			"check": func(): return _cut,
			"marker": func(): return _mouth(ship_of("foe")) if ship_of("foe") else null, "label": "ROLLERS",
			"hint": "Too late? You start again. Hold {FIX} without letting go.",
			"solve": _solve_line, "limit": 40.0},
		{"id": "end", "enter": _back_aboard, "card": true, "title": "FREE",
			"text": "The same ship can't hook you again for %d s: use them to get behind a hull. And as a Thresher's pilot, don't count on such a catch." % int(Grinder.AGAIN)},
	]
