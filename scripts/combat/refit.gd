class_name Refit
extends RefCounted
## A changed drawing for a ship that is already flying (docked; vision 29 Dec,
## specs/refit-at-dock-plan.md): the ship is made anew under its own number and
## everything it was goes over to it, on every peer. Parts go over by where they
## stand in the drawing, so whatever hangs on a part's number is named here.
##   Refit.swap(arena, ship_id, design)   host
## A new variable of CombatShip has to be named in one of the lists below, else
## --refit-test=same goes red: nothing may be lost without a word.

## Comes from the drawing: setup() makes it, nothing goes over.
const DRAWN := ["ship_id", "design", "types", "cells", "seat_of", "sizes", "cell_owner", "total_cells",
	"facing_of", "zone_of", "max_hp", "shield_max", "store_max", "feed_of", "store_touch", "shield_mods", "radius", "door_set"]
## Nodes, what is kept to save work, and numbers packed for the network again
## every tick: the new ship makes its own.
const OWN := ["interior", "arena_node", "_meshes", "_mats", "_outline", "_ink", "_tag", "_view_team", "_barrels",
	"_parts", "_shield_mesh", "_shield_mat", "_hull_left", "_eye", "_win", "_sign", "_far_hull", "_tank", "_rs", "_rs_at",
	"_hulk", "_take", "_cutaway", "_lamp_power", "_view_mine", "_plans", "_pad_mats", "_looks", "_look_key", "_cloak_look",
	"_alive_key", "_alive_memo", "_family_key", "_family_memo", "_alive_sig", "_of_key", "_of", "_acts_key", "_acts",
	"_thr_key", "_thr", "_ctl_key", "_tank_for", "_tank_solid", "last_ray_tank", "last_ray_cell", "last_ray_lid", "bearing", "_bearing_t",
	"store_bytes", "online_bits", "charge_bytes", "reboot_bytes", "air_bytes", "door_bytes", "ion_bytes", "stun_bytes",
	"arming", "_hacks_shown", "fuel", "shield_power", "net_pos", "net_quat", "_acc_dir"]
## A number for every part, in the order of the parts.
const EACH_PART := ["ghost", "hp", "cooldown", "store", "online", "charges", "hit_time", "ion_t", "ion_free", "ion_emp",
	"_worn", "ruin", "lost", "ruin_shown"]
## {part: value}
const PART_KEYS := ["feed_t", "thrift", "worn", "seal_left", "shots_saved", "house_drones", "drone_rack", "boost_t", "boost_cd",
	"_wind_t", "lost_at", "broke_at", "arm_raised", "raising"]
## The number of one part, -1 = none.
const ONE_PART := ["tractor_mod", "hook_mod", "array_mod", "doors_part", "seed_part"]
## One number for every shield, in the order of shield_mods.
const EACH_SHIELD := ["shield_arc_hp", "_arc_delay"]
## {tile or door: value}: gone with the tile.
const TILES := ["fires", "breaches", "air", "doors", "locked_doors", "air_eaters", "air_low", "sealed", "door_work"]
## Goes over as it is.
const SAME := ["team", "system", "design_name", "shield_hp", "alive", "wreck", "aim_gun1", "aim_gun2", "aim_gun3", "aim_gun4",
	"aim_control", "control_guns", "target_id", "bots_left", "target_module", "reactor_store", "cp_mode",
	"crew_aboard", "helm_manned", "helm_empty_for", "auto_state", "auto_lost", "auto_kept", "auto_name", "cp_used", "oxygen", "air_dt",
	"pod_loaded", "pods_out", "bot_out", "seal_out", "wearing", "fire_clock", "shield_hit_time", "mag_dead", "hacks", "stun",
	"jump_charge", "jump_target", "jump_note", "jump_kind", "cruise", "loading_in", "fwd_accel", "cruise_state", "cruise_cap",
	"_cruise_excess", "normal_top", "own_top", "boosting", "shift_boost", "boost_rest", "boost_empty", "hook_strain", "shield_heat",
	"shield_heat_arc", "_heat_acc", "_heat_rate", "stowed", "cloak", "cloak_t", "cloak_seen", "cloak_by", "cloak_lock", "cloak_last",
	"saws", "tractor_on", "hook_on", "hook_len", "reeling", "tractor_push", "tractor_time", "hold_left", "beam_rest", "beam_held", "beam_last", "beam_free", "array_on", "array_heat", "array_locked",
	"array_end", "last_hit", "last_fired", "battle_left", "_jump_seen", "_det_seen", "wind", "doors_t", "doors_bow", "seed_t",
	"charges_off", "charge_hold", "velocity", "ang_velocity", "_last_volley", "seat_part", "_queued", "inputs", "name_no",
	"net_p", "net_q", "net_dirty", "_prev_pos", "_carry", "hold_range", "hold_set", "helm_mode", "helm_face", "_free_roll",
	"autopilot", "manned_seats", "drones_down", "crew_drones", "drones_lost", "hand_seats", "crew_jobs", "crew_hp", "crew_back",
	"crew_sits", "hand_foe", "_drain_glow"]
## Metas that only save work: worked out again from the ship as it is.
const MEMOS := ["floor_plan", "walk_cache", "interior_tiles", "interior_links", "door_edges", "edge_block", "clone_cells", "roofed",
	"seal_walls", "sensor_memo", "thrust_memo", "hole_ways", "lost_ways", "ways_key", "covered", "drone_floor", "design_value",
	"hud_box", "hud_box_n", "win_key", "win_ver", "reach", "reach_key", "cloak_tile"]
## Metas that are {part: value}.
const PART_METAS := ["pod_back", "plates", "dense", "dense_on", "no_seed", "through", "warhead", "warhead_on"]


## Host: `design` in place of what ship `id` is now. Returns the new ship.
static func swap(arena: Node, id: int, design: Dictionary) -> Node:
	var old: Node = arena.ships[id]
	var n: int = int(old.get_meta("refits", 0)) + 1
	old.set_meta("refits", n)
	# The new one first: at no frame is anybody aboard without a ship.
	arena._spawner.spawn({"id": id, "no": old.name_no, "team": old.team, "design": old.design_name, "design_data": design,
		"slot": old.get_meta("slot", 0), "pos": old.position, "yaw": old.rotation.y, "sys": old.system, "refit": n})
	var now: Node = arena.ships[id]
	# What the others get to see is packed now, not at the next tick: they would
	# have a ship without doors for a moment.
	now.pack_interior()
	now.pack_online()
	Supply.pack(now)
	ShipSystems.pack_ion(now)
	ShipSystems.pack_stun(now)
	old.get_parent().remove_child(old)
	old.queue_free()
	return now


## Every peer: what the ship is, for the one that takes its place.
static func keep(ship: Node) -> Dictionary:
	var was := {"cells": ship.cells, "types": ship.types, "sizes": ship.sizes, "shield_mods": ship.shield_mods, "door_set": ship.door_set,
		"xf": ship.transform, "metas": {}, "marks": ship.design.cells.map(func(c): return c.size() > 7 and c[7])}
	for list: Array in [EACH_PART, PART_KEYS, ONE_PART, EACH_SHIELD, TILES, SAME]:
		for v: String in list:
			was[v] = ship.get(v)
	for m in ship.get_meta_list():
		var v = ship.get_meta(m)
		if not v is Object and not String(m) in MEMOS:
			was.metas[m] = v
	return was


## old part -> new part: the same kind on the same cells.
static func places(was: Dictionary, ship: Node) -> Dictionary:
	var to := {}
	for i in was.types.size():
		var j: int = ship.cell_owner.get(was.cells[i], -1)
		if j >= 0 and ship.types[j] == was.types[i] and ship.cells[j] == was.cells[i] and ship.sizes[j] == was.sizes[i]:
			to[i] = j
	return to


static func give(ship: Node, was: Dictionary) -> void:
	var to := places(was, ship)
	ship.transform = was.xf
	for m in was.metas:
		ship.set_meta(m, _parts_of(was.metas[m], to) if String(m) in PART_METAS and was.metas[m] is Dictionary else was.metas[m])
	for i in ship.get_meta("plates", {}):   # a plate makes its block stronger (FabGear)
		ship.max_hp[i] *= 1.0 + FabGear.PLATE_HP
	for v: String in SAME:
		ship.set(v, was[v])
	for v: String in PART_KEYS:
		ship.set(v, _parts_of(was[v], to))
	for v: String in ONE_PART:
		ship.set(v, to.get(was[v], -1))
	ship.pods_out = PackedInt32Array(Array(was.pods_out).filter(func(i): return to.has(i)).map(func(i): return to[i]))
	for v: String in EACH_PART:
		if was[v].size() < was.types.size():   # not needed yet
			continue
		var now = ship.get(v)
		if now.size() < ship.types.size():
			now.resize(ship.types.size())
		for i in to:
			now[to[i]] = was[v][i]
		ship.set(v, now)
	for i in to:   # planned in the drawing is not the same as lost: the mark goes over as it was
		if i < was.marks.size() and ship.design.cells[to[i]].size() > 7:
			ship.design.cells[to[i]][7] = was.marks[i]
	for v: String in EACH_SHIELD:
		var now = ship.get(v)
		for a in was.shield_mods.size():
			var b: int = ship.shield_mods.find(to.get(was.shield_mods[a], -1))
			if b >= 0:
				now[b] = was[v][a]
		ship.set(v, now)
	for v: String in TILES:
		ship.set(v, _tiles_of(was[v], ship, to, v == "sealed"))
	# The doors are those of the new drawing (QA, 29 Dec: the old ones went over and
	# walled the new rooms in). Open, broken or locked stays with a door that is still there.
	var shut: Dictionary = preload("res://scripts/interior/interior.gd").default_doors(ship)
	for k in shut:
		shut[k] = was.doors.get(k, shut[k])
	ship.doors = shut
	for v: String in ["locked_doors", "door_work"]:
		var now: Dictionary = ship.get(v)
		for k in now.keys():
			if not shut.has(k):
				now.erase(k)


static func _parts_of(d: Dictionary, to: Dictionary) -> Dictionary:
	var out := {}
	for i in d:
		if to.has(i):
			out[to[i]] = d[i]
	return out


static func _tiles_of(d: Dictionary, ship: Node, to: Dictionary, parts: bool) -> Dictionary:
	var out := {}
	for k in d:
		var at: Vector3i = k if k is Vector3i else Vector3i(k.x, k.y, k.z)
		if ship.cell_owner.has(at) and (not parts or to.has(d[k])):
			out[k] = to[d[k]] if parts else d[k]
	return out
