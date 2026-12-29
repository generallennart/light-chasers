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
	if "--wake-hunt" in OS.get_cmdline_user_args():   # (run it with --fixed-fps 20: three times as quick)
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
	var t := 0.0
	var volley := 0
	while float(w.t0) <= WakeStar.ASLEEP and t < 40.0:
		volley += int(fmod(t, 0.6) < 0.02)
		a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -a.global_basis.z, "move": Vector3.ZERO, "volley": volley, "cruise": false})
		await _hold([a, far, other], DT)
		t += DT
	a.remove_meta("dev_helm")
	_check(t < 15.0 and t > 6.0, "a Ranger's shots wake it in %.1f s (hurt %.0f)" % [t, w.hurt])
	print("  line: %s" % WakeStar.line(g, a))
	_check(WakeStar.line(g, a).begins_with("A STAR WAKES in"), "the count is told near it")
	var hull: float = a.health_fraction()
	await _hold([a, far, other], WakeStar.COUNT + WakeStar.OPEN + 1.0)
	_check(a.health_fraction() >= hull and Array(a.shield_arc_hp).all(func(x): return x < 5.0), "the flare took shields, no hull")
	_check(not GalaxyGen.cloud_at(s, w.at + Vector3(0, 0, 9000)) and g.sensor_range(a) >= 3000.0, "no fog in the light, sensors %d m" % g.sensor_range(a))
	_check(far.ship_id in g.contacts[0] and a.ship_id in g.contacts[1], "who is in the light is seen from everywhere")
	_check(not other.ship_id in g.contacts[0], "who is in the fog is not")
	print("  line: %s" % WakeStar.line(g, a))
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
				if m.ship_id in g.contacts[0] and d < 700.0:
					_hand(h, {})   # his own pilot shoots
				else:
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
