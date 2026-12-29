extends Node
## Headless check of the workstream D systems (run: -- --offline --spectate --systems-test).
## Each part spawns its own pair of ships in empty space and checks one system.
## Prints SYSTEMS TEST PASS or the list of failures and quits.

const Pirates := preload("res://scripts/match/pirates.gd")
const Supply := preload("res://scripts/combat/supply.gd")
const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var fails: Array = []


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES   # crews count for control, nobody fires
	await _frames(3)
	if "--lock-free" in OS.get_cmdline_user_args():
		if "--stops" in OS.get_cmdline_user_args():
			await _lock_free_stops()
		else:
			await _lock_free()
		for f in fails:
			print("  FAIL: ", f)
		get_tree().quit()
		return
	if "--side-never-slower" in OS.get_cmdline_user_args():   # that part alone
		await _side_never_slower()
	elif "--dock-catch" in OS.get_cmdline_user_args():
		await _dock_catch()
	elif "--home-touch" in OS.get_cmdline_user_args():   # that part alone
		await _home_touch()
	elif "--own-way" in OS.get_cmdline_user_args():   # that part alone
		await _keys_own_way()
	elif "--nose-way" in OS.get_cmdline_user_args():   # that part alone
		await _nose_way()
	elif "--first-break" in OS.get_cmdline_user_args():   # that part alone
		await _first_break()
	else:
		await _run()
		await _what_ended()
	print("SYSTEMS TEST %s" % ("PASS" if fails.is_empty() else "FAIL"))
	for f in fails:
		print("  FAIL: ", f)
	get_tree().quit(0 if fails.is_empty() else 1)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## A stand-in crew member in a seat, so the arena leaves that seat's inputs alone.
func _occupy(s: Node, seat: String) -> void:
	arena.crew[900 + s.ship_id * 10 + s.seats().find(seat)] = {"team": s.team, "ship": s.ship_id, "seat": seat,
		"walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}


func _clear() -> void:
	for p in arena.crew.keys():
		if p >= 900:
			arena.crew.erase(p)
	for id in arena.ships.keys():
		var s = arena.ships[id]
		arena.ships.erase(id)
		s.queue_free()
	arena._rebuild_queue.clear()
	await _frames(2)


const TEST_DESIGNS := {
	"PlateTest": {"name": "PlateTest", "layers": {0: ["# # # # # ", "h h H h h ", "R + h R + ", "+ + h + + ", "h h h h h ", "T h h h T "]}},
	"SpikeTest": {"name": "SpikeTest", "layers": {0: ["{ { { { { ", "h h H h h ", "R + h R + ", "+ + h + + ", "h h h h h ", "T h h h T "]}},
	"WardTest": {"name": "WardTest", "layers": {0: ["k d k h ", "h H h h ", "T R + T ", "+ + + + "]}},
	"HookTest": {"name": "HookTest", "layers": {0: ["h (1h h ", "h + h h ", "h H h h ", "T R + T ", "+ + + + "]}},
}


func _spawn(team: int, design: String, pos: Vector3, yaw := 0.0) -> Node:
	return _spawn_design(team, design, DesignLib.normalize(TEST_DESIGNS[design]) if TEST_DESIGNS.has(design) else DesignLib.get_design(design), pos, yaw)


func _spawn_design(team: int, design: String, d: Dictionary, pos: Vector3, yaw := 0.0) -> Node:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": team, "design": design, "design_data": d, "slot": 0, "pos": pos, "yaw": yaw})
	var s = arena.ships[id]
	return s


## What ended the ship: the reactor, though its blast takes the cockpit too. Last of
## all: the wrecks it leaves would lie in the way of the others.
func _what_ended() -> void:
	for kind: String in ["heart", "brain"]:
		var pr: Array = await _pair("Ranger", "Vanguard", 300.0)
		var a: Node = pr[0]
		var last: int = NearEnd.last_of(a, kind)
		a.damage_module(last, 9999.0, 0.0, arena)
		_check(not a.alive and NearEnd.why(a) == kind, "the Ranger's %s goes first, and the line after death names it (%s; cockpit left: %d)" % [kind, NearEnd.why(a), a.count_brains()])


func _pair(a: String, b: String, gap := 60.0) -> Array:
	await _clear()
	# Far from the asteroid field.
	var base := Vector3(0, 400, 0)
	var s1 := _spawn(0, a, base, 0.0)
	var s2 := _spawn(1, b, base + Vector3(0, 0, -gap), PI)
	await _frames(3)
	return [s1, s2]


## A crew member of ship s stands at local and holds R: the whole way a key
## press takes (arena.work), not the rule alone. -1 = nothing damaged in reach.
func _hold_r(s: Node, local: Vector3, secs: float, team := -1) -> void:
	var id: int = arena.multiplayer.get_unique_id()
	var was_crew = arena.crew.get(id)
	var was_at = arena.avatar_pos.get(id)
	arena.crew[id] = {"ship": 0, "walk": s.ship_id, "team": s.team if team < 0 else team, "seat": "", "hp": Defs.CREW_HP}
	arena.avatar_pos[id] = [s.ship_id, local, 0.0]
	for k in ceili(secs * 60.0):
		arena.work(s.ship_id, Interior.work_target(s, local, team < 0), 1.0 / 60.0)
	arena.crew.erase(id)
	arena.avatar_pos.erase(id)
	if was_crew != null:
		arena.crew[id] = was_crew
	if was_at != null:
		arena.avatar_pos[id] = was_at


## Vision 24 Dec: a ram's blow wrecks what the spike reaches, two rooms deep,
## and never a whole ship; the run-in is committed, so a break in time dodges it.
func _mine_rules() -> void:
	var pr: Array = await _pair("Ranger@laser>mines", "Vanguard", 400.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	arena.mines.clear()
	var rack := Mines.rack(a)
	a.cooldown[rack] = 0.0   # a new ship's parts start loading
	_check(rack >= 0 and Mines.why_not(arena, a) == "", "a rack is ready to lay (%s)" % Mines.why_not(arena, a))
	var q0: Vector3i = a.cells[rack]
	var was_cells: Array = a.cells.duplicate()
	for n in 6:   # walls on every side, two cells off
		var j: int = range(a.types.size()).filter(func(i): return i != rack and a.hp[i] > 0.0 and a.sizes[i] == Vector3i.ONE)[n]
		a.cells[j] = q0 + [Vector3i(9, 0, 0), Vector3i(-9, 0, 0), Vector3i(9, 0, 1), Vector3i(-9, 0, 1), Vector3i(0, 0, 12), Vector3i(0, 0, -12)][n]
	a.remove_meta("mine_open")
	var walled := OutDrones.way_out(a, rack).is_empty()
	_check(walled and Mines.why_not(arena, a) == "MINE RACK WALLED IN" and Mines.rack(a) < 0, "a walled-in rack does not lay (%s)" % Mines.why_not(arena, a))
	for i in was_cells.size():
		a.cells[i] = was_cells[i]
	a.remove_meta("mine_open")
	for n: String in DesignLib.names():
		var d: Dictionary = DesignLib.get_design(n)
		var there := {}
		for e in d.cells:
			for q in DesignLib.covered(e):
				there[q] = true
		for e in d.cells:
			if e[0] == "mines":
				_check(not DroneGate.of(DesignLib.covered(e), func(q): return there.has(q)).is_empty(), "%s: its mine rack looks out" % n)
	a.set_meta("mine_pilot", 5)   # somebody else flew it a moment ago
	a.inputs = {"helm": {"mine": 7}}
	Mines.step_rack(a, arena)
	_check(arena.mines.is_empty(), "a pilot who sits down lays nothing, whatever he pressed before")
	a.inputs = {"helm": {"mine": 8}}
	Mines.step_rack(a, arena)
	_check(arena.mines.size() == 1, "one press, one mine")
	var vic: Node = (await _pair("Ranger", "Vanguard", 400.0))[1]
	vic.shield_arc_hp.fill(100.0)
	vic._arc_delay.fill(0.0)
	var on_it: Array = vic.shield_blocks(vic.global_position - vic.global_basis.z * (vic.radius + 5.0), vic.global_position)
	Mines.blast(arena, {"team": 5, "sys": -1, "owner": 0}, vic.global_position - vic.global_basis.z * (vic.radius * 0.7 + 4.0))
	_check(not on_it.is_empty() and on_it.all(func(q): return vic.shield_arc_hp[q.arc] == 0.0 and vic._arc_delay[q.arc] >= Mines.SHIELD_OUT - 1.0), "a mine takes every layer on its side, and they stay down for the next one (%s)" % [vic._arc_delay])
	pr = await _pair("Ranger@laser>mines", "Vanguard", 400.0)
	a = pr[0]
	b = pr[1]
	arena.mines.clear()
	rack = Mines.rack(a)
	a.cooldown[rack] = 0.0
	a.set_meta("mine_pilot", 0)
	a.set_meta("mine_seen", 0)
	a.inputs = {"helm": {"mine": 1}}
	Mines.step_rack(a, arena)
	Mines.step_rack(a, arena)
	a.inputs = {"helm": {"mine": int(a.get_meta("mine_seen", 0)) + 1}}
	Mines.step_rack(a, arena)
	_check(arena.mines.size() == 1 and Mines.why_not(arena, a).begins_with("NEXT MINE IN"), "the rack loads before the next one")
	var id: int = arena.mines.keys()[0]
	var m: Dictionary = arena.mines[id]
	var now := Defs.game_time()
	_check(not Mines.awake(m, now) and Mines.awake(m, now + Mines.WAKE), "it wakes after 3 s")
	_check(Mines.at(m, now + 200.0).distance_to(Mines.at(m, now + 20.0)) < 0.1, "it brakes and stays")
	m.v0 = Vector3.ZERO
	# Never by its own side, a trader, a cruising ship or before it is awake.
	var side: Vector3 = b.global_position + b.global_basis.x * (b.radius + 5.0)
	m.p0 = side
	Mines.step(arena)
	_check(arena.mines.has(id), "asleep it does nothing")
	m.born = now - 10.0
	_check(not Mines.sets_off(m, a) and Mines.sets_off(m, b), "the own side passes, the enemy does not")
	b.cruise = true
	_check(not Mines.sets_off(m, b), "a cruising ship passes")
	b.cruise = false
	_check(Mines.no_lay(arena, side, -1) == "", "open space takes a mine")
	# A shield takes it all, a hull does not.
	var hull := 0.0
	for v in b.hp:
		hull += v
	Mines.blast(arena, m, side)
	var shot := 0.0
	for v in b.hp:
		shot += v
	_check(shot == hull or b.shield_blocks(side, b.global_position).is_empty(), "a raised shield keeps the hull whole")
	_check(b.shield_blocks(side, b.global_position).is_empty(), "and is down afterwards, the whole layer")
	b.shield_arc_hp.fill(0.0)
	Mines.step(arena)
	var after := 0.0
	for v in b.hp:
		after += v
	_check(not arena.mines.has(id) and hull - after > 100.0, "an enemy hull within 15 m sets it off (%.0f damage)" % (hull - after))
	# One shot makes a dud.
	arena.mine_add(901, Vector3(0, 900, 0), Vector3.ZERO, -1, 0, a.ship_id, 10.0)
	var p := {"team": 1, "owner": b.ship_id, "weapon": "laser", "sys": -1}
	_check(not Mines.shot_meets(arena, p, Vector3(50, 910, 0), Vector3(-50, 910, 0)) and arena.mines.has(901), "a shot 10 m off misses it")
	_check(Mines.shot_meets(arena, p, Vector3(50, 900, 0), Vector3(-50, 900, 0)) and arena.mines.has(901), "a mine survives one stray bolt")
	for i in 12:
		if arena.mines.has(901):
			Mines.shot_meets(arena, p, Vector3(50, 900, 0), Vector3(-50, 900, 0))
	_check(not arena.mines.has(901), "enough of them kill it, without a blast")
	arena.mine_add(902, b.global_position + Vector3(0, b.radius + 40.0, 0), Vector3.ZERO, -1, 0, a.ship_id, 10.0)
	_check(not Mines.for_pd(arena, b, b.global_position, 200.0).is_empty() and Mines.for_pd(arena, a, b.global_position, 200.0).is_empty(), "point defence takes enemy mines only")
	# Told only of what lies in the way.
	b.velocity = Vector3(0, 20, 0)
	_check(not Mines.ahead(arena, b).is_empty(), "flying at one: told")
	b.velocity = Vector3(20, 0, 0)
	_check(Mines.ahead(arena, b).is_empty(), "flying past one: not told")
	arena.mines.clear()
	# Six out, no more.
	for k in Mines.MAX_OUT + 1:
		Mines.lay(a, arena)
	_check(Mines.out_of(arena, a).size() == Mines.MAX_OUT, "the seventh takes the oldest away")
	arena.mines.clear()
	# In a belt's gap: the arc is a quarter turn of rock from angle 0 on.
	var belt := {"kind": "belt", "stand": true, "pos": Vector3.ZERO, "inner": 100.0, "radius": 200.0, "half_h": 50.0, "arcs": [[0.0, PI * 0.5, 0.0]]}
	_check(Mines.in_opening(belt, Vector3(-150, 0, 0)) and not Mines.in_opening(belt, Vector3(100, 0, 100)) and not Mines.in_opening(belt, Vector3(-250, 0, 0)), "a gap in a belt is an opening, its rock is not")
	# Vision: one mine never kills a shuttle that was whole.
	for t in ["Dart", "Mosquito", "Ranger", "Hacker", "Bomber", "Firestarter"]:
		var ways := 0
		var least := 1.0
		var rooms := 0
		for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
			pr = await _pair("Vanguard", t, 500.0)
			b = pr[1]
			b.shield_arc_hp.fill(0.0)
			Mines.blast(arena, {"team": 0, "sys": -1, "owner": 0}, b.global_position + d * 3.0)
			await _frames(2)
			ways += int(b.alive)
			least = minf(least, 1.0 - b.rest_fraction())
			rooms = maxi(rooms, range(b.types.size()).filter(func(i): return b.hp[i] <= 0.0).size())
		_check(ways == 6, "a whole %s lives through one mine from every side (%d of 6)" % [t, ways])
		print("[mine] %s: at least %d %% of the hull, at most %d rooms" % [t, roundi(least * 100.0), rooms])


## The saw arm: eats what the disc is in, through a raised shield, only while the
## key is held, never a friend; its bite holds slow ships, a push away frees them.
func _saw_rules() -> void:
	var pr: Array = await _pair("Ranger@laser>saw", "Vanguard", 400.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	var arm: int = _find(a, "saw")
	a.online.fill(1)
	b.global_basis = Basis.IDENTITY
	a.global_basis = Basis.IDENTITY
	a.velocity = Vector3.ZERO
	b.velocity = Vector3.ZERO
	var k: int = _find(b, "jump_l")
	b.global_position += a.global_transform * Saws.disc(a, arm) - b.global_transform * b.cell_pos(k)
	var before := _hp_sum(b)
	var sh: float = b.shield_hp
	for f in 60:
		Saws.step(a, 1.0 / 60.0, arena)
	_check(_hp_sum(b) == before and a.saws.is_empty(), "no key, no saw")
	a.inputs = {"helm": {"saw": true}}
	var team: int = b.team
	b.team = a.team
	for f in 60:
		Saws.step(a, 1.0 / 60.0, arena)
	_check(_hp_sum(b) == before and a.saws.size() == 3 and a.saws[1] == 0, "it turns, and never cuts a friend")
	b.team = team
	for f in 121:
		Saws.step(a, 1.0 / 60.0, arena)
	_check(absf(before - _hp_sum(b) - Saws.EAT * 2.0) < Saws.EAT * 0.3 and is_equal_approx(b.shield_hp, sh), "two seconds eat %.0f off the part, the shield does not matter" % (before - _hp_sum(b)))
	_check(not Saws.on_us(b, arena).is_empty() and Saws.on_us(a, arena).is_empty(), "the ship it is in reads SAW ON YOU")
	b.velocity = Vector3(0, 0, -2.0)
	for f in 60:
		Saws.step(a, 1.0 / 60.0, arena)
	_check((b.velocity - a.velocity).length() < 0.2, "it bites: a slow ship does not drift off")
	b.velocity = Vector3(0, 0, -20.0)
	for f in 60:
		Saws.step(a, 1.0 / 60.0, arena)
	_check((b.velocity - a.velocity).length() > 15.0, "a boost tears free")
	a._hurt(arm, 9999.0, arena)
	Saws.step(a, 1.0 / 60.0, arena)
	_check(a.saws.is_empty(), "shoot the arm and it stops")


## Glows are born and gone on a hull while it is hidden. With the things themselves
## as keys, the loop that shows the hull again never ended and the game stood still
## for good (29 Dec 2026).
func _hull_shows_again(s: Node) -> void:
	var lamp := MeshInstance3D.new()
	s.add_child(lamp)
	var art := CloakArt.new()
	art.ship = s
	art._bow = -100.0
	art._stern = 100.0
	art.front = 110.0
	for k in 40:
		var glow := MeshInstance3D.new()
		s.add_child(glow)
		art._dress(true)
		glow.free()
	var things: int = art._put_out.keys().filter(func(q): return typeof(q) == TYPE_OBJECT).size()
	_check(lamp.layers == 0 and art._put_out.size() > 40 and things == 0, "what is put out on a hidden hull is listed by number, not by the thing itself (%d of %d are things)" % [things, art._put_out.size()])
	if things == 0:   # else this very loop would never end
		art.front = -110.0
		art._dress(false)
		_check(lamp.layers == 1 and art._put_out.is_empty() and art._gone.is_empty(), "and all of it shows again, though glows came and went meanwhile")
	art.free()
	lamp.free()


## The grinder: an enemy in a suit who touches it dies, a friend does not; a real
## harpoon takes hold of a person instead of killing them, the pull lasts 3 s at
## least, R for 1 s cuts it, a hull in between holds them, inside a ship nothing.
## Cloak (vision 24 Dec): who sees it, what ends it, and no shot out of nowhere.
func _cloak_rules() -> void:
	var due := []   # the lamps on its blades: ready, half faded, hidden, rest just begun, half, nearly over
	for st in [[0, 0.0], [1, 1.5], [2, 9.0], [3, 60.0], [3, 30.0], [3, 0.5]]:
		due.append(CloakArt.lamps_due({"cloak": st[0], "cloak_t": st[1]}))
	_check(due == [5, 3, 0, 0, 2, 4], "the cloak generator's lamps tell ready, fading, hidden and how far it has rested %s" % [due])
	var pr: Array = await _pair("Vanguard@control>cloak", "Vanguard", 900.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	_hull_shows_again(a)
	var tick := func(n := 1) -> void:
		for k in n:
			Cloak.step(a, 1.0 / 60.0, arena)
			Cloak.step(b, 1.0 / 60.0, arena)
	var part: int = _find(a, "cloak")
	var fresh := func() -> void:
		for s in [a, b]:
			s.inputs = {}
			s.online.fill(1)
			s.cloak = Cloak.OFF
			s.cloak_t = 0.0
			s.cloak_lock = 0
			s.cloak_last = {}
			s.velocity = Vector3.ZERO
			s.boosting = false
			for m in ["cloak_guns", "cloak_wait", "cloak_shields", "cloak_over", "cloak_back", "cloak_press"]:
				s.remove_meta(m)
		a.shield_arc_hp.fill(100.0)
		b.global_position = a.global_position + Vector3(0, 0, -900)
		b.target_id = a.ship_id
		b.target_module = 3
		a.target_id = 0
		arena.evas.clear()
	var hide := func() -> void:
		fresh.call()
		Cloak.start(a, arena)
		Cloak.track(arena)
		tick.call(int(Cloak.FADE * 60.0) + 2)
		Cloak.track(arena)
	fresh.call()
	_check(part >= 0 and Cloak.why_not(arena, a) == "", "a frigate with a cloak generator is ready (%s)" % Cloak.why_not(arena, a))
	# The key.
	a.inputs = {"helm": {"cloak": 3}}
	a.set_meta("cloak_pilot", 77)
	tick.call()
	_check(a.cloak == Cloak.OFF, "a pilot who sits down starts nothing, whatever he pressed before")
	a.inputs = {"helm": {"cloak": 4}}
	tick.call()
	_check(a.cloak == Cloak.FADING and Clarity.in_sight(b, a) and b.target_id == a.ship_id, "one press: it fades, and for 3 s everybody still sees and holds it")
	a.inputs = {"helm": {"cloak": 5}}
	tick.call()
	_check(a.cloak == Cloak.FADING, "a second press at once counts for nothing")
	# The fade: the hull stops it, a shield hit does not.
	ShipSystems.on_shield_hit(arena, {"weapon": "laser", "team": b.team}, a, 0)
	_check(a.cloak == Cloak.FADING, "a hit on the shield does not stop the fade")
	ShipSystems.on_hull_hit(arena, {"weapon": "laser", "team": b.team}, a, 0)
	_check(a.cloak == Cloak.RESTING and Cloak.just_off(a) and Cloak.why_not(arena, a) == "cloak resting 60 s", "a hit on the hull does, and it rests 60 s (%s)" % Cloak.why_not(arena, a))
	# Gone.
	hide.call()
	_check(a.cloak == Cloak.HIDDEN and not Clarity.in_sight(b, a) and not arena.Bot.sees(b, a, arena) and Clarity.in_sight(a, a), "after 3 s it is gone at 900 m, for eyes and for bots")
	_check(Clarity.fog_sees(b.global_position, a, a.team) and Clarity.fog_sees(b.global_position, a, -1), "its own side and a spectator still see it")
	_check(a.shield_hp == 0.0 and a.shield_arc_hp[0] == 0.0, "its shields are down")
	_check(b.target_id == 0 and b.cloak_lock == a.ship_id, "whoever held it lost it, and knows whom")
	_check(arena._nearest_enemy(b.team, b.global_position) != a.ship_id, "no gun is helped to a ship nobody sees")
	var shot := {"weapon": "rocket", "team": b.team, "target": a.ship_id, "module": -1, "pos": b.global_position, "vel": Vector3(0, 0, 50), "age": 0.0}
	arena._home(shot, Defs.WEAPONS.rocket, 1.0 / 60.0)
	_check(shot.target == 0, "a missile on its way loses it")
	var was: Vector3 = a.global_position
	a.global_position += Vector3(80, 0, 0)
	Cloak.track(arena)
	var seen: Array = Cloak.last_seen(a, b.team)
	_check(seen.size() == 3 and (seen[0] as Vector3).distance_to(was) < 0.5 and Cloak.last_seen(a, a.team).is_empty(), "LAST SEEN stays where it went")
	_check(CloakWords.no_lock(b, arena).ends_with("is CLOAKED: nothing to lock on to"), "a click to lock says why there is none (%s)" % CloakWords.no_lock(b, arena))
	# Seen from 250 m, lost beyond 300, by the whole team.
	for want in [[260.0, false], [245.0, true], [290.0, true], [310.0, false], [290.0, false]]:
		b.global_position = a.global_position + Vector3(0, 0, -float(want[0]) - a.radius)
		tick.call(8)
		_check(Cloak.hides(a, b.team) != want[1], "%d m: %s" % [want[0], "seen" if want[1] else "not seen"])
		if want[0] == 245.0:
			_check(b.target_id == a.ship_id and b.target_module == 3 and a.cloak_by == b.ship_id, "the lock comes back with the bracket, and the pilot reads who sees him")
	b.global_position = a.global_position + Vector3(0, 0, -900)
	tick.call(8)
	arena.evas[77] = {"pos": a.global_position + Vector3(0, 200, 0), "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 90.0, "team": b.team, "sys": -1, "from": 0}
	tick.call(8)
	_check(Clarity.in_sight(b, a) and a.cloak_by == Cloak.BY_SUIT, "one of a team is enough: a suit nearby shows it to a ship 900 m off")
	arena.evas.clear()
	# Scanners.
	for sc in [["scanner", 600.0], ["deep_scanner", 1200.0]]:
		var t0: String = b.types[0]
		b.types[0] = sc[0]
		b.hp[0] = 10.0
		b.global_position = a.global_position + Vector3(0, 0, -float(sc[1]) - a.radius + 10.0)
		tick.call(8)
		var near: bool = not Cloak.hides(a, b.team)
		b.global_position += Vector3(0, 0, -20)
		tick.call(8)
		_check(near and Cloak.hides(a, b.team), "a %s sees it to %d m" % [sc[0], sc[1]])
		b.types[0] = t0
	# The time.
	hide.call()
	tick.call(int(Cloak.HIDE * 60.0) - 60)
	_check(a.cloak == Cloak.HIDDEN, "19 s later it is still gone")
	tick.call(70)
	_check(a.cloak == Cloak.RESTING and Clarity.in_sight(b, a) and b.target_id == a.ship_id, "20 s are the most, and the lock is back")
	_check(a.shield_arc_hp[0] == 0.0, "its shield is not back in the same moment")
	_check(Cloak.shields_due(a) > Cloak.SHIELD_BACK * (a.shield_arc_hp.size() - 1) and Cloak.shields_due(a) <= Cloak.SHIELD_BACK * a.shield_arc_hp.size(), "and the SHIELDS row counts until it is")
	a.set_meta("cloak_over", Defs.game_time() - Cloak.SHIELD_BACK * a.shield_arc_hp.size())
	tick.call()
	_check(a.shield_arc_hp[0] == 100.0 and Cloak.shields_due(a) == 0.0, "it comes back as strong as it was")
	# What ends it.
	var ends := {
		"boosting": func() -> void: a.boosting = true,
		"cruising": func() -> void: a.cruise = true,
		"the tractor": func() -> void: a.tractor_on = "ship:%d" % b.ship_id,
		"a hook": func() -> void: a.hook_on = "ship:%d:0" % b.ship_id,
		"the beam array": func() -> void: a.array_on = true,
		"the saw": func() -> void: a.saws = PackedInt32Array([1, 0, -1]),
		"a charge armed": func() -> void: a.charge_hold = 0.2,
		"a generator without power": func() -> void: a.online[part] = 0,
		"a broken generator": func() -> void: a.hp[part] = 0.0,
		"a hull hit": func() -> void: ShipSystems.on_hull_hit(arena, {"weapon": "laser", "team": b.team}, a, 0),
		"a second press": func() -> void: a.inputs = {"helm": {"cloak": int(a.get_meta("cloak_taps", 0)) + 1}},
	}
	var hp0: float = a.hp[part]
	for what: String in ends:
		hide.call()
		a.inputs = {"helm": {"cloak": int(a.get_meta("cloak_taps", 0))}}
		tick.call()
		var held: bool = a.cloak == Cloak.HIDDEN
		ends[what].call()
		tick.call()
		_check(held and a.cloak == Cloak.RESTING, "%s ends it" % what)
		a.cruise = false
		a.jump_charge = 0.0
		a.tractor_on = ""
		a.hook_on = ""
		a.array_on = false
		a.saws = PackedInt32Array()
		a.charge_hold = 0.0
		a.hp[part] = hp0
	# The jump drive charges on while hidden; the jump itself is seen.
	hide.call()
	a.jump_charge = 0.5
	tick.call()
	_check(a.cloak == Cloak.HIDDEN, "a jump may charge while hidden")
	a.jump_charge = 0.9999
	var stood: Vector3 = a.global_position
	ShipSystems._step_jump(a, 0.1, arena)
	_check(a.cloak == Cloak.RESTING and a.jump_charge == 0.0, "the jump itself ends it")
	a.global_position = stood
	hide.call()
	b.global_position = a.global_position + Vector3(0, 0, -a.CELL * 0.5)
	ShipSystems._collide_pair(a, b, arena)
	_check(a.cloak == Cloak.RESTING, "touching a ship ends it")
	# A ram is told at the usual moment, and then it is no secret either.
	var t1: String = a.types[1]
	hide.call()
	a.types[1] = "ram"
	b.global_position = a.global_position + Vector3(0, 0, -200)
	a.velocity = -a.global_basis.z * 45.0
	tick.call()
	_check(a.cloak == Cloak.RESTING, "a ram on its way is seen coming")
	a.types[1] = t1
	a.velocity = Vector3.ZERO
	# A shot: asked first, then the cloak ends, then a full second.
	hide.call()
	arena.crew[78] = {"ship": a.ship_id, "seat": "gun1", "team": a.team, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0}
	_check(Cloak.hold_fire(a, ["gun1"], arena).is_empty() and a.cloak == Cloak.HIDDEN, "the first click only asks")
	_check(Cloak.hold_fire(a, ["gun1"], arena).is_empty() and a.cloak == Cloak.HIDDEN, "a double click is one click")
	a.set_meta("cloak_ask_gun1", Defs.game_time() - 1.0)
	_check(Cloak.hold_fire(a, ["gun1"], arena).is_empty() and a.cloak == Cloak.RESTING, "the second ends the cloak and does not fire yet")
	_check(Cloak.hold_fire(a, [], arena).is_empty() and Cloak.quiet(a), "for a full second nothing leaves the ship")
	a.set_meta("cloak_guns", Defs.game_time() - 0.01)
	_check(Cloak.hold_fire(a, [], arena) == ["gun1"] and not Cloak.quiet(a), "then the shot goes off")
	arena.crew.erase(78)
	hide.call()
	_check(Cloak.hold_fire(a, ["gun1"], arena).is_empty() and a.cloak == Cloak.HIDDEN, "a bot at a gun never ends it")
	# Who cannot.
	a.design["class"] = "Juggernaut"
	fresh.call()
	_check(Cloak.why_not(arena, a) == "ship too big for a cloak", "nothing above a frigate")
	a.design["class"] = "Frigate"
	# A bot looks for it where it went.
	hide.call()
	b.cloak_lock = a.ship_id
	var way: Dictionary = Cloak.bot_search(b, "helm", arena)
	_check(way.has("turn") and way.has("move"), "a bot flies to the place it saw it last")
	fresh.call()


func _grinder_rules() -> void:
	var pr: Array = await _pair("Ranger@laser>grinder@laser>hook", "Vanguard", 400.0)
	var a: Node = pr[0]
	a.online.fill(1)
	a.velocity = Vector3.ZERO
	a.global_basis = Basis.IDENTITY
	var part: int = _find(a, "grinder")
	var gun: int = _find(a, "hook")
	_check(part >= 0 and gun >= 0 and Grinder.grinds(a), "a ship with a hook and a running grinder")
	var at: Vector3 = a.global_transform * Grinder.mouth(a, part)
	var out := func(pos: Vector3, team: int) -> void:
		arena.crew[77] = {"team": team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "carry": 0, "item": {}}
		arena.evas[77] = {"pos": pos, "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 90.0, "team": team, "sys": -1, "from": 0}
	var tick := func() -> void:
		ShipSystems.step(a, 1.0 / 60.0, arena)
		Eva.step(arena, 1.0 / 60.0)
	out.call(at, a.team)
	tick.call()
	_check(arena.evas.has(77), "it spares its own side")
	out.call(at + Vector3(0, 0, -6), 1)
	tick.call()
	_check(arena.evas.has(77), "6 m off it touches nobody")
	a.online[part] = 0
	out.call(at, 1)
	tick.call()
	_check(arena.evas.has(77), "switched off it does nothing")
	a.online[part] = 1
	tick.call()
	_check(not arena.evas.has(77) and arena.crew[77].get("cause", "") == "grinder", "an enemy who touches it is dead (%s)" % arena.crew[77].get("cause", ""))
	# A real harpoon through the arena's own shot step.
	var spot: Vector3 = at + Vector3(0, 0, -60)
	out.call(spot, 1)
	arena.evas[77].vel = Vector3.ZERO
	var from: Vector3 = a.global_transform * a.cell_pos(gun) + Vector3(0, 0, -4)
	arena.fire(a, "hook", from, (spot - from).normalized() * 220.0, a.seat_of[gun])
	for f in 60:
		await _frames(1)
		if a.hook_on != "":
			break
	_check(a.hook_on == "man:77" and arena.evas.has(77), "a harpoon close by takes hold of a person, it does not kill (%s)" % a.hook_on)
	_check(arena._projectiles.values().filter(func(p): return p.weapon == "hook").all(func(p): return p.life <= 0.0) and ShipSystems.hook_ends(a, arena).size() == 2, "the harpoon is spent and the line shows")
	if not arena.evas.has(77) or a.hook_on == "":
		return
	var secs := 0.0
	while arena.evas.has(77) and secs < 9.0:
		tick.call()
		secs += 1.0 / 60.0
	_check(not arena.evas.has(77) and secs >= Grinder.PULL_LEAST - 0.6 and secs < 5.0, "from 60 m the pull ends in the grinder, after %.1f s and never under 3" % secs)
	tick.call()
	_check(a.hook_on == "", "and the hook is free again")
	# From very near it takes as long: time to cut the line.
	for near in [3.0, 60.0]:
		out.call(at + Vector3(0, 0, -near), 1)
		Grinder.latch(a, "", 77, arena)
		var n := 0
		while arena.evas.has(77) and n < 600:
			tick.call()
			n += 1
		_check(n >= int(Grinder.PULL_LEAST * 60.0) and n < 260, "%d m: %.1f s on the line" % [near, n / 60.0])
		tick.call()
	# R for a second.
	out.call(at + Vector3(0, 0, -60), 1)
	Grinder.latch(a, "", 77, arena)
	for f in 50:
		arena.evas[77]["mend_t"] = arena._time
		tick.call()
	arena._broadcast_evas(1.0)
	var said: Array = Grinder.plate(arena, arena._eva_view.get(77, []))
	_check(a.hook_on == "man:77" and said.size() == 2 and said[0] == "HOOKED   they pull you into a grinder" and said[1][0] == "Hold " + Keybinds.label("fix") and said[1][1].begins_with("cutting the line 8"), "they read what happens and the key (%s)" % [said])
	for f in 15:
		if arena.evas.has(77):
			arena.evas[77]["mend_t"] = arena._time
		tick.call()
	_check(a.hook_on == "" and arena.evas.has(77) and not arena.evas[77].has("hook") and (arena.evas[77].vel - a.velocity).length() < 5.5, "one second on R cuts the line, and they do not fly on")
	arena._broadcast_evas(1.0)
	_check(Grinder.plate(arena, arena._eva_view.get(77, [])).is_empty(), "then the plate is gone")
	_check(not Grinder.latch(a, "", 77, arena), "whoever cut free is not hooked again at once")
	arena.evas[77].free_until[a.ship_id] = arena._time - 0.1
	_check(Grinder.latch(a, "", 77, arena), "but a few seconds later")
	ShipSystems.hook_release(a, arena, "let go")
	# Somebody who holds R on a plate: R goes to the line at once.
	var patch: Node = pr[1]
	var plate_at := -1
	var beside := Vector3.ZERO
	for i in patch.types.size():
		for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP]:
			var q: Vector3 = patch.cell_pos(i) + d * (Vector3(patch.sizes[i]).dot(d.abs()) * Unit.CELL * 0.5 + 1.5)
			if plate_at < 0 and ShipInterior.is_structure(patch.types[i]) and not range(patch.types.size()).any(func(j): return EvaMend._off(patch, j, q) < 1.0):
				plate_at = i
				beside = q
	patch.set_module_hp(plate_at, 1.0)
	out.call(patch.global_transform * beside, 1)
	for f in 20:
		arena.evas[77]["mend_t"] = arena._time
		tick.call()
	_check(arena.evas[77].has("mend"), "R mends the plate beside them")
	Grinder.latch(a, "", 77, arena)
	for f in 12:
		arena.evas[77]["mend_t"] = arena._time
		tick.call()
	_check(not arena.evas[77].has("mend") and float(arena.evas[77].hook.cut) > 0.15, "hooked, the same held R cuts the line at once")
	for f in 60:
		arena.evas[77]["mend_t"] = arena._time
		tick.call()
	_check(a.hook_on == "" and arena.evas.has(77), "and they are free after a second")
	# A hull in between: they hang there.
	var b: Node = pr[1]
	b.velocity = Vector3.ZERO
	b.global_position = at + Vector3(0, 0, -30.0 - b.radius)
	out.call(b.global_position + Vector3(0, 0, -b.radius - 8.0), 1)
	Grinder.latch(a, "", 77, arena)
	for f in 600:
		tick.call()
	var hangs: bool = arena.evas.has(77) and (arena.evas[77].pos as Vector3).z < b.global_position.z
	_check(hangs and a.hook_on == "man:77", "a hull in between holds them")
	arena.evas.erase(77)   # as when they climb in
	tick.call()
	_check(a.hook_on == "", "whoever gets inside is free")
	# Without a grinder it only brings them to the ship.
	a.set_module_hp(part, 0.0)
	b.global_position += Vector3(0, 5000, 0)
	out.call(at + Vector3(0, 0, -40), 1)
	Grinder.latch(a, "", 77, arena)
	for f in 400:
		tick.call()
	_check(arena.evas.has(77) and a.hook_on == "" and (arena.evas[77].pos as Vector3).distance_to(at) < 12.0, "without a grinder they end beside the ship, alive")
	arena.evas.erase(77)
	arena.crew.erase(77)
	arena._eva_view.erase(77)


func _hp_sum(s: Node) -> float:
	var n := 0.0
	for v in s.hp:
		n += v
	return n


## A Bomber that touches a hull and holds K to the end tears a hole two or three
## rooms wide in it (vision 24 Dec: its charges sat behind the side armour and
## took nothing), lying alongside or nose on after a ram, into bow or side.
## (A Wayfarer's bow is one cell wide: there is only one room to touch.)
func _bomber_blast() -> void:
	var ends := func(s: Node, dir: Vector3) -> Array:   # the outermost cell that way, nearest the middle
		var top := -INF
		var at := Vector3.ZERO
		for i in s.types.size():
			for q in s.cells_of(i):
				var p: Vector3 = Vector3(q) * s.CELL
				var h: float = p.dot(dir)
				var off := (p - dir * h).length()
				if h > top + 0.01 or h > top - 0.01 and off < at.length():
					top = maxf(top, h)
					at = p - dir * h
		return [top, at]
	for t in ["Ranger", "Vanguard", "Wayfarer", "Lancer"]:
		for how in [["alongside", Vector3.RIGHT, 0.0], ["nose on, into the bow of", Vector3.FORWARD, PI], ["nose on, into the side of", Vector3.FORWARD, PI * 0.5]]:
			var pr: Array = await _pair("Bomber", t, 400.0)
			var a: Node = pr[0]
			var b: Node = pr[1]
			a.velocity = Vector3.ZERO
			b.velocity = Vector3.ZERO
			a.global_basis = Basis.IDENTITY
			b.global_basis = Basis(Vector3.UP, how[2])
			var to: Vector3 = how[1]
			var mine: Array = ends.call(a, to)
			var its: Array = ends.call(b, b.global_basis.inverse() * -to)
			if how[2] == 0.0:   # its charges lie at the other's side, not its cockpit
				mine[1] = a.cell_pos(a.types.find("charge")) * Vector3(0, 1, 1)
			b.global_position = a.global_position + mine[1] - b.global_basis * its[1] + to * (mine[0] + its[0] + b.CELL)
			var was: PackedFloat32Array = b.hp.duplicate()
			_occupy(a, "helm")
			a.inputs["helm"] = {"arming": Defs.DETONATE_HOLD - 0.1, "detonate": a._det_seen}
			ShipSystems._step_detonate(a, arena)   # the pilot is there and holds K
			a.inputs["helm"] = {"arming": Defs.DETONATE_HOLD, "detonate": a._det_seen + 1}
			ShipSystems._step_detonate(a, arena)
			var lost := 0
			for i in b.types.size():
				lost += int(was[i] > 0.0 and b.hp[i] <= 0.0)
			print("[bomber] %s a %s: %d rooms broken of %d, it %s, the Bomber %s" % [how[0], t, lost, b.types.size(), "lives" if b.alive else "dies", "lives" if a.alive else "dies"])
			if how[2] == 0.0:
				_check(("%d room" % lost) in ShipSystems.bang_words(a, arena), "its pilot reads what it took: " + ShipSystems.bang_words(a, arena))
				a.set_meta("det_by_hand", -5)
				_check(ShipSystems.bang_words(a, arena).begins_with("YOUR CHARGE WAS HIT"), "a charge a hit set off is not told as fired by hand")
				_check(range(a.types.size()).filter(func(i): return a.types[i] == "charge" and not a.part_gone(i) and a.hp[i] <= 0.0).is_empty(), "a charge that went off is gone, not broken")
			if t == "Wayfarer" and how[2] == PI:   # its bow is one narrow block of armour, that is what it is for
				_check(b.hp[b.types.find("armor")] < was[b.types.find("armor")], "the block at a Wayfarer's bow takes the bang")
				continue
			_check(lost >= 2 and lost <= Defs.CHARGE_ROOMS, "a Bomber %s a %s blows two or three rooms off it (%d)" % [how[0], t, lost])


## K held to the end arms the charges; they wait for the touch or the hand
## (vision 24 Dec). Whatever takes the hand off K counts as letting go.
func _armed_charges() -> void:
	for how in ["waits", "let go", "early", "touch", "stern", "own team", "left", "left early", "stunned", "page", "defused"]:
		var pr: Array = await _pair("Bomber", "Ranger", 400.0)
		var a: Node = pr[0]
		var b: Node = pr[1]
		for p in arena.crew.keys():
			if arena.crew[p].ship == a.ship_id and arena.crew[p].seat == "helm":
				arena.crew.erase(p)
		arena.crew[8800] = {"team": a.team, "ship": a.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
		var ch: Array = range(a.types.size()).filter(func(q): return a.types[q] == "charge")
		var live := func() -> int: return ch.filter(func(q): return a.hp[q] > 0.0).size()
		var n: int = live.call()
		var hold := func(secs: float) -> void:
			a.inputs["helm"] = {"arming": secs, "detonate": a._det_seen}
			ShipSystems._step_detonate(a, arena)
		hold.call(3.0)
		var early: bool = how in ["early", "left early"]
		hold.call(Defs.DETONATE_HOLD - 0.1 if early else Defs.DETONATE_HOLD)
		hold.call(Defs.DETONATE_HOLD - 0.1 if early else Defs.DETONATE_HOLD)
		var ready: bool = live.call() == n and ShipSystems.armed(a) != early
		var blows: bool = how in ["let go", "touch", "left", "stunned", "page"]
		match how:
			"let go", "early":
				hold.call(0.0)
			"touch", "stern", "own team":
				var way := -1.0 if how != "stern" else 1.0
				if how == "own team":
					b.team = a.team
				b.global_basis = a.global_basis
				b.velocity = a.velocity   # no blow: the touch alone
				for k in 400:   # nearer until the hulls meet
					b.global_position = a.global_position + a.global_basis.z * way * (a.radius + b.radius - 0.1 * k)
					var at0: Vector3 = b.global_position
					ShipSystems._collide_pair(a, b, arena)
					if b.global_position != at0:
						break
				hold.call(Defs.DETONATE_HOLD)
			"left", "left early":
				arena.crew[8800].seat = ""
				a.inputs["helm"] = {}
				ShipSystems._step_detonate(a, arena)
			"stunned":
				a.stun["helm"] = 2.0
				hold.call(Defs.DETONATE_HOLD)
				a.stun.erase("helm")
			"page":
				a.inputs["helm"] = {"auto": 1, "detonate": a._det_seen}
				ShipSystems._step_detonate(a, arena)
			"defused":
				a.set_meta("det_off", true)   # as ShipSystems.defuse leaves it
				a.charge_hold = 0.0
				hold.call(Defs.DETONATE_HOLD)
				hold.call(0.0)
		var now: int = live.call()
		_check(ready and now == (0 if blows else n), "charges armed, %s: %s (%d of %d left)" % [how, "they go off" if blows else "nothing blows", now, n])
		if how in ["left", "stunned", "page"]:
			_check(str(a.get_meta("det_why", "")) != "", "and the pilot is told why: " + str(a.get_meta("det_why", "")))
		_check(not blows or a.charge_hold == 0.0, "no charge is armed any more")
		arena.crew.erase(8800)
		a.inputs.clear()


## The clone tank on a hull is solid: a shot through its glass hits the cockpit,
## one over it misses, nobody gets stuck in it, and it never sticks out so far
## that shots are not even looked at.
func _tank_hits() -> void:
	var tanks := 0
	var out := []
	for n: String in DesignLib.names():
		var s := _spawn(0, n, Vector3(0, 3000, 0))
		await _frames(1)
		var t: Array = s._tank_body()
		if t.is_empty():
			if Respawn.clone_cockpit(s):
				out.append(n + ": no tank")
		else:
			tanks += 1
			var mid: Vector3 = (t[1] + t[2]) * 0.5
			var away: Vector3 = (mid - s.cell_pos(t[0])) * Vector3(1, 0, 1)
			away = away.normalized() if away.length() > t[3] + s.CELL else Vector3.RIGHT
			var free := func(at: Vector3) -> bool: return s.cell_owner.get(Vector3i((at / s.CELL).round()), -1) < 0
			var from: Vector3 = s.global_transform * (mid + away * (t[3] + 0.6))
			var to: Vector3 = s.global_transform * mid
			if not free.call(mid):
				out.append(n + ": the tank stands inside a room")
			elif free.call(mid + away * (t[3] + 0.6)):
				if s.raycast_module(from, to) != t[0]:
					out.append(n + ": a shot flies through the glass")
				var at = s.hull_entry(from, to)
				if at == null or absf((s.to_local(at) - mid).length() - t[3]) > 0.1:
					out.append(n + ": the flash is not on the glass")
			if s.raycast_module(to, to + s.global_basis * away * 0.1) >= 0:
				out.append(n + ": stuck in the tank")
			if maxf(t[1].length(), t[2].length()) + t[3] > s.shield_radius():
				out.append("%s: sticks out %.1f of %.1f m" % [n, maxf(t[1].length(), t[2].length()) + t[3], s.radius])
			if absf(t[2].y) > absf(t[1].y) and t[1].y > 0.0:
				var over: Vector3 = Vector3(t[2]) + Vector3.UP * (t[3] + 0.3)
				if free.call(over) and s.raycast_module(s.global_transform * (over + Vector3(0.5, 0, 0)), s.global_transform * (over - Vector3(0.5, 0, 0))) >= 0:
					out.append(n + ": a shot over it hits")
		arena.ships.erase(s.ship_id)
		s.queue_free()
	_check(tanks >= 5 and out.is_empty(), "the clone tank of %d ships is solid, a hit on it is a hit on the cockpit (%s)" % [tanks, ", ".join(out)])


## Hull = what is left of the ship as it was built (vision 24 Dec).
func _hull_number() -> void:
	var s: Node = (await _pair("Ranger", "Vanguard", 400.0))[0]
	_check(is_equal_approx(s.health_fraction(), 1.0), "a whole ship reads 100 %")
	var all := 0.0
	for v in s.max_hp:
		all += v
	var room := _find(s, "laser")
	s._destroy_part(room)
	_check(is_equal_approx(s.health_fraction(), 1.0 - s.max_hp[room] / all), "a room shot off takes its share of the hull number (%.3f)" % s.health_fraction())
	_check(is_equal_approx(s.rest_fraction(), 1.0), "what is left is whole: bots and the 35 % rules read that")
	s.set_module_hp(room, s.max_hp[room])
	_check(is_equal_approx(s.health_fraction(), 1.0), "rebuilt, it counts again")


## Two bots that boost at each other part before their hulls meet.
func _no_crash() -> void:
	var bots = Net.settings.bots
	Net.settings.bots = 1
	var near := INF
	var hulls := 0.0
	for _try in 4:   # (a rocket into the cockpit can end it before they meet: that is no crash)
		await _clear()
		var a := _spawn(0, "Dart", Vector3(0, 400, 225), 0.0)
		var b := _spawn(1, "Dart", Vector3(0, 400, -225), PI)
		near = INF
		hulls = a.radius + b.radius
		for i in 480:
			await _frames(1)
			if not is_instance_valid(a) or not is_instance_valid(b) or not a.alive or not b.alive:
				break
			near = minf(near, a.global_position.distance_to(b.global_position))
		if near < 200.0:
			break
	_check(near < 200.0 and near > hulls, "two Darts close in and do not crash (nearest %.0f m, their hulls %.0f m)" % [near, hulls])
	Net.settings.bots = bots
	await _clear()


## Whoever the world sends works like the crewmate you hire (G: "leagues worse
## than a player"): a pirate aims badly, lets a full gun wait, and drifts silent while
## its one person carries. A bot team's ship does none of it.
func _npc_hands() -> void:
	var bots = Net.settings.bots
	Net.settings.bots = 1
	var spread := {}
	var volleys := {}
	for t in [Pirates.PIRATE_TEAM, 1]:
		await _clear()
		var foe := _spawn(0, "Vanguard", Vector3(0, 400, 0), 0.0)
		foe.set_meta("bots_gone", true)   # a target, no more
		var a := _spawn(t, "Dart", Vector3(0, 400, 200), 0.0)
		a.set_meta("dev_no_haul", true)
		await _frames(1500)
		volleys[t] = int(a.get_meta("bot_volley_helm", 0))
		var turns: Array[Vector3] = []
		for k in 40:
			a.set_meta("bot_volley_helm", 1000 + k)
			a.remove_meta("bot_turn")   # no easing between two looks
			turns.append(arena.Bot.think(a, "helm", arena).get("turn", Vector3.ZERO))
		spread[t] = 0.0
		for v in turns:
			spread[t] += v.distance_to(turns[0]) / 40.0
		a.set_meta("bot_volley_helm", 0)
		if t == 1:
			_check(not NpcHands.on(a), "a bot team's Dart keeps full hands")
			continue
		# One load carried: 6 s of nothing, then on.
		a.remove_meta("dev_no_haul")
		for i in a.types.size():
			a.store[i] = minf(a.store[i], 1.0)
		a.reactor_store = 3.0
		a.set_meta("bot_haul_t", CrewDrones.CARRY_EVERY - 0.05)
		await _frames(30)
		_check(NpcHands.busy(a), "a pirate that carries is busy")
		var at: int = a.get_meta("bot_volley_helm", 0)
		await _frames(120)
		var from: Vector3 = -a.global_basis.z
		await _frames(120)
		_check(rad_to_deg(from.angle_to(-a.global_basis.z)) < 3.0 and a.get_meta("bot_volley_helm", 0) == at and a.inputs.get("helm", {}).is_empty(),
			"while it carries, its ship neither turns nor fires (%.1f degrees)" % rad_to_deg(from.angle_to(-a.global_basis.z)))
		await _frames(120)
		_check(not NpcHands.busy(a) and not a.inputs.get("helm", {}).is_empty(), "then it flies on")
		a.team = 0
		_check(not NpcHands.on(a), "a pirate's ship you took is yours, hands and all")
	_check(spread[8] > spread[1] + 0.04, "a pirate's aim jumps with every volley (%.3f, a bot team's %.3f)" % [spread[8], spread[1]])
	_check(volleys[8] > 0 and volleys[8] < volleys[1], "a pirate lets full guns wait: %d volleys in 25 s, a bot team %d" % [volleys[8], volleys[1]])
	# Its missile is let go: a ship that crosses at 25 m/s 500 m off is missed. A bot
	# team's finds it.
	for t in [Pirates.PIRATE_TEAM, 1]:
		await _clear()
		var m := _spawn(t, "Mallet", Vector3(0, 400, 0), 0.0)
		var run := _spawn(0, "Sparrow", Vector3(-60, 400, -500), 0.0)
		for s in [m, run]:
			s.set_meta("bots_gone", true)
		m.target_id = run.ship_id
		await _frames(2)
		var had: float = Array(run.hp).reduce(func(a, b): return a + b, 0.0)
		arena.fire(m, "rocket", m.global_position - m.global_basis.z * 20.0, (run.global_position - m.global_position).normalized() * 110.0)
		for k in 480:
			if not is_instance_valid(run) or not run.alive:
				break
			run.global_position = Vector3(-60.0 + 25.0 * k / 60.0, 400, -500)
			run.velocity = Vector3(25, 0, 0)
			await _frames(1)
		var hurt: bool = not is_instance_valid(run) or not run.alive or Array(run.hp).reduce(func(a, b): return a + b, 0.0) < had - 1.0
		_check(hurt == (t == 1), "a Mallet's rocket at a crossing Sparrow, team %d: %s" % [t, "hits" if hurt else "misses"])
	# A hired crewmate steers no longer than a pirate, a person at the same gun does.
	await _clear()
	var own := _spawn(0, "Beacon", Vector3(0, 400, 0), 0.0)
	var aim_at := _spawn(1, "Vanguard", Vector3(0, 400, -800), 0.0)
	own.target_id = aim_at.ship_id
	var poor := []
	for who in [[], ["gun1"]]:
		own.crew_drones = who.size()
		own.hand_seats = PackedStringArray(who)
		arena.fire(own, "rocket", own.global_position + Vector3(0, 30, -30), Vector3(0, 0, -110), "gun1")
		var shot: int = arena._next_proj_id - 1
		poor.append(arena._projectiles[shot].poor_hand)
		poor.append(arena._proj_nodes[shot].get_meta("poor_hand") if arena._proj_nodes.has(shot) else poor[-1])
	_check(poor == [false, false, true, true], "whose missile is let go early [person host, peer, crewmate host, peer]: %s" % [poor])
	# The nest's gunners: they find a target with nobody at a helm, and wait too.
	await _clear()
	var prey := _spawn(0, "Vanguard", Vector3(0, 400, 0), 0.0)
	prey.set_meta("bots_gone", true)
	var nest: Node = arena.ships[arena.spawn_ship_at(Pirates.PIRATE_TEAM, Pirates.NEST_NAME, Pirates.nest_design(), Vector3(0, 400, 150), 0.0)]   # its back gun looks away
	await _frames(1100)
	var looks := func(seat: String, way: Vector3) -> bool: return Gunnery.can_bear(nest, nest.seat_of.find(seat), way) == ""
	var bow: Vector3 = -nest.global_basis.z
	var rooms: Array = nest.parts_of("cargo")
	_check(rooms.size() == 4 and rooms.all(func(i): return nest.hp[i] == Defs.part_hp("cargo") * Pirates.NEST_STORE_HP) and nest.max_hp[nest.types.find("hull")] == Defs.part_hp("hull"),
		"a nest's store is tough, the rest of it is not (%s)" % [rooms.map(func(i): return nest.hp[i])])
	_check(["gun1", "gun2", "gun4"].all(func(g): return looks.call(g, bow) and not looks.call(g, -bow)) and looks.call("gun3", -bow) and not looks.call("gun3", bow), "a nest looks out over its bow with three heavy guns, back with one")
	_check(NpcHands.on(nest) and nest.has_meta("crew_ready_gun1") and ["gun1", "gun2", "gun4"].all(func(g): return int(nest.get_meta("bot_volley_" + g, 0)) > 0),
		"a nest's gunners shoot, with the hired crewmate's hands")
	var told := func(way: Vector3) -> String:
		prey.global_position = nest.global_position + way.normalized() * 900.0
		return Gunnery.facing_words(nest, prey)
	var sides: Array = [bow, -bow, nest.global_basis.x, -bow - nest.global_basis.y].map(told)   # last: below and behind, the clever way in
	nest.hp[nest.seat_of.find("gun1")] = 0.0
	sides.append(told.call(bow))
	_check(sides == ["3 heavy guns face you", "1 heavy gun faces you", "3 heavy guns face you", "No gun reaches you here", "2 heavy guns face you"],
		"the target window tells a nest's strong side from its weak ones: %s" % [sides])
	await _clear()
	await _line_tells_true("nest", Pirates.nest_design(), Vector3(0, 0, -1), ["gun1", "gun2", "gun4", "gun3"], 3000)
	await _line_tells_true("Outpost", Outpost.design(), Vector3(0, 0, -1), [], 2000)   # roof lasers too slow for a shuttle
	Net.settings.bots = bots
	await _clear()


## The lessons' cards at 1280 x 720, hint open: no word is wider than the
## narrowest card, and the wide card ends above the crosshair.
func _lesson_cards() -> void:
	var hud: Control = preload("res://scripts/tutorial/tutor_hud.gd").new()
	add_child(hud)
	hud.set_process(false)
	hud._why.visible = true
	hud._card.visible = true
	var wide := []
	var deep := []
	var seen := 0
	for f in DirAccess.get_files_at("res://scripts/tutorial"):
		if not f.ends_with(".gd"):
			continue
		var steps := FileAccess.get_file_as_string("res://scripts/tutorial/" + f).split("{\"id\": \"")
		for step in steps.slice(1):
			var words := _written(step, "text")
			if words == "":
				continue
			seen += 1
			var name := "%s/%s" % [f, step.get_slice("\"", 0)]
			if step.contains("\"card\": true"):
				hud._why_title.text = _written(step, "title")
				hud._why_text.text = hud._plain(words)
				for i in 2:
					await get_tree().process_frame
					hud._why.reset_size()
				if hud._why.size.x > 900.0 or hud._why.size.y > 500.0:
					deep.append("%s %s" % [name, hud._why.size])
				continue
			hud._fill_line(words)
			hud._hint.text = hud._plain(_written(step, "hint"))
			hud._hint.visible = hud._hint.text != ""
			for w: float in [360.0, hud.CARD_W]:
				for i in 3:
					await get_tree().process_frame
					hud._card.size = Vector2(w, 0)
				if hud._card.size.x > w + 1.0:
					wide.append("%s %d" % [name, hud._card.size.x])
				elif w == hud.CARD_W and hud._card.size.y > 330.0:
					deep.append("%s %d" % [name, hud._card.size.y])
	_check(seen > 150, "the lessons' cards are measured (%d)" % seen)
	_check(wide.is_empty(), "no word on a lesson's card is wider than the card: %s" % [wide])
	_check(deep.is_empty(), "a lesson's card ends above the crosshair, its hint open: %s" % [deep])
	hud.free()


## The words a lesson's step has under this key, as its script has them.
func _written(step: String, key: String) -> String:
	var m := RegEx.create_from_string("\"%s\": \"((?:[^\"\\\\]|\\\\.)*)\"" % key).search(step)
	return "" if m == null else m.get_string(1).c_unescape().replace("%d", "30").replace("%s", "station")


## The smallest ship flies round a base from its bow to its stern: no gun fires
## at it that the target window's line did not count (vision 28 Dec). lap in frames.
func _line_tells_true(what: String, design: Dictionary, bow: Vector3, must: Array, lap: int) -> void:
	var prey := _spawn(0, "Mosquito", Vector3(0, 400, 0), 0.0)
	prey.set_meta("bots_gone", true)
	prey.set_meta("tutorial_safe", true)   # it lives through the lap
	var base: Node = arena.ships[arena.spawn_ship_at(Pirates.PIRATE_TEAM, "Base", design, Vector3(0, 400, 300), 0.0)]
	var told := {}    # gun seat -> last frame it was counted
	var fired := {}
	var lies := {}
	var seen: int = arena._next_proj_id
	for f in lap:
		var turn := TAU * f / lap
		for i in prey.hp.size():
			prey.hp[i] = prey.max_hp[i]
		prey.global_position = base.to_global(bow.rotated(Vector3.UP, turn) * 260.0 + Vector3(0, 90.0 * sin(turn * 3.0), 0))
		for i in Gunnery.guns_facing(base, prey):
			told[base.seat_of[i]] = f
		await _frames(1)
		for id in range(seen, arena._next_proj_id):
			var p: Dictionary = arena._projectiles.get(id, {})
			if p.get("owner", 0) != base.ship_id or not Defs.family(p.weapon) in ["laser", "cannon", "rocket"]:
				continue
			fired[p.seat] = int(fired.get(p.seat, 0)) + 1
			# At the edge of its arc a hired gunner's aim error lets a gun fire past
			# a shuttle it cannot reach: only a shot that points at the hull counts.
			var to: Vector3 = prey.global_position - p.pos
			var points: bool = (p.vel as Vector3).angle_to(to) < asin(minf(1.0, prey.radius / to.length()))
			if points and f - int(told.get(p.seat, -1000)) > 60:   # a burst may end just after
				lies[p.seat] = roundi(rad_to_deg(turn))
		seen = arena._next_proj_id
	_check(lies.is_empty() and must.all(func(g): return fired.has(g)), "%s: every gun that fires at a shuttle was counted in the window (shots %s, uncounted at degrees %s)" % [what, fired, lies])
	await _clear()


## No automation (G 24 Dec): with a person at the helm who does not click and nobody
## at the other seats, no gun of the ship fires. Point defence alone works by itself.
## TAKE A WRECK opens the nose of its ship, so that a shot reaches the cockpit (a
## redrawn Ranger once had armour there and the lesson no end). What it takes
## away must be nothing the wreck needs: armour, plating, thrusters or guns.
func _wreck_lesson() -> void:
	var drill := load("res://scripts/tutorial/drill_wreck.gd")
	await _clear()
	var t := _spawn(1, drill.SHIP, Vector3(0, 400, 0), 0.0)
	await _frames(2)
	var gone: Array = drill.before_cockpit(t)
	var kinds: Array = gone.map(func(i): return Defs.family(t.types[i]))
	_check(kinds.all(func(k): return k in ["armor", "hull", "thruster", "laser", "control"]), "TAKE A WRECK: its %s loses nothing it needs: %s" % [drill.SHIP, kinds])
	if not gone.is_empty():
		_check(_before_the_cockpit(t, drill, 1.0) != [], "TAKE A WRECK: the check sees what stands before the cockpit")
	drill.open_nose(t)
	await _frames(2)
	for side: float in [-1.0, 1.0]:
		var in_way := _before_the_cockpit(t, drill, side)
		_check(in_way.is_empty(), "TAKE A WRECK: from the %s nothing stands before the cockpit: %s" % ["left" if side < 0.0 else "right", in_way])
	await _clear()


## GETTING ACROSS: its Wasp has a gun and a pod room, the pod lands on the first
## ship and never on the second while its point defence works; and the sheet's
## numbers are the game's.
func _pod_lesson() -> void:
	var drill := load("res://scripts/tutorial/drill_pod.gd")
	await _clear()
	var wasp := _spawn_design(0, "Wasp", DesignLib.normalize(drill.wasp()), Vector3(0, 400, 0), 0.0)
	await _frames(2)
	_check("gun1" in wasp.seats() and wasp.types.has("pod") and not wasp.types.has("hook"), "GETTING ACROSS: its Wasp has a gun to sit at, a pod and no hook: %s" % [wasp.seats()])
	for guarded: bool in [false, true]:
		var foe := _spawn_design(1, "Practice ship", DesignLib.normalize(drill.target(guarded)), Vector3(0, 400, -drill.OVER), PI)
		await _frames(2)
		foe.online.fill(1)
		var bay: int = wasp.types.find("pod")
		var pod := PodFlight.start(arena, wasp, bay, (foe.global_position - wasp.global_transform * wasp.cell_pos(bay)).normalized())
		var end := str(PodFlight.course(arena, pod, Defs.POD_FUEL_TIME).end)
		_check(end == ("shot" if guarded else "hull"), "GETTING ACROSS: %s point defence the pod ends '%s'" % ["with" if guarded else "without", end])
		if guarded:
			foe.damage_module(foe.types.find("pd"), 9999.0, 0.0, arena)
			await _frames(2)
			end = str(PodFlight.course(arena, pod, Defs.POD_FUEL_TIME).end)
			_check(end == "hull", "GETTING ACROSS: its point defence shot off, the pod ends '%s'" % end)
		foe.global_position += Vector3(0, 0, -5000)
	var words := ""
	for c in load("res://scripts/tutorial/tutorial.gd").COURSES:
		if c.id == "across":
			words = str(c.sheet)
	var small: Dictionary = Defs.MODULES.teleporter.teleport
	var big: Dictionary = Defs.MODULES.teleporter_l.teleport
	for w: String in ["for %d s" % int(Defs.POD_FUEL_TIME), "up to %d m, the big one %d m" % [int(small.range), int(big.range)],
			"Within %d m" % int(Defs.MODULES.dock_spike.spike.range), "both ways for %d s" % int(Boarding.SPIKE_OPEN)]:
		_check(words.contains(w), "GETTING ACROSS: the sheet says '%s'" % w)
	_check(int(small.shield_pass) == 0 and int(big.shield_pass) == 1, "GETTING ACROSS: the big teleporter gets through one small shield, the other through none")
	await _clear()


## FIRST MATCH: its own galaxy is one the game takes, with one gate from home to
## home; every goal opens a sheet that is there; a real match has no goals (G 9
## Dec); and whoever climbed into an enemy base by a hole can climb out by it.
func _first_match() -> void:
	var tut := load("res://scripts/tutorial/tutorial.gd")
	var drill := load("res://scripts/tutorial/drill_first.gd")
	_check(arena.tutorial == null, "FIRST MATCH: a real match has no goals")
	var got: Array = GalaxyLib.clean(load("res://scripts/tutorial/first_map.gd").RECIPE)
	_check(got[1] == "" and [0, 1] in got[0].lanes and got[0].homes == [0, 1], "FIRST MATCH: its galaxy, one gate from home to home %s" % got[1])
	_check(tut.COURSES.any(func(c): return str(c.id) == "first"), "FIRST MATCH is in the list of lessons")
	var code := FileAccess.get_file_as_string("res://scripts/tutorial/drill_first.gd")
	var ids := RegEx.create_from_string('"glance": "([^\"]+)"').search_all(code).map(func(m): return m.get_string(1))
	Clarity.name_said("YOUR OUTPOST", Vector3(0, 0, 9000))
	_check(Clarity.is_named("YOUR OUTPOST", Vector3(0, 40, 9000)) and not Clarity.is_named("YOUR OUTPOST", Vector3.ZERO) and not Clarity.is_named("JUMP GATE", Vector3(0, 0, 9000)), "a place the HUD names is not named again by a lesson, another one is")
	var hud_named = load("res://scripts/tutorial/tutor_hud.gd")
	# One count: the goal's number in its words is the one at the card's head.
	var goal_steps := [{"text": "A match."}, {"text": "**#n  Fill** it."}, {"text": "**#n  Fly** home."}, {"text": "You won."}]
	_check(range(4).map(func(k): return hud_named.with_count(goal_steps, k, 4)) == [["", "A match."], ["1 / 2", "**1  Fill** it."], ["2 / 2", "**2  Fly** home."], ["", "You won."]]
		and hud_named.with_count([{"text": "One."}, {"text": "Two."}], 1, 2)[0] == "2 / 2", "a goal's number in the words is the one at the card's head")
	_check(FileAccess.get_file_as_string("res://scripts/tutorial/drill_first.gd").count("\"**#n  ") == 8, "FIRST MATCH numbers its eight goals from that count")
	# A goal shows only the cards it needs; THE YARD spells the yard page's own words.
	_check(GlanceSheet.course_by_id("mining:stop,laser,collect").sheet.cards.size() == 3 and GlanceSheet.course_by_id("yard:dock").sheet.cards.size() == 1
		and GlanceSheet.course_by_id("mining").sheet.cards.size() == 6, "a goal of FIRST MATCH shows only the cards of a sheet that it needs")
	var yard_words := str(GlanceSheet.course_by_id("yard").sheet.cards)
	_check(preload("res://scripts/economy/shipyard_panel.gd").take_words("Ranger", "helm") in yard_words and "PRINT" in yard_words, "THE YARD spells the buttons as the yard's page does")
	# A number and its unit stay on one line, in every card of every lesson.
	var nb := String.chr(0xa0)
	_check(GlanceSheet.keep_units("Inside 300 m their 2 guns, 25 s, 5.6 km. 3 ships") == "Inside 300%sm their 2 guns, 25%ss, 5.6%skm. 3 ships" % [nb, nb, nb], "a number and its unit never part on a lesson's card")
	var card_hud: Control = hud_named.new()
	card_hud._line = HFlowContainer.new()
	card_hud._fill_line("Inside 300 m their tractor **waits 5 s** here")
	var said: Array = card_hud._line.get_children().map(func(c): return c.text)
	_check(said == ["Inside", "300%sm" % nb, "their", "tractor", "waits", "5%ss" % nb, "here"], "the card lays number and unit as one word: %s" % [said])
	card_hud._line.free()
	card_hud.free()
	# A lesson's card never covers INCOMING or the aim ring, however long its text.
	var keeps: Array[Rect2] = [Rect2(430, 148, 420, 62), Rect2(585, 238, 110, 110)]
	var side_bad := []
	for vp: Vector2 in [Vector2(1280, 720), Vector2(1152, 720), Vector2(1706, 720)]:
		var shift := Vector2((vp.x - 1280.0) * 0.5, 0)
		var here: Array[Rect2] = []
		for b in keeps:
			here.append(Rect2(b.position + shift, b.size))
		for h in range(100, 480, 20):
			for y: float in [160.0, 296.0]:
				var c: Rect2 = hud_named.side_rect(vp, y, h, 0.72 if h * 1.0 > vp.y - 84.0 - y else 1.0, here)
				if not c.has_area() or hud_named.covers(c, here) or c.end.y > vp.y - 84.0 + 1.0 or c.end.x > vp.x:
					side_bad.append([vp, h, y, c])
	_check(side_bad.is_empty() and hud_named.covers(Rect2(330, 14, 540, 248), keeps) and not hud_named.covers(Rect2(330, 14, 540, 124), keeps), "a lesson's card stands clear of INCOMING and the aim ring at every length: %s" % [side_bad.slice(0, 3)])
	var sign_words := Rect2(484, 284, 32, 32).merge(Rect2(400, 340, 200, 21))
	_check(hud_named.goal_at(sign_words, Vector2(500, 300)) and not hud_named.goal_at(sign_words, Vector2(620, 300)), "a lesson's marker joins the HUD's goal mark on the same place")
	Clarity.name_said("YOUR OUTPOST via Arlen · gate · JUMP GATE", Vector3(500, 0, 0))
	_check(Clarity.is_named("JUMP GATE", Vector3(500, 0, 0)), "the gate a goal line leads through is not named again")
	var way_code: String = load("res://scripts/galaxy/galaxy_hud.gd").source_code.get_slice("func _waypoint(", 1).get_slice("\nfunc ", 0)
	_check(way_code.count("_way_text(") == way_code.count("_way_named(") and "_way_named(" in way_code, "a goal line counts as naming its place where its words are drawn, and only there")
	_check(hud_named.one_spot(Vector3(8, 0, -443), Vector3(0, 0, -495), Vector3.ZERO) and not hud_named.one_spot(Vector3(80, 0, -443), Vector3(0, 0, -495), Vector3.ZERO), "two rocks in one line get one name and one distance, two apart keep theirs")
	var foot := str(GlanceSheet.course_by_id("flying").sheet.foot)
	# How long an emergency jump takes: with jump fuel, and without (vision, 29 Dec).
	var jump_words := ["%d s" % int(Defs.EMERGENCY_CHARGE), "%d s" % int(Defs.JUMP_CHARGE_NO_FUEL)]
	for said_by: String in [str(GlanceSheet.course_by_id("travel:cancel").sheet.cards), FileAccess.get_file_as_string("res://scripts/tutorial/drill_travel.gd").get_slice("It jumps toward the gate", 1).get_slice("\n", 0)]:
		_check(jump_words.all(func(w): return w in said_by) and "jump fuel" in said_by, "an emergency jump is never promised in 25 s to a dry ship: %s" % said_by)
	# The F1 help says how to leave a lost fight in the same words.
	var leave_steps: Array = FileAccess.get_file_as_string("res://scripts/tutorial/drill_flying.gd").split("\n")
	var leave_line := ""
	for l: String in leave_steps:
		if "**Losing?** Leave" in l:
			leave_line = l
	var help_says := " ".join(KeyWords.leave_words())
	for w: Array in [["{JUMP}", Keybinds.label("jump").to_upper()], ["{S}", KeyWords._caps("S")], ["{CRUISE}", Keybinds.label("cruise").to_upper()], ["%d m", "%d m" % int(Defs.WEAPONS.tractor.range)], ["**", ""]]:
		leave_line = leave_line.replace(w[0], w[1])
	_check(help_says in leave_line, "the lesson and the F1 help say how to leave a fight in the same words: %s | %s" % [help_says, leave_line.strip_edges()])
	_check("Inside %d m their tractor" % int(Defs.WEAPONS.tractor.range) in foot, "FLYING AND FIGHTING: the sheet names the tractor's true reach")
	var says := [495.0, 999.7, 5631.0, 9960.0, 172456.0].map(func(d): return Clarity.metres(d))
	_check(says == ["495 m", "1.0 km", "5.6 km", "10.0 km", "172.5 km"], "a far place reads in km: %s" % [says])
	var hud_code := load("res://scripts/tutorial/tutor_hud.gd")
	var on_it := []
	for k in 48:
		var dir := Vector2.from_angle(TAU * k / 48.0)
		for w: float in [40.0, 160.0, 320.0]:
			var box: Rect2 = hud_code.edge_words(Vector2(600, 400), dir, Vector2(w, 24))
			if box.intersects(Rect2(582, 382, 36, 36)) or (box.get_center() - Vector2(600, 400)).dot(dir) > 0.0:
				on_it.append([k, w])
	_check(on_it.is_empty(), "a lesson's edge arrow never lies on its own words: %s" % [on_it])
	# A lesson's ship made from a real one lacks what would spoil the lesson, also
	# when that ship is drawn anew (29 Dec: DISRUPT's gunner had a heavy laser).
	for lesson_ship: Array in [["DISRUPT", load("res://scripts/tutorial/drill_disrupt.gd").ionizer(), "gun1", ["ion"]], ["GETTING ACROSS", load("res://scripts/tutorial/drill_pod.gd").wasp(), "gun1", ["laser_m"]]]:
		var plan: Dictionary = DesignLib.normalize(lesson_ship[1])
		var ship: Node = _spawn_design(0, str(lesson_ship[0]), plan, Vector3(0, 900, 0), 0.0)
		await _frames(1)
		var has: Array = range(ship.types.size()).filter(func(k): return ship.seat_of[k] == lesson_ship[2] and Defs.MODULES.get(ship.types[k], {}).has("weapon")).map(func(k): return ship.types[k])
		_check(has == lesson_ship[3], "%s: at %s stands only what the lesson needs: %s" % [lesson_ship[0], lesson_ship[2], has])
	# QA's round with a clock (29 Dec): the load buys the fighter, nobody is told
	# there that the team is too small, and a goal's page is short.
	var price: Dictionary = EconDefs.design_cost(DesignLib.flying(DesignLib.get_design(drill.FIGHTER)))
	var bank: float = drill.short_of(price, 160.0)
	_check(bank < price.ferrite and bank + 160.0 > price.ferrite and drill.short_of(price, 9999.0) == 0.0, "FIRST MATCH: the bank lacks just your load for the %s (%d of %d Ferrite)" % [drill.FIGHTER, bank, price.ferrite])
	var teacher := GDScript.new()
	teacher.source_code = "extends Node\nvar lesson := true\nvar crew := {1: {\"team\": 0}}\nvar controller = self\nfunc in_lesson() -> bool:\n\treturn lesson\n"
	teacher.reload()
	var class_room: Node = teacher.new()
	var alone := CrewNeed.people(class_room, 0)
	class_room.lesson = false
	_check(alone == 0 and CrewNeed.people(class_room, 0) == 1, "a lesson's yard never says that your team is too small, a match's does")
	class_room.free()
	_check(ids.filter(func(id): return ":" in id).size() == 7 and ids.all(func(id): return not ":" in id or GlanceSheet.course_by_id(id).sheet.cards.size() == id.count(",") + 1), "FIRST MATCH: a goal's page holds only the cards it needs %s" % [ids])
	_check(ids.size() == 9 - 1 and ids.all(func(id): return not GlanceSheet.course_by_id(id).is_empty()), "FIRST MATCH: every goal has its sheet %s" % [ids])
	await _clear()
	var base := _spawn_design(1, "Outpost", load("res://scripts/galaxy/outpost.gd").design(), Vector3(0, 400, 0), 0.0)
	await _frames(2)
	for i in base.types.size():
		if Vector3i(base.cells[i]) == drill.HOLE:
			base._destroy_part(i)
	await _frames(2)
	var keep: Dictionary = arena.crew.duplicate(true)
	var hole: Vector3i = drill.HOLE
	var inside: Vector3i = Eva.hole_ways(base, Interior.severed_tiles(base)).get(hole, hole)
	_check(inside != hole, "FIRST MATCH: their Outpost has a hole to climb in by")
	var by_hole := Interior.tile_center(inside).lerp(Interior.tile_center(hole), 0.3)
	arena.crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": base.ship_id, "carry": 0, "hp": 100.0, "dead": 0.0}
	for near: bool in [false, true]:
		arena.evas.erase(1)
		arena.crew[1].walk = base.ship_id
		arena.avatar_pos[1] = [base.ship_id, by_hole if near else Interior.tile_center(inside + (inside - hole))]
		arena.eva_step_out()
		_check(arena.evas.has(1) == near, "a boarder %s the hole %s out" % ["at" if near else "away from", "climbs" if near else "does not get"])
	await _staff_go_on(inside)
	# Not when stunned, and not with their Core in your arms.
	var rules = arena.match_rules
	for why: String in ["stunned", "carrying their Core"]:
		arena.evas.erase(1)
		arena.crew[1].walk = base.ship_id
		arena.crew[1]["stun"] = 3.0 if why == "stunned" else 0.0
		arena.avatar_pos[1] = [base.ship_id, by_hole]
		if why != "stunned":
			var held := GDScript.new()
			held.source_code = "extends Node\nfunc core_on(_peer: int) -> int:\n\treturn 1\n"
			held.reload()
			arena.match_rules = held.new()
		arena.eva_step_out()
		_check(not arena.evas.has(1), "a boarder %s does not climb out" % why)
	if arena.match_rules != rules:
		arena.match_rules.free()
		arena.match_rules = rules
	arena.evas.erase(1)
	arena.avatar_pos.erase(1)
	arena.crew = keep
	await _clear()


## The parts on the lesson's line of fire, in the ship's own space.
func _before_the_cockpit(t: Node, drill: GDScript, side: float) -> Array:
	var brain: int = range(t.types.size()).filter(func(i): return Defs.family(t.types[i]) == "helm")[0]
	var from: Vector3 = Vector3(side * sin(drill.LEFT), 0, -cos(drill.LEFT)) * drill.FAR
	var out := {}
	for k in 200:
		var c := Vector3i((from.lerp(t.cell_pos(brain), k / 200.0) / t.CELL).round())
		for i in t.types.size():
			if i != brain and not t.ghost[i] and t.cells_of(i).has(c):
				out[t.types[i]] = true
	return out.keys()


func _nobody_sits() -> void:
	var bots = Net.settings.bots
	Net.settings.bots = 0
	for n in ["Vanguard", "Citadel", "Beacon", "Hive", "Watchtower", "Halberdier", "Prism"]:
		await _clear()
		var a := _spawn(0, n, Vector3(0, 400, 0), 0.0)
		var b := _spawn(1, "Ranger", Vector3(0, 400, -220), PI)
		await _frames(3)
		arena.crew[1] = {"team": 0, "ship": a.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		a.target_id = b.ship_id
		arena.sim_fired.clear()
		var hp0 := 0.0
		for h in b.hp:
			hp0 += h
		for i in a.charges.size():
			a.charges[i] = 1.0
		await _frames(480)
		var hp1 := 0.0
		for h in b.hp:
			hp1 += h
		_check(arena.sim_fired.is_empty() and is_equal_approx(hp0, hp1), "%s: nobody at its guns, nothing fires (%s)" % [n, arena.sim_fired])
	arena.crew.erase(1)
	Net.settings.bots = bots
	await _clear()


## A probe that lands on armour of any shape goes on to the nearest system.
func _probe_on_armour() -> void:
	var pr: Array = await _pair("Hacker", "Citadel", 120.0)
	var b: Node = pr[1]
	var seen := {}
	for i in b.types.size():
		if Interior.is_structure(b.types[i]) and not seen.has(b.types[i]):
			seen[b.types[i]] = true
			b.hacks = {}
			ShipSystems.hack(arena, b, i, {"weapon": "probe", "owner": 0, "team": 0, "seat": "", "aim_ship": b.ship_id, "module": -1})
			_check(b.hacks.size() == 1 and not Interior.is_structure(b.types[b.hacks.keys()[0]]), "a probe on %s goes on to a system" % b.types[i])
	_check(seen.has("nose") or seen.has("wedge"), "tried on shaped armour too (%s)" % [seen.keys()])
	b.hacks = {}


## Spike plates (vision 24 Dec): half of a ram's blow goes back into the ram.
func _spike_plates() -> void:
	var got := {}
	for who in ["PlateTest", "SpikeTest"]:
		var pr: Array = await _pair("Bomber", who, 200.0)
		var a: Node = pr[0]
		var b: Node = pr[1]
		var plate := range(b.types.size()).filter(func(i): return Defs.family(b.types[i]) == "armor")[2] as int   # the middle of its bow
		var ram: int = a.types.find("ram")
		b.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 400, 0))
		a.global_basis = Basis(Vector3.UP, PI)
		var at: Vector3 = b.global_transform * (b.cell_pos(plate) + Vector3(0, 0, -b.CELL * 0.9))
		a.global_position += at - a.global_transform * a.cell_pos(ram)
		a.velocity = Vector3(0, 0, 26.0)
		b.velocity = Vector3.ZERO
		var was_a: PackedFloat32Array = a.hp.duplicate()
		var was_b: PackedFloat32Array = b.hp.duplicate()
		ShipSystems._collide_pair(a, b, arena)
		_check(range(a.types.size()).any(func(i): return a.types[i] == "ram" and a.hp[i] <= 0.0) == (who == "SpikeTest"), "%s: the ram spike %s" % [who, "breaks on spike plates" if who == "SpikeTest" else "lives through plain armour"])
		got[who] = [_hp_gone(a, was_a), _hp_gone(b, was_b)]
	var bare: Array = got.PlateTest
	var plated: Array = got.SpikeTest
	_check(plated[0] > bare[0] * 2.0 and plated[1] < bare[1] * 0.8, "spike plates send half of a ram's blow back (rammer loses %d, was %d; the rammed ship %d, was %d)" % [plated[0], bare[0], plated[1], bare[1]])
	# A saw that eats them wears itself down as fast.
	var pr2: Array = await _pair("Ranger@laser>saw", "SpikeTest", 400.0)
	var sawyer: Node = pr2[0]
	var it: Node = pr2[1]
	sawyer.online.fill(1)
	sawyer.global_basis = Basis.IDENTITY
	it.global_basis = Basis(Vector3.UP, PI)
	var arm: int = _find(sawyer, "saw")
	var hit: int = range(it.types.size()).filter(func(i): return it.types[i] == "spikes")[2]
	it.global_position += sawyer.global_transform * Saws.disc(sawyer, arm) - it.global_transform * it.cell_pos(hit)
	sawyer.inputs = {"helm": {"saw": true}}
	var arm_was: float = sawyer.hp[arm]
	var it_was: PackedFloat32Array = it.hp.duplicate()
	for f in 61:
		Saws.step(sawyer, 1.0 / 60.0, arena)
	_check(absf(arm_was - sawyer.hp[arm] - Saws.EAT * 0.5) < 20.0 and absf(_hp_gone(it, it_was) - Saws.EAT * 0.5) < 20.0, "a saw on spike plates loses as much as it eats (%d and %d)" % [arm_was - sawyer.hp[arm], _hp_gone(it, it_was)])


## A pilot's own hook reels in to his saw while the key is held; letting go only
## holds; a boost tears it out at any time; bots leap at a ship that backs off.
func _reel_rules() -> void:
	var pr: Array = await _pair("Sawfish", "Ranger", 120.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	a.online.fill(1)
	a.velocity = Vector3.ZERO
	b.velocity = Vector3.ZERO
	_check(not true in Saws.words(a, arena), "no key cap before a hook holds")
	var hk: int = _find(a, "hook")
	var line: Vector3 = (b.global_position - a.global_transform * a.cell_pos(hk)).normalized()
	arena._projectiles.clear()
	for k in 40:
		a._queued.append([0.0, hk, line, Defs.HELM_SPREAD_MAX, false, false])
	await _frames(1)
	var off := 0.0
	for p in arena._projectiles.values():
		if p.weapon == "hook":
			off = maxf(off, (p.vel - a.velocity).normalized().angle_to(line))
	_check(arena._projectiles.size() >= 40 and off < 0.002, "a harpoon flies where it is aimed, from the pilot's seat too (%d shots, %.2f degrees off)" % [arena._projectiles.size(), rad_to_deg(off)])
	arena._projectiles.clear()
	a.hook_on = ""
	ShipSystems.hook_latch(a, "helm", b, _find(b, "armor"), arena)
	_check(Saws.reels(a) and Saws.words(a, arena) == [true, "reel in"], "hooked and apart the key says reel in (%s)" % [Saws.words(a, arena)])
	var tick := func(n: int, held: bool) -> void:
		a.inputs = {"helm": {"saw": held}}
		for f in n:
			ShipSystems._step_hook(a, 1.0 / 60.0, arena)
	var long: float = a.hook_len
	tick.call(60, false)
	_check(a.hook_len == long and not a.reeling and Saws.reeled_by(b, arena) == null, "without the key the line only holds")
	tick.call(60, true)
	_check(a.hook_len < long - 5.0 and a.reeling and Saws.reeled_by(b, arena) == a, "with it the line gets shorter, and the other ship knows at once")
	tick.call(1, false)
	_check(a.hook_on != "" and Saws.reeled_by(b, arena) == null, "let go: it holds, nobody pulls")
	b.boosting = true
	tick.call(int(60 * ShipSystems.SAW_TEAR) + 20, true)
	_check(a.hook_on == "", "a boost tears it out while it pulls")
	b.boosting = false
	b.global_basis = Basis.IDENTITY
	a.global_position = b.global_position + Vector3(0, 0, -60)
	a.look_at(b.global_position)
	_check(Saws.back_off(b, a), "a saw ahead: the way out is back")
	a.global_position = b.global_position + Vector3(0, 0, 60)
	a.global_basis = Basis.IDENTITY
	_check(not Saws.back_off(b, a), "a saw astern: the way out is ahead")
	a.global_position = b.global_position + Vector3(0, 0, a.radius + b.radius + 12.0)
	b.velocity = Vector3(0, 0, -6)
	a.velocity = Vector3(0, 0, -6)
	_check(Saws.bot_think(a, b, arena).boost, "a bot boosts the last metres after a ship that backs off as fast as it comes")
	b.velocity = Vector3.ZERO
	_check(not Saws.bot_think(a, b, arena).boost, "but not at one that stands")
	# Torn off, it does not leap after them: S and SHIFT must get a pilot free.
	var away: Vector3 = a.global_position
	a.global_position += b.global_transform * b.cell_pos(_find(b, "armor")) - a.global_transform * Saws.disc(a, _find(a, "saw"))
	a.inputs = {"helm": {"saw": true}}
	Saws.step(a, 1.0 / 60.0, arena)
	_check(not Saws.on_us(b, arena).is_empty(), "its disc is in the hull")
	a.global_position = away
	b.velocity = Vector3(0, 0, -6)
	_check(not Saws.bot_think(a, b, arena).boost, "a ship that boosts off a bot's saw gets away: no leap for %d s" % Saws.TORN)
	b.velocity = Vector3.ZERO
	await _tear_rules()
	await _shield_near_rules()
	# On its way in a bot throws its harpoon, and not again right after one came off.
	pr = await _pair("Sawfish", "Ranger", 120.0)
	a = pr[0]
	b = pr[1]
	a.online.fill(1)
	a.cooldown.fill(0.0)
	a.charges.resize(a.types.size())
	a.charges.fill(1.0)
	a.look_at(b.global_position)
	for f in 240:   # its nose settles on the part
		var th: Dictionary = Saws.bot_think(a, b, arena)
		a.global_basis = a.global_basis.rotated(a.global_basis.x.normalized(), th.turn.x * 0.01).rotated(a.global_basis.y.normalized(), th.turn.y * 0.01).orthonormalized()
	var clicks: int = a.get_meta("bot_volley_helm", 0)
	a.set_meta("line_on", Defs.game_time())
	Saws.bot_think(a, b, arena)
	_check(clicks > 0 and int(a.get_meta("bot_volley_helm", 0)) == clicks, "a bot with a saw throws its harpoon on the way in, and rests after a line came off")
	# Its saw gone, it lets go and leaves.
	ShipSystems.hook_latch(a, "helm", b, _find(b, "armor"), arena)
	var held: bool = a.hook_on != ""
	a.hp[_find(a, "saw")] = 0.0
	arena.crew.clear()
	a.target_id = b.ship_id
	var BOTS := preload("res://scripts/combat/bot.gd")
	BOTS.think(a, "helm", arena)
	_check(held and a.hook_on == "" and BOTS.is_fleeing(a, arena), "without its saw it lets go of the line and leaves")


## The blade is in: a boost away from the arm always tears free, whatever the
## grip, and costs the part the disc is in (vision 24 Dec, QA round 46).
## Side shields only: it turns the nearer one to a warhead, not always the left.
func _shield_near_rules() -> void:
	var pr: Array = await _pair("Watchtower", "Ranger", 300.0)
	var a: Node = pr[0]
	a.online.fill(1)
	for q in a.shield_arc_hp.size():
		a.shield_arc_hp[q] = 200.0
	var said := []
	for deg in [90.0, 146.0, -146.0, 30.0]:
		var dir: Vector3 = a.global_basis * Vector3(sin(deg_to_rad(deg)), 0.0, -cos(deg_to_rad(deg)))
		var near: Array = Warhead.shield_near(a, dir)
		var turn: Vector3 = BotDodge.answer(a, "helm", {"pos": a.global_position + dir * 200.0, "vel": -dir * 45.0}, arena).get("turn", Vector3.ONE * 9.0)
		said.append([a.arc_dir(near[0]).x > 0.0, roundi(near[1]), signf(snappedf(turn.y, 0.01))])
	_check(said == [[true, 0, 0.0], [true, 56, -1.0], [false, -56, 1.0], [true, -60, 1.0]], "a ship with side shields turns the nearer one to a warhead (%s)" % [said])


func _tear_rules() -> void:
	for ahead in [true, false]:
		var pr: Array = await _pair("Sawfish", "Pathfinder" if ahead else "Ranger", 120.0)   # a cockpit with no reactor beside it
		var a: Node = pr[0]
		var b: Node = pr[1]
		a.online.fill(1)
		b.global_basis = Basis.IDENTITY
		a.global_basis = Basis.IDENTITY.rotated(Vector3.UP, PI) if ahead else Basis.IDENTITY
		b.force_update_transform()
		a.force_update_transform()
		var bit: int = _find(b, "helm" if ahead else "thruster")
		ShipSystems.hook_latch(a, "helm", b, _find(b, "thruster"), arena)
		var saws := func(move: float, n: int) -> void:
			a.inputs = {"helm": {"saw": true}}
			b.inputs = {"helm": {"move": Vector3(0, 0, move)}}
			b.boosting = true
			for f in n:
				a.global_position += b.global_transform * b.cell_pos(bit) - a.global_transform * Saws.disc(a, _find(a, "saw"))
				a.force_update_transform()
				b.hp[bit] = b.max_hp[bit]   # only the way out counts here
				if ahead:   # nothing else left within the teeth
					for k in b.types.size():
						if k != bit and ShipSystems.part_gap(b, k, b.cell_pos(bit) / b.CELL) < Saws.TOUCH:
							b.hp[k] = 0.0
				Saws.step(a, 1.0 / 60.0, arena)
				if b.ghost[bit]:
					break
		_check(Saws.back_off(b, a) == ahead, "a saw %s: the plate names the way it does not push" % ("ahead" if ahead else "astern"))
		saws.call(-1.0 if ahead else 1.0, 90)
		_check(not b.ghost[bit] and Saws.price(b, arena) == bit and a.hook_on != "", "a boost into the disc frees nobody")
		var second: int = Saws.price_behind(b, arena)
		saws.call(1.0 if ahead else -1.0, 90)
		_check(second == -1 if ahead else second >= 0 and b.ghost[second] == 1 and not b.types[second] in ["helm", "reactor"], "the part behind it goes too, never what the ship lives by (%s)" % (b.types[second] if second >= 0 else "none"))
		_check(b.ghost[bit] == 1 and a.hook_on == "" and Saws.on_us(b, arena).is_empty() and (b.velocity - a.velocity).length() > Saws.OFF, "a boost away from it tears free: the part it was in is lost, the line is off")
		_check(b.alive == not ahead, "its only cockpit bitten, that ends the ship" if ahead else "a thruster less, the ship lives")
	var pr2: Array = await _pair("Sawfish", "Ranger", 120.0)
	var saw: Node = pr2[0]
	var hull: Node = pr2[1]
	saw.online.fill(1)
	saw.inputs = {"helm": {"saw": true}}
	hull.global_basis = Basis.IDENTITY
	saw.global_basis = Basis.IDENTITY.rotated(Vector3.UP, PI)
	hull.force_update_transform()
	saw.force_update_transform()
	var pit: int = _find(hull, "helm")
	var ticks := 0
	while hull.alive and hull.hp[pit] == hull.max_hp[pit] and ticks < 600:
		saw.global_position += hull.global_transform * hull.cell_pos(pit) - saw.global_transform * Saws.disc(saw, _find(saw, "saw"))
		saw.force_update_transform()
		Saws.step(saw, 1.0 / 60.0, arena)
		ticks += 1
	_check(ticks > 156, "a blade in the nose takes the cockpit last: %.1f s, longer than an answer after 2 s and the pull take" % (ticks / 60.0))
	var bumped := []
	for joined in [true, false]:
		var pr3: Array = await _pair("Sawfish", "Ranger", 120.0)
		var x: Node = pr3[0]
		var y: Node = pr3[1]
		x.global_position = y.global_position + Vector3(0, 0, y.CELL * 2.0)
		x.force_update_transform()
		x.velocity = Vector3.ZERO
		y.velocity = (x.global_position - y.global_position).normalized() * 25.0
		x.saws = PackedInt32Array([_find(x, "saw"), y.ship_id if joined else 0, 0 if joined else -1])
		var was: PackedFloat32Array = y.hp.duplicate()
		ShipSystems._collide_pair(x, y, arena)
		bumped.append(_hp_gone(y, was))
	_check(bumped[0] == 0.0 and bumped[1] > 0.0, "hulls that a saw holds together do not ram each other (%d, apart %d)" % [bumped[0], bumped[1]])


func _hp_gone(s: Node, was: PackedFloat32Array) -> float:
	var n := 0.0
	for i in s.hp.size():
		n += maxf(0.0, was[i]) - maxf(0.0, s.hp[i])
	return n


func _ram_rules() -> void:
	for t in ["Redoubt", "Vanguard", "Wayfarer"]:
		var pr: Array = await _pair("Bomber", t, 120.0)
		var a: Node = pr[0]
		var b: Node = pr[1]
		var front := 0
		for i in b.types.size():
			if b.hp[i] > 0.0 and b.cell_pos(i).z < b.cell_pos(front).z:
				front = i
		var was: PackedFloat32Array = b.hp.duplicate()
		ShipSystems.ram_blow(b, front, 5000.0, b.global_basis.z, arena)
		var hurt := 0
		var other := 0
		for i in b.types.size():
			if b.hp[i] < was[i] - 0.5 or b.ghost[i]:
				if (b.cell_pos(i) - b.cell_pos(front)).length() < b.CELL * 5.0:
					hurt += 1
				else:
					other += 1
		_check(hurt >= 1 and other == 0, "a ram's blow at a %s's front stays there (%d parts near, %d far)" % [t, hurt, other])
		a.set_meta("ram_run_until", 0.0)
		var free: Vector2 = a.turn_limits(a.turn_thrusters(), float(a.total_cells))
		a.inputs = {"helm": {"boost": true, "move": Vector3(0, 0, -1)}}
		_occupy(a, "helm")
		await _frames(4)
		var held: Vector2 = a.turn_limits(a.turn_thrusters(), float(a.total_cells))
		_check(held.x < free.x * 0.5, "a ram that boosts in hardly turns (%.2f of %.2f)" % [held.x, free.x])
	var bench: Node = load("res://scripts/dev/ram_bench.gd").new()
	bench.arena = arena
	add_child(bench)
	var flew_on: Dictionary = await bench.run("Vanguard", 99.0, 1, true)
	var broke: Dictionary = await bench.run("Ranger", 1.0, 1, true)
	_check(flew_on.hit and flew_on.warned > 2.5, "a ship that flies on is rammed, and was warned %.1f s before" % flew_on.warned)
	_check(not broke.hit and broke.warned > 0.0, "a ship that breaks sideways a second after the warning is missed")
	# Spike plates across a bow: a bot that looks turns them to the ram, the
	# spike breaks on them and nobody aboard is hurt (vision 24 Dec).
	var looked: float = BotDodge.share()
	BotDodge.looks = 1.0
	var met := {"hit": false}
	for k in [3, 7, 1, 9]:   # its spike may still pass beside the bow
		if not met.hit:
			met = await bench.run("Shell", 1.0, k, false, "bot", 1.0)
	BotDodge.looks = looked
	_check(met.hit and not met.dead and met.off < 45.0 and met.spikes > 0.99 and met.touched == "spikes", "a bot Shell turns its plates to a ram and breaks the spike (%s)" % met)
	bench.queue_free()


## A big ship's pilot scatters more, but never beyond the cap, and every bolt
## stays inside the ring the pilot sees (vision 23 Dec: a Vanguard hit a still
## ship at 75 m with 44 of 100). Prints the share of hits for four ships.
## Locked on, W never flies my ship back and S never ahead, however the enemy flies
## (vision, 28 Dec). A fast enemy on a straight line; the keys are held 12 s, then let go.
func _keys_own_way() -> void:
	const DT := 0.05
	var one: Node = (await _pair("Ranger", "Ranger", 300.0))[0]
	one.hold_range = 300.0
	var said := [-1.0, 1.0, 0.0].map(func(push): return preload("res://scripts/combat/pilot_hud.gd").lock_words(one, push, "lets it come closer"))
	_check(said == ["LOCKED ON · closing", "LOCKED ON · backing off", "LOCKED ON · keeping 300 m · lets it come closer"], "the lock's line with W, S and no key: %s" % [said])
	for who: String in ["Vanguard", "Ranger"]:
		for way: float in [15.0, -15.0, 4.0, -4.0, 0.0]:   # m/s towards me
			for from: float in [-600.0, -160.0, 250.0]:   # W from afar and from near, S
				var push := signf(from)
				var two := await _pair(who, "Ranger", absf(from))
				var s: Node = two[0]
				var foe: Node = two[1]
				_occupy(s, "helm")
				s.manned_seats = PackedStringArray(["helm"])
				s.helm_manned = true
				s.target_id = foe.ship_id
				s.velocity = Vector3.ZERO
				var worst := 0.0     # m/s the wrong way
				var best := 0.0      # the right way
				var first := -1.0    # s until the guns reach
				var over := 0.0      # m/s more than its engines make
				for k in 240:
					s.inputs["helm"] = {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3(0, 0, push)}
					Supply.charge(s, 1.0)
					s.assign_control()
					s.simulate(DT, arena)
					var away: Vector3 = foe.global_position.direction_to(s.global_position)
					var gap: float = foe.global_position.distance_to(s.global_position)
					foe.velocity = away * way if gap > s.radius + foe.radius + 12.0 or way < 0.0 else Vector3.ZERO
					foe.global_position += foe.velocity * DT
					var own: float = s.velocity.dot(away) * push
					over = maxf(over, s.velocity.length() - Defs.PILOT_SPEED_FRAC * s.fwd_accel / Defs.DAMPING)
					worst = minf(worst, own)
					best = maxf(best, own)
					if first < 0.0 and gap <= s.weapon_reach():
						first = (k + 1) * DT
				var tag := "%s, %s held from %.0f m, the enemy at %+.0f m/s" % [who, "W" if push < 0.0 else "S", absf(from), way]
				print("[own way] %s: right way up to %.1f, wrong way %.1f m/s, in reach after %.1f s" % [tag, best, worst, first])
				_check(worst > -0.3, "%s: my ship flies the other way at %.1f m/s" % [tag, -worst])
				_check(over < 0.3, "%s: my ship flies %.1f m/s faster than its engines can" % [tag, over])
				_check(best > 1.0 or from == -160.0 and way > 0.0, "%s: my ship does not move" % tag)


## W held from 300 m: the dock of your own base slows the ship so that it touches at 4 m/s
## at most and hardly later; nothing of it with SHIFT, an enemy near, W let go, or flying past.
func _dock_catch() -> void:
	const DT := 1.0 / 60.0
	for n: String in ["Mosquito", "Dart", "Gleaner", "Ranger", "Vanguard"]:
		var took := {}
		for how: String in ["today", "home", "SHIFT", "enemy near", "past", "bot"]:
			var two := await _at_base(n)
			var s: Node = two[0]
			var b: Node = two[1]
			b.team = s.team if how != "today" else 1
			DockCatch.bench = b
			var foe: Node = _spawn(1, "Ranger", b.global_position + Vector3(0, 300, 150), 0.0) if how == "enemy near" else null
			if foe != null:
				await _frames(3)
			if how != "bot":
				_occupy(s, "helm")
				s.set_meta("dev_point", ["helm"])
			s.manned_seats = PackedStringArray(["helm"])
			s.helm_manned = true
			s.target_id = 0
			var side := Vector3(b.radius + s.radius + 15.0, 0, 0) if how == "past" else Vector3.ZERO
			s.global_transform = Transform3D(Basis.IDENTITY, b.global_position + Vector3(0, 0, 300) + side)
			s.velocity = Vector3.FORWARD * Defs.PILOT_SPEED_FRAC * s.fwd_accel / Defs.DAMPING
			var top: float = s.velocity.length()
			var least := INF
			var caught := false
			var t := 0.0
			var hit := -1.0
			while t < 260.0:
				t += DT
				s.inputs["helm"] = {"pilot": 1, "lock": false, "heading": Vector3.FORWARD, "move": Vector3.FORWARD, "boost": how == "SHIFT"}
				Supply.charge(s, 1.0)
				s.assign_control()
				caught = caught or DockCatch.acts(s, Vector3.FORWARD, arena)
				s.simulate(DT, arena)
				var z: float = s.global_position.z - b.global_position.z
				if absf(z) < 100.0:
					least = minf(least, s.velocity.length())
				if _parts_gap(s, b) <= s.CELL:
					hit = s.velocity.length()
					break
				if z < -100.0:
					break
			took[how] = t
			var tag := "%s, %s: %.1f s, touches at %.1f m/s" % [n, how, t, hit]
			match how:
				"today":
					pass
				"home":
					_check(caught and hit >= 0.0 and hit <= 4.0 and t <= took.today + 6.0 or top <= 4.0, tag + " (%.1f s without)" % took.today)
				_:
					_check(not caught and least > top * 0.8 and (hit < 0.0) == (how == "past"), tag + ", never slower than %.1f of %.1f" % [least, top])
	DockCatch.bench = null


## W held into a base: the own one stops the ship and hurts nobody, however fast it came;
## an enemy's, a friend's ship and a crash at cruise speed hurt as ever.
func _home_touch() -> void:
	const DT := 1.0 / 60.0
	for n: String in ["Mosquito", "Dart", "Gleaner", "Ranger", "Vanguard"]:
		for yaw: float in [0.0, 70.0, 180.0]:
			for boost: bool in [false, true]:
				var two := await _at_base(n)
				var s: Node = two[0]
				var b: Node = two[1]
				b.team = s.team
				_occupy(s, "helm")
				s.manned_seats = PackedStringArray(["helm"])
				s.helm_manned = true
				s.target_id = 0
				var way := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(yaw))
				s.global_transform = Transform3D(Basis.looking_at(way), b.global_position - way * (b.radius + s.radius + 60.0))
				s.velocity = way * Defs.PILOT_SPEED_FRAC * s.fwd_accel / Defs.DAMPING * (1.6 if boost else 1.0)
				var sat: Vector3 = b.global_position
				var hp := [s.hp.duplicate(), b.hp.duplicate()]
				var seen := [0, INF]   # steps against it, nearest any two parts came
				var fly := func(move: Vector3, steps: int, fast: bool) -> void:
					for k in steps:
						s.inputs["helm"] = {"pilot": 1, "lock": false, "heading": way, "move": move, "boost": fast}
						Supply.charge(s, 1.0)
						s.assign_control()
						s.simulate(DT, arena)
						ShipSystems._collide_pair(s, b, arena)
						var gap: float = _parts_gap(s, b)
						if gap <= s.CELL * 1.05:
							seen[0] += 1
							seen[1] = minf(seen[1], gap)
				fly.call(Vector3.FORWARD, 900, boost)
				var tag := "%s into its own Outpost from %d degrees%s" % [n, roundi(yaw), " with SHIFT" if boost else ""]
				var stood: float = (s.global_position - b.global_position).dot(way)
				_check(seen[0] > 0, "%s: it touches it (%d steps)" % [tag, seen[0]])
				_check(s.hp == hp[0] and b.hp == hp[1], "%s: nobody is hurt" % tag)
				_check(seen[1] > s.CELL * 0.5 and (stood < 0.0 or stood > b.radius), "%s: not through its wall (%.2f m between the parts, ends %.0f m %s)" % [tag, seen[1], absf(stood), "before its middle" if stood < 0.0 else "past it, it slid off its side"])
				_check(b.global_position == sat and b.velocity == Vector3.ZERO, "%s: the base stays put" % tag)
				if stood > 0.0:
					continue
				fly.call(Vector3.BACK, 1500, false)
				_check((s.global_position - b.global_position).dot(way) < stood - 25.0, "%s: it backs away again" % tag)
	for how: String in ["enemy base", "friend's ship", "cruise"]:
		var two := (await _pair("Dart", "Ranger", 400.0)) if how == "friend's ship" else (await _at_base("Dart"))
		var s: Node = two[0]
		var b: Node = two[1]
		if how != "enemy base":
			b.team = s.team
		var was: PackedFloat32Array = s.hp.duplicate()
		s.global_basis = Basis.looking_at(Vector3.FORWARD)
		s.velocity = Vector3.FORWARD * (22.0 if how != "cruise" else 300.0)
		if how == "cruise":
			s.cruise_state = 2
		for k in 4000:
			s.global_position = b.global_position + Vector3(0, 0, b.radius + s.radius + 2.0 - 0.05 * k)
			ShipSystems._collide_pair(s, b, arena)
			if s.hp != was or not s.alive:
				break
		_check(s.hp != was or not s.alive, "a Dart into %s is still hurt" % {"enemy base": "an enemy Outpost", "cruise": "its own Outpost at cruise speed"}.get(how, "a friend's ship"))


func _at_base(n: String) -> Array:
	await _clear()
	var s := _spawn(0, n, Vector3(0, 400, 0), 0.0)
	var b := _spawn_design(1, "Outpost", load("res://scripts/galaxy/outpost.gd").design(), Vector3(0, 400, -400), 0.0)
	await _frames(3)
	return [s, b]


## The least distance between a part of a and a part of b.
func _parts_gap(a: Node, b: Node) -> float:
	var least := INF
	var inv: Transform3D = a.global_transform.affine_inverse() * b.global_transform
	for j in b.cells.size():
		if b.hp[j] <= 0.0:
			continue
		var p: Vector3 = inv * b.cell_pos(j)
		if p.length() > a.radius + a.CELL * 2.0:
			continue
		for k in a.cells.size():
			if a.hp[k] > 0.0:
				least = minf(least, p.distance_to(a.cell_pos(k)))
	return least


## Without a lock a held key moves the ship that way and no other (QA, 29 Dec: with W
## it slid 15 to 28 degrees beside its nose, and D alone drove it ahead at full speed).
func _nose_way() -> void:
	const DT := 0.05
	for who: String in ["Dart", "Ranger", "Vanguard"]:
		var s: Node = (await _pair(who, "Ranger", 3000.0))[0]
		_occupy(s, "helm")
		s.manned_seats = PackedStringArray(["helm"])
		s.helm_manned = true
		var aim := Vector3(0.6, 0.1, -0.7).normalized()
		for leg: Array in [["W", Vector3.FORWARD, aim], ["W after a turn", Vector3.FORWARD, aim.rotated(Vector3.UP, 1.5)], ["D", Vector3.RIGHT, aim.rotated(Vector3.UP, 1.5)]]:
			for k in 400:
				s.inputs["helm"] = {"pilot": 1, "heading": leg[2], "move": leg[1]}
				Supply.charge(s, 1.0)
				s.assign_control()
				s.simulate(DT, arena)
			var off: float = rad_to_deg(s.velocity.angle_to(s.global_basis * leg[1]))
			print("[nose way] %s, %s held: %.1f m/s, %.1f degrees beside it" % [who, leg[0], s.velocity.length(), off])
			_check(s.velocity.length() > 1.0 and off < 2.0, "%s with %s held flies %.0f degrees beside the way the key says" % [who, leg[0], off])


func _pilot_scatter() -> void:
	var share := {}
	var added := {}   # ship -> scatter its size adds
	for who in ["Vanguard", "Citadel", "Mallet", "Ranger"]:
		for gap in [75.0, 150.0]:
			var pr := await _pair(who, "Ranger", gap)
			var a: Node = pr[0]
			var b: Node = pr[1]
			a.look_at(b.global_position)
			a.force_update_transform()
			var shots := 0
			var hits := 0
			var worst := 0.0
			var wide: float = a.pilot_scatter()
			added[who] = a.helm_scatter()
			arena._projectiles.clear()
			var lines := []
			for round_ in 4:
				for i in a.types.size():
					var def: Dictionary = Defs.MODULES[a.types[i]]
					if a.seat_of[i] != "helm" or not def.has("weapon") or Defs.WEAPONS[def.weapon].has("kind") or Defs.WEAPONS[def.weapon].type == Defs.Dmg.ROCKET:
						continue
					var line: Vector3 = (b.global_position - a.global_transform * a.cell_pos(i)).normalized()
					lines.append(line)
					for k in 160:
						a._queued.append([0.0, i, line, a.helm_scatter(), false, false])
				await _frames(1)
				for id in arena._projectiles:
					var p: Dictionary = arena._projectiles[id]
					var go: Vector3 = (p.vel - a.velocity).normalized()
					if p.owner != a.ship_id:
						continue
					shots += 1
					worst = maxf(worst, lines.map(func(l): return go.angle_to(l)).min() - 0.0005)
					if b.raycast_module(p.pos - go * 3.0, p.pos + go * gap * 1.6) >= 0:
						hits += 1
				arena._projectiles.clear()
			share["%s %d" % [who, gap]] = 100.0 * hits / maxi(shots, 1)
			_check(shots > 50 and worst <= wide, "%s, %d m: %d%% of %d pilot bolts hit a still Ranger, all within %.1f degrees (ring %.1f)" % [who, gap, share["%s %d" % [who, gap]], shots, rad_to_deg(worst), rad_to_deg(wide)])
	_check(preload("res://scripts/combat/pilot_hud.gd").stick_ink(0.0, true) == 0.0 and preload("res://scripts/combat/pilot_hud.gd").stick_ink(0.0, false) > 0.0 and preload("res://scripts/combat/pilot_hud.gd").stick_ink(0.5, true) > 0.6,
		"with a lock the steering ring shows only while the mouse pulls")
	_check(minf(share["Vanguard 75"], share["Citadel 75"]) > 60.0, "a frigate's pilot hits a still ship close by")
	# 1280 bolts each leave about 1.4 % of chance; big and small are pooled too.
	var big: float = (share["Vanguard 150"] + share["Citadel 150"]) / 2.0
	var small: float = (share["Mallet 150"] + share["Ranger 150"]) / 2.0
	_check(big < small - 5.0 and added["Vanguard"] > 1.1 * added["Ranger"] and added["Vanguard"] <= Defs.HELM_SPREAD_MAX,
		"a big ship still wants gunners farther out (%d%% against %d%% at 150 m; its size adds %.1f and %.1f degrees)" % [big, small, rad_to_deg(added["Vanguard"]), rad_to_deg(added["Ranger"])])


## The lead ring's line: from the bracket's edge to the ring, none when near.
func _lead_tie() -> void:
	var box := Rect2(100, 100, 80, 60)
	var far := LeadRing.tie(Vector2(400, 130), box)
	_check(LeadRing.tie(Vector2(140, 130), box).is_empty() and LeadRing.tie(Vector2(195, 130), box).is_empty() and far.size() == 2
		and far[0].is_equal_approx(Vector2(180, 130)) and far[1].is_equal_approx(Vector2(390, 130)),
		"a lead ring far from its target is tied to it: %s" % [far])


func _find(s: Node, type: String) -> int:
	return s.types.find(type)


## The pilot's line for the first broken system (vision, 28 Dec): once per fight,
## only for what counts, right in its words, and SPACE never bright while the jump
## is refused.
func _first_break() -> void:
	var pr: Array = await _pair("Vanguard", "Vanguard", 400.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	var fb := FirstBreak.new()
	var t := [100.0]   # a closure changes what is in it, not a plain number
	var all := func(fam: String) -> Array: return range(a.types.size()).filter(func(i): return FirstBreak.key_of(a, i) == fam and not a.ghost[i])
	var brk := func(i: int): a.hp[i] = 0.0
	var mend := func():
		for i in a.types.size():
			if not a.ghost[i]:
				a.hp[i] = a.max_hp[i]
	# What does not count, in a fight and with every one of them gone.
	fb.step(a, true, t[0])
	for i in a.types.size():
		if Defs.family(a.types[i]) in ["armor", "hull", "wedge", "nose", "hatch", "corridor", "cargo", "storage_l", "storage", "pd"] or a.types[i].begins_with("storage"):
			brk.call(i)
	var loud := 0
	for k in 40:
		t[0] += 0.05
		loud += int(not fb.step(a, true, t[0]).is_empty())
	_check(loud == 0 and not fb.key_bright(a, arena, t[0]), "first break: hull, armour, storage and point defence say nothing")
	mend.call()
	# No fight, no line: a rock or a dock.
	fb = FirstBreak.new()
	fb.step(a, false, t[0])
	brk.call(all.call("shield")[0])
	for k in 60:
		t[0] += 0.05
		loud += int(not fb.step(a, false, t[0]).is_empty())
	_check(loud == 0, "first break: nothing outside a fight")
	mend.call()
	# One thruster, then three systems of one blow, then more later: one line.
	fb = FirstBreak.new()
	fb.step(a, true, t[0])
	var th: Array = all.call("thruster")
	var said: Array = []
	var turned: Array = []
	var went := func(secs: float, fight: bool):
		for k in roundi(secs / 0.05):
			t[0] += 0.05
			var r: Dictionary = fb.step(a, fight, t[0])
			if r.has("say"):
				said.append(r)
			if r.has("turn"):
				turned.append(r.turn[1])
	brk.call(th[0])
	went.call(0.3, true)
	_check(said.size() == 1 and said[0].say == "THRUSTER BROKEN, 1 of %d" % th.size() and TopPlates.rank_of(said[0].say) == TopPlates.LOSS, "first break: one thruster within 0.3 s, and how many (%s)" % [said])
	_check(fb.key_bright(a, arena, t[0]), "first break: SPACE is bright with it")
	b.tractor_on = "ship:%d" % a.ship_id
	_check(not fb.key_bright(a, arena, t[0]), "first break: not bright while a tractor holds the ship")
	b.tractor_on = ""
	var drives: Array = range(a.types.size()).filter(func(i): return int(Defs.MODULES[a.types[i]].get("jump", 0)) > 0)
	for i in drives:
		brk.call(i)
	_check(not drives.is_empty() and not fb.key_bright(a, arena, t[0]), "first break: not bright without a jump drive")
	mend.call()
	brk.call(th[0])
	a.jump_charge = 0.5
	_check(not fb.key_bright(a, arena, t[0]), "first break: not bright while a jump charges")
	a.jump_charge = 0.0
	for i in all.call("shield") + all.call("control"):
		brk.call(i)
	went.call(0.2, true)
	_check(said.size() == 1 and turned == ["SHIELDS AND CONTROL BROKEN · 1 MORE"], "first break: more within a second joins the line, gravest first (%s)" % [turned])
	for i in all.call("medbay"):
		brk.call(i)
	var three: String = FirstBreak.words(a, ["medbay", "thruster", "shield", "control"])
	_check(three == "SHIELDS AND CONTROL BROKEN · 2 MORE", "first break: two kinds named, the rest counted (%s)" % three)
	for i in all.call("medbay"):
		a.hp[i] = a.max_hp[i]
	went.call(4.0, true)
	_check(not fb.key_bright(a, arena, t[0]), "first break: SPACE is plain again after 4 s")
	for i in all.call("reactor") + all.call("medbay"):
		brk.call(i)
	went.call(20.0, true)
	_check(said.size() == 1 and turned.size() == 1, "first break: once per fight, whatever breaks later (%d lines)" % said.size())
	# The next fight has its own.
	mend.call()
	went.call(FirstBreak.CALM + 1.0, false)
	for i in all.call("gun:helm").slice(0, 1):
		brk.call(i)
	went.call(0.5, true)
	_check(said.size() == 2 and said[1].say == "PILOT GUN BROKEN, 1 of 2", "first break: a new fight says it again (%s)" % [said.slice(1).map(func(r): return r.say)])
	# Whatever breaks first and whatever goes with it, the line names something that
	# counts, and a thing that does not count never uses it up.
	var counts := ["REACTOR", "SHIELD", "CONTROL", "O2", "JUMP DRIVE", "MEDBAY", "GUN", "THRUSTER", Clarity.brain_word(a)]
	var bad: Array = []
	for i in a.types.size():
		if a.ghost[i]:
			continue
		mend.call()
		var one := FirstBreak.new()
		one.step(a, true, 0.0)
		brk.call(i)
		var first: Dictionary = {}
		for k in range(1, 30):
			var r: Dictionary = one.step(a, true, k * 0.05)
			first = r if first.is_empty() else first
		var key1 := FirstBreak.key_of(a, i)
		if key1 == "":
			brk.call(th[0])   # later in the same fight
			for k in range(40, 50):
				var r: Dictionary = one.step(a, true, k * 0.05)
				first = r if first.is_empty() else first
			if not str(first.get("say", "")).begins_with("THRUSTER"):
				bad.append([a.types[i], first])
		elif not key1 in FirstBreak.OWN_LINE and not counts.any(func(w): return w in str(first.get("say", ""))):
			bad.append([a.types[i], first])
	_check(bad.is_empty(), "first break: the one line always names a thing that counts %s" % [bad.slice(0, 4)])
	# Every single part of every kind: named, and never as storage or a raw word.
	mend.call()
	var odd: Array = []
	for i in a.types.size():
		var key := FirstBreak.key_of(a, i)
		if key == "" or a.ghost[i]:
			continue
		brk.call(i)
		var w := FirstBreak.words(a, [key])
		if w == "" and not key in FirstBreak.OWN_LINE or w != w.replace("1 of", "1 OF").to_upper().replace("1 OF", "1 of") or "_" in w or w != "" and not FirstBreak.is_line(w):
			odd.append([a.types[i], w])
		a.hp[i] = a.max_hp[i]
	_check(odd.is_empty(), "first break: every part that counts has its words %s" % [odd])
	_check(not FirstBreak.is_line("SHIP LOST: Ranger") and not FirstBreak.is_line("LOCK LOST: too far"), "first break: other LOST lines keep their place")


func _check(ok: bool, what: String) -> void:
	if not ok:
		fails.append(what)
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _p(weapon: String, owner: Node, seat := "gun1") -> Dictionary:
	return {"weapon": weapon, "owner": owner.ship_id, "team": owner.team, "seat": seat}


## Every gun has a look of its own in flight and at the hit (vision, 23 Dec):
## none may quietly pass as a laser.
func _looks_guard() -> void:
	for w: String in Defs.WEAPONS:
		var owed: bool = w in ShotLook.LOOK_OWED
		_check(ShotLook.borrowed(w) == owed, "%s: %s" % [w, "still owed a look" if owed else "has its own look in flight"])
		if not owed and not Defs.WEAPONS[w].has("kind") and not "laser" in w:
			_check(ArtFx.weapon_class(w)[0] != "laser", w + ": does not hit like a laser")
	# The DISRUPT sheet says the game's own seconds, and hides with its parts.
	var c := GlanceSheet.course_by_id("disrupt")
	var says: Array = c.sheet.cards.map(func(k): return str(k[1]))
	for k in [[0, Defs.ION_TIME], [1, Defs.EMP_TIME], [2, Defs.STUN_TIME]]:
		_check(says[k[0]].contains(" %d s" % int(k[1])), "DISRUPT sheet, card %d: %d s" % [k[0] + 1, int(k[1])])
	_check(str(c.sheet.cards[0][3]).contains(" %d layers" % int(Defs.MODULES.shield_l.shield_hp / Defs.SHIELD_LAYER)) and says[0].contains(" %d shots" % int(Defs.WEAPONS.ion.burst)), "DISRUPT sheet, card 1: layers and shots")
	_check(says[0].contains("holds out for %d s" % int(Defs.ION_REST)), "DISRUPT sheet, card 1: how long a part holds out")
	_check(c.needs.size() == c.sheet.cards.size() and GlanceSheet.listed(c) == c.needs.any(GlanceSheet.buildable), "DISRUPT sheet is listed only with its parts")
	_check(GlanceSheet.shown_parts(c, func(t): return t in ["emp", "ion"]) == ["ion", "emp"], "DISRUPT sheet shows only the cards of parts you can build")
	var hc: Array = GlanceSheet.course_by_id("hacker").sheet.cards.map(func(k): return str(k[1]))
	for k in [[1, " %d s when" % int(Defs.HACK_ON_TIME)], [1, " %d s more" % int(Defs.HACK_ON_TIME)], [1, " %d s apart" % int(Defs.HACK_EVERY)], [1, " %d times" % Defs.HACK_ROUNDS],
			[3, " %d s:" % int(Defs.HACK_TIME)]]:
		_check(hc[k[0]].contains(k[1]), "HACKER sheet, card %d:%s" % [k[0] + 1, k[1]])
	_check(str(GlanceSheet.course_by_id("hacker").sheet.foot).contains(" %d s " % int(Defs.HACK_ON_TIME)), "HACKER sheet, the line at its foot")
	# The FIELD POST sheet: the kit's price, its seconds and metres, and that it hides with the posts.
	var pc := GlanceSheet.course_by_id("post")
	var ps: Array = pc.sheet.cards.map(func(k): return str(k[1]))
	var kit := FieldPost.cost_of(FieldPost.KIT_VALUE)
	for k in [[0, " %d Ferrite" % int(kit.ferrite)], [0, " %d Volatiles" % int(kit.volatiles)],
			[1, "%s for each team" % ["", "One", "Two", "Three"][FieldPost.MAX_POSTS]],
			[2, " for %d s, then" % int(preload("res://scripts/economy/econ_hud.gd").KIT_HOLD)], [2, " %d m for %d s." % [int(FieldPost.UNFOLD_RANGE), int(FieldPost.UNFOLD_TIME)]],
			[5, "stay %d s." % int(Defs.CAPTURE_HOLD)]]:
		_check(ps[k[0]].contains(k[1]), "FIELD POST sheet, card %d:%s" % [k[0] + 1, k[1]])
	var post = arena.ships[arena.spawn_design(1, FieldPost.NAME, Vector3(0, 90000, 0), 0.0, 0, FieldPost.design())]
	post.wreck = 1.0
	var alone: float = post.max_hp[Hulk.brain(post)] * Hulk.WORKS / (Defs.REPAIR_RATE * Hulk.MEND_OTHERS * FieldPost.mend_worth(post, Hulk.brain(post)))
	_check(ps[5].contains("alone two minutes") and absf(alone - 120.0) < 8.0, "FIELD POST sheet: rebuilding a silent post's reactor alone takes two minutes (%d s)" % int(alone))
	arena.ships.erase(post.ship_id)
	post.queue_free()
	var earn := GlanceSheet.done_words(GlanceSheet.course_by_id("mining"))
	var had: bool = FieldPost.switched_on()
	for on in [true, false]:
		Net.settings["field_posts"] = on
		_check(GlanceSheet.listed(pc) == on and GlanceSheet.when_built(earn).contains("FIELD POST") == on, "field posts %s: the sheet and MINING's line about it %s" % [["off", "on"][int(on)], ["hide", "show"][int(on)]])
	Net.settings["field_posts"] = had
	had = Fabricator.on()
	for on in [true, false]:
		Net.settings["fabricator"] = on
		_check(GlanceSheet.listed(GlanceSheet.course_by_id("fabricator")) == on, "fabricator %s: its sheet %s" % [["off", "on"][int(on)], ["hides", "shows"][int(on)]])
	Net.settings["fabricator"] = had
	# MINING AND TRADE says what a team earns at home, while it does.
	var trade: Dictionary = GlanceSheet.course_by_id("mining").sheet
	var pays := func(): return GlanceSheet.cards_of(trade).filter(func(k): return k[0] == "MONEY AT HOME").map(func(k): return str(k[1]))
	had = HomeMarket.switched_on()
	Net.settings["passive_money"] = true
	_check(pays.call().size() == 1 and pays.call()[0].contains(" %d a minute, and %d more " % [int(HomeMarket.TEAM_PER_MIN), int(HomeMarket.HOME_PER_MIN)]), "MINING AND TRADE says what a home earns: %d and %d" % [int(HomeMarket.TEAM_PER_MIN), int(HomeMarket.HOME_PER_MIN)])
	Net.settings["passive_money"] = false
	_check(pays.call().is_empty(), "the card MONEY AT HOME hides without team income")
	Net.settings["passive_money"] = had
	var tc := GlanceSheet.course_by_id("thresher")
	_check(str(tc.sheet.cards[3][1]).contains(" for %d s " % int(Grinder.CUT)), "THRESHER sheet: how long cutting the line takes")
	_check(tc.get("needs", []) == ["grinder"] and GlanceSheet.listed(tc) == GlanceSheet.buildable("grinder"), "THRESHER sheet is listed only with the grinder")
	var bc := GlanceSheet.course_by_id("bombs")
	# FIRST MATCH was in no list: "whole" asked it for parts it does not need (29 Dec).
	var gone: Array = GlanceSheet.courses().filter(func(o): return not o.has("needs") and not GlanceSheet.listed(o)).map(func(o): return o.title)
	_check(gone.is_empty(), "every lesson that needs no part is in the list, missing: %s" % [gone])
	_check(GlanceSheet.listed(bc) == bc.needs.all(GlanceSheet.buildable), "BOMBS is listed only once its three parts are")
	_check(says[2].contains(" %d s " % int(Defs.EMP_TIME)), "DISRUPT sheet, card 3 stands alone: %d s off" % int(Defs.EMP_TIME))
	# The BEAMS sheet and the Halberd's card say what the guns do.
	c = GlanceSheet.course_by_id("beams")
	var hot := str(c.sheet.cards[4][1])
	for p in [1, 2]:
		_check(hot.contains("%d%s for %d s" % [roundi(BeamArray.dps(2, p)), " damage a second" if p == 1 else "", roundi(BeamArray.secs(2, p))]), "BEAMS sheet: 2 emitters, prisms: %d" % p)
	var cut := "at most %d %% of a room" % roundi(Defs.HALBERD_CUT * 100.0)
	_check(str(c.sheet.cards[0][1]).contains(cut) and str(load("res://scripts/builder/ship_builder.gd").PART_HELP.halberd).contains(cut), "sheet and builder card: a Halberd stroke takes " + cut)
	# DRONE BAYS: the watch drone's numbers can change, its cards have to follow.
	c = GlanceSheet.course_by_id("bays")
	var hits := " %d hits" % ceili(float(BayDrones.HP.watch) / Defs.PISTOL_DAMAGE)
	_check(str(c.sheet.cards[3][1]).contains(" %d s to take aim" % roundi(BayDrones.AIM)) and str(c.sheet.cards[4][1]).contains(hits), "DRONE BAYS sheet: %.1f s of aim,%s" % [BayDrones.AIM, hits])
	# The lessons' own ships: a wall ran through a drone bay where two parts lay on one cell.
	for f in DirAccess.get_files_at("res://scripts/tutorial"):
		if not f.trim_suffix(".remap").ends_with(".gd"):
			continue
		var all: Dictionary = load("res://scripts/tutorial/" + f.trim_suffix(".remap")).get_script_constant_map()
		for k in all:
			if all[k] is Dictionary and all[k].has("layers"):
				var bad: Array = DesignLib.check(DesignLib.normalize(all[k])).issues.filter(func(q): return q.kind == "overlap")
				_check(bad.is_empty(), "lesson ship %s (%s): no two parts in one cell" % [all[k].name, f])
	_check(DesignLib.check(DesignLib.normalize(load("res://scripts/tutorial/drill_bombs.gd").boat("h ", "Corvette"))).issues.all(func(q): return q.kind != "overlap"), "the lessons' corvette: no two parts in one cell")
	_check(DesignLib.check(DesignLib.normalize(load("res://scripts/tutorial/drill_mines.gd").bare("Corvette"))).issues.all(func(q): return q.kind != "overlap"), "the mine lesson's corvette: no two parts in one cell")
	# Nothing on a sheet or at a lesson's end names a part or a lesson that waits.
	_check(GlanceSheet.when_built("A.[?laser B.]") == "A. B." and GlanceSheet.when_built("A.[?ion B.]") == ("A. B." if GlanceSheet.buildable("ion") else "A."), "a sheet's line about a part waits for the part")
	var base_line: String = GlanceSheet.when_built(GlanceSheet.course_by_id("match").sheet.cards[0][1])
	_check(base_line.contains("Lookout") == Roof.switched_on(), "THE MATCH's sheet tells of the Lookout only while the yard sells it")
	var tutor_hud := preload("res://scripts/tutorial/tutor_hud.gd")
	var raw := []   # a key's name in a lesson's text that no key answers to
	for f in DirAccess.get_files_at("res://scripts/tutorial"):
		if f.ends_with(".gd"):
			for m in RegEx.create_from_string("\\{([A-Z_ ]{2,})\\}").search_all(FileAccess.get_file_as_string("res://scripts/tutorial/" + f)):
				var k := m.get_string(1)
				if k == "SLIDE" and f in ["glance_sheet.gd", "tutorial.gd"]:
					continue   # the sheets write the two keys in themselves
				if not tutor_hud.CAPS.has(k) and tutor_hud.cap_text(k) == k:
					raw.append("%s in %s" % [k, f])
	_check(raw.is_empty(), "every key named in a lesson is shown as a key: %s" % [raw])
	var pulls: Array = Array(DirAccess.get_files_at("res://scripts/tutorial")).filter(func(f): return f.ends_with(".gd") and RegEx.create_from_string("(?i)drag the \\{MOUSE|you drag").search(FileAccess.get_file_as_string("res://scripts/tutorial/" + f)) != null)
	_check(pulls.is_empty(), "no lesson says drag: a left drag fires, the mouse is moved: %s" % [pulls])
	for les in GlanceSheet.courses():
		var next := GlanceSheet.done_words(les).get_slice("Next: ", 1).trim_suffix(".")
		_check(GlanceSheet.courses().all(func(o): return o.title != next or GlanceSheet.listed(o)), "%s names a lesson that is on the list as the next one" % les.title)
	# The ball of a charge is drawn as big as what it hurts, never bigger or smaller.
	var reach: float = Defs.CHARGE_RADIUS * Unit.CELL
	TouchFx.blast(arena, Vector3(9000, 0, 0), reach)
	var ball: Node3D = arena._fx_root.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n.mesh == TouchFx._sphere).back()
	await get_tree().create_timer(TouchFx.BALL_GROW * 2.0).timeout
	_check(ball.mesh.radius * ball.scale.x > reach * 0.98 and ball.mesh.radius * ball.scale.x < reach * 1.02, "a charge's ball stands at its reach (%.1f of %.1f m)" % [ball.scale.x, reach])


func _run() -> void:
	if "--only-runner" in OS.get_cmdline_user_args():
		await _runner_drive()
		return
	if "--only-rest" in OS.get_cmdline_user_args():
		await _tractor_rest()
		return
	await _looks_guard()
	# --- Ion on hull: part switched off, comes back.
	var pr := await _pair("Ionizer", "Ranger")
	var a = pr[0]
	var b = pr[1]
	var gun: int = _find(b, "cannon")
	ShipSystems.on_hull_hit(arena, _p("ion", a), b, gun)
	_check(not b.is_online(gun), "ion switches a hit part off")
	await _frames(int(Defs.ION_TIME * 60) + 10)
	_check(b.is_online(gun), "ion wears off after %d s" % Defs.ION_TIME)
	# Then it holds out: nobody is kept waiting (vision 24 Dec). Storms go on as before.
	ShipSystems.on_hull_hit(arena, _p("ion", a), b, gun)
	ShipSystems.on_hull_hit(arena, _p("emp", a), b, gun)
	var held_word: String = ShipSystems.off_words(b, [gun])
	_check(b.is_online(gun) and held_word.ends_with("HOLDS OUT %d s" % ShipSystems.holds_out(b, gun)) and not BotAim._good(b, gun, "ion"), "a part that was off holds out against the next shot, and says so (%s)" % held_word)
	await _frames(int(Defs.ION_REST * 60))
	ShipSystems.on_hull_hit(arena, _p("ion", a), b, gun)
	ShipSystems.on_hull_hit(arena, _p("ion", a), b, gun)
	_check(not b.is_online(gun) and b.ion_t[gun] <= Defs.ION_TIME, "%d s later a shot switches it off again, two at once no longer than one" % Defs.ION_REST)

	# --- A lost part is a hole on a ship you are not aboard (vision 24 Dec:
	# the see-through plan read as a solid box), and nobody aims at it.
	var gone: int = _find(b, "hull")
	a.target_id = b.ship_id
	a.target_module = gone
	b.set_view_mine(false)
	_check(b._meshes[gone].visible, "a part that is there is shown")
	b.set_cutaway(true)
	b._destroy_part(gone)
	_check(b.get_meta("hole_edge").layers == Clarity.LAYER_OUTSIDE, "a hole torn while you walk in the ship is not drawn over its rooms")
	_check(not b._meshes[gone].visible, "a lost part of a foreign ship leaves a hole, not a box")
	_check(a.target_module == -1, "guns stop aiming at a part once it is lost")
	b.set_cutaway(true)
	b.set_cutaway(false)
	await get_tree().process_frame
	await get_tree().process_frame
	var torn: HoleEdge = b.get_meta("hole_edge")
	_check(torn.count > 0 and not HullDamage.of(b)._holes.is_empty(), "the walls round a hole are torn and sooted")
	_check(not b._meshes[gone].visible, "the hole stays when the hull is opened and closed")
	b.set_view_mine(true)
	_check(not b._meshes[gone].visible and b._plans[gone].visible, "aboard, only the edges of the lost part show where to rebuild")
	b.lost_at[gone] = Defs.game_time() - b.LOST_MARK - 0.1
	b._show_plan(gone)
	_check(not b._plans[gone].visible, "after %d s the hole speaks for itself" % int(b.LOST_MARK))
	Clarity.informed = true
	b._show_plan(gone)
	_check(b._plans[gone].visible, "Tab shows again where it was")
	Clarity.informed = false
	ArtFx._note_blast(b, ArtFx.chain_time(b.types.size()), Vector3(4, 0, 0))
	var blast := ArtFx.blast_of(b.ship_id)
	_check(is_equal_approx(ArtFx.burn_secs(blast), ArtFx.chain_time(b.types.size())) and ArtFx.blast_place(blast).distance_to(b.global_position) < 0.5, "a ship that blows up can be looked at until its blast")
	ArtFx._blasts.erase(b.ship_id)
	_check(ArtFx.blast_of(b.ship_id).is_empty(), "and no longer")
	b.set_view_mine(false)
	_check(not b._plans[gone].visible, "off that ship again, the edges are gone")
	b.set_view_mine(true)
	b.set_module_hp(gone, b.max_hp[gone])
	_check(b._meshes[gone].visible and not b._plans[gone].visible, "a rebuilt part is there again, without the edges")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(torn.count == 0 and HullDamage.of(b)._holes.is_empty(), "its neighbours are whole and clean again")
	b.set_view_mine(false)

	# --- Ion on shield: layer stripped (by normal damage) and the arc stalls.
	pr = await _pair("Ionizer", "Redoubt")
	a = pr[0]
	b = pr[1]
	var arc := 0
	b.damage_shield(Defs.WEAPONS.ion.damage * Defs.WEAPONS.ion.dmg_vs_shield, arc)
	ShipSystems.on_shield_hit(arena, _p("ion", a), b, arc)
	var after: float = b.shield_arc_hp[arc]
	await _frames(60 * 3)
	_check(b.shield_arc_hp[arc] <= after + 0.01, "ion stalls the arc's regen (%.0f -> %.0f)" % [after, b.shield_arc_hp[arc]])

	# --- EMP on shield: generator off, arc empty.
	ShipSystems.on_shield_hit(arena, _p("emp", a), b, arc)
	await _frames(2)
	_check(not b.is_online(b.shield_mods[arc]) and b.shield_arc_hp[arc] <= 0.0, "EMP on a shield switches its generator off")
	# --- EMP on hull: neighbours off, banks drained.
	var fuel: float = b.fuel
	var r: int = _find(b, "reactor")
	ShipSystems.on_hull_hit(arena, _p("emp", a), b, r)
	var off := 0
	for i in b.types.size():
		if b.ion_t[i] > 0.0:
			off += 1
	_check(off >= 3 and b.fuel < fuel, "EMP on hull switches %d parts off and drains banks" % off)
	# What the HUD says of it, on every peer: seconds, cause, the word after the hit.
	await _frames(2)
	var secs0 := ShipSystems.off_secs(b, r)
	b.ion_t.fill(0.0)
	b.ion_emp.fill(0)
	b._unpack_ion()   # what a client makes of the synced bytes
	_check(secs0 >= 3 and absi(ShipSystems.off_secs(b, r) - secs0) <= 1 and ShipSystems.off_cause(b, r) == "EMP", "every peer reads OFF %d s and the cause EMP" % secs0)
	var word := ShipSystems.off_words(b, range(b.types.size()))
	_check(word == "SYSTEMS OFF", "the word after an EMP: " + word)
	_check(b.offline_note("helm").begins_with("OFF ") and not "Hull" in b.offline_note("helm"), "the crew's line: " + b.offline_note("helm"))
	# --- Stunner: stations lose control.
	var h := -1
	for i in b.types.size():
		if b.types[i] in Defs.BRAINS:
			h = i
			break
	ShipSystems.on_hull_hit(arena, _p("stunner", a), b, h)
	_check(ShipSystems.stunned(b, "helm"), "stun EMP stuns the pilot")
	await _frames(2)
	var was: float = b.stun.helm
	b.stun = {}
	ShipSystems.unpack_stun(b)   # what a client makes of the synced bytes
	_check(absf(float(b.stun.get("helm", 0.0)) - was) < 0.2, "every peer sees the pilot's stun seconds (%.1f)" % was)
	await _stun_people(a, b, h)

	# --- Bots aim these by purpose (BotAim), never at random.
	pr = await _pair("Ionizer", "Redoubt")
	a = pr[0]
	b = pr[1]
	var fam := func(m: int) -> String: return Defs.family(b.types[m]) if m >= 0 else "none"
	var ask := func(w: String) -> int: return BotAim._choose(a, w, BotAim.effect(w), b, arena)
	_check(fam.call(ask.call("ion")) == "shield" and fam.call(ask.call("emp")) == "shield", "bots: ion and EMP go for a standing shield's generator")
	for k in b.shield_arc_hp.size():
		b.shield_arc_hp[k] = 0.0
		b._arc_delay[k] = 99.0
	await _frames(2)
	var first: int = ask.call("ion")
	_check(fam.call(first) in BotAim.GUNS, "bots: shield down, ion goes for a gun (%s)" % fam.call(first))
	b.ion_t[first] = 5.0
	_check(ask.call("ion") != first, "bots: never at a part that is off already")
	b.set_meta("bot_flee", true)
	_check(fam.call(ask.call("emp")) in BotAim.ENGINES, "bots: a runner's engines first")
	b.set_meta("bot_flee", false)
	_check(fam.call(ask.call("firebomb")) == "reactor", "bots: fire bombs at the reactor")
	_check(fam.call(ask.call("breachbomb")) in BotAim.HELM, "bots: breach bombs at the helm")
	# The stun EMP of a ship that can board waits for the boarding.
	pr = await _pair("Needle", "Ranger")
	a = pr[0]
	b = pr[1]
	a.pod_loaded = false
	_check(BotAim.holds(a, "stunner", b, arena) and not BotAim.holds(a, "emp", b, arena), "bots: stun EMP held until a boarding")
	a.pod_loaded = true
	_check(not BotAim.holds(a, "stunner", b, arena), "bots: stun EMP fired when a pod is ready")
	# Hacking probes: kept while a shield would throw them off, the shield
	# generator first, then the gun that hurts most; the lasers never wait.
	pr = await _pair("Hacker", "Vanguard")
	a = pr[0]
	b = pr[1]
	_check(BotAim.probe_waits(a, b), "bots: no probe thrown at a full shield")
	for k in b.shield_arc_hp.size():
		b.shield_arc_hp[k] = 0.0
		b._arc_delay[k] = 99.0
	await _frames(2)
	_check(not BotAim.probe_waits(a, b), "bots: probe thrown once the shield is down")
	var kinds := {}
	for k in 200:
		var at_part: int = BotAim._choose(a, "probe", "hack", b, arena)
		var kind := "gun" if Defs.family(b.types[at_part]) in BotAim.GUNS else Defs.family(b.types[at_part])
		kinds[kind] = kinds.get(kind, 0) + 1
	_check(kinds.size() >= 5 and int(kinds.get("gun", 0)) > 50 and int(kinds.get("gun", 0)) < 110, "bots: probes go for many things, guns most (%s)" % [kinds])
	# A person steps through them with one key: every kind once, then round again.
	a.target_id = b.ship_id
	a.target_module = -1
	var steps := []
	for _k in 5:
		a.target_module = BotAim.hack_next(a, b)
		steps.append(b.types[a.target_module])
	var many: int = BotAim.hack_choices(a, b).size()
	a.target_module = -1
	_check(many >= 3 and steps[0] in Defs.BRAINS and steps.slice(0, many).size() == many and range(many).all(func(k): return steps.find(steps[k]) == k), "the probe's key steps through the systems, cockpit first (%s)" % [steps])
	var probes := {}
	for i in b.types.size():
		if Defs.family(b.types[i]) == "shield":
			probes[i] = [Vector3i.ZERO, 0.0, 0.0, i, a.ship_id, [i], 0.0, 1]
	b.hacks = probes
	var best_gun: int = BotAim._best_gun(b)
	_check(BotAim._good(b, best_gun, "hack") and range(100).all(func(_i): return not BotAim._choose(a, "probe", "hack", b, arena) in probes), "bots: never at a part with a probe on it")
	var top := 0.0
	for i in b.types.size():
		if Defs.MODULES[b.types[i]].has("weapon") and b.hp[i] > 0.0:
			top = maxf(top, BotBrain.gun_worth(Defs.MODULES[b.types[i]].weapon))
	_check(best_gun >= 0 and is_equal_approx(BotBrain.gun_worth(Defs.MODULES[b.types[best_gun]].weapon), top), "bots: of the guns the one that hurts most (%s)" % b.types[best_gun])
	var ps := ""
	for i in a.types.size():
		if a.types[i].begins_with("probe"):
			a.charges[i] = 0.2
			ps = ControlLinks.gun_seat(a, i, a.control_guns)
		elif i < a.charges.size():
			a.charges[i] = 1.0
	_check(BotAim.seat_ready(a, ps), "bots: a seat's lasers do not wait for its probe")
	_check(Defs.HACK_BOT_CLEAR > float(Defs.WEAPONS.probe2.charge) + Defs.HACK_ON_TIME, "a probe on a bot ship stays long enough to be switched on again")
	# Ramming on purpose, and charges only where no teammate is hurt.
	pr = await _pair("Bomber", "Ranger", 60.0)
	a = pr[0]
	b = pr[1]
	_check(BotRam.wants(a, b) and not BotRam.wants(b, a), "bots: a ship with a ram spike rams, one without does not")
	var run: Dictionary = BotBrain.think(a, "helm", arena)
	_check(run.has("detonate") and run.move.length() > 0.3, "bots: the ram pilot runs at the target")
	a.set_meta("bot_arming", 0.0)
	a.set_meta("bot_detonate", 0)
	var kd := {}
	BotRam._charges(a, b, arena, 0.0, 0.1, kd)
	_check(kd.arming > 0.0 and kd.detonate == 0, "bots: charges are held like a player holds K")
	a.set_meta("bot_arming", Defs.DETONATE_HOLD)
	arena.crew[88] = {"team": a.team, "ship": 0, "seat": "", "walk": a.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	BotRam._charges(a, b, arena, 0.0, 0.1, kd)
	_check(kd.arming == 0.0 and kd.detonate == 0, "bots: never set charges off with a teammate aboard")
	arena.crew.erase(88)
	_check(arena.ticks_at(0.0) == 0 and arena.ticks_at(0.01) == 1 and [2.99, 3.01, 3.51, 4.01, 4.26, 4.9].map(func(t): return arena.ticks_at(t, 5.0)) == [3, 4, 5, 6, 7, 9] and [5.99, 6.01, 7.9].map(func(t): return arena.ticks_at(t, 8.0)) == [6, 7, 12], "the ticks quicken towards the end of the hold, 5 s or 8 s")
	# A boarder at a charge: 2 s of R, no bang, and the blast that was coming is off
	# until the pilot lets K go (vision 23 Dec, QA round 20).
	var ch: Array = range(a.types.size()).filter(func(q): return a.types[q] == "charge" and a.hp[q] > 0.0)
	var one: float = a.hp[ch[0]]
	var hull0 := 0.0
	for v in a.hp:
		hull0 += v
	# K opens every inner door, bolted ones too, and none shuts again by itself
	# (vision 23 Dec); outer hatches keep the air in.
	var bolted := {}
	var all_shut := {}
	for k in a.doors:
		all_shut[k] = Interior.DOOR_CLOSED
		if not Interior.is_hatch(k):
			bolted[k] = true
	a.doors = all_shut
	a.locked_doors = bolted.duplicate()
	var doors := func(state: int) -> int: return a.doors.keys().filter(func(k): return not Interior.is_hatch(k) and a.doors[k] == state).size()
	a.inputs["helm"] = {"arming": 0.0, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	var shut_n: int = doors.call(Interior.DOOR_CLOSED)
	a.inputs["helm"] = {"arming": 0.1, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	a.inputs["helm"] = {"arming": 0.0, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	_check(shut_n == bolted.size() and shut_n > 1 and doors.call(Interior.DOOR_OPEN) == shut_n and a.locked_doors.is_empty()
		and a.doors.keys().all(func(k): return not Interior.is_hatch(k) or a.doors[k] == Interior.DOOR_CLOSED), "holding K opens all %d doors aboard, letting go leaves them open, hatches stay shut" % shut_n)
	a.inputs["helm"] = {"arming": 3.0, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	a.doors = all_shut.duplicate()   # the hardest case for the key below: a bolted door beside the charge
	a.locked_doors = bolted.duplicate()
	_check(a.charge_hold == 3.0 and ch.size() > 1, "the pilot holds K over %d charges" % ch.size())
	# By the key's own way (arena.work), from inside the charge's room: its locked
	# door is within reach too and must not take the job (QA r21).
	var at_ch: Vector3 = Interior.tile_center(Interior.nearest_walkable(a, a.cells[ch[0]]))
	_check(not Interior.nearest_door(a, at_ch, 1.6).is_empty(), "the charge stands beside a door")
	_hold_r(a, at_ch, 1.8, 1 - a.team)
	_check(a.hp[ch[0]] > 0.0, "a charge is not defused before 2 s")
	_hold_r(a, at_ch, 0.3, 1 - a.team)
	var hull1 := 0.0
	for v in a.hp:
		hull1 += v
	_check(a.hp[ch[0]] <= 0.0 and hull0 - hull1 < one + 1.0 and a.charge_hold == 0.0 and a.charges_off == 1, "defused without a bang, blast called off (%.0f lost)" % (hull0 - hull1))
	a.inputs["helm"] = {"arming": 5.0, "detonate": a._det_seen + 1}
	ShipSystems._step_detonate(a, arena)
	_check(a.hp[ch[1]] > 0.0 and a.charge_hold == 0.0, "K still held: nothing blows")
	a.inputs["helm"] = {"arming": 0.0, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	a.inputs["helm"] = {"arming": 1.0, "detonate": a._det_seen}
	ShipSystems._step_detonate(a, arena)
	_check(a.charge_hold == 1.0 and a.hp[ch[1]] > 0.0, "let go and held again: the other charges are still armed")
	# Another pilot sits down, who has set charges off before (QA, 24 Dec: the
	# ship blew up under them): their old count is no press, nor is an empty seat.
	a.inputs.clear()
	ShipSystems._step_detonate(a, arena)
	_check(a.hp[ch[1]] > 0.0, "an empty helm sets nothing off")
	for p in arena.crew.keys():
		if arena.crew[p].ship == a.ship_id and arena.crew[p].seat == "helm":
			arena.crew.erase(p)
	arena.crew[8800] = {"team": a.team, "ship": a.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	a.inputs["helm"] = {"arming": 0.0, "detonate": a._det_seen + 3}
	ShipSystems._step_detonate(a, arena)
	ShipSystems._step_detonate(a, arena)
	_check(a.hp[ch[1]] > 0.0, "a new pilot's old presses set nothing off")
	a.inputs["helm"] = {"arming": Defs.DETONATE_HOLD, "detonate": a._det_seen + 1}
	ShipSystems._step_detonate(a, arena)
	_check(a.hp[ch[1]] <= 0.0, "their own press does")
	arena.crew.erase(8800)
	a.inputs.clear()
	await _armed_charges()
	# The Halberd: never charged at the start; the trigger winds up for 3 s and
	# the ship it points at can read that; the cut goes where it points then.
	pr = await _pair("Halberdier", "Ranger", 200.0)
	a = pr[0]
	b = pr[1]
	var hg: int = a.types.find("halberd")
	_check(a.cooldown[hg] > 5.0, "a Halberd starts a fight empty (%.1f s to go)" % a.cooldown[hg])
	var aim: Vector3 = (b.global_position - a.global_transform * a.cell_pos(hg)).normalized()
	a.look_at(b.global_position)
	for g in ["gun1", "gun2", "gun3", "gun4"]:
		a.set("aim_" + g, aim)
	a.target_id = b.ship_id
	a.cooldown[hg] = 0.0
	a._wind_t = {hg: Defs.HALBERD_WIND}
	var hp_b := 0.0
	for v in b.hp:
		hp_b += v
	ShipSystems._step_wind(a, 1.0, arena)
	var hp_after := 0.0
	for v in b.hp:
		hp_after += v
	_check(a.wind.size() == 6 and is_equal_approx(a.wind[0], 2.0) and int(a.wind[4]) == b.ship_id and hp_after == hp_b, "it winds up for all to see before it cuts: %s" % str(a.wind))
	_check(arena.wind_heard(b.ship_id).get("aimed") == a and arena.wind_heard(a.ship_id).get("own") == a and arena.wind_heard(-7).is_empty(), "the wind-up is heard by the crew it points at and by its own, by nobody else")
	ShipSystems._step_wind(a, 1.9, arena)
	ShipSystems._step_wind(a, 0.2, arena)
	hp_after = 0.0
	for v in b.hp:
		hp_after += v
	_check(a.wind.is_empty() and hp_after < hp_b - 50.0 and a.cooldown[hg] > 6.0, "3 s after the trigger it cuts (%.0f damage)" % (hp_b - hp_after))
	a._wind_t = {hg: 1.0}
	a.hp[hg] = 0.0
	ShipSystems._step_wind(a, 0.1, arena)
	_check(a._wind_t.is_empty() and a.wind.is_empty(), "shoot the gun and the cut never comes")
	# Guns that break nothing: leave alone, stay beside a friend.
	pr = await _pair("Sparrow", "Ranger")
	a = _spawn(0, "Sparrow@laser_lite>ion", Vector3(200, 400, 0))
	for i in a.types.size():
		if a.types[i] == "laser_lite":
			a.hp[i] = 0.0
	await _frames(2)
	b = pr[1]
	_check(BotAim.breaks_nothing(a) and BotAim.has_friend(a, arena) and BotBrain.firepower(a) > 0.0, "bots: an ion ship counts as armed beside a friend")
	pr[0].alive = false
	_check(not BotAim.has_friend(a, arena) and BotBrain._wants_flee(a, b, 200.0, arena), "bots: an ion ship left alone leaves")

	# --- Halberd: sweeps several parts on an unshielded ship.
	pr = await _pair("Halberdier", "Vanguard", 80.0)
	a = pr[0]
	b = pr[1]
	var hp0: float = 0.0
	for v in b.hp:
		hp0 += v
	var y: int = _find(a, "halberd")
	var dir: Vector3 = (b.global_position - a.global_transform * a.cell_pos(y)).normalized()
	for k in b.shield_arc_hp.size():
		b.shield_arc_hp[k] = 0.0
		b._arc_delay[k] = 99.0
	var before := ShipSystems.halberd_plan(a, y, dir, arena)
	var marks: PackedVector3Array = preload("res://scripts/clarity/wind_line.gd").cut_marks(b, before.muzzle, before.a, before.b)
	var fx := ShipSystems._fire_halberd(a, y, dir, Defs.WEAPONS.halberd, arena)
	var bare := 0   # vision: the cut never falls where no mark lay
	for cutp: Vector3 in fx[6]:
		if cutp.is_finite() and not Array(marks).any(func(q): return q.distance_to(b.to_global(cutp)) < 0.5):
			bare += 1
	_check(marks.size() > 3 and bare == 0, "every step of the cut lay under the mark before it (%d marks, %d bare)" % [marks.size(), bare])
	var hit := 0
	var hp1 := 0.0
	for i in b.hp.size():
		hp1 += b.hp[i]
		if b.hp[i] < b.max_hp[i]:
			hit += 1
	_check(hit >= 2, "Halberd sweep hits %d parts (%.0f damage)" % [hit, hp0 - hp1])
	var worst := 0.0   # vision 23 Dec: the strongest single gun, yet no small room dies in one stroke
	for i in b.hp.size():
		worst = maxf(worst, 1.0 - b.hp[i] / b.max_hp[i]) if b.hp[i] > 0.0 else 1.0
	_check(worst <= Defs.HALBERD_CUT + 0.01, "one Halberd stroke takes at most %d%% of a room (%d%%)" % [roundi(100 * Defs.HALBERD_CUT), roundi(100 * worst)])
	var same := true   # the cut drawn on the hull lies on the parts it damaged, and on no other
	for i in b.hp.size():
		same = same and (b.hp[i] < b.max_hp[i]) == (i in fx[8])
	_check(same and fx[7].is_empty(), "the Halberd's cut lies where the blade did its damage")
	# Two layers stop it.
	pr = await _pair("Halberdier", "Redoubt", 80.0)
	a = pr[0]
	b = pr[1]
	dir = (b.global_position - a.global_transform * a.cell_pos(y)).normalized()
	hp0 = 0.0
	for v in b.hp:
		hp0 += v
	fx = ShipSystems._fire_halberd(a, y, dir, Defs.WEAPONS.halberd, arena)
	hp1 = 0.0
	for v in b.hp:
		hp1 += v
	_check(fx[6].is_empty() and not fx[7].is_empty(), "stopped by the shield, it draws its line there and no cut on the hull")
	_check(is_equal_approx(hp0, hp1), "a full shield arc stops the Halberd")
	# The shield covers a part of the stroke: that part stops there, the rest cuts
	# (QA round 21: one point in the middle decided for all 12 m).
	pr = await _pair("Halberdier", "Frame M", 80.0)
	a = pr[0]
	b = pr[1]
	var some := {}
	for deg in range(0, 360, 3):
		b.rotation.y = deg_to_rad(deg)
		b.force_update_transform()
		dir = (b.global_position - a.global_transform * a.cell_pos(y)).normalized()
		some = ShipSystems.halberd_plan(a, y, dir, arena)
		if some.layers == 3:
			break
	_check(some.layers == 3, "a Frame M can be turned so that its shield covers a part of the cut")
	var open_ := {}
	var shut := {}
	for e: Dictionary in some.steps:
		if e.part >= 0:
			(open_ if e.layers < 2 else shut)[e.part] = true
	var full := Array(b.hp)
	fx = ShipSystems._fire_halberd(a, y, dir, Defs.WEAPONS.halberd, arena)
	var fair := true
	for i in b.hp.size():
		fair = fair and (b.hp[i] < full[i]) == open_.has(i)
	_check(fair and not open_.is_empty() and not shut.is_empty(), "only the parts outside the shield are cut (%d cut, %d behind it)" % [open_.size(), shut.size()])

	await _first_break()
	await _pilot_scatter()
	await _keys_own_way()
	await _nose_way()
	await _home_touch()
	await _dock_catch()
	await _lock_free(["Dart", "Ranger", "Vanguard"], [false])
	await _side_never_slower()
	_lead_tie()

	# --- Beam array: burns, heats, chain blows.
	pr = await _pair("Prism", "Vanguard", 70.0)
	a = pr[0]
	b = pr[1]
	var ap: int = _find(a, "aperture")
	_check(ShipSystems.array_power(a, ap) == Vector2i(2, 2), "Prism array has 2 emitters + 2 prisms (%s)" % ShipSystems.array_power(a, ap))
	for k in b.shield_arc_hp.size():
		b.shield_arc_hp[k] = 0.0
		b._arc_delay[k] = 99.0
	a.aim_gun1 = (b.global_position - a.global_transform * a.cell_pos(ap)).normalized()
	a.target_id = b.ship_id
	ShipSystems.fire_special(a, ap, a.aim_gun1, arena)
	hp0 = 0.0
	for v in b.hp:
		hp0 += v
	await _frames(60)
	hp1 = 0.0
	for v in b.hp:
		hp1 += v
	_check(a.array_on and hp0 - hp1 > 50.0 and a.array_heat > 0.0, "beam array burns: %.0f damage in 1 s, heat %.0f" % [hp0 - hp1, a.array_heat])
	var eye: Node = (load("res://scripts/clarity/clarity_fx.gd") as GDScript).new()   # not in the tree: only its rule is asked
	eye.arena = arena
	_check(eye.burns(a, b) and not eye.burns(b, a), "a beam array that burns us fires at us")
	eye.free()
	var met = b.hull_entry(a.global_position, a.array_end + (a.array_end - a.global_position).normalized() * 0.5)
	_check(met != null and met.distance_to(a.array_end) < 1.5, "the array's beam ends on the near side of the hull")
	var em: int = _find(a, "emitter")
	a.array_heat = 20.0
	var dps0 := ShipSystems.array_dps(a, ap)
	a._hurt(_find(a, "prism"), 999.0, arena)
	_check(a.hp[ap] > 0.0 and a.hp[em] > 0.0 and ShipSystems.array_dps(a, ap) < dps0 and ShipSystems.array_dps(a, ap) > 0.0,
		"a cool array only gets weaker when it loses a prism (%.0f to %.0f a second)" % [dps0, ShipSystems.array_dps(a, ap)])
	# Overheated without a human aboard: the bot crew vents it in the end.
	a.array_on = false
	a.array_heat = 100.0
	a.array_locked = true
	for k in 20:
		ShipSystems._step_array(a, 0.5, arena)
	_check(not a.array_locked, "a bot crew cools an overheated array")
	# QA round 20: the bar over your head says what R does at a hot array.
	a.array_heat = 78.0
	var muzzle_at: int = _find(a, "aperture")
	var spot: Vector3 = Interior.tile_center(Interior.nearest_walkable(a, a.cells[muzzle_at])) if muzzle_at >= 0 else Vector3.ZERO
	_check(muzzle_at >= 0 and str(ShipSystems.work_now(a, spot)) == str(["COOLING THE BEAM ARRAY", 0.22]), "cooling the array is called cooling: %s" % str(ShipSystems.work_now(a, spot)))
	a.array_heat = 0.0
	_check(ShipSystems.work_now(a, spot).is_empty(), "a cold array is no job")
	a.array_on = true
	a.array_heat = Defs.ARRAY_HOT + 10.0
	a._hurt(em, 999.0, arena)
	var dead := 0
	for i in a.types.size():
		if Defs.MODULES[a.types[i]].has("array") and a.hp[i] <= 0.0:
			dead += 1
	_check(dead == 5 and not a.array_on, "losing a piece while hot blows the whole array (%d parts)" % dead)

	await _guard_drone()
	await _fighting_drone()

	# --- Tractor: pulls a ship closer.
	pr = await _pair("Tug", "Ranger", 120.0)
	a = pr[0]
	b = pr[1]
	var g: int = _find(a, "tractor")
	b.inputs = {}
	var d0: float = a.global_position.distance_to(b.global_position)
	a.aim_gun1 = (b.global_position - a.global_position).normalized()
	_check(ShipSystems.fire_special(a, g, a.aim_gun1, arena) and a.tractor_on == "ship:%d" % b.ship_id, "tractor grabs the ship it aims at")
	await _frames(60 * 4)
	_check(not a.tractor_push, "a pulling tractor says it pulls")
	var d1: float = a.global_position.distance_to(b.global_position)
	_check(d1 < d0 - 10.0, "tractor pulls: %.0f m -> %.0f m" % [d0, d1])
	# Push.
	_occupy(a, "gun1")
	a.inputs["gun1"] = {"aim": a.aim_gun1, "volley": 0, "tractor": 1.0}
	await _frames(60 * 3)
	var d2: float = a.global_position.distance_to(b.global_position)
	_check(d2 > d1 + 5.0, "tractor pushes with Q: %.0f m -> %.0f m" % [d1, d2])
	# Its arrowheads run the other way then, on every screen and not only the pilot's.
	var told := false
	for sync in a.find_children("*", "MultiplayerSynchronizer", true, false):
		told = told or (sync as MultiplayerSynchronizer).replication_config.has_property(NodePath(".:tractor_push"))
	_check(a.tractor_push and told, "a pushing tractor says so to everybody")

	await _tractor_rest()
	await _runner_drive()

	# --- Grapple hook: bites a tile, holds a runner, lets go when that tile breaks.
	pr = await _pair("HookTest", "Ranger", 90.0)
	a = pr[0]
	b = pr[1]
	b.inputs = {}
	var hk: int = _find(a, "hook")
	_check(hk >= 0, "HookTest has a hook part")
	var bite := -1
	for i in b.types.size():
		if Defs.family(b.types[i]) == "hull" or b.types[i] == "armor":
			bite = i
			break
	if bite < 0:
		bite = 0
	ShipSystems.hook_latch(a, "", b, bite, arena)
	_check(a.hook_on == "ship:%d:%d" % [b.ship_id, bite], "hook bites the tile it hit (%s)" % a.hook_on)
	_check(ShipSystems.held_by(b, arena) == "a hook holds the ship", "a hooked ship counts as held (no emergency jump)")
	var len0: float = a.hook_len
	var away: Vector3 = (b.global_position - a.global_position).normalized()
	for f in 60 * 3:
		b.velocity = b.velocity.lerp(away * 40.0, 0.2)
		await _frames(1)
	var hd: float = (ShipSystems.hook_ends(a, arena)[1] - ShipSystems.hook_ends(a, arena)[0]).length() if a.hook_on != "" else 999.0
	_check(a.hook_on != "" and hd <= len0 * 1.25, "the line holds a runner: %.0f m on a %.0f m line" % [hd, len0])
	b._hurt(bite, 99999.0, arena)
	await _frames(3)
	_check(a.hook_on == "", "breaking the bitten tile frees the runner")

	# --- Charges: the bomber's blast wrecks the parts it touches.
	pr = await _pair("Bomber", "Vanguard", 0.0)
	a = pr[0]
	b = pr[1]
	b.global_position = a.global_position + Vector3(0, 0, -(a.radius * 0.5 + b.radius * 0.5))
	hp0 = 0.0
	for v in b.hp:
		hp0 += v
	_occupy(a, "helm")
	# A pilot who has blown three ships before takes the helm, then leaves it:
	# no press, no blast.
	a.inputs["helm"] = {"detonate": 3}
	await _frames(3)
	a.inputs["helm"] = {}
	await _frames(3)
	_check(a.count_alive("charge") > 0 and a._det_seen == 3, "charges: taking the helm of a ship is no press of K")
	b.global_position = a.global_position + Vector3(0, 0, -(a.radius * 0.5 + b.radius * 0.5))
	a.inputs["helm"] = {"detonate": 4}
	await _frames(3)
	hp1 = 0.0
	for v in b.hp:
		hp1 += v
	_check(hp0 - hp1 > 200.0, "detonating charges hurts the ship alongside (%.0f)" % (hp0 - hp1))
	await _blast_people()

	# --- Ramming: a ram spike into a hull at 25 m/s.
	pr = await _pair("Bomber", "Ranger", 40.0)
	a = pr[0]
	b = pr[1]
	b.inputs = {}
	a.inputs = {}
	var a0: float = 0.0
	for v in a.hp:
		a0 += v
	hp0 = 0.0
	for v in b.hp:
		hp0 += v
	for k in 120:
		a.velocity = (b.global_position - a.global_position).normalized() * 25.0
		await _frames(1)
		var hb := 0.0
		for v in b.hp:
			hb += v
		if hb < hp0:
			break
	var a1: float = 0.0
	for v in a.hp:
		a1 += v
	hp1 = 0.0
	for v in b.hp:
		hp1 += v
	for k in 20:   # still pressed against it: one run, one blow
		a.velocity = (b.global_position - a.global_position).normalized() * 25.0
		await _frames(1)
	var hp2 := 0.0
	for v in b.hp:
		hp2 += v
	_check(hp2 >= hp1 - 1.0, "one ram run, one blow (%.0f, then %.0f)" % [hp0 - hp1, hp1 - hp2])
	_check(hp0 - hp1 > 2.0 * (a0 - a1) and hp0 > hp1, "ram spike deals more than it takes (%.0f vs %.0f)" % [hp0 - hp1, a0 - a1])
	_check(str(b.get_meta("last_harm", "")).begins_with("rammed by ") and str(a.get_meta("last_harm", "")).begins_with("rammed ") and not str(a.get_meta("last_harm", "")).begins_with("rammed by"),
			"the rammed ship reads who rammed it (%s / %s)" % [b.get_meta("last_harm", ""), a.get_meta("last_harm", "")])

	await _ram_rules()
	await _spike_plates()
	await _mine_rules()
	await _saw_rules()
	await _reel_rules()
	await _cloak_rules()
	await _grinder_rules()
	await _warhead_rules()
	await _warhead_way()
	await _probe_on_armour()
	await _nobody_sits()
	await _wreck_lesson()
	await _pod_lesson()
	await _first_match()
	await _lesson_cards()
	await _no_crash()
	await _npc_hands()
	await _hull_number()
	await _tank_hits()
	await _bomber_blast()

	# --- Fire and breach bombs.
	pr = await _pair("Firestarter", "Vanguard")
	a = pr[0]
	b = pr[1]
	var target: int = _find(b, "reactor")
	ShipSystems.on_hull_hit(arena, _p("firebomb", a, "helm"), b, target)
	_check(not b.fires.is_empty(), "fire bomb starts a fire")
	ShipSystems.on_hull_hit(arena, _p("breachbomb", a, "helm"), b, target)
	_check(not b.breaches.is_empty(), "breach bomb tears a breach")
	_check(ShipSystems.shield_min_frac(Defs.WEAPONS.firebomb) > 1.0 == Defs.BOMBS_PIERCE_SHIELDS, "bomb shield rule follows the knob")

	# --- Hacking: the declared part goes dark while pulsed; crew tear the probe off.
	pr = await _pair("Hacker", "Redoubt")
	a = pr[0]
	b = pr[1]
	var sh: int = _find(b, "shield")
	a.target_id = b.ship_id
	a.target_module = sh
	ShipSystems.on_hull_hit(arena, _p("probe", a, "helm"), b, _find(b, "hull"))
	_check(Clarity.thrown_off("probe") and Clarity.thrown_off("probe2") and not Clarity.thrown_off("laser"), "a shield throws probes off, and it says so")
	_check(b.hacks.has(sh) and not b.is_online(sh), "hacking probe switches the declared part off")
	var others_on := true
	for i in b.types.size():
		if b.types[i] == "shield" and i != sh and not b.is_online(i):
			others_on = false
	_check(others_on, "a basic probe takes one part, not the whole system")
	await _frames(int(Defs.HACK_ON_TIME * 60) + 10)
	_check(b.is_online(sh) and b.hacks.has(sh), "the hack switches off after %d s, probe stays" % Defs.HACK_ON_TIME)
	_check(ShipSystems.hack_pulse(a, arena) == ShipSystems.RESTS and b.is_online(sh), "a second launcher cannot hold the part off: it rests in between")
	b.set_meta("hack_rest", {})   # HACK_EVERY is over
	_check(ShipSystems.hack_pulse(a, arena) == ShipSystems.PULSED and not b.is_online(sh), "the launcher pulses the probe on again")
	var before_second: Array = b.hacks[sh].duplicate()
	await _frames(30)
	ShipSystems.hack(arena, b, sh, _p("probe", a, "helm"))
	_check(b.hacks.size() == 1 and float(b.hacks[sh][6]) < float(before_second[6]), "a second probe on the same part adds nothing")
	# The part it was thrown at counts, whatever the thrower aims at by now.
	var gun_far := _find(b, "reactor")
	var thrown := _p("probe", a, "helm")
	thrown.merge({"aim_ship": b.ship_id, "module": gun_far})
	ShipSystems.on_hull_hit(arena, thrown, b, _find(b, "hull"))
	_check(b.hacks.has(gun_far), "a probe takes the part it was thrown at")
	# Three rounds, then it drops off by itself (vision 24 Dec).
	b.hacks = {sh: b.hacks[sh]}
	_check(ShipSystems.probe_rounds_left(b, sh) == Defs.HACK_ROUNDS - 2, "the rounds left are counted (%d)" % ShipSystems.probe_rounds_left(b, sh))
	var tired: Dictionary = {sh: b.hacks[sh].duplicate()}
	tired[sh][7] = Defs.HACK_ROUNDS
	tired[sh][6] = 0.05
	b.hacks = tired
	await _frames(1)
	_check(b.hacks.has(sh), "its last round runs to the end")
	await _frames(8)
	_check(not b.hacks.has(sh) and b.is_online(sh), "after its last round a probe falls off")
	b.set_meta("hack_rest", {})
	ShipSystems.hack(arena, b, sh, _p("probe", a, "helm"))
	var old: Dictionary = {sh: b.hacks[sh].duplicate()}
	old[sh][6] = 0.0
	old[sh][2] = Defs.HACK_LIFE
	b.hacks = old
	await _frames(3)
	_check(not b.hacks.has(sh), "nor does one hold on for more than a minute")
	b.set_meta("hack_rest", {})
	ShipSystems.hack(arena, b, sh, _p("probe", a, "helm"))
	b.set_meta("hack_rest", {})
	for pn in ["probe", "probe2"]:
		var pw: Dictionary = Defs.WEAPONS[pn]
		_check(float(pw.get("turns", 9.0)) * (float(pw.speed) + 40.0) < 2.7, "%s never out-turns a Ranger" % pn)
		_check(Defs.HACK_ON_TIME <= float(pw.charge) * 0.5 and Defs.HACK_EVERY >= Defs.HACK_ON_TIME * 2.0, "%s holds a part off half the time at most" % pn)
	a.target_module = _find(b, "reactor")
	ShipSystems.on_hull_hit(arena, _p("probe2", a, "helm"), b, _find(b, "reactor"))
	var cl: Array = []
	for k in b.hacks:
		if b.hacks[k][5].size() > 1:
			cl = b.hacks[k][5]
	_check(cl.size() == 3, "probe II reaches 3 parts (%d)" % cl.size())
	var tile: Vector3i = b.hacks[sh][0]
	var local := Interior.tile_center(tile)
	_hold_r(b, local, Defs.HACK_TIME + 0.1)
	_check(not b.hacks.has(sh), "crew holding R tear the probe off, with nothing damaged beside them")
	pr = await _pair("Prism", "Ranger")
	a = pr[0]
	a.array_heat = 100.0
	a.array_locked = true
	_hold_r(a, Interior.tile_center(Interior.nearest_walkable(a, a.cells[_find(a, "aperture")])), 100.0 / Defs.ARRAY_VENT_RATE + 0.1)
	_check(not a.array_locked and a.array_heat <= 0.0, "crew holding R cool a locked beam array on an undamaged ship")

	# --- Bomb ward stops one bomb, then recharges. (Drone bays: _crew_test_drones.)
	pr = await _pair("Firestarter", "WardTest")
	a = pr[0]
	b = pr[1]
	var hm: int = _find(b, "hull")
	await _frames(30)   # parts start with a little random cooldown
	_check(ShipSystems.ward_blocks(arena, _p("firebomb", a, "helm"), b, hm), "bomb ward stops a fire bomb")
	_check(ShipSystems.ward_blocks(arena, _p("firebomb", a, "helm"), b, hm), "the second ward stops the next one")
	_check(not ShipSystems.ward_blocks(arena, _p("firebomb", a, "helm"), b, hm), "a third bomb gets through while wards recharge")
	await _frames(30)
	b._unpack_charges()   # as a client does
	var left: float = ShipSystems.ward_left(b, b.types.find("ward"))
	_check(left > Defs.WARD_RECHARGE - 2.0 and left < Defs.WARD_RECHARGE, "every peer sees the ward come back in %.1f s" % left)
	_check(not ShipSystems.ward_blocks(arena, _p("cannon", a, "helm"), b, hm), "wards ignore normal shots")

	# --- Jump drive: Space charges, the ship jumps.
	pr = await _pair("Ionizer", "Ranger", 300.0)
	a = pr[0]
	var p0: Vector3 = a.global_position
	_occupy(a, "helm")
	a.inputs["helm"] = {"jump": 1}
	await _frames(5)
	_check(a.jump_charge > 0.0, "Space at the helm starts a jump charge")
	await _frames(int(Defs.JUMP_CHARGE * 60) + 10)
	_check(a.global_position.distance_to(p0) > Defs.JUMP_FAKE_DISTANCE * 0.8, "the ship jumps after %d s" % Defs.JUMP_CHARGE)
	var big = _spawn(0, "Beacon", Vector3(0, 800, 0))
	await _frames(2)
	# Presets carry their own drives now: the Beacon jumps with its L drive,
	# and cannot once that drive is wrecked.
	_check(ShipSystems.can_jump_size(big) == "", "a Behemoth with its L drive can jump")
	var bj := _find(big, "jump_l")
	if bj >= 0:
		big.set_module_hp(bj, 0.0)
	_check(bj >= 0 and ShipSystems.can_jump_size(big) != "", "a Behemoth without a big drive cannot jump")


## The stun hits the person, not the seat (vision 23 Dec): it can't be shaken
## off by standing up, a person on foot freezes, a free seat stuns nobody.
func _stun_people(a: Node, b: Node, h: int) -> void:
	var put := func(peer: int, team: int, seat: String, walk: int):
		arena.crew[peer] = {"team": team, "ship": b.ship_id if seat != "" else 0, "seat": seat, "walk": walk, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var near := Interior.tile_center(Interior.seat_tile(b, "helm"))
	var had: Dictionary = arena.crew.duplicate(true)
	put.call(1, b.team, "helm", 0)
	put.call(77, a.team, "", b.ship_id)   # a boarder beside the pilot
	put.call(78, b.team, "", b.ship_id)   # a mate far off
	arena.avatar_pos[77] = [b.ship_id, near, 0.0]
	arena.avatar_pos[78] = [b.ship_id, near + Vector3(0, 0, 40.0), 0.0]
	ShipSystems.on_hull_hit(arena, _p("stunner", a), b, h)
	_check(arena.person_stun(1) > 0.0, "stun EMP stuns the person in the seat")
	_check(arena.person_stun(77) > 0.0 and arena.person_stun(78) == 0.0, "stun EMP stuns who stands in the blast, and nobody else")
	arena.request_stand()
	_check(arena.crew[1].seat == "helm", "a stunned pilot can't stand up")
	arena.crew[77].stun = 0.2
	arena.crew[1].stun = 0.2
	await _frames(30)
	arena.request_stand()
	_check(arena.person_stun(1) == 0.0 and arena.crew[1].walk == b.ship_id, "once it wears off the pilot stands up")
	var at: Vector3 = arena.avatar_pos[1][1]
	arena.stun_person(1, 3.0)
	arena.avatar_state(b.ship_id, at + Vector3(4, 0, 0), 0.0)
	arena.request_sit()
	_check(arena.avatar_pos[1][1] == at and arena.crew[1].seat == "", "stunned on foot: frozen, no sitting down")
	for k in b.doors:
		if not Interior.is_hatch(k) and b.doors[k] != Interior.DOOR_BROKEN:
			var mid := Interior.door_mid(k)
			arena.avatar_pos[1] = [b.ship_id, mid, 0.0]
			arena.lock_door(b.ship_id, k, true)
			_check(not b.door_locked(k), "stunned at a door: it can't be locked")
			arena.crew[1].erase("stun")
			arena.lock_door(b.ship_id, k, true)
			_check(b.door_locked(k), "and it can once the stun is over")
			arena.lock_door(b.ship_id, k, false)
			break
	arena.crew[1].erase("stun")
	b.stun["helm"] = 3.0
	arena._put_in_seat(1, b.ship_id, "helm")
	_check(not ShipSystems.stunned(b, "helm"), "whoever sits down later is not stunned")
	for p in [77, 78, 1]:
		arena.avatar_pos.erase(p)
	arena.crew = had


## A charge hurts people by the share it takes from the rooms, friend and foe,
## seated or on foot (vision 23 Dec).
func _blast_people() -> void:
	var pr: Array = await _pair("Vanguard", "Ranger", 300.0)
	var a: Node = pr[0]
	var had: Dictionary = arena.crew.duplicate(true)
	var c0 := Interior.seat_tile(a, "helm")
	for k in 4:
		var p := 80 + k
		arena.crew[p] = {"team": k % 2, "ship": a.ship_id if k == 0 else 0, "seat": "helm" if k == 0 else "", "walk": 0 if k == 0 else a.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		if k > 0:
			arena.avatar_pos[p] = [a.ship_id, Interior.tile_center(c0 + Vector3i(0, 0, k)), 0.0]
	ShipSystems.blast_people(a, Vector3(c0), arena)
	_check(arena.crew[80].dead > 0.0 and arena.crew[80].get("cause", "") == "charge", "a charge kills who sits in its own cell")
	_check(absf(arena.crew[81].hp - 40.0) < 0.5 and absf(arena.crew[82].hp - 80.0) < 0.5 and arena.crew[83].hp == Defs.CREW_HP,
		"60%% one cell off, 20%% at the edge, nothing beyond (%.0f, %.0f, %.0f left)" % [arena.crew[81].hp, arena.crew[82].hp, arena.crew[83].hp])
	for k in 4:
		arena.avatar_pos.erase(80 + k)
	# The plate's "N CREW IN THE BLAST" is exactly who gets hurt (vision).
	var b: Node = (await _pair("Bomber", "Ranger", 300.0))[0]
	var charge: int = b.types.find("charge")
	arena.crew = {}
	for k in 125:
		var tile := Vector3i((b.cell_pos(charge) / b.CELL).round()) + Vector3i(k % 5 - 2, k / 25 - 2, k / 5 % 5 - 2)
		arena.crew[100 + k] = {"team": b.team, "ship": 0, "seat": "", "walk": b.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena.avatar_pos[100 + k] = [b.ship_id, Interior.tile_center(tile), 0.0]
	var said := ShipSystems.crew_in_blast(b, arena)
	for i in b.types.size():
		if b.types[i] == "charge" and b.hp[i] > 0.0:
			ShipSystems.blast_people(b, b.cell_pos(i) / b.CELL, arena)
	var hurt: int = arena.crew.values().filter(func(c): return c.hp < Defs.CREW_HP or c.dead > 0.0).size()
	_check(charge >= 0 and said == hurt and said > 1 and said < 125, "the plate counts exactly who the charges hurt (said %d, hurt %d)" % [said, hurt])
	for k in 125:
		arena.avatar_pos.erase(100 + k)
	arena.crew = had


## The fighting drone (OutDrones): waits on the ring, goes for the lock first,
## else for the nearest that hit us, never for a trader, turns back at 600 m.
func _fighting_drone() -> void:
	var pr := await _pair("Ranger", "Ranger", 420.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	var bay: int = maxi(_find(a, "cargo"), _find(a, "medbay_s"))
	a.types[bay] = "drones_fight"
	a.target_id = 0
	_check(BayDrones.start(arena, a, bay), "a fighting drone starts")
	var run := func(secs: float) -> void:
		for k in int(secs / 0.05):
			BayDrones.step(arena, a, 0.05)
	arena._projectiles.clear()
	run.call(20.0)
	var d: Dictionary = a.house_drones[bay]
	_check(not d.get("free", false) and arena._projectiles.is_empty() and OutDrones.prey(arena, a) == null, "nobody locked, nobody shot: it stays on its ring")
	OutDrones.shot_at(arena, a.ship_id, b.ship_id)
	_check(OutDrones.prey(arena, a) == b, "it answers the ship that hit us")
	var team: int = b.team
	b.team = Haulers.TRADER_TEAM
	_check(OutDrones.prey(arena, a) == null, "never a trader without a lock")
	a.target_id = b.ship_id
	_check(OutDrones.prey(arena, a) == b, "a trader the pilot locked is fair game")
	b.team = team
	var near := INF
	var hull := INF
	var first := -1.0
	for k in 600:
		BayDrones.step(arena, a, 0.05)
		var at := OutDrones.world(a, a.house_drones[bay])
		near = minf(near, at.distance_to(b.global_position) - b.radius)
		hull = minf(hull, at.distance_to(a.global_position) - a.radius)
		if first < 0.0 and not arena._projectiles.is_empty():
			first = k * 0.05
	# Half a minute later it still circles, and does not stand over or under it.
	var way := 0.0
	var steep := 0.0
	var last := OutDrones.world(a, a.house_drones[bay])
	for k in 600:
		BayDrones.step(arena, a, 0.05)
		var at := OutDrones.world(a, a.house_drones[bay])
		way += at.distance_to(last)
		last = at
		steep = maxf(steep, absf((at - b.global_position).normalized().y))
	_check(way > 400.0 and steep < 0.7, "it goes on circling: %.0f m in 30 s, never steeper than %.2f" % [way, steep])
	_check(first > 2.0 and first < 15.0, "it is there and fires after %.0f s" % first)
	_check(OutDrones.line(arena, a).begins_with("FIGHTING DRONE: attacks "), "its crew reads whom it attacks: %s" % OutDrones.line(arena, a))
	_check(near > 15.0 and hull > 0.0, "it comes no closer than %.0f m, and stays out of its own hull (%.0f m)" % [near, hull])
	var n: int = arena._projectiles.size()
	_check(n >= 9 and n <= 15, "a volley of 3 every 15 s: %d bolts in 60 s" % n)
	arena._projectiles.clear()
	var home: Vector3 = b.global_position
	b.global_position = a.global_position + Vector3(0, 0, -900.0)
	run.call(30.0)
	_check(not a.house_drones[bay].get("free", false) and arena._projectiles.is_empty(), "the enemy is out of reach: it comes home")
	# The locked ship too far off, another one near that hit us: that one.
	var c: Node = arena.ships[arena.spawn_design(b.team, "Sparrow", a.global_position + Vector3(260.0, 0, 0), 0.0)]
	a.target_id = b.ship_id
	_check(OutDrones.prey(arena, a) == null and OutDrones.line(arena, a).contains("waits, ") and OutDrones.line(arena, a).contains("over 600 m"), "a lock too far, nobody else hit us: %s" % OutDrones.line(arena, a))
	OutDrones.shot_at(arena, a.ship_id, c.ship_id)
	_check(OutDrones.prey(arena, a) == c, "a lock too far away: it takes the near one that hit us")
	run.call(12.0)
	_check(OutDrones.line(arena, a).contains(c.display_name() + "  ·  ") and OutDrones.line(arena, a).contains("over 600 m"), "and says why: %s" % OutDrones.line(arena, a))
	# It is in the air: a gunner bot with nothing else to shoot takes it, and a
	# human's sight finds it.
	b.global_position = home + Vector3(0, 9000, 0)
	var there := OutDrones.world(a, a.house_drones[bay])
	var saw := OutDrones.in_sight(arena, c, there + Vector3(0, 0, 100), Vector3(0, 0, -1), 500.0, 0.15, 400.0)
	# The ring where to shoot is true: a bolt of 150 m/s from 100 m off, the drone on its circle.
	var ring_at := OutDrones.meet(a, bay, c, there + Vector3(0, 0, 100), 150.0)
	var fly: float = (there + Vector3(0, 0, 100)).distance_to(ring_at) / 150.0
	var gone := 0.0
	while gone < fly and a.house_drones[bay].get("free", false):
		BayDrones.step(arena, a, 1.0 / 60.0)
		gone += 1.0 / 60.0
	var miss := ring_at.distance_to(OutDrones.world(a, a.house_drones[bay]) - c.velocity * fly)
	print("[systems] the ring was %.1f m off, the drone flew %.0f m" % [miss, there.distance_to(OutDrones.world(a, a.house_drones[bay]))])
	_check(miss < 12.0, "a bolt at the ring comes within %.0f m of the drone" % miss)
	there = OutDrones.world(a, a.house_drones[bay])
	_check(saw.size() == 3 and saw[0] == a and saw[1] == bay, "aimed at, it is found")
	_check(OutDrones.in_sight(arena, c, there + Vector3(0, 0, 100), Vector3(1, 0, 0), 500.0, 0.15, 400.0).is_empty(), "aimed elsewhere, it is not")
	var v: Node = arena.ships[arena.spawn_design(b.team, "Vanguard", there + Vector3(0, 0, 90), 0.0)]
	a.alive = false   # no ship to shoot
	var aims := 0
	for k in 8:
		v.rotation.y = TAU * k / 8.0
		v.force_update_transform()
		for gun: String in v.seats():
			var got := BotBrain.think(v, gun, arena) if gun != "helm" else {}
			# Its ring runs ahead of it, up to 0.4 at full speed.
			if got.has("aim") and (got.aim as Vector3).angle_to(there - v.global_position) < 0.6:
				aims += 1
	a.alive = true
	_check(aims > 0, "a gunner bot with nothing better to shoot aims at the drone (%d of its views)" % aims)
	b.global_position = home
	arena._projectiles.clear()


## The guard drone (OutDrones): out of its bay, round the hull to the side a
## missile comes from, shoots it down, never harms a ship, can be shot itself.
func _guard_drone() -> void:
	var pr := await _pair("Ranger", "Ranger", 300.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	var bay: int = _find(a, "cargo")
	if bay < 0:
		bay = _find(a, "medbay_s")
	_check(bay >= 0, "a room to turn into a guard drone bay")
	a.types[bay] = "drones_guard"
	_check(BayDrones.start(arena, a, bay) and a.house_drones.has(bay) and BayDrones.bodies(a, bay) == BayDrones.BODIES - 1, "a guard drone starts and costs a body")
	var hull := func() -> float:
		var v := 0.0
		for x in b.hp:
			v += x
		return v
	var hp0: float = hull.call()
	for side: Vector3 in [Vector3(0, 0, -1), Vector3(0, 0, 1)]:
		arena._projectiles.clear()
		var p := _p("rocket", b)
		p.merge({"pos": a.global_position + side * 220.0, "vel": -side * 60.0, "life": 9.0, "hp": 6.0, "sys": int(a.system), "aim_ship": a.ship_id}, true)
		arena._projectiles[990] = p
		var near := INF
		var low := INF
		for k in 400:
			p.pos += p.vel * 0.02
			BayDrones.step(arena, a, 0.02)
			var at: Vector3 = a.house_drones[bay].at
			low = minf(low, at.length())
			near = minf(near, OutDrones.world(a, a.house_drones[bay]).distance_to(p.pos))
			if float(p.hp) <= 0.0:
				break
		_check(float(p.hp) <= 0.0, "the guard drone shoots down a missile from %s (nearest %.0f m)" % ["ahead" if side.z < 0.0 else "behind", near])
		if side.z > 0.0:
			_check(low >= OutDrones.ring(a) - 1.0, "it flies round the hull, not through it")
	arena._projectiles.clear()
	for k in 100:
		BayDrones.step(arena, a, 0.05)
	_check(is_equal_approx(hull.call(), hp0), "it never shoots at ships")
	var here := OutDrones.world(a, a.house_drones[bay])
	var shot := _p("laser", b)
	shot["sys"] = int(a.system)
	_check(not OutDrones.shot_meets(arena, shot, here + Vector3(30, 5, 0), here + Vector3(-30, 5, 0)), "a shot that passes 5 m off misses it")
	_check(OutDrones.shot_meets(arena, shot, here + Vector3(30, 0, 0), here + Vector3(-30, 0, 0)), "a shot across it hits it")
	OutDrones.shot_meets(arena, shot, here + Vector3(30, 0, 0), here + Vector3(-30, 0, 0))
	_check(not a.house_drones.has(bay) and BayDrones.bodies(a, bay) == BayDrones.BODIES - 1, "two laser bolts end it, and its rack stays empty")
	BayDrones.start(arena, a, bay)
	for k in 100:
		BayDrones.step(arena, a, 0.05)
	BayDrones.call_back(a, bay)
	for k in 600:
		if a.house_drones.has(bay):
			BayDrones.step(arena, a, 0.05)
	_check(not a.house_drones.has(bay) and BayDrones.bodies(a, bay) == BayDrones.BODIES - 1, "called back, it lands on its rack")


## Its bow never leads through a rock, a third ship or its own team.
func _warhead_way() -> void:
	var pr: Array = await _pair("Watchtower", "Vanguard", 450.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	a.target_id = b.ship_id
	a.target_module = -1
	var from: Vector3 = a.global_position
	var vel: Vector3 = (b.global_position - from).normalized() * 18.0
	var free: Vector3 = Warhead.choose_bow(arena, from, vel, 0.0, b, -1, a)
	var plain: PackedVector3Array = Warhead.way(arena, from, vel, 0.0, b, -1, free)
	_check(free == Vector3.UP and plain[-1].distance_to(b.global_position) < b.radius, "a free way: it bows upwards and arrives")
	var was_rocks: Array = arena.rocks.duplicate()
	var top: Vector3 = plain[plain.size() / 2]
	arena.rocks.append([top, 25.0])
	arena.rock_gone(-1)
	var round: Vector3 = Warhead.choose_bow(arena, from, vel, 0.0, b, -1, a)
	var bent: PackedVector3Array = Warhead.way(arena, from, vel, 0.0, b, -1, round)
	var near := INF
	for q in bent:
		near = minf(near, q.distance_to(top))
	_check(round != free and round != Warhead.NO_WAY and near > 25.0 and bent[-1].distance_to(b.global_position) < b.radius, "a rock in its bow: it takes another side (%d m clear) and arrives" % roundi(near - 25.0))
	# In flight the same, on the host.
	var p := {"weapon": Warhead.WEAPON, "owner": a.ship_id, "team": a.team, "target": b.ship_id, "module": -1, "pos": from, "vel": vel, "sys": -1, "bow": free, "age": 0.0}
	near = INF
	for f in 60 * 14:
		arena._home(p, Defs.WEAPONS[Warhead.WEAPON], 1.0 / 60.0)
		p.pos += p.vel / 60.0
		near = minf(near, (p.pos as Vector3).distance_to(top))
		if (p.pos as Vector3).distance_to(b.global_position) < b.radius:
			break
	_check(near > 25.0 and (p.pos as Vector3).distance_to(b.global_position) < b.radius, "in flight it turns away from what stands in its bow")
	# The moment and the side it strikes, for the plate: against the flight itself, their ship under way.
	b.velocity = Vector3(9, 0, 4)   # not along the very edge of its shield: a hair decides there
	var ends: Dictionary = Warhead.arrival(arena, from, vel, 0.0, b, -1, free)
	var spot: Vector3 = from
	var fast: Vector3 = vel
	var real := -1.0
	for f in 60 * 20:
		fast = arena.missile_step(b, -1, spot, fast, Defs.WEAPONS[Warhead.WEAPON], 1.0 / 60.0, f / 60.0, free)
		var next: Vector3 = spot + (fast - b.velocity) / 60.0
		if not b.shield_blocks(spot, next).is_empty() or b.hull_entry(spot, next) != null:
			real = f / 60.0
			break
		spot = next
	_check(not ends.is_empty() and absf(ends.secs - real) < 0.3 and (ends.at as Vector3).distance_to(spot) < 5.0, "the plate's count ends when it strikes (%.1f s, really %.1f)" % [ends.get("secs", -1.0), real])
	b.velocity = Vector3.ZERO
	# Shut in: the doors stay open, nothing flies.
	arena.rocks.append([from.lerp(b.global_position, 0.5), 200.0])
	arena.rock_gone(-1)
	_check(Warhead.choose_bow(arena, from, vel, 0.0, b, -1, a) == Warhead.NO_WAY, "no clear way at all is said")
	var i: int = _find(a, "rocket_l")
	a.online.fill(1)
	Warhead.load_one(a, i)
	Warhead.arm(a, i, true)
	a.look_at(b.global_position)
	a.inputs = {a.seat_of[i]: {"aim": Gunnery.fire_dir(a, i, (b.global_position - from).normalized())}}
	arena._projectiles.clear()
	Warhead.open(a, i, a.seat_of[i], arena)
	for f in int(Warhead.DOORS * 60) + 60:
		Warhead.step(a, 1.0 / 60.0, arena)
	_check(arena._projectiles.is_empty() and Warhead.loaded(a, i) and Warhead.tile_word(a, i) == "NO CLEAR WAY", "then it stays in the launcher and the tile says why")
	arena.rocks.clear()
	arena.rocks.append_array(was_rocks)
	arena.rock_gone(-1)
	var stood: Vector3 = a.global_position
	a.global_position = b.global_position + (stood - b.global_position).normalized() * (b.radius + 65.0)
	a.force_update_transform()
	Warhead._shut(a)
	Warhead.open(a, i, a.seat_of[i], arena)
	for f in int(Warhead.DOORS * 60) + 60:
		Warhead.step(a, 1.0 / 60.0, arena)
	_check(arena._projectiles.is_empty() and Warhead.loaded(a, i) and Warhead.tile_word(a, i) == "TOO CLOSE", "under %d m it stays in the launcher and the tile says TOO CLOSE" % int(Warhead.NEAR))
	# The target comes that near while the doors stand open: the count stands
	# still, a minute long if need be, its plate goes on saying that they are
	# open; out of it again the rest of the count runs, then the warhead flies.
	var told := []
	var close: Vector3 = a.global_position
	Warhead._shut(a)
	for at: Vector3 in [stood, close, stood]:
		a.global_position = at
		a.force_update_transform()
		if told.is_empty():
			Warhead.open(a, i, a.seat_of[i], arena)
		for f in 3600 if at == close else 110:
			Warhead.step(a, 1.0 / 60.0, arena)
		told.append([Warhead.tile_word(a, i), Warhead.loaded(a, i)])
		if at == close:
			WarheadWarn._frame = -1
			WarheadWarn.update(arena, b)
			told[-1].append(WarheadWarn.plate() if WarheadWarn.active else "")
			WarheadWarn.clear()
	for f in 90:
		Warhead.step(a, 1.0 / 60.0, arena)
	_check(told == [["DOORS OPEN  4 s", true], ["TOO CLOSE", true, "WARHEAD · doors open"], ["DOORS OPEN  2 s", true]] and not Warhead.loaded(a, i) and arena._projectiles.size() == 1,
		"too close while the doors stand open: the count waits, goes on from there and it flies (%s)" % [told])
	arena._projectiles.clear()
	Warhead.load_one(a, i)
	Warhead.arm(a, i, true)
	Warhead.open(a, i, a.seat_of[i], arena)
	Warhead.switch_seat(a, a.seat_of[i])
	_check(a.doors_part < 0 and Warhead.loaded(a, i), "the gunner closes the doors with the key and keeps the warhead")
	arena._projectiles.clear()
	Warhead._shut(a)
	a.global_position = stood
	a.force_update_transform()
	Warhead.arm(a, i, false)
	# A third ship in the bow: the way keeps clear of it too.
	_check(not Warhead.is_clear(plain, [[top, 20.0, Vector3.ZERO]]) and Warhead.is_clear(plain, [[top, 20.0, Vector3.RIGHT * 60.0]]), "a ship that will have left the bow is no hindrance")
	# The one order.
	b.shield_arc_hp.fill(100.0)
	var one: String = Warhead.order(b)
	b.shield_arc_hp.fill(0.0)
	_check(one == "TURN YOUR SHIELD TO IT" and Warhead.order(b) == "SHOOT IT DOWN", "the target is told one thing: its shield, or its guns")


## The antimatter warhead (Warhead, specs/antimatter-warhead-page.md).
func _warhead_rules() -> void:
	var pr: Array = await _pair("Watchtower", "Vanguard", 400.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	a.online.fill(1)
	var i: int = _find(a, "rocket_l")
	var seat: String = a.seat_of[i]
	# Loading and the key.
	_check(not Warhead.load_one(a, _find(a, "reactor")) and Warhead.load_one(a, i) and not Warhead.load_one(a, i), "one warhead goes into a large launcher, and only there")
	_check(not Warhead.armed(a, i), "loaded is not switched to")
	FabGear.switch_seat(a, seat)
	_check(Warhead.armed(a, i), "the key switches to it")
	var sent: Array = FabGear.pack(a)
	FabGear.unpack(b, sent)
	_check(Warhead.loaded(b, i) and Warhead.armed(b, i), "the others get both with the snapshot")
	FabGear.unpack(b, [])
	_check(not b.has_meta("warhead") and not b.has_meta("warhead_on"), "and lose them again")
	FabGear.person_sits(a, seat, 901, arena)
	_check(not Warhead.armed(a, i), "whoever sits down has the normal rocket")
	# Doors, then it flies.
	a.target_id = b.ship_id
	a.look_at(b.global_position)
	Warhead.arm(a, i, true)
	Warhead.open(a, i, seat, arena)
	_check(a.doors_part == i and Warhead.tile_word(a, i).begins_with("DOORS OPEN"), "a click opens the doors")
	FabGear.switch_seat(a, seat)
	_check(a.doors_part == -1 and Warhead.loaded(a, i), "the key shuts them, nothing is lost")
	Warhead.arm(a, i, true)
	Warhead.open(a, i, seat, arena)
	arena._projectiles.clear()
	var aim := {"aim": Gunnery.fire_dir(a, i, (b.global_position - a.global_position).normalized())}
	a.inputs = {seat: aim}
	for f in int(Warhead.DOORS * 60) - 30:
		Warhead.step(a, 1.0 / 60.0, arena)
	_check(arena._projectiles.is_empty() and a.doors_part == i, "nothing flies before %d s are over" % Warhead.DOORS)
	for f in 40:
		Warhead.step(a, 1.0 / 60.0, arena)
	_check(arena._projectiles.size() == 1 and not Warhead.loaded(a, i) and a.doors_part == -1, "then it does, once")
	var rising: Vector3 = arena._projectiles.values()[0].vel.normalized() if arena._projectiles.size() == 1 else Vector3.ZERO
	_check(rising.dot(a.global_basis.y) > 0.99 and not Warhead.covered(a, i), "it rises out of the launcher's roof, which is free")
	# Something built over that roof: the same check for loading, doors and shot.
	var roof: int = _find(a, "hull")
	var was_at: Vector3i = a.cells[roof]
	a.cells[roof] = a.cells[i] + Vector3i(0, 3, 0)
	a.remove_meta("roofed")   # looked up once a ship: its cells never move in a match
	_check(Warhead.covered(a, i) and not Warhead.load_one(a, i), "built over: it takes none")
	Warhead._mark(a, "warhead", i, true)
	Warhead.arm(a, i, true)
	Warhead.open(a, i, seat, arena)
	_check(a.doors_part == -1 and Gunnery.can_bear(a, i, aim.aim) == "blocked" and Warhead.tile_word(a, i) == "ROOF COVERED", "one that is in there all the same stays there, and the tile says why")
	Warhead._mark(a, "warhead", i, false)
	Warhead._mark(a, "warhead_on", i, false)
	a.cells[roof] = was_at
	a.remove_meta("roofed")
	# Its bow over the line of fire.
	var p: Dictionary = arena._projectiles.values()[0] if arena._projectiles.size() == 1 else {}
	if not p.is_empty():
		var start: Vector3 = p.pos
		var off := 0.0
		var vel: Vector3 = p.vel
		var at: Vector3 = p.pos
		for f in 60 * 12:
			vel = arena.missile_step(b, -1, at, vel, Defs.WEAPONS[Warhead.WEAPON], 1.0 / 60.0, f / 60.0)
			at += vel / 60.0
			off = maxf(off, Geometry3D.get_closest_point_to_segment(at, start, b.global_position).distance_to(at))
			if at.distance_to(b.global_position) < b.radius:
				break
		_check(off > 10.0 and at.distance_to(b.global_position) < b.radius + 1.0, "it flies %d m beside the line the two ships shoot along, and still arrives" % roundi(off))
	arena._projectiles.clear()
	# The table, too close, stopped by a ward.
	_check(Warhead.damage_at(5.0) == 600.0 and Warhead.damage_at(20.0) == 300.0 and Warhead.damage_at(40.0) == 30.0 and Warhead.damage_at(41.0) == 0.0, "600 at the middle, 300 at 20 m, nothing beyond 40")
	var shot := {"weapon": Warhead.WEAPON, "owner": a.ship_id, "team": a.team, "seat": "", "pos": b.global_position, "sys": -1}
	var was := _hp_sum(b)
	a.global_position = b.global_position + Vector3(0, 0, 120)
	Warhead.arrive(arena, shot.duplicate(), b.global_position, b.ship_id)
	_check(_hp_sum(b) == was, "under %d m from who fired it is a dud" % int(Warhead.DUD))
	a.global_position = b.global_position + Vector3(0, 0, 400)
	var wa: Node = (await _pair("Ward Ranger", "Vanguard", 400.0))[0]
	wa.online.fill(1)
	wa.cooldown.fill(0.0)
	_check(ShipSystems.ward_blocks(arena, shot, wa, 0), "a bomb ward stops it")
	# What it does to whom.
	for w in [["Ranger", false, false], ["Vanguard", true, false], ["Lighthouse", true, true]]:
		b = (await _pair("Watchtower", w[0], 400.0))[1]
		b.shield_arc_hp.fill(0.0)
		var m: int = b.raycast_module(b.global_position - b.global_basis.z * (b.radius + 40.0), b.global_position)
		var spot: Vector3 = b.global_transform * b.cell_pos(m)
		var it := {"team": 5, "owner": 0, "seat": "", "struck": b.ship_id}
		Warhead.blast(arena, spot, -1, Warhead.REACH, it.duplicate())
		_check(b.alive == w[1], "%s without a shield: one of them %s it" % [w[0], "cripples" if w[1] else "kills"])
		if w[1]:
			_check(b.health_fraction() < 0.95 and b.health_fraction() > 0.4, "%s keeps %d %% of its hull" % [w[0], roundi(b.health_fraction() * 100.0)])
			b.shield_arc_hp.fill(0.0)
			Warhead.blast(arena, spot, -1, Warhead.REACH, it.duplicate())
			await _frames(2)
			_check(w[2] == b.alive or w[0] == "Vanguard" and b.health_fraction() < 0.35, "%s: the second one %s" % [w[0], "does not kill it either" if w[2] else "kills it or leaves a wreck"])
	# A raised shield takes all of it.
	b = (await _pair("Watchtower", "Vanguard", 400.0))[1]
	b.shield_arc_hp.fill(100.0)
	was = _hp_sum(b)
	var out: Vector3 = b.global_position - b.global_basis.z * (b.radius + 5.0)
	var arc: int = b.shield_arc_for(out)
	Warhead.blast(arena, out, -1, Warhead.REACH, {"team": 5, "owner": 0, "seat": "", "struck": 0})
	_check(arc >= 0 and _hp_sum(b) == was and b.shield_arc_hp[arc] == 0.0, "a raised shield takes all of it and goes down")
	# The same in flight: the step that meets the bubble ends inside it.
	b.shield_arc_hp.fill(100.0)
	var met: Array = b.shield_blocks(out, b.global_position)
	var inward: Vector3 = (b.global_position - out).normalized()
	ShipSystems.on_shield_hit(arena, {"weapon": Warhead.WEAPON, "owner": 0, "team": 5, "seat": "", "sys": -1, "vel": inward * 45.0,
		"met": met[0].point, "pos": (met[0].point as Vector3) + inward * 0.7}, b, met[0].arc)
	_check(_hp_sum(b) == was and b.shield_arc_hp[met[0].arc] == 0.0, "also when it flew into it")
	# Whoever carries one lives beside it.
	pr = await _pair("Watchtower", "Vanguard", 400.0)
	a = pr[0]
	i = _find(a, "rocket_l")
	Warhead.load_one(a, i)
	was = _hp_sum(a)
	var own: float = a.hp[i]
	a._hurt(i, a.hp[i], arena)
	await _frames(2)
	_check(not Warhead.loaded(a, i) and was - _hp_sum(a) > own + 300.0, "a launcher shot with one inside goes off")
	# Bots.
	pr = await _pair("Watchtower", "Vanguard", 400.0)
	a = pr[0]
	b = pr[1]
	b.boosting = false
	_check(Warhead.bot_wants(a, b, arena), "a bot fires it at a frigate 400 m off")
	b.boosting = true
	b.velocity = (b.global_position - a.global_position).normalized() * 20.0
	_check(not Warhead.bot_wants(a, b, arena), "not at one that boosts away")
	b.boosting = false
	b.global_position = a.global_position + Vector3(0, 0, 800)
	_check(not Warhead.bot_wants(a, b, arena), "not from 800 m")
	pr = await _pair("Watchtower", "Ranger", 400.0)
	_check(not Warhead.bot_wants(pr[0], pr[1], arena), "not at a corvette")


## A base's staff carry with one of its team at home as they do
## without. Until 29 Dec they stopped, and a raided base shot half as often. A
## ship's crew is the people aboard: there nothing loads by itself.
func _staff_go_on(tile: Vector3i) -> void:
	var keep: Dictionary = arena.crew.duplicate(true)
	for name: String in ["Outpost", "Ranger"]:
		var s := _spawn_design(0, name, load("res://scripts/galaxy/outpost.gd").design() if name == "Outpost" else DesignLib.get_design(name), Vector3(0, 1500, 0), 0.0)
		await _frames(2)
		arena.crew = {1: {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "carry": 0, "hp": 100.0, "dead": 0.0}}
		arena.avatar_pos[1] = [s.ship_id, Interior.tile_center(tile)]
		_check(arena._has_human(s.ship_id), "%s: somebody of its team is aboard" % name)
		var gun: int = range(s.types.size()).filter(func(i): return Defs.MODULES[s.types[i]].has("weapon") and Supply.kind(s.types[i]) == "energy")[0]
		s.store[gun] = 0.0
		s.reactor_store = 1.0
		for n in 40:
			Supply.step(s, 1.0, arena)
		_check((s.store[gun] > 0.0) == (name == "Outpost"), "%s with one of its team aboard: an empty gun %s" % [name, "is loaded by the staff" if name == "Outpost" else "waits for a hand"])
		s.queue_free()
		arena.ships.erase(s.ship_id)
	arena.crew = keep


## A bot after a runner points at the charging jump drive only where a shot meets it.
func _runner_drive() -> void:
	await _clear()
	var hunter := _spawn(0, "Vanguard", Vector3(0, 400, 0), 0.0)
	var d: Dictionary = (load("res://scripts/match/match_rules.gd") as GDScript).with_jump_drive(DesignLib.get_design("Ranger"))
	var runner := _spawn_design(1, "Ranger", d, Vector3(0, 400, -200), 0.0)   # its stern to the hunter
	await _frames(2)
	var kinds := []
	for way in [[0.0, 0.0], [0.0, 0.4], [PI, 0.4], [0.0, 0.4]]:   # turned to, how far its jump is
		runner.global_basis = Basis(Vector3.UP, way[0])
		runner.jump_charge = way[1]
		BotBrain._stop_runner(hunter, runner)
		kinds.append(Defs.family(runner.types[hunter.target_module]) if hunter.target_module >= 0 else "-")
	runner.jump_charge = 0.0
	_check(kinds == ["thruster", "jump", "thruster", "jump"], "a bot shoots at a runner's thrusters, and at its charging jump drive only from where it can hit it (%s)" % [kinds])


## Caught is not lost (vision, 29 Dec): after a whole hold no enemy tractor takes that
## ship for Defs.TRACTOR_REST; a hold it flew out of starts no rest; two frigates, or
## one that lets go and catches again, hold no longer than one beam.
func _tractor_rest() -> void:
	var pr: Array = await _pair("Vanguard", "Ranger", 150.0)
	var a: Node = pr[0]
	var b: Node = pr[1]
	var c: Node = _spawn(0, "Vanguard", b.global_position + Vector3(140, 0, 0), 0.0)
	await _frames(3)
	for s: Node in [a, b, c]:
		s.set_meta("test_helm", {"move": Vector3.ZERO, "turn": Vector3.ZERO})
	var grab := func(s: Node) -> bool:
		s.target_id = b.ship_id
		for i in s.hp.size():
			s.hp[i] = s.max_hp[i]
		for i in b.hp.size():
			b.hp[i] = b.max_hp[i]
		if s.tractor_on != "":
			return true
		return ShipSystems._tractor_grab(s, _find(s, "tractor"), (b.global_position - s.global_position).normalized(), Defs.WEAPONS.tractor, arena)
	var secs := func(who: Array, n: float) -> Array:   # [s held, longest hold in one go, most beam_rest seen]
		var on := 0
		var run := 0
		var longest := 0
		var rest := 0.0
		for f in int(n * 60.0):
			for s in who:
				grab.call(s)
			await _frames(1)
			var h: bool = ShipSystems.held_by(b, arena) != ""
			on += int(h)
			run = run + 1 if h else 0
			longest = maxi(longest, run)
			rest = maxf(rest, b.beam_rest)
		return [on / 60.0, longest / 60.0, rest]
	# An empty ship may be towed home as long as it takes.
	var r: Array = await secs.call([a], 14.0)
	_check(r[0] > 13.0 and r[2] == 0.0, "a ship with nobody aboard has no rest: it can be towed home (%.1f s)" % r[0])
	a.tractor_on = ""
	_occupy(b, "helm")
	# Flown out of reach after 2 s: no rest, it can be caught again at once, for what is left.
	r = await secs.call([a], 2.0)
	_check(absf(b.hold_left - (Defs.TRACTOR_CATCH - 2.0)) < 0.5, "a held ship knows how long the hold still lasts (%.1f s after 2)" % b.hold_left)
	var at: Vector3 = b.global_position
	b.global_position = a.global_position + (at - a.global_position).normalized() * 600.0
	await _frames(20)
	_check(a.tractor_on == "" and b.beam_rest == 0.0 and b.hold_left == 0.0, "flying out of a tractor's reach starts no rest (%.1f)" % b.beam_rest)
	b.global_position = at
	r = await secs.call([a, c], 12.0)
	_check(absf(r[0] - (Defs.TRACTOR_CATCH - 2.0)) < 0.5 and r[2] > 29.0, "caught again it is held only for what is left, also by two frigates (%.1f s, rest %.1f)" % [r[0], r[2]])
	# Nobody takes it inside the 30 s; a friend's tow may.
	_check(not grab.call(a) and not grab.call(c) and ShipSystems.beam_refused(a, b) > 15.0, "after a whole hold no enemy tractor takes the ship (%.1f s left)" % b.beam_rest)
	c.team = b.team
	_check(grab.call(c), "a friend's tractor may tow it all the same")
	c.tractor_on = ""
	c.team = a.team
	r = await secs.call([a, c], b.beam_rest - 0.5)
	_check(r[0] == 0.0, "nobody holds it for the whole of the 30 s (%.1f s held)" % r[0])
	r = await secs.call([a], 12.0)
	_check(absf(r[0] - Defs.TRACTOR_CATCH) < 0.5 and r[1] < Defs.TRACTOR_CATCH + 0.3, "after the rest it can be caught again, for one hold (%.1f s)" % r[0])
	# Every screen reads both clocks, and a ship changed at the dock keeps them.
	var cfg: Array = b.find_children("*", "MultiplayerSynchronizer", true, false)
	_check(cfg.any(func(y): return y.replication_config.has_property(NodePath(".:hold_left")) and y.replication_config.has_property(NodePath(".:beam_rest"))) and "beam_rest" in Refit.SAME, "both clocks go to every screen")
	a.tractor_on = ""


## --lock-free: how fast each drawing flies ahead, back, sideways and up, with the lock and without.
func _lock_free(names := DesignLib.names(), boosts := [false, true]) -> void:
	const DT := 0.05
	for n: String in names:
		var row := []
		var locked := 0.0
		for boost: bool in boosts:
			for dir: Vector3 in [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)]:
				for lock in [true, false]:
					var two := await _pair(n, "Ranger", 600.0 if dir.z >= 0.0 else 850.0)
					var s: Node = two[0]
					var foe: Node = two[1]
					if s == null or foe == null:
						continue
					_occupy(s, "helm")
					s.manned_seats = PackedStringArray(["helm"])
					s.helm_manned = true
					s.target_id = foe.ship_id
					s.velocity = Vector3.ZERO
					var top := 0.0
					var most := 0.0
					var t90 := 0.0
					var seen := []
					for k in 200:
						var to: Vector3 = s.global_position.direction_to(foe.global_position)
						s.inputs["helm"] = {"pilot": 1, "lock": lock, "face": Vector3.ZERO, "heading": to, "move": dir, "boost": boost}
						Supply.charge(s, 1.0)
						s.assign_control()
						s.simulate(DT, arena)
						foe.velocity = Vector3.ZERO
						if k % 2 == 0:
							foe.global_position = s.global_position + to * 600.0   # it keeps its distance
						seen.append(s.velocity.length())
					top = seen[-1]
					most = seen.max()
					for v in seen:
						t90 += DT
						if v >= top * 0.9:
							break
					row.append("%.1f/%.1f" % [top, t90])
					if lock:
						locked = top
					elif not boost:
						_check(top >= (locked if dir.z < 0.0 else minf(locked, Defs.FREE_SIDE_SPEED)) * 0.92, "%s, %s held: %.1f m/s without the lock, %.1f with it" % [n, dir, top, locked])
		print("[lock free] %s | %s" % [n, " | ".join(row)])


## Help for weak side thrusters never makes a drawing slower than it was without it
## (vision, 29 Dec): S, X and Q held 5 s, no lock.
func _side_never_slower() -> void:
	const DT := 0.05
	var help := Defs.FREE_SIDE_SPEED
	var lifted := 0
	for n: String in DesignLib.names():
		for dir: Vector3 in [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)]:
			var went := []
			for upto: float in [0.0, help]:
				Defs.FREE_SIDE_SPEED = upto
				var s: Node = (await _pair(n, "Ranger", 3000.0))[0]
				_occupy(s, "helm")
				s.manned_seats = PackedStringArray(["helm"])
				s.helm_manned = true
				s.target_id = 0
				s.velocity = Vector3.ZERO
				for k in 100:
					s.inputs["helm"] = {"pilot": 1, "lock": false, "heading": Vector3.FORWARD, "move": dir, "boost": false}
					Supply.charge(s, 1.0)
					s.assign_control()
					s.simulate(DT, arena)
				went.append(s.velocity.length())
			lifted += int(went[1] > went[0] + 0.2)
			_check(went[1] > went[0] - 0.02, "%s, %s held: %.2f m/s, before the help %.2f" % [n, dir, went[1], went[0]])
	Defs.FREE_SIDE_SPEED = help
	_check(lifted > 20, "weak side thrusters get help on many drawings (%d)" % lifted)


## --lock-free --stops: how far a ship runs on in free flight: every key let go, S against W, and
## a pilot with 0.3 s of reaction who comes to rest 150 m to the side, to the right and astern.
func _lock_free_stops() -> void:
	const DT := 0.05
	for n in ["Mosquito", "Dart", "Gleaner", "Ranger", "Vanguard", "Citadel"]:
		var two := await _pair(n, "Ranger", 5000.0)
		var s: Node = two[0]
		_occupy(s, "helm")
		s.manned_seats = PackedStringArray(["helm"])
		s.helm_manned = true
		s.target_id = 0
		var fly := func(move: Vector3) -> void:
			s.inputs["helm"] = {"pilot": 1, "lock": false, "heading": Vector3.FORWARD, "move": move, "boost": false}
			Supply.charge(s, 1.0)
			s.assign_control()
			s.simulate(DT, arena)
		var row := []
		for dir: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK]:
			s.velocity = Vector3.ZERO
			for k in 300:
				fly.call(dir)
			var v0: float = s.velocity.length()
			var at: Vector3 = s.global_position
			var t := 0.0
			while s.velocity.length() > 0.5 and t < 60.0:
				fly.call(Vector3.ZERO)
				t += DT
			row.append("%s %.1f m/s, let go: rest after %.1f s, %.0f m" % [{Vector3.FORWARD: "W", Vector3.RIGHT: "D", Vector3.BACK: "S"}[dir], v0, t, at.distance_to(s.global_position)])
			s.velocity = dir * v0
			at = s.global_position
			t = 0.0
			while s.velocity.dot(dir) > 0.0 and t < 60.0:
				fly.call(-dir)
				t += DT
			row.append("other key: %.1f s, %.0f m" % [t, at.distance_to(s.global_position)])
		for dir: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
			s.velocity = Vector3.ZERO
			var from: Vector3 = s.global_position
			var past := 0.0
			var t := 0.0
			var say := Vector3.ZERO
			var late := []
			while t < 180.0:
				var left: float = 150.0 - (s.global_position - from).dot(dir)
				var v: float = s.velocity.dot(dir)
				past = maxf(past, -left)
				if absf(left) < 5.0 and absf(v) < 0.5:
					break
				# as people do: let go in time, the other key when it would still run past
				late.append(dir if left > v * 2.9 + 4.0 else -dir if left < v * 1.2 or left < -4.0 else Vector3.ZERO)
				say = late.pop_front() if late.size() > 6 else Vector3.ZERO
				fly.call(say)
				t += DT
			row.append("150 m %s: %.0f s, %.0f m past it" % ["to the right" if dir.x > 0.0 else "astern", t, past])
		print("[stops] %s | %s" % [n, " | ".join(row)])
