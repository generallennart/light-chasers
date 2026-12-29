extends Node
## Dev: how long a Dart flown by a bot needs in every team's home, from its
## Outpost to each gate and back, all at once. One HOME line per leg, with the
## straight way and the system's radius: what HomeFair's formula is fitted to.
##   --offline --galaxy --spectate --pirates=0 --seed=N [--teams=4] --home-times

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
	var legs := []
	for s in g.data.systems:
		for t in s.get("outposts", {}):
			for j in s.links:
				var base: Vector3 = s.offset + s.outposts[t]
				var gate: Vector3 = g.jump_point(s.id, j)
				for way in 2:
					var a: Vector3 = base if way == 0 else gate
					var b: Vector3 = gate if way == 0 else base
					a += (b - a).normalized() * 600.0 + Vector3(0, 130.0 * (legs.size() % 5), 0)
					var id: int = arena.spawn_ship_at(t, "Dart", DesignLib.get_design("Dart"), a, 0.0, s.id)
					arena.ships[id].set_meta("steer_to", b)
					legs.append({"id": id, "sys": s, "team": t, "gate": j, "out": way == 0, "to": b, "d": a.distance_to(b), "t": -1.0})
	var t0: float = arena._time
	while arena._time - t0 < LIMIT and legs.any(func(l): return l.t < 0.0):
		await get_tree().physics_frame
		for l in legs:
			var s = arena.ships.get(l.id)
			if l.t < 0.0 and s and s.alive and s.global_position.distance_to(l.to) < ARRIVE:
				l.t = arena._time - t0
				s.global_position += Vector3(0, 60000, 0)   # out of the others' way
	for l in legs:
		print("HOME seed %d T%d %s R %.0f km gate %d %s %.0f km %.0f s" % [int(g.data.seed), l.team, l.sys.type, GalaxyGen.radius_of(l.sys) / 1000.0, l.gate, "out" if l.out else "in", l.d / 1000.0, l.t])
	get_tree().quit()
