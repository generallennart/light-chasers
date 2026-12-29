extends Node
## Bench: the whole way from the own Outpost's dock to the enemy's Outpost, by the
## second, as a pilot who holds SHIFT, follows CLEAR WAY and jumps with a full tank.
## Mark (vision, 29 Dec 2026): 4 minutes for a frigate over two jumps, 90 s for each more.
## godot --headless --fixed-fps 20 --path . -- --offline --galaxy --pirates=0 \
##   --no-bot-teams --seed=3 --way-time=Vanguard [--systems=3]
const END := 1500.0   # m before the enemy Outpost: its guns reach that far
const LIMIT := 900.0
var arena: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = arena.galaxy
	var rules: Node = arena.match_rules
	var design := "Vanguard"
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--way-time="):
			design = x.trim_prefix("--way-time=")
	if "--way-legs" in OS.get_cmdline_user_args():
		_legs(g, rules)
		get_tree().quit(0)
		return
	if "--way-paper" in OS.get_cmdline_user_args():
		_paper(g, rules)
		get_tree().quit(0)
		return
	ClearWay.early = not "--no-early-way" in OS.get_cmdline_user_args()
	if "--way-from-mid" in OS.get_cmdline_user_args():
		var ms: int = g.route(g.ship_system(rules.home_base(0)), g.ship_system(rules.home_base(1)))[0]
		var my: Dictionary = g.system(ms)
		while not ClearWay.build(g, ms, my, 0.0, 1000.0):
			pass
		for f in my.features:
			if f.kind == "soot":
				print("SOOT ", f.keys(), " pos ", f.get("pos"), " motion ", f.get("motion"), " at 0 ", GalaxyGen.feature_pos(f, 0.0), " at 600 ", GalaxyGen.feature_pos(f, 600.0))
		var gt: Vector3 = my.jumps[g.route(ms, g.ship_system(rules.home_base(1)))[0]]
		for a: Vector3 in [Vector3(190, 0, -27), Vector3(228, 0, -64), Vector3(199, 0, -35)]:
			var w := ClearWay.way(g, ms, my, a * 1000.0, gt * Vector3(1, 0, 1), 0.0)
			print("WAY ", w.map(func(q): return (q / 1000.0).round()), " round %.0f straight %.0f leads %s held %s" % [_run(g, ms, my, w)[0], _run(g, ms, my, [w[0], w[-1]])[0], ClearWay.leads(g, ms, my, w), _run(g, ms, my, w)[1]])
		get_tree().quit(0)
		return
	ClearWay.BUILD_MS *= 3.0   # 20 steps a second here, 60 frames in the game
	var over := 0
	for team in (rules.teams if "--ways-all" in OS.get_cmdline_user_args() else 1):
		var home: Node = rules.home_base(team)
		var foe: Node = rules.home_base((team + 1) % rules.teams)
		var end_sys: int = g.ship_system(foe)
		var hs: int = g.ship_system(home)
		var goal0: Vector3 = _first_goal(g, hs, end_sys, foe)
		var out: Vector3 = (goal0 - home.global_position) * Vector3(1, 0, 1)
		var at: Vector3 = home.global_position + out.normalized() * (home.radius + 120.0)
		var s: Node = arena.ships[arena.spawn_ship_at(team, design, rules.with_jump_drive(DesignLib.get_design(design)), at, 0.0, hs)]
		s.look_at(at - out.normalized() * 100.0, Vector3.UP)   # docked: the nose still at the Outpost
		await get_tree().physics_frame
		if arena.get("economy") != null:
			arena.economy.jumps_left[s.ship_id] = 9   # a full tank
		var parts: Array = []   # [what, seconds]
		var add := func(what: String, dt: float) -> void:
			if parts.is_empty() or parts[-1][0] != what:
				parts.append([what, 0.0])
			parts[-1][1] += dt
		var jumps := 0
		var slowest := 0   # us ClearWay.update took at most, and how often over 3 ms
		var over_3 := 0
		var t := 0.0
		var cruised := false
		var aim := Vector3.INF
		var pressed := -1.0
		ClearWay.clear()
		for x in OS.get_cmdline_user_args():
			if x.begins_with("--way-at="):   # already so far on the straight line to the first gate, and stopped (crew, 29 Dec)
				s.global_position = home.global_position.lerp(goal0, float(x.trim_prefix("--way-at=")))
				s.look_at(goal0, Vector3.UP)
			if x.begins_with("--way-put="):   # x,z in km, vx, vz in km/s, in the first system between
				var q := x.trim_prefix("--way-put=").split_floats(",")
				var ps: int = g.route(hs, end_sys)[0]
				g.place(s, ps, g.system(ps).offset + Vector3(q[0], 0, q[1]) * 1000.0)
				s.velocity = Vector3(q[2], 0, q[3]) * 1000.0
				s.look_at(s.global_position + s.velocity, Vector3.UP)
		while t < LIMIT and s.alive:
			var here: int = g.ship_system(s)
			var goal: Vector3 = _first_goal(g, here, end_sys, foe)
			var d: float = s.global_position.distance_to(goal)
			if here == end_sys and d < END + foe.radius:
				break
			var us := Time.get_ticks_usec()
			ClearWay.update(arena, s, null)
			us = Time.get_ticks_usec() - us
			slowest = maxi(slowest, us)
			over_3 += int(us > 3000)
			if ClearWay.active:
				aim = ClearWay.point
			else:
				aim = goal   # no arrow: at the gate or the Outpost itself
			var v: float = s.velocity.length()
			var last: bool = here == end_sys
			var near: float = END if last else Galaxy.JUMP_RANGE
			var fast: bool = d - near * 0.6 > v * 1.6
			var inp := {"pilot": 1, "lock": false, "heading": (aim - s.global_position).normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": fast, "jump": s._jump_seen}
			if not last and d < Galaxy.JUMP_RANGE * 0.95:
				inp.move = Vector3.ZERO
				inp.cruise = false
				if s.jump_charge <= 0.0 and t - pressed > 2.0:
					inp.jump = s._jump_seen + 1
					pressed = t
			s.set_meta("dev_helm", inp)
			await get_tree().physics_frame
			var dt := get_physics_process_delta_time()
			t += dt
			var now: int = g.ship_system(s)
			if now != here:
				jumps += 1
				cruised = false
				aim = Vector3.INF
				ClearWay.clear()
			var what := "charging the jump" if s.jump_charge > 0.0 else "cruise" if s.cruise_state == 2 else "at the gate" if not last and d < 3000.0 else "last metres" if last and d < 4000.0 else "held" if cruised else "turn and start"
			cruised = cruised or s.cruise_state == 2
			if OS.has_environment("WAY_FINE") and int(t) != int(t - dt):
				var o: Vector3 = g.system(now).offset
				print("f %.0f led %s off_t %.1f no_way %s nose %s at %s v %s active %s goal %s path %s" % [t, str(((ClearWay._led - o) / 1000.0).round()) + " %.0f" % (Defs.game_time() - ClearWay._led_at), ClearWay._off_t, ClearWay.no_way, (-s.global_basis.z).snappedf(0.1), ((s.global_position - o) / 1000.0).round(), (s.velocity / 1000.0).round(), str(ClearWay.active) + " " + ClearWay.kind + " in " + str(ClearWay.inside) + " soot " + str(Phenomena.soot_in(g.system(now), s.global_position - o, 0.0)), ((ClearWay.goal - o) / 1000.0).round(), ClearWay.path.map(func(q): return ((q - o) / 1000.0).round())])
			if OS.has_environment("WAY_TRACE") and int(t / 10.0) != int((t - dt) / 10.0):
				print("  t %.0f in %d, %.1f km to go, %.0f m/s, %s, aim %.1f km, arrow '%s', note '%s', charge %.1f" % [t, now, d / 1000.0, v, what, s.global_position.distance_to(aim) / 1000.0 if aim != Vector3.INF else -1.0, ClearWay.plate(), s.jump_note, s.jump_charge])
				var loc: Vector3 = s.global_position - g.system(now).offset
				var z: Array = g.hazard_volumes(now).map(func(q): return [snappedf(((q[0] as Vector3).distance_to(s.global_position) - q[1]) / 1000.0, 0.1), q[2], snappedf(q[1] / 1000.0, 0.1)])
				z.sort_custom(func(x, y): return x[0] < y[0])
				print("     nearest ", z.slice(0, 2), " goal at ", ((goal - g.system(now).offset) / 1000.0).round())
				print("     held by: shadow '%s' cloud %s belt %.2f band %s, paper mult %.0f, flown mult %.0f, at %s" % [g.phenomena.shadow_why(s.global_position, now), GalaxyGen.cloud_at(g.system(now), loc), g.belts.crawl_at(now, loc), g.belts.in_band(now, loc, 1500.0), g.cruise_speed_at(now, g.system(now), s.global_position, 30.0)[0], s.velocity.length() / 22.0, (loc / 1000.0).round()])
			add.call(what + (" %d" % jumps), dt)
		var links: int = g.route(hs, end_sys).size()
		var most := 240.0 + 90.0 * maxi(links - 2, 0)
		var ok: bool = t <= most
		over += int(not ok)
		var sums := {}
		for q in parts:
			sums[q[0]] = float(sums.get(q[0], 0.0)) + float(q[1])
		print("WAY TIME %s seed %d team %d %s, %d jumps: %.0f s (mark %.0f) | %s | jump '%s'" % ["ok  " if ok else "OVER", int(g.data.seed), team, design, links, t, most, ", ".join(sums.keys().map(func(k): return "%s %.0f" % [k, sums[k]])), s.jump_note])
		print("  the arrow's step: %.1f ms at most, over 3 ms %d times" % [slowest / 1000.0, over_3])
		arena.ships.erase(s.ship_id)
		s.queue_free()
	print("WAY TIME DONE seed %d: %d over" % [int(g.data.seed), over])
	get_tree().quit(0)


func _first_goal(g: Node, here: int, end_sys: int, foe: Node) -> Vector3:
	if here == end_sys:
		return foe.global_position
	return g.jump_point(here, g.route(here, end_sys)[0])


## The same way on paper: per leg the seconds by Galaxy.cruise_speed_at along CLEAR
## WAY, or straight on where that is quicker, and what held the cruise how long.
func _paper(g: Node, rules: Node) -> void:
	var a_sys: int = g.ship_system(rules.home_base(0))
	var b_sys: int = g.ship_system(rules.home_base(1))
	var way: Array = [a_sys] + g.route(a_sys, b_sys)
	var all := 0.0
	var said := []
	for i in way.size():
		var sy: Dictionary = g.system(way[i])
		var a: Vector3 = rules.home_base(0).global_position - sy.offset if i == 0 else sy.jumps[way[i - 1]]
		var b: Vector3 = rules.home_base(1).global_position - sy.offset if i == way.size() - 1 else sy.jumps[way[i + 1]]
		while not ClearWay.build(g, way[i], sy, 0.0, 1000.0):
			pass
		var flat := Vector3(1, 0, 1)
		var us := [Time.get_ticks_usec()]
		ClearWay._first_held(g, way[i], sy, a * flat, b * flat)
		us.append(Time.get_ticks_usec())
		ClearWay._route(g, way[i], sy, a * flat, b * flat, 0.0)
		us.append(Time.get_ticks_usec())
		print("STEP %s: what lies ahead %.1f ms, the route %.1f ms" % [sy.type, (us[1] - us[0]) / 1000.0, (us[2] - us[1]) / 1000.0])
		var round_: Array = _run(g, way[i], sy, ClearWay.way(g, way[i], sy, a * flat, b * flat, 0.0))
		var on: Array = _run(g, way[i], sy, [a, b])
		var best: Array = round_ if round_[0] < on[0] or on[2] else on
		var open: float = _run(g, way[i], sy, [a, b], true)[0]
		all += best[0]
		var held: Dictionary = best[1]
		said.append("%s R%.0f %.0f km %.0f s (round %.0f, straight %.0f), open %.0f, %s" % [sy.type, GalaxyGen.radius_of(sy) / 1000.0, a.distance_to(b) / 1000.0, best[0], round_[0], on[0], open, " ".join(held.keys().map(func(k): return "%s %.0f" % [k, held[k]]))])
	print("WAY PAPER seed %d %d jumps %.0f s | %s" % [int(g.data.seed), way.size() - 1, all + 13.0 * (way.size() - 1), " | ".join(said)])


func _run(g: Node, sid: int, sy: Dictionary, pts: Array, open := false) -> Array:
	var held := {}
	var v := 176.0
	var pulse := 0.0
	var t := 6.0   # turning round and the first seconds
	var dust := false
	for i in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var d := a.distance_to(pts[i])
		var x := 0.0
		while x < d:
			var p := a.lerp(pts[i], x / d)
			var m: Array = g.cruise_speed_at(sid, sy, sy.offset + p, pulse)
			if open:
				var k := clampf((pulse - g.PULSE_SPOOL) / g.PULSE_RAMP, 0.0, 1.0)
				var q := lerpf(g.CRUISE_MULT, g.PULSE_MULT, k * k)
				var k2 := clampf((pulse - g.PULSE_SPOOL - g.PULSE_RAMP - g.LONG_DELAY) / g.LONG_RAMP, 0.0, 1.0)
				if k2 > 0.0:
					q = lerpf(q, g.LONG_MULT * maxf(1.0, GalaxyGen.radius_of(sy) / g.LONG_REF), k2 * k2)
				m = [q * Space.of(str(sy.type)), pulse]
			elif m[1] < pulse or m[0] < 1.01:
				var why := "dust" if Phenomena.grit_at(sy, p, 0.0) else str(g.phenomena.shadow_why(sy.offset + p, sid))
				if why == "":
					why = "belt" if g.belts and (g.belts.crawl_at(sid, p) != 1.0 or g.belts.in_band(sid, p, 1500.0)) else "cloud" if GalaxyGen.cloud_at(sy, p) else "other"
				else:
					why = why if why == "dust" else "shadow_" + why
				dust = dust or why == "dust"
				held[why] = float(held.get(why, 0.0)) + 1.0
			pulse = float(m[1]) + 1.0
			v += (float(m[0]) * 22.0 - v) * 0.31
			x += maxf(v, 22.0)
			t += 1.0
			if t > 900.0:
				return [t, held, dust]
	return [t, held, dust]


## --way-legs: from places over the whole system at several heights, does the arrow's
## first leg run into dust (a cruise stops at it)? Crew's flight on map 5, 29 Dec.
func _legs(g: Node, rules: Node) -> void:
	var rng := RandomNumberGenerator.new()
	for team in 2:
		var home: Node = rules.home_base(team)
		var sid: int = g.ship_system(home)
		var sy: Dictionary = g.system(sid)
		var R := GalaxyGen.radius_of(sy)
		while not ClearWay.build(g, sid, sy, 0.0, 1000.0):
			pass
		for h in [0.0, 3000.0, 6000.0, 9000.0, 14000.0]:
			if h > R * 0.09:
				continue
			rng.seed = 5
			var n := 0
			var bad := 0
			var said := ""
			for k in 400:
				var a := Vector3(R * sqrt(rng.randf()), 0, 0).rotated(Vector3.UP, rng.randf() * TAU)
				a.y = h
				if Phenomena.grit_at(sy, a, 0.0) or GalaxyGen.cloud_at(sy, a) or a.length() < R * 0.3:
					continue
				for to in sy.jumps:
					var b: Vector3 = sy.jumps[to] * Vector3(1, 0, 1)
					var p := ClearWay._route(g, sid, sy, a, b, 0.0)
					n += 1
					for q in 100:
						var at: Vector3 = a.lerp(p[1], q / 100.0)
						if Phenomena.grit_at(sy, at, 0.0):
							bad += 1
							if said == "":
								said = "from %s to %s, dust after %.0f km" % [(a / 1000.0).round(), ((p[1] as Vector3) / 1000.0).round(), a.distance_to(at) / 1000.0]
							break
			print("LEGS seed %d %s height %.0f km: %d of %d first legs run into dust; %s" % [int(g.data.seed), sy.type, h / 1000.0, bad, n, said])
