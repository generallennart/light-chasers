extends "res://scripts/tutorial/lesson.gd"
## Act 2, THE JOB. The Exchange posted a contract for Ferrite ore. You fly to
## the rock field (free flight: W, mouse), stop, point the nose at the rock and
## switch the mining laser on; loose ore floats free and the collector pulls it
## aboard. Then the thrusters run low: stand up (the autopilot holds the ship
## still), carry a battery from the core to the thruster, sit down again.
##
## Mining is nose-aimed today. G (answer 8): mining lasers are MANNED; when the
## weapons thread lands that, the "laser" step becomes "walk to the mining
## laser and man it".

const ORE := "ferrite_ore"
const ORE_NEEDED := 30.0
const REWARD := 90.0
const NEAR := 80.0         # metres from the rock's surface that count as "there"
const STOP_SPEED := 5.0
const DRY := 0.08           # the thruster's battery when the act empties it

var _rock := -1
var _dry := false
var _quest_id := -1


func setup_host() -> void:
	_rock = _field_rock()
	# Act 1's damage is behind you: the hull is patched before the job.
	var s := my_ship()
	if s:
		s.fires = {}
		for i in s.types.size():
			if s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i]:
				s.set_module_hp.rpc(i, s.max_hp[i])
	_post_contract()


## The big Ferrite rock tutorial.gd put in the field.
func _field_rock() -> int:
	var c: Vector3 = tut.world(tut.field_local)
	var best := -1
	var best_d := INF
	for k in arena.rocks.size():
		var d: float = (arena.rocks[k][0] as Vector3).distance_to(c)
		if d < best_d:
			best_d = d
			best = k
	return best


func station() -> Dictionary:
	var m = arena.economy.merchants if arena.economy else null
	if m == null:
		return {}
	for st in m.stations:
		if int(st.sys) == tut.home_sys:
			return st
	return {}


## The job: the home Exchange wants Ferrite ore (pays extra for Ferrite and
## sells Volatiles cheap, which act 3 needs).
func _post_contract() -> void:
	var st := station()
	if st.is_empty():
		return
	st.want = "ferrite"
	st.cheap = "volatiles"
	var m = arena.economy.merchants
	_quest_id = m._next_quest_id
	m._next_quest_id += 1
	st.quests = [{"id": _quest_id, "kind": "deliver", "item": ORE, "n": ORE_NEEDED, "reward": REWARD,
		"until": 1e9, "text": "Deliver %d %s here" % [int(ORE_NEEDED), Items.label(ORE)]}]
	st.next_quest = 1e9   # no other contracts while you learn
	tut.ids["quest"] = _quest_id


func rock_pos() -> Variant:
	return arena.rocks[_rock][0] if _rock >= 0 and _rock < arena.rocks.size() else null


func _rock_gap() -> float:
	var s := my_ship()
	var p = rock_pos()
	if s == null or p == null:
		return INF
	return s.global_position.distance_to(p) - float(arena.rocks[_rock][1])


func _speed() -> float:
	var s := my_ship()
	return s.velocity.length() if s else 0.0


func ore() -> float:
	var s := my_ship()
	return Storage.current.count(s, ORE) if s and Storage.current else 0.0


func _laser_on() -> bool:
	var s := my_ship()
	return s != null and arena.economy and not arena.economy.mining_off.has(s.ship_id)


func _cutting() -> bool:
	var s := my_ship()
	if s == null or not arena.economy:
		return false
	for b in arena.economy.beams:
		if int(b[0]) == s.ship_id:
			return true
	return false


## The thruster the act empties (the one fixed in act 1).
func thruster() -> int:
	# The left-most thruster (the one the raid broke).
	var me := my_ship()
	var best := -1
	for i in parts(me, "thruster"):
		if best < 0 or me.cells[i].x < me.cells[best].x:
			best = i
	return best


func _thruster_fed() -> bool:
	var s := my_ship()
	var i := thruster()
	return s != null and i >= 0 and s.store[i] > s.store_max[i] * 0.5


func before_simulate(s: Node) -> void:
	if s != my_ship() or tut.free_play or tut.act < 1:
		return
	# Act 1's fire is out for good: no stray re-ignition while you learn to fly.
	if tut.act < 4 and not s.fires.is_empty():
		s.fires = {}
	# Safety floor while you learn: nothing of yours runs dry by surprise
	# (the one thruster this act empties on purpose stays empty). A drill
	# that teaches running dry (TRAINING: power) turns it off.
	if tut.lesson != null and tut.lesson.get("lets_run_dry") == true:
		return
	for i in s.types.size():
		var f: String = Defs.family(s.types[i])
		if f in ["helm", "thruster"] and s.store_max[i] > 0.0 and not (_dry and i == thruster()):
			s.store[i] = maxf(s.store[i], s.store_max[i] * 0.55)


func _go_dry() -> void:
	var s := my_ship()
	_dry = true
	# Job done: the laser goes off (the collector would keep filling the hold).
	if s and arena.economy:
		arena.economy.mining_off[s.ship_id] = true
	if s and thruster() >= 0:
		s.store[thruster()] = s.store_max[thruster()] * DRY
		Supply.pack(s)


func _autopilot_holds() -> bool:
	var s := my_ship()
	return s != null and walking() and not s.autopilot.is_empty()


func skip_to_here() -> void:
	var s := my_ship()
	if s and rock_pos() != null:
		var p: Vector3 = rock_pos()
		var away: Vector3 = (s.global_position - p).normalized()
		place(s, p + away * (float(arena.rocks[_rock][1]) + 90.0))
		s.velocity = Vector3.ZERO
		s.look_at(p)
		Storage.current.put(s, ORE, ORE_NEEDED + 8.0)
	_dry = false


## The ship ringed with the loose ore on its way, and above it the line that
## says what is aboard: one box a storage room (vision, 24 Dec).
func _collect_box() -> Dictionary:
	var c: Dictionary = screen_box(my_ship().global_position, 420.0, 240.0, 62.0, "mining/collect")
	c.box[1] -= 60
	c.box[3] -= 60
	c["above"] = [12, 44, 362, 66]
	return c


func steps() -> Array:
	return [
		{"id": "job", "card": true, "title": "THE JOB",
			"text": "The Exchange posted a contract: %d Ferrite ore for %d Scrip. There's a Ferrite rock 500 m from here. Your ship is a miner: go get it." % [int(ORE_NEEDED), int(REWARD)]},
		{"id": "fly", "text": "Hold {W} to fly forward. Steer with the {MOUSE}. Fly to the **Ferrite rock**.",
			"check": func(): return _rock_gap() < NEAR,
			"progress": func(): return clampf(1.0 - (_rock_gap() - NEAR) / 450.0, 0.0, 1.0),
			"marker": rock_pos, "label": "FERRITE ROCK",
			"hint": "The nose follows the mouse. W pushes you forward, S backward, Q and E up and down.",
			"solve": _solve_fly, "limit": 30.0},
		{"id": "stop", "sheet_out": [{"to": "mining/stop", "box": [505, 238, 863, 538]}], "sheet": 0.8, "sheet_keep": ["labels"], "sheet_focus": func(): return [[rock_pos(), 60.0], [my_ship().global_position, -60.0]], "text": "Let go of {W} and your ship slows to a **stop**. {S} brakes harder.",
			"check": func(): return _speed() < STOP_SPEED and _rock_gap() < 115.0,
			"progress": func(): return clampf(1.0 - (_speed() - STOP_SPEED) / 60.0, 0.0, 1.0),
			"marker": rock_pos, "label": "FERRITE ROCK",
			"hint": "Stop within about 100 m of the rock: the mining laser reaches 150 m.",
			"solve": _solve_stop, "limit": 30.0},
		{"id": "laser", "sheet_out": [{"to": "mining/laser", "box": [560, 236, 860, 466]}], "sheet": 1.0, "sheet_focus": func(): return [[rock_pos(), 60.0], [my_ship().global_position, -60.0]], "text": "Point your nose at the rock. {N} switches the **mining laser** on and off: here it is off, in a match it starts on.",
			"check": _cutting,
			"marker": rock_pos, "label": "POINT HERE",
			"hint": "The laser reaches 150 m. Steer the nose at the rock; N switches the laser on and off.",
			"solve": _solve_laser},
		{"id": "collect", "sheet": 6.0, "sheet_pre": func(): ctl()._shot_info = true; await wait(0.5), "sheet_post": func(): ctl()._shot_info = false,
			"sheet_out": func(): return [_collect_box()], "text": "Loose **ore** floats free and your collector pulls it into the hold. Get %d." % int(ORE_NEEDED),
			"check": func(): return ore() >= ORE_NEEDED,
			"progress": func(): return ore() / ORE_NEEDED,
			"marker": rock_pos, "label": "KEEP THE NOSE ON IT",
			"hint": "Keep the nose on the rock. Hold {TAB}: SHIP CARGO, top left, shows the ore aboard.",
			"solve": _solve_collect,
			"skip": func(): Storage.current.put(my_ship(), ORE, ORE_NEEDED - ore()),
			"limit": 160.0},
		{"id": "dry", "text": "A thruster is almost **out of power**. Stand up with {MAN}: the autopilot keeps the ship where it is.",
			"enter": _go_dry,
			"check": _autopilot_holds,
			"marker": func(): return part_world(my_ship(), thruster()), "label": "THRUSTER 8 %",
			"hint": "Leave the seat and the autopilot holds your current movement (here: standing still). It only flies; it never shoots.",
			"solve": func(): await tap(Keybinds.key("man"))},
		{"id": "battery", "text": "Hold {USE} at the **power core** to take a battery.",
			"check": func(): return int(me().get("carry", 0)) >= 1 or _thruster_fed(),
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "reactor")), "label": "POWER CORE",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "reactor")); await hold(Keybinds.key("use"), 2.5)},
		{"id": "refuel", "text": "Carry it to the **thruster** and hold {USE} to plug it in.",
			"check": _thruster_fed,
			"progress": func(): var s := my_ship(); return s.store[thruster()] / s.store_max[thruster()] if s else 0.0,
			"marker": func(): return part_world(my_ship(), thruster()), "label": "THRUSTER",
			"hint": "Every thruster has its own battery. Flying alone means walking back here now and then.",
			"solve": func(): await walk_to(my_ship(), thruster()); await hold(Keybinds.key("use"), 2.5)},
		{"id": "back", "text": "Back to the cockpit and sit down: {MAN}.",
			"enter": func(): _dry = false,
			"check": func(): return seated("helm"),
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "helm")), "label": "COCKPIT",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "helm")); await tap(Keybinds.key("man"))},
	]


func _solve_laser() -> void:
	await steer_to(rock_pos(), 1.5)
	if not _laser_on():
		await tap(KEY_N)
	await steer_to(rock_pos(), 2.0)



func _solve_fly() -> void:
	var p = rock_pos()
	await steer_to(p, 1.5)
	var on := [false]
	await until(func():
		aim_step(rock_pos())
		var go: bool = nose_off(rock_pos()) < (0.6 if on[0] else 0.3)   # past it: turn back first
		if go != on[0]:
			on[0] = go
			key(KEY_W, go)
		return _rock_gap() < NEAR + 5.0, 90.0)
	key(KEY_W, false)
	if _rock_gap() >= NEAR + 5.0:
		print("[tutorial] (fly: %.0f m from the rock, nose %.2f off, %.0f m/s)" % [_rock_gap(), nose_off(rock_pos()), _speed()])


func _solve_stop() -> void:
	key(KEY_S, true)
	await until(func(): return _speed() < STOP_SPEED * 0.6 or _rock_gap() > 110.0, 20.0)
	key(KEY_S, false)
	if _rock_gap() > 110.0:
		key(KEY_W, true)
		await until(func(): aim_step(rock_pos()); return _rock_gap() < 90.0, 20.0)
		key(KEY_W, false)
		await until(func(): return _speed() < STOP_SPEED * 0.6, 20.0)


func _solve_collect() -> void:
	await until(func(): aim_step(rock_pos()); return ore() >= ORE_NEEDED, 20.0)
	if ore() < 1.0:
		var s := my_ship()
		var m: int = s.types.find("mining")
		var ec = arena.economy
		print("[tutorial] (collect: no ore after 20 s; mining hp %s online %s power %s off %s manned %s seats %s)" % [
			s.hp[m] if m >= 0 else -1.0, s.is_online(m) if m >= 0 else false, s.has_power(),
			ec.mining_off.has(s.ship_id) if ec else "?", ControlLinks.mining_manned(s, m, arena) if m >= 0 else false, s.manned_seats])
		var low := []
		for i in s.types.size():
			if s.hp[i] < s.max_hp[i] * 0.99:
				low.append("%s %d/%d" % [s.types[i], int(s.hp[i]), int(s.max_hp[i])])
		print("[tutorial] (collect: hold %s, beams %s, rock %d, farm_rock %s, damaged %s, fires %s)" % [
			Storage.current.view(s.ship_id) if Storage.current else {}, ec.beams if ec else [], _rock, s.get_meta("farm_rock", -1), low, s.fires])
	await until(func(): aim_step(rock_pos()); return ore() >= ORE_NEEDED, 130.0)
