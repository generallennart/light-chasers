extends SceneTree
## A luminous blue variable's clear way goes round its two lobes, never through
## the waist between them, close by the star that erupts (vision 24 Dec), over
## many maps. godot --headless --path . -s tools/waist_check.gd   Env: WAIST_SEEDS=n
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _init() -> void:
	var n := int(OS.get_environment("WAIST_SEEDS")) if OS.has_environment("WAIST_SEEDS") else 40
	var fails := 0
	var ways := 0
	var least := INF
	for seed in range(1, n + 1):
		var g := Gen.generate(seed, {"teams": 2, "systems": 3 + seed % 3, "system_types": ["common", "lbv", "lbv", "lbv", "common"].slice(0, 2 + seed % 3) + ["common"]}, 2)
		for s in g.systems:
			if s.type != "lbv" or not s.homes.is_empty():
				continue
			var gates: Array = s.jumps.values()
			for i in gates.size():
				for j in range(i + 1, gates.size()):
					var way: Array = [gates[i]] + Gen.clear_way(s, gates[i], gates[j]) + [gates[j]]
					var near := INF
					for k in way.size() - 1:
						near = minf(near, Geometry3D.get_closest_point_to_segment(Vector3.ZERO, way[k], way[k + 1]).length())
					near /= Gen.radius_of(s)
					ways += 1
					least = minf(least, near)
					if near < Gen.LOBE_R + Gen.LOBE_WALL * 0.5:
						fails += 1
						printerr("WAIST FAIL seed %d %s gates %d-%d: %.2f system radii from the star (%d corners)" % [seed, s.name, i, j, near, way.size() - 2])
	print("WAIST CHECK %s: %d clear ways, the closest passes %.2f system radii from the star" % ["PASS" if fails == 0 and ways > 0 else "FAIL (%d)" % fails, ways, least])
	quit(int(fails > 0 or ways == 0))
