extends SceneTree
## Saved galaxies (GalaxyGen.to_recipe): a recipe, written to JSON and read
## back, gives the same galaxy to the last rock; changing one system's type or
## seed leaves the others alone.
## Run: GEN_SEEDS=6 godot --headless --path . -s tools/recipe_check.gd
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Lib := preload("res://scripts/galaxy/galaxy_lib.gd")


## Everything a system holds, except what follows from its neighbours.
func _print_of(s: Dictionary, but := []) -> int:
	var c := s.duplicate()
	for k in ["info", "home_boost", "home_spares", "home_scout"] + but:
		c.erase(k)
	return hash(var_to_str(c))


## The system with the galaxy's one best landing site (LandingSites._best), -1 without.
func _best_site(g: Dictionary) -> int:
	for s in g.systems:
		if s.get("sites", []).any(func(si): return si.best):
			return int(s.id)
	return -1


## The rolled and hand-made worlds. A landing site's own world comes after them:
## each home's moon is a fixture like its Outpost, the same for every team, and
## stays when a player takes the worlds away.
func _worlds(s: Dictionary) -> Array:
	if not s.has("world_ids"):
		return s.planets
	return s.planets.slice(0, s.world_ids.size() + s.get("places", {}).get("more_worlds", []).size())


## Damaged and hostile recipes are refused with a reason, never crash.
func _refuses() -> int:
	var good := Gen.to_recipe(Gen.generate(3, {"systems": 4}, 6))
	var bad := 0
	var cases := {
		"nothing": func(r): r.clear(),
		"no systems": func(r): r.systems = [],
		"nine systems": func(r): r.systems = r.systems + r.systems + r.systems,
		"unknown type": func(r): r.systems[0].type = "cheese",
		"system is text": func(r): r.systems[1] = "x",
		"lone hole": func(r): r.systems[1].type = "lone_bh",
		"place is text": func(r): r.systems[1].ly = ["a", {}],
		"same place": func(r): r.systems[1].ly = r.systems[0].ly,
		"lane out of range": func(r): r.lanes.append([0, 77]),
		"lane is text": func(r): r.lanes.append("x"),
		"cut off": func(r): r.lanes = [[0, 1]],
		"deadly home": func(r): r.systems[r.homes[0]].type = "blackhole",
		"home out of range": func(r): r.homes[0] = 9,
		"one team": func(r): r.homes = [0],
		"newer": func(r): r.v = 99}
	if Lib.clean(JSON.parse_string(JSON.stringify(good)))[1] != "":
		print("FAIL a good recipe was refused"); bad += 1
	for k in cases:
		var r: Dictionary = good.duplicate(true)
		cases[k].call(r)
		var said: String = Lib.clean(r)[1]
		if said == "":
			print("FAIL '%s' was taken" % k); bad += 1
		else:
			print("refused %s: %s" % [k, said])
	for t in ["", "LCG1:", "LCG1:50:AAAA", "LCG9:10:AAAA", Lib.to_code(good).left(120), "LCG1:999999999:AAAA"]:
		if Lib.from_code(t)[1] == "":
			print("FAIL code '%s' was taken" % t.left(20)); bad += 1
	for v in [null, 5, "x", [], {"systems": 3}]:
		if Lib.clean(v)[1] == "":
			print("FAIL %s was taken" % str(v)); bad += 1
	return bad


## The Galaxies screen's changes: every one gives a galaxy that can be saved,
## and touches only what was asked for.
func _edits() -> int:
	var bad := 0
	for k in 120:
		var teams := 2 + k % 3
		var r := Lib.fresh(k, 3 + k % 3, teams)
		var was := var_to_str(r)
		if r.homes.size() != teams or r.systems.size() != maxi(3 + k % 3, teams):
			print("FAIL fresh %d: %d systems, %d homes" % [k, r.systems.size(), r.homes.size()]); bad += 1
		var i: int = k % r.systems.size()
		var one := Lib.reroll(r, [i], 1000 + k)
		var kept := Lib.reroll(r, range(r.systems.size()).filter(func(x): return x != i), 2000 + k)
		for j in r.systems.size():
			if (j != i) != (var_to_str(one.systems[j]) == var_to_str(r.systems[j])) or (j == i) != (var_to_str(kept.systems[j]) == var_to_str(r.systems[j])):
				print("FAIL reroll %d: system %d, asked for %d" % [k, j, i]); bad += 1
		if one.seed != r.seed or one.homes != r.homes or one.lanes != r.lanes or kept.home_seed != r.home_seed:
			print("FAIL reroll %d moved lanes, homes or the seed" % k); bad += 1
		var more := Lib.resize(r, 5, 2 + (k + 1) % 3, 3000 + k)
		if more.systems.size() != 5 or more.homes.size() != 2 + (k + 1) % 3:
			print("FAIL resize %d" % k); bad += 1
		var l: Array = r.lanes[k % r.lanes.size()]
		var twice := Lib.toggle_lane(Lib.toggle_lane(r, l[1], l[0]), l[0], l[1])
		if twice.lanes.size() != r.lanes.size():
			print("FAIL lane %d" % k); bad += 1
		var cut := r.duplicate(true)
		cut.lanes = cut.lanes.filter(func(x): return not i in x)
		var off := Lib.cut_off(cut)
		while not off[0].is_empty():
			cut = Lib.toggle_lane(cut, off[1][0], off[1][1])
			off = Lib.cut_off(cut)
		var typed := Lib.set_type(r, i, "rich")
		for x in [r, one, kept, more, twice, cut, typed]:
			var got := Lib.clean(JSON.parse_string(JSON.stringify(x)))
			if got[1] != "":
				print("FAIL edit %d can't be saved: %s" % [k, got[1]]); bad += 1
		if var_to_str(r) != was:
			print("FAIL edit %d changed the galaxy it started from (Undo)" % k); bad += 1
	print("EDITS 120 galaxies, %d fails" % bad)
	return bad


## Things moved by hand: they come back where they were put, through a code,
## and only they (and what rides on a world) moved.
func _hands() -> int:
	var bad := 0
	for k in 6:
		var g := Gen.generate(40 + k, {"systems": 4}, 2)
		var r := Gen.to_recipe(g)
		var i := -1
		for s in g.systems:
			if s.homes.is_empty() and not s.has("tangle") and not _worlds(s).is_empty():
				i = int(s.id)
		if i < 0:
			continue
		var s: Dictionary = g.systems[i]
		var to := int(s.links[0])
		r.systems[i]["regions"] = [{"kind": "dust", "r": 0.55, "w": 0.15, "from": 0.0, "to": 4.0, "gaps": [[1.5, 0.2]]}, {"kind": "belt", "r": 0.8, "w": 0.06, "from": 0.0, "to": TAU, "gaps": [[1.0, 0.2]]}]
		r.systems[i]["places"] = {"gates": {str(to): 1.25}, "worlds": {"0": [0.3, -0.4, 1.5]}, "ore": {"0": [-0.5, 0.5]}, "nests": [[0.1, 0.6]],
			"more_worlds": [[0.6, 0.1, 1.0, "gas"]], "more_ore": [[-0.2, -0.7, "volatiles", true]], "no_ore": [1], "station": [-0.6, 0.1]}
		r.systems[i]["trader"] = true
		r["home_regions"] = [{"kind": "nebula_ion", "r": 0.5, "w": 0.15, "from": 1.0, "to": 5.0, "gaps": []}]
		var got := Lib.from_code(Lib.to_code(r))
		if got[1] != "":
			print("FAIL hands %d refused: %s" % [k, got[1]]); bad += 1
			continue
		var n := Gen.generate(0, {"recipe": got[0]}, 2)
		var h: Dictionary = n.systems[i]
		var R := Gen.radius_of(h)
		var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z) / R
		var again: Dictionary = Gen.to_recipe(n).systems[i]
		var want: Dictionary = got[0].systems[i].duplicate(true)
		if again.get("extra", "") != want.get("extra", ""):
			# What was moved left the old cool thing no room (or took the only one
			# away): it got another. Saved once more, nothing may change.
			var twice := Gen.to_recipe(Gen.generate(0, {"recipe": Gen.to_recipe(n)}, 2))
			if again.has("extra") and var_to_str(twice.systems[i]) == var_to_str(again):
				again.erase("extra")
				want.erase("extra")
		var asked := {"gate": absf(angle_difference(atan2(h.jumps[to].z, h.jumps[to].x), 1.25)) < 0.002,
			"world": flat.call(h.planets[0][0]).distance_to(Vector2(0.3, -0.4)) < 0.002 and absf(float(h.planets[0][1]) / float(s.planets[0][1]) - 1.5) < 0.01,
			"ore": h.pockets.is_empty() or flat.call(h.pockets[0].pos).distance_to(Vector2(-0.5, 0.5)) < 0.002,
			"nest": h.nests.size() == 1 and flat.call(h.nests[0]).distance_to(Vector2(0.1, 0.6)) < 0.002,
			"new world": flat.call(_worlds(h)[-1][0]).distance_to(Vector2(0.6, 0.1)) < 0.002 and _worlds(h)[-1][3] == "gas" and _worlds(h).size() == _worlds(s).size() + 1,
			"new ore": flat.call(h.pockets[-1].pos).distance_to(Vector2(-0.2, -0.7)) < 0.002 and h.pockets.size() >= s.pockets.size(),
			"rocks belong to a field": h.rocks.all(func(x): return int(x[5]) < 0 or (int(x[5]) < h.pockets.size())),
			"exchange": h.has("station") and flat.call(h.station).distance_to(Vector2(-0.6, 0.1)) < 0.002,
			"region": Gen.shapes_of(h).any(func(x): return x.kind in ["dust", "soot"] and absf(float(x.r) - 0.55) < 0.05),
			"belt": h.features.any(func(f): return f.get("hand", false) and BeltField.is_wall(f)),
			"homes": n.systems.all(func(x): return x.homes.is_empty() or x.has("tangle") or Gen.shapes_of(x).any(func(y): return y.kind == "nebula_ion")),
			"again": var_to_str(again) == var_to_str(want)}
		for what in asked:
			if not asked[what]:
				print("FAIL hands %d (%s): %s" % [k, h.type, what]); bad += 1
	# Every rolled world and field taken away: an empty system, nothing left hanging.
	for k in 4:
		var r := Gen.to_recipe(Gen.generate(60 + k, {"systems": 3}, 2))
		var all := range(60)
		for x in r.systems:
			x["places"] = {"no_worlds": all, "no_ore": all}
		var n := Gen.generate(0, {"recipe": Lib.from_code(Lib.to_code(r))[0]}, 2)
		for x in n.systems:
			if x.has("tangle"):
				continue
			if not _worlds(x).is_empty() or x.features.any(func(f): return int(f.get("planet", -1)) >= 0) or x.has("station_planet"):
				print("FAIL emptied %d %s: %d worlds" % [k, x.type, _worlds(x).size()]); bad += 1
			if x.has("cool_extra"):
				continue   # an added cool thing may bring its own ore (Dyson plates)
			if not x.pockets.is_empty() or x.rocks.any(func(q): return int(q[5]) >= 0):
				print("FAIL emptied %d %s: %d fields" % [k, x.type, x.pockets.size()]); bad += 1
	for p in [5, {"gates": 3}, {"gates": {"x": 1}}, {"gates": {"9": 1.0}}, {"worlds": {"0": [1, 2]}}, {"ore": {"0": "a"}}, {"station": [1]}, {"nests": [1]}, {"worlds": {"0": [NAN, 0, 1]}}, {"no_ore": [-1]}, {"more_worlds": [[0, 0, 1, "moon"]]}, {"more_ore": [[0, 0, "gold", true]]}]:
		if Lib.clean_places(p, 4)[1] == "":
			print("FAIL places %s were taken" % str(p)); bad += 1
	for p in [5, [1], [{"kind": "cheese"}], [{"kind": "dust", "r": "a"}], [{"kind": "dust", "r": 0.5, "w": 0.1, "from": 0.0, "to": 1.0, "gaps": [7]}]]:
		if Lib.clean_shapes(p)[1] == "":
			print("FAIL shapes %s were taken" % str(p)); bad += 1
	print("HANDS %d fails" % bad)
	return bad


## What a galaxy has once, in the system that suits best.
func _shared(s: Dictionary) -> Array:
	return [s.get("sites", []).map(func(q): return q.get("best", false)), var_to_str(s.get("rock_site")), s.features.filter(func(f): return str(f.kind) == "giant_asteroid").size()]


func _init() -> void:
	if OS.has_environment("RECIPE_CODE"):   # only a code (tools/galaxy_lan.sh)
		print("CODE ", Lib.to_code(Gen.to_recipe(Gen.generate(int(OS.get_environment("GEN_FROM")), {"systems": 4}, 6), "LAN test")))
		quit()
		return
	var fails := 0
	var from := int(OS.get_environment("GEN_FROM"))
	var n := maxi(1, int(OS.get_environment("GEN_SEEDS")))
	for seed in range(from, from + n):
		var g := Gen.generate(seed, {"systems": 3 + seed % 3}, 6)
		# Through a file and through a code, as players do.
		var said := Lib.save(Gen.to_recipe(g), "Check %d" % seed)
		var loaded := Lib.load_named("Check %d" % seed)
		var text := Lib.to_code(loaded[0])
		var coded := Lib.from_code("have a look: %s !" % text)
		if said != "" or loaded[1] != "" or coded[1] != "" or not "Check %d" % seed in Lib.names():
			print("FAIL seed %d save/load/code: %s | %s | %s" % [seed, said, loaded[1], coded[1]]); fails += 1
			continue
		Lib.remove("Check %d" % seed)
		var rec: Dictionary = coded[0]
		var g2 := Gen.generate(999, {"systems": 4, "recipe": rec, "avoid_cool": "x"}, 2)
		g.erase("pick_swaps")   # a note for testers, not part of the galaxy
		var same := var_to_str(g) == var_to_str(g2)
		if not same:
			fails += 1
			for s in g.systems:
				for k in s:
					if var_to_str(s[k]) != var_to_str(g2.systems[int(s.id)].get(k)):
						print("FAIL seed %d %s %s: %s differs: %s | %s" % [seed, s.name, s.type, k, var_to_str(s[k]).left(90).replace("\n", " "), var_to_str(g2.systems[int(s.id)].get(k)).left(90).replace("\n", " ")])
			for k in g:
				if k != "systems" and var_to_str(g[k]) != var_to_str(g2.get(k)):
					print("FAIL seed %d galaxy %s differs" % [seed, k])
		# Another type and seed for one neutral system.
		var pick := -1
		for s in g.systems:
			if s.homes.is_empty():
				pick = int(s.id)
		if pick >= 0:
			rec.systems[pick].type = "rich" if g.systems[pick].type != "rich" else "dwarf"
			rec.systems[pick].seed = 4242
			rec.systems[pick].name = "Edited"
			var g3 := Gen.generate(1, {"recipe": rec}, 2)
			if g3.systems[pick].type == g.systems[pick].type or g3.systems[pick].name != "Edited":
				print("FAIL seed %d the edited system did not change" % seed); fails += 1
			var tops := [_best_site(g), _best_site(g3)]
			for s in g.systems:
				# The one best landing site may move too, and its rich field stands beside it.
				var but: Array = ["sites", "rock_site", "pockets", "rocks"] if tops[0] != tops[1] and int(s.id) in tops else []
				# (The promised rare source moves when the change brings or takes one.)
				if int(s.id) in [int(g.get("rare_put", -1)), int(g3.get("rare_put", -1))] and g.get("rare_put", -1) != g3.get("rare_put", -1):
					continue
				# (So do the one best landing site and the giant asteroid.)
				if _shared(s) != _shared(g3.systems[int(s.id)]):
					continue
				if int(s.id) != pick and g.wormholes.is_empty() and g3.cool.size() + int(pick in g.cool) >= g.cool.size() and not (g.cool == [pick]) and _print_of(s, but) != _print_of(g3.systems[int(s.id)], but):
					fails += 1
					for k in s:
						if var_to_str(s[k]) != var_to_str(g3.systems[int(s.id)].get(k)) and not k in ["info"] + but:
							print("FAIL seed %d editing system %d changed %s of %s" % [seed, pick, k, s.name])
		print("RECIPE seed %d: %d systems, %d bytes, %s" % [seed, g.systems.size(), text.length(), "same" if same else "DIFFERS"])
	fails += _refuses() + _edits() + _hands()
	print("RECIPE CHECK %s (%d fails)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(0 if fails == 0 else 1)
