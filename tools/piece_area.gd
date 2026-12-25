extends SceneTree
## How much of the flat map of a system its big piece covers, by kind of place,
## over many maps (G 18 Dec: features make up the map, not optional pois).
## godot --headless --path . -s tools/piece_area.gd   (AREA_SEEDS=n, AREA_TYPES=a,b)
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")


func _init() -> void:
	var n := int(OS.get_environment("AREA_SEEDS")) if OS.has_environment("AREA_SEEDS") else 8
	var types: Array = Array(OS.get_environment("AREA_TYPES").split(",")) if OS.has_environment("AREA_TYPES") else Gen.TYPES.keys()
	for type in types:
		var all: Array = []
		var by := {}
		var kinds := {}
		for seed in range(1, n + 1):
			var g := Gen.generate(seed, {"teams": 2, "systems": 3, "system_types": ["common", type, "common"], "pirates": 0}, 1)
			for s in g.systems:
				if s.type != type or not s.homes.is_empty():
					continue
				for f in s.features:
					kinds[f.kind] = kinds.get(f.kind, 0) + 1
				var rng := RandomNumberGenerator.new()
				rng.seed = seed
				var hit := 0
				for i in 1500:
					var a := rng.randf() * TAU
					var at := Vector3(cos(a), 0, sin(a)) * float(s.radius) * sqrt(rng.randf_range(0.0, 0.95))
					var z := ""
					if MagField.at(s, at):
						z = "magnetic field"
					elif WindArm.arm_at(s, at, 0.0) > 0.3:
						z = "arm"
					elif Gen.cloud_at(s, at):
						z = "cloud"
					elif s.features.any(func(f): return f.kind in ["asteroid_belt", "belt", "meteor_field", "radiation_belt"] and f.has("inner") and BeltField.at(f, at - (f.pos if f.has("pos") else Vector3.ZERO))):
						z = "belt"
					if z != "":
						hit += 1
						by[z] = by.get(z, 0) + 1
				all.append(roundi(hit / 15.0))
		all.sort()
		if all.is_empty():
			print("AREA %-16s no neutral one" % type)
			continue
		print("AREA %-16s %2d%% (%d to %d) of the map; %s; %s" % [type, all[all.size() / 2], all[0], all[-1], by.keys().map(func(k): return "%s %d" % [k, roundi(by[k] / 15.0 / all.size())]), kinds])
	quit()
