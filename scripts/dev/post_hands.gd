extends "res://scripts/dev/contract_hands.gd"
## A lone Prospector works the best field one gate away, by hand (real mouse and
## keys): with --hand-post a field post stands beside the field, else it unloads
## at home. --hand-home: it never leaves the home system.
##   xvfb-run ... -- --offline --galaxy --economy --seed=9 --no-bot-teams --pirates=0 \
##     --no-loading --playtest=postmine --qa-secs=900 [--hand-post|--hand-home] --shots=DIR/s

const MINER := "Prospector"

var field_sys := 0
var field := Vector3.INF
var sink: Node = null
var got := 0.0


func _run() -> void:
	await wait(3.0)
	var args := OS.get_cmdline_user_args()
	econ = arena.economy
	g = arena.galaxy
	team = me().team
	base = econ.team_bases(team)[0]
	home_sys = econ.sys_of(base)
	field_sys = home_sys
	econ.team_bots_on = false
	econ.bank_owed.erase(team)
	econ.set_materials(base, {"volatiles": 200.0, "ferrite": 400.0})   # the dock pays for lost parts out of it
	sink = base
	if "--pure" in args:
		var homes := range(econ.stats.size()).map(func(k): return g.home_system(k))
		for info in econ.rock_info:
			if not int(info.get("system", -1)) in homes and EconDefs.MATERIALS.has(info.material):
				info["pure"] = true
	if not "--hand-home" in args:
		field_sys = int(g.system(home_sys).links[0])
		var worth := {}
		for k in econ.rock_info.size():
			var info: Dictionary = econ.rock_info[k]
			if int(info.system) == field_sys and EconDefs.MATERIALS.has(info.material) and econ.asteroids.minable(k) and not Items.is_rare(info.material):
				var at: Vector3 = ((arena.rocks[k][0] - g.system(field_sys).offset) / 1500.0).round() * 1500.0 + g.system(field_sys).offset
				worth[at] = worth.get(at, 0.0) + info.amount * EconDefs.MATERIALS[info.material].value
		var spots := worth.keys().filter(func(at): return econ.posts.refusal(team, at + Vector3(0, 250, 0), field_sys) == "")
		spots.sort_custom(func(a, b): return worth[a] > worth[b])
		field = spots[0]
		if "--hand-post" in args:
			sink = econ.posts.raise(team, field + Vector3(0, 250, 0), 0.0, field_sys)
			econ.posts.finish(sink)
			econ.set_materials(sink, {"volatiles": 200.0, "ferrite": 400.0})
	var id: int = arena.spawn_design(team, MINER, base.global_position + Vector3(0, base.radius + 60.0, 0), 0.0, 0, DesignLib.get_design(MINER), home_sys)
	arena.request_seat.rpc_id(1, id, "helm")
	await wait(1.0)
	econ.jumps_left[id] = EconDefs.START_JUMPS
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_phys_frames = 0
	shift_from = 0.0      # a miner makes 3 m/s without it: the last kilometre is cruised too
	shift_left = 120.0
	hand("in a %s, field %s, unloads at %s" % [ship().design.name, g.system(field_sys).name, sink.display_name()])
	if "--hand-there" in args and field.is_finite():   # the way is not the question: it starts beside the post
		g.place(ship(), field_sys, sink.global_position + Vector3(0, sink.radius + 150.0, 0))
		await wait(1.0)
	elif field.is_finite() and not await _fly(field_sys, func(): return field, 2500.0):
		_done("did not reach the field")
		return
	hand("at the field")
	var last := now_s()
	while now_s() < qa_secs and alive_on_ship():
		await _fill_up()
		var full := now_s()
		if not alive_on_ship() or not await _fly(field_sys if sink != base else home_sys, func(): return sink.global_position, sink.radius + 120.0):
			break
		await _creep(func(): return sink.global_position, sink.radius + 40.0, func(): return econ.used(ship().ship_id) < (1.0 if not "--dock-shots" in OS.get_cmdline_user_args() else 60.0), 60.0)
		if "--dock-shots" in OS.get_cmdline_user_args():
			for k in 7:
				await shot("dock%d" % k)
				await wait(0.7)
		_take()
		trips += 1
		if aims:
			print("[hand] AIM so far: %d pieces, at the rock %d s, on a bright piece %d %%" % [_pieces, int(_at_rock), int(100.0 * _on / maxf(_at_rock, 1.0))])
		hand("LOAD %d: cutting and way out %d s, way back and unloading %d s, in all %d value" % [trips, full - last, now_s() - full, got])
		await shot("load%d" % trips)
		last = now_s()
	_done("time" if alive_on_ship() else "ship lost")


func _done(why: String) -> void:
	_take()
	var aboard := 0.0   # what lies in the hold counts too
	for k in econ.store().store(ship().ship_id) if ship() != null else {}:
		if EconDefs.MATERIALS.has(Items.material(k)):
			aboard += float(econ.store().store(ship().ship_id)[k]) * float(EconDefs.MATERIALS[Items.material(k)].value)
	print("HAND HOLD %d value aboard, with it %.1f a minute" % [aboard, (got + aboard) / maxf(1.0, now_s() / 60.0)])
	print("HAND AIM %d pieces, %.1f a minute at the rock, on a bright piece %d %% of %.1f min at a rock" % [_pieces, _pieces / maxf(0.1, _at_rock / 60.0), roundi(100.0 * _on / maxf(0.1, _at_rock)), _at_rock / 60.0])
	print("HAND END %s: %.1f min, %d loads, %d value, %.1f a minute, hull %d %%" % [why, now_s() / 60.0, trips, got, got / maxf(1.0, now_s() / 60.0), roundi(100.0 * ship().health_fraction()) if ship() != null else 0])
	get_tree().quit(0)


## What the bases hold is spent at once.
func _take() -> void:
	for b in econ.team_bases(team):
		var had: Dictionary = econ.store().store(b.ship_id)
		for k in had:
			var m := Items.material(k)
			if m != "" and EconDefs.MATERIALS.has(m):
				got += float(had[k]) * float(EconDefs.MATERIALS[m].value)
		econ.clear_materials(b)
		if b == base or b == sink:
			econ.set_materials(b, {"volatiles": 200.0, "ferrite": 400.0})
			got -= 400.0 + 200.0 * float(EconDefs.MATERIALS.volatiles.value)


## The nearest rock of a hold's worth, up to it, and stay until the hold is full.
func _fill_up() -> void:
	while now_s() < qa_secs and alive_on_ship() and econ.used(ship().ship_id) < econ.capacity(ship()) * 0.95:
		var best := -1
		var least := INF
		for k in econ.rock_info.size():
			var r: Dictionary = econ.rock_info[k]
			if int(r.system) != g.ship_system(ship()) or r.amount < 60.0 or not EconDefs.MATERIALS.has(r.material) or Items.is_rare(r.material) or not econ.asteroids.minable(k):
				continue
			var d: float = ship().global_position.distance_to(arena.rocks[k][0]) / clampf(r.amount / 250.0, 0.3, 1.0)
			if d < least:
				least = d
				best = k
		if best < 0:
			hand("no rock left")
			return
		hand("to a rock of %d %s, %.1f km off" % [int(econ.rock_info[best].amount), econ.rock_info[best].material, ship().global_position.distance_to(arena.rocks[best][0]) / 1000.0])
		if ship().global_position.distance_to(arena.rocks[best][0]) > arena.rocks[best][1] + 200.0 and not await _fly(g.ship_system(ship()), func(): return arena.rocks[best][0], arena.rocks[best][1] + 60.0):
			return
		await _creep(func(): return arena.rocks[best][0], arena.rocks[best][1] + 28.0,
			func(): return econ.rock_info[best].amount < 1.0 or econ.used(ship().ship_id) >= econ.capacity(ship()) * 0.95, 240.0, best)


## The last stretch by hand and then hold still: W while there is way left to
## brake, S when there is not, until `until` is true.
func _creep(where: Callable, stop: float, until: Callable, limit: float, rock := -1) -> void:
	var t0 := now_s()
	var down := {KEY_W: false, KEY_S: false}
	while alive_on_ship() and now_s() - t0 < limit and now_s() < qa_secs and not until.call():
		var to: Vector3 = where.call() - ship().global_position
		if aims and rock >= 0:
			_aim(rock, where.call())
		else:
			steer_to(where.call())
		var left: float = to.length() - stop
		var v: float = ship().velocity.dot(to.normalized())
		var want := {KEY_W: left > 6.0 and v < clampf(left / 4.0, 3.0, 60.0), KEY_S: v > clampf(left / 2.5, 0.0, 80.0) + 1.5 or left < -8.0 and v > -3.0}
		for k in down:
			if want[k] != down[k]:
				down[k] = want[k]
				key(k, want[k])
		await get_tree().physics_frame
	_hold(false)
	for k in down:
		if down[k]:
			key(k, false)


# --- By the pilot's own aim (--aim, specs/mining-alone-plan.md) ------------------
## The crosshair goes to the bright piece nearest to it that can be seen, the
## button is held until it is gone, then on to the next, as a person does.
var aims := "--aim" in OS.get_cmdline_user_args()
var _piece := -1
var _held := false
var _pieces := 0        # pieces gone to
var _on := 0.0          # s with the button on a bright piece
var _at_rock := 0.0     # s before a rock in reach
var _look := 0.0
var _shot_of := 0

func _aim(k: int, middle: Vector3) -> void:
	var s = ship()
	var see: Array = ctl().pilot_sight(s)
	var dt := get_physics_process_delta_time()
	if s.global_position.distance_to(arena.rocks[k][0]) - arena.rocks[k][1] > 60.0:
		_hold(false)
		steer_to(middle)
		return
	_at_rock += dt
	_look -= dt
	var a = econ.asteroids
	var m: Dictionary = a.model(k)
	if _piece < 0 or _piece >= m.pts.size() or not a.open(k, _piece) or _look <= 0.0:
		var had := _piece
		if _piece < 0 or _piece >= m.pts.size() or not a.open(k, _piece) or not a._exposed(m, _piece):
			_piece = -1
			var least := INF
			for j in m.pts.size():
				if m.ore[j] != 1 or not a.open(k, j):
					continue
				var d: Vector3 = (a.world_of(k, j) - see[0]).normalized()
				var off: float = see[1].angle_to(d) + (0.0 if HandCut.faces(a, k, j, see[0]) else 9.0)
				if off < least and a._exposed(m, j):
					least = off
					_piece = j
		_look = 0.4
		if _pieces in [4, 5, 6] and _shot_of != _pieces:
			_shot_of = _pieces
			shot("aim%d" % _pieces)
		if _piece >= 0 and _piece != had:
			_pieces += 1
	if _piece < 0:
		_hold(false)
		steer_to(middle)
		return
	# An outline stands: it cuts, no need to move. None: on to the next one.
	var cuts: Array = ctl().click_cuts(s, "helm", 0.0)
	_steer(see[1], see[1] if _held and cuts.size() == 2 and HandCut.bright(econ, cuts) else (a.world_of(k, _piece) - see[0]).normalized())
	_hold(true)
	if Engine.get_physics_frames() % 60 == 0:
		var open_ore := range(m.pts.size()).filter(func(j: int) -> bool: return m.ore[j] == 1 and m.alive[j] == 1 and a._exposed(m, j))
		print("[hand] AT t %.0f cutting %s may %s cuts %s bright %s off %.1f deg piece %d r %.0f open %d seen %d reach %d dist %.0f" % [_at_rock, ctl()._cutting, HandCut.pilot_may(arena, s, see[0], see[1]), cuts, cuts.size() == 2 and HandCut.bright(econ, cuts), rad_to_deg(see[1].angle_to(a.world_of(k, _piece) - see[0])), _piece, m.r0, open_ore.size(),
			open_ore.filter(func(j: int) -> bool: return HandCut.faces(a, k, j, see[0])).size(), open_ore.filter(func(j: int) -> bool: return HandCut.reach(s, HandCut.lasers(s, "helm"), a.world_of(k, j))).size(), s.global_position.distance_to(arena.rocks[k][0]) - m.r0])
	if ctl()._cutting and HandCut.bright(econ, ctl().click_cuts(s, "helm")):
		_on += dt


func _steer(nose: Vector3, to: Vector3) -> void:
	if Engine.get_process_frames() == _steer_frame:
		return
	_steer_frame = Engine.get_process_frames()
	var e := InputEventMouseMotion.new()
	var err := Vector2(-wrapf(atan2(-to.x, -to.z) - atan2(-nose.x, -nose.z), -PI, PI), asin(clampf(nose.y, -1.0, 1.0)) - asin(clampf(to.y, -1.0, 1.0)))
	e.relative = get_viewport().get_final_transform().basis_xform((err / 0.6).limit_length(1.0) * ctl().STICK_PX - ctl()._stick_px)
	Input.parse_input_event(e)


func _hold(on: bool) -> void:
	if on == _held:
		return
	_held = on
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = on
	e.position = get_viewport().get_visible_rect().size * 0.5
	Input.parse_input_event(e)
