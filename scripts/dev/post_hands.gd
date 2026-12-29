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
		await _creep(func(): return sink.global_position, sink.radius + 40.0, func(): return econ.used(ship().ship_id) < 1.0, 60.0)
		_take()
		trips += 1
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
			func(): return econ.rock_info[best].amount < 1.0 or econ.used(ship().ship_id) >= econ.capacity(ship()) * 0.95, 240.0)


## The last stretch by hand and then hold still: W while there is way left to
## brake, S when there is not, until `until` is true.
func _creep(where: Callable, stop: float, until: Callable, limit: float) -> void:
	var t0 := now_s()
	var down := {KEY_W: false, KEY_S: false}
	while alive_on_ship() and now_s() - t0 < limit and now_s() < qa_secs and not until.call():
		var to: Vector3 = where.call() - ship().global_position
		steer_to(where.call())
		var left: float = to.length() - stop
		var v: float = ship().velocity.dot(to.normalized())
		var want := {KEY_W: left > 6.0 and v < clampf(left / 4.0, 3.0, 60.0), KEY_S: v > clampf(left / 2.5, 0.0, 80.0) + 1.5 or left < -8.0 and v > -3.0}
		for k in down:
			if want[k] != down[k]:
				down[k] = want[k]
				key(k, want[k])
		await get_tree().physics_frame
	for k in down:
		if down[k]:
			key(k, false)
