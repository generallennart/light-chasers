extends Node
## Bench: from every home's gate to its Outpost, SHIFT held, once straight at it and
## once as a pilot who follows the CLEAR WAY arrow when it shows. FAIL when the second
## takes over 3 minutes (vision, 29 Dec) or is the slower one by over a tenth.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --pirates=0 \
##   --no-bot-teams --seed=14 --home-way [--cross-ship=Ranger] [--way-out]
## --at-edge: 60 s straight at it first, then the arrow from where that ended.
## --way-out: the other way, from the Outpost to the gate.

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
				var from: Vector3 = sy.offset + gate - gate.normalized() * 850.0
				if "--way-out" in OS.get_cmdline_user_args():
					from = goal + (gate + sy.offset - goal).normalized() * 600.0
					goal = sy.offset + gate
				var took := []
				var said := ""
				var edge: bool = "--at-edge" in OS.get_cmdline_user_args()
				for follow in ([true] if OS.has_environment("ARROW_ONLY") else [false, true]):
					g.place(s, int(sy.id), from)
					s.velocity = Vector3.ZERO
					s.cruise_state = 0
					s.cruise = false
					s.look_at(goal, Vector3.UP)
					ClearWay.clear()
					var t := 0.0
					var aim := goal
					var up := 0.0
					while t < (400.0 if follow else 240.0) and s.global_position.distance_to(goal) > 3000.0:
						if follow and not (edge and t < 60.0):
							ClearWay.update(arena, s, null)
							if ClearWay.active:
								up += get_physics_process_delta_time()
								said = ClearWay.plate() if said == "" else said
								aim = ClearWay.point
							else:
								aim = goal   # it goes when the goal lies free ahead
						var inp := {"pilot": 1, "lock": false, "heading": (aim - s.global_position).normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": s.global_position.distance_to(goal) > s.velocity.length() * 2.5}   # (lifts SHIFT in time)
						s.set_meta("dev_helm", inp)
						await get_tree().physics_frame
						t += get_physics_process_delta_time()
						if OS.has_environment("CROSS_TRACE") and int(t * 60.0) % (180 if follow and t > 60.0 or not edge else 600) == 0:
							print("  %.0f s, %.0f m/s, %.0f km to go, arrow %s, %.0f km to its point, dust on that line from %s, on the whole way %.2f, %.0f km from home, kind %s" % [t, s.velocity.length(), s.global_position.distance_to(goal) / 1000.0, ClearWay.plate(), s.global_position.distance_to(aim) / 1000.0, _dust_at(g, sy, s.global_position - sy.offset, aim - sy.offset), ClearWay.share_blocked(g) if ClearWay.active else 0.0, s.global_position.distance_to(from) / 1000.0, ClearWay.goal_kind])
					took.append(t)
				if took.size() == 1:
					took.push_front(999.0)
				var ok: bool = took[1] <= MOST and took[1] <= took[0] * 1.1
				bad += int(not ok)
				print("HOME WAY %s seed %d %s (%s) gate %s, %.0f km: straight %.0f s, with the arrow %.0f s, '%s'" % ["ok  " if ok else "SLOW", int(g.data.seed), sy.name, sy.type, str(to), from.distance_to(goal) / 1000.0, took[0], took[1], said])
	get_tree().quit(int(bad > 0))


## "none", or where on the line a -> b the first dust lies, km, and its share.
func _dust_at(g: Node, sy: Dictionary, a: Vector3, b: Vector3) -> String:
	var first := -1.0
	var n := 0
	for k in 200:
		if Phenomena.grit_at(sy, a.lerp(b, k / 199.0), g.phenomena.clock()):
			n += 1
			if first < 0.0:
				first = a.distance_to(b) * k / 199.0 / 1000.0
	return "none" if n == 0 else "%.1f km (%d of 200)" % [first, n]
