extends "res://scripts/tutorial/drill_bombs.gd"
## TRAINING: RAM AND CHARGES (vision 24 Dec 2026, specs/training-ram-plan.md).
## You fly a Bomber into a hull; a Bomber runs at you and you break sideways;
## you see what a ram breaks: two rooms deep, no further. Then your bow lies
## against the hull and you hold K and let go: it stops. Then the real thing: K
## held on the way in arms the charges, the touch sets them off: a hole there,
## your own bow gone, the ship lives (vision 24 Dec). Last you are the boarder
## who stops a blast. About four minutes.

const SPIKED := "Bomber"
## Four rows of rooms behind each other: what a blow leaves standing shows.
## No thrusters, so it is anchored.
const WALL := {
	"name": "Practice hull", "category": "Pirates", "size": "S",
	"note": "Training: a hull to ram, four rooms deep.",
	"layers": {0: [
		"h h h h h ",
		"h h h h h ",
		"h h h h h ",
		"h h * h h ",
		"h h H h h ",
		"# h h h # ",
	]},
}
const RUN_UP := 190.0        # m to the hull, and the start of a run at you
const STEPPED := 6.0         # m beside where you would have been: that was you
const RUN_IN := 300.0        # m to the hull for the charges: more than the 8 s they take to arm
const AGAIN := 4.5           # s the pilot reads why they went off at nothing, before the run starts again
const LET_GO := 0.3          # share of the hold after which letting go counts

var _rooms := []             # the hull's rooms while it was whole
var _lost := []              # those your blow broke
var _blow_t := -1.0          # when it came
var _blow_speed := 0.0
var _deepest := 0
var _look_t := 0.0
var _run := []               # a run at you: [your place, your speed, when, its flight, your lost parts]
var _told := false           # its warning showed
var _runs_missed := 0
var _runs_hit := 0
var _best_hold := 0.0
var _let_go := false
var _blew := false          # they went off
var _torn := 0               # rooms of the hull your charges took with them
var _torn_before := 0        # rooms it had lost before that
var _wasted := 0             # blasts that reached nothing: the run starts again
var _staging := false        # your ship and the hull are being put in place
var _off0 := 0
var _stopped_one := false
var _their_hold := 0.0
var _last_at := Vector3.ZERO
var _last_yaw := 0.0


func setup_host() -> void:
	_held = false
	_take_ship(SPIKED, "helm")


# --- Stage --------------------------------------------------------------------

func _put_wall(dist: float) -> void:
	_send_off()
	_lost = []
	_blow_t = -1.0
	var p := _clear_spot(dist, 0.0)
	var d := _spawn_pirate("drone", WALL, p, _face_me(p), 1.0)
	if d:
		d.set_meta("lesson_target", true)   # not tutorial_safe: what breaks leaves a hole
		_rooms = range(d.types.size()).filter(func(i): return not d.ghost[i] and d.hp[i] > 0.0)


## You in your small corvette, a Bomber across from you that means it.
func _put_rammer() -> void:
	_take_ship(boat("h ", "Trainer"), "helm")
	await wait(0.5)
	var p := _clear_spot(RUN_UP, 0.0)
	var e := spawn("foe", PIRATE, SPIKED, p, _face_me(p), true)
	if e:
		e.set_meta("tutorial_safe", true)
		e.set_meta("lesson_target", true)
	_run = []


## Your bow against the hull, as after a ram: what the charges need.
func _put_at_bow() -> void:
	_send_off()
	_take_ship(SPIKED, "helm")
	await wait(0.5)
	var s := my_ship()
	var fwd: Vector3 = -s.global_basis.z
	var p: Vector3 = s.global_position + fwd * 60.0
	var d := _spawn_pirate("drone", WALL, p, _face_me(p), 1.0)
	if d == null:
		return
	d.set_meta("lesson_target", true)
	_rooms = range(d.types.size()).filter(func(i): return not d.ghost[i] and d.hp[i] > 0.0)
	place(d, s.global_position + fwd * (_bow(s) + _bow(d) + 0.3))


## A whole Bomber and a whole hull with a run in between: time to arm on the way.
func _put_run_in() -> void:
	_staging = true
	_take_ship(SPIKED, "helm")
	await wait(0.5)
	var ram_broke := _lost   # the end check asks what your ram broke, on another hull
	_put_wall(RUN_IN)
	_lost = ram_broke
	my_ship().remove_meta("tutorial_safe")   # from here on it can be lost
	_blew = false
	_torn = 0
	_torn_before = 0
	_staging = false


## From a ship's middle to the front edge of its first row (m).
func _bow(s: Node) -> float:
	var front := INF
	for i in s.cells.size():
		front = minf(front, s.cell_pos(i).z)
	return s.CELL * 0.5 - front


## A new ship under you if the last one was lost.
func _back_in_a_ship() -> void:
	sheet_cam_off()
	var c: Dictionary = me()
	c["dead"] = 0.0
	c["hp"] = Defs.CREW_HP
	var s := spawn("me", int(c.team), boat("h ", "Trainer"), tut.world(Vector3.ZERO), _last_yaw, true)
	if s == null:
		return
	place(s, _last_at + Vector3(0, 0, 400.0).rotated(Vector3.UP, _last_yaw))
	s.velocity = Vector3.ZERO
	arena.request_seat(s.ship_id, "helm")


## Aboard a Bomber whose pilot holds K. How you get aboard is another lesson.
func _put_boarder() -> void:
	if my_ship() == null or not my_ship().alive:
		_back_in_a_ship()
		await wait(0.5)
	_send_off()
	var s := my_ship()
	var p := _clear_spot(120.0, 0.0)
	var e := spawn("foe", PIRATE, SPIKED, p, s.rotation.y, true)
	if e == null:
		return
	e.set_meta("tutorial_safe", true)
	e.set_meta("lesson_target", true)
	e.drones_down = e.seats()   # nobody shoots at you: TAKE A SHIP has that
	_their_hold = 0.0
	_off0 = e.charges_off
	var start: Vector3i = Interior.seat_tile(e, "helm")
	# As far from the charges as the ship is long: a walk of a few seconds.
	var far := -1.0
	for t in Interior.tiles(e):
		if not Interior.walkable(e, t) or Interior.is_room(e, t):
			continue   # a corridor, not somebody's thruster
		var d: float = Interior.tile_center(t).distance_to(e.cell_pos(_charge(e)))
		if d > far and not tile_path(e, t, Interior.nearest_walkable(e, Vector3i(e.cells[_charge(e)]))).is_empty():
			far = d
			start = t
	arena._put_on_foot(multiplayer.get_unique_id(), e.ship_id, Interior.tile_center(start))
	ctl().teleport(Interior.tile_center(start))
	arena._sync_crew.rpc(arena.crew)


func _charge(s: Node) -> int:
	return first_part(s, "charge") if s else -1


func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship():
		return false
	if s == ship_of("foe") and seat == "helm" and not s.has_meta("lesson_done"):
		var step: String = tut.step().get("id", "")
		var out := {}
		if step == "dodge" and my_ship():
			out = BotRam.think(s, my_ship(), arena)
			out["detonate"] = 0   # this one only rams
			out["arming"] = 0.0
		elif step == "stop":
			out = {"arming": _their_hold, "detonate": 0}
		s.inputs[seat] = out
		return true
	return super.seat_input(s, seat)   # the ships you left stay where they are: two flew into the hull


func before_simulate(s: Node) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if s == ship_of("foe") and tut.step().get("id", "") != "dodge":
		s.velocity = Vector3.ZERO


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var s := my_ship()
	if s and s.alive:
		_last_at = s.global_position
		_last_yaw = s.rotation.y
	match tut.step().get("id", ""):
		"ram":
			_watch_blow()
		"dodge":
			_watch_run()
		"hold", "blow":
			_watch_hold()
			if _blew and _torn < 1 and Defs.game_time() - _look_t > AGAIN and not _staging:
				_wasted += 1
				print("[ram] they went off at nothing: the run starts again")
				_put_run_in()
		"stop":
			_watch_stop(delta)


func _dead_rooms(s: Node) -> Array:
	var out := []
	for i in s.types.size():
		if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] <= 0.0:
			out.append(i)
	return out


func _watch_blow() -> void:
	var d := ship_of("drone")
	var s := my_ship()
	if d == null or s == null:
		return
	if _blow_t < 0.0:
		var now := _rooms.filter(func(i): return d.hp[i] <= 0.0)   # one torn off is no part of it any more
		if now.is_empty():
			_blow_speed = maxf(_blow_speed * 0.98, s.velocity.length())
			return
		_blow_t = Defs.game_time()
		_lost = now
		_deepest = _rows(now)
		print("[ram] your blow at %.0f m/s broke %d rooms, %d deep" % [_blow_speed, now.size(), _deepest])


## How many rows of the hull are gone, front to back.
func _rows(rooms: Array) -> int:
	var rows := {}
	for i in rooms:
		rows[int(ship_of("drone").cells[i].z)] = true
	return rows.size()


## INCOMING RAM stands on your screen.
func _warned() -> bool:
	return my_ship() != null and not ShipSystems.ram_coming(my_ship(), arena).is_empty()


func _watch_run() -> void:
	var e := ship_of("foe")
	var s := my_ship()
	if e == null or s == null or e.has_meta("lesson_done"):
		return
	var to: Vector3 = s.global_position - e.global_position
	if _run.is_empty():
		if ShipSystems.ram_committed(e) and to.dot(-e.global_basis.z) > 0.0 and e.velocity.length() > Defs.RAM_MIN_SPEED:
			_run = [s.global_position, s.velocity, Defs.game_time(), e.velocity.normalized(), _dead_rooms(s).size()]
		return
	if _warned() and not _told:
		_told = true
		print("[ram] warned %.1f s ahead" % ShipSystems.ram_coming(s, arena)[0])
	var hit: bool = _dead_rooms(s).size() > _run[4]
	if not hit and to.dot(e.velocity) > 0.0 and ShipSystems.ram_committed(e):
		return
	var flown: Vector3 = s.global_position - (_run[0] + _run[1] * (Defs.game_time() - _run[2]))
	var aside: float = (flown - _run[3] * flown.dot(_run[3])).length()
	_run = []
	_told = false
	if hit:
		_runs_hit += 1
		print("[ram] a run at you hit, %.0f m aside" % aside)
		for i in s.types.size():   # whole again, it turns for another run
			if s.max_hp[i] > 0.0:
				s.set_module_hp.rpc(i, s.max_hp[i])
	elif aside > STEPPED:
		_runs_missed += 1
		print("[ram] a run at you missed, %.0f m aside" % aside)
	else:
		print("[ram] a run at you missed by itself, %.0f m aside" % aside)


func _watch_hold() -> void:
	if _staging:
		return
	var s := my_ship()
	var hull := ship_of("drone")
	var gone: int = _rooms.filter(func(i): return hull == null or hull.hp[i] <= 0.0).size()
	if s == null or not s.alive or s.count_alive("charge") == 0:
		if not _blew:
			_torn = gone - _torn_before
			_blew = true
			_look_t = Defs.game_time()
			print("[ram] your charges blew: %d rooms of the hull are gone, you %s" % [_torn, "live" if s and s.alive else "are lost"])
		return
	_torn_before = gone
	if s.arming >= LET_GO:
		_best_hold = maxf(_best_hold, s.arming)
	elif s.arming <= 0.0 and _best_hold > 0.0 and not _let_go:
		_let_go = true
		print("[ram] let go at %.0f %%, nothing blew" % (_best_hold * 100.0))


func _watch_stop(delta: float) -> void:
	var e := ship_of("foe")
	if e == null:
		return
	if e.charges_off > _off0:
		if not _stopped_one:
			print("[ram] you stopped the blast at %.1f s" % _their_hold)
		_stopped_one = true
		_their_hold = 0.0
		return
	# Too slow costs nothing here: its pilot lets go and starts again.
	_their_hold += delta
	if _their_hold > Defs.DETONATE_HOLD - 0.2:
		_their_hold = -3.0
		print("[ram] too slow, they start again")


## The room behind the last one your blow broke: it stands.
func _third() -> Variant:
	var d := ship_of("drone")
	if d == null or _lost.is_empty():
		return null
	var deep := 0
	for i in _lost:
		if d.cells[i].z > d.cells[deep].z or not deep in _lost:
			deep = i
	for i in d.cells.size():
		if not d.ghost[i] and d.cells[i].x == d.cells[deep].x and d.cells[i].y == d.cells[deep].y and d.cells[i].z == d.cells[deep].z + 1:
			return d.to_global(d.cell_pos(i))
	return null


## The camera stands beside the hole, looking along the rooms.
func _look_at_hole() -> void:
	_look_t = Defs.game_time()
	var d := ship_of("drone")
	if d == null or _lost.is_empty():
		return
	var mid := Vector3.ZERO
	for i in _lost:
		mid += d.to_global(d.cell_pos(i))
	mid /= _lost.size()
	# Your own ship out of the picture.
	place(my_ship(), my_ship().global_position - d.global_basis.z * 90.0)
	my_ship().velocity = Vector3.ZERO
	await sheet_cam(mid + d.global_basis.z * d.CELL, mid - d.global_basis.z * 8.0 + d.global_basis.x * 4.0, 19.0)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if _lost.is_empty():
		out.append("end/your ram broke nothing")
	elif _deepest > Defs.RAM_ROOMS:
		out.append("end/your ram went %d rooms deep, the card says %d" % [_deepest, Defs.RAM_ROOMS])
	if _runs_missed < 1:
		out.append("end/no ram missed you because you moved")
	if not _let_go:
		out.append("end/no hold was let go of")
	if not _blew or _torn < 2:
		out.append("end/your charges tore %d rooms out of the hull" % _torn)
	if _wasted < 1:
		out.append("end/charges that went off at nothing did not start the run again")
	if not _stopped_one:
		out.append("end/no charge was defused by hand")
	return out


## Sheet still: the last metres of your run, seen from the side.
func _pose_run() -> void:
	await until(func(): return my_ship() and ship_of("drone") and my_ship().velocity.length() > 20.0 \
			and my_ship().global_position.distance_to(ship_of("drone").global_position) < 75.0, 40.0)
	var s := my_ship()
	var mid: Vector3 = (s.global_position + (_drone_at() as Vector3)) * 0.5
	await sheet_cam(mid, mid + s.global_basis.x * 10.0 + s.global_basis.z * 5.0, 50.0)


## Sheet still: armed, the hull close ahead, seen from the side.
func _pose_armed() -> void:
	await until(func(): return my_ship() and _wasted > 0 and not _staging and ShipSystems.armed(my_ship()) \
			and my_ship().global_position.distance_to(_drone_at()) < 48.0, 120.0)
	Engine.time_scale = 0.02   # half a second later they touch
	var s := my_ship()
	var mid: Vector3 = (s.global_position + (_drone_at() as Vector3)) * 0.5
	# Both ships small and right over the bar: the card is about its words.
	mid += Vector3.UP * 20.0 + s.global_basis.z * 14.0
	await sheet_cam(mid, mid + s.global_basis.x * 10.0 + s.global_basis.z * 5.0, 85.0)


## Sheet still: the hole your charges tore, and your own open bow beside it.
func _pose_hole() -> void:
	await until(func(): return _blew, 60.0)
	await wait(3.0)   # the marks of what broke have faded
	await _cam_at_bow(-2.0)


func _cam_at_bow(back: float) -> void:
	var s := my_ship()
	var at: Vector3 = s.global_position - s.global_basis.z * _bow(s)
	await sheet_cam(at, at + s.global_basis.x * 10.0 + s.global_basis.z * back, 26.0)


# --- Autoplay -------------------------------------------------------------------

func _ram_solve() -> void:
	await until(func(): aim_step(_drone_at()); return nose_off(_drone_at()) < 0.02, 14.0)
	key(KEY_W, true)
	key(Keybinds.key("cruise"), true)
	await until(func(): aim_step(_drone_at()); return _blow_t > 0.0, 30.0)
	key(Keybinds.key("cruise"), false)
	key(KEY_W, false)


## Once like a learner who lets go too soon, then as the step says.
func _run_in_solve() -> void:
	await until(func(): return not _staging, 5.0)
	key(KEY_K, true)
	await until(func(): return ShipSystems.armed(my_ship()), 12.0)
	await wait(0.3)
	key(KEY_K, false)
	await until(func(): return _wasted > 0 and not _staging, 15.0)
	await until(func(): aim_step(_drone_at()); return nose_off(_drone_at()) < 0.02, 14.0)
	var t0 := Defs.game_time()
	key(KEY_K, true)
	key(KEY_W, true)
	var armed_at := [0.0, 0.0]
	await until(func():
		aim_step(_drone_at())
		if armed_at[0] == 0.0 and my_ship() and ShipSystems.armed(my_ship()):
			armed_at[0] = Defs.game_time() - t0
			armed_at[1] = my_ship().global_position.distance_to(_drone_at())
		return _blew, 40.0)
	print("[ram] armed after %.1f s, %.0f m from the hull; they went off after %.1f s" % [armed_at[0], armed_at[1], Defs.game_time() - t0])
	key(KEY_W, false)
	key(KEY_K, false)


func _step_aside() -> void:
	await _lock_solve("foe")
	for k in 6:
		await until(func(): return _warned() or _runs_missed > 0, 30.0)
		await wait(0.7)   # a person has to see the warning first
		key(KEY_D, true)
		await until(func(): return _run.is_empty() or _runs_missed > 0, 10.0)
		key(KEY_D, false)
		if _runs_missed > 0:
			return


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "RAM AND CHARGES",
			"text": "The **ram** is a spike on the nose: fly it into them. **Charges** tear a hole in the ship you touch, and cost you your own bow. You start in a Bomber, it has both."},
		{"id": "ram", "quiet": ["detonate"], "enter": func(): _put_wall(RUN_UP), "sheet": 0.0, "sheet_out": [{"box": [300, 150, 1060, 560]}], "sheet_hide": ["marks", "aim"],
			"sheet_pre": _pose_run, "sheet_post": sheet_cam_off,
			"text": "Point your nose at the hull and hold {W} and {CRUISE}. Under **%d m/s** you only bump it." % int(Defs.RAM_MIN_SPEED),
			"check": func(): return _blow_t > 0.0 and Defs.game_time() - _blow_t > 1.0,
			"marker": _drone_at, "label": "HULL",
			"hint": "Aim before you boost: while you boost in, the ship hardly turns.",
			"solve": _ram_solve, "limit": 60.0},
		{"id": "deep", "quiet": ["detonate"], "enter": _look_at_hole, "sheet": 0.5, "sheet_out": [{"box": [300, 170, 960, 541]}], "sheet_hide": ["marks", "aim"],
			"text": "**Two rooms deep**, no further: the third still stands. Whatever sits in the first two is gone. Keep your cockpit and reactor out of there.[?spikes Spike plates in front give half of the blow back to the one who rams.]",
			"check": func(): return Defs.game_time() - _look_t > 7.0,
			"marker": _third, "label": "STANDS",
			"solve": func(): await until(func(): return Defs.game_time() - _look_t > 7.0, 12.0), "limit": 20.0},
		{"id": "dodge", "quiet": ["detonate"], "enter": func(): sheet_cam_off(); _put_rammer(), "sheet": 0.0, "sheet_out": [{"box": [330, 130, 950, 530]}], "sheet_hide": ["marks", "aim"],
			"sheet_pre": func(): await until(func(): return _warned(), 40.0); await until(func(): return not ctl()._split._fade.visible, 1.0),   # the lock swings the view: not both views in one picture
			"text": "Now one runs at **you**. Lock on to it ({RIGHT CLICK}). When INCOMING RAM shows, hold {A} or {D}: break sideways.",
			"check": func(): return _runs_missed > 0,
			"marker": func(): return _mark("foe"), "label": "BOMBER",
			"hint": "Once it boosts it can hardly turn. Early is better than fast.",
			"solve": _step_aside, "limit": 120.0},
		{"id": "hold", "quiet": ["detonate"], "enter": _put_at_bow,
			"text": "Your bow touches the hull. Hold {K}: every inner door opens, and after %d s the charges are armed. **Let go once** before that: it stops." % int(Defs.DETONATE_HOLD),
			"check": func(): return _let_go,
			"marker": func(): return part_world(my_ship(), _charge(my_ship())), "label": "CHARGES",
			"solve": func():
				key(KEY_K, true)
				await until(func(): return my_ship().arming > 0.5, 8.0)
				key(KEY_K, false),
			"limit": 40.0},
		{"id": "blow", "quiet": ["detonate"], "enter": _put_run_in, "sheet": 0.0, "sheet_out": [{"box": [400, 358, 880, 616]}], "sheet_hide": ["marks", "aim"], "sheet_keep": ["volley"],
			"sheet_pre": _pose_armed, "sheet_post": func(): Engine.time_scale = 1.0; sheet_cam_off(),
			"text": "Hold {K} and fly in with {W}. Keep {K} held: armed after %d s, they go off **at the touch**." % int(Defs.DETONATE_HOLD),
			"check": func(): return _blew and _torn > 0,
			"marker": _drone_at, "label": "HULL",
			"solve": _run_in_solve, "limit": 150.0},
		{"id": "gone", "quiet": ["detonate"], "text": "A **hole where you touched it**, and your own bow is gone too: that is the price.",
			"check": func(): return Defs.game_time() - _look_t > 6.0,
			"sheet": 0.0, "sheet_out": [{"box": [295, 175, 935, 535]}], "sheet_hide": ["marks", "aim"], "sheet_pre": _pose_hole, "sheet_post": sheet_cam_off,
			"marker": _drone_at, "label": "HOLE",
			"solve": func(): await until(func(): return Defs.game_time() - _look_t > 6.0, 12.0), "limit": 20.0},
		{"id": "stop", "quiet": ["charges_aboard", "sabotage"], "enter": _put_boarder, "sheet": 0.0, "sheet_out": [{"box": [285, 140, 1005, 545]}], "sheet_keep": ["keys"],
			"sheet_pre": func(): await until(func(): return not Array(ship_of("foe").get_meta("defusing", [])).is_empty(), 40.0); await wait(0.6),
			"text": "You are aboard an enemy Bomber and its pilot holds K. Run to a **charge** and hold {FIX}: defused, the whole blast is off.",
			"check": func(): return _stopped_one,
			"marker": func(): return part_world(ship_of("foe"), _charge(ship_of("foe"))), "label": "CHARGE",
			"hint": "Its doors stand open while it holds K. Shooting a charge sets it off.",
			"solve": func():
				var e := ship_of("foe")
				await walk_to(e, _charge(e), 20.0)
				key(Keybinds.key("fix"), true)
				await until(func(): return _stopped_one, 20.0)
				key(Keybinds.key("fix"), false),
			"limit": 60.0},
		{"id": "end", "card": true, "title": "RAM AND CHARGES",
			"text": "A ram breaks two rooms and needs a straight run: break sideways when you see it. Charges tear a hole where you touch them and cost you your bow, and one boarder can stop them."},
	]
