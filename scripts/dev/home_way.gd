extends Node
## Bench: from every home's gate to its Outpost, SHIFT held, once straight at it and
## once as a pilot who follows the CLEAR WAY arrow when it shows. FAIL when the second
## takes over 3 minutes (vision, 29 Dec) or is the slower one by over a tenth.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --pirates=0 \
##   --no-bot-teams --seed=14 --home-way [--cross-ship=Ranger]

const MOST := 180.0
var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var ctl: Node = arena.get_node("Controller")
	var s: Node = arena.ships.get(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0)))
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cross-ship="):
			s = arena.ships[arena.spawn_ship_at(s.team, x.trim_prefix("--cross-ship="), {}, s.global_position + Vector3(0, 400, 0), 0.0, g.ship_system(s))]
	var bad := 0
	for sy: Dictionary in g.data.systems:
		for tm in sy.get("outposts", {}):
			for to in sy.jumps:
				var gate: Vector3 = sy.jumps[to]
				var goal: Vector3 = sy.offset + (sy.outposts[tm] as Vector3)
				var took := []
				var said := ""
				for follow in ([true] if OS.has_environment("ARROW_ONLY") else [false, true]):
					g.place(s, int(sy.id), sy.offset + gate - gate.normalized() * 850.0)
					s.velocity = Vector3.ZERO
					s.cruise_state = 0
					s.cruise = false
					s.look_at(goal, Vector3.UP)
					ClearWay.clear()
					var t := 0.0
					var aim := goal
					var up := 0.0
					while t < (400.0 if follow else 240.0) and s.global_position.distance_to(goal) > 3000.0:
						if follow:
							ClearWay.update(arena, s, null)
							if ClearWay.active:
								up += get_physics_process_delta_time()
								said = ClearWay.plate() if said == "" else said
								aim = ClearWay.point
							elif s.global_position.distance_to(aim) < 1500.0 or aim == goal:
								aim = goal
						var inp := {"pilot": 1, "lock": false, "heading": (aim - s.global_position).normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": s.global_position.distance_to(goal) > s.velocity.length() * 2.5}   # (lifts SHIFT in time)
						s.set_meta("dev_helm", inp)
						await get_tree().physics_frame
						t += get_physics_process_delta_time()
						if OS.has_environment("CROSS_TRACE") and int(t * 60.0) % 600 == 0:
							print("  %.0f s, %.0f m/s, %.0f km to go, arrow %s, %.0f km to its point" % [t, s.velocity.length(), s.global_position.distance_to(goal) / 1000.0, ClearWay.plate(), s.global_position.distance_to(aim) / 1000.0])
					took.append(t)
				if took.size() == 1:
					took.push_front(999.0)
				var ok: bool = took[1] <= MOST and took[1] <= took[0] * 1.1
				bad += int(not ok)
				print("HOME WAY %s seed %d %s (%s) gate %s, %.0f km: straight %.0f s, with the arrow %.0f s, '%s'" % ["ok  " if ok else "SLOW", int(g.data.seed), sy.name, sy.type, str(to), (sy.offset + gate).distance_to(goal) / 1000.0, took[0], took[1], said])
	get_tree().quit(int(bad > 0))
