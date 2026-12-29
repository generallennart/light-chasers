extends SceneTree
## Where the fields of pure metal lie, on many maps (specs/pure-metal-plan.md).
##   PF_SEEDS=80 PF_FROM=1 PF_TEAMS=2 [PF_SYSTEMS=3] godot --headless --path . -s tools/pure_fields.gd
## Ends with 1 when a map's fields are uneven, too small a rock hides nobody, or a home holds one.
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _env(what: String, plain: int) -> int:
	return int(OS.get_environment(what)) if OS.has_environment(what) else plain


func _init() -> void:
	var bad := 0
	var none := 0
	var moved := 0
	var n := _env("PF_SEEDS", 80)
	var teams := _env("PF_TEAMS", 2)
	for seed_value in range(_env("PF_FROM", 1), _env("PF_FROM", 1) + n):
		var g: Dictionary = Gen.generate(seed_value, {"systems": _env("PF_SYSTEMS", 3 + seed_value % 3), "teams": teams}, 6)
		if not g.has("pure"):
			none += 1
			print("PURE %d none: %s" % [seed_value, g.systems.filter(func(s): return s.homes.is_empty()).map(func(s): return s.type)])
			continue
		var ways := []
		var words := []
		for s in g.systems:
			if s.homes.is_empty():
				continue
			if s.pockets.any(func(p): return p.get("pure", false)):
				bad += 1
				print("PURE FAULT %d a home holds one" % seed_value)
			var best := INF
			for f in g.pure:
				var o: Dictionary = g.systems[f[0]]
				if o.jumps.has(int(s.id)):
					best = minf(best, PureFields.way(o, o.jumps[int(s.id)], o.pockets[f[1]].pos, Gen.clear_way_free(o)))
			ways.append(best)
		for f in g.pure:
			var o: Dictionary = g.systems[f[0]]
			var p: Dictionary = o.pockets[f[1]]
			var held := 0.0
			var big := 0
			for r in o.rocks:
				if int(r[5]) == f[1]:
					big += int(r[1] >= PureFields.SHADE_R)
					held += float(r[3]) * float(EconDefs.MATERIALS[p.material].value) if str(r[2]) != "" else 0.0
			words.append("%s %s %d worth %d" % [o.type, p.material, f[1], int(held)])
			if o.type in PureFields.SHADE and big < PureFields.SHADE_ROCKS or absf(held - PureFields.WORTH) > PureFields.WORTH * 0.05:
				bad += 1
				print("PURE FAULT %d: %d big rocks, worth %d" % [seed_value, big, int(held)])
		var uneven: float = ways.max() / ways.min()
		if uneven > PureFields.EVEN + 0.001:
			bad += 1
			print("PURE FAULT %d uneven %.2f" % [seed_value, uneven])
		print("PURE %d ways km %s uneven %.2f | %s" % [seed_value, ways.map(func(w): return snappedf(w / 1000.0, 0.1)), uneven, "; ".join(words)])
	print("PURE FIELDS %s: %d maps, %d without, %d faults" % ["PASS" if bad == 0 else "FAIL", n, none, bad])
	quit(1 if bad else 0)
