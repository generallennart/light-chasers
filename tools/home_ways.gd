extends SceneTree
## Every home's clear way from the Outpost to each gate: km, reckoned s (galaxy's two
## measured points: 80 km 53 s, 425 km 91 s), and the straight line with its cloud share.
func _init() -> void:
	var G = load("res://scripts/galaxy/galaxy_gen.gd")
	var CS = load("res://scripts/galaxy/cloud_shape.gd")
	for sd in OS.get_environment("SEEDS").split(","):
		var set := {}
		if OS.has_environment("N"):
			set["systems"] = int(OS.get_environment("N"))
		var g: Dictionary = G.generate(int(sd), set, 2)
		for s in g.systems:
			if s.homes.is_empty():
				continue
			var R: float = G.radius_of(s)
			var ids: Array = s.jumps.keys()
			var t: float = float(s.get("_turn", 0.0))
			var from := Vector3(s.get("outpost", Vector3.ZERO)) if s.has("outpost") else Basis(Vector3.UP, t) * Vector3(G.outpost_r(s), 0, 0)
			var free = G.route_free(s, true, float(s.get("_home_lo", G.inner_orbit(s) * 0.6 / R)), 1500.0)
			for to in ids:
				var goal: Vector3 = s.jumps[to]
				goal.y = 0.0
				var at := from
				var sum := 0.0
				for p in G.clear_way(s, from, goal, free):
					sum += at.distance_to(p)
					at = p
				var line := from.distance_to(goal)
				var inn := 0
				for i in 200:
					var q := from.lerp(goal, (i + 0.5) / 200.0)
					inn += int(s.features.any(func(f): return f.get("region", "") == "lane" and CS.inside(f, q - f.pos)))
				print("WAY seed %s %s %s R %.0f km gate %s: straight %.0f km, cloud %.0f km; clear way %.0f km = %.0f s" % [sd, s.name, s.type, R / 1000.0, str(to), line / 1000.0, line * inn / 200000.0, sum / 1000.0, 43.0 + sum / 1000.0 * 0.11])
	quit()
