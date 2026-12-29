extends SceneTree
## How long a miner flies to its team's nearest field of pure metal, seconds by HomeMarks'
## cruise formula along the clear way: Outpost > gate, jump, gate > field.
##   PT_FROM=1 PT_N=40 PT_TEAMS=2 [PT_SYSTEMS=3] godot --headless --path . -s tools/pure_times.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const JUMP := 13.0   # s with a full tank


func _env(what: String, plain: int) -> int:
	return int(OS.get_environment(what)) if OS.has_environment(what) else plain


func _leg(s: Dictionary, a: Vector3, b: Vector3) -> Array:
	var km := 0.0
	var at := a
	for p in Gen.clear_way(s, a, b, Gen.clear_way_free(s)) + [b]:
		km += at.distance_to(p) / 1000.0
		at = p
	return [km, 8.0 + 3.15 * pow(km, 0.907) * pow(Gen.radius_of(s) / 1000.0, -0.449)]


func _init() -> void:
	var teams := _env("PT_TEAMS", 2)
	for sd in range(_env("PT_FROM", 1), _env("PT_FROM", 1) + _env("PT_N", 40)):
		var set := {"teams": teams}
		if OS.has_environment("PT_SYSTEMS"):
			set["systems"] = _env("PT_SYSTEMS", 3)
		var g: Dictionary = Gen.generate(sd, set, 2)
		if not g.has("pure"):
			print("TIME %d none | %s" % [sd, g.systems.filter(func(s): return s.homes.is_empty()).map(func(s): return s.type)])
			continue
		var all := []
		var words := []
		for h in g.systems:
			for t in h.get("outposts", {}):
				var best := INF
				var say := ""
				for f in g.pure:
					var o: Dictionary = g.systems[f[0]]
					if not o.jumps.has(int(h.id)) or not h.jumps.has(int(o.id)):
						continue
					var a := _leg(h, h.outposts[t], h.jumps[int(o.id)])
					var b := _leg(o, o.jumps[int(h.id)], o.pockets[f[1]].pos)
					if a[1] + JUMP + b[1] < best:
						best = a[1] + JUMP + b[1]
						say = "T%d %.0f s (home %.0f km %.0f s, there %s %.0f km %.0f s)" % [t, best, a[0], a[1], o.type, b[0], b[1]]
				all.append(best)
				words.append(say)
		print("TIME %d worst %.0f s uneven %.2f | %s" % [sd, all.max(), all.max() / all.min(), "; ".join(words)])
	quit()
