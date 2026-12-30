extends "res://scripts/tutorial/drill_beams.gd"
## TRAINING: BOMBS (vision 24 Dec 2026, specs/training-bombs-plan.md).
## You throw a fire bomb at a hull that sits still, then at one that slides
## away. Then one is thrown at you and you slide out of its way. A breach bomb
## hits you on purpose, so you seal a hole with nobody shooting. Last a bomb
## ward: it stops one bomb and lets the next one through. About four minutes.

const BODY := [
	"TrSf+ h h m Tl",
	"+ + + h QaQa+ ",
	"~ + + h QaQa# ",
	"Trh R + i h Tl",
	"+ T + + J T + ",
	". + . . . + . ",
]
const THROW_AT := 200.0     # m to the hull you throw at
const THROWN_FROM := 260.0  # m the other bomber stands off: over four seconds of flight
const SLIDE := 3.5          # m/s2 the hull slides away at, once it sees the bomb
const SLIDE_MAX := 16.0
const DODGED := 6.0         # m beside where you would have been: that was you
const PAUSE := 4.0          # s between two bombs at you

var _evades := false
var _pinned := false        # your ship holds still (the bomb that is meant to hit)
var _hits := 0              # your bombs that lit the hull
var _misses := 0            # your bombs that flew past a hull that slid away
var _mine := {}             # your bombs in flight
var _flown := {}            # and those already past the ship
var _theirs := {}           # theirs: id -> [your place, your speed, when, its flight]
var _throws := 0            # bombs the other ship still may throw
var _throw_t := 0.0
var _volleys := 0
var _dodges := 0
var _struck := 0            # their bombs that got through
var _stopped := 0           # their bombs your ward took
var _sealed_by_hand := false
var _had_hole := false


## The lesson's corvette with `front` in its nose: a bomb launcher ("Fp",
## "bp"), a bomb ward ("k ") or nothing.
static func boat(front: String, title: String) -> Dictionary:
	return {"name": title, "category": "Training", "size": "S",
		"note": "Training: a small corvette for the bombs lesson.",
		"layers": {0: [". Tb%s^f# Tb. " % front, ". + + H + + . "] + BODY}}


func setup_host() -> void:
	_held = false
	_take_ship(boat("Fp", "Bomb Trainer"), "helm")


# --- Stage --------------------------------------------------------------------

## The ships of the step before go far behind you, and your lock lets go of
## them: a hull left in the line catches the next bomb and the next lock.
func _send_off() -> void:
	if ctl().pilot_locked():
		ctl()._pilot_toggle_lock()
	for old in [ship_of("drone"), ship_of("foe")]:
		if old:
			place(old, old.global_position + Vector3(0, 0, AWAY).rotated(Vector3.UP, my_ship().rotation.y))
			old.set_meta("lesson_done", true)


func _put_target(evades: bool) -> void:
	_send_off()
	_evades = evades
	_layers = -1.0
	_hits = 0
	_misses = 0
	var p := _clear_spot(THROWN_FROM if evades else THROW_AT, 0.0)   # far enough to get away
	# A hull without thrusters is anchored: the one that slides away is a ship.
	var d := _spawn_pirate("drone", boat("h ", "Practice ship") if evades else HULK, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("lesson_target", true)
	_ready_gun(my_ship())


## The ship across from you that throws them. It never flies.
func _put_bomber(front: String, throws: int) -> void:
	_send_off()
	var p := _clear_spot(THROWN_FROM, 0.0)
	var e := _spawn_pirate("foe", boat(front, "Practice bomber"), p, _face_me(p), 1.0)
	if e:
		e.set_meta("tutorial_safe", true)
		e.set_meta("lesson_target", true)
	_throws = throws
	_throw_t = PAUSE
	_struck = 0
	_stopped = 0
	_theirs = {}


func _ready_gun(s: Node) -> void:
	if s == null:
		return
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["firebomb", "breachbomb"]:
			s.cooldown[i] = 0.0


func _bombs_of(s: Node) -> Dictionary:
	var out := {}
	if s:
		for id in arena._projectiles:
			var p: Dictionary = arena._projectiles[id]
			if p.owner == s.ship_id and p.weapon in ["firebomb", "breachbomb"]:
				out[id] = p
	return out


func _ward() -> int:
	return first_part(my_ship(), "ward")


# --- Rules of the stage ---------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship():
		return false   # you fly it
	if s == ship_of("foe") and seat == "helm" and not s.has_meta("lesson_done"):
		s.inputs[seat] = {"volley": _volleys}
		return true
	if s == ship_of("drone") and _evades:
		s.inputs[seat] = {}   # nobody aboard flies or shoots, before_simulate slides it
		return true
	return super.seat_input(s, seat)


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.free_play or tut.lesson != self:
		return
	var me := my_ship()
	if s == ship_of("drone") and _evades and not _mine.is_empty():
		# It slides out of the way while your bomb is in the air.
		var side: Vector3 = s.global_basis.x
		s.velocity = side * minf(_slid + SLIDE / 60.0, SLIDE_MAX)
		_slid = s.velocity.length()
		_moved = s.global_position.distance_to(_stood)   # where it really is, not what it was told
	elif s == ship_of("drone"):
		_slid = 0.0
		_stood = s.global_position
		if _evades:
			s.velocity = Vector3.ZERO
	elif s == ship_of("foe") and me and not s.has_meta("lesson_done"):
		s.look_at(me.global_position)
		s.target_id = me.ship_id   # a bomb turns only to a locked ship's part
		s.target_module = Array(me.types).find("hull")
		_ready_gun(s)
	elif s == me:
		if _pinned:
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
		for i in s.types.size():   # no waiting between your throws but the reload itself
			if Defs.family(s.types[i]) == "firebomb":
				s.cooldown[i] = minf(s.cooldown[i], 4.0)

var _slid := 0.0             # m/s it slides at
var _moved := 0.0            # m it slid since your throw
var _stood := Vector3.ZERO   # and where it was


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	_watch_thrown()
	_watch_coming(delta)
	var s := my_ship()
	if s and not s.breaches.is_empty():
		_had_hole = true
	elif s and _had_hole and tut.step().get("id", "") == "seal":
		_sealed_by_hand = true


## Your bombs: did one light a room, or fly past?
func _watch_thrown() -> void:
	var d := ship_of("drone")
	var now := _bombs_of(my_ship())
	for id in now:
		if not _mine.has(id) and not _flown.has(id):
			_mine[id] = true
	for id in _mine.keys():
		if d == null:
			_mine.erase(id)
			continue
		if now.has(id):
			var past: float = now[id].vel.normalized().dot(now[id].pos - d.global_position)
			if past < d.radius:
				continue
			_flown[id] = true   # past it: counted now, it only flies on
		_mine.erase(id)
		if not d.fires.is_empty():
			_hits += 1
			print("[bombs] your bomb hit, evades %s, it slid %.0f m" % [_evades, _moved])
			if _evades:
				d.fires = {}   # it was not quick enough: whole again for the next try
		else:
			if not _evades or _moved > DODGED:
				_misses += 1
			print("[bombs] your bomb missed, evades %s, it slid %.0f m" % [_evades, _moved])


## Theirs: thrown one at a time, and what became of each.
func _watch_coming(delta: float) -> void:
	var e := ship_of("foe")
	var s := my_ship()
	if e == null or s == null or e.has_meta("lesson_done"):
		return
	var now := _bombs_of(e)
	for id in now:
		if not _theirs.has(id):
			_theirs[id] = [s.global_position, s.velocity, Defs.game_time(), now[id].vel.normalized(), s.fires.size() + s.breaches.size(), 0.0]
			_throws -= 1
			_throw_t = PAUSE
	for id in _theirs.keys():
		if _theirs[id].is_empty():   # past you and counted: it only flies on
			if not now.has(id):
				_theirs.erase(id)
			continue
		if now.has(id):
			var away: float = now[id].vel.normalized().dot(now[id].pos - s.global_position)
			_theirs[id][5] = now[id].pos.distance_to(s.global_position)
			if away < s.radius:
				continue
		var was: Array = _theirs[id]
		if now.has(id):
			_theirs[id] = []
		else:
			_theirs.erase(id)
		var flown: Vector3 = s.global_position - (was[0] + was[1] * (Defs.game_time() - was[2]))
		var aside: float = (flown - was[3] * flown.dot(was[3])).length()
		var w := _ward()
		if s.fires.size() + s.breaches.size() > was[4]:
			_struck += 1
			print("[bombs] one at you hit, %.0f m aside" % aside)
			if tut.step().get("id", "") == "dodge":
				s.fires = {}   # again, with nothing burning
				for i in s.types.size():
					if s.max_hp[i] > 0.0:
						s.set_module_hp.rpc(i, s.max_hp[i])
				_throws = maxi(_throws, 1)
		elif w >= 0 and s.cooldown[w] > Defs.WARD_RECHARGE - 1.0:
			_stopped += 1
			print("[bombs] the ward stopped one")
		else:
			print("[bombs] one at you missed, %.0f m aside, after %.1f s, last seen %.0f m away" % [aside, Defs.game_time() - was[2], was[5]])
			if aside > DODGED:
				_dodges += 1
			else:
				_throws = maxi(_throws, 1)
	if tut.free_play or str(tut.step().get("id", "")) == "end":
		_throws = 0   # the lesson is over: no INCOMING under its last words
	if _throws > 0 and _coming() == 0:
		_throw_t -= delta
		if _throw_t <= 0.0:
			_throw_t = PAUSE
			_volleys += 1


func _coming() -> int:
	return _theirs.values().filter(func(w): return not w.is_empty()).size()


func _hole() -> Variant:
	var s := my_ship()
	for t in s.breaches:
		return t
	return null


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if _ever.hit < 1:
		out.append("end/none of your bombs lit the hull")
	if _dodges < 1:
		out.append("end/no bomb missed you because you moved")
	if not _sealed_by_hand:
		out.append("end/no hole was sealed by hand")
	if _stopped != 1:
		out.append("end/the ward stopped %d bombs, not one" % _stopped)
	if _struck < 1:
		out.append("end/the second bomb did not get past the ward")
	return out

var _ever := {"hit": 0}


## Sheet still: your bomb close to the ship that slides out of its way.
func _pose_miss() -> void:
	var near := func() -> bool:
		var d := ship_of("drone")
		return d != null and _bombs_of(my_ship()).values().any(func(b): return b.pos.distance_to(d.global_position) < 55.0)
	await until(near, 40.0)
	var d := ship_of("drone")
	await sheet_cam(d.global_position, my_ship().global_position, 48.0)


# --- Autoplay -------------------------------------------------------------------

func _throw_solve(done: Callable) -> void:
	for k in 12:
		if done.call():
			return
		if not _locked_on("drone"):
			await _lock_solve("drone")
		await until(func(): return nose_off(_drone_at()) < 0.03 or done.call(), 12.0)
		var had := _mine.size()
		button(MOUSE_BUTTON_LEFT, true)
		button(MOUSE_BUTTON_LEFT, false)
		await until(func(): return _mine.size() > had or done.call(), 3.0)
		await until(func(): return _mine.is_empty() or done.call(), 12.0)


func _dodge_solve() -> void:
	await _lock_solve("foe")
	for k in 8:
		await until(func(): return _coming() > 0 or _dodges > 0, 20.0)
		await wait(0.7)   # a person has to see the warning first
		key(KEY_D, true)
		await until(func(): return _coming() == 0 or _dodges > 0, 12.0)
		key(KEY_D, false)
		if _dodges > 0:
			return


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "BOMBS",
			"text": "Slow, and they go **through any shield**. A **fire bomb** lights the room it hits, a **breach bomb** tears a hole in it. Nothing here can kill you."},
		{"id": "throw", "enter": func(): _put_target(false),
			"text": "{RIGHT CLICK} locks on to the hull, {CLICK} throws. It sits still: the bomb hits, and a room burns.",
			"check": func():
				if _hits > 0:
					_ever.hit += 1
				return _hits > 0,
			"marker": _drone_at, "label": "HULL",
			"hint": "A bomb turns a little toward the ship you locked. Not locked, it only flies straight.",
			"solve": func(): await _throw_solve(func(): return _hits > 0), "limit": 60.0},
		{"id": "away", "enter": func(): _put_target(true), "sheet": 0.0, "sheet_out": [{"box": [330, 215, 1010, 598]}],
			"sheet_pre": _pose_miss, "sheet_post": sheet_cam_off,
			"text": "Lock on and throw again. This ship **slides away** as soon as it sees the bomb. Throw when a ship sits still or is busy.",
			"check": func(): return _misses > 0,
			"marker": _drone_at, "label": "PRACTICE SHIP",
			"solve": func(): await _throw_solve(func(): return _misses > 0), "limit": 60.0},
		{"id": "dodge", "enter": func(): _put_bomber("Fp", 1), "sheet": 0.0, "sheet_out": [{"box": [410, 130, 1030, 505]}],
			"text": "Now one is thrown at **you**. Lock on to the bomber ({RIGHT CLICK}). When the warning shows, hold {A} or {D}: you circle out of its way.",
			"sheet_pre": func(): await until(func(): return _coming() > 0, 30.0); await wait(0.3),
			"check": func(): return _dodges > 0,
			"marker": func(): return _mark("foe"), "label": "BOMBER",
			"hint": "Start at once: it needs four seconds, and it turns only a little.",
			"solve": _dodge_solve, "limit": 90.0},
		{"id": "hit", "enter": func(): _pinned = true; _put_bomber("bp", 1),
			"text": "The next one is **meant to hit**: a breach bomb. Your ship holds still, just watch.",
			"check": func(): return _struck > 0,
			"marker": func(): return _mark("foe"), "label": "BOMBER",
			"solve": func(): await until(func(): return _struck > 0, 30.0), "limit": 60.0},
		{"id": "seal", "sheet": 1.5, "sheet_out": [{"box": [370, 200, 910, 504]}],
			"text": "It tore a **hole**: the air streams out. Stand up ({MAN}), walk there and hold {FIX} until it is sealed.",
			"check": func(): return _sealed_by_hand,
			"marker": func(): return my_ship().to_global(Interior.tile_center(_hole())) if _hole() != null else null, "label": "HOLE",
			"hint": "A room without air hurts who is in it.",
			"solve": func():
				if seated():
					await tap(Keybinds.key("man"))
					await until(walking, 5.0)
				var col: Array = Interior.tiles(my_ship()).get(_hole(), [])
				if not col.is_empty():
					await walk_to(my_ship(), int(col[0]))
				key(Keybinds.key("fix"), true)
				await until(func(): return _sealed_by_hand, 20.0)
				key(Keybinds.key("fix"), false),
			"limit": 60.0},
		{"id": "ward", "enter": func():
				_take_ship(boat("k ", "Ward Trainer"), "helm")
				await wait(0.5)
				_put_bomber("Fp", 2),
			"text": "This ship has a **bomb ward**. Two bombs come: it stops the first, then it needs %d s. The second gets through." % int(Defs.WARD_RECHARGE),
			"check": func(): return _stopped > 0 and _struck > 0,
			"marker": func(): return _mark("foe"), "label": "BOMBER",
			"solve": func(): await until(func(): return _stopped > 0 and _struck > 0, 60.0), "limit": 90.0},
		{"id": "end", "enter": func(): my_ship().fires = {},   # putting one out is CREW AND REPAIRS
			"card": true, "title": "BOMBS",
			"text": "Throw them when a ship sits still or is busy. See the warning: break sideways at once. Point defence and a bomb ward stop them, and what gets through your crew puts out and seals."},
	]
