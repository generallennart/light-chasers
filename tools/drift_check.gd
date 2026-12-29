extends SceneTree
## Guard: no world that moves comes into a gate, an Outpost or an Exchange within
## two hours of play (map 15 with four teams: one drifted into the Exchange at
## minute 84). DRIFT_SEEDS=40 DRIFT_TEAMS=2 godot --headless --path . -s tools/drift_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ROOM := 300.0      # m between the ground and a place


func _init() -> void:
	var n := int(OS.get_environment("DRIFT_SEEDS")) if OS.has_environment("DRIFT_SEEDS") else 40
	var from := int(OS.get_environment("DRIFT_FROM")) if OS.has_environment("DRIFT_FROM") else 1
	var teams := int(OS.get_environment("DRIFT_TEAMS")) if OS.has_environment("DRIFT_TEAMS") else 2
	var sys := int(OS.get_environment("DRIFT_SYSTEMS")) if OS.has_environment("DRIFT_SYSTEMS") else 0
	var bad := 0
	var moving := 0
	for sd in range(from, from + n):
		var g: Dictionary = Gen.generate(sd, {"teams": teams, "systems": sys} if sys > 0 else {"teams": teams}, 2)
		for s in g.systems:
			var spots: Array = []
			for j in s.jumps:
				spots.append(["a gate", s.jumps[j]])
			for o in s.get("outposts", {}):
				spots.append(["an Outpost", s.outposts[o]])
			if s.has("station"):
				spots.append(["the Exchange", s.station])
			for i in s.planets.size():
				var p: Array = s.planets[i]
				if p.size() < 5:
					continue
				moving += 1
				for sp in spots:
					if sp[0] == "the Exchange" and int(s.get("station_planet", -1)) == i:
						continue
					for t in range(0, 7201, 10):
						if Gen.planet_consumed(p, t):
							break
						if Gen.planet_pos(p, t).distance_to(sp[1]) < float(p[1]) + ROOM:
							bad += 1
							print("DRIFT BAD %d teams map %d %s (%s): a world of %d m comes into %s at min %.1f" % [teams, sd, s.name, s.type, int(p[1]), sp[0], t / 60.0])
							break
				if int(s.get("station_planet", -1)) == i:
					bad += 1
					print("DRIFT BAD %d teams map %d %s (%s): the Exchange stands on a world that moves" % [teams, sd, s.name, s.type])
	print("DRIFT %s: %d teams, %d maps, %d moving worlds, %d bad" % ["PASS" if bad == 0 else "FAIL", teams, n, moving, bad])
	quit(int(bad > 0))
