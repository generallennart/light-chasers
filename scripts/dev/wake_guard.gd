extends Node
## A stellar nursery's sleeping stars (WakeStar, vision 29 Dec).
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate --pirates=0 \
##   --no-bot-teams --systems=3 --seed=1 --system-types=common,nebula,common --wake-guard
## --wake-hunt: a miner cuts ore in the fog, a hunter comes from a gate and looks for it,
## with a star awake over the miner and without; who sees whom first, and how it ends.
## env HE_WAKES=1, FOUND=1, STAR,
## ROUNDS, MINER, HUNTER, ONLY=light|dark, REACT (s until the miner leaves).

var rules: Node
var g: Node
var _bad := 0
var SETTLE := int(OS.get_environment("SETTLE")) if OS.has_environment("SETTLE") else 46   # frames until the fog has closed (1.5 s of game time)
var DT := 1.0 / 60.0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	g = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return s.has("wake"))
	if list.is_empty():
		print("WAKE GUARD FAIL: no nursery on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	if Array(OS.get_cmdline_user_args()).any(func(x): return str(x).begins_with("--wake-look=")):
		await _look(s)
	elif "--wake-off" in OS.get_cmdline_user_args():
		Engine.physics_ticks_per_second = 30
		DT = 1.0 / 30.0
		await _off(s)
	elif "--wake-bet" in OS.get_cmdline_user_args():
		Engine.physics_ticks_per_second = 30
		DT = 1.0 / 30.0
		await _bet(s)
	elif "--wake-hunt" in OS.get_cmdline_user_args():   # (run it with --fixed-fps 20: three times as quick)
		Engine.physics_ticks_per_second = 20
		DT = 0.05
		await _hunt(s)
	else:
		await _guard(s)
		print("WAKE GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


func _guard(s: Dictionary) -> void:
	var ph: Node = g.phenomena
	var gates: Array = s.jumps.values()
	_check(s.wake.size() >= 4, "%d sleeping stars" % s.wake.size())
	for w in s.wake:
		var near: float = gates.map(func(q): return q.distance_to(w.at)).min()
		var ore: Array = s.pockets.filter(func(p): return p.pos.distance_to(w.at) < WakeStar.light)
		_check(GalaxyGen.cloud_at(s, w.at) and near >= 10000.0, "one at %s: in the fog, %.0f km from a gate, %d ore fields in its light, %d of them rich" % [w.at.round(), near / 1000.0, ore.size(), ore.filter(func(p): return p.rich).size()])
	var w: Dictionary = s.wake[0]
	var at: Vector3 = s.offset + w.at
	var a: Node = _ship(s, w.at + Vector3(0, 0, 450), 0, "Ranger")
	var far: Node = _ship(s, w.at + Vector3(0, 0, 9000), 1, "Dart")
	var other: Node = _ship(s, s.wake[1].at + Vector3(0, 0, 900), 1, "Dart")
	a.look_at(at)
	await _hold([a, far, other], 1.5)
	_check(g.sensor_range(a) == 400.0 and not far.ship_id in g.contacts[0], "asleep: sensors 400 m, a ship 9 km off unseen")
	var metas: Array = [far.has_meta("dev_helm"), far.has_meta("test_helm")]
	for m in ["dev_helm", "test_helm"]:
		far.remove_meta(m)
	for k in 30:
		g.phenomena.body_shot([at, WakeStar.R, "body", "sleeper", int(s.id), {"wake": 0}], at, 50.0, far.ship_id)
	_check(float(w.hurt) == 0.0 and float(w.t0) <= WakeStar.ASLEEP, "a bot's 1500 damage leaves it asleep (metas before: %s)" % [metas])
	var t := 0.0
	var volley := 0
	while float(w.t0) <= WakeStar.ASLEEP and t < 40.0:
		volley += int(fmod(t, 0.6) < 0.02)
		a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -a.global_basis.z, "move": Vector3.ZERO, "volley": volley, "cruise": false})
		await _hold([a, far, other], DT)
		t += DT
	a.remove_meta("dev_helm")
	var secs := WakeStar.seconds(a, "helm")
	_check(WakeStar.warms({"t0": WakeStar.ASLEEP, "hurt": 180.0}, 100.0, 6.0) == "STAR WARMS · 3 of 6 s" and secs > 4.0 and secs < t + 2.0, "half way it says 3 of 6 s; a Ranger's own guns need %.1f s" % secs)
	_check(WakeArt.reads_from(a) > 700.0 and WakeArt.reads_from(a) < 1100.0, "its name reads from %.0f m for a Ranger" % WakeArt.reads_from(a))
	_check(t < 15.0 and t > 6.0, "a Ranger's shots wake it in %.1f s (hurt %.0f)" % [t, w.hurt])
	print("  line: %s" % WakeStar.line(g, a))
	_check(WakeStar.line(g, a).begins_with("A STAR WAKES in"), "the count is told near it")
	var hull: float = a.health_fraction()
	var arcs := Array(a.shield_arc_hp)
	await _hold([a, far, other], WakeStar.COUNT + WakeStar.OPEN + 1.0)
	_check(a.health_fraction() >= hull and Array(a.shield_arc_hp) == arcs, "the flare takes neither shields nor hull 450 m off (%s)" % [arcs])
	_check(not GalaxyGen.cloud_at(s, w.at + Vector3(0, 0, 9000)) and g.sensor_range(a) >= 3000.0, "no fog in the light, sensors %d m" % g.sensor_range(a))
	_check(far.ship_id in g.contacts[0] and a.ship_id in g.contacts[1], "who is in the light is seen from everywhere")
	_check(not other.ship_id in g.contacts[0], "who is in the fog is not")
	# The call: at first sight, amber, once; not in the fog, not once more when it stays.
	var ear := Closing.new()
	var calls: Array = []
	for k in 480:
		if ear.step(rules.arena, a, DT) == "new":
			calls.append(ear.line)
		await _hold([a, far, other], DT)
	_check(calls == ["%s DART IN SIGHT · 8.6 km" % Clarity.TEAM_NAMES[1]] and TopPlates.is_alarm(calls[0]), "an armed enemy in sight is called once in the light: %s" % [calls])
	# One more comes into sight while the first one's line stands: it is told too.
	ear.line = "x" + Closing.MARK + "1 m"
	ear._met = true
	ear._since = ear._t
	var late: Node = _ship(s, w.at + Vector3(9000, 0, 0), 1, "Ranger")
	calls = []
	for k in 480:
		if ear.step(rules.arena, a, DT) == "new":
			calls.append(ear.line)
		await _hold([a, far, other, late], DT)
	_check(calls.size() == 1 and calls[0].contains("RANGER IN SIGHT"), "one that comes while another's line stands is called after it: %s" % [calls])
	late.queue_free()
	var dark := Closing.new()
	_check(dark.step(rules.arena, other, DT) == "" and dark.line == "", "nobody calls in the fog")
	print("  line: %s" % WakeStar.line(g, a))
	# A touch: solid while it sleeps and counts, a star like any other from the flare on.
	var sleeper: Dictionary = s.wake[2]
	var lie: Node = _ship(s, sleeper.at + Vector3(0, WakeStar.R + 2.0, 0), 0, "Dart")
	await _hold([a, far, other], 1.0)
	_check(is_instance_valid(lie) and lie.alive and lie.health_fraction() > 0.99, "lying on it asleep harms nobody")
	ph.wake_rpc.rpc(int(s.id), 2, ph.clock() + 3.0)
	for k in 8:
		if is_instance_valid(lie):
			lie.global_position = s.offset + sleeper.at + Vector3(0, WakeStar.R + 2.0, 0)
		await _hold([a, far, other], 0.3)
	_check(is_instance_valid(lie) and lie.alive and WakeStar.line(g, lie).contains("get off it"), "nor while it counts, and the line says get off: %s" % (WakeStar.line(g, lie) if is_instance_valid(lie) else "lost"))
	for k in 5:
		if is_instance_valid(lie) and lie.alive:
			lie.global_position = s.offset + sleeper.at + Vector3(0, WakeStar.R + 2.0, 0)
		await _hold([a, far, other], 0.3)
	_check(not is_instance_valid(lie) or not lie.alive, "awake a touch burns it up: %s" % WakeStar.label(sleeper, ph.clock()))
	# It stops killing at the moment its last light goes, and looks asleep SHUT s later.
	var t0 := float(sleeper.t0)
	var off := 0
	for k in 3300:
		var at_t := t0 - 10.0 + k * 0.1
		var shines := WakeStar.heat(sleeper, at_t) > WakeStar.LAST and at_t >= t0
		off += int(shines != WakeStar.deadly(sleeper, at_t))
	var seen := _open_at(WakeStar.LAST)
	_check(off == 0 and seen > 0.04 and _open_at(0.0) < 0.002 and WakeStar.heat(sleeper, t0 + WakeStar.BURN + WakeStar.SHUT) == 0.0,
		"it kills exactly while it shines (%d of 3300 moments differ); at its last second %.0f %% of it glows, asleep %.1f %%" % [off, seen * 100.0, _open_at(0.0) * 100.0])
	ph.wake_rpc.rpc(int(s.id), 2, ph.clock() - WakeStar.BURN - 0.1)
	var on_it: Node = _ship(s, sleeper.at + Vector3(0, WakeStar.R + 2.0, 0), 0, "Dart")
	await _hold([a, far, other], 0.8)
	_check(is_instance_valid(on_it) and on_it.alive, "who touches it just after that lives: %s" % WakeStar.label(sleeper, ph.clock()))
	sleeper["t0"] = WakeStar.ASLEEP
	ph.wake_rpc.rpc(int(s.id), 0, ph.clock() - WakeStar.BURN + 20.0)
	await _hold([a, far, other], 1.5)
	print("  line: %s, reach %.0f m" % [WakeStar.line(g, a), WakeStar.reach(w, ph.clock())])
	_check(WakeStar.reach(w, ph.clock()) < WakeStar.light * 0.6, "it closes from the rim")
	ph.wake_rpc.rpc(int(s.id), 0, ph.clock() - WakeStar.BURN - 5.0)
	await _hold([a, far, other], 1.5)
	_check(GalaxyGen.cloud_at(s, w.at) and not far.ship_id in g.contacts[0], "the fog is back")
	WakeStar.hit(ph, int(s.id), 0, 5000.0)
	_check(ph.clock() > float(w.t0), "it cannot be woken while it rests")


func _hunt(s: Dictionary) -> void:
	var react := float(OS.get_environment("REACT")) if OS.has_environment("REACT") else 2.0
	var only := OS.get_environment("ONLY")
	var ph: Node = g.phenomena
	var gates: Array = s.jumps.values()
	# One round for each star that has ore in its light: the miner at that ore.
	var spots: Array = []
	for i in s.wake.size():
		var ore: Array = s.pockets.filter(func(p): return p.pos.distance_to(s.wake[i].at) < 12000.0 and GalaxyGen.cloud_at(s, p.pos))
		ore.sort_custom(func(x, y): return int(x.rich) * 100000.0 - x.pos.distance_to(s.wake[i].at) > int(y.rich) * 100000.0 - y.pos.distance_to(s.wake[i].at))
		if not ore.is_empty():
			spots.append([i, ore[0].pos])
	spots = spots.slice(0, int(OS.get_environment("ROUNDS")) if OS.has_environment("ROUNDS") else 4)
	if OS.has_environment("STAR"):
		spots = spots.filter(func(x): return x[0] == int(OS.get_environment("STAR")))
	for sp in spots:
		for light: bool in ([true] if only == "light" else [false] if only == "dark" else [true, false]):
			for w in s.wake:
				w.t0 = WakeStar.ASLEEP
			var start: Vector3 = gates.reduce(func(x, y): return x if x.distance_to(sp[1]) > y.distance_to(sp[1]) else y)
			var home: Vector3 = gates.reduce(func(x, y): return x if x.distance_to(sp[1]) < y.distance_to(sp[1]) else y)
			var h: Node = _ship(s, start * 0.97, 0, OS.get_environment("HUNTER") if OS.has_environment("HUNTER") else "Ranger")
			var m: Node = _ship(s, sp[1] + Vector3(0, 90, 0), 1, OS.get_environment("MINER") if OS.has_environment("MINER") else "Gleaner")
			for x in [h, m]:
				x.set_meta("lab_crew", "hostile")
			if light:
				ph.wake_rpc.rpc(int(s.id), int(sp[0]), ph.clock() - WakeStar.OPEN - 1.0)
			# Without a mark he flies the ore fields the map shows, always to the nearest one left.
			var todo: Array = s.pockets.map(func(p): return p.pos)
			var t := 0.0
			var sees := {"hunter": -1.0, "miner": -1.0}
			var from := {"hunter": 0.0, "miner": 0.0}
			var near := INF
			var wakes: bool = OS.get_environment("HE_WAKES") == "1"
			var found: bool = OS.get_environment("FOUND") == "1"   # dark: his search leads him to the right field
			var wake_i := -1
			var been: Array = []
			var shoots := 0.0
			var looked := false
			var shot := -1.0
			var way := Vector3.FORWARD
			var cut := 0.0
			var last_d := 0.0
			while t < WakeStar.BURN - WakeStar.CLOSE and m.alive and h.alive:
				var d: float = h.global_position.distance_to(m.global_position)
				near = minf(near, d)
				if sees.hunter < 0.0 and m.ship_id in g.contacts[0]:
					sees.hunter = t
					from.hunter = d
				if sees.miner < 0.0 and h.ship_id in g.contacts[1]:
					sees.miner = t
					from.miner = d
				if shot < 0.0 and Defs.game_time() - float(h.get_meta("last_fire", -100.0)) < 0.5 and d < 1500.0:
					shot = t
				var goes: bool = sees.miner >= 0.0 and t > sees.miner + react
				if goes:   # to the nearest gate, unless he stands that way
					var to_home: Vector3 = (s.offset + home - m.global_position).normalized()
					var from_him: Vector3 = (m.global_position - h.global_position).normalized()
					if h.ship_id in g.contacts[1] or way == Vector3.FORWARD:
						way = to_home if to_home.dot(from_him) > -0.2 else from_him
					_hand(m, {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-m.global_basis.z).dot(way) > 0.6})
				else:
					cut += DT
					m.velocity = Vector3.ZERO
					_hand(m, {"pilot": 1, "lock": false, "heading": -m.global_basis.z, "move": Vector3.ZERO, "volley": 0, "cruise": false})
				var goal: Vector3
				if m.ship_id in g.contacts[0]:
					goal = m.global_position
				else:
					todo = todo.filter(func(p): return h.global_position.distance_to(s.offset + p) > 700.0)
					if todo.is_empty():
						break
					var glow: Array = s.wake.filter(func(w): return WakeStar.reach(w, ph.clock()) > 0.0)
					if wakes and wake_i < 0 and t > 1.0:   # he makes light himself, star by star, the nearest first
						var left: Array = range(s.wake.size()).filter(func(i): return not i in been)
						if left.is_empty():
							break
						wake_i = left.reduce(func(x, y): return x if h.global_position.distance_to(s.offset + s.wake[x].at) < h.global_position.distance_to(s.offset + s.wake[y].at) else y)
						been.append(wake_i)
						shoots = 0.0
					if wakes and wake_i >= 0:
						goal = s.offset + s.wake[wake_i].at
						if h.global_position.distance_to(goal) < 900.0:
							h.velocity = Vector3.ZERO
							shoots += DT
							if shoots > 9.3 and float(s.wake[wake_i].t0) <= WakeStar.ASLEEP:
								ph.wake_rpc.rpc(int(s.id), wake_i, ph.clock() + WakeStar.COUNT)
							if shoots > 9.3 + WakeStar.COUNT + WakeStar.OPEN + 1.0:
								wake_i = -1
					elif not glow.is_empty() and not looked:   # he read the news: somebody woke a star; he goes there first
						goal = s.offset + glow[0].at
						looked = h.global_position.distance_to(goal) < 2000.0
					elif found:
						goal = m.global_position
					else:
						goal = s.offset + todo.reduce(func(x, y): return x if h.global_position.distance_to(s.offset + x) < h.global_position.distance_to(s.offset + y) else y)
				var to: Vector3 = g.way_round(h, goal) - h.global_position
				if not (m.ship_id in g.contacts[0] and d < 1000.0 and _fight(h, m)):
					_hand(h, {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-h.global_basis.z).dot(to.normalized()) > 0.6 and h.global_position.distance_to(goal) > h.velocity.length() * 1.2 + (300.0 if goal == m.global_position else 100.0)})
				if OS.has_environment("TRACE") and int(t / DT) % 100 == 0:
					print("  %.0f s: %.1f km apart, hunter %.0f m/s (cruise %d), miner %.0f m/s, fields left %d" % [t, d / 1000.0, h.velocity.length(), h.cruise_state, m.velocity.length(), todo.size()] + " at %s nose off %.0f, alive %s hull %.0f harm %s wreck %s" % [(h.global_position - s.offset).round(), rad_to_deg((-h.global_basis.z).angle_to(to)), h.alive, 100.0 * h.health_fraction(), h.get_meta("last_harm", ""), h.get("wreck")])
				last_d = d
				if goes and t > sees.miner + 90.0 and d > 5000.0 and not m.ship_id in g.contacts[0]:
					break
				await get_tree().physics_frame
				t += DT
			print("WAKE HUNT seed %d star %s %s: hunter sees it after %.0f s at %.1f km, miner sees him after %.0f s at %.1f km; mined %.0f s; nearest %.0f m, first shot %.0f s; %s after %.0f s, %.1f km apart, hull %.0f %%" % [int(g.data.seed), str(sp[0]) + (" he wakes them (%d)" % been.size() if wakes else " led there" if found else ""), "LIGHT %.0f km" % (WakeStar.light / 1000.0) if light else "DARK", sees.hunter, from.hunter / 1000.0, sees.miner, from.miner / 1000.0, cut, near, shot, "miner LOST" if not m.alive else "hunter lost" if not h.alive else "miner lives", t, last_d / 1000.0, 100.0 * m.health_fraction() if m.alive else 0.0])
			for x in [h, m]:
				if is_instance_valid(x):
					x.queue_free()
			await _hold([], 0.5)


## --wake-bet: the miner really cuts, for as long as the light lasts, a hunter in the
## system; alone or (GUARD=Ranger) with a friend beside. What is in the hold of a miner
## who lives counts. A miner alone leaves REACT s after seeing the hunter; with a guard
## when 15 % of the hull are gone, or when the guard is lost. CALL=1: it leaves 2 s after the
## call "RED RANGER IN SIGHT" (Closing, as on its screen), guard or not; STAY=1: never. env STAR, ONLY, TRY (another start), NEAR=1, HUNTER=none.
func _bet(s: Dictionary) -> void:
	var ph: Node = g.phenomena
	var arena: Node = rules.arena
	var i := int(OS.get_environment("STAR"))
	var light := OS.get_environment("ONLY") == "light"
	var who := OS.get_environment("GUARD")
	var foe := OS.get_environment("HUNTER") if OS.has_environment("HUNTER") else "Ranger"
	seed(int(OS.get_environment("TRY")) + 7)
	var at: Vector3 = s.wake[i].at
	var gates: Array = s.jumps.values()
	var ok := func(k: int) -> bool: return arena.economy.asteroids.minable(k) and int(arena.rock_info[k].get("system", -1)) == int(s.id) and float(arena.rock_info[k].amount) > 0.01
	var rocks: Array = range(arena.rocks.size()).filter(func(k): return ok.call(k) and (arena.rocks[k][0] - s.offset).distance_to(at) < 14000.0 and GalaxyGen.cloud_at(s, arena.rocks[k][0] - s.offset))
	if rocks.is_empty():
		print("WAKE BET star %d: no ore in its light" % i)
		return
	var near_ore := func(from: Vector3) -> int:
		var best := -1
		for k in rocks:
			if ok.call(k) and (best < 0 or from.distance_to(arena.rocks[k][0]) < from.distance_to(arena.rocks[best][0])):
				best = k
		return best
	var rock: int = near_ore.call(s.offset + at)
	var spot: Vector3 = arena.rocks[rock][0]
	var beside := func(k: int, m: Node) -> Vector3: return arena.rocks[k][0] + Vector3(0, 0, float(arena.rocks[k][1]) + m.radius + 25.0)
	var far: Vector3 = gates.reduce(func(x, y): return x if (s.offset + x).distance_to(spot) > (s.offset + y).distance_to(spot) else y)
	var home: Vector3 = gates.reduce(func(x, y): return x if (s.offset + x).distance_to(spot) < (s.offset + y).distance_to(spot) else y)
	if OS.get_environment("NEAR") == "1":   # he comes by the nearer gate, the miner's own way home
		far = home
	var m: Node = _ship(s, spot - s.offset + Vector3(0, 0, 60), 1, OS.get_environment("MINER") if OS.has_environment("MINER") else "Gleaner")
	var h: Node = _ship(s, far * (0.97 - 0.02 * int(OS.get_environment("TRY"))), 0, "Ranger" if foe == "none" else foe)
	var b: Node = _ship(s, spot - s.offset + Vector3(150, 40, 60), 1, who) if who != "" else null
	for x in [m, h, b]:
		if x:
			x.set_meta("lab_crew", "hostile")
	# WAKES=1: the guard shoots it awake first, as a crew does; the miner cuts in the dark
	# until its count is over.
	var wakes: bool = light and b != null and OS.get_environment("WAKES") == "1"
	var volley := 0
	var shone := -1.0
	if wakes:
		b.global_position = s.offset + at + Vector3(0, 0, 450)
	elif light:
		ph.wake_rpc.rpc(int(s.id), i, ph.clock() - WakeStar.OPEN - 1.0)
	var aboard := func() -> float:
		var v := 0.0
		for mat: String in EconDefs.MATERIALS:
			v += (Storage.current.count(m, Items.ore(mat)) + Storage.current.count(m, mat)) * float(EconDefs.ore_info(mat).value)
		return v
	var start: float = aboard.call()
	var todo: Array = s.pockets.map(func(p): return s.offset + p.pos)
	var t := 0.0
	var hop := 0.0
	var saw := -1.0
	var goes := false
	var why := "to the end"
	var got := 0.0
	var way := Vector3.ZERO
	var whole: float = m.health_fraction()
	var looked := false
	var ear := Closing.new()
	var called := -1.0
	var stays := OS.get_environment("STAY") == "1"
	var by_call := OS.get_environment("CALL") == "1"
	while t < WakeStar.BURN - WakeStar.CLOSE + 60.0 and m.alive:
		if shone < 0.0 and WakeStar.reach(s.wake[i], ph.clock()) > 0.0:
			shone = t
		var hunts: bool = foe != "none" and is_instance_valid(h) and h.alive
		var d: float = h.global_position.distance_to(m.global_position) if hunts else INF
		var told: bool = hunts and h.ship_id in g.contacts[1]
		if told and saw < 0.0:
			saw = t
		var guarded: bool = b != null and is_instance_valid(b) and b.alive
		if ear.step(arena, m, DT) == "new":
			print("  %.0f s: %s (the hunter is %.1f km off)" % [t, ear.line, d / 1000.0])
			if called < 0.0 and ear.line.contains(Closing.SIGHT):
				called = t
		if by_call and not goes and called >= 0.0 and t > called + 2.0 and hunts:
			goes = true
			why = "called"
			got = t
		if not goes and (t >= WakeStar.BURN - WakeStar.CLOSE or arena.economy.hold_full(m) or (m.health_fraction() < whole - 0.15 if guarded and not stays else not stays and not by_call and saw >= 0.0 and t > saw + 2.0 and hunts)):
			goes = true
			why = "hold full" if arena.economy.hold_full(m) else "to the end" if t >= WakeStar.BURN - WakeStar.CLOSE else "hit" if guarded else "saw him" if b == null else "guard lost"
			got = t
		if goes:
			var to_home: Vector3 = (s.offset + home - m.global_position).normalized()
			var off: Vector3 = (m.global_position - h.global_position).normalized() if hunts else to_home
			if told or way == Vector3.ZERO:
				way = to_home if to_home.dot(off) > -0.2 else off
			_hand(m, {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-m.global_basis.z).dot(way) > 0.6})
			if t > got + 60.0 and not m.ship_id in g.contacts[0]:
				break
		else:
			if not ok.call(rock) and hop <= 0.0:
				var next: int = near_ore.call(m.global_position)
				if next < 0:
					hop = INF
				else:
					hop = m.global_position.distance_to(arena.rocks[next][0]) / maxf(float(m.own_top), 10.0)
					rock = next
			hop -= DT
			if hop <= 0.0:
				m.set_meta("farm_rock", rock)
				m.global_position = beside.call(rock, m)
				m.global_basis = Basis.IDENTITY
			m.velocity = Vector3.ZERO
			_hand(m, {"pilot": 1, "lock": false, "heading": -m.global_basis.z, "move": Vector3.ZERO, "volley": 0, "cruise": false})
		var waking: bool = wakes and guarded and float(s.wake[i].t0) <= WakeStar.ASLEEP
		if waking:
			volley += int(fmod(t, 0.6) < DT)
			b.look_at(s.offset + at)
			_hand(b, {"pilot": 1, "lock": false, "heading": -b.global_basis.z, "move": Vector3.ZERO, "volley": volley, "cruise": false})
		if hunts:
			var goal: Vector3
			var glow: Array = s.wake.filter(func(w): return WakeStar.reach(w, ph.clock()) > 0.0)
			if m.ship_id in g.contacts[0]:
				goal = m.global_position
			elif not glow.is_empty() and not looked:
				goal = s.offset + glow[0].at
				looked = h.global_position.distance_to(goal) < 2000.0
			else:
				todo = todo.filter(func(p): return h.global_position.distance_to(p) > 700.0)
				if todo.is_empty():
					todo = s.pockets.map(func(p): return s.offset + p.pos)   # once more round
				goal = todo.reduce(func(x, y): return x if h.global_position.distance_to(x) < h.global_position.distance_to(y) else y)
			var by: float = h.global_position.distance_to(b.global_position) if guarded else INF
			# The miner is what he came for; the guard only while that one is out of reach.
			if not (m.ship_id in g.contacts[0] and d < 1000.0 and _fight(h, m) or by < 1000.0 and b.ship_id in g.contacts[0] and (d > 2500.0 or not m.ship_id in g.contacts[0]) and _fight(h, b)):
				var to: Vector3 = g.way_round(h, goal) - h.global_position
				_hand(h, {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-h.global_basis.z).dot(to.normalized()) > 0.6 and h.global_position.distance_to(goal) > h.velocity.length() * 1.2 + 300.0})
			if guarded and not waking:
				if not (by < 1200.0 and h.ship_id in g.contacts[1] and _fight(b, h)):   # stays between: a few hundred metres on the hunter's side
					var post: Vector3 = m.global_position + ((h.global_position - m.global_position).normalized() * 300.0 if told else Vector3(150, 40, 0))
					var bt: Vector3 = post - b.global_position
					_hand(b, {"pilot": 1, "lock": false, "heading": bt.normalized() if bt.length() > 60.0 else -b.global_basis.z, "move": Vector3(0, 0, -1) if bt.length() > 60.0 else Vector3.ZERO, "volley": 0, "cruise": bt.length() > b.velocity.length() * 1.2 + 400.0 and (-b.global_basis.z).dot(bt.normalized()) > 0.6})
		elif guarded and not waking:
			_hand(b, {})
		if OS.has_environment("TRACE") and int(t / DT) % 300 == 0 and hunts:
			print("  %.0f s: miner %.0f%%, hunter %.1f km off, hull %.0f%%, shot %.0f s ago%s" % [t, 100.0 * m.health_fraction(), d / 1000.0, 100.0 * h.health_fraction(), Defs.game_time() - float(h.get_meta("last_fire", -999.0)), "" if not guarded else "; guard %.1f km from him, hull %.0f%%, shot %.0f s ago" % [b.global_position.distance_to(h.global_position) / 1000.0, 100.0 * b.health_fraction(), Defs.game_time() - float(b.get_meta("last_fire", -999.0))]])
		await get_tree().physics_frame
		t += DT
	var have: float = aboard.call() - start if m.alive else 0.0
	print("WAKE BET" + (" NEAR GATE" if OS.get_environment("NEAR") == "1" else "") + " seed %d star %d try %s %s, %s: ore home %.0f, cut for %.0f s (%s), saw him after %.0f s, miner %s hull %.0f %%, hunter %s%s" % [int(g.data.seed), i, OS.get_environment("TRY"), "LIGHT x%s" % String.num(WakeStar.ore_k, 1) if light else "DARK", "guard " + who if who != "" else "alone", have, got if goes else t, why, saw, "lives" if m.alive else "LOST", 100.0 * m.health_fraction() if m.alive else 0.0, "none" if foe == "none" else "lives" if is_instance_valid(h) and h.alive else "LOST", "" if b == null else ", guard " + ("lives" if is_instance_valid(b) and b.alive else "LOST")] + ("" if not wakes else ", light after %.0f s" % shone))


## The bots' own fighting hand, and nothing else of theirs: left to itself a bot flew
## off on an errand of its team's in the middle of the fight (29 Dec).
func _fight(s: Node, foe: Node) -> bool:
	s.target_id = foe.ship_id
	var helm: Dictionary = BotBrain.think(s, "helm", rules.arena)
	if helm.is_empty():
		return false
	_hand(s, helm)
	return true


## Both marks: one mans the ship, the other keeps the bots' own errands off its helm.
func _hand(s: Node, helm: Dictionary) -> void:
	for k in ["dev_helm", "test_helm"]:
		if helm.is_empty():
			s.remove_meta(k)
		else:
			s.set_meta(k, helm)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(ships: Array, secs: float) -> void:
	for i in maxi(1, int(secs / DT)):
		for s in ships:
			s.velocity = Vector3.ZERO
		await get_tree().physics_frame


func _ship(s: Dictionary, local: Vector3, team: int, design: String) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	g.place(me, s.id, s.offset + local)
	return me


## --wake-look=DIR (needs a screen, no --spectate, --fixed-fps 20): the same view asleep
## and awake, a picture and the time of a frame each. env STAR, SPOTS=near,mid,far,in,rim,gate,map,steps.
func _look(s: Dictionary) -> void:
	var dir := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--wake-look="):
			dir = x.trim_prefix("--wake-look=")
	DirAccess.make_dir_recursive_absolute(dir)
	var ph: Node = g.phenomena
	var me: Node = rules.arena.ships.get(rules.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var i := int(OS.get_environment("STAR"))
	var w: Dictionary = s.wake[i]
	var gate: Vector3 = s.jumps.values()[0]
	for q: Vector3 in s.jumps.values():
		if q.distance_to(w.at) < gate.distance_to(w.at):
			gate = q
	g.place(me, int(s.id), s.offset + w.at + Vector3.UP * 3000.0)
	var out: Vector3 = (gate - w.at).normalized()
	var spots := {
		"near": [w.at + out.rotated(Vector3.UP, PI * 0.5) * 420.0, w.at],
		"mid": [w.at + out.rotated(Vector3.UP, PI * 0.5) * 750.0, w.at],
		"count": [w.at + out.rotated(Vector3.UP, PI * 0.5) * 420.0, w.at],
		"count2": [w.at + out.rotated(Vector3.UP, PI * 0.5) * 1000.0, w.at],
		"far": [w.at + out.rotated(Vector3.UP, PI * 0.5) * 5000.0, w.at],
		"in": [w.at + out * 3000.0 + Vector3.UP * 500.0, w.at],
		"rim": [w.at + out * WakeStar.light * 0.8 + Vector3.UP * 500.0, w.at - out * 20000.0],
		"out": [w.at + out * WakeStar.light * 0.6 + Vector3.UP * 500.0, w.at + out * 40000.0],
		"gate": [gate * 0.985 + Vector3.UP * 200.0, w.at],
		"high": [w.at + out * 10000.0 + Vector3.UP * 70000.0, w.at]}
	var want := OS.get_environment("SPOTS")
	if OS.get_environment("FLASH") != "":   # its waking and its falling asleep, frame by frame, for tools/wake_flash.sh (--fixed-fps 30)
		# FLASH=cloud: no star wakes; the ship flies out of the nebula at 400 m/s, and back in.
		var cloud := OS.get_environment("FLASH") == "cloud"
		var at: Array = spots["near" if cloud else OS.get_environment("FLASH")]
		var edge: Vector3 = w.at
		var away := out
		if cloud:
			var best := INF
			for k in 24:   # the nearest way out with 3 km of open space behind it
				var d := out.rotated(Vector3.UP, TAU * k / 24.0)
				var last := 0.0
				for x in range(0, 60000, 100):
					if GalaxyGen.cloud_at(s, w.at + d * x):
						last = x
					elif x - last > 3000.0:
						break
				if last < best:
					best = last
					away = d
			edge = w.at + away * best
			print("WAKE LOOK the cloud's edge is %.1f km from the star" % (best / 1000.0))
		# Names in space count (FogNames brings them softly), and so does the line of news.
		for part: Array in [["wake", -2.5, WakeStar.OPEN + 1.0], ["sleep", WakeStar.BURN - 3.0, WakeStar.BURN + WakeStar.SHUT + 1.0]]:
			w["t0"] = ph.clock() - part[1] + 1.6   # (first the fog closes, or opens)
			w["told"] = w.t0
			var n := 0
			var from: float = float(w.t0) + part[1]
			while ph.clock() - from < part[2] - part[1]:
				me.global_position = s.offset + at[0]
				me.velocity = Vector3.ZERO
				me.look_at(s.offset + at[1], Vector3.UP)
				me.hp = me.max_hp.duplicate()
				if cloud:
					w["t0"] = WakeStar.ASLEEP
					var fly := away * (1.0 if part[0] == "wake" else -1.0)
					me.global_position = s.offset + edge + fly * 400.0 * (ph.clock() - from - (part[2] - part[1]) * 0.5)
					me.look_at(me.global_position + fly, Vector3.UP)
				await RenderingServer.frame_post_draw
				if ph.clock() >= from:
					get_viewport().get_texture().get_image().save_jpg("%s/%s_%04d.jpg" % [dir, part[0], n], 0.95)
					n += 1
		return
	if want == "map":
		w["t0"] = ph.clock() - 30.0
		s.wake[1]["t0"] = ph.clock() + 7.0
		for k in 40:
			rules._hud.map_mode = 1
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/map.png" % dir)
		return
	if want == "shoot" or want == "sight":   # its name and the line of who fires at it; the call in its light
		var ctl: Node = rules.arena.controller
		var foe: Node = _ship(s, w.at + out * 8000.0, 1 - me.team, "Ranger") if want == "sight" else null
		w["t0"] = ph.clock() - 1.0 if foe else WakeStar.ASLEEP
		w["told"] = w.t0
		var from_t: float = ph.clock()
		var was := ""
		var volley := 0
		while ph.clock() - from_t < 16.0:
			me.global_position = s.offset + w.at + out.rotated(Vector3.UP, PI * 0.5) * 620.0
			me.velocity = Vector3.ZERO
			me.look_at(s.offset + (w.at if foe == null else w.at + out * 8000.0), Vector3.UP)
			if foe:
				foe.velocity = Vector3.ZERO
			elif ph.clock() - from_t > 3.0:
				volley += 1
				ctl.dev_input = {"pilot": 1, "lock": false, "heading": -me.global_basis.z, "move": Vector3.ZERO, "volley": volley / 8, "cruise": false}
			await RenderingServer.frame_post_draw
			var now: String = ctl._fx.volley_text() if foe == null else ctl.closing.line
			if ph.clock() - from_t > 2.0 and Clarity.you_rect.end.y * 720.0 / get_viewport().get_visible_rect().size.y > 200.0 and _bad == 0:   # beside the globe, never under the aim ring
				_check(false, "the YOU plate reaches down to %s at 1280" % Clarity.you_rect)
			if now != was or was == "" and ph.clock() - from_t > 2.5 and volley < 2:
				print("WAKE LOOK %.1f s: %s" % [ph.clock() - from_t, now])
				get_viewport().get_texture().get_image().save_png("%s/%s_%04.1f.png" % [dir, want, ph.clock() - from_t])
			was = now
		if foe == null:
			_check(g._flat_labels.any(func(l: Array) -> bool: return str(l[0]).begins_with("SLEEPING STAR")), "the star has its name at 620 m")
		print("WAKE LOOK %s %s, YOU plate %s" % [want, "PASS" if _bad == 0 else "FAIL", Clarity.you_rect])
		return
	if want == "steps":   # its waking, seen from near, in seconds from the flare
		for a: float in [-26.0, -21.0, -17.0, -12.0, -6.0, -1.0, 0.8, 2.4, 4.5, 280.0, 299.0, 300.4]:
			for k in 12:
				w["t0"] = ph.clock() - a
				w["told"] = w.t0
				me.global_position = s.offset + spots.near[0]
				me.velocity = Vector3.ZERO
				me.look_at(s.offset + w.at, Vector3.UP)
				me.hp = me.max_hp.duplicate()
				await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/step_%05.1f.png" % [dir, a + 20.0])
		return
	if want == "leave":   # a second before the flare, the ship turned and on its way (the sheet SLEEPING STARS, card 2)
		for far: float in [520.0, 700.0, 900.0]:
			for turn: float in [0.5, 0.75]:
				for k in 12:
					w["t0"] = ph.clock() + 1.0
					w["told"] = w.t0
					me.global_position = s.offset + w.at + out.rotated(Vector3.UP, PI * 0.5) * far
					me.look_at(s.offset + w.at, Vector3.UP)
					me.rotate(Vector3.UP, turn)
					me.velocity = Vector3.ZERO
					me.hp = me.max_hp.duplicate()
					await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("%s/leave_%d_%d.png" % [dir, int(far), int(turn * 100.0)])
		return
	for name_ in spots:
		if want != "" and not name_ in want.split(","):
			continue
		var took := {false: [], true: []}
		for turn in 2:
			for awake: bool in [false, true]:
				w["t0"] = ph.clock() + (9.0 if name_.begins_with("count") else -30.0) if awake else WakeStar.ASLEEP
				w["told"] = w.t0
				for k in SETTLE + 5:
					me.global_position = s.offset + spots[name_][0]
					me.velocity = Vector3.ZERO
					me.look_at(s.offset + spots[name_][1], Vector3.UP)
					me.hp = me.max_hp.duplicate()
					var t := Time.get_ticks_usec()
					await RenderingServer.frame_post_draw
					if k >= SETTLE:
						took[awake].append((Time.get_ticks_usec() - t) / 1000.0)
				if turn == 0:
					get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [dir, name_, "awake" if awake else "asleep"])
		for a: bool in took:
			took[a].sort()
		print("WAKE LOOK %s %s: asleep %d ms, awake %d ms" % [["low", "medium", "high"][Quality.level], name_, roundi(took[false][5]), roundi(took[true][5])])


## Share of the ball whose dust has given way at this heat: wake_star.gdshader reckoned
## here (its noise, its windings), so that rule and picture cannot drift apart unseen.
var _winds: Array = []
func _open_at(heat: float) -> float:
	if _winds.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 7741   # PhenomenaArt.cloud_noise
		var im: Array = []
		for z in 32:
			var b := PackedByteArray()
			b.resize(32 * 32 * 4)
			for i in b.size():
				b[i] = rng.randi() & 255
			im.append(Image.create_from_data(32, 32, false, Image.FORMAT_RGBA8, b))
		var tap := func(p: Vector3, c: int) -> float:
			var q := p * 32.0 - Vector3.ONE * 0.5
			var i := q.floor()
			var f := q - i
			var v := 0.0
			for k in 8:
				var o := Vector3(k & 1, (k >> 1) & 1, k >> 2)
				var n := i + o
				v += absf(1.0 - o.x - f.x) * absf(1.0 - o.y - f.y) * absf(1.0 - o.z - f.z) * im[posmod(int(n.z), 32)].get_pixel(posmod(int(n.x), 32), posmod(int(n.y), 32))[c]
			return v
		var ax := Vector3(0.309, 0.927, 0.211)
		for i in 4000:
			var y := 1.0 - 2.0 * (i + 0.5) / 4000.0
			var a := i * 2.39996
			var p := Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y))
			var h := p.dot(ax)
			var r := p - ax * h
			var slow: float = tap.call(p * 0.05 + Vector3.ONE * 0.31, 0)
			_winds.append(tap.call(r * 0.055 + ax * (h * 0.34 + slow * 0.14), 0) * 0.62 + tap.call(r * 0.13 + ax * (h * 0.95 + slow * 0.2) + Vector3.ONE * 0.17, 1) * 0.38)
	var g := lerpf(0.1, 0.475, heat / 0.35) if heat < 0.35 else lerpf(0.475, 0.95, (heat - 0.35) / 0.65)
	return _winds.map(func(n): return smoothstep(n - 0.05, n + 0.05, g)).reduce(func(x, y): return x + y, 0.0) / _winds.size()


## --wake-off: every ship lies nose first against a sleeping star, engines cold; after
## REACT s its pilot backs off (or turns round and goes): s from the start until it is
## CLEAR m off its skin, and how far it is after COUNT s.
const CLEAR := 20.0
func _off(s: Dictionary) -> void:
	var react := 3.0
	var worst := 0.0
	var who := ""
	var names: Array = DesignLib.names()
	var part := OS.get_environment("PART").split("/")
	for i in names.size():
		if part.size() == 2 and i % int(part[1]) != int(part[0]):
			continue
		var took := []
		var at_count := []
		for back: bool in [true, false]:
			var w: Dictionary = s.wake[0]
			var ship: Node = _ship(s, w.at + Vector3(0, 0, WakeStar.R + 400.0), 0, names[i])
			await get_tree().physics_frame
			var skin: float = WakeStar.R + ship.radius * 0.7
			ship.global_position = s.offset + w.at + Vector3(0, 0, skin + 1.0)
			ship.look_at(s.offset + w.at)
			ship.velocity = Vector3.ZERO
			var t := 0.0
			var off := 0.0
			var mark := -1.0
			while t < 60.0 and (off < CLEAR or mark < 0.0):
				var go := t >= react
				var helm := {"pilot": 1, "lock": false, "heading": Vector3(0, 0, -1) if back or not go else Vector3(0, 0, 1), "move": Vector3.ZERO if not go else Vector3(0, 0, 1) if back else Vector3(0, 0, -1), "volley": 0, "cruise": false}
				ship.set_meta("dev_helm", helm)
				ship.set_meta("test_helm", helm)
				await get_tree().physics_frame
				t += DT
				if not is_instance_valid(ship) or not ship.alive:
					break
				off = ship.global_position.distance_to(s.offset + w.at) - skin
				if t >= WakeStar.COUNT and mark < 0.0:
					mark = off
			took.append(t if off >= CLEAR else 99.0)
			at_count.append(roundi(mark))
			if is_instance_valid(ship) and ship.alive:
				g.phenomena._destroy(ship, "test", "test")
			await get_tree().physics_frame
		print("WAKE OFF %s: %d m off after %.1f s backing (%d m after %d s), %.1f s turning round (%d m)" % [names[i], roundi(CLEAR), took[0], at_count[0], roundi(WakeStar.COUNT), took[1], at_count[1]])
		if minf(took[0], took[1]) > worst:
			worst = minf(took[0], took[1])
			who = names[i]
	print("WAKE OFF slowest: %s, %.1f s" % [who, worst])
