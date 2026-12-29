extends Node
const HomeMarks := preload("res://scripts/galaxy/home_marks.gd")
## Dev: how long a Dart flown by a bot needs in every team's home, from its
## Outpost to each gate and back, all at once. One HOME line per leg, with the
## straight way and the system's radius: what the formula in home_marks.gd is fitted to. --home-each=N ships
## fly each leg from places a little apart: one flight alone differs by a fifth.
##   --offline --galaxy --spectate --pirates=0 --seed=N [--teams=4] --home-times [--home-each=5]

const LIMIT := 300.0
const ARRIVE := 3000.0

var arena: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(3.0).timeout
	var rules: Node = arena.match_rules
	var g: Node = arena.galaxy
	arena.economy.team_bots_on = false
	arena.economy.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not rules.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var each := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--home-each="):
			each = maxi(1, int(a.get_slice("=", 1)))
	var legs := []
	for s in g.data.systems:
		for t in s.get("outposts", {}):
			for j in s.links:
				var base: Vector3 = s.offset + s.outposts[t]
				var gate: Vector3 = g.jump_point(s.id, j)
				for way in range(2 * each):
					var a: Vector3 = base if way % 2 == 0 else gate
					var b: Vector3 = gate if way % 2 == 0 else base
					a += (b - a).normalized() * 600.0 + Vector3(0, 130.0 * (legs.size() % 5), 0)
					if way >= 2:   # a ring round the first one's place
						a += (b - a).cross(Vector3.UP).normalized().rotated((b - a).normalized(), TAU * (way / 2) / each) * 900.0
					var id: int = arena.spawn_ship_at(t, "Dart", DesignLib.get_design("Dart"), a, 0.0, s.id)
					arena.ships[id].set_meta("steer_to", b)
					legs.append({"id": id, "sys": s, "team": t, "gate": j, "out": way % 2 == 0, "to": b, "from": a, "d": a.distance_to(b), "t": -1.0})
	var t0: float = arena._time
	while arena._time - t0 < LIMIT and legs.any(func(l): return l.t < 0.0):
		await get_tree().physics_frame
		if "--home-trace" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 40 == 0:
			for l in legs:
				var s = arena.ships.get(l.id)
				if l.t < 0.0 and s and s.alive:
					print("TRACE T%d %s R %.0f t %.0f left %.1f km v %.0f m/s pulse %.1f mult %.1f" % [l.team, "out" if l.out else "in", GalaxyGen.radius_of(l.sys) / 1000.0, arena._time - t0, s.global_position.distance_to(l.to) / 1000.0, s.velocity.length(), float(s.get_meta("pulse_t", 0.0)), g.cruise_mult(s) if g.has_method("cruise_mult") else -1.0])
		for l in legs:
			var s = arena.ships.get(l.id)
			if l.t < 0.0 and s and s.alive and s.global_position.distance_to(l.to) < ARRIVE:
				l.t = arena._time - t0
				s.global_position += Vector3(0, 60000, 0)   # out of the others' way
	for l in legs:
		var o: Vector3 = l.sys.offset
		var way: Array = [l.from - o] + GalaxyGen.clear_way(l.sys, l.from - o, l.to - o)
		if way[-1].distance_to(l.to - o) > 1.0:
			way.append(l.to - o)
		var said := ""
		for k in range(1, way.size()):
			var turn := 0.0 if k + 1 >= way.size() else rad_to_deg((way[k] - way[k - 1]).angle_to(way[k + 1] - way[k]))
			said += " %.1f:%.0f" % [way[k].distance_to(way[k - 1]) / 1000.0, turn]
		print("WAY seed %d T%d R %.0f gate %d %s t %.1f |%s" % [int(g.data.seed), l.team, GalaxyGen.radius_of(l.sys) / 1000.0, l.gate, "out" if l.out else "in", l.t, said])
		print("HOME seed %d T%d %s R %.0f km gate %d %s %.0f km %.0f s" % [int(g.data.seed), l.team, l.sys.type, GalaxyGen.radius_of(l.sys) / 1000.0, l.gate, "out" if l.out else "in", l.d / 1000.0, l.t])
	# Per home: flown against the formula.
	for s in g.data.systems:
		for t in s.get("outposts", {}):
			var own: Array = legs.filter(func(l): return l.team == t and l.t > 0.0)
			var flown: float = own.reduce(func(x, l): return x + l.t, 0.0)
			var said: float = own.reduce(func(x, l): return x + HomeMarks.fly(l.d, GalaxyGen.radius_of(l.sys)), 0.0)
			print("HOMESUM seed %d T%d %s R %.0f km: %d flights, flown %.1f s, formula %.1f s, ratio %.3f, never there %d" % [int(g.data.seed), t, s.type, GalaxyGen.radius_of(s) / 1000.0, own.size(), flown / maxf(own.size(), 1.0), said / maxf(own.size(), 1.0), flown / maxf(said, 0.1), legs.filter(func(l): return l.team == t and l.t < 0.0).size()])
	get_tree().quit()
