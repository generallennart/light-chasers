class_name FabShots
## Dev: a small miner with a fabricator, for the economy test and for stills:
##   --offline --galaxy --seed=3 --fabricator --fab-shots=PREFIX

const BASE := "Prospector"
const ROOM := [Vector3i(-1, 0, 0), Vector3i(0, 0, 0), Vector3i(-1, 0, 1), Vector3i(0, 0, 1)]   # corridor in the Prospector, beside its second store


## base = with a dock and without thrusters, so the economy takes it for a base.
static func design(base := false) -> Dictionary:
	var d: Dictionary = DesignLib.get_design(BASE).duplicate(true)
	d.name = "Fabricator test"
	d.cells = d.cells.filter(func(c): return not Vector3i(c[1], c[2], c[3]) in ROOM)
	d.cells.append([Fabricator.PART, -1, 0, 0, "", "", 0, false])
	if base:
		for c in d.cells:
			if Defs.family(c[0]) == "collector":
				c[0] = "dock"
		d.cells = d.cells.filter(func(c): return not Defs.family(c[0]) in ["thruster", "booster"])
	return d


static func run(econ: Node, prefix: String) -> void:
	var tree := econ.get_tree()
	await tree.create_timer(5.0).timeout
	var arena: Node = econ.arena
	var me: int = econ.multiplayer.get_unique_id()
	var home: Node = econ.team_bases(int(arena.crew[me].team))[0]
	var s: Node = arena.ships[arena.spawn_design(int(arena.crew[me].team), "Fabricator test", home.global_position + Vector3(0, 900, 0), 0.0, 0, design())]
	await tree.create_timer(0.5).timeout
	var i: int = s.types.find(Fabricator.PART)
	var spot: Vector3 = ShipInterior.tile_center(ROOM[2]).lerp(ShipInterior.tile_center(ROOM[3]), 0.5)
	arena._put_on_foot(me, s.ship_id, spot)
	arena._sync_crew(arena.crew)
	await tree.create_timer(1.5).timeout
	Storage.current.put(s, "ferrite", 200)
	for shot in ["idle", "holding", "working", "ready", "hit"]:
		var c: Dictionary = arena.crew[me]
		c["item"] = {"kind": "neutronium", "n": 1} if shot == "holding" else {}
		if shot == "working":
			Fabricator.bring(s, i, "neutronium", 2)
		if shot == "ready":
			s.get_meta("fabs")[i].left = 0.2
		if shot == "hit":
			Fabricator.bring(s, i, "neutronium", 2)
			await tree.create_timer(1.0).timeout
			s._hurt(i, 40.0, arena)
		arena._sync_crew(arena.crew)
		arena.controller._walk_pos = spot
		await tree.create_timer(2.6).timeout
		econ.get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, shot])
		print("fab shot ", shot, " ", Fabricator.line(s, i), " ", s.get_meta("fabs", {}))
	tree.quit(0)
