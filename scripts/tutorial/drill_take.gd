extends "res://scripts/tutorial/drill_eva.gd"
## TRAINING: TAKE A SHIP (capture route B; plan specs/boarding-drills-plan.md,
## passed by vision 23 Dec). Out of your hatch and across to a pirate Ranger:
## force its hatch, break a closed and a LOCKED door, shoot the drones, sit in
## its cockpit. One of its crew wakes in its medbay and stops the take; break
## the medbay and take it for good.
##
## Vision's rule: nothing here happens that could not happen in a match. The
## owner waits in the ship's own respawn line and comes out of its own medbay;
## only the moment is arranged (the line's clock stands until you sit down).

const FOE := 8
const OWNER := 9101        # stand-in crew id of the one owner
const GAP := 40.0          # m from hatch to hatch
const WAKE_AT := 10.0      # s into the take the owner wakes
const OWNER_SPEED := 2.2   # m/s
const FLY_OFF := 100.0
const GEAR := {"ferrite": 200.0, "volatiles": 60.0}   # in its hold: it comes with the ship

var _stopped := false      # an owner out of the medbay stopped the take
var _order: PackedStringArray = []
var _owner_in := false
var _owner_shot := 0.0
var _from := Vector3.ZERO
var _taken := false
var _died := false


## The game's own respawn stations run in this drill (the arena asks).
func real_respawns() -> bool:
	return true


func them() -> Node:
	return ship_of("them")


func _base_setup() -> void:
	super.setup_host()


func setup_host() -> void:
	_base_setup()
	var s := my_ship()
	var out = _hatch_out()
	if s == null or out == null:
		return
	var away: Vector3 = (out as Vector3) - s.global_position
	away.y = 0.0
	away = away.normalized()
	# Turned half round, its hatch faces yours.
	var t := spawn("them", FOE, SHIP, tut.world(Vector3.ZERO), s.rotation.y + PI, true)
	if t == null:
		return
	place(t, s.global_position)
	for k in t.doors:
		if Interior.is_hatch(k):
			var off: Vector3 = Eva.hatch_outside(t, k) - t.global_position
			place(t, (out as Vector3) + away * GAP - off)
			break
	t.set_meta("tutorial_pirate", true)
	t.set_meta("lesson_target", true)   # no friend shoots it while you are aboard
	t.velocity = Vector3.ZERO
	# Drones at the stations on the hatch's deck only; its guns are dead.
	var down := PackedStringArray()
	for seat in t.seats():
		if Interior.seat_tile(t, seat).y != 0:
			down.append(seat)
	t.drones_down = down
	for i in t.types.size():
		if Defs.MODULES[t.types[i]].has("weapon"):
			t.set_module_hp.rpc(i, 0.0)
	for m in GEAR:
		if Economy.current:
			Economy.current.store().put(t, m, GEAR[m])
	# Every door on the way is shut, the last one before the cockpit LOCKED.
	var way := _door_way(t)
	for k in t.doors.keys():
		if not Interior.is_hatch(k) and t.doors[k] != Interior.DOOR_BROKEN:
			arena._set_door(t, k, Interior.DOOR_CLOSED)
	if not way.is_empty():
		t.locked_doors = {way.back(): true}
	print("[take] doors on the way in: %s, seats %s" % [str(way), str(t.seats())])


## The doors between their hatch and their cockpit, in walking order.
func _door_way(t: Node) -> Array:
	var from := Vector3i.ZERO
	for k in t.doors:
		if Interior.is_hatch(k):
			from = Vector3i(k.x, k.y, k.z)
	var path := tile_path(t, from, Interior.seat_tile(t, "helm"))
	var out := []
	for n in range(1, path.size()):
		var k: Vector4i = Doorways.key(path[n - 1], path[n])
		if t.doors.has(k):
			out.append(k)
	return out


var _shot_up := 0   # thrusters broken when it became yours: nobody was asked to


# --- Keeping the stage --------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	# Nobody of theirs flies or shoots, and your own bot gunner holds fire: a
	# cannon hitting the ship you are aboard is another lesson.
	if s == them() and not _taken or s == ship_of("own") or s == my_ship() and not _taken:
		s.inputs[seat] = {}
		return true
	return false


func before_simulate(s: Node) -> void:
	if s == them():
		if not _taken:
			s.velocity = Vector3.ZERO
			s.cruise = false
			for i in s.types.size():
				# Breaking its cockpit or reactor ends the ship, and the lesson.
				if Defs.family(s.types[i]) in ["helm", "reactor"] and s.hp[i] < s.max_hp[i] * 0.5:
					s.set_module_hp(i, s.max_hp[i] * 0.5)
		return
	if s == ship_of("own") or (s == my_ship() and not _taken):
		# Your Ranger waits for you, with or without anyone at its helm.
		s.velocity = Vector3.ZERO
		if not seated():
			s.inputs["helm"] = {}
		s.cruise_state = 0
		s.cruise = false


func tick(delta: float) -> void:
	var t := them()
	if t == null or tut.free_play or tut.lesson != self:
		return
	if not _taken and t.team != FOE:
		_taken = true
		_order.append("taken")
		for i in t.types.size():
			if Defs.family(t.types[i]) == "thruster" and t.hp[i] <= 0.0:
				_shot_up += 1
		_from = t.global_position
		ids["own"] = ids["me"]
		ids["me"] = ids["them"]
		arena.crew.erase(OWNER)
	if not _taken and not t.fires.is_empty():
		t.fires = {}   # its broken guns smoulder: a fire would clear the ship for you
	if not arena.crew.has(OWNER):
		return
	# The owner's place in the medbay's line is real; until you first sit down
	# its clock waits at WAKE_AT.
	var line: Dictionary = arena._respawn_lines.get(t.ship_id, {})
	if not _stopped and not line.is_empty() and not _taking():
		line.left = maxf(float(line.left), WAKE_AT)
	elif not _stopped and not line.is_empty() and float(line.left) > WAKE_AT:
		line.left = WAKE_AT
	var o: Dictionary = arena.crew[OWNER]
	var up: bool = float(o.dead) <= 0.0 and int(o.walk) == t.ship_id
	if up and not _owner_in and int(me().get("walk", 0)) == t.ship_id and not _stopped:
		_stopped = true
		_order.append("stopped")
	_owner_in = up
	if up:
		_owner_acts(t, delta)


func _taking() -> bool:
	return arena._captures.has(multiplayer.get_unique_id())


func _taking_frac() -> float:
	var k = arena._captures.get(multiplayer.get_unique_id())
	return float(k.t) / Defs.CAPTURE_HOLD if k != null else 0.0


## The owner goes for you: on foot through their own doors, then shoots as a
## drone does.
func _owner_acts(t: Node, delta: float) -> void:
	var at: Array = arena.avatar_pos.get(OWNER, [])
	if at.is_empty() or int(me().get("walk", 0)) != t.ship_id or my_local() == null:
		return
	var p: Vector3 = at[1]
	var you: Vector3 = my_local()
	if Interior.tile_of(you).y == Interior.tile_of(p).y and Interior.line_of_sight(t, p, you) and p.distance_to(you) < 7.0:
		var d := you - p
		at[2] = atan2(-d.x, -d.z)
		if arena._time >= _owner_shot:
			_owner_shot = arena._time + Defs.DRONE_SHOT_GAP * 2.0   # you are reading, too
			arena._hand_shot_fx.rpc(t.ship_id, p + Vector3(0, 1.1, 0), you + Vector3(0, 1.0, 0), t.team, multiplayer.get_unique_id(), OWNER)
			var m := me()
			m.hp = float(m.hp) - Defs.DRONE_DAMAGE
			if m.hp <= 0.0:
				arena._kill(multiplayer.get_unique_id(), "shot:%d" % OWNER)
			arena._sync_crew.rpc(arena.crew)
		return
	var path := tile_path(t, Interior.tile_of(p), Interior.tile_of(you))
	if path.size() < 2:
		return
	var k: Vector4i = Doorways.key(path[0], path[1])
	if t.doors.get(k, Interior.DOOR_OPEN) == Interior.DOOR_CLOSED and not t.door_locked(k):
		arena._set_door(t, k, Interior.DOOR_OPEN)
	var goal: Vector3 = Interior.tile_center(path[1])
	var step := p.move_toward(Vector3(goal.x, p.y, goal.z), OWNER_SPEED * delta)
	var dir := goal - p
	arena.avatar_pos[OWNER] = [t.ship_id, step, atan2(-dir.x, -dir.z), ""]


## One owner, waiting in the medbay's line since you broke in.
func _owner_waits() -> void:
	var t := them()
	if t == null or arena.crew.has(OWNER) or _taken:
		return
	arena.crew[OWNER] = {"team": FOE, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": Defs.RESPAWN_QUEUE,
		"carry": 0, "item": {}, "last_ship": t.ship_id, "cool": 0.0, "home": -1}
	arena._sync_crew.rpc(arena.crew)


# --- What the steps ask ----------------------------------------------------------

func _aboard() -> bool:
	var t := them()
	return t != null and int(me().get("walk", 0)) == t.ship_id


func _helm_part() -> int:
	return Hulk.brain(them())


func _locked_key() -> Variant:
	var t := them()
	return t.locked_doors.keys()[0] if t != null and not t.locked_doors.is_empty() else null


func _through() -> bool:
	return _aboard() and _locked_key() == null


func _drones_left() -> Array:
	return arena.drone_seats(them())


func _medbay() -> int:
	return first_part(them(), "medbay")


func _medbay_broken() -> bool:
	var i := _medbay()
	return i < 0 or them().hp[i] <= 0.0


func _owner_up() -> bool:
	return arena.crew.has(OWNER) and float(arena.crew[OWNER].dead) <= 0.0


func _their_hatch() -> Variant:
	var t := them()
	for k in t.doors:
		if Interior.is_hatch(k):
			return Eva.hatch_outside(t, k)
	return null


## Where to go next: if you were shot you wake aboard your own ship, so the
## marker leads you out and across again.
func _lead(inside: Variant) -> Variant:
	if _aboard():
		return inside
	if _outside():
		return _their_hatch()
	return part_world(my_ship(), _hatch_part())


## The light's word: it names where it stands, your own hatch or the way in first.
func _lead_word(inside: String) -> String:
	if _aboard():
		return inside
	return "WAY IN" if _outside() else "YOUR HATCH"


func _me_world() -> Variant:
	var l = my_local()
	return them().interior.global_transform * ((l as Vector3) + Vector3(0, 0.9, 0)) if l != null and them() != null else null


## 0..1 of forcing their hatch, 0 when not at it.
func _forcing() -> float:
	var f: Dictionary = arena.evas.get(multiplayer.get_unique_id(), {}).get("forcing", {})
	return float(f.t) / float(f.need) if not f.is_empty() else 0.0


## Percent the LOCKED door is broken.
func _lock_work() -> float:
	var k = _locked_key()
	return float(them().door_work.get(k, [0, false])[0]) if k != null else 0.0


## A sheet picture round p, `down` pixels lower, w wide.
func _shot_box(p: Variant, down: float, w := 480.0) -> Dictionary:
	var h := roundf(w * 9.0 / 16.0)
	var b := screen_box(p, w, h)
	var y: float = clampf(b.box[1] + down, 0.0, 720.0 - h)
	b.box = [b.box[0], int(y), b.box[2], int(y + h)]
	return b


func _seat_world(seat: String) -> Variant:
	var t := them()
	return t.interior.global_transform * (Interior.tile_center(Interior.seat_tile(t, seat)) + Vector3(0, 0.9, 0)) if t.interior else null


func _owner_world() -> Variant:
	var e: Array = arena.avatar_pos.get(OWNER, [])
	return them().interior.global_transform * ((e[1] as Vector3) + Vector3(0, 0.9, 0)) if _owner_up() and not e.is_empty() else null


# --- Autoplay --------------------------------------------------------------------

## Test (--tutorial-die): you are killed once aboard their ship. The drill must
## still lead you back and finish.
func _die_once() -> void:
	if _died or not "--tutorial-die" in OS.get_cmdline_user_args() or not _aboard():
		return
	_died = true
	arena._kill(multiplayer.get_unique_id(), "shot:%d" % OWNER)
	arena._sync_crew.rpc(arena.crew)
	print("[take] killed on purpose, respawn line %s" % str(me().get("rs", {})))
	await wait(0.5)


## Aboard their ship by every way a player goes, from wherever you are.
func _solve_aboard() -> void:
	for tries in 3:
		if _aboard():
			return
		await until(func(): return walking() or seated() or _outside(), 90.0)   # shot: wait for the medbay
		if seated():
			await tap(Keybinds.key("man"))
			await until(walking, 5.0)
		if not _outside():
			await _to_own_hatch()
			if not _outside():   # USE at the last door may already have let you out
				await tap(Keybinds.key("use"))
			await until(_outside, 5.0)
		# The way in may turn with a drifting wreck: look at where it is now.
		key(KEY_W, true)
		await until(func():
			if _suit_pos() == null:
				return not _outside()   # just out: the suit's place comes a moment later
			var at: Vector3 = _their_hatch()
			_look_suit(_round_own_hull(at))
			return ctl()._eva_entry().get("ship") == them(), 60.0)   # the game offers its way in
		await wait(0.3)
		key(KEY_W, false)
		await tap(Keybinds.key("use"))
		await until(_aboard, Eva.FORCE_TIME + 6.0)


## The way to `at`, clear of your own hull: a suit pushed against it stands
## still, so while the straight line crosses the ship, steer off to its side.
func _round_own_hull(at: Vector3) -> Vector3:
	var s := my_ship()
	var p: Vector3 = _suit_pos()
	var c: Vector3 = s.global_position
	var to: Vector3 = at - p
	var u: float = clampf((c - p).dot(to) / maxf(to.length_squared(), 0.01), 0.0, 1.0)
	var off: Vector3 = p + to * u - c   # the line's nearest point, seen from the ship
	off.y = 0.0
	if u <= 0.0 or off.length() > s.radius + 2.0:
		return at
	var side: Vector3 = off if off.length() > 1.0 else (p - c)
	side.y = 0.0
	return c + side.normalized() * (s.radius + 5.0)


## Onto your own hatch from anywhere aboard (you wake in the medbay), opening
## the shut doors on the way.
func _to_own_hatch() -> void:
	var s := my_ship()
	var to := Vector3i(s.cells[_hatch_part()])
	for tries in 6:
		if my_local() == null:
			return
		var path := tile_path(s, Interior.tile_of(my_local()), to)
		var stop := to
		var shut = null
		for n in range(1, path.size()):
			var k: Vector4i = Doorways.key(path[n - 1], path[n])
			if s.doors.get(k, Interior.DOOR_OPEN) == Interior.DOOR_CLOSED:
				shut = [k, path[n] - path[n - 1]]
				stop = path[n - 1]
				break
		await _walk_tile(stop, s)
		if shut == null:
			return
		ctl()._walk_yaw = atan2(-float(shut[1].x), -float(shut[1].z))
		await hold(KEY_W, 0.4)
		await tap(Keybinds.key("use"))
		await until(func(): return s.doors.get(shut[0], Interior.DOOR_OPEN) != Interior.DOOR_CLOSED, 2.0)


## Hold {FIX} at each shut door on the way to tile `to`.
func _break_way(to: Vector3i) -> void:
	var t := them()
	for tries in 8:
		if not _aboard():
			return
		var path := tile_path(t, Interior.tile_of(my_local()), to)
		var shut = null
		for n in range(1, path.size()):
			var k: Vector4i = Doorways.key(path[n - 1], path[n])
			if t.doors.get(k, Interior.DOOR_OPEN) == Interior.DOOR_CLOSED:
				shut = [k, path[n - 1], path[n]]
				break
		if shut == null:
			return
		await _walk_tile(shut[1])
		var d := Vector3(shut[2] - shut[1])
		ctl()._walk_yaw = atan2(-d.x, -d.z)
		await hold(KEY_W, 0.5)   # up to it: the way in behind you is a door too
		key(Keybinds.key("fix"), true)
		await until(func(): return not _aboard() or t.doors.get(shut[0], Interior.DOOR_OPEN) != Interior.DOOR_CLOSED, Defs.LOCK_BREAK + 6.0)
		key(Keybinds.key("fix"), false)


func _walk_tile(to: Vector3i, t: Node = them()) -> void:
	var path := tile_path(t, Interior.tile_of(my_local()), to)
	var k := [0]   # (a lambda keeps its own copy of a plain number)
	key(KEY_W, true)
	await until(func():
		var l = my_local()
		if l == null or k[0] >= path.size():
			return true
		var d: Vector3 = Interior.tile_center(path[k[0]]) - (l as Vector3)
		d.y = 0.0
		if d.length() < 0.35:
			k[0] += 1
			return k[0] >= path.size()
		ctl()._walk_yaw = atan2(-d.x, -d.z)
		return false, 14.0)
	key(KEY_W, false)


## Turn the view onto a world point and click until done.
func _shoot_at(p: Callable, done: Callable, limit: float) -> void:
	var next := [0.0, -1]
	await until(func():
		if done.call() or not _aboard():
			return true
		var w = p.call()
		if w == null:
			return false
		if next[1] == Engine.get_process_frames():
			return false   # the camera follows once a drawn frame
		next[1] = Engine.get_process_frames()
		var c := ctl()
		var b: Basis = them().interior.global_basis.orthonormalized()
		var want: Vector3 = b.inverse() * ((w as Vector3) - c._camera.global_position).normalized()
		var now: Vector3 = b.inverse() * -c._camera.global_basis.z
		c._walk_yaw += clampf(wrapf(atan2(-want.x, -want.z) - atan2(-now.x, -now.z), -PI, PI), -0.6, 0.6)
		c._look_pitch = clampf(c._look_pitch + clampf(asin(clampf(want.y, -1.0, 1.0)) - asin(clampf(now.y, -1.0, 1.0)), -0.1, 0.1), -1.2, 1.0)
		if want.dot(now) > 0.975 and arena._time >= next[0]:
			next[0] = arena._time + Defs.PISTOL_COOLDOWN + 0.1
			click(MOUSE_BUTTON_LEFT)
		return false, limit)


func _solve_drones() -> void:
	await _die_once()
	for tries in 6:
		await _solve_aboard()
		var left := _drones_left()
		if left.is_empty():
			return
		var seat: String = left[0]
		var st: Vector3i = Interior.seat_tile(them(), seat)
		await _break_way(st)
		# Up to where the seat is in plain sight.
		var path := tile_path(them(), Interior.tile_of(my_local()), st) if _aboard() else []
		for n in path:
			if Interior.line_of_sight(them(), Interior.tile_center(n), Interior.tile_center(st)):
				await _walk_tile(n)
				break
		if tut.sheet_shots != "" and _aboard():   # the picture: a drone at its station, in the sights
			# The one in the bigger room, two steps off, and from beside your helmet.
			var there: Vector3i = Interior.seat_tile(them(), left.back())
			var from: Variant = null
			for n: Vector3i in Interior.tiles(them()):
				if n.y == there.y and absi(n.x - there.x) + absi(n.z - there.z) == 2 and Interior.walkable(them(), n) \
						and Interior.line_of_sight(them(), Interior.tile_center(n), Interior.tile_center(there)) and (from == null or n.z > (from as Vector3i).z):
					from = n
			if from != null:
				ctl().teleport(Interior.tile_center(from))
				var to: Vector3 = Interior.tile_center(there) - Interior.tile_center(from)
				ctl()._walk_yaw = atan2(-to.x, -to.z) + 0.3
				await wait(0.3)
			me()["hp"] = Defs.CREW_HP   # no LOW HEALTH plate over the bot
			await beat()
		await _shoot_at(func(): return _seat_world(seat), func(): return not seat in _drones_left(), 12.0)


func _solve_sit(done: Callable, limit: float) -> void:
	await _solve_aboard()
	await _break_way(Interior.seat_tile(them(), "helm"))
	await _walk_tile(Interior.seat_tile(them(), "helm"))
	await tap(Keybinds.key("man"))
	await until(func(): return done.call() or not _taking() and _owner_up(), limit)


func _solve_owner() -> void:
	for tries in 4:
		await _solve_aboard()
		await _shoot_at(_owner_world, func(): return not _owner_up(), 20.0)
		if not _owner_up():
			return


func _solve_medbay() -> void:
	await _solve_aboard()
	var i := _medbay()
	await _break_way(Interior.nearest_walkable(them(), Vector3i(them().cells[i])))
	await walk_to(them(), i)
	# R works on the machine you stand nearest to and face, one job a press:
	# step up until the row names the medbay, and press again if it named another.
	for tries in 4:
		await wait(0.3)
		if _medbay_broken() or not _aboard():
			return
		var at: Vector3 = Interior.near_cell_point(them(), i, my_local()) - (my_local() as Vector3)
		ctl()._walk_yaw = atan2(-at.x, -at.z)
		key(KEY_W, true)
		await until(func(): return not _aboard() or ctl().fix_now == ["part", i], 1.0)
		key(KEY_W, false)
		key(Keybinds.key("fix"), true)
		await wait(0.2)   # until then "done" is still the last press's
		await until(func(): return _medbay_broken() or not _aboard() or ctl()._fix_mem.done, 12.0)
		key(Keybinds.key("fix"), false)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if ", ".join(_order) != "stopped, medbay, taken":
		out.append("end/order was: " + ", ".join(_order))
	if _shot_up > 0:
		out.append("end/%d engines of their ship were broken when you took it, though you never touched them" % _shot_up)
	var t := them()
	if t == null or not t.alive or t.team != int(me().get("team", -1)):
		out.append("end/their ship is not yours")
	elif not seated("helm") or int(me().get("ship", 0)) != t.ship_id:
		out.append("end/you are not in its cockpit")
	return out


func _skip_aboard() -> void:
	arena.evas.erase(multiplayer.get_unique_id())
	me().erase("eva")
	var t := them()
	for k in t.doors:
		if Interior.is_hatch(k):
			arena._put_on_foot(multiplayer.get_unique_id(), t.ship_id, Interior.tile_center(Vector3i(k.x, k.y, k.z)))
			break
	arena._sync_crew.rpc(arena.crew)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "TAKE A SHIP",
			"text": "A ship with nobody left aboard can be taken. Get in, kill the crew, then hold its cockpit for 20 s. That pirate Ranger drifts with its guns broken."},
		{"id": "out", "text": "Stand up ({MAN}), walk to the **hatch** and press {USE}.",
			"check": _outside,
			"marker": func(): return part_world(my_ship(), _hatch_part()), "label": "HATCH",
			"solve": func():
				await tap(Keybinds.key("man"))
				await until(walking, 5.0)
				await walk_to(my_ship(), _hatch_part(), 25.0)
				await tap(Keybinds.key("use"))
				await until(_outside, 5.0),
			"limit": 50.0},
		{"id": "force", "sheet": 0.0, "sheet_keep": ["keys", "marker"], "sheet_pre": func(): await until(func(): return _forcing() > 0.35, 60.0), "sheet_out": func(): return [_shot_box(_their_hatch(), -72.0, 540.0)],
			"text": "Fly to **their hatch** and press {USE}. Forcing it takes 10 s, and you can't shoot meanwhile.",
			"check": _aboard, "skip": _skip_aboard,
			"marker": func(): return _lead(null), "label": "HATCH",
			"hint": "A hole in the hull lets you in at once. Their crew is told the moment you start on a hatch.",
			"solve": _solve_aboard, "limit": 60.0},
		{"id": "doors", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return _lock_work() > 35.0, 60.0), "sheet_out": func(): return [_shot_box(_me_world(), 10.0)],
			"text": "The air pours out behind you: go on. Hold {FIX} at a door to break it, 3 s. The **LOCKED** one takes 10 s.",
			"enter": _owner_waits,
			"check": _through, "skip": func(): them().locked_doors = {},
			"marker": func(): return _lead(_door_mark()), "label": func(): return _lead_word("DOOR"),
			"solve": func():
				await _solve_aboard()
				await _break_way(Interior.seat_tile(them(), "helm")),
			"limit": 90.0},
		{"id": "drones", "sheet": 0.0, "sheet_keep": ["keys"], "enter": beat_arm, "sheet_pre": beat_pre, "sheet_post": beat_post, "sheet_out": [{"box": [420, 165, 900, 435]}],
			"text": "Their **crew** at the stations shoots at you. Click to shoot them, 2 hits each.",
			"check": func(): return _drones_left().is_empty(),
			"skip": func():
				for seat in _drones_left():
					arena.drone_down(them(), seat),
			"marker": func(): return _lead(_seat_world(_drones_left()[0]) if not _drones_left().is_empty() else null),   # (the game names it BOT itself)
			"hint": "Shots stop at walls and shut doors: break the door first. If they get you, you wake in your own medbay; come across again.",
			"solve": _solve_drones, "limit": 60.0},
		{"id": "sit", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return _taking_frac() > 0.3, 40.0), "sheet_out": [{"box": [345, 195, 935, 527]}],
			"text": "Nobody left. Stand in their **cockpit** and press {MAN}: 20 s and it is yours.",
			"enter": _owner_waits,
			"check": func(): return _stopped or _taken or (_medbay_broken() and _taking()),
			"skip": func(): _stopped = true,
			"progress": _taking_frac,
			"marker": func(): return _lead(part_world(them(), _helm_part())), "label": func(): return _lead_word("COCKPIT"),
			"solve": func(): await _solve_sit(func(): return _stopped, 25.0), "limit": 40.0},
		{"id": "owner", "text": "Somebody of theirs is **aboard again** and stopped you. Shoot them.",
			"check": func(): return not _owner_up(),
			"skip": func():
				if _owner_up():
					arena._kill(OWNER, ""),
			"marker": func(): return _lead(_owner_world()), "label": func(): return _lead_word("ENEMY"),
			"hint": "Anyone of theirs alive aboard stops a take. Killed, they wait 30 s in the medbay's line and come again.",
			"solve": _solve_owner, "limit": 60.0},
		{"id": "medbay", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return them().hp[_medbay()] < them().max_hp[_medbay()] * 0.6, 40.0), "sheet_out": func(): return [_shot_box(_me_world(), 40.0, 640.0)],
			"text": "They will wake again in 30 s. Hold {FIX} at their **medbay** to break it.",
			"check": func(): return _medbay_done() or _taken,
			"skip": func(): them().set_module_hp.rpc(_medbay(), 0.0),
			"progress": func(): return 1.0 - them().hp[_medbay()] / them().max_hp[_medbay()] if _medbay() >= 0 else 1.0,
			"marker": func(): return _lead(part_world(them(), _medbay())), "label": func(): return _lead_word("MEDBAY"),
			"hint": "A broken medbay takes nobody in: whoever dies aboard now stays gone.",
			"solve": _solve_medbay, "limit": 40.0},
		{"id": "take", "text": "Back to the **cockpit**, {MAN}, and hold it the full 20 s.",
			"check": func(): return _taken,
			"skip": func():
				if _owner_up():
					arena._kill(OWNER, "")
				arena._capture_ship(them(), multiplayer.get_unique_id()),
			"progress": _taking_frac,
			"marker": func(): return _lead(part_world(them(), _helm_part())), "label": func(): return _lead_word("COCKPIT"),
			"solve": func():
				for tries in 4:
					if _taken:
						return
					if _owner_up():
						await _solve_owner()
					await _solve_sit(func(): return _taken, Defs.CAPTURE_HOLD + 4.0),
			"limit": 60.0},
		{"id": "fly", "sheet": 1.5, "sheet_out": func(): return [_shot_box(my_ship().global_position, 0.0)],
			"text": "It is yours. Hold {W} and fly it away.",
			"check": func(): return my_ship().global_position.distance_to(_from) > FLY_OFF,
			"progress": func(): return my_ship().global_position.distance_to(_from) / FLY_OFF,
			"solve": func():
				key(KEY_W, true)
				await until(func(): return my_ship().global_position.distance_to(_from) > FLY_OFF, 40.0)
				key(KEY_W, false),
			"limit": 60.0},
		{"id": "end", "card": true, "title": "A SHIP TAKEN",
			"text": "Its cargo and ammo came with it, its broken parts too: mend them. There are faster ways across than a suit: a boarding pod, a teleporter or a docking spike. Point defence shoots pods. Break it first, or launch the pod and fire missiles right after it: they draw its fire. Your own ship needs its medbay whole and its doors LOCKED for the same reason."},
	]


func _medbay_done() -> bool:
	if not _medbay_broken():
		return false
	if not _order.has("medbay"):
		_order.append("medbay")
	return true


## The first shut door on the way, for the marker.
func _door_mark() -> Variant:
	var t := them()
	if t == null or t.interior == null:
		return null
	for k in _door_way(t):
		if t.doors.get(k, Interior.DOOR_OPEN) == Interior.DOOR_CLOSED:
			return t.interior.global_transform * (Interior.door_mid(k) + Vector3(0, 1.0, 0))
	return null
