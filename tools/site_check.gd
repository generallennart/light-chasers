extends SceneTree
## Landing sites over many galaxies (landing_sites.gd): every home has one, all
## at the same distance from their Outpost and on moons of one size, none under
## a cloud, in a way or in the heat, and the map without them stays as it was.
## godot --headless --path . -s tools/site_check.gd   Env: SITE_SEEDS=n, SITE_FROM=first
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Sites := preload("res://scripts/galaxy/landing_sites.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")


func _init() -> void:
	var n := int(OS.get_environment("SITE_SEEDS")) if OS.has_environment("SITE_SEEDS") else 200
	var from := int(OS.get_environment("SITE_FROM"))
	var fails := 0
	var say := func(t: String) -> void: printerr("SITE FAIL " + t)
	var homes := {}          # distance -> galaxies
	var out := [0, 0, 0]     # systems outside, with a fit world, with a site
	var best := [0, 0]       # galaxies with a best site, with a rich field near it
	var dwarfs: Array = []   # m between the nearest and the farthest gate from a dwarf planet
	var rocks := 0           # sites on a giant asteroid
	var none := 0            # galaxies without a site outside
	var ms := 0
	for seed in range(from, from + n):
		var settings := {"teams": 2 + seed % 3, "systems": 3 + seed % 3, "landing_sites": false}
		var plain := Gen.generate(seed, settings, 6)
		settings["landing_sites"] = true
		var t0 := Time.get_ticks_msec()
		var g := Gen.generate(seed, settings, 6)
		ms += Time.get_ticks_msec() - t0
		var ds: Array = []
		var outside := 0
		var top := 0
		for s in g.systems:
			if plain.systems[s.id].has("sites"):
				say.call("seed %d: sites without being asked for" % seed); fails += 1
			var moons := 0
			# Dwarf planets came with the sites, like the home moons, also where the giant asteroid then took the site.
			moons += s.planets.filter(func(w): return str(w[3]) == "dwarf").size() - plain.systems[s.id].planets.filter(func(w): return str(w[3]) == "dwarf").size()
			if not s.sites.is_empty() and s.has("rock_site"):
				say.call("seed %d %s: two sites outside the homes" % [seed, s.name]); fails += 1
			for si in Sites.all(s):
				if int(si.world) < 0:
					rocks += 1
					if absf(GiantAsteroid.gap(s, si.pos)) > 1.0:
						say.call("seed %d %s: the asteroid's site is not on its ground" % [seed, s.name]); fails += 1
				var w: Array = s.planets[si.world] if int(si.world) >= 0 else [GiantAsteroid.of(s).pos, 0.0, 0.0, "giant asteroid"]
				if int(si.world) >= 0 and absf((si.pos as Vector3).distance_to(w[0]) - float(w[1])) > 1.0:
					say.call("seed %d %s: not on the ground" % [seed, s.name]); fails += 1
				if (si.pos as Vector3).length() < Gen.star_reach(s):
					say.call("seed %d %s: in the star's heat" % [seed, s.name]); fails += 1
				for h in [300.0, Sites.SKY_LEAST]:
					if Sites.in_cloud(s, (si.pos as Vector3) + (si.up as Vector3) * h):
						say.call("seed %d %s (%s): something %d m above it" % [seed, s.name, s.type, h]); fails += 1
				if str(w[3]) == "dwarf":
					var ds2: Array = s.jumps.values().map(func(j): return (w[0] as Vector3).distance_to(j))
					dwarfs.append(roundi((ds2.max() - ds2.min()) / 1000.0))
				if si.team >= 0:
					moons += 1
					ds.append(roundi((w[0] as Vector3).distance_to(s.outposts[si.team])))
				else:
					outside += 1
				if si.best:
					top += 1
					best[1] += int(float(Sites._rich_from(s, si.pos)[0]) <= Sites.ORE_NEAR)
			if s.homes.is_empty():
				out[0] += 1
				out[2] += int(not Sites.all(s).is_empty())
				var fit: bool = not s.has("tangle") and not str(s.type) in Sites.NEVER_TYPE and range(s.planets.size()).any(func(i): return Sites.fits(s, i))
				out[1] += int(fit)
				if fit and Sites.all(s).is_empty():
					printerr("SITE note seed %d %s (%s): a solid world, but no clear sky" % [seed, s.name, s.type])
			if s.planets.size() - moons != plain.systems[s.id].planets.size() or s.pockets.size() != plain.systems[s.id].pockets.size():
				say.call("seed %d %s: worlds or fields came or went" % [seed, s.name]); fails += 1
			if not s.homes.is_empty() and moons != s.homes.size():
				say.call("seed %d %s: %d home sites for %d teams" % [seed, s.name, moons, s.homes.size()]); fails += 1
		if not ds.is_empty() and ds.max() - ds.min() > 2:
			say.call("seed %d: home sites at %s m" % [seed, ds]); fails += 1
		if not ds.is_empty():
			homes[ds[0]] = int(homes.get(ds[0], 0)) + 1
		if outside == 0:
			none += 1
			printerr("SITE note seed %d: no site outside (%s)" % [seed, g.systems.filter(func(s): return s.homes.is_empty()).map(func(s): return s.type)])
		best[0] += top
		if top > 1:
			say.call("seed %d: %d best sites" % [seed, top]); fails += 1
	printerr("SITES in %d galaxies: homes at %s m; outside %d systems, %d with a fit world, %d with a site; %d galaxies without one outside; best site in %d, rich field near it in %d; %d ms a galaxy" % [n, homes, out[0], out[1], out[2], none, best[0], best[1], ms / maxi(n, 1)])
	printerr("SITES on dwarf planets: %d, gates apart by %s km" % [dwarfs.size(), dwarfs])
	printerr("SITES on giant asteroids: %d" % rocks)
	printerr("SITE CHECK %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
	quit(0 if fails == 0 else 1)
