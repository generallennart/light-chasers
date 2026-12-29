extends "res://scripts/dev/qa_session.gd"
## The second person's first 15 minutes, flown by hand (real mouse and keys, real
## buttons) in the Wayfarer they start with: the board on the shipyard page, LOAD,
## fly, hand in, the lone pirate, home again.
##   xvfb-run ... -- --offline --galaxy --economy --seed=3 --no-bot-teams \
##     --no-loading --playtest=contracts --qa-secs=900 --shots=DIR/s
## Prints "[hand] ..." lines and one "HAND END" line.

const SHIP := "Wayfarer"
const READ_S := 4.0      # a person reads the page before the first click

var econ: Node
var g: Node
var st: Dictionary
var base: Node
var home_sys := 0
var team := 0
var earned := {}         # text -> Scrip
var value := 0.0         # of the goods taken from the store
var trips := 0


func hand(what: String) -> void:
	print("[hand] %5.1f min  %s" % [now_s() / 60.0, what])


func _run() -> void:
	await wait(3.0)
	econ = arena.economy
	g = arena.galaxy
	team = me().team
	base = econ.team_bases(team)[0]
	home_sys = econ.sys_of(base)
	if econ.merchants.stations.is_empty():
		_over("no Exchange in this galaxy")
		return
	var near: Array = load("res://scripts/economy/shipyard_panel.gd").nearest_exchange(econ.merchants.snapshot().stations, [base], econ)
	st = econ.merchants.stations.filter(func(s): return int(s.sys) == int(near[0][6]))[0]
	if ship() == null or ship().design.name != SHIP:   # the second person's own first ship
		var id: int = arena.spawn_design(team, SHIP, base.global_position + Vector3(0, base.radius + 40.0, 0), 0.0, 0, arena.match_rules.with_jump_drive(DesignLib.get_design(SHIP)), home_sys)
		arena.request_seat.rpc_id(1, id, "helm")
		await wait(1.0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_phys_frames = 0
	hand("in a %s, %s is %d jump(s) away and wants %s" % [ship().design.name, st.name, near[1], st.want])
	while now_s() < qa_secs and alive_on_ship():
		await _load_up()
		if not await _fly(int(st.sys), func(): return st.pos, 230.0):
			break
		await _at_exchange()
		var foe := _lone()
		if foe != null:
			await _hunt(foe)
			if not alive_on_ship():
				break
		if now_s() > qa_secs - 60.0 or not await _fly(home_sys, func(): return base.global_position, base.radius + 60.0):
			break
		trips += 1
		hand("home again, trip %d" % trips)
	_over("time" if now_s() >= qa_secs - 60.0 else "stopped" if alive_on_ship() else "ship lost")


func _over(why: String) -> void:
	var sum: float = earned.values().reduce(func(a, b): return a + b, 0.0)
	print("HAND END %s: %.1f min, %d trips, paid %d for %s, goods worth %d, net %.1f a min" % [why, now_s() / 60.0, trips, roundi(sum), earned.keys(), roundi(value), (sum - value) / maxf(1.0, now_s() / 60.0)])
	get_tree().quit(0)


## At home: Y, read the board, press every LOAD there is, Y again.
func _load_up() -> void:
	await tap(KEY_Y)
	await wait(READ_S)
	await shot("board")
	var yard := _yard()
	if yard == null:
		hand("the shipyard page did not open")
		return
	for n in 2:
		var at := Rect2()
		for h in yard._hits:
			if (h[0] as Rect2).size == Vector2(52, 21):
				at = h[0]
		if at.size.x == 0.0:
			break
		var had: float = econ.store().count(ship(), st.want)
		await _press(yard.get_global_transform_with_canvas() * at.get_center())
		await wait(1.5)
		var got: float = econ.store().count(ship(), st.want) - had
		value += got * float(EconDefs.MATERIALS[st.want].value)
		hand("LOAD pressed: %d %s aboard" % [int(econ.store().count(ship(), st.want)), st.want])
	_took = _open_deliveries().filter(func(q): return q.id in ship().get_meta("take_along_for", []))
	await shot("loaded")
	await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(0.5)


func _yard() -> Node:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and n.is_visible_in_tree() and "_hits" in n and str(n.get_script().resource_path).ends_with("shipyard_panel.gd"):
			return n
		stack.append_array(n.get_children())
	return null


func _press(at: Vector2) -> void:
	at = get_viewport().get_final_transform() * at   # a small window shows the whole picture scaled down
	Input.warp_mouse(at)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = at
	e.global_position = at
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)


## Flies there with the mouse, W, Shift and Space, round what the CLEAR WAY arrow
## leads round.
func _fly(to: int, where: Callable, within: float) -> bool:
	if ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	key(KEY_W, true)
	_ahead = true
	var ok := false
	var said := now_s()
	while now_s() < qa_secs and alive_on_ship():
		var here: int = g.ship_system(ship())
		var goal: Vector3 = where.call()
		var reach := within
		var next := -1
		if here != to:
			next = g.route(here, to)[0]
			goal = g.jump_point(here, next)
			reach = g.JUMP_RANGE * 0.7
		var d: float = ship().global_position.distance_to(goal)
		if now_s() - said > 20.0:
			said = now_s()
			hand("   %.1f km to go, %d m/s, nose off by %.2f, stick %s, Shift %s, %d drawn frames" % [d / 1000.0, roundi(ship().velocity.length()), _off, ctl().stick.snappedf(0.01), _cruising, Engine.get_process_frames()])
			var foes: Array = g.contacts.get(team, []).map(func(i): return arena.ships.get(i)).filter(func(e): return e and e.alive and e.team != team).map(func(e): return "%s %d m" % [e.design.name, e.global_position.distance_to(ship().global_position)])
			hand("      cruise state %d, boost %s, own top %d m/s, energy %d, lost %s, enemies %s" % [ship().cruise_state, ship().shift_boost, ship().own_top, roundi(float(ship().get("energy") if ship().get("energy") != null else -1.0)), range(ship().types.size()).filter(func(i): return ship().hp[i] <= 0.0).map(func(i): return ship().types[i]), foes])
		if d < reach:
			if next < 0:
				ok = true
				break
			_shift(false)
			key(KEY_W, false)
			key(KEY_S, false)
			_ahead = true
			await wait(0.3)
			await tap(KEY_SPACE)
			var t0 := now_s()
			while g.ship_system(ship()) == here and now_s() - t0 < 80.0 and alive_on_ship():
				await get_tree().physics_frame
			hand("jumped after %d s" % roundi(now_s() - t0) if g.ship_system(ship()) != here else "no jump: %s" % g.jump_allowed(ship()))
			key(KEY_W, true)
			continue
		var way: Vector3 = g.way_round(ship(), goal)
		way = g.safe_detour(ship().global_position, way, 400.0, here)
		way = arena.match_rules.round_base(ship(), way)
		if next < 0 and d < 1500.0:
			way = goal   # the last stretch by eye: led round a rock beside the Exchange it circled for ten minutes
		steer_to(way)
		# Straight ahead and far out nothing needs a quick hand: a slow machine may
		# catch up. Turning, the hand has to see what it does.
		_off = (-ship().global_basis.z).angle_to(way - ship().global_position)
		Engine.max_physics_steps_per_frame = 60 if _off < 0.05 and ship().global_position.distance_to(way) > 8000.0 else 8
		var left: float = ship().global_position.distance_to(way) - (reach if way == goal else 0.0)
		# Past the goal a person turns first and speeds up again when the nose is on it;
		# this hand kept Shift down in the turn and circled an Exchange for 12 minutes.
		_shift((next >= 0 or d > shift_from) and left > maxf(shift_left, ship().velocity.length() * 1.6) and _off < (1.2 if d > 15000.0 else 0.2))   # far out it turns in cruise, as people do
		var on: bool = _off < 0.5 or d > 8000.0
		if on != _ahead:
			_ahead = on
			key(KEY_W, on)
			key(KEY_S, not on)
		await get_tree().physics_frame
	Engine.max_physics_steps_per_frame = 20
	key(KEY_W, false)
	key(KEY_S, false)
	_shift(false)
	return ok


var shift_from := 1500.0   # m; nearer than this the hand lets Shift go
var shift_left := 300.0    # ... or with this much way left
var _ahead := true
var _off := 0.0


func _shift(on: bool) -> void:
	if on != _cruising:
		_cruising = on
		key(KEY_SHIFT, on)


func _at_exchange() -> void:
	var before: float = econ.stats[team].get("contracts", 0.0)
	key(KEY_S, true)
	await wait(2.0)
	key(KEY_S, false)
	await wait(3.0)
	await shot("exchange")
	for q in _took.duplicate():
		if not econ.merchants.quest(q.id).is_empty():
			continue
		earned["%s (%d)" % [q.text, q.id]] = float(q.reward)
		hand("handed in: %s, +%d Scrip" % [q.text, roundi(q.reward)])
		_took.erase(q)
	hand("at the Exchange, %d contracts done here, still open: %s" % [int(econ.stats[team].get("contracts", 0.0) - before), st.quests.map(func(q): return q.text)])


var _took: Array = []
func _open_deliveries() -> Array:
	return st.quests.filter(func(q): return q.kind == "deliver")


## The lone pirate of the match's first bounty, while that contract is open.
func _lone() -> Node:
	if not st.quests.any(func(q): return q.kind == "bounty"):
		return null
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.team == 8 and g.ship_system(s) == int(st.sys) and s.global_position.distance_to(st.pos) < 9000.0:
			return s
	return null


func _hunt(foe: Node) -> void:
	var q: Dictionary = st.quests.filter(func(x): return x.kind == "bounty")[0]
	var t0 := now_s()
	hand("after the pirate: %s, hull %d %%" % [q.text, roundi(ship().health_fraction() * 100.0)])
	await _fly(int(st.sys), func(): return foe.global_position if is_instance_valid(foe) and foe.alive else ship().global_position, 700.0)
	while alive_on_ship() and is_instance_valid(foe) and foe.alive and now_s() - t0 < 240.0:
		await phase_pilot(15.0)
	if ship() != null and ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	await wait(1.0)
	if econ.merchants.quest(q.id).is_empty() and alive_on_ship():
		earned["%s (%d)" % [q.text, q.id]] = float(q.reward)
		hand("pirate destroyed after %d s, hull %d %%, +%d Scrip" % [roundi(now_s() - t0), roundi(ship().health_fraction() * 100.0), roundi(q.reward)])
	else:
		hand("the fight ended without the money after %d s, aboard %s" % [roundi(now_s() - t0), alive_on_ship()])


## The mouse is a stick (stick_toward): sent as a turn, what is left of an old
## pull held the nose 15 degrees beside the goal for minutes.
func steer_to(p: Vector3) -> float:
	var s = ship()
	if s == null:
		return INF
	if Engine.get_process_frames() != _steer_frame:
		_steer_frame = Engine.get_process_frames()
		var e := InputEventMouseMotion.new()
		# Turn and tilt apart, as the stick does: with stick_toward a goal behind
		# pulled the nose straight up, and there it stayed.
		var to: Vector3 = (p - s.global_position).normalized()
		var nose: Vector3 = -s.global_basis.z
		var err := Vector2(-wrapf(atan2(-to.x, -to.z) - atan2(-nose.x, -nose.z), -PI, PI), asin(clampf(nose.y, -1.0, 1.0)) - asin(clampf(to.y, -1.0, 1.0)))
		e.relative = (err / 0.6).limit_length(1.0) * ctl().STICK_PX - ctl()._stick_px
		# In a small test window the engine scales a mouse's way up by four.
		e.relative = get_viewport().get_final_transform().basis_xform(e.relative)
		Input.parse_input_event(e)
	return s.global_position.distance_to(p)
