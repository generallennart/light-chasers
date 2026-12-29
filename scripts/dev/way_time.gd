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
	var over := 0
	for team in rules.teams:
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
		for i in s.types.size():   # a full tank
			s.fuel = maxf(s.fuel, 999.0) if "fuel" in s else 0.0
		var parts: Array = []   # [what, seconds]
		var add := func(what: String, dt: float) -> void:
			if parts.is_empty() or parts[-1][0] != what:
				parts.append([what, 0.0])
			parts[-1][1] += dt
		var jumps := 0
		var t := 0.0
		var cruised := false
		var aim := Vector3.INF
		var pressed := -1.0
		ClearWay.clear()
		while t < LIMIT and s.alive:
			var here: int = g.ship_system(s)
			var goal: Vector3 = _first_goal(g, here, end_sys, foe)
			var d: float = s.global_position.distance_to(goal)
			if here == end_sys and d < END + foe.radius:
				break
			ClearWay.update(arena, s, null)
			if ClearWay.active:
				aim = ClearWay.point
			elif aim == Vector3.INF or s.global_position.distance_to(aim) < 1500.0 or aim.distance_to(goal) < 5000.0:
				aim = goal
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
			add.call(what + (" %d" % jumps), dt)
		var links: int = g.route(hs, end_sys).size()
		var most := 240.0 + 90.0 * maxi(links - 2, 0)
		var ok: bool = t <= most
		over += int(not ok)
		var sums := {}
		for q in parts:
			sums[q[0]] = float(sums.get(q[0], 0.0)) + float(q[1])
		var km := 0.0
		print("WAY TIME %s seed %d team %d %s, %d jumps: %.0f s (mark %.0f) | %s | jump '%s'" % ["ok  " if ok else "OVER", int(g.data.seed), team, design, links, t, most, ", ".join(sums.keys().map(func(k): return "%s %.0f" % [k, sums[k]])), s.jump_note])
		if team == 0 or "--ways-both" in OS.get_cmdline_user_args():
			arena.ships.erase(s.ship_id)
			s.queue_free()
	print("WAY TIME DONE seed %d: %d over" % [int(g.data.seed), over])
	get_tree().quit(0)


func _first_goal(g: Node, here: int, end_sys: int, foe: Node) -> Vector3:
	if here == end_sys:
		return foe.global_position
	return g.jump_point(here, g.route(here, end_sys)[0])
