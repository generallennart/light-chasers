extends "res://scripts/tutorial/lesson.gd"
## Act 5, PIRATES. A pirate scout comes for your cargo: lock on (RMB), your
## new laser fires straight ahead (hold LMB), break its cockpit. Then the
## pirate buoy that called it: a shield on its front, so you fly round to its
## bare side (A/D while locked on) and break it. After that the match is
## simply yours (free play).
##
## Real pirates (team 8, flown by the normal bots), only weakened: their
## cockpits and cores are soft, and while you learn nothing of yours drops
## below a third (a mock fight you can't lose, vision 2026-12-09).

const PIRATE := 8
const SCOUT := {
	"name": "Pirate scout", "category": "Pirates", "size": "S",
	"note": "Flight School: a lone pirate with two cheap lasers and no armour.",
	"layers": {0: [
		"lp. lp",
		"h H h ",
		"= * = ",
	]},
}
## Stationary (no thrusters, so it never turns): one shield guards its front.
const BUOY := {
	"name": "Pirate buoy", "category": "Pirates", "size": "S",
	"note": "Flight School: a pirate signal buoy, shield on its front, its power core at the back, no guns.",
	"layers": {0: [
		"h Sf+ h ",
		"h + + h ",
		"h + + h ",
		". H h . ",
		". * h . ",
	]},
}
const FLOOR := 0.35

var _volley0 := 0


func _spawn_pirate(role: String, design: Dictionary, pos: Vector3, yaw: float, soft := 0.4) -> Node:
	var s := spawn(role, PIRATE, design, pos, yaw, false)
	if s:
		s.set_meta("tutorial_pirate", true)   # bots: hold 200 m, never flee (weapons hooks)
		for fam in ["helm", "reactor"]:
			for i in parts(s, fam):
				s.hp[i] = s.hp[i] * soft
	return s


## A point `dist` ahead of your ship (level with it), turned by `angle`.
func _ahead(dist: float, angle := 0.0) -> Vector3:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	f = f.normalized().rotated(Vector3.UP, angle)
	return s.global_position + f * dist


## Like _ahead, but turned until no rock is near the point.
func _clear_spot(dist: float, angle: float) -> Vector3:
	for k in 12:
		var a := angle + (0.35 * ((k + 1) / 2) * (1 if k % 2 == 0 else -1) if k > 0 else 0.0)
		var p := _ahead(dist, a)
		var ok := true
		for r in arena.rocks:
			if (r[0] as Vector3).distance_to(p) < float(r[1]) + 90.0:
				ok = false
				break
		if ok:
			return p
	return _ahead(dist, angle)


func _face_me(from: Vector3) -> float:
	var d: Vector3 = my_ship().global_position - from
	return atan2(-d.x, -d.z)


## A first fight: the scout weaves, but no faster than a new pilot can follow.
const SCOUT_SPEED := 14.0

func before_simulate(s: Node) -> void:
	if s == ship_of("scout") and not tut.free_play and _dist_to("scout") < 200.0:
		s.velocity = (s.velocity as Vector3).limit_length(SCOUT_SPEED)
	if s != my_ship() or tut.act != 4:
		return
	if tut.free_play:
		s.remove_meta("tutorial_guns")   # from here on it is a ship like any other
		return
	s.set_meta("tutorial_guns", true)
	# Mock fight: nothing of yours drops below a third while you learn.
	for i in s.types.size():
		if not s.ghost[i] and s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * FLOOR:
			s.set_module_hp.rpc(i, s.max_hp[i] * FLOOR)


func _dist_to(role: String) -> float:
	var s := my_ship()
	var d := ship_of(role)
	return s.global_position.distance_to(d.global_position) if s and d else INF


func _locked_on(role: String) -> bool:
	var s := my_ship()
	var d := ship_of(role)
	return s != null and d != null and ctl().pilot_locked() and s.target_id == d.ship_id


func _dead(role: String) -> bool:
	var d = arena.ships.get(ids.get(role, -1))
	return d == null or not is_instance_valid(d) or not d.alive


func _mark(role: String) -> Variant:
	var d := ship_of(role)
	return d.global_position if d and d.alive else null


func _off_nose(role: String) -> float:
	var s := my_ship()
	var d := ship_of(role)
	if s == null or d == null:
		return 0.0
	return rad_to_deg((-d.global_basis.z).angle_to(s.global_position - d.global_position))


## Your ship's declared target tile: shots that point close to it are
## steered onto it (the game's own aim help).
func _aim_at_part(role: String, family: String) -> void:
	var d := ship_of(role)
	var s := my_ship()
	var i := first_part(d, family)
	if d and s and i >= 0:
		s.target_id = d.ship_id
		s.target_module = i


func _part_mark(role: String) -> Variant:
	var d := ship_of(role)
	var s := my_ship()
	if d == null or not d.alive or s == null or s.target_module < 0 or s.target_id != d.ship_id:
		return _mark(role)
	return part_world(d, s.target_module)


func _health(role: String) -> float:
	var d := ship_of(role)
	return d.health_fraction() if d else 0.0


func _spawn_scout() -> void:
	var p := _clear_spot(520.0, 0.5)
	_spawn_pirate("scout", SCOUT, p, _face_me(p))


func _spawn_buoy() -> void:
	var p := _clear_spot(95.0, -0.4)   # near: at 170 m the starter laser missed the 6 m buoy more often than not
	var b := _spawn_pirate("buoy", BUOY, p, _face_me(p))
	# It can't break before you've flown round it (stray hits, splash).
	if b:
		b.set_meta("tutorial_safe", true)


func _arm_buoy() -> void:
	var b := ship_of("buoy")
	if b:
		b.remove_meta("tutorial_safe")
		# Soft from behind: a couple of volleys break it, whichever block
		# they hit first (brain, heart or the plating round them).
		for i in b.types.size():
			if Defs.family(b.types[i]) in ["helm", "reactor"]:
				b.set_module_hp.rpc(i, b.max_hp[i] * 0.15)
			elif Defs.family(b.types[i]) != "shield":
				b.set_module_hp.rpc(i, minf(b.hp[i], b.max_hp[i] * 0.3))
	_aim_at_part("buoy", "reactor")


func skip_to_here() -> void:
	pass


func steps() -> Array:
	return [
		{"id": "pirates", "card": true, "title": "PIRATES",
			"enter": _spawn_scout,
			"text": "A pirate scout is coming for your cargo. Your new laser is your only gun. Pirates attack anyone, anywhere: that's why ships carry guns."},
		{"id": "lock", "text": "{RIGHT CLICK} locks on to the **pirate**. Your ship then keeps its nose on it.",
			"check": func(): return _locked_on("scout") or _dead("scout"),
			"marker": func(): return _mark("scout"), "label": "PIRATE",
			"hint": "Point roughly at it with the mouse and right-click.",
			"solve": func(): await _lock_solve("scout")},
		{"id": "fire", "text": "Hold {CLICK}: your laser fires straight ahead each time it's charged. Break its **cockpit**.",
			"enter": func(): _aim_at_part("scout", "helm"); _volley0 = ctl()._volley,
			"check": func(): return _dead("scout"),
			"progress": func(): return clampf((1.0 - _health("scout")) / 0.5, 0.0, 1.0) if not _dead("scout") else 1.0,
			"marker": func(): return _part_mark("scout"), "label": "COCKPIT",
			"hint": "Keep the button held and the pirate in front of you. A ship is out when its cockpit or power core breaks.",
			"solve": func(): _shot_watch("scout", "fire"); await _hold_fire_until(func(): return _dead("scout"), 120.0),
			"limit": 130.0},
		{"id": "buoy", "text": "It came from a pirate **buoy**. Lock on to it: {RIGHT CLICK}.",
			"enter": _spawn_buoy,
			"check": func(): return _locked_on("buoy"),
			"marker": func(): return _mark("buoy"), "label": "PIRATE BUOY",
			"solve": func(): await wait(0.8); await _lock_solve("buoy")},
		{"id": "circle", "text": "Its **shield** faces you: shots bounce off. Hold {A} or {D} to fly round to its bare side.",
			"check": func(): return _off_nose("buoy") > 115.0,
			"progress": func(): return _off_nose("buoy") / 115.0,
			"marker": func(): return _mark("buoy"),
			"hint": "Locked on, A and D fly you around the target. The coloured shell shows where its shield is.",
			"solve": func(): key(KEY_D, true); await until(func(): return _off_nose("buoy") > 115.0, 45.0); key(KEY_D, false),
			"limit": 55.0},
		{"id": "kill", "text": "Its **power core** sits at the back. Hold {CLICK} and break it.",
			"enter": _arm_buoy,
			"check": func(): return _dead("buoy"),
			"progress": func(): return clampf((1.0 - _health("buoy")) / 0.5, 0.0, 1.0) if not _dead("buoy") else 1.0,
			"marker": func(): return _part_mark("buoy"), "label": "POWER CORE",
			"hint": "If your shots splash on the shield, fly further round with A or D.",
			"solve": _solve_kill,
			"limit": 100.0},
	]


## Autoplay: hold the fire button like a player. If the window doesn't have
## the mouse (some test displays never grant capture), fall back to the
## controller's own hold-fire flag so the test still measures the fight.
func _hold_fire_until(cond: Callable, limit: float) -> void:
	button(MOUSE_BUTTON_LEFT, true)
	var v0: int = ctl()._volley
	await until(func(): return cond.call() or ctl()._volley > v0, 4.0)
	if not cond.call() and ctl()._volley == v0:
		_log_centre("no volley 4 s after pressing fire")
	# No volley although ready: the held button didn't register (no mouse
	# capture on this display, or a release and press in one frame).
	if not cond.call() and ctl()._volley == v0:
		print("[tutorial] (autoplay: the held button fired nothing, holding fire through the controller)")
		ctl()._autofire["helm"] = true
	await until(cond, limit)
	ctl()._autofire.erase("helm")
	button(MOUSE_BUTTON_LEFT, false)


func _solve_kill() -> void:
	_kill_watch()
	_shot_watch()
	var t0 := Defs.game_time()
	var v0: int = ctl()._volley
	var far: float = my_ship().global_position.distance_to(_mark("buoy")) if _mark("buoy") else 0.0
	await _hold_fire_until(func(): return _dead("buoy"), 90.0)
	print("[tutorial] buoy %s after %.0f s, %d volleys, from %.0f m" % ["broken" if _dead("buoy") else "STILL WHOLE", Defs.game_time() - t0, ctl()._volley - v0, far])


## Autoplay diagnostics for the last step: every 8 s, what the fire chain sees.
func _kill_watch() -> void:
	while not _dead("buoy") and tut.step().get("id", "") == "kill":
		await wait(8.0)
		var s := my_ship()
		if s == null or _dead("buoy"):
			return
		print("[tutorial] (kill: volley %d, charge %.2f, mouse mode %d, LMB %s, autofire %s, off nose %.0f deg, buoy %.0f%%, me speed %.1f)" % [
			ctl()._volley, s.seat_full_charge("helm"), Input.mouse_mode, Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT),
			ctl()._autofire.get("helm", false), _off_nose("buoy"), 100.0 * _health("buoy"), s.velocity.length()])
		var bb := ship_of("buoy")
		if bb:
			var hps := []
			for i in bb.types.size():
				hps.append("%s %d" % [bb.types[i], int(bb.hp[i])])
			print("[tutorial] (kill: buoy shield %s, parts %s, dist %.0f, my off-target %.1f deg)" % [bb.shield_arc_hp, hps, s.global_position.distance_to(bb.global_position),
				rad_to_deg((-s.global_basis.z).angle_to(bb.global_position - s.global_position))])
		var mine := []
		for pid in arena._projectiles:
			var pp: Dictionary = arena._projectiles[pid]
			if pp.owner == s.ship_id:
				mine.append("pos %s vel %s near %.1f life %.2f" % [pp.pos - s.global_position, pp.vel, pp.near, pp.life])
		print("[tutorial] (kill: rock hits %d, shield hits %d, my shots in flight %s, target module %d)" % [arena.sim_rock_hits, arena.sim_shield_hits, mine, s.target_module])
		var g: int = s.types.find("laser_lite")
		if g >= 0:
			var aim: Vector3 = s._aim_for("helm").normalized()
			print("[tutorial] (kill: laser charge %.2f, bears '%s', can fire %s)" % [s.charges[g] if g < s.charges.size() else -1.0,
				Gunnery.can_bear(s, g, Gunnery.fire_dir(s, g, aim)), Supply.can_fire(s, g)])


## Autoplay: turn until the target sits under the crosshair, right-click,
## and try again if the lock caught something else (traders fly here too).
func _lock_solve(role: String) -> void:
	for attempt in 4:
		if ctl().pilot_locked() and not _locked_on(role):
			await click(MOUSE_BUTTON_RIGHT)   # let go of the wrong ship
			await wait(0.3)
		var s := my_ship()
		await until(func():
			aim_step(_mark(role))
			var to = _mark(role)
			return to == null or (-s.global_basis.z).angle_to((to as Vector3) - s.global_position) < 0.06, 14.0)
		await click(MOUSE_BUTTON_RIGHT)
		await wait(0.5)
		if not ctl().pilot_locked() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			# The game spends a click on taking the mouse back when it isn't
			# captured; some test displays never grant capture.
			print("[tutorial] (autoplay: no mouse capture on this display, locking through the controller)")
			ctl()._pilot_toggle_lock()
			await wait(0.5)
		if _locked_on(role):
			return
		var to2 = _mark(role)
		var dd := ship_of(role)
		var hov := get_viewport().gui_get_hovered_control()
		var c0 := get_viewport().get_visible_rect().size / 2.0
		for n in get_tree().root.find_children("*", "Control", true, false):
			var cc := n as Control
			if cc.is_visible_in_tree() and cc.mouse_filter != Control.MOUSE_FILTER_IGNORE and cc.get_global_rect().has_point(c0):
				print("[tutorial] (lock debug: control at centre: %s %s filter %d)" % [cc.get_path(), cc.get_class(), cc.mouse_filter])
		print("[tutorial] (lock debug: hovered %s %s, mouse mode %d, focus %s)" % [hov, hov.get_path() if hov else "", Input.mouse_mode, get_viewport().gui_get_focus_owner()])
		print("[tutorial] (lock debug: pick %s, %s id %s team %s alive %s visible %s in tree %s, my team %s seat %s)" % [ctl()._pilot_pick(s), role,
			dd.ship_id if dd else -1, dd.team if dd else -1, dd.alive if dd else false, dd.visible if dd else false, dd.is_visible_in_tree() if dd else false, s.team, ctl()._my().get("seat", "")])
		print("[tutorial] lock try %d on %s failed: locked=%s target=%s angle=%s" % [attempt, role, ctl().pilot_locked(), s.target_id,
			(-s.global_basis.z).angle_to((to2 as Vector3) - s.global_position) if to2 != null else -1.0])


## Autoplay diagnostics: what could be eating a click at the screen centre.
func _log_centre(why: String) -> void:
	var c0 := get_viewport().get_visible_rect().size / 2.0
	print("[tutorial] (%s: mouse mode %d, hovered %s)" % [why, Input.mouse_mode, get_viewport().gui_get_hovered_control()])
	for n in get_tree().root.find_children("*", "Control", true, false):
		var cc := n as Control
		if cc.is_visible_in_tree() and cc.mouse_filter != Control.MOUSE_FILTER_IGNORE and cc.get_global_rect().has_point(c0):
			print("[tutorial]   control at centre: %s %s filter %d" % [cc.get_path(), cc.get_class(), cc.mouse_filter])


## Autoplay diagnostics: where our bolts go during the last step.
func _shot_watch(role := "buoy", step_id := "kill") -> void:
	var seen := {}
	var n := 0
	while not _dead(role) and tut.step().get("id", "") == step_id and n < 12:
		await get_tree().physics_frame
		var s := my_ship()
		var b := ship_of(role)
		if s == null or b == null:
			return
		for pid in arena._projectiles.keys():
			var pp: Dictionary = arena._projectiles[pid]
			if pp.owner != s.ship_id:
				continue
			if not seen.has(pid):
				print("[tutorial] (shot at %s from %.0f m, it moves %.0f m/s, you %.0f)" % [role, s.global_position.distance_to(b.global_position), b.velocity.length(), s.velocity.length()])
			seen[pid] = pp.duplicate()
		for pid in seen.keys():
			if not arena._projectiles.has(pid):
				var pp: Dictionary = seen[pid]
				seen.erase(pid)
				n += 1
				print("[tutorial] (shot ended: last pos rel buoy %s, dist %.1f, near %.1f, life %.2f, buoy radius %.1f)" % [
					pp.pos - b.global_position, (pp.pos as Vector3).distance_to(b.global_position), pp.near, pp.life, b.radius])
