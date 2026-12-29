extends "res://scripts/tutorial/drill_vault.gd"
## TRAINING: HOLD YOUR OUTPOST (plan specs/raid-at-home-lesson-plan.md, passed by
## vision 29 Dec 2026). Docked at home and alone: two small raiders come. Into the
## Outpost, to a gun that reaches them, the reactor when it breaks, a raider no gun
## reaches, and the mending once it is over. About four minutes.
##
## Real: every order on the screen (BaseRaid), the guns, the staff at the other
## ones, what the raiders' shots do. Arranged: the raiders fly a ring round the
## Outpost, the reactor breaks on cue, the vault holds and so do you, and no
## raider goes down before you have fired at them yourself.

const RAIDERS := {"one": "Mosquito", "two": "Dart"}
const RING := 330.0          # m from the Outpost's middle: every way round a gun reaches
const RISE := -0.53          # they come from below ...
const FROM := TAU * 0.25     # ... and one side: there GUN 2 has them in plain sight and all its four barrels bear (QA: at GUN 1 the Outpost's own engines hid them)
const APART := 0.09          # rad to either side of it, and as far as each sways to and fro
const COME_FROM := 720.0     # m: within reach by the time you are at the first ladder
const FAR := 850.0           # m: no gun reaches (640), and the fight still goes on (FIGHT_SIGHT)
const DASH := 150.0          # m/s in and out
const STROLL := 5.0          # m/s to and fro on the ring: slow, so that a shot straight at one hits (first raider down in under a minute)
const AWAY_FOR := 9.0        # s out there once the row has been on the screen
const SOFT := 0.5           # of every part of theirs: one gun by hand gets one down in under a minute
const HOLDS := 0.5           # the least their shots leave of the vault, the reactor and you
const RUNS := 0.1            # of the reactor: that much of a mend and the step is done, 12 s of holding (QA: half of it took 63 s, long after the guns had power again)

var _here := false           # the raid is on
var _out := false            # the last one keeps out of reach
var _gone_t := 0.0           # s NO GUN REACHES THEM NOW was to be read
var _shots0 := 0             # your volleys when you were asked to fire
var _firing := false         # from here on your shots count
var _downs := 0
var _prey: Node = null
var _reactor := -1
var _hole = null             # Vector3i: the hole left to mend
var _friends := {}            # your team's other ships: id -> where they were
var _pictured := false
var _lied := 0.0             # guard: s the arrow named a gun while the card said none reaches
var _heard := {}             # guard: the game's own orders that were on the screen


func _put_back() -> void:
	if not _here:
		return
	_here = false
	var b := _own_base()
	for r in RAIDERS.keys() + ["friend"]:
		var o := ship_of(r)
		if o != null:
			arena.ships.erase(o.ship_id)
			o.queue_free()
	for id in _friends:
		var o = arena.ships.get(id)
		if o != null and is_instance_valid(o):
			place(o, _friends[id])
	if b != null:
		b.remove_meta("tutorial_safe")
		b.remove_meta("bots_sit")
		b.fires = {}
		b.breaches = {}
		for i in b.types.size():
			if b.hp[i] < b.max_hp[i] and not b.ghost[i]:
				b.set_module_hp.rpc(i, b.max_hp[i])
	arena.request_seat(my_ship().ship_id, "helm")
	_dock()


# --- The raid --------------------------------------------------------------------

func _raid_comes() -> void:
	var b := _own_base()
	if _here or b == null:
		return
	_here = true
	# You are alone: the team's other ships are away, or one circles between your marks.
	for o in arena.ships.values():
		if o.team == b.team and o != b and o != my_ship() and o.alive and arena.same_space(b, o):
			_friends[o.ship_id] = o.global_position
			var off: Vector3 = o.global_position - b.global_position
			off.y = 0.0
			place(o, b.global_position + (off.normalized() if off.length() > 1.0 else Vector3.BACK) * AWAY)
	b.set_meta("tutorial_safe", true)   # what breaks stays where it is
	var k := 0
	for r in RAIDERS:
		var a := FROM + APART * (2 * k - 1)
		var s := spawn(r, RIVAL, RAIDERS[r], b.global_position + _on_ring(a, COME_FROM), 0.0, true)
		if s != null:
			s.set_meta("ring", a)
			s.set_meta("home", a)
			s.set_meta("dist", COME_FROM)
		k += 1


func _on_ring(a: float, dist: float) -> Vector3:
	return _own_base().global_basis * Vector3(sin(a), RISE, cos(a)).normalized() * dist


func _raiders() -> Array:
	return RAIDERS.keys().map(func(r: String) -> Node: return ship_of(r)).filter(func(o: Node) -> bool: return o != null and o.alive)


func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	if s == my_ship() or s == ship_of("friend") or _friends.has(s.ship_id):
		s.inputs[seat] = {}   # it lies at the dock, and the friend is a picture
		return true
	return false


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if s == ship_of("friend") or _friends.has(s.ship_id) and not tut.free_play:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
	if tut.free_play or not s.has_meta("ring") or not s.alive:
		return
	var b := _own_base()
	var dt := get_physics_process_delta_time()
	var want := FAR if _out else RING
	var d: float = move_toward(float(s.get_meta("dist")), want, DASH * dt)
	var home: float = s.get_meta("home")
	var way: float = s.get_meta("way", 1.0)
	var a: float = float(s.get_meta("ring")) + way * (STROLL / RING) * dt
	if absf(a - home) > APART * 0.8:
		a = clampf(a, home - APART * 0.8, home + APART * 0.8)
		s.set_meta("way", -way)
	s.set_meta("dist", d)
	s.set_meta("ring", a)
	var p: Vector3 = b.global_position + _on_ring(a, d)
	s.velocity = ((p - s.global_position) / maxf(dt, 0.001)).limit_length(DASH * 1.5)
	s.ang_velocity = Vector3.ZERO
	s.global_basis = Basis.looking_at((b.global_position - s.global_position).normalized(), Vector3.UP)
	s.helm_manned = true
	s.crew_aboard = maxi(s.crew_aboard, 2)
	s.target_id = b.ship_id
	s.target_module = -1
	s.inputs["helm"] = {"volley": int(Defs.game_time() / 3.0)}
	for i in mini(s.types.size(), s.store.size()):
		if s.store_max[i] > 0.0:
			s.store[i] = s.store_max[i]


func tick(delta: float) -> void:
	if tut.free_play:
		_put_back()
		return
	if tut.lesson != self or not _here:
		return
	var b := _own_base()
	for i in [_vault(b)] + ([_heart()] if tut.step().get("id", "") != "reactor" else []):   # there you mend it yourself, all the way
		if i >= 0 and b.hp[i] > 0.0:
			b.hp[i] = maxf(b.hp[i], b.max_hp[i] * HOLDS)
	me().hp = maxf(float(me().get("hp", Defs.CREW_HP)), Defs.CREW_HP * HOLDS)
	# None goes down before you shot at them, and the last one not before its step.
	var left := _raiders()
	_downs = RAIDERS.size() - left.size()
	var may: bool = _firing and ctl()._volley > _shots0 and (left.size() > 1 or tut.step().get("id", "") == "last")
	for s: Node in left:
		if may:
			s.remove_meta("tutorial_safe")
		else:
			s.set_meta("tutorial_safe", true)
			for i in s.types.size():
				var full: float = s.max_hp[i] * SOFT
				if not s.ghost[i] and s.hp[i] != full:
					s.hp[i] = full
	if tut.step().get("id", "") == "reactor" and walking():
		_out = true   # it draws off while you walk there: the next card is true when it comes
	_listen(delta)


## Guard: the orders are the game's own, read off the screen.
func _listen(delta: float) -> void:
	if not _in_own():
		return
	var said: String = ctl()._crew_overlay.job_said if not ctl()._crew_overlay.troubles_said.is_empty() else ""
	if said.begins_with("TO GUN") and said.contains("reaches them"):
		_heard["gun"] = said
	if said == BaseRaid.REACTOR or said.begins_with("BROKEN") and said.contains("REACTOR") and tut.step().get("id", "") == "reactor":
		_heard["reactor"] = said   # the second one: from another deck
	if ctl().walk_info.get("acts", []).any(func(r: Array) -> bool: return r[1] == BaseRaid.NO_GUN):
		_heard["none"] = BaseRaid.NO_GUN
		_gone_t += delta
	elif tut.step().get("id", "") == "away" and _out and said.begins_with("TO GUN"):
		_lied += delta


# --- What the steps ask ----------------------------------------------------------

func _heart() -> int:
	return first_part(_own_base(), "reactor")


func _at_gun() -> bool:
	return int(me().get("ship", 0)) == _own_base().ship_id and str(me().get("seat", "")).begins_with("gun")


func _ask_shots() -> void:
	_shots0 = ctl()._volley
	_firing = true


## The raider to shoot at: one your gun bears on, and the same one as long as it does.
func _raider() -> Node:
	var left := _raiders()
	if left.is_empty():
		return null
	var b := _own_base()
	var seat := str(me().get("seat", "")) if _at_gun() else ""
	var bears := func(o: Node) -> bool:
		return range(b.types.size()).any(func(i: int) -> bool: return b.seat_of[i] == seat and b.hp[i] > 0.0 and Defs.MODULES[b.types[i]].has("weapon") and IdleGun.why(b, i, o) == "")
	var good := left.filter(bears) if seat != "" else []
	if good.is_empty():
		good = left
	if not _prey in good:
		_prey = good[0]
	return _prey


func _raider_at() -> Variant:
	var o := _raider()
	return o.global_position if o != null else null


func _break_reactor() -> void:
	_firing = false
	_reactor = _heart()
	_own_base().set_module_hp.rpc(_reactor, 0.0)


func _reactor_up() -> bool:
	var b := _own_base()
	return _reactor >= 0 and b.hp[_reactor] >= b.max_hp[_reactor] * RUNS


func _fly_off() -> void:
	_gone_t = 0.0
	_out = true


## Out there long enough to have read the row, then it comes back.
func _is_back() -> bool:
	if _out and (_gone_t > AWAY_FOR or tut._t_step > AWAY_FOR * 2.5):
		_out = false
	return not _out and not BaseRaid.reaching(arena, _own_base()).is_empty()


## One hole is left, in the room next to you; the rest the staff has seen to.
func _leave_hole() -> void:
	_firing = false
	var b := _own_base()
	b.fires = {}
	var best: Variant = null
	var from: Vector3i = my_tile() if _in_own() else Vector3i(b.cells[_vault(b)])
	for i in parts(b, "hull"):
		var t := Vector3i(b.cells[i])
		if t.y == 0 and b.hp[i] > 0.0 and Interior.walkable(b, t) and (best == null or (t - from).length_squared() < ((best as Vector3i) - from).length_squared()):
			best = t
	_hole = best
	b.set_meta("bots_sit", true)   # this one is yours: else the staff shuts it before you are there (QA)
	b.bot_out = {}
	b.breaches = {_hole: 0.0}


## The sheet's last picture: a friend's Ranger on its way in to the Outpost.
const SIDE := 4.5   # rad: from there the Outpost stands before the bright cloud


func _friend_home() -> void:
	arena.request_seat(my_ship().ship_id, "helm")
	var b := _own_base()
	var way: Vector3 = (b.global_position - my_ship().global_position).normalized().rotated(Vector3.UP, SIDE)
	var s := ship_of("friend")
	if s == null:
		s = spawn("friend", b.team, "Ranger", b.global_position + way * 200.0, 0.0, true)
	place(s, b.global_position + way * (b.radius + 45.0) + Vector3.UP * 14.0)
	s.look_at(b.global_position + Vector3.UP * 8.0, Vector3.UP)
	s.velocity = Vector3.ZERO


## From behind the friend, the Outpost beyond its bow.
func _friend_view() -> void:
	await until(func(): return seated("helm"), 10.0)
	await wait(1.0)
	var s := ship_of("friend")
	var b := _own_base()
	var back: Vector3 = s.global_basis.z
	await sheet_cam(s.global_position, s.global_position + back, 30.0)
	_sheet_pin.xf = Transform3D(Basis.IDENTITY, s.global_position + back * 36.0 + Vector3.UP * 14.0 + s.global_basis.x * 17.0).looking_at(s.global_position.lerp(b.global_position, 0.35), Vector3.UP)
	await frames(4)


func _hole_shut() -> bool:
	var b := _own_base()
	return _hole != null and (not b.breaches.has(_hole) or float(b.breaches[_hole]) >= 1.0)


# --- Autoplay --------------------------------------------------------------------

func _stand_up() -> void:
	if not walking():
		await tap(Keybinds.key("man"))
		await until(walking, 5.0)


## For the sheet: four steps short of the part, on its deck, so that the picture
## holds you, the arrow and its words.
func _picture_near(i: int) -> void:
	if tut.sheet_shots == "" or i < 0 or _beat_go:
		return
	var b := _own_base()
	var goal := Interior.nearest_walkable(b, Vector3i(b.cells[i]))
	var best: Array = []
	for t: Vector3i in Interior.tiles(b):
		if t.y != goal.y or not Interior.walkable(b, t):
			continue
		var way := tile_path(b, t, goal)
		if way.size() in [4, 5] and way.all(func(q: Vector3i) -> bool: return q.y == goal.y) and way.size() > best.size():
			best = way
	if not best.is_empty():
		ctl().teleport(Interior.tile_center(best[0]))
		var d: Vector3 = Interior.tile_center(best[1]) - Interior.tile_center(best[0])
		ctl()._walk_yaw = atan2(-d.x, -d.z)
		await wait(1.5)
	await beat()


## Where the game's arrow leads: to that gun, and down at it.
func _follow_to_gun() -> void:
	await _stand_up()
	var b := _own_base()
	var over = ctl()._crew_overlay
	await until(func() -> bool: return "GUN" in over.troubles_said.slice(0, 1), 12.0)
	await _picture_near(over.job_part)
	for _try in 3:
		var i: int = over.job_part
		if i < 0 or i >= b.types.size() or not str(b.seat_of[i]).begins_with("gun"):
			i = Interior.seat_part(b, "gun1")
		var seat := str(b.seat_of[i])
		await walk_to(b, i, 40.0)   # the ladders too
		if my_local() != null and Interior.tile_of(my_local()).y == Interior.seat_tile(b, seat).y:
			await _walk_tile(Interior.seat_tile(b, seat), b)
		await tap(Keybinds.key("man"))
		await until(_at_gun, 3.0)
		if _at_gun():
			print("[hold] at %s, the arrow said '%s'" % [me().seat, _heard.get("gun", "")])
			return
		print("[hold] not at %s: I stand at %s, its seat is at %s, nearest free '%s', arrow '%s'" % [seat, my_tile(), Interior.seat_tile(b, seat), arena.nearest_free_seat(b, my_local()) if my_local() != null else "-", over.job_said])


func _aim_at_raider() -> void:
	var c := ctl()
	var b := _own_base()
	var o := _raider()
	if o == null or not _at_gun():
		return
	var from: Vector3 = c._turret_pos(b, str(me().seat))
	var p: Vector3 = o.global_position + o.velocity * (from.distance_to(o.global_position) / 480.0)
	if c._cursor_aims():
		var cam := get_viewport().get_camera_3d()
		var vs := get_viewport().get_visible_rect().size
		if cam and not cam.is_position_behind(p):
			get_viewport().warp_mouse(cam.unproject_position(p).clamp(Vector2(20, 20), vs - Vector2(20, 20)))
		elif cam:
			get_viewport().warp_mouse(Vector2(vs.x * (0.93 if cam.global_basis.x.dot(p - cam.global_position) > 0.0 else 0.07), vs.y * 0.5))
		return
	var d: Vector3 = (b.global_basis.inverse() * (p - from)).normalized()
	c._aim_yaw = atan2(-d.x, -d.z)
	c._aim_pitch = asin(clampf(d.y, -1.0, 1.0))


func _shoot_until(done: Callable, limit: float) -> void:
	var t0 := Defs.game_time()
	while not done.call() and Defs.game_time() - t0 < limit:
		if not _at_gun() or BaseRaid.reaching(arena, _own_base()).find(str(me().get("seat", ""))) < 0:
			await _follow_to_gun()   # it passed this gun by: the arrow names another
		var seat := str(me().get("seat", ""))
		var v0: int = ctl()._volley
		button(MOUSE_BUTTON_LEFT, true)
		await until(func() -> bool: _aim_at_raider(); return done.call() or ctl()._volley > v0, 4.0)
		if ctl()._volley == v0:
			ctl()._autofire[seat] = true   # xvfb may never capture the mouse
		await until(func() -> bool: _aim_at_raider(); return done.call() or not _at_gun() or BaseRaid.reaching(arena, _own_base()).find(seat) < 0, 25.0)
		ctl()._autofire.erase(seat)
		button(MOUSE_BUTTON_LEFT, false)
	print("[hold] raiders down %d after %.0f s, my volleys %d" % [RAIDERS.size() - _raiders().size(), Defs.game_time() - t0, ctl()._volley - _shots0])


func _mend_at(i: int, done: Callable, limit: float) -> void:
	await _stand_up()
	if i == _reactor:
		await _picture_near(i)
	await walk_to(_own_base(), i, 40.0)
	key(Keybinds.key("fix"), true)
	await until(done, limit)
	key(Keybinds.key("fix"), false)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if _yard_stuck:
		out.append("end/the shipyard stayed open after you walked in")
	for k: String in ["gun", "reactor", "none"]:
		if not _heard.has(k):
			out.append("end/the game never gave the order the lesson teaches: %s" % k)
	if _lied > 2.5:
		out.append("end/for %.1f s the arrow named a gun while the card said that none reaches" % _lied)
	if _downs != RAIDERS.size():
		out.append("end/%d raiders of %d are down" % [_downs, RAIDERS.size()])
	if str(_core(int(me().get("team", 0))).get("state", "")) != "home":
		out.append("end/your Core is not in its vault")
	if not seated("helm") or not _rules().can_walk_in(my_ship(), _own_base()):
		out.append("end/you are not back at your own Outpost's dock")
	return out


func _skip_in() -> void:
	if not _in_own() and not _at_gun():
		arena.request_seat(_own_base().ship_id, "crew")


func _skip_seat() -> void:
	var good := BaseRaid.guns(arena, _own_base())
	arena._put_in_seat(multiplayer.get_unique_id(), _own_base().ship_id, good[0] if not good.is_empty() else "gun1")
	arena._sync_crew.rpc(arena.crew)


func _skip_down() -> void:
	var left := _raiders()
	if not left.is_empty():
		left[0].remove_meta("tutorial_safe")
		left[0].set_module_hp.rpc(first_part(left[0], "reactor"), 0.0)
		left[0]._check_destroyed(arena)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "HOLD YOUR OUTPOST",
			"text": "Raiders come for your Core, and they come in numbers. A lone ship that meets a raid at the dock is lost within a minute. Your Outpost has guns: use them."},
		{"id": "walk", "sheet": 0.0, "sheet_keep": ["window"], "enter": beat_arm, "sheet_pre": beat_pre, "sheet_post": beat_post, "sheet_out": func(): return [_yard_box()],
			"text": "You are docked at your Outpost. Press {Y}, then **WALK INTO THE OUTPOST** at the top.",
			"check": _in_own, "over": _yard_free, "skip": _skip_in,
			"hint": "It is the button at the top right of the yard.",
			"solve": _solve_walk_in, "limit": 40.0},
		{"id": "gun", "enter": func():
				beat_arm()
				_raid_comes(), "sheet": 0.0, "sheet_keep": ["labels"], "sheet_pre": beat_pre, "sheet_post": beat_post, "sheet_moment": func(): await until(func() -> bool: return not Clarity.incoming_now.has_area(), 8.0), "sheet_out": [{"box": [480, 36, 1130, 475]}],
			"text": "Here they come. Follow the **arrow** to a gun that reaches them now, and sit down **at that gun** with {MAN}.",
			"check": _at_gun, "skip": _skip_seat,
			"hint": "{UP} and {DOWN} climb the ladders.",
			"solve": _follow_to_gun, "limit": 90.0},
		{"id": "fire", "enter": _ask_shots, "text": "Aim at a **raider** and hold {CLICK}, until one is down.",
			"check": func(): return _raiders().size() < RAIDERS.size(), "skip": _skip_down,
			"marker": _raider_at, "label": "RAIDER",
			"hint": "Out of this gun's reach? Stand up with {MAN}: the arrow names another.",
			"solve": func(): await _shoot_until(func(): return _raiders().size() < RAIDERS.size(), 100.0), "limit": 130.0},
		{"id": "reactor", "enter": func():
				beat_arm()
				_break_reactor(), "sheet": 0.0, "sheet_keep": ["labels"], "sheet_pre": beat_pre, "sheet_post": beat_post, "sheet_out": func(): return [_shot_box(((_me_at(_own_base()) as Vector3) + _own_base().global_transform * _own_base().cell_pos(_heart())) * 0.5, 38.0, 760.0)],
			"text": "One down, but your **reactor** broke: no power for the guns. Stand up with {MAN}, go there and hold {FIX}.",
			"check": _reactor_up, "skip": func(): _own_base().set_module_hp.rpc(_reactor, _own_base().max_hp[_reactor]),
			"progress": func(): return _own_base().hp[_reactor] / (_own_base().max_hp[_reactor] * RUNS) if _reactor >= 0 else 0.0,
			"hint": "What burns or has no air where you stand comes first, then the reactor. The rest waits until they are gone.",
			"solve": func(): await _mend_at(_heart(), _reactor_up, 40.0), "limit": 100.0},
		{"id": "away", "enter": _fly_off, "text": "The last one flew too far out: **no gun reaches it**. Nothing is wrong. Wait near a gun until the arrow is back.",
			"check": _is_back, "solve": func(): await _stand_up(), "limit": 60.0},
		{"id": "last", "enter": _ask_shots, "text": "It is back. Follow the **arrow** to a gun and shoot it down.",
			"check": func(): return _raiders().is_empty(), "skip": _skip_down,
			"marker": func(): return _raider_at() if _at_gun() else null, "label": "RAIDER",
			"hint": "Out of this gun's reach? Stand up with {MAN}: the arrow names another.",
			"solve": func(): await _shoot_until(func(): return _raiders().is_empty(), 100.0), "limit": 130.0},
		{"id": "mend", "enter": _leave_hole, "text": "They are gone, **now** you mend. Stand up, go to the **hole** and hold {FIX}.",
			"check": _hole_shut, "skip": func(): _own_base().breaches = {},
			"hint": "While they shoot, a hole in another room is no order: they break parts faster than one person mends.",
			"solve": func(): await _mend_at(Interior.tiles(_own_base())[_hole][0], _hole_shut, 30.0), "limit": 90.0},
		{"id": "home", "sheet_only": true, "text": "", "enter": _friend_home, "sheet": 1.0, "sheet_hide": ["aim", "marks", "clock"],
			"sheet_pre": _friend_view, "sheet_post": func():
				sheet_cam_off()
				_pictured = true, "sheet_out": func(): return [{"box": [330, 215, 858, 512]}],
			"check": func(): return _pictured, "limit": 40.0},
		{"id": "end", "card": true, "title": "YOU GAIN TIME, NO MORE",
			"text": "Your friends read YOUR OUTPOST UNDER ATTACK wherever they are, and save it if they come home in time. If raiders get your Core all the same: you have 5 minutes from when it lies in **their** Outpost to bring it back."},
	].filter(func(st): return not st.get("sheet_only", false) or tut.sheet_shots != "")
