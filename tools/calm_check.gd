extends SceneTree
## The yellow star is the system people learn on (vision 24 Dec). On every map
## its straight ways cost something (no empty map), but at most about three times
## the clear way: no dust wall stops a cruise there, and a clear way exists.
## godot --headless --path . -s tools/calm_check.gd   (CALM_SEEDS=n, CALM_FROM=first)
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _init() -> void:
	var n := int(OS.get_environment("CALM_SEEDS")) if OS.has_environment("CALM_SEEDS") else 39
	var from := maxi(int(OS.get_environment("CALM_FROM")), 1)
	var fails := 0
	var seen := 0
	var costs: Array = []
	for seed in range(from, from + n):
		var g := Gen.generate(seed, {"teams": 2, "systems": 3, "system_types": ["common", "common", "common"], "pirates": 0}, 1)
		for s in g.systems:
			if not s.homes.is_empty():
				continue
			seen += 1
			var cost := Gen.way_cost(s)
			costs.append(cost)
			var gates: Array = s.jumps.values()
			var bad := ""
			if cost == INF:
				bad = "dust lies across the straight way"
			elif cost > Gen.WAY_COST_MAX:
				bad = "straight costs %.1f times the clear way (at most %.1f)" % [cost, Gen.WAY_COST_MAX]
			elif Gen._empty_way(s, true):
				bad = "nothing lies on the straight way"
			elif gates.size() > 1 and Gen.clear_way(s, gates[0], gates[1]).size() < 2:
				bad = "no clear way from gate to gate"
			if bad != "":
				print("FAIL seed %d %s: %s" % [seed, s.name, bad])
				fails += 1
	print("CALM CHECK %s: %d yellow stars, straight costs %.1f to %.1f times the clear way" % ["PASS" if fails == 0 and seen >= n else "FAIL (%d)" % fails, seen, costs.min(), costs.max()])
	quit(int(fails > 0 or seen < n))
