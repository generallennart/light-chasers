extends SceneTree
## Thirty maps with shattered belts: does the clear way lead between the halves,
## how near does it pass them, where does the best ore lie.
## godot --headless --path . -s tools/gorge_count.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
func _init() -> void:
	for n in [3, 5]:
		for seed in range(1, 16):
			var types: Array = ["common", "shattered", "common"] if n == 3 else ["common", "shattered", "common", "shattered", "rich"]
			var t0 := Time.get_ticks_msec()
			var g := Gen.generate(seed, {"teams": 2, "systems": n, "system_types": types, "pirates": 0}, 1)
			var ms := Time.get_ticks_msec() - t0
			for s in g.systems:
				if s.type != "shattered": continue
				var fs: Array = s.features.filter(func(f): return f.has("split"))
				if fs.is_empty():
					printerr("n%d seed %d NO SPLIT belts %s" % [n, seed, s.features.filter(func(f): return f.kind == "belt").size()]); continue
				var f: Dictionary = fs[0]
				var gs: Array = s.jumps.values()
				var free := Gen.clear_way_free(s)
				var txt := ""
				for i in gs.size():
					for j in range(i + 1, gs.size()):
						var w := Gen.clear_way(s, gs[i], gs[j], free)
						var ln := 0.0
						var least := INF
						var pts: Array = [Vector3(gs[i].x,0,gs[i].z)] + w
						for k in range(1, pts.size()):
							ln += pts[k-1].distance_to(pts[k])
							for q in 60:
								var p: Vector3 = pts[k-1].lerp(pts[k], q/60.0)
								for h in f.halves: least = minf(least, p.distance_to(h[0]) - h[1])
						var apart: bool = BeltField.split_across(f, gs[i]) * BeltField.split_across(f, gs[j]) < 0
						txt += " %s%.2f/%d" % ["cut" if apart else "same", ln / (gs[i] as Vector3).distance_to(gs[j]), int(least)]
				var near := 0
				for p in s.pockets:
					if f.halves.any(func(h): return p.pos.distance_to(h[0]) < h[1] + 1100): near += 1
				printerr("n%d seed %d R %.0f stand %s w %.2f off %.2f along %.2f halves %d shards %d speeds %s station %s planets %d ore on faces %d/%d%s  %d ms" % [n, seed, Gen.radius_of(s)/1000, f.get("stand", false), f.width/Gen.radius_of(s)/2, f.split.off/Gen.radius_of(s), f.split.along/Gen.radius_of(s), f.halves.size(), f.shards.size(), str(f.split.ways.map(func(w): return int(w[2]))), s.has("station"), s.planets.size(), near, s.pockets.size(), txt, ms])
	quit()
