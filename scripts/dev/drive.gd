extends Node
## Dev: play the game by hand from a shell, for cold runs (--drive=DIR).
## Write lines into DIR/cmd; when they are done DIR/shot.png is new and
## DIR/done holds how many batches ran. Lines:
##   move X Y | click X Y | right X Y | double X Y | drag X Y X2 Y2 | press X Y | release X Y
##   wheel X Y N (up > 0) | key NAME (Ctrl+Z, Escape, T) | hold NAME SECONDS
##   down NAME | up NAME (held over several shots) | type TEXT | wait SECONDS
##   board SHIP SEAT (of your team, at once; SEAT crew = on foot)
##   print DESIGN TEAM (a free ship from the yard, at once)
##   skip SECONDS (wait without drawing, much faster)
##   raid TEAM ENEMY METRES (all its armed ships beside the enemy Outpost)
##   trade METRES (everybody armed round a merchant's station, two haulers among them)
##   pirates METRES (three of them beside your ship)
##   nose gate|exchange|base|foe|X,Y,Z SECONDS [letgo] (the mouse holds the nose there; letgo = until the row says LET GO)
##   hunt DESIGN METRES jump|away|stay [ITS_CRUISE_M_S] [MY_SHIP] (a full enemy ship comes at mine in peace; at its CLOSING line
##     the pilot starts the emergency jump, away = also backs off locked on; prints how it ends)
##   core TEAM me|mate|foe (that ship carries this team's Core now)
##   beside TEAM METRES [me|mate|foe] (that ship beside this team's Outpost)
##   turn YAW PITCH (your ship stands so, in degrees)
##   rock METRES [UP] (your ship so far off the skin of the nearest big rock with ore, nose to it, the rock UP metres over the nose)
##   breaks TEAM SECONDS (what is left of the countdown of its Core)
##   shoot NAME (a still into DIR/NAME.png)
##   wound SHARE (your ship keeps that share of every part)
##   tally (from now on it counts what I do in a fight; prints it each time)
##   look DX DY (the mouse moves, at a gun) | trigger on|off (left button held)
##   duel MY FOE SEAT METRES [SECOND] (a fight in open space seen from SEAT: bots stand in for the other people aboard; SECOND = one more enemy)
##   where (my tile, the four beside it, what is shut)
##   speed N (the game runs N times as fast; wait counts its seconds)

var _spot := Vector3.ZERO   # what `home`, `see` or `give` last looked at
var dir := ""
var _n := 0
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(dt: float) -> void:
	if _on:
		_count(dt)
	if _busy or not FileAccess.file_exists(dir + "/cmd"):
		return
	_busy = true
	var lines := FileAccess.get_file_as_string(dir + "/cmd").split("\n", false)
	DirAccess.remove_absolute(dir + "/cmd")
	for l in lines:
		await _do(l.strip_edges())
	get_tree().root.scaling_3d_scale = 0.4
	RenderingServer.render_loop_enabled = false
	await _wait(0.3)
	RenderingServer.render_loop_enabled = true
	for i in 2:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/shot.png")
	_n += 1
	var f := FileAccess.open(dir + "/done", FileAccess.WRITE)
	f.store_string(str(_n))
	f.close()
	_busy = false


var _on := false
var _sums := {}

## tally: what I did, in seconds of the fight, and both ships' health.
func _count(dt: float) -> void:
	var a := _fight()
	if a == null or not a.crew.has(1):
		return
	var c: Dictionary = a.crew[1]
	var s = a.ships.get(int(c.ship) if int(c.ship) != 0 else int(c.walk))
	if s == null or not s.alive or c.dead > 0.0:
		return
	var what := "on foot, walking"
	if c.seat != "":
		what = ["seated, no enemy or empty", "seated, NO SHOT", "seated, a gun bears"][IdleGun.bears(a, s, c.seat) + 1]
	elif not a.controller._crew_overlay.action.is_empty():
		what = "on foot, working"
	_sums[what] = float(_sums.get(what, 0.0)) + dt
	var foe = a.ships.get(s.target_id)
	_sums["mine"] = s.health_fraction()
	if foe != null:
		_sums["foe"] = foe.health_fraction() if foe.alive else 0.0


func _fight() -> Node:
	var all := get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out"))
	return null if all.is_empty() else all[0]


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true).timeout


func _mouse(at: Vector2, button := 0, down := false, double := false) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if button == 0 else InputEventMouseButton.new()
	if button != 0:
		e.button_index = button
		e.pressed = down
		e.double_click = double
	e.position = at
	e.global_position = at
	if button == 0:
		Input.warp_mouse(at)   # code that asks where the mouse is (the cursor card) must see it too
	get_tree().root.push_input(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _key(name: String, down: bool) -> void:
	var e := InputEventKey.new()
	var parts := name.split("+")
	e.keycode = OS.find_keycode_from_string(parts[-1])
	e.physical_keycode = e.keycode
	e.ctrl_pressed = "Ctrl" in parts
	e.shift_pressed = "Shift" in parts
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame



func _arena() -> Node:
	return get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat"))[0]


## My ship, another armed one of my team, or an enemy's.
func _who(a: Node, who: String) -> Node:
	var c: Dictionary = a.crew[multiplayer.get_unique_id()]
	var me: Node = a.ships[c.ship if int(c.ship) != 0 else c.walk if int(c.walk) != 0 else int(a.evas[multiplayer.get_unique_id()].from)]   # outside: the ship I left
	if who == "me":
		return me
	var all: Array = a.ships.values().filter(func(s: Node) -> bool: return s.alive and s != me and s.team in [0, 1] and (s.team == me.team) == (who == "mate") and a.match_rules._fights(s))
	all.sort_custom(func(x: Node, y: Node) -> bool: return x.radius > y.radius)
	return all[0]


func _brake(a: Node, far: float, hand: float, to := "gate", ship := "") -> void:
	var s := _who(a, "me")
	if to != "gate":
		var gg: Node = a.galaxy
		var there: int = gg.ship_system(s)
		if to == "Exchange":
			there = range(gg.system_count()).filter(func(q): return gg.system(q).get("merchant", false) and gg.system(q).has("station"))[0]
		var own: int = a.spawn_ship_at(int(s.team), ship, DesignLib.get_design(ship), (gg.to_world(there, gg.system(there).station) if to == "Exchange" else s.global_position) + Vector3(0, 1500, 0), 0.0, there)
		await _wait(0.5)
		a.request_seat(own, "helm")
		await _wait(1.0)
		s = a.ships[own]
	var g: Node = a.galaxy
	var ctl: Node = a.controller
	var gate: Vector3 = g.system(g.ship_system(s)).jumps[g.nearest_jump(s.global_position, g.ship_system(s))[0]]
	var near: float = Galaxy.JUMP_RANGE
	for q: Array in g.goals_of(s):
		if q[1] == to and to != "gate":
			gate = q[0]
			near = q[2]
	s.global_position = gate + (g.system(g.ship_system(s)).offset - gate).normalized().rotated(Vector3.UP, 0.4) * far + Vector3(0, far * 0.12, 0)
	s.global_basis = Basis.looking_at((gate - s.global_position).normalized(), Vector3.UP)
	s.velocity = Vector3.ZERO
	RenderingServer.render_loop_enabled = false
	await _wait(1.0)
	await _key("Shift", true)
	var t := 0.0
	var told := -1.0
	var up := false
	var out := {"ship": s.display_name(), "from_km": far / 1000.0, "hand": hand, "least": far}
	while t < 240.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var d: float = s.global_position.distance_to(gate)
		out.least = minf(out.least, d)
		if told < 0.0 and str(ctl._pilot_hud.shift_words).begins_with("LET GO"):
			told = t
			out.merge({"line_at": roundi(d), "speed": roundi(s.velocity.length()), "after": snappedf(t, 0.1)})
		if told >= 0.0 and not up and t - told >= hand:
			up = true
			out.merge({"let_go_at": roundi(d), "went": roundi(s.velocity.length())})
			await _key("Shift", false)
		if up and (t - told > hand + 0.5 and s.velocity.length() < 60.0 or t - told > hand + 12.0):
			out.merge({"stops_at": roundi(d), "secs": snappedf(t - told - hand, 0.1), "in_reach": d <= near, "to": to, "brake": not "--no-goal-brake" in OS.get_cmdline_user_args(), "hull": snappedf(s.health_fraction(), 0.01)})
			break
		var rel: Vector2 = ctl.stick_toward(s, gate)
		if not up and rel.length() >= 0.5:
			var e := InputEventMouseMotion.new()
			e.position = get_viewport().get_visible_rect().size / 2.0
			e.relative = rel.limit_length(120.0)
			Input.parse_input_event(e)
			Input.flush_buffered_events()
	RenderingServer.render_loop_enabled = true
	await _key("Shift", false)
	out.least = roundi(out.least)
	print("[drive] brake ", JSON.stringify(out))


var _chase_sys := -1
const PACE := [0.0, 144.0, 343.0, 484.0, 583.0, 653.0, 703.0, 737.0, 766.0, 863.0, 1128.0, 1633.0, 2329.0, 2855.0, 3201.0, 3400.0, 3600.0, 3700.0, 3800.0]
## chase SHIP FOE KM GAP_M HAND: I cruise to a gate and jump, a full enemy cruises
## behind me by the same rules, shoots when it can.
func _chase(a: Node, ship: String, foe_name: String, far: float, gap: float, hand: float) -> void:
	var was := _who(a, "me")
	var g: Node = a.galaxy
	if _chase_sys < 0:
		_chase_sys = g.ship_system(was)
	var sys: int = _chase_sys
	var gate: Vector3 = g.system(sys).jumps[g.system(sys).links[0]]
	var out_dir: Vector3 = ((g.system(sys).offset - gate).normalized().rotated(Vector3.UP, 0.4) + Vector3(0, 0.12, 0)).normalized()
	var own: int = a.spawn_ship_at(int(was.team), ship, DesignLib.get_design(ship), gate + out_dir * far, 0.0, sys)
	await _wait(0.5)
	a.economy.jumps_left[own] = 2
	a.request_seat(own, "helm")
	await _wait(1.0)
	var s: Node = a.ships[own]
	var ctl: Node = a.controller
	s.global_position = gate + out_dir * far
	s.velocity = Vector3.ZERO
	s.global_basis = Basis.looking_at(-out_dir, Vector3.UP)
	await _wait(0.3)
	var id: int = a.spawn_ship_at(1 - int(s.team), foe_name, DesignLib.get_design(foe_name), s.global_position + out_dir * gap if gap > 0.0 else gate - out_dir * 250.0 + Vector3(0, 80, 0), 0.0, sys)
	var foe: Node = a.ships[id]
	for q: Node in [s, foe]:
		q.set_meta("crew_rule", true)
		q.set_meta("crew_start", 0)
		q.set_meta("dev_people", (["helm"] if q == foe else []) + CrewDrones.guns(q))
		q._ctl_key = []
	RenderingServer.render_loop_enabled = false
	foe.global_basis = Basis.looking_at(-out_dir, Vector3.UP)
	await _key("Shift", true)
	var t := 0.0
	var t0 := Defs.game_time()
	var told := -1.0
	var far_off := gap > 0.0   # gap 0: it waits at the gate
	var up := false
	var space := false
	var hp0: float = s.health_fraction()
	var from: int = s.system
	var out := {"ship": ship, "foe": foe_name, "gap": gap, "hand": hand, "brake": not "--no-goal-brake" in OS.get_cmdline_user_args(), "tr": [], "blocked": -1.0, "gap_least": gap}
	while t < 150.0 and s.alive and foe.alive and s.system == from:
		a.match_rules._bot_state[id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": s.system, "at": 1e9}
		foe.target_id = s.ship_id
		if far_off:   # its cruise: the same pace as mine without a gate, and the same rule
			var to: Vector3 = (s.global_position - foe.global_position).normalized()
			var k := t / 1.0
			var spd: float = lerpf(PACE[mini(int(k), PACE.size() - 1)], PACE[mini(int(k) + 1, PACE.size() - 1)], fposmod(k, 1.0))
			foe.global_basis = Basis.looking_at(to, Vector3.UP)
			foe.velocity = to * spd
			ShipSystems._goal_brake(foe, a, to, spd)
			if s.global_position.distance_to(foe.global_position) < Galaxy.CRUISE_BLOCK_RANGE:
				far_off = false
				foe.cruise_state = 3
		await get_tree().physics_frame
		t = Defs.game_time() - t0
		var d: float = s.global_position.distance_to(gate)
		var gp: float = s.global_position.distance_to(foe.global_position)
		out.gap_least = minf(out.gap_least, gp)
		if Engine.get_physics_frames() % 60 == 0 and out.tr.size() < 60:
			out.tr.append([roundi(d), roundi(gp), roundi(s.velocity.length()), roundi(foe.velocity.length()), s.cruise_state, foe.cruise_state])
		if out.blocked < 0.0 and not space and g.in_fight(s):
			out.blocked = snappedf(d, 1.0)
		if told < 0.0 and (str(ctl._pilot_hud.shift_words).begins_with("LET GO") or d < 600.0):
			told = t
		if told >= 0.0 and not up and t - told >= hand:
			up = true
			await _key("Shift", false)
		if up and not space and d < Galaxy.JUMP_RANGE - 20.0:
			space = true
			out["space_at"] = snappedf(t, 0.1)
			await _key("Space", true)
		# Not there yet and no longer cruising: W and SHIFT toward it. Past it: turn round.
		if up and int(t * 60.0) % 6 == 0:
			_key("W", not space and d > 500.0)
			_key("Shift", not space and (s.shift_boost or d > 1500.0))
		var rel: Vector2 = ctl.stick_toward(s, gate)
		if rel.length() >= 0.5 and not space:
			var e := InputEventMouseMotion.new()
			e.position = get_viewport().get_visible_rect().size / 2.0
			e.relative = rel.limit_length(120.0)
			Input.parse_input_event(e)
			Input.flush_buffered_events()
	RenderingServer.render_loop_enabled = true
	for k in ["Space", "W", "Shift"]:
		await _key(k, false)
	out.merge({"away": s.alive and s.system != from, "alive": s.alive, "end": snappedf(t, 0.1), "hull": snappedf(s.health_fraction() / hp0, 0.01), "gap_least": roundi(out.gap_least), "note": s.jump_note}, true)
	print("[drive] chase ", JSON.stringify(out))
	if a.ships.has(id):
		a.ships.erase(id)
		foe.queue_free()


## flyby KM BESIDE: a cruise that passes a gate BESIDE metres off and goes on 20 km.
func _flyby(a: Node, far: float, beside: float) -> void:
	var s := _who(a, "me")
	var g: Node = a.galaxy
	var ctl: Node = a.controller
	var gate: Vector3 = g.system(g.ship_system(s)).jumps[g.nearest_jump(s.global_position, g.ship_system(s))[0]]
	var dir: Vector3 = -((g.system(g.ship_system(s)).offset - gate).normalized().rotated(Vector3.UP, 0.4) + Vector3(0, 0.12, 0)).normalized()
	var line: Vector3 = gate + Vector3(0, beside, 0)
	s.global_position = line - dir * far
	s.global_basis = Basis.looking_at(dir, Vector3.UP)
	s.velocity = Vector3.ZERO
	RenderingServer.render_loop_enabled = false
	await _wait(1.0)
	await _key("Shift", true)
	var t := 0.0
	var out := {"ship": s.display_name(), "beside": beside, "slowest": 1e9, "t_in": 0.0}
	while t < 120.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var x: float = (s.global_position - line).dot(dir)
		if Engine.get_physics_frames() % 20 == 0 and x > -9000.0 and out.get("tr", []).size() < 30:
			out["tr"] = out.get("tr", []) + [[roundi(x), roundi((s.global_position - line - dir * x).length()), roundi(s.velocity.length()), s.cruise_state]]
		if x < -5000.0:
			out.t_in = t
			out["v_in"] = roundi(s.velocity.length())
		elif x < 8000.0:
			out.slowest = minf(out.slowest, s.velocity.length())
		else:
			break
		var rel: Vector2 = ctl.stick_toward(s, line + dir * (x + 3500.0))
		if rel.length() >= 0.5:
			var e := InputEventMouseMotion.new()
			e.position = get_viewport().get_visible_rect().size / 2.0
			e.relative = rel.limit_length(120.0)
			Input.parse_input_event(e)
			Input.flush_buffered_events()
	RenderingServer.render_loop_enabled = true
	await _key("Shift", false)
	out.merge({"secs_13km": snappedf(t - out.t_in, 0.1), "slowest": roundi(out.slowest)}, true)
	print("[drive] flyby ", JSON.stringify(out))


func _duel(a: Node, w: PackedStringArray) -> void:
	var was := _who(a, "me")
	var c: Vector3 = a.match_rules.galaxy.system(was.system).offset
	var at: Vector3 = c + (was.global_position - c) * 1.15 + Vector3(0, 2500, 0)
	var ids := []
	for q: Array in [[was.team, w[1], Vector3.ZERO, 0.0], [1 - int(was.team), w[2], Vector3(-40, 0, -float(w[4])), PI]] + ([[1 - int(was.team), w[5], Vector3(260, 60, -float(w[4]) - 150.0), PI]] if w.size() > 5 else []):
		ids.append(a.spawn_ship_at(int(q[0]), q[1], DesignLib.get_design(q[1]), at + q[2], q[3], int(was.system)))
		if ids.size() == 1:   # seated before anybody is there to fight: later it is refused
			await _wait(0.3)
			a.request_seat(ids[0], w[3])
			await _wait(1.0)
	for id: int in ids:
		var s: Node = a.ships[id]
		s.set_meta("crew_rule", true)
		s.set_meta("crew_start", 0)
		s.set_meta("dev_people", ["helm"] + CrewDrones.guns(s))
		s._ctl_key = []
	get_tree().physics_frame.connect(func() -> void:
		for id: int in ids:
			var to: Node = a.ships.get(ids[1] if id == ids[0] else ids[0])
			if a.ships.has(id) and to != null and to.alive:
				a.match_rules._bot_state[id] = {"goal": "raid", "dest": to.global_position, "base": to.ship_id, "sys": int(was.system), "at": 1e9})


var _comes_in := 900.0   # m/s of cruise; hunt ... SPEED
func _hunt(a: Node, design: String, gap: float, what: String, ship := "") -> void:
	var me := _who(a, "me")
	if ship != "":
		var own: int = a.spawn_ship_at(int(me.team), ship, DesignLib.get_design(ship), me.global_position + Vector3(0, 400, 0), 0.0, int(me.system))
		await _wait(0.5)
		a.economy.jumps_left[own] = 2   # it left the dock with a full tank
		a.request_seat(own, "helm")
		await _wait(1.0)
		me = _who(a, "me")
	var g = a.match_rules.galaxy
	var c: Vector3 = g.system(me.system).offset
	# Empty space, well off the plane's things.
	me.global_position = c + (me.global_position - c) * 1.15 + Vector3(0, 2500, 0)
	me.velocity = Vector3.ZERO
	me.set_meta("dev_people", Array(me.seats()).filter(func(q): return q != "helm"))
	var dir := Vector3(cos(gap), 0.05, sin(gap)).normalized()
	me.global_basis = Basis.looking_at(dir.rotated(Vector3.UP, 0.6), Vector3.UP)
	await _wait(3.0)
	var id: int = a.spawn_ship_at(1 - int(me.team), design, DesignLib.get_design(design), me.global_position + dir * gap, 0.0, int(me.system))
	var foe: Node = a.ships[id]
	for q: Array in [[foe, true], [me, false]]:
		q[0].set_meta("crew_rule", true)
		q[0].set_meta("crew_start", 0)
		q[0].set_meta("dev_people", (["helm"] if q[1] else []) + CrewDrones.guns(q[0]))
		q[0]._ctl_key = []
	var ctl: Node = a.controller
	var t := 0.0
	var said := -1.0
	var said_m := 0.0
	var hp0: float = me.health_fraction()
	var from: int = me.system
	var out := {"foe": design, "what": what, "hits_from": -1.0, "broke": -1.0, "nearest": gap, "dist": []}
	var up: Array = range(me.types.size()).filter(func(i): return me.hp[i] > 0.0)
	RenderingServer.render_loop_enabled = false
	var keys := false
	var far := gap > Galaxy.CRUISE_BLOCK_RANGE
	while t < 150.0 and me.alive and foe.alive and me.system == from:
		a.match_rules._bot_state[id] = {"goal": "raid", "dest": me.global_position, "base": me.ship_id, "sys": me.system, "at": 1e9}
		foe.target_id = me.ship_id
		# It cruises in as a raider does, until the cruise is refused near a ship it sees.
		if far:
			var to: Vector3 = me.global_position - foe.global_position
			foe.global_basis = Basis.looking_at(to.normalized(), Vector3.UP)
			foe.velocity = to.normalized() * _comes_in
			if to.length() < Galaxy.CRUISE_BLOCK_RANGE:
				far = false
				foe.cruise_state = 3
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		var d: float = me.global_position.distance_to(foe.global_position)
		out.nearest = minf(out.nearest, d)
		if Engine.get_physics_frames() % 120 == 0:
			out.dist.append(roundi(d))
		if out.hits_from < 0.0 and me.health_fraction() < hp0 - 0.001:
			out.hits_from = snappedf(t, 0.1)
		if out.broke < 0.0 and up.any(func(i): return me.hp[i] <= 0.0 and Defs.family(me.types[i]) != "armor"):
			out.broke = snappedf(t, 0.1)
		if said < 0.0 and (ctl.closing.line != "" or d < 450.0):
			said = t
			said_m = d
			out["line"] = ctl.closing.line
		if said >= 0.0 and t - said > 1.0 and not keys and what != "stay":
			keys = true
			_key("Space", true)
			if what == "away":
				await _mouse(Vector2(640, 300), MOUSE_BUTTON_RIGHT, true)
				await _mouse(Vector2(640, 300), MOUSE_BUTTON_RIGHT, false)
				_key("S", true)
				_key("Shift", true)
	RenderingServer.render_loop_enabled = true
	for k in ["Space", "S", "Shift"]:
		await _key(k, false)
	out.merge({"said_at": snappedf(said, 0.1), "said_m": roundi(said_m), "ship": me.display_name(), "comes_in": _comes_in, "charge": ShipSystems.emergency_secs(me, a), "end": snappedf(t, 0.1), "alive": me.alive, "away": me.alive and me.system != from, "hull": snappedf(me.health_fraction(), 0.01), "note": me.jump_note})
	print("[drive] hunt ", JSON.stringify(out))


var _hands: Node = null

func _my_hands() -> Node:
	if _hands == null:
		_hands = load("res://scripts/dev/drive_hands.gd").new()
		_hands.arena = _arena()
		add_child(_hands)
	return _hands


## As a person does at a gun or at the helm: the sight follows the target, a full
## volley leaves when it bears. Ends early, and says why, when a decision is due.
func _fight_on(secs: float) -> void:
	var a := _arena()
	var id := multiplayer.get_unique_id()
	var s := _who(a, "me")
	var seat: String = a.crew[id].seat
	var ctl: Node = a.controller
	var t := 0.0
	var shots := 0
	var full: float = s.health_fraction()
	var why := "time"
	while t < secs:
		await get_tree().process_frame   # one move per picture: the sight turns once in each
		t += get_process_delta_time()
		var foe = a.ships.get(s.target_id)
		if float(a.crew[id].dead) > 0.0 or not s.alive:
			why = "I am dead" if s.alive else "my ship is gone"
			break
		if a.crew[id].seat != seat or seat == "":
			why = "not in my seat"
			break
		if foe == null or not is_instance_valid(foe) or not foe.alive or foe.wreck >= 0.0:
			why = "no target"
			break
		if ctl._volley_bar.idle.line != "":
			why = "line: " + ctl._volley_bar.idle.line
			break
		if full - s.health_fraction() > 0.12:
			why = "hull down"
			break
		var cam := get_viewport().get_camera_3d()
		if seat != "helm" and cam != null:
			var v: Vector3 = cam.global_basis.inverse() * (foe.global_position - cam.global_position).normalized()
			var e := InputEventMouseMotion.new()
			e.relative = (Vector2(atan2(v.x, -v.z), -asin(clampf(v.y, -1.0, 1.0))) / ctl.AIM_SENS * 0.5).limit_length(160.0)
			e.screen_relative = e.relative
			Input.parse_input_event(e)
		if s.seat_full_charge(seat) >= 1.0 and IdleGun.bears(a, s, seat) == 1:
			var mid := get_viewport().get_visible_rect().size / 2.0
			await _mouse(mid, MOUSE_BUTTON_LEFT, true)
			await _mouse(mid, MOUSE_BUTTON_LEFT, false)
			shots += 1
	var f = a.ships.get(s.target_id)
	print("[drive] fight %d s, %d volleys, %s. We %d%%, target %s" % [t, shots, why, roundi(100.0 * s.health_fraction()), "none" if f == null else "%s %d%%" % [f.display_name(), roundi(100.0 * f.health_fraction())]])


func _do(line: String) -> void:
	var w := line.split(" ", false)
	if w.is_empty():
		return
	var n := func(k: int) -> float: return float(w[k])
	match w[0]:
		"wait":
			RenderingServer.render_loop_enabled = false
			await _wait(n.call(1))
			RenderingServer.render_loop_enabled = true
		"tally":
			_on = true
			print("[drive] tally ", _sums)
		"board":
			for s in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("display_name") and q.get("arena_node") != null):
				if s.team == s.arena_node.crew[1].team and s.alive and s.display_name().ends_with(w[1]):
					s.arena_node.request_seat(s.ship_id, w[2])
					return
			print("[drive] no ship ", w[1])
		"print":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				a.economy.prints.append({"team": int(n.call(2)), "design": w[1], "peer": -1, "free": true, "left": 0.0, "total": 0.0, "started": true})
		"brake":   # brake KM HAND: cruise at my gate from so far off, let SHIFT go HAND seconds after LET GO stands
			await _brake(_arena(), float(w[1]) * 1000.0, float(w[2]), w[3] if w.size() > 3 else "gate", w[4] if w.size() > 4 else "")
		"duel":
			await _duel(_arena(), w)
		"nose":   # nose gate|base|pirate|X,Y,Z SECONDS: hold the nose on it with the mouse, as a player who sees it does
			var ctl: Node = null
			for a in get_tree().root.find_children("*", "", true, false):
				if a.get("match_rules") != null and a.has_method("request_seat"):
					ctl = a.controller
			var gx = ctl.arena.match_rules.galaxy
			var till := 0.0
			RenderingServer.render_loop_enabled = false
			while till < float(w[2]):
				await get_tree().physics_frame
				if w.size() > 3 and w[3] == "letgo" and str(ctl._pilot_hud.shift_words).begins_with("LET GO"):
					break
				till += get_physics_process_delta_time()
				var s = ctl.arena.ships.get(int(ctl.my().get("ship", 0)))
				if s == null or not s.alive:
					break
				var to: Vector3 = Vector3.ZERO
				if w[1] == "gate":
					var sy: Dictionary = gx.system(gx.ship_system(s))
					var nj: Array = gx.nearest_jump(s.global_position, gx.ship_system(s))
					if int(nj[0]) < 0:
						break
					to = sy.jumps[nj[0]]
				elif w[1] == "exchange":
					to = gx.to_world(gx.ship_system(s), gx.system(gx.ship_system(s)).station)
				elif w[1] == "foe":   # the nearest enemy or pirate in sight
					var near: Array = ctl.arena.ships.values().filter(func(o): return o.alive and o.team != s.team and ctl.arena.ships.has(o.ship_id))
					near.sort_custom(func(a1, b1): return a1.global_position.distance_to(s.global_position) < b1.global_position.distance_to(s.global_position))
					if near.is_empty():
						break
					to = near[0].global_position
				elif w[1] == "spot":   # what `home` last looked at
					to = _spot
				elif w[1] == "off":   # straight away from it
					to = s.global_position * 2.0 - _spot
				elif w[1] == "base":
					to = ctl.arena.match_rules.home_base(s.team).global_position
				elif w[1] == "find":   # what `give` put there last
					to = _spot
				else:
					var q: PackedFloat64Array = w[1].split_floats(",")
					to = Vector3(q[0], q[1], q[2])
				var rel: Vector2 = ctl.stick_toward(s, to)
				if rel.length() >= 0.5:
					var e := InputEventMouseMotion.new()
					e.position = get_viewport().get_visible_rect().size / 2.0
					e.relative = rel.limit_length(120.0)
					Input.parse_input_event(e)
					Input.flush_buffered_events()
				if till >= float(w[2]) or Engine.get_physics_frames() % 300 == 0:
					print("[drive] nose ", w[1], " ", roundi(s.global_position.distance_to(to)), " m, speed ", roundi(s.linear_velocity.length() if "linear_velocity" in s else -1.0), " at ", s.global_position)
			RenderingServer.render_loop_enabled = true
		"skip":
			RenderingServer.render_loop_enabled = false
			await _wait(n.call(1))
			RenderingServer.render_loop_enabled = true
		"raid":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var b: Node = a.match_rules.home_base(int(n.call(2)))
				var k := 0
				for s in a.ships.values():
					if s.team == int(n.call(1)) and s.alive and a.match_rules._fights(s):
						s.system = b.system
						s.global_position = b.global_position + Vector3(180.0 * k, 60, n.call(3))
						s.velocity = Vector3.ZERO
						k += 1
				print("[drive] raid with ", k)
		"pirates":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var me: Node = _who(a, "me")
				var ids: Array = a.get_node("Pirates")._spawn_group(me.system, "roam", me.global_position + Vector3(n.call(1), 80, 0), 3)
				for i in ids:
					a.ships[i].global_position = me.global_position + Vector3(n.call(1), 80, 60 * (i % 3))
				print("[drive] pirates ", ids)
		"mouse":
			print("[drive] mouse mode ", Input.mouse_mode, ", window has focus ", DisplayServer.window_is_focused())
			var pc: Node = _arena().controller
			var ps: Node = _who(_arena(), "me")
			print("[drive] lock on ", pc._lock_on, " locked ", pc.pilot_locked(), " target ", ps.target_id, " pick ", pc._pilot_pick(ps), " notice ", pc._notice.text, " a ", pc._notice.modulate.a)
		"least":
			ShipSystems.GOAL_LEAST = float(w[1])
		"chase":
			await _chase(_arena(), w[1], w[2], float(w[3]) * 1000.0, float(w[4]), float(w[5]))
		"flyby":
			await _flyby(_arena(), float(w[1]) * 1000.0, float(w[2]))
		"hunt":
			_comes_in = float(w[4]) if w.size() > 4 else 900.0
			await _hunt(_arena(), w[1], float(w[2]), w[3], w[5] if w.size() > 5 else "")
		"trade":
			var a := _arena()
			var st: Dictionary = a.economy.merchants.stations[0]
			var at: Vector3 = st.pos
			for h in 2:
				a.economy.haulers._launch(0)
			var k := 0
			for s: Node in a.ships.values():
				if not s.alive or s.design.get("base", false) or not (s.team == Haulers.TRADER_TEAM or a.match_rules._fights(s)):
					continue
				var mine: bool = s == _who(a, "me")
				s.system = int(st.sys)
				s.global_position = at + (Vector3(0, 60, n.call(1)) if mine else Vector3(-420.0 + 170.0 * (k % 6), 30.0 * (k % 3), 40.0 - 160.0 * (k / 6)))
				s.velocity = Vector3.ZERO
				k += int(not mine)
			print("[drive] trade: ", k, " ships round the station of system ", st.sys)
		"core":
			var a := _arena()
			var s := _who(a, w[2])
			var c: Dictionary = a.match_rules.cores[int(n.call(1))]
			a.match_rules._drop_core(int(n.call(1)), s.global_position + Vector3(0, 20, 0), "its vault was breached")
			c.sys = s.system
			print("[drive] core of ", w[1], " beside ", s.display_name(), ", team ", s.team)
		"loose":   # loose TEAM METRES: that team's Core lies loose so far before my nose, a little below it
			var a := _arena()
			var s := _who(a, "me")
			a.match_rules._drop_core(int(n.call(1)), s.global_position - s.global_basis.z * n.call(2) - s.global_basis.y * 6.0, "its vault was breached")
			a.match_rules.cores[int(n.call(1))].sys = s.system
		"beside":
			var a := _arena()
			var b: Node = a.match_rules.home_base(int(n.call(1)))
			var s := _who(a, w[3] if w.size() > 3 else "me")
			s.system = b.system
			s.global_position = b.global_position + Vector3(0, 60, n.call(2))
			s.velocity = Vector3.ZERO
		"fight":   # fight SECONDS: my hands at this seat, until something wants a decision
			await _fight_on(n.call(1))
		"crew":   # crew SECONDS: up from the seat and to work: fires, broken parts, batteries
			await _my_hands().phase_crew(n.call(1))
		"sit":   # sit SEAT: walk there and sit down
			print("[drive] sit ", w[1], ": ", await _my_hands().go_sit(w[1]))
		"gate":   # gate SYSTEM: 300 m before my system's jump point to that one, nose to it
			var a := _arena()
			var s := _who(a, "me")
			var g: Node = a.galaxy
			for q in g.data.systems:
				if str(q.name).to_lower() == w[1].to_lower() and g.system(g.ship_system(s)).jumps.has(q.id):
					var at: Vector3 = g.jump_point(g.ship_system(s), q.id)
					s.global_position = at + Vector3(0, 0, 300)
					s.global_basis = Basis.IDENTITY
					s.velocity = Vector3.ZERO
		"steer":   # steer DX DY: the left button held, the mouse moves so far (the pilot's drag)
			var mid := get_viewport().get_visible_rect().size / 2.0
			await _mouse(mid, MOUSE_BUTTON_LEFT, true)
			for k in 10:
				var e := InputEventMouseMotion.new()
				e.relative = Vector2(n.call(1), n.call(2)) / 10.0
				e.screen_relative = e.relative
				e.button_mask = MOUSE_BUTTON_MASK_LEFT
				e.position = mid
				get_tree().root.push_input(e)
				await get_tree().process_frame
			await _mouse(mid, MOUSE_BUTTON_LEFT, false)
		"rock":   # rock METRES [UP]: the nearest rock with ore lies so far ahead, UP metres over the nose
			var ar := _arena()
			var s := _who(ar, "me")
			var ec = ar.economy
			var near := -1
			for i in ec.rock_info.size():
				if ec.rock_info[i].amount > 1.0 and ar.rocks[i][1] >= 10.0 and ec.asteroids.minable(i) and ec.same_sys(ec.rock_sys(i), ec.sys_of(s)) and (near < 0
						or ar.rocks[i][0].distance_to(s.global_position) < ar.rocks[near][0].distance_to(s.global_position)):
					near = i
			if near >= 0:
				s.global_basis = Basis.IDENTITY
				s.global_position = ar.rocks[near][0] + Vector3(0, -(n.call(2) if w.size() > 2 else 0.0), ar.rocks[near][1] + s.radius + n.call(1))
				s.velocity = Vector3.ZERO
				print("[drive] rock %d, radius %.0f" % [near, ar.rocks[near][1]])
		"turn":   # turn YAW PITCH: my ship stands so, in degrees
			var s := _who(_arena(), "me")
			s.global_basis = Basis.from_euler(Vector3(deg_to_rad(n.call(2)), deg_to_rad(n.call(1)), 0.0))
			s.velocity = Vector3.ZERO
		"star":   # star PROGRESS R TURN: my system turns to strange matter, so far (0..1); I look at its star from R of its radii off, its crystal turned by TURN degrees
			var a := _arena()
			var me := _who(a, "me")
			var ph: Node = a.galaxy.phenomena
			var sy: Dictionary = a.galaxy.system(a.galaxy.ship_system(me))
			if not ph.seeds.has(sy.id):
				ph.seed_system(sy.id, me.team)
			ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * n.call(1)
			if w.size() > 2:
				var way: Vector3 = (me.global_position - sy.offset).normalized()
				if w.size() > 3:
					for q: Node3D in a.galaxy._centre_nodes[sy.id].find_children("Stone", "MeshInstance3D", true, false):
						q.rotation.y = deg_to_rad(n.call(3))
				me.global_position = sy.offset + way * float(GalaxyGen.star_of(sy).r) * n.call(2)
				me.global_basis = Basis.looking_at(-way, Vector3.UP)
				me.velocity = Vector3.ZERO
			print("[drive] star ", sy.name, " ", ph.seed_progress(sy), " r ", GalaxyGen.star_of(sy).r, " off ", me.global_position.distance_to(sy.offset))
		"world":   # world R SIDE: the system's biggest world, from R of its radii off, SIDE degrees round from the star
			var a := _arena()
			var me := _who(a, "me")
			var sy: Dictionary = a.galaxy.system(a.galaxy.ship_system(me))
			var big: Array = []
			for p in sy.planets:
				if big.is_empty() or float(p[1]) > float(big[1]):
					big = p
			if not big.is_empty():
				var at: Vector3 = big[0]
				var sun: Vector3 = (sy.offset - at).normalized()
				var way := sun.rotated(Vector3.UP, deg_to_rad(n.call(2)))
				me.global_position = at + way * float(big[1]) * n.call(1)
				me.global_basis = Basis.looking_at(-way, Vector3.UP)
				me.velocity = Vector3.ZERO
			print("[drive] world ", big)
		"site":   # site R SIDE: the nearest landing site, from R of its world's radii off, SIDE degrees round from straight above it
			var a := _arena()
			var me := _who(a, "me")
			var sy: Dictionary = a.galaxy.system(a.galaxy.ship_system(me))
			var best: Dictionary = {}
			for si: Dictionary in sy.get("sites", []):
				var c := LandingSites.centre(sy, si)
				if best.is_empty() or c.distance_to(me.global_position - sy.offset) < LandingSites.centre(sy, best).distance_to(me.global_position - sy.offset):
					best = si
			print("[drive] site ", best)
			if not best.is_empty():
				var mid: Vector3 = sy.offset + LandingSites.centre(sy, best)
				var p: Array = sy.planets[int(best.world)]
				var way: Vector3 = (sy.offset + (best.pos as Vector3) - mid).normalized().rotated(Vector3.UP, deg_to_rad(n.call(2)))
				me.global_position = mid + way * float(p[1]) * n.call(1)
				me.global_basis = Basis.looking_at(-way, Vector3.UP)
				me.velocity = Vector3.ZERO
		"breaks":
			_arena().match_rules.cores[int(n.call(1))].countdown = n.call(2)
			print("[drive] core ", w[1], " is ", _arena().match_rules.cores[int(n.call(1))])
		"rock_of":   # rock_of MATERIAL|rare METRES: my ship so far before the nearest rock of it, nose beside it
			var a: Node = _arena()
			var me: Node = _who(a, "me")
			var best := -1
			for i in a.rocks.size():
				var m: String = a.economy.rock_info[i].material
				if (m == w[1] or w[1] == "rare" and Items.is_rare(m)) and a.rock_nodes[i] != null and a.rock_nodes[i].is_visible_in_tree() and a.rocks[i][1] < 20.0 and (best < 0 or a.rocks[i][1] > a.rocks[best][1]):
					best = i
			if best < 0 and Items.is_rare(w[1]):   # none here: a Ferrite rock becomes one, before its first cut
				for i in a.rocks.size():
					if a.economy.rock_info[i].material == "ferrite" and a.rock_nodes[i] != null and a.rock_nodes[i].is_visible_in_tree() and a.rocks[i][1] < 20.0 and (best < 0 or a.rocks[i][1] > a.rocks[best][1]):
						best = i
				if best >= 0:
					a.economy.rock_info[best].material = w[1]
					a.rock_nodes[best].get_node("Studs").free()
					a.economy.view.dress(a.rock_nodes[best], w[1], a.rocks[best][1], RandomNumberGenerator.new())
			if best < 0:
				print("[drive] no rock of ", w[1])
				return
			var c: Vector3 = a.rocks[best][0]
			var to: Vector3 = (c - me.global_position).normalized()
			me.global_position = c - to * (a.rocks[best][1] + n.call(2))
			me.global_basis = Basis.looking_at(to.rotated(Vector3.UP, 0.12), Vector3.UP)
			me.velocity = Vector3.ZERO
			print("[drive] rock ", best, " ", w[1], " r ", a.rocks[best][1])
		"post":   # post METRES: a finished field post of my team, so far before my nose
			var a: Node = _arena()
			var me: Node = _who(a, "me")
			var p: Node = a.ships[a.spawn_design(me.team, FieldPost.NAME, me.global_position, 0.0, 0, FieldPost.design(), a.economy.sys_of(me))]
			p.global_position = me.global_transform * Vector3(0, 0, -(n.call(1) + p.radius + me.radius))
			print("[drive] post r ", p.radius, " docked ", a.economy.docked_base(me) == p)
		"row":   # row METRES MATERIAL MATERIAL ...: copies of such rocks, all 9 m, side by side before my nose
			var a: Node = _arena()
			var me: Node = _who(a, "me")
			for k in range(2, w.size()):
				var at := -1
				for i in a.rocks.size():
					if a.economy.rock_info[i].material == w[k] and a.rock_nodes[i] != null and (at < 0 or absf(a.rocks[i][1] - 9.0) < absf(a.rocks[at][1] - 9.0)):
						at = i
				var made := at < 0   # none in this galaxy: a Ferrite rock with that ore on it
				if made:
					for i in a.rocks.size():
						if a.economy.rock_info[i].material == "ferrite" and a.rock_nodes[i] != null and (at < 0 or absf(a.rocks[i][1] - 9.0) < absf(a.rocks[at][1] - 9.0)):
							at = i
				var c: Node3D = a.rock_nodes[at].duplicate()
				a.add_child(c)
				c.visible = true
				if made:
					c.get_node("Studs").free()
					a.economy.view.dress(c, w[k], a.rocks[at][1], RandomNumberGenerator.new())
				c.scale *= 9.0 / a.rocks[at][1]
				c.global_position = me.global_transform * Vector3((k - (w.size() + 1) * 0.5) * 22.0, 4.0, -(n.call(1) + 9.0 + me.radius))
				print("[drive] row ", w[k], " r ", a.rocks[at][1])
		"home":   # home METRES TURN [UP] [foe]: my ship so far from my (the enemy's) Outpost's hull, TURN degrees round it, nose to it
			var me: Node = _who(_arena(), "me")
			var b: Node = _arena().match_rules.home_base(1 - me.team if "foe" in w else me.team)
			var off := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(n.call(2)))
			me.global_position = b.to_global(off * (b.radius + n.call(1)) + Vector3.UP * (n.call(3) if w.size() > 3 else 0.0))
			me.global_basis = Basis.looking_at(b.global_position - me.global_position, Vector3.UP)
			me.velocity = Vector3.ZERO
			me.system = b.system
			_spot = b.global_position
			print("[drive] home r ", b.radius, " windows ", ShipInterior.window_faces(b).size())
		"shell":   # shell NAME TURN UP METRES [foe]: my (the enemy's) Outpost from outside, no ship in the way
			var b: Node = _arena().match_rules.home_base(1 - _who(_arena(), "me").team if "foe" in w else _who(_arena(), "me").team)
			var v := SubViewport.new()
			v.size = Vector2i(1600, 900)
			v.world_3d = b.get_world_3d()
			v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var cam := Camera3D.new()
			cam.fov = 40.0
			cam.far = 200000.0
			cam.cull_mask = Clarity.LAYER_OUTSIDE | 1
			v.add_child(cam)
			add_child(v)
			var at: Vector3 = b.to_global(Vector3(0, 0, -1).rotated(Vector3.RIGHT, deg_to_rad(n.call(3))).rotated(Vector3.UP, deg_to_rad(n.call(2))) * n.call(4))
			cam.look_at_from_position(at, b.global_position, Vector3.UP)
			cam.current = true
			for _k in 6:
				await RenderingServer.frame_post_draw
			v.get_texture().get_image().save_png("%s/%s.png" % [dir, w[1]])
			v.queue_free()
		"bare":   # bare NAME: a still of space alone, no plate, no word
			for q in get_tree().root.find_children("*", "Control", true, false):
				if q.get("_subs") is Array and q.get("_holders") is Array:
					await RenderingServer.frame_post_draw
					q._subs[0].get_texture().get_image().save_png("%s/%s.png" % [dir, w[1]])
					print("[drive] bare ", w[1], " at ", q._subs[0].get_camera_3d().unproject_position(_spot))
		"cost":   # cost NAME: frame time with and without every node whose name begins so, in turns
			var parts: Array = get_tree().root.find_children(w[1] + "*", "Node3D", true, false)
			var took := [[], []]   # the middle of many, so one hiccup does not count
			for round_no in 80:
				for p: Node3D in parts:
					if is_instance_valid(p):
						p.visible = round_no % 2 == 0
				await get_tree().process_frame
				for f in 2:
					var t0 := Time.get_ticks_usec()
					await get_tree().process_frame
					took[round_no % 2].append((Time.get_ticks_usec() - t0) / 1000.0)
			for p: Node3D in parts:
				if is_instance_valid(p):
					p.visible = true
			for t: Array in took:
				t.sort()
			var yes: float = took[0][took[0].size() / 2]
			var no: float = took[1][took[1].size() / 2]
			print("[drive] cost %s parts %d with %.1f without %.1f ms: %.1f %%" % [w[1], parts.size(), yes, no, (yes / no - 1.0) * 100.0])
		"fly":   # fly DESIGN: I sit in such a ship where mine was
			var a := _arena()
			var s := _who(a, "me")
			var id: int = a.spawn_ship_at(s.team, w[1], DesignLib.get_design(w[1]), s.global_position, 0.0, int(s.system))
			a.ships[id].global_transform = s.global_transform
			a._put_in_seat(1, id, "helm")
			a._sync_crew.rpc(a.crew)
			s.global_position.y += 3000.0
		"lid":   # lid: how far the shutters of the base I looked at are shut, and how far I am from it
			for v: Node in get_tree().root.find_children("VaultLid", "", true, false):
				if v.ship.global_position.distance_to(_spot) < 5.0:
					print("[drive] lid %.2f at %d m, t %.1f, hits count %.3f" % [v.shut, _who(_arena(), "me").global_position.distance_to(_spot), Defs.game_time(), BattleStations.through(v.ship, v.part, _arena())])
		"shut":   # shut on | off: the shutters over every Outpost's vault, held so
			for b in _arena().ships.values():
				if BattleStations.has(b):
					b.set_meta("battle", {"look": INF, "until": INF if w[1] == "on" else -INF, "shells": {}})
		"fuel":   # a full jump tank, as the dock gives
			_arena().economy.jumps_left[_who(_arena(), "me").ship_id] = 2
		"silence":   # the nearest field post falls silent
			for q in _arena().ships.values():
				if FieldPost.is_post(q):
					q.damage_module(q.types.find("reactor"), 1e6, 0.0, _arena())
					print("[drive] post wreck ", Hulk.is_wreck(q))
		"see":   # see exchange|nest|post METRES TURN: alone before such a place, nose to it
			var a := _arena()
			var me := _who(a, "me")
			var at := Vector3.ZERO
			if w[1] == "exchange":
				at = a.economy.merchants.stations[0].pos
				me.system = int(a.economy.merchants.stations[0].sys)
			else:
				for q in a.ships.values():
					if (q.alive or Hulk.is_wreck(q)) and (w[1] == "nest" and str(q.design.get("name", "")).to_lower().contains("nest") or w[1] == "post" and FieldPost.is_post(q) or w[1] == str(q.design.get("name", "")).to_lower()):
						at = q.global_position
						me.system = q.system
			if w[1] == "find":   # see find M TURN YAW KIND: the nearest such find of the map
				for sy in a.galaxy.system_count():
					for f in a.galaxy.system(sy).get("finds", []):
						if f.kind == w[5]:
							at = a.galaxy.to_world(sy, f.pos)
							me.system = sy
				print("[drive] find ", w[5], " ", at, " in ", me.system)
			var way := Vector3(0, 0.12, 1).normalized().rotated(Vector3.UP, deg_to_rad(n.call(3)))
			me.global_position = at + way * n.call(2)
			me.global_basis = Basis.looking_at(-way, Vector3.UP).rotated(Vector3.UP, deg_to_rad(n.call(4) if w.size() > 4 else 0.0))
			me.velocity = Vector3.ZERO
			_spot = at
			print("[drive] see ", w[1], " ", at)
		"claim":   # somebody of my team has sat down in the abandoned ship
			for q in _arena().ships.values():
				if q.team == Finds.TEAM:
					_arena().economy.finds.claim(q, int(_who(_arena(), "me").team))
		"give":   # give KIND METRES SIDE [TIER] [SEED]: a find so far before my nose
			var a := _arena()
			var me := _who(a, "me")
			var at: Vector3 = me.global_position + me.global_basis * Vector3(n.call(3), 0, -n.call(2))
			_spot = at
			print("[drive] give ", a.economy.spawn_find({"kind": w[1], "tier": int(n.call(4)) if w.size() > 4 else 1, "pos": at, "sys": int(me.system), "seed": int(n.call(5)) if w.size() > 5 else 7}))
		"rack":   # rack METRES: my ship so far before the rack of a cache the map has, nose to it (the goods are out)
			var a := _arena()
			var me := _who(a, "me")
			for i: int in a.rock_info.size():
				if a.rock_info[i].get("rock_kind", "") == "rack":
					_spot = a.rocks[i][0]
					a.galaxy.place(me, int(a.rock_info[i].system), _spot + Vector3(0, 0, n.call(1)))
					me.global_basis = Basis.IDENTITY
					me.velocity = Vector3.ZERO
					break
			print("[drive] rack ", _spot)
		"yaw":   # my ship turns by so many degrees
			_who(_arena(), "me").rotate_y(deg_to_rad(n.call(1)))
			_who(_arena(), "me").velocity = Vector3.ZERO
		"attable":   # attable DX DZ: I stand that far from the captain's table of the ship I am in
			var s := _who(_arena(), "me")
			for c: ChartTable in get_tree().root.find_children("*ChartTable*", "", true, false):
				if c.ship == s:
					print("[drive] a table at ", s.to_local(c.global_position), " glass ", c.reach, " parts ", c.count)
					_arena()._put_on_foot(1, s.ship_id, s.to_local(c.global_position) + Vector3(n.call(1), 0, n.call(2)))
		"tabletop":   # tabletop NAME: every such table near me from close above, a still each
			var k := 0
			for c: ChartTable in get_tree().root.find_children("*", "", true, false).filter(func(q: Node) -> bool: return q is ChartTable):
				print("[drive] table ", c.ship.display_name(), " guns from ", c.guns_from, " seen ", c.is_visible_in_tree(), " answers ", c.answers, " hurt ", c.hurt)
				if not c.is_visible_in_tree() or "guns" in w and c.guns_from < 0:
					continue
				var v := SubViewport.new()
				v.size = Vector2i(900, 700)
				v.world_3d = c.get_world_3d()
				v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				var cam := Camera3D.new()
				cam.fov = 40.0
				cam.near = 0.02
				cam.cull_mask = get_viewport().get_camera_3d().cull_mask
				v.add_child(cam)
				add_child(v)
				cam.global_transform = c.global_transform * Transform3D(Basis(Vector3.RIGHT, -1.3), Vector3(0, 0.85 + 1.0, 0.27))
				cam.current = true
				for _k in 3:
					await RenderingServer.frame_post_draw
				v.get_texture().get_image().save_png("%s/%s%d.png" % [dir, w[1], k])
				v.queue_free()
				k += 1
		"chart":   # chart DESIGN: the captain's table where I stand shows that ship
			var a := _arena()
			var s := _who(a, "me")
			var id: int = a.spawn_ship_at(s.team, w[1], DesignLib.get_design(w[1]), s.global_position + Vector3(0, 4000, 0), 0.0, int(s.system))
			await _wait(1.0)
			for c: ChartTable in get_tree().root.find_children("*ChartTable*", "", true, false):
				if c.ship == s or c.has_meta("lent"):
					c.set_meta("lent", true)
					c._plain.clear()
					c._on = []
					c.ship = a.ships[id]
					c.refresh()
					print("[drive] table shows ", w[1], " parts ", c.count, " hurt ", c.hurt)
		"tablecost":   # frame time with the captain's tables and without, turn about, middle values
			var all := get_tree().root.find_children("*ChartTable*", "", true, false)
			var ms := [[], []]
			for turn in 40:
				for c: Node3D in all:
					c.visible = turn % 2 == 0
				await get_tree().process_frame
				await get_tree().process_frame
				for _k in 6:
					var t0 := Time.get_ticks_usec()
					await get_tree().process_frame
					ms[turn % 2].append((Time.get_ticks_usec() - t0) / 1000.0)
			for m: Array in ms:
				m.sort()
			print("[drive] tables cost: with ", ms[0][120 / 2], " ms, without ", ms[1][120 / 2], " ms")
		"tables":   # what the captain's tables cost: a look, and a new picture after damage
			for c: ChartTable in get_tree().root.find_children("*ChartTable*", "", true, false):
				var t0 := Time.get_ticks_usec()
				for _k in 20:
					c.refresh()
				var t1 := Time.get_ticks_usec()
				for _k in 20:
					c._seen = 0
					c.refresh()
				print("[drive] table parts ", c.count, " look ", (t1 - t0) / 20, " us, new picture ", (Time.get_ticks_usec() - t1) / 20, " us, corners ", c._v.size())
		"zero":   # zero FAMILY: for a second every such part of my ship has no strength left, and none breaks off
			var s := _who(_arena(), "me")
			s.set_meta("mercy", [])   # without its reactor a ship is a wreck, and I would be out of it
			for _k in 90:
				for i in s.types.size():
					if Defs.family(s.types[i]) == w[1] and not s.ghost[i]:
						s.hp[i] = 0.0
				await get_tree().process_frame
		"smash":   # smash FAMILY: the first such part of my ship is broken, not lost
			var s := _who(_arena(), "me")
			for i in s.types.size():
				if Defs.family(s.types[i]) == w[1] and s.hp[i] > 0.0:
					s.damage_module(i, 9999.0, 0.0, _arena())
					break
		"hurt":   # hurt FAMILY SHARE: every such part of my ship keeps that share
			var s := _who(_arena(), "me")
			for i in s.types.size():
				if Defs.family(s.types[i]) == w[1]:
					s.hp[i] = s.max_hp[i] * n.call(2)
		"lights":   # what the dock lights of every base show me
			for s in _arena().ships.values():
				var l: Node = s.find_child("DockLights", true, false)
				if l != null:
					print("[drive] base of team ", s.team, " lit ", l.lit, " berth ", l.berth, " docked ", _arena().economy.docked_base(_who(_arena(), "me")) == s, " away ", roundi(s.global_position.distance_to(_who(_arena(), "me").global_position)))
		"shoot":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, w[1]])
		"wound":
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.get("match_rules") != null and q.has_method("request_seat")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				for i in s.hp.size():
					s.hp[i] *= n.call(1)
		"homehit":   # homehit FAMILY SHARE [n] [foe]: such a part of my (the enemy's) Outpost (all, or the nth) keeps so much of its strength; below 0 = it is shot off
			var a := _arena()
			var b: Node = a.match_rules.home_base(1 - _who(a, "me").team if "foe" in w else _who(a, "me").team)
			var these := range(b.types.size()).filter(func(i): return b.types[i] == w[1])
			for i: int in these if w.size() < 4 or w[3] == "foe" else [these[int(n.call(3))]]:
				if n.call(2) < 0.0:
					b.damage_module(i, 9999.0, 0.0, a)
					b.damage_module(i, 9999.0, 0.0, a)
				else:
					b.set_module_hp(i, b.max_hp[i] * n.call(2))
		"homewalk":   # homewalk FAMILY,FAMILY..: I stand in every such room of my Outpost in turn, a still of each
			var a := _arena()
			var b: Node = a.match_rules.home_base(_who(a, "me").team)
			var tour := RoomTour.new()
			for i: int in b.types.size():
				if not (b.types[i] in w[1].split(",") or Defs.family(b.types[i]) in w[1].split(",")):
					continue
				a._put_on_foot(1, b.ship_id, tour.spot(b, i))
				a._sync_crew(a.crew)
				await _wait(1.2)
				var c: Vector3i = b.cells[i]
				get_viewport().get_texture().get_image().save_png("%s/%s_%d_%d_%d.png" % [dir, b.types[i], c.y, c.x, c.z])
			tour.free()
		"lose", "stand", "cockpit":   # lose/stand FAMILY [n]: that part is shot away / I stand in it; cockpit SHARE: its battery
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				if w[0] == "cockpit":
					s.store[Supply.cockpit_of(s)] = s.store_max[Supply.cockpit_of(s)] * n.call(1)
					continue
				var these := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == w[1] and s.hp[i] > 0.0)
				if "home" in w:   # stand window N home: in my Outpost, at its Nth window
					s = a.match_rules.home_base(s.team)
					these = ShipInterior.window_faces(s).map(func(f): return int(f[4]))
				var i: int = these[int(n.call(2)) if w.size() > 2 else 0]
				if w[0] == "stand":
					a._put_on_foot(1, s.ship_id, ShipInterior.tile_center(s.cells[i]))
				else:
					s.damage_module(i, 9999.0, 0.0, a)
					s.damage_module(i, 9999.0, 0.0, a)
				print("[drive] ", w, " part ", i, " at ", s.cells[i])
		"four":   # four METRES [live]: a ship of every team in front of me, side by side, held still; live = they fight
			var a := _arena()
			var s := _who(a, "me")
			var cam: Camera3D = a.controller._split._cams[0] if a.controller._split_on() else get_viewport().get_camera_3d()
			var where := func(t: int) -> Vector3:
				return cam.project_position(Vector2([430, 500, 960, 760][t], [330, 230, 380, 170][t]), n.call(1) - 40.0 * int(t == 1))
			var them: Array[Node] = []
			for t in 4:
				var id: int = a.spawn_ship_at(t, "Ranger", DesignLib.get_design("Ranger"), where.call(t), 0.0, int(s.system))
				var q: Node = a.ships[id]
				if "live" in w:
					continue
				q.set_meta("bots_gone", true)
				a.crew[900 + id] = {"team": t, "ship": id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
				for i in q.types.size() if t == s.team else 0:   # a friend has a name when it is nearly lost
					if Defs.family(q.types[i]) == "reactor":
						q.hp[i] = q.max_hp[i] * 0.1
				them.append(q)
			for _k in 0 if "live" in w else 40:   # they stay there for the next still
				for t in 4:
					them[t].global_position = where.call(t)
					them[t].velocity = Vector3.ZERO
				await get_tree().process_frame
		"mate":   # mate DESIGN METRES: a crewed ship of ours beside mine, it fights by itself
			var a := _arena()
			var s := _who(a, "me")
			a.spawn_ship_at(int(s.team), w[1], DesignLib.get_design(w[1]), s.global_position + s.global_basis * Vector3(n.call(2), 30.0, 0.0), 0.0, int(s.system))
		"foes":   # foes DESIGN N METRES: N of them of the next team before my ship, crewed, and they fight
			var a := _arena()
			var s := _who(a, "me")
			for k in int(n.call(2)):
				var id: int = a.spawn_ship_at((int(s.team) + 1) % 2, w[1], DesignLib.get_design(w[1]), s.global_position + s.global_basis * Vector3(90.0 * k, 30.0, -n.call(3)), 0.0, int(s.system))
				print("[drive] foe ", a.ships[id].display_name(), " ", id)
		"film":   # film SECONDS EVERY NAME: a still every so many seconds, and what the plates say each time
			if w.size() > 4:   # hands: I play at this seat meanwhile; feet: I work on foot
				if w[4] == "hands":
					_fight_on(n.call(1))
				else:
					_my_hands().phase_crew(n.call(1))
			var t := 0.0
			var k := 0
			while t < n.call(1):
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/%s_%02d.png" % [dir, w[3], k])
				var a := _arena()
				var c: Dictionary = a.crew[1]
				var s: Node = a.ships.get(int(c.ship) if int(c.ship) != 0 else int(c.walk))
				print("[film] %s_%02d %s hull %s | %s | %s | %s" % [w[3], k, c.seat, "gone" if s == null else "%d%%" % roundi(100.0 * s.health_fraction()), a.controller.notice_now(), a.controller._volley_bar.head_now, a.controller.walk_hud.rows_drawn])
				k += 1
				RenderingServer.render_loop_enabled = false
				await _wait(maxf(n.call(2) - 0.4, 0.1))
				RenderingServer.render_loop_enabled = true
				await _wait(0.4)
				t += n.call(2)
		"outside":   # outside [METRES] [N]: N plates of my ship's back are hurt, and I float in my suit so far over the first, looking at it
			var a := _arena()
			var s := _who(a, "me")
			var top := {}   # the topmost part of each column
			for i in s.types.size():
				var c: Vector3i = s.cells[i]
				if not top.has(Vector2i(c.x, c.z)) or s.cells[top[Vector2i(c.x, c.z)]].y < c.y:
					top[Vector2i(c.x, c.z)] = i
			var plates: Array = top.values().filter(func(i: int) -> bool: return Defs.family(s.types[i]) in ShipInterior.STRUCTURE)
			plates.sort_custom(func(x: int, y: int) -> bool: return s.cell_pos(x).length() < s.cell_pos(y).length())
			for i: int in plates.slice(0, int(n.call(2)) if w.size() > 2 else 3):
				s.hp[i] = s.max_hp[i] * 0.3
			var up: Vector3 = s.global_basis.y
			a.eva_start(1, s.global_transform * s.cell_pos(plates[0]) + up * (n.call(1) if w.size() > 1 else 4.0), s.velocity, s)
			await _wait(0.5)
			a.controller._walk_yaw = 0.0
			a.controller._look_pitch = -0.7
			print("[drive] outside over part ", plates[0], " of ", s.display_name(), ", ", plates.size(), " plates on its back")
		"aboard":   # aboard DESIGN FAMILY: I stand in that room of the nearest enemy ship of that design, as after a landing
			var a := _arena()
			var mine := _who(a, "me")
			var foes: Array = a.ships.values().filter(func(o: Node) -> bool: return o.alive and o.team != a.crew[1].team and o.design.name == w[1] and o.system == mine.system)
			foes.sort_custom(func(x, y): return x.global_position.distance_to(mine.global_position) < y.global_position.distance_to(mine.global_position))
			if not foes.is_empty():
				var o: Node = foes[0]
				var i: int = (range(o.types.size()).filter(func(k): return Defs.family(o.types[k]) == w[2]) + [0])[0]
				a._put_on_foot(1, o.ship_id, ShipInterior.tile_center(ShipInterior.nearest_walkable(o, o.cells[i])))
				a._sync_crew.rpc(a.crew)
				print("[drive] aboard %s, %d m off" % [o.display_name(), o.global_position.distance_to(mine.global_position)])
		"pods":   # pods N: a Wasp of team 1 before my ship, my shield down, N of its crew on the way to me
			var a := _arena()
			var s := _who(a, "me")
			for i in s.types.size():
				if Defs.family(s.types[i]) == "shield":
					s.damage_module(i, s.hp[i], 0.0, a)
			var wid: int = a.spawn_ship_at(1, "Wasp", DesignLib.get_design("Wasp"), s.global_position - s.global_basis.z * 150.0, 0.0, int(s.system))
			var foe: Node = a.ships[wid]
			var bays := range(foe.types.size()).filter(func(i): return foe.types[i] == "pod")
			for k in int(n.call(1)):
				var id := BotBoard.make(a, foe, ["gun1", "helm"][k % 2])
				a.bot_minds[id]["on"] = s.ship_id
				a._launch(id, a.crew[id], foe, bays[k % bays.size()], (s.global_position - foe.global_position).normalized())
				await _wait(1.0)
		"rock_ship":   # rock_ship DESIGN METRES: I fly that ship, its nose to the nearest full rock of this system
			var a := _arena()
			var s := _who(a, "me")
			var best := -1
			for k in a.rocks.size():
				if a.economy.rock_sys(k) == int(s.system) and a.economy.rock_info[k].amount > 50.0 and (best < 0 or a.rocks[k][0].distance_to(s.global_position) < a.rocks[best][0].distance_to(s.global_position)):
					best = k
			if best < 0:
				print("[drive] no rock here")
				return
			var at: Vector3 = a.rocks[best][0]
			var id: int = a.spawn_ship_at(s.team, w[1], DesignLib.get_design(w[1]), at + Vector3(0, 0, float(a.rocks[best][1]) + n.call(2)), 0.0, int(s.system))
			a._put_in_seat(1, id, "helm")
			a._sync_crew.rpc(a.crew)
			await _wait(0.5)
			a.ships[id].global_transform = Transform3D(Basis.IDENTITY, at + Vector3(0, 0, float(a.rocks[best][1]) + n.call(2)))
			a.ships[id].velocity = Vector3.ZERO
			print("[drive] in a ", w[1], " at rock ", best)
		"foe_at":   # foe_at X Y METRES: the nearest enemy stands there in the picture (1280 x 720)
			var a := _arena()
			var s := _who(a, "me")
			var foes: Array = a.ships.values().filter(func(q): return q.alive and q.team != s.team and q.system == s.system and not q.design.get("base", false))
			if foes.is_empty():
				print("[drive] no enemy here")
				return
			foes.sort_custom(func(q, o): return q.global_position.distance_to(s.global_position) < o.global_position.distance_to(s.global_position))
			for _k in 20:   # it stays there for the next still
				var cam := get_viewport().get_camera_3d()
				var spot := cam.project_position(Vector2(n.call(1), n.call(2)), n.call(3))
				if cam.global_position.distance_to(s.global_position) > 2000.0:   # drawn round its system's own middle
					spot += s.global_position - cam.global_position + cam.global_basis.z * 30.0
				foes[0].global_position = spot
				foes[0].velocity = Vector3.ZERO
				await get_tree().process_frame
		"hit_home":   # a foe hits our Outpost
			ShipSystems.mark_foe_hit(_arena().match_rules.home_base(0), 1)
		"news":   # news WORDS: said at the top, as the game says it
			_arena().controller._show_notice(line.substr(5))
			await _wait(0.3)
			print("[drive] news at ", Clarity.notice_rect, ", aim ring ", Clarity.stick_ring, ", sights ", Clarity.sights())
		"breach", "fire":   # breach/fire FAMILY [n]: a hole or a fire beside that part of my ship
			var s := _who(_arena(), "me")
			var these := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == w[1] and s.hp[i] > 0.0)
			var at: Vector3i = ShipSystems._room_of(s, these[int(n.call(2)) if w.size() > 2 else 0])
			if w[0] == "fire":
				Hazards._set_fire(s, at, 1.0)
			else:
				var b: Dictionary = s.breaches.duplicate()
				b[at] = 0.0
				s.breaches = b
			print("[drive] ", w, " at ", at)
		"stun":   # as from a stun EMP at the cockpit
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				ShipSystems._stun_near(s, ShipSystems._c(s, Supply.cockpit_of(s)))
		"die":   # die [fight] [weak]: I die, my ship is under fire, its last cockpit all but gone
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				if "fight" in w:
					s.set_meta("foe_hit_t", Defs.game_time() + 60.0)
				if "weak" in w:
					var at := NearEnd.last_of(s, "brain")
					s.hp[at] = s.max_hp[at] * 0.15
				a._kill(1, "shot")
		"where":   # my tile and the four beside it: is there a way, is a door shut
			for a in get_tree().root.find_children("*", "", true, false).filter(func(q): return q.has_method("eva_step_out")):
				var s: Node = a.ships[a.crew[1].ship if int(a.crew[1].ship) != 0 else a.crew[1].walk]
				var at: Vector3 = a.avatar_pos[1][1] if a.avatar_pos.has(1) else Vector3.ZERO
				var t: Vector3i = ShipInterior.tile_of(at)
				print("[drive] where ", at, " tile ", t, " of ", s.display_name())
				print("[drive]   ladders up at ", ShipInterior.tiles(s).keys().filter(func(q): return ShipInterior.has_ladder(s, q, 1)))
				for d: Vector3i in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
					print("[drive]   ", d, " ", ShipInterior.room_here(s, ShipInterior.tile_center(t + d)), " walkable ", ShipInterior.walkable(s, t + d), " connected ", ShipInterior.connected(s, t, t + d), " shut ", ShipInterior.door_blocks(s, t, t + d))
		"speed": Engine.time_scale = n.call(1)
		"key":
			await _key(w[1], true)
			await _key(w[1], false)
		"hold":
			await _key(w[1], true)
			RenderingServer.render_loop_enabled = false
			await _wait(n.call(2))
			RenderingServer.render_loop_enabled = true
			await _key(w[1], false)
		"look":   # look DX DY: the mouse moves so far (a gun's sight)
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(n.call(1), n.call(2))
			e.screen_relative = e.relative
			e.position = get_viewport().get_visible_rect().size / 2.0
			get_tree().root.push_input(e)
			await get_tree().process_frame
		"trigger":   # trigger on | off: the left button stays down
			await _mouse(get_viewport().get_visible_rect().size / 2.0, MOUSE_BUTTON_LEFT, w[1] == "on")
			var b := InputEventMouseButton.new()
			b.button_index = MOUSE_BUTTON_LEFT
			b.pressed = w[1] == "on"
			Input.parse_input_event(b)   # code that asks whether it is down
		"down": await _key(w[1], true)
		"up": await _key(w[1], false)
		"type":
			for c in line.substr(5):
				var e := InputEventKey.new()
				e.unicode = c.unicode_at(0)
				e.pressed = true
				get_tree().root.push_input(e)
				await get_tree().process_frame
		_:
			var at := Vector2(n.call(1), n.call(2))
			await _mouse(at)
			match w[0]:
				"click", "right", "double":
					var b := MOUSE_BUTTON_RIGHT if w[0] == "right" else MOUSE_BUTTON_LEFT
					await _mouse(at, b, true)
					await _mouse(at, b, false)
					if w[0] == "double":
						await _mouse(at, b, true, true)
						await _mouse(at, b, false)
				"press": await _mouse(at, MOUSE_BUTTON_LEFT, true)
				"release": await _mouse(at, MOUSE_BUTTON_LEFT, false)
				"drag":
					var to := Vector2(n.call(3), n.call(4))
					await _mouse(at, MOUSE_BUTTON_LEFT, true)
					for k in 8:
						await _mouse(at.lerp(to, (k + 1) / 8.0))
					await _mouse(to, MOUSE_BUTTON_LEFT, false)
				"wheel":
					for k in absi(int(n.call(3))):
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, true)
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, false)
