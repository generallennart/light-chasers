extends Node
## Scripted playtests: plays the game through real input events (keys and
## mouse, as a person would) and measures how easy the controls are.
## Run: godot --path . -- --offline --bots=4 --playtest=pilot [--shots=/tmp/pt]
## Prints "[playtest] name: {...}" lines and "PLAYTEST DONE".

var arena: Node
var scenario := "pilot"
var shots := ""
var results := {}
var _shot_n := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--playtest="):
			scenario = a.trim_prefix("--playtest=")
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	_run.call_deferred()


func ctl() -> Node:
	return arena.controller


func me() -> Dictionary:
	return ctl().my()


func ship() -> Node:
	return arena.ships.get(me().get("ship", 0))


func target() -> Node:
	var s = ship()
	return arena.ships.get(s.target_id) if s else null


# --- Input, exactly as a person makes it ------------------------------------------

const CombatShip := preload("res://scripts/combat/combat_ship.gd")


func key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func tap(k: Key) -> void:
	key(k, true)
	await frames(2)
	key(k, false)


func _mouse_button(button: MouseButton, down: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = down
	e.position = get_viewport().get_visible_rect().size / 2.0
	return e


func click(button: MouseButton) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = get_viewport().get_visible_rect().size / 2.0
	Input.parse_input_event(e)
	await frames(2)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)


## Moves the mouse like a hand: total pixels spread over a time.
func mouse(total: Vector2, seconds: float) -> void:
	# Game time (so recorded clips with --write-movie keep the real pace).
	var el := 0.0
	var sent := Vector2.ZERO
	while true:
		var k := clampf(el / seconds, 0.0, 1.0)
		var e := InputEventMouseMotion.new()
		e.relative = total * k - sent
		sent = total * k
		if OS.has_environment("PT_DEBUG"):
			print("[mouse] rel %s stick %s" % [e.relative, ctl().stick])
		e.position = get_viewport().get_visible_rect().size / 2.0
		Input.parse_input_event(e)
		if k >= 1.0:
			break
		await get_tree().process_frame
		el += get_process_delta_time()
	await frames(2)   # let the last event land before anyone reads the result


## Game time in ms: a cloud machine draws 2 to 5 frames a second and the match
## then runs slower than the wall clock.
func ms() -> int:
	return int(Engine.get_physics_frames() * 1000 / Engine.physics_ticks_per_second)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func shot(tag: String) -> void:
	if shots == "":
		return
	await RenderingServer.frame_post_draw
	_shot_n += 1
	get_viewport().get_texture().get_image().save_png("%s_%02d_%s.png" % [shots, _shot_n, tag])


func report(name: String, data: Dictionary) -> void:
	results[name] = data
	print("[playtest] %s: %s" % [name, JSON.stringify(data)])


# --- Measures ---------------------------------------------------------------------

## Angle (degrees) between where the pose should point and where it points.
func pose_error() -> float:
	var s = ship()
	var t = target()
	if s == null or t == null:
		return 180.0
	var want: Basis = s.los_basis(s.global_position, t.global_position, s.global_basis.y) * Basis.from_euler(ctl().pilot_face())
	return rad_to_deg(want.get_rotation_quaternion().angle_to(s.global_basis.get_rotation_quaternion()))


func nose_error() -> float:
	var s = ship()
	var t = target()
	if s == null or t == null:
		return 180.0
	return rad_to_deg((-s.global_basis.z).angle_to(t.global_position - s.global_position))


func dist() -> float:
	return ship().global_position.distance_to(target().global_position)


## How level the pilot camera is (1 = horizon flat).
func cam_level() -> float:
	var cam: Camera3D = ctl()._split._cams[0] if ctl()._split_on() else ctl()._camera
	return cam.global_basis.x.dot(Vector3.UP)


## Seconds until cond() holds (or the limit).
func time_until(cond: Callable, limit: float) -> float:
	var t0 := ms()
	while (ms() - t0) / 1000.0 < limit:
		if cond.call():
			return (ms() - t0) / 1000.0
		await get_tree().physics_frame
	return -1.0


# --- Scenarios --------------------------------------------------------------------

func _run() -> void:
	# The loading cover pauses the match (loading_screen._hold_match) until it lifts:
	# act only once the match runs, or clicks land on the cover.
	# The cover may come up a few frames after the match starts: wait for it to go.
	var t0 := Time.get_ticks_msec()
	while (get_tree().paused or LoadingScreen.active != null) and Time.get_ticks_msec() - t0 < 900000:   # a cold cache on a slow machine
		await get_tree().process_frame
	print("[playtest] loading cover off, frame %d" % Engine.get_frames_drawn())
	await wait(2.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(0.5)
	if ship() == null:
		print("PLAYTEST FAIL: no ship")
		get_tree().quit(1)
		return
	print("[playtest] mouse mode %d, seat %s, ship %s, fps %d" % [Input.mouse_mode, me().get("seat", ""), ship().display_name(), Engine.get_frames_per_second()])
	match scenario:
		"idle":   # sits at the helm and lets things happen (clips from the victim's seat)
			var secs := 60.0
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--idle-secs="):
					secs = float(a.trim_prefix("--idle-secs="))
			await wait(secs)
		"pilot":
			await pilot()
		"shift_spam":
			await shift_spam()
		"shift_boost":
			await shift_boost()
		"space_hold":
			await space_hold()
		"stick_clip":
			var cap := func(n: int):
				for i in n:
					await shot("f")
					await wait(0.15)
			await cap.call(4)
			await mouse(Vector2(-180, 0), 0.3)
			await cap.call(24)
			await mouse(Vector2(0, -150), 0.3)
			await cap.call(8)
			await mouse(Vector2(0, 150), 0.3)
			await cap.call(10)
		"keys_galaxy":
			await keys_galaxy()
		"keys_arena":
			await keys_arena()
		"keys_jump":
			await keys_jump()
		"vision_clip":
			ctl().show_stick_trace = true
			# 1. One short drag, then hands off: the pull holds, then fades.
			await wait(1.0)
			await mouse(Vector2(-130, 0), 0.3)
			await wait(4.0)
			# 2. Drag out and straight back: the turn stops dead.
			await mouse(Vector2(160, -60), 0.35)
			await wait(0.6)
			await mouse(Vector2(-160, 60), 0.35)
			await wait(2.5)
			# 3. A full U-turn: one long drag held out there, then a second.
			await mouse(Vector2(-260, 0), 0.5)
			await wait(3.0)
			await mouse(Vector2(-200, 0), 0.4)
			await wait(4.0)
		"uturn":
			await uturn()
		"stick":
			await stick_test()
		"corvette":
			await tap(KEY_4)
			await wait(1.5)
			print("[playtest] now flying %s" % ship().display_name())
			await pilot()
		"fight":
			await fight(false)
		"fight_corvette":
			await tap(KEY_4)
			await wait(1.5)
			await fight(false)
		"fight_nolock":
			await fight(true)
		"approach":
			await approach()
		"boost_hook":
			await boost_hook()
		"stance":
			await stance()
		"loop":
			await loop()
		"ring":
			await ring()
		"ring_clip":
			await ring_clip()
		"views":
			await click(MOUSE_BUTTON_RIGHT)
			key(KEY_D, true)
			for v in 3:
				await wait(2.5)
				await shot("view%d_locked" % Clarity.view)
				await tap(KEY_F2)
			key(KEY_D, false)
			await click(MOUSE_BUTTON_RIGHT)
			for v in 3:
				await wait(2.0)
				await shot("view%d_free" % Clarity.view)
				await tap(KEY_F2)
			# Gunner seat while the pilot (a bot here) flies.
			await tap(KEY_2)
			await wait(2.0)
			await shot("gunner_view%d" % Clarity.view)
		"inside":
			await tap(Keybinds.key("man"))
			await wait(1.5)
			await shot("stood_up")
			key(KEY_W, true)
			await wait(1.5)
			key(KEY_W, false)
			await mouse(Vector2(400, 0), 0.6)
			await wait(0.5)
			await shot("walked")
			await tap(Keybinds.key("man"))
			await wait(1.0)
			report("inside", {"walk": me().get("walk", 0), "seat": me().get("seat", "")})
			await shot("seat_again")
		"clip":
			# Frames for a short clip: lock, circle, show a broadside, go over.
			var cap := func(n: int):
				for i in n:
					await shot("f")
					await wait(0.12)
			await cap.call(6)
			await click(MOUSE_BUTTON_RIGHT)
			await cap.call(10)
			key(KEY_D, true)
			await cap.call(20)
			await mouse(Vector2(520, 0), 0.6)
			await cap.call(16)
			key(KEY_D, false)
			key(KEY_Q, true)
			await cap.call(14)
			key(KEY_Q, false)
			await tap(KEY_R)
			await cap.call(14)
		"survive":
			await survive(false)
		"survive_dodge":
			await survive(true)
		"gunner":
			await tap(KEY_2)
			await wait(1.5)
			await gunner()
		"whole", "whole_gun":
			var w: RefCounted = load("res://scripts/dev/whole_fight.gd").new()
			w.pt = self
			await w.run(scenario == "whole_gun")
		"whole_ram":
			var w: RefCounted = load("res://scripts/dev/whole_fight.gd").new()
			w.pt = self
			await w.ram()
		"trip":
			var w: RefCounted = load("res://scripts/dev/whole_fight.gd").new()
			w.pt = self
			var trip: RefCounted = load("res://scripts/dev/solo_trip.gd").new()
			trip.pt = self
			trip.wf = w
			RenderingServer.render_loop_enabled = false
			await trip.run()
			RenderingServer.render_loop_enabled = true
		"tour":
			var w: RefCounted = load("res://scripts/dev/whole_fight.gd").new()
			w.pt = self
			await w.tour()
		"answers":
			var w: RefCounted = load("res://scripts/dev/whole_fight.gd").new()
			w.pt = self
			await w.answers()
		"lock_cam":
			await lock_cam()
		"volleys":
			await volleys()
		"lock_around":
			await lock_around()
		"kill_cam":
			await kill_cam()
		"lock_clip":
			await lock_clip()
		"gunner_pov":
			arena.request_seat(ship().ship_id, "gun1")
			await wait(1.5)
			await gunner_pov()
	print("PLAYTEST DONE ", JSON.stringify(results))
	get_tree().quit(0)


## A newcomer: right click to lock, then hold one key at a time.
func pilot() -> void:
	await shot("start")
	# 1. Lock on with one right click; how long until the nose is on it?
	await click(MOUSE_BUTTON_RIGHT)
	await frames(3)
	var locked: bool = ctl().pilot_locked()
	var t_face: float = await time_until(func(): return pose_error() < 8.0, 15.0)
	report("lock", {"locked": locked, "target": target().display_name() if target() else "", "face_s": t_face, "dist": roundi(dist())})
	await shot("locked")
	# 2. Hold D for 10 s: circle the target.
	var s = ship()
	var t = target()
	var start_dir: Vector3 = (s.global_position - t.global_position).normalized()
	var hold0: float = s.hold_range
	var worst_pose := 0.0
	var worst_range := 0.0
	var levels := 1.0
	key(KEY_D, true)
	var t0 := ms()
	var swept := 0.0
	var prev := start_dir
	while (ms() - t0) < 10000:
		await get_tree().physics_frame
		if not is_instance_valid(t) or not t.alive:
			break
		var d: Vector3 = (s.global_position - t.global_position).normalized()
		swept += rad_to_deg(prev.angle_to(d))
		prev = d
		if (ms() - t0) > 2000:
			worst_pose = maxf(worst_pose, pose_error())
		worst_range = maxf(worst_range, absf(dist() - hold0) / hold0)
		levels = minf(levels, absf(cam_level() - 0.0) if false else 1.0 - absf(cam_level()))
		if (ms() - t0) > 5000 and (ms() - t0) < 5100:
			await shot("orbit")
	key(KEY_D, false)
	report("orbit_D_10s", {"swept_deg": roundi(swept), "worst_pose_deg_after_2s": snappedf(worst_pose, 0.1), "worst_range_dev": snappedf(worst_range, 0.01), "cam_level_min": snappedf(levels, 0.01)})
	# 3. Hold Q for 5 s: over the top.
	var el0: float = rad_to_deg(asin(clampf((s.global_position - t.global_position).normalized().y, -1, 1)))
	key(KEY_Q, true)
	await wait(5.0)
	key(KEY_Q, false)
	var el1: float = rad_to_deg(asin(clampf((s.global_position - t.global_position).normalized().y, -1, 1)))
	report("over_Q_5s", {"elev_from": roundi(el0), "elev_to": roundi(el1), "pose_err": snappedf(pose_error(), 0.1), "cam_level": snappedf(1.0 - absf(cam_level()), 0.01)})
	await shot("over")
	# 4. Show a broadside: mouse 520 px right over 0.6 s.
	await mouse(Vector2(520, 0), 0.6)
	var t_side: float = await time_until(func(): return pose_error() < 8.0, 15.0)
	t_side += 0.6
	report("broadside", {"face": ctl().face_name(ctl().pilot_face()), "settle_s": t_side})
	await shot("broadside")
	# 5. Hold W until 100 m closer, let go: does the new range hold?
	var r0 := dist()
	key(KEY_W, true)
	var t_close: float = await time_until(func(): return dist() < r0 - 100.0, 20.0)
	key(KEY_W, false)
	var r1 := dist()
	await wait(4.0)
	report("closer_W_100m", {"range_from": roundi(r0), "seconds": t_close, "range_to": roundi(r1), "after_4s": roundi(dist())})
	# 6. R: nose back on.
	await tap(KEY_R)
	var t_nose: float = await time_until(func(): return pose_error() < 8.0, 15.0)
	report("reset_R", {"settle_s": t_nose, "face": ctl().face_name(ctl().pilot_face())})
	# 7. Let go and fly free: A for 3 s turns left, level horizon.
	await click(MOUSE_BUTTON_RIGHT)
	await frames(3)
	var yaw0: float = s.global_rotation.y
	key(KEY_A, true)
	await wait(3.0)
	key(KEY_A, false)
	await wait(1.0)
	var roll: float = rad_to_deg(s.global_basis.x.dot(Vector3.UP))
	report("free_A_3s", {"unlocked": not ctl().pilot_locked(), "yaw_turned_deg": roundi(rad_to_deg(wrapf(s.global_rotation.y - yaw0, -PI, PI))), "roll_tilt": snappedf(roll, 0.1), "cam_level": snappedf(1.0 - absf(cam_level()), 0.01)})
	await shot("free")
	# 8. Stick: drag 150 px left; the ship turns left and stops by itself.
	var y0: float = s.global_rotation.y
	await mouse(Vector2(-150, 0), 0.3)
	var pull: float = ctl().stick.length()
	await wait(4.0)
	var turned: float = rad_to_deg(wrapf(s.global_rotation.y - y0, -PI, PI))
	report("stick_drag", {"pull": snappedf(pull, 0.01), "turned_left_deg": roundi(turned), "stick_after_4s": snappedf(ctl().stick.length(), 0.01),
		"still_turning_deg_s": snappedf(rad_to_deg(absf(s.ang_velocity.y)), 0.1)})
	# 9. Guard: drag out and straight back: the pull must end at the centre
	# (first let the step-8 pull fade, or its leftover counts as "back").
	await time_until(func(): return ctl().stick == Vector2.ZERO, 10.0)
	await mouse(Vector2(200, -120), 0.25)
	await mouse(Vector2(-200, 120), 0.25)
	var back: float = ctl().stick.length()
	await wait(1.5)
	report("stick_back", {"stick_after_return": snappedf(back, 0.02), "turn_rate_after_1_5s": snappedf(rad_to_deg(s.ang_velocity.length()), 0.1), "pass": back < 0.05})


func hp_sum(s: Node) -> float:
	var n := 0.0
	for h in s.hp:
		n += h
	return n + s.shield_hp


## Is the ship on the pilot's screen?
func on_screen(p: Vector3) -> bool:
	var cam: Camera3D = ctl()._split._cams[0] if ctl()._split_on() else ctl()._camera
	if cam.is_position_behind(p):
		return false
	var sp := cam.unproject_position(p)
	var size: Vector2 = ctl()._split._subs[0].get_visible_rect().size if ctl()._split_on() else get_viewport().get_visible_rect().size
	return Rect2(Vector2.ZERO, size).has_point(sp)


## A newcomer in a fight against a moving dummy: lock, hold D to circle,
## click whenever the pilot guns are ready. nolock: the same newcomer
## without lock-on, chasing with the mouse (aim straight at it, crude hand).
## Film of the way in: locked on from --start-gap=M, W held for --pt-secs=N. Says when
## the guns reach and how my own ship flew (+ = ahead).
func approach() -> void:
	var s = ship()
	var foe = arena.ships[arena._nearest_enemy(s.team, s.global_position)]
	s.target_id = foe.ship_id
	await click(MOUSE_BUTTON_RIGHT)
	await wait(0.5)
	var secs := 20.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pt-secs="):
			secs = float(a.trim_prefix("--pt-secs="))
	print("[playtest] CLIP FROM %d" % Engine.get_frames_drawn())
	var rows := []
	var t := 0.0
	var reach := -1.0
	key(KEY_W, true)
	while t < secs and is_instance_valid(foe) and foe.alive and s.alive:
		await get_tree().process_frame
		t += get_process_delta_time()
		var gap := dist() if target() != null else -1.0
		if reach < 0.0 and gap <= s.weapon_reach():
			reach = t
		if rows.size() <= int(t):
			rows.append([roundi(gap), snappedf(-s.velocity.dot(foe.global_position.direction_to(s.global_position)), 0.1)])
	await shot("w_held")
	key(KEY_W, false)
	if shots != "":
		await wait(1.0)
		await shot("w_let_go")
		key(KEY_S, true)
		await wait(1.0)
		await shot("s_held")
		key(KEY_S, false)
	print("[playtest] CLIP TO %d" % Engine.get_frames_drawn())
	report("approach", {"ship": s.display_name(), "vs": foe.display_name() if is_instance_valid(foe) else "dead", "locked": ctl().pilot_locked(), "reach_m": roundi(s.weapon_reach()), "in_reach_s": snappedf(reach, 0.1), "metres_and_own_speed_each_s": rows})


func fight(nolock: bool) -> void:
	var s = ship()
	if not nolock:
		await click(MOUSE_BUTTON_RIGHT)
	else:
		s.target_id = arena._nearest_enemy(s.team, s.global_position)
	await wait(0.5)
	var t = target()
	var dealt := 0.0
	var prev_hp := hp_sum(t)
	var volleys := 0
	var seen := 0
	var frames_n := 0
	var t0 := ms()
	# Game seconds (--pt-secs=N, default 40): with --fixed-fps and
	# --write-movie the clip then really holds N seconds of fight.
	var secs := 40.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pt-secs="):
			secs = float(a.trim_prefix("--pt-secs="))
	var game_t := 0.0
	key(KEY_D, true)
	while game_t < secs:
		await get_tree().physics_frame
		game_t += 1.0 / Engine.physics_ticks_per_second
		if not is_instance_valid(t) or not t.alive:
			break
		frames_n += 1
		var now_hp := hp_sum(t)
		dealt += maxf(0.0, prev_hp - now_hp)
		prev_hp = now_hp
		if on_screen(t.global_position):
			seen += 1
		if nolock:
			# Hand on the mouse: push the aim toward the target, 6 px a frame max.
			var cam: Camera3D = ctl()._split._cams[0]
			var sp: Vector2 = cam.unproject_position(t.global_position) - ctl()._split._subs[0].get_visible_rect().size / 2.0
			if cam.is_position_behind(t.global_position):
				sp = Vector2(400, 0)
			var e := InputEventMouseMotion.new()
			e.relative = sp.limit_length(6.0)
			Input.parse_input_event(e)
		if s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
			await click(MOUSE_BUTTON_LEFT)
			volleys += 1
		if (ms() - t0) > 20000 and (ms() - t0) < 20100:
			await shot("fight")
	key(KEY_D, false)
	# A kill ends the fight but not the clip: 5 s more show the ship die.
	if not is_instance_valid(t) or not t.alive:
		for k in 5 * Engine.physics_ticks_per_second:
			await get_tree().physics_frame
	report("fight_nolock" if nolock else "fight", {"ship": s.display_name(), "vs": t.display_name() if is_instance_valid(t) else "dead",
		"damage": roundi(dealt), "killed": not is_instance_valid(t) or not t.alive, "volleys": volleys,
		"target_on_screen": snappedf(float(seen) / maxf(frames_n, 1), 0.01), "secs": snappedf((ms() - t0) / 1000.0, 0.1)})


## Screen point of a module of a ship on the first card that shows it.
func card_point(t: Node, m: int):
	var sv = ctl()._split
	for c in sv.cards.size():
		if sv.cards[c] == t:
			var i: int = c + 1
			var cam: Camera3D = sv._cams[i]
			var p: Vector3 = t.global_transform * t.cell_pos(m)
			if cam.is_position_behind(p):
				return null
			var rect: Rect2 = sv._rects[i]
			return rect.position + cam.unproject_position(p) * (rect.size / sv._subs[i].get_visible_rect().size)
	return null


func move_mouse_to(p: Vector2, seconds: float) -> void:
	var from := get_viewport().get_mouse_position()
	var t0 := ms()
	while true:
		var k := clampf((ms() - t0) / 1000.0 / seconds, 0.0, 1.0)
		Input.warp_mouse(from.lerp(p, k))
		var e := InputEventMouseMotion.new()
		e.position = from.lerp(p, k)
		Input.parse_input_event(e)
		if k >= 1.0:
			break
		await get_tree().process_frame


## A newcomer gunner: waits for VOLLEY READY, points at the enemy reactor
## (the yellow diamond) on the big card and clicks.
func gunner() -> void:
	var s = ship()
	await wait(1.0)
	print("[playtest] gunner seat %s, mouse mode %d" % [me().get("seat", ""), Input.mouse_mode])
	var sv = ctl()._split
	var t = sv.cards[0] if not sv.cards.is_empty() else null
	if t == null:
		report("gunner", {"error": "no card"})
		return
	var reactor: int = t.types.find("reactor")
	var dealt := 0.0
	var prev_hp := hp_sum(t)
	var volleys := 0
	var first := -1.0
	var hovered_ok := 0
	var t0 := ms()
	var seat: String = me().seat
	while (ms() - t0) < 40000:
		await get_tree().physics_frame
		if not is_instance_valid(t) or not t.alive:
			break
		var now_hp := hp_sum(t)
		dealt += maxf(0.0, prev_hp - now_hp)
		prev_hp = now_hp
		if s.seat_full_charge(seat) >= 1.0:
			var m: int = reactor if t.hp[reactor] > 0.0 else t.hp.find(t.hp.max())
			var p = card_point(t, m)
			if p == null:
				continue
			await move_mouse_to(p, 0.4)
			await frames(2)
			if sv.hover_ship == t:
				hovered_ok += 1
			if volleys == 0:
				first = (ms() - t0) / 1000.0
				await shot("gunner_aim")
			await click_here(MOUSE_BUTTON_LEFT)
			volleys += 1
	report("gunner", {"vs": t.display_name() if is_instance_valid(t) else "dead", "damage": roundi(dealt), "volleys": volleys,
		"hover_on_tile": hovered_ok, "first_shot_s": first, "killed": not is_instance_valid(t) or not t.alive})


## A gunner in the view over the gun (G 21:37: aim freely, click to fire):
## moves the mouse toward the lead point on the enemy reactor like a hand
## (at most 8 px a frame), clicks when the volley is ready and the aim is
## close. Game time (--pt-secs, default 40), 5 s more after a kill.
func gunner_pov() -> void:
	var s = ship()
	Clarity.gun_pov = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(1.0)
	var seat: String = me().get("seat", "")
	print("[playtest] gunner_pov seat %s" % seat)
	var t = arena.ships.get(s.target_id)
	if t == null or not t.alive:
		for id in arena.ships:
			if arena.ships[id].team != s.team and arena.ships[id].alive:
				t = arena.ships[id]
	if t == null:
		report("gunner_pov", {"error": "no enemy"})
		return
	var secs := 40.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pt-secs="):
			secs = float(a.trim_prefix("--pt-secs="))
	var speed := 0.0
	for i in s.types.size():
		if s.seat_of[i] == seat and Defs.MODULES[s.types[i]].has("weapon"):
			speed = Clarity.speed(Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon])
			break
	var game_t := 0.0
	var volleys := 0
	var dealt := 0.0
	var prev_hp := hp_sum(t)
	var sens: float = ctl().AIM_SENS
	while game_t < secs:
		await get_tree().physics_frame
		game_t += 1.0 / Engine.physics_ticks_per_second
		if not is_instance_valid(t) or not t.alive or not is_instance_valid(s) or not s.alive:
			break   # (our own ship can die too: the clip then shows it)
		var now_hp := hp_sum(t)
		dealt += maxf(0.0, prev_hp - now_hp)
		prev_hp = now_hp
		var r: int = t.types.find("reactor")
		var m: int = r if r >= 0 and t.hp[r] > 0.0 else t.hp.find(t.hp.max())
		var aim_p: Vector3 = t.global_transform * t.cell_pos(m)
		var turret: Vector3 = ctl()._turret_pos(s, seat)
		if speed > 0.0:
			aim_p += (t.velocity - s.velocity) * (turret.distance_to(aim_p) / speed)
		var ld: Vector3 = (s.global_basis.inverse() * (aim_p - turret)).normalized()
		var want_yaw := atan2(-ld.x, -ld.z)
		var want_pitch := asin(clampf(ld.y, -1.0, 1.0))
		var dy := wrapf(want_yaw - ctl()._aim_yaw, -PI, PI)
		var dp: float = want_pitch - ctl()._aim_pitch
		var e := InputEventMouseMotion.new()
		e.relative = Vector2(-dy / sens, -dp / sens).limit_length(8.0)
		Input.parse_input_event(e)
		if s.seat_full_charge(seat) >= 1.0 and absf(dy) + absf(dp) < 0.03:
			await click(MOUSE_BUTTON_LEFT)
			volleys += 1
	if not is_instance_valid(t) or not t.alive or not is_instance_valid(s) or not s.alive:
		for k in 5 * Engine.physics_ticks_per_second:
			await get_tree().physics_frame
	report("gunner_pov", {"vs": t.display_name() if is_instance_valid(t) else "dead", "damage": roundi(dealt),
		"volleys": volleys, "killed": not is_instance_valid(t) or not t.alive})


func click_here(button: MouseButton) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = true
	e.position = get_viewport().get_mouse_position()
	Input.parse_input_event(e)
	await frames(2)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)


## Small ship against a big one: lock, circle, fire when ready, for 60 s or
## until the ship dies. dodge: a player who reverses the circle (A <-> D)
## whenever the INCOMING warning shows, a simple learnable skill.
func survive(dodge: bool) -> void:
	var s = ship()
	var name: String = s.display_name()
	await click(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	var t = target()
	var t_name: String = t.display_name() if t else "none"
	var parts0 := 0
	if t:
		for h in t.hp:
			parts0 += 1 if h > 0.0 else 0
	var dealt := 0.0
	var prev_hp := hp_sum(t) if t else 0.0
	var volleys := 0
	var dir := KEY_D
	var was_incoming := false
	var reversals := 0
	key(dir, true)
	var t0 := ms()
	var died := -1.0
	while (ms() - t0) < 60000:
		await get_tree().physics_frame
		if not is_instance_valid(s) or not s.alive or ship() != s:
			died = (ms() - t0) / 1000.0
			break
		if not is_instance_valid(t) or not t.alive:
			break
		var now_hp := hp_sum(t)
		dealt += maxf(0.0, prev_hp - now_hp)
		prev_hp = now_hp
		if dodge:
			var inc: bool = ctl()._fx.incoming_text() != ""
			if inc and not was_incoming:
				key(dir, false)
				dir = KEY_A if dir == KEY_D else KEY_D
				key(dir, true)
				reversals += 1
			was_incoming = inc
		if s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
			await click(MOUSE_BUTTON_LEFT)
			volleys += 1
		if (ms() - t0) > 8000 and (ms() - t0) < 8100:
			await shot("survive")
	key(dir, false)
	var parts1 := 0
	if is_instance_valid(t):
		for h in t.hp:
			parts1 += 1 if h > 0.0 else 0
	report("survive_dodge" if dodge else "survive", {"ship": name, "vs": t_name, "alive_s": died if died >= 0.0 else 60.0,
		"damage": roundi(dealt), "parts_destroyed": parts0 - parts1, "volleys": volleys, "reversals": reversals})


## Autopilot (G 2026-12-09): locked on, the ship holds the current
## distance; the pilot stands up and the autopilot keeps holding it. Then,
## not locked on, it keeps the current movement.
func stance() -> void:
	var s = ship()
	await click(MOUSE_BUTTON_RIGHT)
	await wait(0.5)
	var t = target()
	var out := {}
	await wait(6.0)
	var d0: float = s.global_position.distance_to(t.global_position)
	await wait(6.0)
	out["seated_drift_m"] = roundi(absf(s.global_position.distance_to(t.global_position) - d0))
	await shot("hold_seated")
	await tap(Keybinds.key("man"))   # stand up: the autopilot flies on
	var d1: float = s.global_position.distance_to(t.global_position)
	await wait(15.0)
	out["autopilot_on"] = not s.autopilot.is_empty()
	out["autopilot_mode"] = "distance" if s.autopilot.has("lock") else ("movement" if s.autopilot.has("hold_vel") else "none")
	out["autopilot_err_m"] = roundi(absf(s.global_position.distance_to(t.global_position) - d1)) if is_instance_valid(t) else -1
	await shot("hold_autopilot")
	report("stance", out)


## Free roll: U, then pull the mouse back steadily. Does the ship loop?
## Guard for the aim ring (vision 28 Dec, specs/aim-ring-plan.md): hard pulls up and
## down in free flight; the whole ring stays in the picture, steadily in its middle.
func ring() -> void:
	var s = ship()
	var out := {"cut": 0, "worst": 0.0, "steady_worst": 0.0, "frames": 0, "on_row": 0, "on_ship": 0, "nose_up": 0.0, "nose_down": 0.0, "view_faster_deg_s": 0.0}
	var rows := []
	var half := get_viewport().get_visible_rect().size.y * 0.5
	var last := Vector2.INF
	var calm := 0.0
	for leg: float in [1.0, -1.0, 1.0]:
		var t := 0.0
		var held := 0.0
		while t < 9.0 and held < 1.6:   # to nearly straight up or down, then a rest there
			var nose := rad_to_deg(asin(clampf(-Smooth.xf(s).basis.z.y, -1.0, 1.0)))
			var there: bool = nose * leg > (75.0 if leg > 0.0 else 70.0)
			held += get_process_delta_time() if there or held > 0.0 else 0.0
			if held <= 0.0:
				var e := InputEventMouseMotion.new()
				e.relative = Vector2(0, -14.0 * leg)
				Input.parse_input_event(e)
			elif ctl().stick != Vector2.ZERO:
				ctl().stick_drag(-ctl().stick * ctl().STICK_PX)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var dt := get_process_delta_time()
			t += dt
			var cam: Camera3D = ctl()._split._cams[0] if ctl()._split_on() else ctl()._camera
			var fwd: Vector3 = -Smooth.xf(s).basis.z
			var q: Vector3 = cam.global_basis.inverse() * fwd
			var y := q.y / maxf(-q.z, 0.01) / tan(deg_to_rad(cam.fov) * 0.5)
			nose = rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))
			var view := rad_to_deg(asin(clampf(-cam.global_basis.z.y, -1.0, 1.0)))
			out.frames += 1
			out.nose_up = maxf(out.nose_up, nose)
			out.nose_down = minf(out.nose_down, nose)
			out.worst = maxf(out.worst, absf(y))
			if absf(y) * half + 54.0 > half:
				out.cut += 1
			if half - y * half - 54.0 < half * 0.26 + 24.0:   # the row of warnings at the top (body_warn)
				out.on_row += 1
			var now := Vector2(nose, view)
			calm = calm + dt if last != Vector2.INF and absf(nose - last.x) < 2.0 * dt else 0.0
			if calm > 0.8:
				out.steady_worst = maxf(out.steady_worst, absf(y))
				# The inner circle over your own ship (what you dive at must show).
				var inv := cam.global_transform.affine_inverse() * Smooth.xf(s)
				var top := -INF
				for at: Vector3 in ctl().ship_marks(s):
					var c: Vector3 = inv * at
					top = maxf(top, c.y / maxf(-c.z, 0.1) / tan(deg_to_rad(cam.fov) * 0.5))
				out.over_ship = snappedf(minf(out.get("over_ship", INF), y - top), 0.01)
				if (y - top) * half < 15.0:
					out.on_ship += 1
			if last != Vector2.INF:
				out.view_faster_deg_s = maxf(out.view_faster_deg_s, (absf(view - last.y) - absf(nose - last.x)) / maxf(dt, 0.001))
			last = now
			if out.frames % 6 == 0:
				rows.append([roundi(nose), roundi(view), snappedf(y, 0.01)])
		await shot("ring_%s" % ("up" if leg > 0.0 else "down"))
	for k: String in ["worst", "steady_worst", "nose_up", "nose_down", "view_faster_deg_s"]:
		out[k] = snappedf(out[k], 0.01)
	print("[playtest] ring nose, view, ring height: ", rows)
	out["pass"] = out.cut == 0 and out.on_row == 0 and out.on_ship == 0 and out.steady_worst < 0.62 and out.nose_up > 60.0 and out.nose_down < -60.0
	report("ring", out)


const AT_BASE := 999.0   # ring_clip: the nose goes after the base itself

## Clip of the same ring: --ring-at=planet (a climb beside it) | base (a dive onto the
## Outpost, then out again) | ground (a run along a planet) | fight (20 degrees down at a
## ship, no lock, for the test lab). The mouse goes after a set nose angle, or the thing
## itself. With --galaxy, but for the fight.
func ring_clip() -> void:
	var over: Node3D = null
	var s = ship()
	var g = arena.galaxy
	var sys: int = g.system_of(s.global_position) if g != null else 0
	var at := "planet"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ring-at="):
			at = a.trim_prefix("--ring-at=")
	var plan := []   # [s, nose angle wanted]
	if at == "fight":
		s.target_id = arena._nearest_enemy(s.team, s.global_position)
		over = target()
		s.global_position = over.global_position + Vector3(0, 190, 520)
		s.global_basis = Basis.looking_at(Vector3(0, 0, -1))
		plan = [[1.0, 0.0], [12.0, AT_BASE]]
	elif at in ["planet", "ground"]:
		var best: Array = []
		for b in g.phenomena._body_by_sys.get(sys, []):
			if best.is_empty() or b[3] == "planet" and (best[3] != "planet" or b[1] > best[1]):
				best = b
		print("[playtest] beside ", best[3], " r ", best[1], " of ", g.phenomena._body_by_sys.get(sys, []).map(func(b): return b[3]))
		var side := Vector3(1, 0, 0)
		s.global_position = best[0] + side * (float(best[1]) + 350.0)
		s.global_basis = Basis.looking_at(Vector3(-0.35, 0, -1).normalized())
		plan = [[2.0, 0.0], [5.0, 35.0], [9.0, 70.0], [11.0, 0.0], [13.0, 0.0]]
		if at == "ground":
			s.global_position = best[0] + Vector3(0, float(best[1]) + 380.0, 0)
			s.global_basis = Basis.looking_at(Vector3(0, 0, -1))
			plan = [[1.0, 0.0], [5.0, -20.0], [10.0, -12.0], [12.0, 0.0]]
	else:
		var base: Node = null
		for id in arena.ships:
			var b: Node = arena.ships[id]
			if b.design.get("base", false) and arena.same_space(b, s) and (base == null or b.global_position.distance_to(s.global_position) < base.global_position.distance_to(s.global_position)):
				base = b
		over = base
		print("[playtest] over ", base.display_name(), " r ", base.radius, " at ", roundi(base.global_position.distance_to(s.global_position)))
		s.global_position = base.global_position + Vector3(0, 480, 480)
		s.global_basis = Basis.looking_at(Vector3(0, 0, -1))
		plan = [[1.0, 0.0], [8.0, AT_BASE], [10.0, 0.0], [11.0, 0.0]]
	s.velocity = -s.global_basis.z * 30.0
	ctl()._set_heading_from(s)
	ctl()._chase_snap = true
	print("[playtest] CLIP FROM %d" % Engine.get_frames_drawn())
	key(KEY_W, true)
	var t := 0.0
	for leg in plan:
		while t < leg[0]:
			await get_tree().process_frame
			t += get_process_delta_time()
			var nose := rad_to_deg(asin(clampf(-s.global_basis.z.y, -1.0, 1.0)))
			var want: float = leg[1]
			if want == AT_BASE:
				want = rad_to_deg(asin(s.global_position.direction_to(over.global_position).y))
			var e := InputEventMouseMotion.new()
			var pull := clampf((want - nose) * 0.03 - rad_to_deg(s.ang_velocity.dot(s.global_basis.x)) * 0.012, -0.7, 0.7)
			e.relative = Vector2(0, clampf((-pull - ctl().stick.y) * ctl().STICK_PX, -12.0, 12.0))
			if at == "fight" and leg[1] == AT_BASE:
				var to: Vector3 = s.global_basis.orthonormalized().inverse() * s.global_position.direction_to(over.global_position)
				var turn := clampf(rad_to_deg(atan2(to.x, -to.z)) * 0.03 + rad_to_deg(s.ang_velocity.dot(s.global_basis.y)) * 0.012, -0.7, 0.7)
				e.relative.x = clampf((turn - ctl().stick.x) * ctl().STICK_PX, -12.0, 12.0)
				if Engine.get_frames_drawn() % 30 == 0:
					click(MOUSE_BUTTON_LEFT)
			else:
				ctl().stick.x = 0.0
			Input.parse_input_event(e)
		await shot("clip_%d" % roundi(leg[0]))
	key(KEY_W, false)
	print("[playtest] CLIP TO %d" % Engine.get_frames_drawn())


func loop() -> void:
	var s = ship()
	await tap(KEY_U)
	var turned := 0.0
	var prev: Vector3 = -s.global_basis.z
	var upside := false
	var t0 := ms()
	while (ms() - t0) < 20000 and turned < 380.0:
		var e := InputEventMouseMotion.new()
		e.relative = Vector2(0, 5)
		Input.parse_input_event(e)
		await get_tree().physics_frame
		var f: Vector3 = -s.global_basis.z
		turned += rad_to_deg(prev.angle_to(f))
		prev = f
		if s.global_basis.y.y < -0.5 and not upside:
			upside = true
			await shot("loop_upside_down")
	report("loop", {"turned_deg": roundi(turned), "went_upside_down": upside, "secs": snappedf((ms() - t0) / 1000.0, 0.1)})


## Guard test for the free-flight stick (G 2026-12-11): a drag turns the
## ship that way and fades; dragging back ends the pull at the centre.
func stick_test() -> void:
	var s = ship()
	print("[playtest] stick start %s locked %s acro %s" % [ctl().stick, ctl().pilot_locked(), ctl().acro])
	var y0: float = s.global_rotation.y
	await mouse(Vector2(-150, 0), 0.3)
	var pull: float = ctl().stick.length()
	await wait(4.0)
	var turned: float = rad_to_deg(wrapf(s.global_rotation.y - y0, -PI, PI))
	report("stick_drag", {"pull": snappedf(pull, 0.01), "turned_left_deg": roundi(turned), "stick_after_4s": snappedf(ctl().stick.length(), 0.01),
		"turn_rate_deg_s": snappedf(rad_to_deg(s.ang_velocity.length()), 0.1)})
	await time_until(func(): return ctl().stick == Vector2.ZERO, 10.0)
	await mouse(Vector2(200, -120), 0.25)
	var out: float = ctl().stick.length()
	await mouse(Vector2(-200, 120), 0.25)
	var back: float = ctl().stick.length()
	await wait(2.0)
	report("stick_back", {"out": snappedf(out, 0.02), "after_return": snappedf(back, 0.02), "turn_rate_after_2s": snappedf(rad_to_deg(s.ang_velocity.length()), 0.1), "pass": back < 0.05 and out > 0.3})


## Clip captions (top centre) for review clips.
var _cap: Label
func caption(t: String) -> void:
	if _cap == null:
		var cl := CanvasLayer.new()
		cl.layer = 50
		add_child(cl)
		_cap = Label.new()
		_cap.add_theme_font_size_override("font_size", 26)
		_cap.add_theme_color_override("font_color", Color("f0e442"))
		_cap.add_theme_color_override("font_outline_color", Color.BLACK)
		_cap.add_theme_constant_override("outline_size", 8)
		_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_cap.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_cap.offset_top = 170
		_cap.offset_left = -600
		_cap.offset_right = 600
		cl.add_child(_cap)
	_cap.text = t
	print("[playtest] caption: ", t)


## Review clip (vision): every jump on SPACE in a galaxy; SHIFT cruises.
func keys_galaxy() -> void:
	var s = ship()
	var sk: Key = Keybinds.key("jump")
	var g = arena.get("galaxy")
	# --pt-star: the same review with a bright star right behind the ship
	# (clarity: the travel row must read over a white-hot disc).
	if g and "--pt-star" in OS.get_cmdline_user_args():
		var sl: Array = g.phenomena.stars(g.system(g.system_of(s.global_position)))
		if not sl.is_empty():
			var c: Vector3 = sl[0][0]
			var st: Dictionary = sl[0][1]
			var out := Vector3(1, 0.05, 0.3).normalized()
			s.global_position = c + out * (maxf(float(st.heat), float(st.r)) * 1.25 + 600.0)
			s.velocity = Vector3.ZERO
			s.look_at(c, Vector3.UP)
	# Out of the star's well so the emergency jump can start.
	var lift := 0
	while g and g.emergency_allowed(s).begins_with("Too deep") and lift < 40 and not "--pt-star" in OS.get_cmdline_user_args():
		lift += 1
		s.global_position += Vector3.UP * 5000.0
		s.velocity = Vector3.ZERO
	caption("Away from a jump point: the row says SPACE hold = emergency jump")
	await wait(3.0)
	caption("A short tap does nothing here (a normal jump needs a jump point)")
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(2.5)
	caption("Holding SPACE: the bar fills, then the emergency jump starts")
	key(sk, true)
	await wait(1.2)
	key(sk, false)
	await wait(3.0)
	caption("Tap SPACE again: cancel")
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(2.0)
	caption("SHIFT held, no fight: cruise")
	key(KEY_W, true)
	key(Keybinds.key("cruise"), true)
	await wait(4.0)
	key(Keybinds.key("cruise"), false)
	key(KEY_W, false)
	await wait(2.0)
	# At a jump point: SPACE is the normal jump.
	var home: int = g.system_of(s.global_position)
	var to: int = g.system(home).links[0]
	var gate: Vector3 = g.jump_point(home, to)
	s.global_position = gate + Vector3(0, 0, 60)
	s.velocity = Vector3.ZERO
	await wait(1.0)
	caption("At a jump point: tap SPACE = jump to the next system")
	await wait(2.0)
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(4.0)
	caption("Tap again: cancel")
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(2.0)
	report("keys_galaxy", {"pass": true})


## Review clip (vision): one tap of SPACE at a jump point, all the way to
## the next system.
func keys_jump() -> void:
	var s = ship()
	var g = arena.get("galaxy")
	var home: int = g.system_of(s.global_position)
	var to: int = g.system(home).links[0]
	s.global_position = g.jump_point(home, to) + Vector3(0, 0, 60)
	s.velocity = Vector3.ZERO
	await wait(1.5)
	caption("At a jump point: one tap of SPACE")
	await wait(1.5)
	var sk: Key = Keybinds.key("jump")
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	var arrived := false
	for n in 80:   # game time (movie writer runs slower than the clock)
		await wait(0.5)
		if g.system_of(s.global_position) != home:
			arrived = true
			break
	caption("Arrived: %s" % g.system(g.system_of(s.global_position)).name if arrived else "no jump")
	await wait(4.0)
	report("keys_jump", {"pass": arrived, "to": g.system(g.system_of(s.global_position)).name})


## Review clip (vision): an arena fight; SHIFT boosts, SPACE hops; a ship
## that cannot boost shows the greyed reason (and it lights when pressed).
func keys_arena() -> void:
	var s = ship()
	caption("In a fight: SHIFT = boost, SPACE = emergency jump (2 km)")
	await wait(3.0)
	caption("SHIFT held: BOOSTING")
	key(KEY_W, true)
	key(Keybinds.key("cruise"), true)
	await wait(3.0)
	key(Keybinds.key("cruise"), false)
	await wait(1.5)
	key(KEY_W, false)
	# Take the boost away: every thruster's charge out, so the reason shows.
	caption("A ship that cannot boost: the SHIFT line is greyed with the reason")
	var gone := []
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["thruster", "booster"]:
			gone.append(i)
	for i in gone:
		s.hp[i] = 0.0
	await wait(3.0)
	await shot("no_boost")
	caption("Pressing SHIFT anyway lights the line")
	key(Keybinds.key("cruise"), true)
	await wait(1.0)
	key(Keybinds.key("cruise"), false)
	await wait(2.5)
	report("keys_arena", {"pass": true, "parts_off": gone.size()})


## Guard test (all jumps on SPACE): a tap away from a jump point starts
## nothing; holding SPACE starts the emergency jump; a tap cancels it.
func space_hold() -> void:
	var s = ship()
	var sk: Key = Keybinds.key("jump")
	var why_jump: String = arena.jump_allowed(s) if arena.has_method("jump_allowed") else "?"
	var g = arena.get("galaxy")
	var why_e: String = g.emergency_allowed(s) if g else "no galaxy"
	# Spawn may sit in a star's well: step out along "up" until allowed,
	# so the hold path is really exercised.
	var lift := 0
	while g and why_e.begins_with("Too deep") and lift < 40:
		lift += 1
		s.global_position += Vector3.UP * 5000.0
		s.velocity = Vector3.ZERO
		why_e = g.emergency_allowed(s)
	await wait(0.5)
	why_jump = arena.jump_allowed(s) if arena.has_method("jump_allowed") else "?"
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(0.5)
	var tap_charge: float = s.jump_charge
	await shot("space_line")
	key(sk, true)
	await wait(1.2)
	key(sk, false)
	await wait(0.3)
	await shot("emergency_charging")
	await wait(0.5)
	var held_charge: float = s.jump_charge
	var emergency: bool = s.has_meta("jump_emergency")
	key(sk, true)
	await wait(0.15)
	key(sk, false)
	await wait(0.5)
	var after_cancel: float = s.jump_charge
	report("space_hold", {"jump_allowed": why_jump, "emergency_allowed": why_e, "tap_charge": tap_charge, "held_charge": snappedf(held_charge, 0.001), "emergency": emergency,
		"after_tap_cancel": after_cancel, "note": s.jump_note,
		"pass": (why_jump == "" or tap_charge == 0.0) and (why_e != "" or (held_charge > 0.0 and emergency)) and after_cancel == 0.0})


## Guard test (v0.15 one key): in a fight (any arena without a galaxy)
## holding Shift boosts, never cruises; letting go ends the boost.
func shift_boost() -> void:
	var s = ship()
	var ck: Key = Keybinds.key("cruise")
	key(KEY_W, true)
	await wait(6.0)
	var normal: float = s.velocity.length()
	key(ck, true)
	await wait(0.6)
	var on: bool = s.boosting
	var cruised: bool = s.cruise
	await wait(2.4)
	var fast: float = s.velocity.length()
	key(ck, false)
	await wait(0.6)
	var off: bool = not s.boosting
	key(KEY_W, false)
	report("shift_boost", {"ship": s.display_name(), "shift_boost": s.shift_boost, "boosting_held": on, "cruised": cruised, "normal": roundi(normal), "held_3s": roundi(fast),
		"off_after_release": off, "pass": on and off and not cruised and fast > normal * 1.05})


## Guard test (G 2026-12-11: "you can spam click space to gain endless
## speed", now the cruise key): hold cruise 20 s for the honest top speed,
## then tap it for 30 s; tapping must never beat holding, and after letting
## go the ship must come back down to its normal top speed.
func shift_spam() -> void:
	var s = ship()
	var ck: Key = Keybinds.key("cruise")
	key(KEY_W, true)
	await wait(6.0)
	var normal: float = s.velocity.length()
	key(ck, true)
	await wait(20.0)
	var held: float = s.velocity.length()
	key(ck, false)
	await wait(8.0)
	var after_hold: float = s.velocity.length()
	var top := 0.0
	var t0 := ms()
	while ms() - t0 < 30000:
		key(ck, true)
		await wait(0.12)
		key(ck, false)
		await wait(0.12)
		top = maxf(top, s.velocity.length())
	await wait(8.0)
	var after_spam: float = s.velocity.length()
	key(KEY_W, false)
	report("shift_spam", {"normal": roundi(normal), "held_20s": roundi(held), "after_hold_8s": roundi(after_hold), "spam_top": roundi(top),
		"after_spam_8s": roundi(after_spam), "pass": top <= held * 1.05 + 1.0 and after_spam <= normal * 1.3 + 1.0})


## How many 150 px drags a 180 degree turn takes (vision: more than ~4 reads
## as rowing), and how long A/D takes for the same turn.
func uturn() -> void:
	var s = ship()
	var yaw0: float = s.global_rotation.y
	var drags := 0
	var t0 := ms()
	var turned := 0.0
	var prev: float = yaw0
	while turned < 175.0 and drags < 30:
		await mouse(Vector2(-150, 0), 0.25)
		drags += 1
		# A person drags again when the turn has slowed to a crawl.
		var t1 := ms()
		while ms() - t1 < 4000:
			await get_tree().physics_frame
			turned += rad_to_deg(absf(wrapf(s.global_rotation.y - prev, -PI, PI)))
			prev = s.global_rotation.y
			if ctl().stick.length() < 0.15 or turned >= 175.0:
				break
	var drag_s := (ms() - t0) / 1000.0
	await wait(3.0)
	# Same turn on A/D.
	prev = s.global_rotation.y
	turned = 0.0
	key(KEY_A, true)
	t0 = ms()
	while turned < 180.0 and ms() - t0 < 30000:
		await get_tree().physics_frame
		turned += rad_to_deg(absf(wrapf(s.global_rotation.y - prev, -PI, PI)))
		prev = s.global_rotation.y
	key(KEY_A, false)
	report("uturn", {"ship": s.display_name(), "drags_150px": drags, "drag_secs": snappedf(drag_s, 0.1), "ad_secs": snappedf((ms() - t0) / 1000.0, 0.1)})


## Vision's boost clip from a real pilot seat with lock view (weapons, v0.15):
## lock a target, chase it, boost, a Wasp behind hooks us, we boost against
## the line until it tears. Run with --my-ship=Lancer --enemy-ship=Ranger
## --bots=3 --start-gap=260 [--write-movie].
func boost_hook() -> void:
	var s = ship()
	await click(MOUSE_BUTTON_RIGHT)
	await frames(3)
	key(KEY_W, true)
	await wait(4.0)
	s.set_meta("dev_boost", true)
	await wait(1.0)
	s.set_meta("dev_boost", false)
	await wait(1.0)
	var b: Basis = s.global_basis
	var d := DesignLib.get_design("Wasp")
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": 1, "design": "Wasp", "design_data": d, "slot": 0, "pos": s.global_position + b.z * 30.0 - b.x * 50.0, "yaw": s.global_rotation.y})
	await frames(3)
	var w = arena.ships[id]
	w.velocity = s.velocity
	var bite := 0
	var best := INF
	for i in s.types.size():
		if Defs.family(s.types[i]) == "hull":
			var dd: float = (s.global_transform * s.cell_pos(i)).distance_to(w.global_position)
			if dd < best:
				best = dd
				bite = i
	ShipSystems.hook_latch(w, "", s, bite, arena)
	await wait(1.2)
	report("hooked", {"held": ShipSystems.held_by(s, arena), "line": ShipSystems.shift_line(s, arena)})
	s.set_meta("dev_boost", true)
	var limit := get_tree().create_timer(9.0)
	while w.hook_on != "" and limit.time_left > 0.0:
		await frames(1)
	report("tear", {"torn": w.hook_on == "", "strain": w.hook_strain})
	await wait(4.0)
	s.set_meta("dev_boost", false)
	key(KEY_W, false)
	await wait(1.0)


## --- Lock camera guard ---------------------------------------------------------
## Both ships are put where the case wants them each tick (nobody steers), then
## the pilot locks on with a right click. Run at 1280x720, once per ship:
##   -- --offline --test-mode --lab-enemy-count=1 --bots=3 --my-ship=Vanguard --playtest=lock_cam [--shots=P]
## Prints LOCK CAM PASS / FAIL.
var _pin := {}   # {at, dir (you -> target), dist, yaw (broadside)}


func _physics_process(_delta: float) -> void:
	if _pin.is_empty() or ship() == null:
		return
	var foe = arena.ships.get(_pin.foe)
	if foe == null:
		return
	var b: Basis = ship().los_basis(Vector3.ZERO, _pin.dir, Vector3.FORWARD)
	var mine: Basis = ship().los_basis(Vector3.ZERO, _pin.nose, Vector3.FORWARD) if _pin.has("nose") else b
	ship().global_transform = Transform3D(mine * Basis(Vector3.UP, _pin.yaw), _pin.at)
	foe.global_transform = Transform3D(b, _pin.at + _pin.dir * _pin.dist)
	for s in [ship(), foe]:
		s.velocity = Vector3.ZERO


func _pin_start() -> void:
	var foe := 0
	for id in arena.ships:
		if arena.ships[id].team != ship().team and foe == 0:
			foe = id
	_pin = {"foe": foe, "at": ship().global_position, "dir": Vector3.FORWARD, "dist": 2000.0, "yaw": 0.0}


## Your ship's apparent size (its radius over camera distance and lens).
func _own_size() -> float:
	var cam: Camera3D = ctl()._split._cams[0]
	return ship().radius / cam.global_position.distance_to(ship().global_position) / tan(deg_to_rad(cam.fov) * 0.5)


func _own_rect() -> Rect2:
	var r = ctl()._pilot_hud._ship_rect(ship(), ctl()._pilot_hud._view())
	return r if r != null else Rect2()


## Does the hull itself (each part's outline, not the box round the ship) lie
## over this piece of the screen? A tilted ship's box has big empty corners.
func _hull_over(area: Rect2) -> bool:
	if not _own_rect().intersects(area):
		return false
	var hud = ctl()._pilot_hud
	var v: Array = hud._view()
	var zone := PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])
	var s = ship()
	for i in s.cells.size():
		if s.hp[i] <= 0.0:
			continue
		var h: Vector3 = Vector3(s.sizes[i]) * s.CELL * 0.5
		var pts := PackedVector2Array()
		for k in 8:
			var p = hud._project(v, s.global_transform * AABB(s.cell_pos(i) - h, h * 2.0).get_endpoint(k))
			if p != null:
				pts.append(p)
		if pts.size() == 8 and not Geometry2D.intersect_polygons(Geometry2D.convex_hull(pts), zone).is_empty():
			return true
	return false


func lock_cam() -> void:
	var vs := get_viewport().get_visible_rect().size
	_pin_start()
	if arena.ships.get(_pin.foe) == null:
		print("LOCK CAM FAIL: no enemy ship")
		return
	await wait(2.0)
	var free := _own_size()
	var free_rect: Rect2 = _own_rect()
	await shot("free")
	# Where the view switches, from the bots' own fight distance (one knob).
	var pref: float = 0.0
	var in_m := 0.0
	var out_m := 0.0
	var foe = arena.ships[_pin.foe]
	if ctl().has_method("_pair_view"):
		pref = BotBrain.preferred_range(foe, ship())
		var d := 20.0
		while d < 900.0:
			var own_share: float = ctl()._pair_view(ship(), Smooth.pos(ship()) + Vector3.FORWARD * d, foe.radius, null).own
			var fight: bool = d <= pref * ctl().PAIR_FIGHT
			if d <= ctl().PAIR_FAR and own_share >= ctl().PAIR_IN or (d <= ctl().PAIR_FAR and fight and own_share >= ctl().PAIR_FIGHT_IN):
				in_m = d
			if d <= ctl().PAIR_FAR_OUT and own_share >= ctl().PAIR_OUT or (d <= ctl().PAIR_FAR_OUT and fight and own_share >= ctl().PAIR_FIGHT_OUT):
				out_m = d
			d += 1.0
	var edge := (in_m + out_m) * 0.5
	report("switch", {"you": ship().display_name(), "target": foe.display_name(), "radii_m": [roundi(ship().radius), roundi(foe.radius)], "bots_fight_at_m": roundi(pref), "in_m": in_m, "out_m": out_m})
	var cases := []
	var near: float = minf(in_m * 0.8, maxf(pref, 100.0)) if in_m > 0.0 else maxf(ship().radius * 4.0, ship().radius + foe.radius + 40.0)   # well inside the pair view
	for d in ([150.0, 200.0, 250.0, 350.0] if "--lock-near" in OS.get_cmdline_user_args() else [150.0, 200.0, 250.0, 350.0, 500.0, 660.0, 900.0]):
		for yaw in [0.0, PI / 2.0]:
			cases.append(["%dm_%s" % [d, "side" if yaw > 0.0 else "nose"], Vector3.FORWARD, d, yaw])
	if in_m > 75.0:
		cases.append(["75m_nose", Vector3.FORWARD, 75.0, 0.0])   # the lift over the gun bar
	cases.append(["close_nose", Vector3.FORWARD, near, 0.0])
	cases.append(["close_side", Vector3.FORWARD, near, PI / 2.0])
	for d in [150.0, 500.0]:
		cases.append(["%dm_above" % d, Vector3(0.05, 1, -0.05).normalized(), d, 0.0])
		cases.append(["%dm_below" % d, Vector3(0.05, -1, -0.05).normalized(), d, 0.0])
		cases.append(["%dm_behind" % d, Vector3(0.0, 0.1, 1).normalized(), d, 0.0])
	var bad := 0
	# The close view must hold through the whole band bots fight in.
	# A target many times your size never fits beside a ship you can still read
	# (Mosquito against the Lighthouse): then your ship wins, the view stays far.
	var giant: bool = foe.radius > ship().radius * 4.0
	if giant and in_m == 0.0:
		pass
	elif in_m < pref or out_m < pref * (1.0 + BotBrain.BAND_SHARE):
		bad += 1
		print("[playtest] BAD: the close view does not cover the bots' fight distance")
	if "--lock-hover" in OS.get_cmdline_user_args():
		cases = []   # only the switch
	for c in cases:
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		# Nose north first, so "behind" and "above" start out of view.
		_pin.merge({"dir": Vector3.FORWARD, "dist": 2000.0, "yaw": 0.0}, true)
		await wait(0.7)
		_pin.merge({"dir": c[1], "dist": c[2], "yaw": c[3]}, true)
		await wait(0.4)   # it comes into sight
		await click(MOUSE_BUTTON_RIGHT)
		# On the way there too: your ship in the picture and never behind the
		# gun bar (0.4 s to get clear of it), and there within 2.6 s.
		var there := 0.0
		var arrived := -1.0
		var behind_bar := 0
		var off := 0
		var at0: Vector2 = _own_rect().get_center()
		var jump := 0.0   # px your ship moved per s just as the camera came to rest: a jerk
		var moving := false
		var rested := 0.0
		while there < 2.0 or (arrived < 0.0 and there < 9.0):
			await get_tree().process_frame
			there += get_process_delta_time()
			var now_at: Rect2 = _own_rect()
			if there > 0.4 and _hull_over(ctl()._volley_bar.get_global_rect().grow_side(SIDE_TOP, 8.0)):
				behind_bar += 1
			if not Rect2(Vector2.ZERO, vs).grow(6.0).encloses(now_at):
				off += 1
			var going: bool = ctl().get("_back") == true
			rested = 0.0 if going or _just_faded() else rested + get_process_delta_time()
			if moving and rested > 0.0 and rested < 0.6:
				jump = maxf(jump, now_at.get_center().distance_to(at0) / maxf(get_process_delta_time(), 0.001))
			moving = moving or going
			at0 = now_at.get_center()
			if going:
				arrived = -1.0
			elif arrived < 0.0 and there > 0.2:
				arrived = there
		await wait(0.3)
		var pair: bool = ctl().get("_pair") == true
		var own: Rect2 = _own_rect()
		var why := []
		if arrived < 0.0 or arrived > 2.6:
			why.append("the camera takes too long to arrive")
		if behind_bar > 0:
			why.append("own ship behind the gun bar on the way, %d frames" % behind_bar)
		if jump > vs.y * 0.3:
			why.append("the picture jerks (%d px/s) as the camera comes to rest" % jump)
		if off > 0:
			why.append("own ship cut off on the way, %d frames" % off)
		if not ctl().pilot_locked():
			print("LOCK CAM FAIL: no lock (%s): foe visible %s, target %s, notice '%s'" % [c[0], arena.ships[_pin.foe].visible, ship().target_id, ctl()._notice.text])
			return
		if str(c[0]).begins_with("close") and not pair and not (giant and in_m == 0.0):
			why.append("no pair view up close")
		if pair:
			if own.size.x / vs.x < 0.06:
				why.append("own ship too small")
		else:
			if _own_size() < free * 0.9:
				why.append("own ship smaller than in free flight")
			var o := own.get_center() / vs
			if absf(o.x - 0.5) > 0.08 or o.y < 0.5 or o.y > 0.85:
				why.append("own ship not low centre")
		if not Rect2(Vector2.ZERO, vs).encloses(own):
			why.append("own ship cut off")
		var mark := Rect2()
		if Engine.get_process_frames() - Clarity.target_bracket_frame > 3:
			why.append("target off screen")
		else:
			var r := maxf(26.0, ctl()._split._tile_px(0, target()) * target().radius * 0.8)
			mark = Rect2(Clarity.target_at - Vector2(r, r), Vector2(r, r) * 2.0).merge(Clarity.target_label_rect)
			if not Rect2(Vector2.ZERO, vs).encloses(mark):
				why.append("bracket or name cut off")
		if ctl()._split._holders[1].visible and ctl()._split._rects[1].intersects(own):
			why.append("target window over your own ship")
		var bar: Rect2 = ctl()._volley_bar.get_global_rect()
		if _hull_over(bar.grow_side(SIDE_TOP, 20.0)):
			why.append("volley bar over your own ship")
		if mark.size.x > 0.0 and own.intersects(Clarity.target_label_rect):
			why.append("target name on your own ship")
		if not why.is_empty():
			bad += 1
		report(c[0], {"view": "pair" if pair else "far", "there_s": snappedf(arrived, 0.1), "rest_px": roundi(jump), "own_px": roundi(own.size.x), "size_vs_free": snappedf(_own_size() / free, 0.01), "own_at": str((own.get_center() / vs).snapped(Vector2(0.01, 0.01))), "mark": str(Rect2i(mark)), "bad": why})
		await shot(c[0])
	# A fight that hovers at the switch: no two switches within 4 s.
	var never: bool = giant and in_m == 0.0
	if never:
		edge = pref
	_pin.merge({"dir": Vector3.FORWARD, "yaw": 0.0, "dist": maxf(edge, 60.0)}, true)
	await wait(0.5)
	if not ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	var t := 0.0
	var last := -1.0
	var gap := INF
	var n := 0
	var cut := 0
	var was: bool = ctl().get("_pair") == true
	while t < 14.0 and edge > 0.0:
		_pin.dist = edge * (1.0 + 0.35 * sin(t * TAU / 2.0))
		await get_tree().process_frame
		t += get_process_delta_time()
		if not Rect2(Vector2.ZERO, vs).grow(6.0).encloses(_own_rect()):
			cut += 1   # your ship swings out of the picture during the change
		var now: bool = ctl().get("_pair") == true
		if now != was:
			if last >= 0.0:
				gap = minf(gap, t - last)
			last = t
			n += 1
			was = now
	var ok: bool = edge > 0.0 and n >= 1 and gap >= 3.9 and cut == 0
	if never:   # a giant target: no close view, so nothing may switch
		ok = n == 0 and cut == 0
	if not ok:
		bad += 1
	report("hover", {"edge_m": roundi(edge), "switches": n, "own_cut_off_frames": cut, "min_gap_s": snappedf(gap, 0.1) if n > 1 else -1, "ok": ok})
	print("LOCK CAM %s  %s  free %s" % ["PASS" if bad == 0 else "FAIL (%d)" % bad, ship().display_name(), free_rect.size.round()])


## Review clip: locked, a slow approach through the switch and back out.
func lock_clip() -> void:
	_pin_start()
	_pin.dist = 420.0
	await wait(2.0)
	await click(MOUSE_BUTTON_RIGHT)
	await wait(2.0)
	for leg in [[420.0, 110.0], [110.0, 420.0]]:
		var t := 0.0
		while t < 12.0:
			_pin.dist = lerpf(leg[0], leg[1], t / 12.0)
			await get_tree().process_frame
			t += get_process_delta_time()
	await wait(1.0)


## The camera after a kill (vision 2026-12-23: calm, never a swing). The locked
## target dies while you hold D (circling) for 2 s more. Cases:
##   rest    nobody steers: 3.5 s on the wreck (longer until a big ship's blast is over), then a slow way back;
##   steer   A pressed afresh 1 s after the kill: the wreck view ends at once;
##   relock  right click on the next enemy: the same;
##   fire    another enemy's shot is on its way to you: the same.
## In all of them the held D must not turn the ship, and the key row says so.
## Guard: -- --offline --test-mode --lab-enemy-count=5 --bots=3 --my-ship=Mosquito
##   --playtest=kill_cam [--kill-far] [--kill-side]; prints KILL CAM PASS / FAIL.
## Clip: add --kill-case=rest (or another) for that case alone, --kill-rocks
## for a dense belt round you (bright rocks sweeping past are what flashes).
func kill_cam() -> void:
	var args := OS.get_cmdline_user_args()
	_pin_start()
	var spot := _rocky_spot()   # bright rocks sweeping past are what flashes
	if "--kill-rocks" in args:   # the worst case for flashes: a dense belt all round (looks only)
		_belt(spot[0])
	var foes := []
	for id in arena.ships:
		if arena.ships[id].team != ship().team:
			foes.append(id)
	var bad := 0
	for how: String in ["rest", "steer", "relock", "fire"]:
		var only := ""
		for a in args:
			if a.begins_with("--kill-case="):
				only = a.trim_prefix("--kill-case=")
		if only != "" and only != how:
			continue
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		_pin = {"foe": foes.pop_front(), "at": spot[0], "dir": spot[1], "dist": 600.0 if "--kill-far" in args else 75.0,
			"yaw": 0.0}
		await wait(2.0)
		while ctl().get("_back") == true:   # letting go of the last one: the camera is still on its way
			await get_tree().process_frame
		if not await _kill_case(how):
			bad += 1
	print("KILL CAM %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))


func _kill_case(how: String) -> bool:
	var foe = arena.ships[_pin.foe]
	arena.controller._call("lock_target", [ship().ship_id, foe.ship_id])
	await click(MOUSE_BUTTON_RIGHT)   # nose on it: the click locks what the nose points at
	await wait(0.3)
	var why := []
	var yaw := PI * 0.6 if "--kill-side" in OS.get_cmdline_user_args() else 0.0
	# The change of view as you lock on is as calm as the way back.
	var lock_worst := 0.0
	var lt := 0.0
	var ldt := get_process_delta_time()
	var lcam: Camera3D = ctl()._split._cams[0]
	var lq := lcam.global_basis.get_rotation_quaternion()
	# The guns do not wait for the camera: a click half a second into the
	# swing fires at the locked ship (close cases; far is out of reach).
	var near: bool = not "--kill-far" in OS.get_cmdline_user_args()
	var pressed := false
	var swinging := false
	var shot_after := -1.0
	var hits := Vector2i.ZERO   # hits, shots of that volley
	var old: Array = arena._proj_nodes.keys()
	while lt < 3.0 or (lt < 8.0 and ctl().get("_back") == true):
		await get_tree().process_frame
		lt += ldt
		if near and lt > 0.2 and not pressed:
			pressed = true
			swinging = ctl().get("_back") == true or ctl()._split._fade.visible
			old = arena._proj_nodes.keys()
			Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, true))
		if pressed and lt > 0.8:
			Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, false))
		if pressed and not ctl()._fx._batch.is_empty():
			hits = hits.max(Vector2i(ctl()._fx._batch.hits, ctl()._fx._batch.shots))
		if pressed and shot_after < 0.0:
			for id in arena._proj_nodes:
				if not old.has(id) and int(arena._proj_nodes[id].get_meta("owner", 0)) == ship().ship_id:
					shot_after = lt - 0.2
					# At the locked ship, give or take a big ship's scatter.
					var v: Vector3 = arena._proj_nodes[id].get_meta("vel")
					if rad_to_deg(v.angle_to(foe.global_position - ship().global_position)) > 12.0:
						why.append("the shot does not go for the locked ship")
		_pin.yaw = yaw * clampf((lt - 1.0) / 1.8, 0.0, 1.0)   # (after the shot: fixed guns point ahead)
		var lq2 := lcam.global_basis.get_rotation_quaternion()
		if not _just_faded():
			lock_worst = maxf(lock_worst, rad_to_deg(lq.angle_to(lq2)) / maxf(ldt, 0.001))
		lq = lq2
		ldt = get_process_delta_time()
	if near and ctl().has_method("pair_blend") and not swinging:
		why.append("no change of view to fire in")
	if near and (shot_after < 0.0 or shot_after > 0.6):
		why.append("the guns waited for the camera")
	if lock_worst > 44.0:
		why.append("the camera turns too fast as you lock on")
	if not ctl().pilot_locked() or target() != foe:
		why.append("not locked on the right ship")
	if not "--no-key" in OS.get_cmdline_user_args():
		key(KEY_D, true)
	await wait(0.5)
	_pin = {}
	for i in foe.types.size():
		if Defs.family(foe.types[i]) == "reactor":
			foe.hp[i] = 0.0
	foe._check_destroyed(arena)
	var cam: Camera3D = ctl()._split._cams[0]
	var q := cam.global_basis.get_rotation_quaternion()
	var nose: Vector3 = -ship().global_basis.z
	var held_turn := 0.0
	var turned := 0.0
	var t := 0.0
	var worst := 0.0
	var turns := [0.0, 0.0, 0.0]   # your ship's own turn in the last frames, deg/s
	var over := 0.0       # deg/s above what the case allows
	var left_at := -1.0   # s after the kill when the wreck view ended
	var acted := false
	var said := false
	var cut := 0
	var vs := get_viewport().get_visible_rect().size
	var line := []
	var sec := 0.0
	var shot_at: Node = null
	var was_dt := get_process_delta_time()
	var nose0 := nose
	while t < 11.0:
		await get_tree().process_frame
		var dt := was_dt   # (this signal comes before the frame: what moved, moved in the last one)
		was_dt = get_process_delta_time()
		t += dt
		if how != "rest" and t > 1.0 and not acted:
			acted = true
			match how:
				"steer":
					key(KEY_D, false)
					key(KEY_A, true)
				"relock":
					click(MOUSE_BUTTON_RIGHT)
				"fire":
					shot_at = _fake_shot()
		if t > 2.0:
			key(KEY_D, false)
			if t > 2.5:
				key(KEY_A, false)
				if shot_at != null:
					arena._proj_nodes.erase(-77)
					shot_at.queue_free()
					shot_at = null
		var q2 := cam.global_basis.get_rotation_quaternion()
		var w := rad_to_deg(q.angle_to(q2)) / maxf(dt, 0.001) if not _just_faded() else 0.0
		q = q2
		var n2: Vector3 = -ship().global_basis.z
		var by := rad_to_deg(nose.angle_to(n2))
		nose = n2
		turned += by
		if t < 1.0:
			held_turn = rad_to_deg(nose0.angle_to(n2))   # net: let go of the pin, she rocks a little
			said = said or (ctl().has_method("waiting_keys") and ctl().waiting_keys(["move_left", "move_right"]) == "D")
		worst = maxf(worst, w)
		sec = maxf(sec, w)
		var top := (60.0 if how == "steer" else 40.0)
		turns.pop_front()
		turns.append(by / maxf(dt, 0.001))
		over = maxf(over, w - maxf(top + 2.0, turns.max() + 22.0))
		if left_at < 0.0 and ctl().get("_back") == true:
			left_at = t
		if not Rect2(Vector2.ZERO, vs).grow(6.0).encloses(_own_rect()):
			cut += 1
		if int(t * 2.0) != int((t - dt) * 2.0):
			line.append(roundi(sec))
			sec = 0.0
	if over > 1.5:   # (deg/s; frame times at 4 fps are not exact)
		why.append("the camera turns too fast")
	if held_turn > 8.0:
		why.append("the held key turned the ship")
	if not said:
		why.append("the key row does not say let go of D")
	if ctl().waiting_keys(["move_left", "move_right"]) != "" if ctl().has_method("waiting_keys") else true:
		why.append("D still waits after it was let go")
	var blast := ArtFx.blast_of(ctl()._kill_id)   # the view stays until a big ship's great blast is over
	var due := 1.0 if how != "rest" else (3.5 if blast.is_empty() else maxf(3.5, ArtFx.burn_secs(blast) + ctl().BLAST_LOOK_FOE))
	if left_at < due - 0.1 or left_at > due + 0.6:
		why.append("wreck view ended at %.1f s, not %.1f" % [left_at, due])
	if ctl().get("_back") == true:
		why.append("the way back never ends")
	if cut > 0:
		why.append("your ship cut off in %d frames" % cut)
	report(how, {"lock_deg_s": roundi(lock_worst), "shot_after_s": snappedf(shot_after, 0.01), "volley": "%d/%d hit" % [hits.x, hits.y], "worst_deg_s": roundi(worst), "over": snappedf(over, 0.1), "deg_s_per_half_s": line, "left_wreck_s": snappedf(left_at, 0.1), "held_key_turned_deg": roundi(held_turn), "ship_turned_deg": roundi(turned), "bad": why})
	return why.is_empty()


## The new view was just put under the old one, which fades out: no turn.
func _just_faded() -> bool:
	return ctl().get("cut_frame") != null and Engine.get_process_frames() - ctl().cut_frame <= 2


## A dense belt round a place (looks only).
func _belt(at: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var more := []
	while more.size() < 110:
		var a := rng.randf_range(0.0, TAU)
		var far := rng.randf_range(80.0, 330.0)
		more.append([at + Vector3(cos(a) * far, rng.randf_range(-0.35, 0.35) * far, sin(a) * far), rng.randf_range(7.0, 15.0)])
	WorldArt.populate_rocks(arena, more, "common", 3)


## Hits of single volleys at a locked ship that holds still 75 m ahead, each
## fired 0.3 s after the lock click (so into the camera's swing), or with
## --settled once the camera rests. --volleys=N (20). To compare two builds.
func volleys() -> void:
	var n := 20
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--volleys="):
			n = int(a.trim_prefix("--volleys="))
	var settled := "--settled" in OS.get_cmdline_user_args()
	_pin_start()
	_pin.dist = 75.0
	if "--kill-rocks" in OS.get_cmdline_user_args():
		var spot := _rocky_spot()
		_belt(spot[0])
		_pin.merge({"at": spot[0], "dir": spot[1]}, true)
	await wait(2.0)
	var foe = arena.ships[_pin.foe]
	var shots := 0
	var hits := 0
	var off := 0.0
	var fired := 0.0
	var line := []
	for k in n:
		Supply.fill_all(ship())
		while ship().seat_full_charge("helm") < 1.0:
			await get_tree().process_frame
		for i in foe.hp.size():
			foe.hp[i] = foe.max_hp[i] if "max_hp" in foe else foe.hp[i]
		await click(MOUSE_BUTTON_RIGHT)
		await wait(2.5 if settled else 0.3)
		var old: Array = arena._proj_nodes.keys()
		Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, true))
		var t := 0.0
		var got := Vector2i.ZERO
		var mine := 0
		var was: Dictionary = ctl()._fx._batch
		while t < 1.6:
			await get_tree().process_frame
			t += get_process_delta_time()
			if t > 0.3:
				Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, false))
			for id in arena._proj_nodes:
				if not old.has(id) and int(arena._proj_nodes[id].get_meta("owner", 0)) == ship().ship_id:
					old.append(id)
					mine += 1
					fired += 1.0
					off += rad_to_deg((arena._proj_nodes[id].get_meta("vel") as Vector3).angle_to(foe.global_position - ship().global_position))
			var b: Dictionary = ctl()._fx._batch
			if not b.is_empty() and not is_same(b, was):
				got = got.max(Vector2i(b.hits, b.shots))
		shots += got.y
		hits += got.x
		line.append("%d/%d" % [got.x, got.y])
		print("[playtest] volley %d: %d/%d hit, %d fired, fps %d" % [k + 1, got.x, got.y, mine, Engine.get_frames_per_second()])
		await click(MOUSE_BUTTON_RIGHT)   # let go: the next lock swings again
	report("volleys", {"hits": hits, "shots": shots, "off_nose_deg": snappedf(off / maxf(fired, 1.0), 0.01), "each": " ".join(line)})


## Clip: locking on to a target 50 deg off, behind you and above you, among
## rocks. --no-fade: the camera turns all the way instead of fading over.
func lock_around() -> void:
	_pin_start()
	var spot := _rocky_spot()
	_belt(spot[0])
	if "--no-fade" in OS.get_cmdline_user_args():
		ctl().fade_angle = 999.0
	var d: Vector3 = spot[1]
	for c in [["50 deg off", d.rotated(Vector3.UP, 0.87)], ["behind", (-d + Vector3.UP * 0.1).normalized()], ["above", (Vector3.UP + d * 0.05).normalized()]]:
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		_pin = {"foe": _pin.foe, "at": spot[0], "dir": d, "dist": 2000.0, "yaw": 0.0}
		await wait(3.5)
		_pin.dir = c[1]
		_pin.nose = d   # you keep looking ahead
		_pin.dist = 150.0
		await wait(1.0)
		print("[playtest] lock %s, frame %d" % [c[0], Engine.get_process_frames()])
		await click(MOUSE_BUTTON_RIGHT)
		await wait(5.0)
		if "--lock-one" in OS.get_cmdline_user_args():
			return


## A shot of another enemy, 200 m out and coming at you (only what the HUD's
## incoming warning reads).
func _fake_shot() -> MeshInstance3D:
	var by := 0
	for id in arena.ships:
		if arena.ships[id].team != ship().team and arena.ships[id].alive:
			by = id
	var m := MeshInstance3D.new()
	arena.add_child(m)
	m.position = ship().global_position + Vector3(200, 0, 0)
	for kv in {"rel": arena.REL_ENEMY, "vel": Vector3(-100, 0, 0), "weapon": "laser", "owner": by, "col": Color.WHITE}:
		m.set_meta(kv, {"rel": arena.REL_ENEMY, "vel": Vector3(-100, 0, 0), "weapon": "laser", "owner": by, "col": Color.WHITE}[kv])
	arena._proj_nodes[-77] = m
	return m


## Where the camera has the most bright rocks to sweep past on its way back:
## the sun behind you as you look at the target (dir), many rocks beyond you
## within 300 m, 35 m of free space round you and the target 75 m ahead.
func _rocky_spot() -> Array:
	var dir := Vector3.FORWARD
	for l in arena.find_children("*", "DirectionalLight3D", true, false):
		if l.visible and l.light_energy > 0.2:
			dir = (-l.global_basis.z * Vector3(1, 0, 1)).normalized()
			break
	var best: Vector3 = ship().global_position
	var most := -1.0
	var rocks: Array = arena.rocks_near(Vector3.ZERO, ship().system)
	for x in range(-600, 601, 40):
		for z in range(-600, 601, 40):
			var p := Vector3(x, 0, z)
			var n := 0.0
			var free := true
			for rk in rocks:
				var c: Vector3 = rk[0]
				var gap := minf(c.distance_to(p), c.distance_to(p + dir * 75.0)) - float(rk[1])
				if gap < 35.0:
					free = false
					break
				if (c - p).normalized().dot(dir) > -0.2 and gap < 300.0:
					n += pow(float(rk[1]) / c.distance_to(p), 2.0)
			if free and n > most:
				most = n
				best = p
	print("[playtest] rocky spot %s looking %s, rocks fill %.2f" % [best, dir, most])
	return [best, dir]
