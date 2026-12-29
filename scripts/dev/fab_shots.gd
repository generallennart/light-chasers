class_name FabShots
## Dev: a small miner with a fabricator, for the economy test and for stills:
##   --offline --galaxy --seed=3 --fab-shots=PREFIX

const BASE := "Prospector"
const ROOM := [Vector3i(-1, 0, 0), Vector3i(0, 0, 0), Vector3i(-1, 0, 1), Vector3i(0, 0, 1)]   # corridor in the Prospector, beside its second store


## base = with a dock and without thrusters, so the economy takes it for a base.
static func design(base := false) -> Dictionary:
	var d: Dictionary = DesignLib.get_design(BASE).duplicate(true)
	d.name = "Fabricator test"
	d.cells = d.cells.filter(func(c): return not Vector3i(c[1], c[2], c[3]) in ROOM)
	d.cells.append([Fabricator.PART, -1, 0, 0, "", "", 0, false])
	if base:
		d["base"] = true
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
	if "--fab-beside" in OS.get_cmdline_user_args():   # not in front of the machine
		spot = ShipInterior.tile_center(ROOM[2]) + Vector3(-0.7, 0, 0.6)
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
	# F1 at the machine offers its sheet; a few steps away the one about the crew.
	print("fab sheet at the machine: ", GlanceSheet.id_for(arena.controller))
	arena.controller._show_help = true
	await tree.create_timer(1.0).timeout
	econ.get_viewport().get_texture().get_image().save_png("%s_help.png" % prefix)
	arena.controller._show_help = false
	arena.controller._walk_pos = spot + Vector3(0, 0, 9)
	print("fab sheet away from it: ", GlanceSheet.id_for(arena.controller))
	tree.quit(0)


## Stills for the weapon side: --offline --galaxy --seed=3 --fab-fight=PREFIX
## The enemy frigate carries plates on the left half of its front only, so one
## picture compares plated and bare armour. I sit at the helm with dense shells.
static func fight(econ: Node, prefix: String) -> void:
	var tree := econ.get_tree()
	await tree.create_timer(5.0).timeout
	var arena: Node = econ.arena
	var me: int = econ.multiplayer.get_unique_id()
	var team := int(arena.crew[me].team)
	var base: Vector3 = econ.team_bases(team)[0].global_position + Vector3(0, 1500, 0)
	var s: Node = arena.ships[arena.spawn_design(team, "Vanguard", base, 0.0)]
	var foe: Node = arena.ships[arena.spawn_design(1 - team, "Vanguard", base + Vector3(0, 0, -150), PI)]
	await tree.create_timer(0.5).timeout
	arena._put_in_seat(me, s.ship_id, "helm")
	arena._sync_crew(arena.crew)
	s.target_id = foe.ship_id
	for i in foe.types.size():
		if FabGear.takes(foe, i, "plate") and foe.cells[i].x < 0:
			FabGear.fit(foe, i)
	var guns := range(s.types.size()).filter(func(i): return FabGear.takes(s, i, "dense_shell"))
	for i in guns:
		FabGear.load_dense(s, i, 9)
	await tree.create_timer(3.0).timeout
	var shot := func(name: String) -> void:
		econ.get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, name])
		print("fab shot ", name, " foe at ", s.global_position.distance_to(foe.global_position), " guns ", guns.map(func(i): return FabGear.tile_word(s, i)))
	shot.call("plates")
	# Plates beside a row of thrusters: the same ship seen from its stern corner.
	for i in foe.types.size():
		FabGear.fit(foe, i)
	foe.rotation.y = 0.6
	await tree.create_timer(1.5).timeout
	shot.call("stern")
	foe.rotation.y = PI
	await tree.create_timer(0.5).timeout
	arena._put_in_seat(me, s.ship_id, s.seat_of[guns[0]])
	arena._sync_crew(arena.crew)
	await tree.create_timer(2.5).timeout
	shot.call("gun_tile")
	arena.switch_shells()
	await tree.create_timer(0.6).timeout
	shot.call("gun_tile_dense")
	if "--fab-tile" in OS.get_cmdline_user_args():
		tree.quit(0)
		return
	# A dense and a normal shell side by side, the clock nearly stopped
	# (aimed over the target: it is needed whole below).
	for w in ["cannon", "cannon_m", "cannon_l"]:
		for d in 2:
			var from: Vector3 = s.global_position + Vector3(-9.0 + 18.0 * d, 7, -16)
			arena.fire(s, w, from, (foe.global_position + Vector3(0, 26, 0) - from).normalized() * 165.0, "crew", d == 0)
		await tree.create_timer(0.25).timeout
		Engine.time_scale = 0.02
		await tree.create_timer(0.5, true, false, true).timeout
		shot.call("flight_" + w)
		Engine.time_scale = 1.0
		await tree.create_timer(1.5).timeout
	# Through bare armour into a room, as the gunner reads it.
	for i in foe.types.size():
		if FabGear.plated(foe, i):
			FabGear._set_plate(foe, i, false)
	_through(arena, s, foe, s.seat_of[guns[0]])
	await tree.create_timer(1.0).timeout
	shot.call("through_gunner")
	# The same from the other end: what the crew under fire sees and reads.
	arena._put_in_seat(me, foe.ship_id, "helm")
	arena.crew[me].team = foe.team
	arena._sync_crew(arena.crew)
	foe.target_id = s.ship_id
	await tree.create_timer(2.0).timeout
	for d in 2:
		var from: Vector3 = s.global_position + Vector3(-9.0 + 18.0 * d, 7, -16)
		arena.fire(s, "cannon_m", from, (foe.global_position - from).normalized() * 160.0, "", d == 0)
	await tree.create_timer(0.3).timeout
	Engine.time_scale = 0.02
	await tree.create_timer(0.5, true, false, true).timeout
	shot.call("incoming")
	Engine.time_scale = 1.0
	await tree.create_timer(1.2).timeout
	_through(arena, s, foe, "")
	await tree.create_timer(1.0).timeout
	shot.call("struck")
	tree.quit(0)


## One dense shell straight into a bare armour block with a room behind it.
static func _through(arena: Node, s: Node, foe: Node, seat: String) -> void:
	for i in foe.types.size():
		var inner: int = foe.cell_owner.get(foe.cells[i] + Vector3i(0, 0, 1), -1)
		if Defs.family(foe.types[i]) == "armor" and not FabGear.plated(foe, i) and foe.hp[i] > 0.0 and inner >= 0 and Defs.family(foe.types[inner]) != "armor":
			var at: Vector3 = foe.global_transform * foe.cell_pos(i)
			var dir: Vector3 = foe.global_basis * Vector3(0, 0, 1)
			for sh in foe.shield_arc_hp.size():
				foe.shield_arc_hp[sh] = 0.0
			arena.fire(s, "cannon_m", at - dir * 20.0, dir * 160.0, seat, true)
			break


## Stills of the strange loads: --offline --galaxy --seed=3 --fab-strange=PREFIX
static func strange(econ: Node, prefix: String) -> void:
	var tree := econ.get_tree()
	await tree.create_timer(5.0).timeout
	var arena: Node = econ.arena
	var me: int = econ.multiplayer.get_unique_id()
	var home: Node = econ.team_bases(int(arena.crew[me].team))[0]
	var d := design()
	d.cells = d.cells.duplicate(true) + [["strange_seeder", 5, 0, 0, "", "", 0, false]]
	var s: Node = arena.ships[arena.spawn_design(int(arena.crew[me].team), "Fabricator test", home.global_position + Vector3(0, 900, 0), 0.0, 0, d)]
	await tree.create_timer(0.5).timeout
	var i: int = s.types.find(Fabricator.PART)
	var seeder: int = s.types.find("strange_seeder")
	var spot: Vector3 = ShipInterior.tile_center(ROOM[2]).lerp(ShipInterior.tile_center(ROOM[3]), 0.5)
	arena._put_on_foot(me, s.ship_id, spot)
	arena._sync_crew(arena.crew)
	await tree.create_timer(1.5).timeout
	Storage.current.put(s, "ferrite", 200)
	for shot in ["hold_warhead", "hold_seed", "loaded", "carry_warhead", "seed_ready", "carry_seed", "seeder_empty"]:
		var c: Dictionary = arena.crew[me]
		c["item"] = {"kind": {"hold_warhead": "strange_matter", "hold_seed": "strange_matter", "carry_warhead": "strange_warhead", "carry_seed": "strange_seed"}.get(shot, ""), "n": 1}
		if c.item.kind == "":
			c["item"] = {}
		match shot:
			"hold_seed":
				arena.switch_shells()
			"loaded":
				arena.switch_shells()
				Fabricator.bring(s, i, "strange_matter", 2)
			"carry_warhead":
				Fabricator._state_rw(s, i).merge({"rare": 0, "out": 0, "kind": "", "seed": false}, true)
			"seed_ready":
				Fabricator._state_rw(s, i).merge({"rare": 0, "out": 1, "kind": "strange_matter", "seed": true}, true)
			"seeder_empty":
				FabGear.set_seedless(s, seeder, true)
				spot = ShipInterior.tile_center(s.cells[seeder])
				arena._put_on_foot(me, s.ship_id, spot)
		arena._sync_crew(arena.crew)
		arena.controller._walk_pos = spot
		await tree.create_timer(2.2).timeout
		econ.get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, shot])
		print("fab shot ", shot, " ", Fabricator.line(s, i))
	tree.quit(0)
