extends SceneTree
## How far is it from each home's ore fields to gas that hides a ship? env SEEDS=1,2,3
func _init() -> void:
	var G = load("res://scripts/galaxy/galaxy_gen.gd")
	var C = load("res://scripts/galaxy/cloud_shape.gd")
	for sd in OS.get_environment("SEEDS").split(","):
		var g: Dictionary = G.generate(int(sd), {}, 2)
		for s in g.systems:
			if s.get("features", []).any(func(f): return f.kind == "belt" and f.has("trio")):
				print("HIDE map %s: %s has ore clusters (home: %s)" % [sd, s.name, not s.homes.is_empty()])
			if s.homes.is_empty():
				continue
			var out := []
			for p in s.pockets:
				var best := [INF, "-"]
				for d in range(500, 12001, 500):
					for k in 24:
						var q: Vector3 = p.pos + Vector3(cos(TAU * k / 24.0), 0, sin(TAU * k / 24.0)) * d
						for f in s.features:
							if f.kind in ["nebula_dark", "nebula_emission"] and d < best[0] and C.inside(f, q - G.feature_pos(f, 0.0)):
								best = [d, f.kind]
				out.append("%s%s %s" % ["FIRST " if p.get("first", false) else "", p.material, ("%.1f km %s" % [best[0] / 1000.0, best[1]]) if best[0] < INF else "none in 12 km"])
			print("HIDE map %s home %s (%s): %s" % [sd, s.name, s.type, "; ".join(out)])
	quit()
