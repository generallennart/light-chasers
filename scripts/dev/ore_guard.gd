extends Node
## Guard: an orange dwarf's ore clusters (GalaxyGen._make_trio, vision 28 Dec):
## in one a ship shows only within 1.5 km at any speed, a shot or a mining laser
## shows it to all for 5 s with a mark on the map, the pilot's line says which,
## and all the rich ore lies in the three.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,rich,common --ore-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return s.features.any(func(f): return f.has("trio")))
	if list.is_empty():
		print("ORE GUARD FAIL: no ore clusters on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var f: Dictionary = s.features.filter(func(x): return x.has("trio"))[0]
	if "--ore-hunt" in OS.get_cmdline_user_args():
		await _hunt(s, f)
		get_tree().quit()
		return
	var each := [0, 0, 0]
	for p in s.pockets:
		var k := BeltField.trio_in(f, p.pos)
		if p.rich and k >= 0:
			each[k] += 1
	_check(each.min() > 0, "every cluster has rich fields: %s" % [each])
	var at: Vector3 = BeltField.trio_spots(f)[0]
	var a: Node = _ship(s, at + Vector3(0, 0, 3000), 0, "Dart")
	var b: Node = _ship(s, at, 1, "Dart")
	var id: int = b.ship_id
	await _hold([a, b], 1.5)
	_check(not id in g.contacts[0], "3 km off in the cluster it is unseen (sensors %d m)" % roundi(g.sensor_range(a)))
	_check(VoidSight.line(g, rules, b) == "", "its line claims nothing: '%s'" % VoidSight.line(g, rules, b))
	g.place(a, s.id, s.offset + at + Vector3(0, 0, 1300))
	await _hold([a, b], 1.5)
	_check(id in g.contacts[0], "1.3 km off it is seen")
	_check(VoidSight.line(g, rules, b).begins_with("SEEN by BLUE "), "and its pilot reads who has it: '%s'" % VoidSight.line(g, rules, b))
	for way: Array in [["last_fire", "SEEN BY ALL · you fired, "], ["last_mine", "SEEN BY ALL · your mining laser, "]]:
		g.place(a, s.id, s.offset + at + Vector3(0, 0, 3000))
		await _hold([a, b], 7.0)
		_check(not id in g.contacts[0] and not g.void_marks.has(id), "3 km off and silent: unseen, no mark")
		b.set_meta(way[0], Defs.game_time())
		await _hold([a, b], 1.2)
		_check(id in g.contacts[0], "%s shows it 3 km off" % way[0])
		_check(g.void_marks.has(id), "and leaves a mark for all")
		_check(VoidSight.line(g, rules, b).begins_with(way[1]), "told: '%s'" % VoidSight.line(g, rules, b))
		await _hold([a, b], 5.0)
		_check(not id in g.contacts[0], "5 s later it is unseen again")
	# Whoever cruises shows from farther off (vision 29 Dec), here and in any other cover.
	var slow := VoidSight.reach(g, b)
	b.cruise_state = 2
	_check(slow == VoidSight.ORE_SIGHT and VoidSight.reach(g, b) == VoidSight.CRUISE_SEEN, "cruising it shows from %d m, not %d" % [VoidSight.reach(g, b), slow])
	b.cruise_state = 0
	# A full hold rests the mining lasers, so the miner is hidden again.
	var rich: Array = s.pockets.filter(func(p): return p.rich and BeltField.trio_in(f, p.pos) >= 0)
	var m: Node = _ship(s, rich[0].pos + Vector3(0, 60, 0), 1, "Gleaner")
	m.set_meta("lab_crew", "hostile")
	var econ: Node = g.arena.economy
	var near := -1
	for k in g.arena.rocks.size():
		if econ.asteroids.minable(k) and Economy.same_sys(int(s.id), econ.rock_sys(k)) and (near < 0 or g.arena.rocks[k][0].distance_to(m.global_position) < g.arena.rocks[near][0].distance_to(m.global_position)):
			near = k
	var rk: Array = g.arena.rocks[near]
	g.place(m, s.id, rk[0] + Vector3(0, float(rk[1]) + 40.0, 0))
	m.look_at(rk[0], Vector3.RIGHT)
	await _hold([a, m], 3.0)
	_check(VoidSight.by_laser(g, m) and VoidSight.shot_left(g, m) > 4.0, "a miner at work shows (%.1f s)" % VoidSight.shot_left(g, m))
	econ.store().put(m, "ferrite_ore", 1.0e5)
	m.set_meta("hold_full", true)
	await _hold([a, m], VoidSight.SHOT + 1.0)
	_check(econ.hold_full(m) and VoidSight.shot_left(g, m) <= 0.0, "its hold full, the laser rests and it is hidden again")
	# Outside the rock nothing hides it.
	var out: Vector3 = at * (1.0 + (float(f.trio.r) + 3000.0) / at.length())
	g.place(b, s.id, s.offset + out)
	g.place(a, s.id, s.offset + out + Vector3(0, 0, 2000))
	await _hold([a, b], 1.5)
	_check(id in g.contacts[0] or g.phenomena.sight_limit(b.global_position, int(s.id)) < 2000.0, "outside the cluster it is seen 2 km off")
	# On arrival its name comes first, until a danger is the nearer thing on the course.
	var ore := PhenomenaArt.ORE_LINE
	var gas := "GAS GIANT · crushing deep inside"
	var on := Vector3.FORWARD
	_check(Galaxy.first_danger([[gas, Vector3(20000, 0, 0)], [ore, on * 80000.0]], Vector3.ZERO, Vector3.ZERO) == ore, "standing still the cluster has the name")
	_check(Galaxy.first_danger([[gas, on * 20000.0], [ore, on * 80000.0]], Vector3.ZERO, on * 500.0) == gas, "a nearer danger on the course takes it")
	_check(Galaxy.first_danger([[gas, on * 40000.0], [ore, on * 20000.0]], Vector3.ZERO, on * 500.0) == ore, "a danger behind the cluster does not")
	_check(Galaxy.first_danger([[gas, Vector3(20000, 0, 0)]], Vector3.ZERO, Vector3.ZERO) == gas, "without clusters all is as before")
	print("ORE GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


## --ore-hunt: a Gleaner cuts rich ore, a Ranger cruises at its mark from 11 km
## off. The miner leaves REACT s after the closing line, away from the hunter with
## SHIFT held, or goes on cutting. Vision's mark: who leaves gets away more often
## than not, who stays does not. Two hunts at a time, far apart.
static var REACT: float = float(OS.get_environment("REACT")) if OS.has_environment("REACT") else 2.0
const GUNS := 640.0     # m: a Ranger's guns reach
## env: HUNTER, ORE_ONE=cluster, ONLY=leaves|stays; REAL=1: his bot pilot shoots once
## he is near, away = alive in the end; SECOND=Ranger: that ship is with the miner and
## goes for him when he is told. The trial switches: VoidSight.
func _hunt(s: Dictionary, f: Dictionary) -> void:
	var ONLY := OS.get_environment("ONLY")
	var REAL := OS.get_environment("REAL") == "1"
	var SECOND := OS.get_environment("SECOND")
	var g: Node = rules.galaxy
	var spots: Array = []
	for k in 3:
		for p in s.pockets:
			if p.rich and BeltField.trio_in(f, p.pos) == k:
				spots.append(p.pos)
				break
	# FRIEND=Ranger: one of the miner's team comes from 1.2 km, FRIEND_S seconds after the hunter's first shot.
	var FRIEND := OS.get_environment("FRIEND")
	var FRIEND_S := float(OS.get_environment("FRIEND_S"))
	var got := {true: 0, false: 0}
	var n := {true: 0, false: 0}
	for k in ([int(OS.get_environment("ORE_ONE"))] if OS.has_environment("ORE_ONE") else range(spots.size())):
		for ang: float in (Array(OS.get_environment("ANG").split(",")).map(func(x): return float(x)) if OS.has_environment("ANG") else [0.0, 1.26, 2.51, 3.77, 5.03]):
			for leaves: bool in ([true] if ONLY == "leaves" else [false] if ONLY == "stays" else [true, false]):
				var from: Vector3 = spots[k] + Vector3(cos(ang), 0.02, sin(ang)) * 11000.0
				for i in 40:   # never in a rock
					if g.arena.rocks.all(func(r): return r[0].distance_to(s.offset + from) > float(r[1]) + 150.0):
						break
					from = spots[k] + (from - spots[k]).rotated(Vector3.UP, 0.05)
				var a: Node = _ship(s, from, 0, OS.get_environment("HUNTER") if OS.has_environment("HUNTER") else "Ranger")
				var m: Node = _ship(s, spots[k] + Vector3(0, 60, 0), 1, OS.get_environment("MINER") if OS.has_environment("MINER") else "Gleaner")
				var b: Node = _ship(s, spots[k] + Vector3(120, 60, 0), 1, SECOND) if SECOND != "" else null
				if OS.has_environment("TOUGH"):   # its reactor and cockpit stand TOUGH times the hits: what a plate in front of them would buy
					for i in m.types.size():
						if m.types[i] in Defs.BRAINS or Defs.MODULES[m.types[i]].has("power_out"):
							m.hp[i] *= float(OS.get_environment("TOUGH"))
				var all := [a, m] + ([b] if b else [])
				for x in all:
					x.set_meta("lab_crew", "hostile")
				if b:
					b.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -b.global_basis.z, "move": Vector3.ZERO, "volley": 0, "cruise": false})
				a.look_at(m.global_position, Vector3.UP)
				var watch := Closing.new()
				var told := -1.0
				var at := 0.0
				var off := 0.0
				var t := 0.0
				var least := INF
				var under := 0.0     # s in the guns' reach
				var know: Vector3 = m.global_position
				var mark := 0.0
				var pause := 0.0     # the hunter lifts SHIFT when his cruise breaks off and presses again: then it boosts (QA, 29 Dec)
				var flew := false
				var shot := -1.0     # the hunter's first shot, and the miner's first hit
				var hit := -1.0
				var whole: float = m.health_fraction()
				var friend: Node = null
				var way: Vector3 = -m.global_basis.z
				while t < (500.0 if VoidSight.NO_CRUISE else 130.0 if not REAL else 100.0 if told < 0.0 else told + 150.0) and (under < 5.0 or REAL) and a.alive and m.alive:
					var d: float = a.global_position.distance_to(m.global_position)
					least = minf(least, d)
					under += 1.0 / 60.0 if d < GUNS else 0.0
					if told < 0.0 and watch.step(g.arena, m, 1.0 / 60.0) == "new":
						told = t
						at = d
						off = a.velocity.length()
					if shot < 0.0 and Defs.game_time() - float(a.get_meta("last_fire", -100.0)) < 0.5:
						shot = t
					if hit < 0.0 and m.health_fraction() < whole - 0.001:
						hit = t
					if FRIEND != "" and friend == null and shot >= 0.0 and t >= shot + FRIEND_S:
						friend = _ship(s, m.global_position - s.offset + (m.global_position - a.global_position).normalized() * 1200.0 + Vector3(0, 200, 0), 1, FRIEND)
						friend.set_meta("lab_crew", "hostile")
						all.append(friend)
					var goes: bool = leaves and told >= 0.0 and t > told + REACT
					if not goes:
						m.set_meta("last_mine", Defs.game_time())
						m.velocity = Vector3.ZERO
					else:
						way = (m.global_position - a.global_position).normalized() if m.ship_id in g.contacts[0] or t < told + REACT + 0.1 else way
					m.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": way, "move": Vector3(0, 0, -1) if goes else Vector3.ZERO, "volley": 0, "cruise": goes and (-m.global_basis.z).dot(way) > 0.6})
					if m.ship_id in g.contacts[0]:
						know = m.global_position + m.velocity * 0.5
					elif VoidSight.loud(g, m) != "" and t > mark:
						mark = t + VoidSight.MARK
						know = m.global_position
					var to: Vector3 = know - a.global_position
					pause = 0.4 if flew and int(a.cruise_state) != 2 else maxf(0.0, pause - 1.0 / 60.0)
					flew = int(a.cruise_state) == 2
					if b and told >= 0.0 and t > told + REACT:
						b.remove_meta("dev_helm")   # its own pilot goes for him
					if REAL and (d < 1200.0 or b and b.alive and b.global_position.distance_to(a.global_position) < 1200.0):
						a.remove_meta("dev_helm")
					else:
						a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1) if to.length() > 300.0 else Vector3.ZERO, "volley": 0, "cruise": pause <= 0.0 and to.length() > 300.0 and (-a.global_basis.z).dot(to.normalized()) > 0.9})
					if OS.has_environment("CROSS_TRACE") and int(t * 60.0) % 120 == 0:
						print("  %.0f s: %.0f m apart, hunter %.0f m/s (cruise %d), miner %.0f m/s (cruise %d), sees %s / %s" % [t, d, a.velocity.length(), a.cruise_state, m.velocity.length(), m.cruise_state, m.ship_id in g.contacts[0], a.ship_id in g.contacts[1]])
					if (told < 0.0 and t > (300.0 if VoidSight.NO_CRUISE else 60.0) and d > 7000.0) or (told >= 0.0 and t > told + 20.0 and d > 7000.0):
						break
					await get_tree().physics_frame
					t += 1.0 / 60.0
				if REAL and OS.has_environment("PARTS") and is_instance_valid(m):
					print("ORE HUNT its parts at the end: %s" % str(range(m.types.size()).filter(func(i): return m.hp[i] <= 0.0 and not m.types[i] in ["hull"]).map(func(i): return m.types[i])))
				var met := least < 3000.0 or told >= 0.0   # (one that started in rock and never came does not count)
				n[leaves] += int(met)
				var safe: bool = m.alive and (under < 5.0 or REAL)
				got[leaves] += int(met and safe)
				print("ORE HUNT cluster %d from %.0f deg, %s: told at %.0f m (hunter %.0f m/s), nearest %.0f m, %s after %.0f s%s" % [k, rad_to_deg(ang), "leaves" if leaves else "stays", at, off, least, "never came" if not met else "away" if safe else "CAUGHT", t, "" if not REAL else ", hunter %s, miner's hull %.0f %%, in his reach %.0f s" % ["lives" if a.alive else "LOST", 100.0 * m.health_fraction(), under]]
					+ ("" if not REAL else ", first shot %.0f s, first hit %.0f s, friend %s" % [shot, hit, "none" if friend == null else "lives" if friend.alive else "LOST"]))
				for x in all:
					if is_instance_valid(x):
						x.queue_free()
				await _hold([], 0.5)   # gone before the next two meet
	print("ORE HUNT seed %d (heard %.0f m, by time %s, no cruise %s, real %s, second %s): who leaves gets away %d of %d, who stays %d of %d" % [int(g.data.seed), VoidSight.HEAR_M, VoidSight.BY_TIME, VoidSight.NO_CRUISE, REAL, SECOND, got[true], n[true], got[false], n[false]])


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(ships: Array, secs: float) -> void:
	for i in int(secs * 60.0):
		for s in ships:
			s.velocity = Vector3.ZERO
		await get_tree().physics_frame


func _ship(s: Dictionary, local: Vector3, team: int, design: String) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, s.offset + local)
	return me
