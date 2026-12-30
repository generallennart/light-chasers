extends "res://scripts/dev/systems_test.gd"
## Headless check of the prototype weapons (run: -- --offline --spectate --weapons-test):
## families and prices, firing arcs and own-part blocking, pierce and armour
## soak, full friendly fire, aim prediction, synced barrels, flak.
## Prints WEAPONS TEST PASS or the failures and quits.

const BaseBot := preload("res://scripts/combat/bot.gd")
const W_DESIGNS := {
	# A cannon on the nose (gun1), outward = forward.
	"ArcTest": {"name": "ArcTest", "layers": {0: ["h C1h h ", "h H h h ", "T R + T ", "+ + + + "]}},
	# Heavy laser blaster (1x2) on the nose.
	"TwinTest": {"name": "TwinTest", "layers": {0: ["h w1h h ", "h + h h ", "h H h h ", "T R + T ", "+ + + + "]}},
	"Wall": {"name": "Wall", "layers": {0: ["h h h h ", "h h h h ", "h h h h ", "h H h h ", "T R + T ", "+ + + + "]}},
	"ArmourWall": {"name": "ArmourWall", "layers": {0: ["# # # # ", "h h h h ", "h h h h ", "h H h h ", "T R + T ", "+ + + + "]}},
	"LaserTest": {"name": "LaserTest", "layers": {0: ["h L1h h ", "h H h h ", "T R + T ", "+ + + + "]}},
	"PilotTest": {"name": "PilotTest", "layers": {0: ["Lph Lph ", "h H h h ", "T R + T ", "+ + + + "]}},
	"BoostTest": {"name": "BoostTest", "layers": {0: ["h H h h ", "T R + T ", "+ + + + ", "] h h ] "]}},
	# Sun sitter (heat finding): three rows of armour ahead of the cockpit.
	"SunBow": {"name": "SunBow", "layers": {0: ["# # # # ", "# # # # ", "# # # # ", "h H h h ", "T R + T ", "+ + + + "]}},
	# Sun hideout tests (G 12-18 shields take the heat): a nose shield ahead
	# of the cockpit; L = the big generator with two reactors.
	"SunShield": {"name": "SunShield", "layers": {0: ["h SfSfh ", "h SfSfh ", "h SfSfh ", "h H h h ", "T R + T ", "+ + + + "]}},
	"SunShieldL": {"name": "SunShieldL", "layers": {0: ["h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h h H h h ", "T R + R T ", "+ + + + + "]}},
	# Purpose-built sun harvester: big nose shield, two reactors for it,
	# four collectors and a hold.
	"SunHarvester": {"name": "SunHarvester", "layers": {0: ["h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "& & H & & ", "QaQah QbQb", "QaQah QbQb", "T R + R T ", "+ + + + + "]}},
	"SunHarvesterL": {"name": "SunHarvesterL", "layers": {0: ["h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "h sfsfsfh ", "& & H & & ", "QaQah QbQb", "QaQah QbQb", "T r r r T ", "+ r r r + ", "+ r r r + "]}},
	"Flak": {"name": "Flak", "layers": {0: ["h a h h ", "h + h h ", "h H h h ", "T R + T ", "+ + + + "]}},
}


## Degrees up and metres from its middle where a ship may sit at an Outpost.
const HOLE_SPOTS: Array[Vector2i] = [Vector2i(-90, 60), Vector2i(-90, 100), Vector2i(-75, 60), Vector2i(-75, 100), Vector2i(-60, 60), Vector2i(-60, 100),
	Vector2i(-30, 100), Vector2i(-30, 300), Vector2i(15, 300), Vector2i(30, 300), Vector2i(45, 300), Vector2i(60, 100), Vector2i(60, 300), Vector2i(75, 100), Vector2i(90, 100)]

func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	await _frames(3)
	if arena.galaxy != null and Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--sun-sit")):
		await _sun_sit()
	elif arena.galaxy != null and Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--belt-fight")):
		await _belt_fight()
	elif arena.galaxy != null:
		# -- --offline --spectate --weapons-test --galaxy --seed=3: the
		# system-local cases only (space-local guard "missile_cross").
		await _galaxy_cases()
	elif "--only-outpost-plan" in OS.get_cmdline_user_args():
		_outpost_plan_check()
	elif "--only-reactor" in OS.get_cmdline_user_args():
		await _reactor_check()
	elif "--only-stations" in OS.get_cmdline_user_args():
		await _stations_check()
	elif "--only-depth" in OS.get_cmdline_user_args():
		await _depth_check()
	elif "--only-holds" in OS.get_cmdline_user_args():
		await _holds_check()
	elif "--only-point" in OS.get_cmdline_user_args():
		await _point_check()
	elif "--nose-table" in OS.get_cmdline_user_args():
		await _nose_table()
	elif "--still-table" in OS.get_cmdline_user_args():
		await _still_table()
	else:
		await _run()
	print("WEAPONS TEST %s" % ("PASS" if fails.is_empty() else "FAIL"))
	for f in fails:
		print("  FAIL: ", f)
	get_tree().quit(0 if fails.is_empty() else 1)


func _spawn_w(team: int, design: String, pos: Vector3, yaw := 0.0) -> Node:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	var d := DesignLib.normalize(W_DESIGNS[design])
	arena._spawner.spawn({"id": id, "team": team, "design": design, "design_data": d, "slot": 0, "pos": pos, "yaw": yaw})
	return arena.ships[id]


## Width in x of a design cell's part.
func edge_w(c: Array) -> int:
	return Defs.MODULES[c[0]].get("size", Vector3i.ONE).x


## Shooter at the origin facing -Z, the other ship gap metres ahead.
func _two(a: String, b: String, b_team: int, gap := 60.0) -> Array:
	await _clear()
	arena._projectiles.clear()
	var base := Vector3(0, 400, 0)
	var s1 := _spawn_w(0, a, base, 0.0)
	var s2 := _spawn_w(b_team, b, base + Vector3(0, 0, -gap), 0.0)
	await _frames(3)
	_occupy(s1, "gun1")
	_occupy(s1, "helm")
	_occupy(s2, "helm")
	return [s1, s2]


func _hp(s: Node) -> float:
	var t := 0.0
	for v in s.hp:
		t += v
	return t


func _dps(t: String) -> float:
	var w: Dictionary = Defs.WEAPONS[Defs.MODULES[t].weapon]
	return w.damage * w.burst * w.get("barrels", 1) / w.charge


func _value(t: String) -> float:
	return EconDefs.value_of(EconDefs.part_cost(t))


func _run() -> void:
	# --- Families, prices, hidden later parts.
	var fams := {"laser": ["laser_lite", "laser", "laser_m", "laser_l"], "cannon": ["cannon_lite", "cannon", "cannon_m", "cannon_l"],
		"rocket": ["rocket_lite", "rocket", "rocket_m", "rocket_l"]}
	var ok := true
	for f in fams:
		for t in fams[f]:
			var w: Dictionary = Defs.WEAPONS.get(Defs.MODULES[t].get("weapon", ""), {})
			if Defs.family(t) != f or not w.has("arc") or not w.has("look") or not EconDefs.RECIPES.has(t) or not DesignLib.BIBLE.has(t):
				ok = false
				print("    missing data: ", t)
			if f != "laser" and not EconDefs.AMMO.has(t):
				ok = false
				print("    no ammo: ", t)
			if absf(_value(t) - DesignLib.BIBLE[t].value) > 0.5:
				ok = false
				print("    recipe value %s %.0f != bible %d" % [t, _value(t), DesignLib.BIBLE[t].value])
	_check(ok, "every weapon variant has family, arc, look, recipe, bible value and ammo")
	ok = true
	for f in fams:
		var s_rate := _dps(fams[f][1]) / _value(fams[f][1])
		for t in [fams[f][2], fams[f][3]]:
			if _dps(t) / _value(t) < s_rate * 0.99:
				ok = false
				print("    %s: %.3f dps/value < S %.3f" % [t, _dps(t) / _value(t), s_rate])
		if _dps(fams[f][0]) / _value(fams[f][0]) > s_rate * 1.01:
			ok = false
			print("    %s cheap part beats S per value" % fams[f][0])
	_check(ok, "bigger guns are better per value, cheap ones a bit worse")
	var hidden := 0
	for t in Defs.MODULES:
		if Defs.MODULES[t].get("hidden", false) and not Defs.MODULES[t].has("base_only"):
			hidden += 1
	_check(hidden == 2 and not Defs.MODULES.saw.has("hidden") and not Defs.MODULES.laser.has("hidden") and not Defs.MODULES.tractor.has("hidden"), "2 later parts hidden (saw and tractor shown), prototype parts shown")
	# Bots pick from CATEGORIES alone; they do not fly the saw well enough to buy it (vision, 29 Dec).
	_check("Sawfish" in DesignLib.group("Boarding") and not Designs.CATEGORIES.values().any(func(l: Array) -> bool: return "Sawfish" in l), "a person finds the Sawfish under Boarding, bots never buy it")

	# --- Arcs and own-part blocking.
	var pr := await _two("ArcTest", "Wall", 1)
	var a = pr[0]
	var b = pr[1]
	var g: int = _find(a, "cannon")
	var fwd: Vector3 = -a.global_basis.z
	_check(Gunnery.gun_dir(a, g) == Vector3(0, 0, -1), "a nose gun faces forward")
	_check(Gunnery.can_bear(a, g, fwd) == "", "nose cannon bears forward")
	# Enemy ahead: prediction names it (before the shots below can break it).
	var ph0: Dictionary = Gunnery.predict_hit(a, g, fwd)
	_check(ph0.enemy and ph0.ship_id == b.ship_id and ph0.module >= 0 and ph0.in_arc, "aim prediction finds the enemy part ahead (%s)" % str(ph0))
	_check(Gunnery.can_bear(a, g, a.global_basis.x) == "arc", "cannon (57 deg) cannot fire sideways")
	_check(Gunnery.can_bear(a, g, (fwd + a.global_basis.x * 0.5).normalized()) == "", "cannon fires 27 deg off its nose")
	a.facing_of[g] = "back"
	_check(Gunnery.can_bear(a, g, -fwd) == "blocked", "a gun facing back is blocked by its own helm")
	var ph: Dictionary = Gunnery.predict_hit(a, g, -fwd)
	_check(ph.own_block and ph.ship_id == a.ship_id, "aim prediction flags own-part blocking")
	# A volley out of arc holds fire and keeps its charge.
	a.cooldown[g] = 0.0
	a.inputs["gun1"] = {"aim": fwd, "volley": 1}
	await _frames(20)
	_check(arena._projectiles.is_empty() and a.cooldown[g] <= 0.0, "out-of-arc gun holds its fire and charge")
	a.facing_of[g] = ""
	a.inputs["gun1"] = {"aim": fwd, "volley": 2}
	await _frames(4)
	_check(arena._projectiles.size() == 1, "in arc the same click fires (%d shots)" % arena._projectiles.size())
	await _frames(20)
	_check(a.bearing.get("gun1", [0, 0]) == [1, 1], "ship.bearing says 1/1 guns in arc (%s)" % str(a.bearing.get("gun1")))

	# --- Pierce and armour soak.
	pr = await _two("ArcTest", "Wall", 1)
	b = pr[1]
	var first: int = b.cell_owner[Vector3i(0, 0, -2)]
	var hits: Array = Gunnery.pierce_hit(b, first, Vector3.ZERO, Vector3(0, 0, 1), Defs.WEAPONS.cannon_m, arena)
	_check(hits.size() == 3, "large cannon (pierce 2) goes through 3 hull parts (%d)" % hits.size())
	hits = Gunnery.pierce_hit(b, b.cell_owner[Vector3i(1, 0, -2)], Vector3.ZERO, Vector3(0, 0, 1), Defs.WEAPONS.laser, arena)
	_check(hits.size() == 1, "a laser bolt stops in the first part")
	pr = await _two("ArcTest", "ArmourWall", 1)
	b = pr[1]
	var arm: int = b.cell_owner[Vector3i(0, 0, -2)]
	hits = Gunnery.pierce_hit(b, arm, Vector3.ZERO, Vector3(0, 0, 1), Defs.WEAPONS.cannon_m, arena)
	_check(hits.size() == 2, "armour eats 2 of the large cannon's pierce (%d parts)" % hits.size())
	var arm2: int = b.cell_owner[Vector3i(1, 0, -2)]
	hits = Gunnery.pierce_hit(b, arm2, Vector3.ZERO, Vector3(0, 0, 1), Defs.WEAPONS.laser, arena)
	_check(absf(hits[0][1] - (Defs.WEAPONS.laser.damage - Defs.MODULES.armor.soak)) < 0.1,
		"armour soaks %d off a laser bolt (%.0f dealt)" % [Defs.MODULES.armor.soak, hits[0][1]])

	# --- Full friendly fire.
	pr = await _two("ArcTest", "Wall", 0)
	a = pr[0]
	b = pr[1]
	g = _find(a, "cannon")
	fwd = -a.global_basis.z
	ph = Gunnery.predict_hit(a, g, fwd)
	_check(ph.ally and not ph.enemy, "aim prediction warns: ally in the line")
	var hp0 := _hp(b)
	var own0 := _hp(a)
	var muzzle: Vector3 = a.global_transform * a.cell_pos(g) + fwd * 3.6
	arena.fire(a, "cannon", muzzle, fwd * Clarity.speed(Defs.WEAPONS.cannon), "gun1")
	await _frames(40)
	_check(_hp(b) < hp0 - 1.0 and absf(_hp(a) - own0) < 0.01, "friendly fire: the shot hits the ally, never its own ship")
	Net.settings.friendly_fire = false
	pr = await _two("ArcTest", "Wall", 0)
	a = pr[0]
	b = pr[1]
	hp0 = _hp(b)
	arena.fire(a, "cannon", muzzle, fwd * Clarity.speed(Defs.WEAPONS.cannon), "gun1")
	await _frames(40)
	_check(absf(_hp(b) - hp0) < 0.01, "friendly fire off: shots pass through allies")
	Net.settings.friendly_fire = true
	# Bots hold fire with an ally in the line.
	_check(not BotBrain._clear_shot(a, "gun1", fwd), "bots hold fire when an ally is in the line")

	# --- Synced barrels: a heavy laser volley is 2 barrels x 3 bolts.
	await _clear()
	arena._projectiles.clear()
	a = _spawn_w(0, "TwinTest", Vector3(0, 400, 0))
	await _frames(3)
	_occupy(a, "gun1")
	g = _find(a, "laser_m")
	a.cooldown[g] = 0.0
	a.inputs["gun1"] = {"aim": -a.global_basis.z, "volley": 1}
	await _frames(40)
	_check(arena._projectiles.size() == 6, "heavy laser fires 2 synced barrels x 3 (%d bolts)" % arena._projectiles.size())

	# --- Flak bursts hurt every missile near the burst.
	await _clear()
	arena._projectiles.clear()
	a = _spawn_w(0, "Flak", Vector3(0, 400, 0))
	await _frames(3)
	var f: int = _find(a, "pd_l")
	var at: Vector3 = a.global_position + Vector3(0, 0, -120)
	for k in 2:
		arena._projectiles[90000 + k] = {"pos": at + Vector3(k * 6.0, 0, 0), "vel": Vector3.ZERO, "weapon": "rocket", "team": 1,
			"owner": 0, "seat": "", "life": 5.0, "hp": 10.0, "target": 0, "aim_ship": 0, "near": INF, "near_pos": at}
	var cd: float = arena.point_defense(a, f)
	_check(cd > 0.0 and arena._projectiles[90000].hp < 10.0 and arena._projectiles[90001].hp < 10.0,
		"flak at 120 m hits both missiles in its burst")
	var pd_cd: float = arena.point_defense(a, f)
	arena._projectiles.clear()
	_check(pd_cd > 0.0, "flak keeps firing while missiles are in range")

	# --- Energy (Supply): a laser holds 4 volleys, then waits for a battery.
	await _clear()
	arena._projectiles.clear()
	a = _spawn_w(0, "LaserTest", Vector3(0, 400, 0))
	await _frames(3)
	_occupy(a, "gun1")
	_occupy(a, "helm")
	g = _find(a, "laser")
	_check(ShipSystems.shots_left(a, g) == Vector2i(4, 4) and ShipSystems.supply_kind(a, g) == "energy", "laser starts with 4 of 4 shots")
	var id0: int = arena._next_proj_id
	for k in 5:
		a.cooldown[g] = 0.0
		a.inputs["gun1"] = {"aim": -a.global_basis.z, "volley": 10 + k}
		await _frames(30)
	var fired: int = arena._next_proj_id - id0
	_check(ShipSystems.shots_left(a, g).x == 0 and fired == 12, "4 volleys empty the battery, the 5th holds fire (%d bolts)" % fired)
	var r: int = _find(a, "reactor")
	a.reactor_store = 1.0
	_check(a.cell_source_ready(r) and a.cell_source_take(r) and not a.cell_source_ready(r), "the reactor hands over one ready battery")
	_check(a.cell_sink_wants(g), "an empty laser wants a battery")
	a.cell_sink_add(g)
	_check(ShipSystems.shots_left(a, g).x == 4, "one battery refills the laser completely")
	await _frames(60)
	_check(a.reactor_store > 0.05, "the reactor makes the next battery over time (%.2f)" % a.reactor_store)
	# Thrusters burn battery and give no thrust when empty.
	var th: int = _find(a, "thruster")
	var full: float = a.store[th]
	a.inputs["helm"] = {"move": Vector3(0, 0, -1), "turn": Vector3.ZERO}
	await _frames(60)
	_check(a.store[th] < full - 0.005 and a.store[th] > full - 0.05, "travel thrusting (no enemy within %d m) only sips the batteries (%.2f -> %.2f)" % [int(Supply.TRAVEL_RANGE), full, a.store[th]])
	var foe := _spawn_w(1, "Wall", a.global_position + Vector3(300, 0, 0))
	await _frames(2)
	a.set_meta("enemy_near_t", -100000)
	full = a.store[th]
	await _frames(60)
	_check(a.store[th] < full - 0.05, "in a fight thrusting drains the thrusters' batteries (%.2f -> %.2f)" % [full, a.store[th]])
	foe.queue_free()
	arena.ships.erase(foe.ship_id)
	for k in a.types.size():
		if Defs.family(a.types[k]) == "thruster":
			a.store[k] = 0.0
	a.velocity = Vector3.ZERO
	await _frames(30)
	# G Q15: with no working thruster a ship only drifts (Defs.DRIFT_ACCEL).
	_check(a.velocity.length() <= Defs.DRIFT_ACCEL * 0.5 + 0.05, "empty thrusters give no thrust, only the slow drift (%.2f m/s)" % a.velocity.length())

	# --- Pilot guns: forward only, fire from the cockpit battery.
	await _clear()
	arena._projectiles.clear()
	a = _spawn_w(0, "PilotTest", Vector3(0, 400, 0))
	await _frames(3)
	_occupy(a, "helm")
	var h: int = _find(a, "helm")
	var pg: int = _find(a, "laser")
	a.facing_of[pg] = "left"
	_check(Gunnery.gun_dir(a, pg) == Vector3(0, 0, -1), "a pilot gun faces forward whatever its facing")
	_check(ShipSystems.shots_left(a, pg) == ShipSystems.shots_left(a, h), "pilot gun shows the cockpit's battery")
	var before: float = a.store[h]
	var own_before: float = a.store[pg]
	for k in a.types.size():
		a.cooldown[k] = 0.0
	a.inputs["helm"] = {"volley": 1}
	await _frames(30)
	_check(arena._projectiles.size() == 6 and absf(a.store[h] - (before - 1.0)) < 0.01 and a.store[pg] == own_before,
		"a pilot volley fires both guns for 1 cockpit segment (%d bolts, %.1f -> %.1f)" % [arena._projectiles.size(), before, a.store[h]])

	# --- Solo shuttles: volleys per cockpit battery (target 4-6, G's rhythm).
	for sname in ["Sparrow", "Mosquito"]:
		await _clear()
		arena._projectiles.clear()
		a = _spawn(0, sname, Vector3(0, 400, 0))
		await _frames(3)
		_occupy(a, "helm")
		var n := 0
		for k in 12:
			for q in a.types.size():
				a.cooldown[q] = 0.0
			var id1: int = arena._next_proj_id
			a.inputs["helm"] = {"volley": 100 + k}
			await _frames(25)
			if arena._next_proj_id > id1:
				n += 1
		_check(n >= 6 and n <= 9, "%s: %d pilot volleys per cockpit battery (want 6-9)" % [sname, n])

	# --- Ammo: built-in magazine, loaded by hand.
	pr = await _two("ArcTest", "Wall", 1)
	a = pr[0]
	g = _find(a, "cannon")
	_check(ShipSystems.shots_left(a, g) == Vector2i(9, 9) and Supply.ammo_kind("cannon") == "shell", "cannon magazine holds 9 shells")
	_stores()
	a.store[g] = 2.0
	_check(a.ammo_room(g) == 7 and a.load_ammo(g, 10) == 7 and ShipSystems.shots_left(a, g).x == 9, "load_ammo takes only what fits")

	# --- Fragile parts: a thruster pops and hurts its neighbours.
	await _clear()
	a = _spawn_w(0, "LaserTest", Vector3(0, 400, 0))
	await _frames(3)
	th = _find(a, "thruster")
	var near_hp: float = _hp(a) - a.hp[th]
	a._hurt(th, 9999.0, arena)
	_check(_hp(a) < near_hp - 1.0, "a dying thruster pops and dents its neighbours")

	# --- Shots meet in flight (G Q19).
	await _clear()
	arena._projectiles.clear()
	var sa := _spawn_w(0, "LaserTest", Vector3(0, 400, 0))
	var sb := _spawn_w(1, "LaserTest", Vector3(0, 400, -3000))
	await _frames(2)
	var meet := func(wa: String, wb: String) -> Array:
		arena._projectiles.clear()
		var ia: int = arena._next_proj_id
		arena.fire(sa, wa, Vector3(80, 600, 0), Vector3(0, 0, -Clarity.speed(Defs.WEAPONS[wa])))
		var ib: int = arena._next_proj_id
		arena.fire(sb, wb, Vector3(80, 600, -90), Vector3(0, 0, Clarity.speed(Defs.WEAPONS[wb])))
		await _frames(30)
		return [arena._projectiles.has(ia), arena._projectiles.has(ib)]
	var mr: Array = await meet.call("cannon", "laser")
	_check(mr == [true, false], "a bullet destroys a laser bolt and flies on (%s)" % str(mr))
	mr = await meet.call("laser", "emp")
	_check(mr == [true, true], "lasers and EMP shots pass each other (%s)" % str(mr))
	mr = await meet.call("cannon", "emp")
	_check(mr == [true, false], "a bullet destroys an EMP shot (%s)" % str(mr))
	mr = await meet.call("cannon_l", "rocket_lite")
	_check(mr == [true, false], "a heavy shell pops a small missile and flies on (%s)" % str(mr))
	mr = await meet.call("laser_lite", "rocket_l")
	_check(mr == [false, false], "a bolt that pops a big missile is stopped by it (%s)" % str(mr))

	# --- Missiles (G Q20): home on the aimed part, limited turn rate.
	var wr: Dictionary = Defs.WEAPONS.rocket
	var part := 0
	for i in sb.types.size():
		if sb.global_transform * sb.cell_pos(i) != sb.global_position:
			part = i
	var part_at: Vector3 = sb.global_transform * sb.cell_pos(part)
	var mpos: Vector3 = sb.global_position + Vector3(0, 0, 200)
	var mvel: Vector3 = Vector3(0, 0, -Clarity.speed(wr))
	for k in 60:
		mvel = arena.steer_missile(sb, part, mpos, mvel, wr, 1.0 / 60.0)
		mpos += mvel * (1.0 / 60.0)
	_check(mvel.normalized().dot((part_at - mpos).normalized()) > 0.99, "a missile steers at the part it was aimed at")
	var side: Vector3 = arena.steer_missile(sb, part, sb.global_position + Vector3(0, 0, 100), Vector3(Clarity.speed(wr), 0, 0), wr, 0.1)
	_check(Vector3.RIGHT.angle_to(side.normalized()) <= float(wr.homing) * 0.1 + 0.001, "a missile turns at most its homing rate (dodgeable)")
	# Cosmoteer flight: slow kick out of the launcher, coast, then the motor lights.
	var kv := Vector3(0, 0, -Clarity.speed(wr) * float(wr.launch))
	var coast: Vector3 = arena.missile_step(sb, part, Vector3.ZERO, kv, wr, 0.05, 0.05)
	_check(coast == kv, "a fresh missile coasts straight before its motor lights")
	var mv := kv
	var age := 0.0
	for k in 180:
		age += 1.0 / 60.0
		mv = arena.missile_step(sb, part, Vector3(0, 400, 200), mv, wr, 1.0 / 60.0, age)
	_check(absf(mv.length() - Clarity.speed(wr)) < 0.5, "then it accelerates to top speed")

	# --- Bombs steer a little (vision 24 Dec): seen, said, one pass, never a new target.
	for bn in ["firebomb", "breachbomb"]:
		var bw: Dictionary = Defs.WEAPONS[bn]
		_check(bw.has("turns") and not bw.has("homing") and float(bw.get("turns", 9.0)) * (Clarity.speed(bw) + 40.0) < 2.7, "%s turns less than a Ranger pulls sideways (2.7 m/s2), even thrown from a fast ship" % bn)
		var throw := func(off: Vector3, locked: bool) -> Dictionary:
			sa.target_id = sb.ship_id if locked else 0
			sa.target_module = part
			var bid0: int = arena._next_proj_id
			arena.fire(sa, bn, part_at + Vector3(0, 0, 200) + off, Vector3(0, 0, -Clarity.speed(bw)))
			var shot: Dictionary = arena._projectiles[bid0].duplicate()
			arena._projectiles.erase(bid0)
			return shot
		var fly := func(shot: Dictionary, secs: float) -> float:
			var near := INF
			for k in int(secs * 60.0):
				arena._home(shot, bw, 1.0 / 60.0)
				shot.pos += shot.vel / 60.0
				near = minf(near, shot.pos.distance_to(part_at))
			return near
		var shot1: Dictionary = throw.call(Vector3(5, 0, 0), true)
		_check(shot1.target == sb.ship_id and shot1.module == part, "%s goes for the locked ship's part" % bn)
		_check(fly.call(shot1, 5.0) < 2.0, "%s thrown 5 m wide steers onto the part" % bn)
		var gone: Vector3 = shot1.vel
		_check(shot1.target == 0, "%s is done with its target once past it" % bn)
		fly.call(shot1, 6.0)
		_check(shot1.vel.is_equal_approx(gone) and shot1.target == 0, "%s never comes round for a second pass" % bn)
		_check(fly.call(throw.call(Vector3(70, 0, 0), true), 6.0) > 20.0, "%s can't make a sharp turn" % bn)
		# The ship that flies on is hit; the one that burns aside is not.
		var was_at: Vector3 = sb.global_position
		for burns in [false, true]:
			var chase: Dictionary = throw.call(Vector3.ZERO, true)
			sb.velocity = Vector3.ZERO if burns else Vector3(20, 0, 0)
			chase.vel = chase.vel + sb.velocity
			var close := INF
			for k in 300:
				var spot: Vector3 = sb.global_transform * sb.cell_pos(part)
				close = minf(close, chase.pos.distance_to(spot))
				if burns and chase.pos.distance_to(spot) < 180.0:
					sb.velocity.x += 2.7 / 60.0
				arena._home(chase, bw, 1.0 / 60.0)
				chase.pos += chase.vel / 60.0
				sb.global_position += sb.velocity / 60.0
			sb.global_position = was_at
			sb.velocity = Vector3.ZERO
			if burns:
				_check(close > 4.0, "%s: a ship that sidesteps as a Ranger can, from the throw on, shakes it off (%.1f m)" % [bn, close])
			else:
				_check(close < 2.0, "%s: a ship that flies on as it did is hit (%.1f m)" % [bn, close])
		var loose: Dictionary = throw.call(Vector3(20, 0, 0), false)
		var held: Vector3 = loose.vel
		fly.call(loose, 3.0)
		_check(loose.target == 0 and loose.vel.is_equal_approx(held), "%s thrown with nothing locked flies straight, it picks nobody" % bn)
		var orphan: Dictionary = throw.call(Vector3(20, 0, 0), true)
		orphan.target = 999999
		fly.call(orphan, 3.0)
		_check(orphan.vel.is_equal_approx(held), "%s whose target is gone takes no other" % bn)
		_check(load("res://scripts/builder/ship_builder.gd").weapon_effect(bn).contains("teers a little: a sharp turn shakes it off"), "%s says so on its card" % bn)
		var ball := MeshInstance3D.new()
		ball.mesh = SphereMesh.new()
		arena.add_child(ball)
		ShotLook.side_jet(ball, Vector3(0, 0, -60), Vector3(0, 0, -60), 1.0 / 60.0)
		_check(ball.get_child_count() == 0, "%s flying straight shows no side jet" % bn)
		ShotLook.side_jet(ball, Vector3(0, 0, -60), Vector3(0.4, 0, -60), 1.0 / 60.0)
		var jet: Node3D = ball.get_node_or_null("SideJet")
		_check(jet != null and jet.visible and jet.global_basis.y.x < -0.9, "%s turning right blows its jet out to the left" % bn)
		ball.queue_free()

	# Bots break away from some bombs, not from all (vision: people do not always look).
	var seen := 0
	for k in 400:
		seen += int(BotDodge.notices(sb, 1000 + k))
	_check(absf(seen / 400.0 - BotDodge.LOOKS) < 0.1 and BotDodge.LOOKS > 0.2 and BotDodge.LOOKS < 0.8, "bots notice some bombs, not all (%d of 400)" % seen)
	var second := 0
	for k in 400:
		second += int(BotDodge.notices(sb, 5000 + k, 2))
	_check(second > seen + 40, "a ram that came once is watched for (%d, then %d of 400)" % [seen, second])
	sa.target_id = sb.ship_id
	sa.target_module = part
	sb.set_meta("bomb_volleys", {})
	# The same duel in another match answers other volleys (vision 24 Dec).
	var looked := []
	for roll in [11, 12, 11]:
		arena.set_meta("bot_luck", roll)
		looked.append(range(60).map(func(v): return BotDodge.notices(sb, v * 1000 + sa.ship_id)))
	arena.remove_meta("bot_luck")
	_check(looked[0] != looked[1] and looked[0] == looked[2], "what a bot notices differs from match to match, not within one")
	arena.remove_meta("bot_luck")
	_check(BotDodge.luck(sb) == BotDodge.luck(sa) and arena.has_meta("bot_luck"), "one roll for the whole match")
	while not BotDodge.notices(sb, BotDodge.volley_of(sb, -1, sa.ship_id)):   # the next volley is one it sees
		var vs: Dictionary = sb.get_meta("bomb_volleys")
		vs[sa.ship_id] = [int(vs[sa.ship_id][0]), -INF, {}]
	var bomb_id: int = arena._next_proj_id
	arena.fire(sa, "firebomb", sb.global_position + Vector3(0, 0, 250), Vector3(0, 0, -60))
	var at_once: Vector3 = BotDodge.way_out(sb, arena)
	sb.set_meta("dodge_from", Defs.game_time() - 2.0)
	var breaks: Vector3 = BotDodge.way_out(sb, arena)
	_check(at_once == Vector3.ZERO and breaks != Vector3.ZERO and absf(breaks.z) < 0.1, "a bot that noticed breaks across the bomb's way, a second later (%s)" % breaks)
	_check(BotDodge.volley_of(sb, 70001, sa.ship_id) == BotDodge.volley_of(sb, 70002, sa.ship_id), "bombs thrown together get one answer")
	# A person's ram counts its runs like a bot's: the warning begins them.
	var one := BotDodge.run_of(sb, sa)
	var still := BotDodge.run_of(sb, sa)
	var rs: Dictionary = sb.get_meta("ram_runs_seen")
	rs[sa.ship_id][1] = Defs.game_time() - BotDodge.RUN_PAUSE - 0.1
	_check(one == 1 and still == 1 and BotDodge.run_of(sb, sa) == 2, "each ram run is noticed or not on its own, whoever flies it")
	arena._projectiles.erase(bomb_id)

	# A bot pilot leads for the bomb that is loaded, and its guns never wait 13 s for it.
	await _clear()
	var fire_id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": fire_id, "team": 0, "design": "Firestarter", "design_data": DesignLib.get_design("Firestarter"), "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	await get_tree().physics_frame
	var fs = arena.ships[fire_id]
	var bombs := []
	for i in fs.types.size():
		if Defs.MODULES[fs.types[i]].has("weapon"):
			fs.charges[i] = 1.0
			fs.seat_of[i] = "helm"   # the laser too: a gunner has it on this ship
			if Defs.WEAPONS[Defs.MODULES[fs.types[i]].weapon].has("turns"):
				bombs.append(i)
	_check(bombs.size() == 3 and BotAim.loaded_bomb(fs, "helm") in ["firebomb", "breachbomb"], "a bot pilot with a bomb loaded aims the bomb")
	for i in bombs:
		fs.charges[i] = 0.2
	_check(BotAim.loaded_bomb(fs, "helm") == "" and BotAim.seat_ready(fs, "helm"), "no bomb loaded: it aims and fires the laser, which waits for no bomb")

	# With the nose 9 degrees off the line it keeps the fire bomb and still fires
	# the stun EMP, from 150 m too (it never fired one: QA round 62).
	await _clear()
	var st_id: int = arena._next_ship_id
	arena._next_ship_id += 2
	arena._spawner.spawn({"id": st_id, "team": 0, "design": "Stun Ranger", "design_data": DesignLib.get_design("Stun Ranger"), "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	arena._spawner.spawn({"id": st_id + 1, "team": 1, "design": "Ranger", "design_data": DesignLib.get_design("Ranger"), "slot": 0, "pos": Vector3(0, 400, -150).rotated(Vector3.UP, deg_to_rad(9.0)), "yaw": 0.0})
	await get_tree().physics_frame
	var stn = arena.ships[st_id]
	stn.target_id = st_id + 1
	for i in stn.types.size():
		stn.charges[i] = 1.0
	var clicks: int = stn.get_meta("bot_volley_helm", 0)
	var told: Dictionary = BotBrain.think(stn, "helm", arena)
	_check(BotAim.loaded_bomb(stn, "helm") == "firebomb" and int(told.get("volley", 0)) == clicks + 1 and told.get("hold_bomb", false), "nose 9 degrees off: the stun EMP leaves, the fire bomb waits (%s)" % [told])
	_check(ShipSystems.stun_who(["helm"]) == "PILOT STUNNED" and ShipSystems.stun_who(["gun1", "helm"]) == "2 STUNNED", "who is stunned goes by name")
	var gun: int = range(stn.types.size()).filter(func(i): return stn.seat_of[i] == "gun1" and Defs.MODULES[stn.types[i]].has("weapon"))[0]
	ShipSystems.ion_shot(stn, gun, Defs.ION_TIME)
	var bar: GDScript = load("res://scripts/clarity/volley_bar.gd")
	var whole: String = bar.meanwhile(stn, "gun1")
	stn.hp[gun] = stn.max_hp[gun] * 0.5
	_check(whole == "" and bar.meanwhile(stn, "gun1").contains("repair it meanwhile"), "a hurt gun that is off: its gunner reads that it can be repaired meanwhile")

	# The Outpost: wherever a frigate stands, level or above, both roof guns
	# reach it. With one it sat in front of the base unhurt (1 raid in 5).
	await _clear()
	var op_id: int = arena._next_ship_id
	arena._next_ship_id += 2
	arena._spawner.spawn({"id": op_id, "team": 0, "design": "Outpost", "design_data": Outpost.design(), "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	arena._spawner.spawn({"id": op_id + 1, "team": 1, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, 400, -300), "yaw": 0.0})
	await get_tree().physics_frame
	var op = arena.ships[op_id]
	# Its drawing: rooms at their true size, no cell in two of them, also not with
	# all that is sold for its roof (until 29 Dec 2026 46 of 267 cells were).
	var drawn: Array = Outpost.design().cells
	var twice := _cells_twice(drawn + Roof.PARTS.map(func(p): return [p[1], p[2], p[3], p[4]]))
	_check(_cells_twice([["medbay", 0, 0, 0], ["medbay", 1, 0, 0]]).size() == 2 and twice.is_empty(), "no cell of the Outpost belongs to two rooms (%s)" % [twice])
	# Its ladders and doors (vision, 29 Dec): every ladder has a corridor at one end and
	# never ends in the command deck, the reactor or a shield; every room is walked,
	# with a full roof too; no one ladder cuts a shield off; the reactor opens to two sides.
	for roofed in [false, true]:
		var plan := Outpost.design()
		if roofed and not plan.has("roof"):
			for p in Roof.PARTS:
				plan.cells.append([p[1], p[2], p[3], p[4], p[5], "", 0, true])
			Outpost.lay_ways(plan)
		var ways: Array = Doorways.of_design(plan)
		var own := DesignLib.owners(plan.cells)
		var type := func(c: Vector3i) -> String: return plan.cells[own[c]][0]
		var ladders := ways.filter(Doorways.is_deck_hatch)
		var wrong := ladders.filter(func(k):
			var two: Array = Doorways.cells_of(k).map(type)
			return not "hull" in two or two.any(func(t): return t in ["command", "reactor", "shield", "shield_l"]))
		var shut: Array = Doorways.unreachable(plan.cells, ways).map(func(i): return plan.cells[i][0])
		var thin := ladders.filter(func(k): return Doorways.unreachable(plan.cells, ways.filter(func(q): return q != k)).any(func(i): return plan.cells[i][0] in ["shield", "shield_l"]))
		_check(ladders.size() == Outpost.LADDERS.size() - (0 if roofed or plan.has("roof") else 1) and wrong.is_empty() and shut.is_empty() and thin.is_empty(),
			"the Outpost's %d ladders stand in corridors (%s), every room is walked (%s), no single one cuts a shield off (%s)" % [ladders.size(), wrong, shut, thin])
		var sides := func(what: String) -> Array:
			return ways.filter(func(k): return not Doorways.is_deck_hatch(k) and what in Doorways.cells_of(k).map(type))
		_check(sides.call("reactor").size() >= 2 and sides.call("command").size() >= 2 and sides.call("command").all(func(k): return k.w == 0),
			"the Outpost's reactor has two doors (%s), its command deck one on each side and none at the desks (%s)" % [sides.call("reactor"), sides.call("command")])
	var climbs: Array = ShipInterior.ladder_audit(op) + ShipInterior.sink_audit(op)
	_check(climbs.is_empty(), "every ladder of the Outpost climbs both ways, every battery can be put in (%s)" % [climbs])
	# Walked, not only drawn: a body goes from the bed to every station, step by step.
	var stuck := []
	var far := {}
	var bed: Vector3 = ShipInterior.open_spot(op, ShipInterior.tile_of(op.cell_pos(op.types.find("medbay"))), op.cell_pos(op.types.find("medbay")))
	for i in op.types.size():
		if Defs.family(op.types[i]) == "armor":
			continue
		var there := _walk_to(op, bed, i)
		if there < 0.0:
			stuck.append(op.cells[i])
		elif not op.types[i] in ["hull", "cargo"]:
			far["%s %s" % [op.types[i], op.cells[i]]] = snappedf(there, 0.1)
	_check(stuck.is_empty(), "on foot from the bed to every room of the Outpost (not: %s; metres %s)" % [stuck, far])
	var stores: Array = DesignLib.storage_zones(drawn)
	var goods: int = drawn.filter(func(c): return c[0] == "cargo").size()
	_check(stores.size() >= 12 and goods >= 25, "the Outpost has at least 12 storages and 25 cells of cargo, so six kinds of goods leave room for a ship's Ferrite (%d, %d)" % [stores.size(), goods])
	# Its command deck lost: the gun control place keeps two guns, that lost too none.
	op.cp_mode = 0
	op._ctl_key = []
	var on_now := func(brain: bool) -> Array:
		op.online = op.online_plan(brain)
		return range(op.types.size()).filter(func(i): return Defs.MODULES[op.types[i]].has("weapon") and op.online[i] == 1)
	var hp_was: Array = Array(op.hp)
	var lamps: GunLamps = op.find_child("GunLamps", true, false)
	var burn := []
	var look := func() -> void:
		lamps._t = 0.0
		lamps._process(0.0)
		burn.append(lamps.lit)
	var all_on: int = on_now.call(true).size()
	look.call()
	op.hp[op.types.find("laser_base")] = 0.0
	look.call()
	op.hp[op.types.find("laser_base")] = 1.0
	op.hp[op.types.find("command")] = 0.0
	var left: Array = on_now.call(false)
	look.call()
	# Those that fell silent follow nobody and are not counted as facing a raider.
	var follows := func(i: int) -> bool:
		var tube: Node3D = op._barrels[i]
		var aim: Vector3 = op.global_basis * (Gunnery.gun_dir(op, i) + Vector3(0.2, 0.2, 0.2)).normalized()
		for seat in ["aim_gun1", "aim_gun2", "aim_gun3", "aim_gun4", "aim_control"]:
			op.set(seat, aim)
		for k in 90:
			op._turn_barrel(i, tube, 1.0 / 30.0)
		return (-tube.basis.z).dot(Gunnery.gun_dir(op, i)) < 0.999
	var guns: Array = range(op.types.size()).filter(func(i): return Defs.MODULES[op.types[i]].has("weapon") and op._barrels[i] != null)
	var following: Array = guns.filter(follows)
	var van = arena.ships[op_id + 1]
	var van_at: Vector3 = van.global_position
	var counted := {}
	for az in range(0, 360, 30):
		van.global_position = op.global_position + Vector3(sin(deg_to_rad(az)), 0.3, cos(deg_to_rad(az))) * 400.0
		for i in Gunnery.guns_facing(op, van):
			counted[i] = true
	van.global_position = van_at
	_check(guns.size() == 9 and following.all(func(i): return i in left) and not following.is_empty() and counted.keys().all(func(i): return i in left),
		"with the command deck gone only guns still switched on follow a raider (%s) and are counted as facing it (%s), of %s" % [following, counted.keys(), left])
	op.hp[op.types.find("gun_desk")] = 0.0
	var none: int = on_now.call(false).size()
	look.call()
	for i in hp_was.size():
		op.hp[i] = hp_was[i]
	op._ctl_key = []
	_check(all_on == 9 and left.size() == 2 and none == 0, "the Outpost's guns: all 9 with the command deck (%d), two by the gun control place alone, far apart (%s), none without both (%d)" % [all_on, left.map(func(i): return op.cells[i]), none])
	_check(burn == [9, 8, 2, 0], "a lamp burns at every gun of the Outpost that can fire: all, one broken, the command deck lost, gun control lost too (%s)" % [burn])
	op.target_id = op_id + 1
	var blind := []
	var roofs := []
	for i in op.types.size():
		if op.types[i] != "laser_heavy":
			continue
		roofs.append(str(op.cells[i]))
		for az in range(0, 360, 15):
			for el in [0, 10, 30, 60]:
				var stand: Vector3 = Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * 110.0
				if Gunnery.can_bear(op, i, (op.global_basis * (stand - op.cell_pos(i))).normalized()) != "":
					blind.append(Vector3i(i, az, el))
	# Its own lasers answer every ship, a corvette too: two were walled in on the
	# crew deck and never fired at anything level with the base (28 Dec).
	var few := []
	for az in range(0, 360, 15):
		var way := Vector3(sin(deg_to_rad(az)), 0, -cos(deg_to_rad(az))) * 300.0
		var bear := range(op.types.size()).filter(func(i): return op.types[i] == "laser_base" and Gunnery.can_bear(op, i, (op.global_basis * (way - op.cell_pos(i))).normalized()) == "")
		if bear.size() < 2:
			few.append([az, bear.size()])
	# And at least one on whoever sits above or below it (one place had none: a lone
	# Ranger opened the vault from there unhurt), nor right under its belly, where
	# every one of them looked past it until 28 Dec.
	var holes := []
	for az in range(0, 360, 15):
		for spot: Vector2i in HOLE_SPOTS:
			var el := spot.x
			var way := Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * float(spot.y)
			if not range(op.types.size()).any(func(i): return op.types[i] == "laser_base" and Gunnery.can_bear(op, i, (op.global_basis * (way - op.cell_pos(i))).normalized()) == ""):
				holes.append([az, spot])
	_check(holes.is_empty(), "no place above or below the Outpost is out of its lasers' reach (%s)" % [holes])
	_check(few.is_empty(), "two of the Outpost's lasers bear on a ship level with it, from every side (fewer at %s)" % [few])
	# Exactly beside the base, level, one hides the other: nowhere else.
	var bad := blind.filter(func(b): return b.z != 0 or absi(b.y % 180 - 90) > 15)
	var raider = arena.ships[op_id + 1]
	var picks := {}
	for k in 60:
		picks[BaseBot._staff_part(op, raider)] = true
	_check(picks.size() >= 4 and picks.keys().all(func(i): return BaseBot._open_to(op, raider, i) and Defs.family(raider.types[i]) in ["hull", "armor", "thruster", "shield"]),
			"base staff aim at parts that face them, never at a gun or through the whole ship (%d different)" % picks.size())
	# Two raiders in reach: its fire goes from one to the other.
	arena.spawn_ship_at(raider.team, "Ranger", DesignLib.get_design("Ranger"), op.global_position + Vector3(0, 0, 300), 0.0, int(op.system))
	await get_tree().physics_frame
	var shot_at := {}
	var tg: Node = raider
	for k in 4:
		op.set_meta("staff_turn", -100000)
		tg = BaseBot._share_fire(op, tg, arena)
		shot_at[tg.ship_id] = true
	_check(shot_at.size() == 2, "the Outpost shares its fire between two raiders (%d shot at)" % shot_at.size())
	# Somebody at home: the staff call ship and part as with nobody there, until
	# that person does; then ship and mark stay, and all shoot at them.
	arena.crew[991] = {"team": 0, "ship": op_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	var think := func() -> void:
		for k in 3:
			op.set_meta("staff_turn", -100000)
			op.set_meta("staff_look", -100000)
			BaseBot.think(op, "helm", arena)
	op.target_id = 0
	op.target_module = -1
	think.call()
	_check(op.target_id != 0 and op.target_module == -1, "the Outpost's staff mark no part of a small ship either")
	var both: Array = arena.ships.values().filter(func(q): return q.team == raider.team and q.alive)
	var classes: Array = both.map(func(q): return q.design.get("class", ""))
	for q in both:
		q.design["class"] = "Frigate"   # parts are marked on these only (BattleStations.no_part)
	op.target_id = 0
	think.call()
	_check(op.target_module >= 0, "with a person at one gun the Outpost's staff still call a part to shoot at")
	var helm := range(raider.types.size()).filter(func(i): return Defs.family(raider.types[i]) in ["helm", "bridge", "command"])[0] as int
	op.target_id = raider.ship_id
	op.target_module = helm
	BaseBot.person_called(op)
	think.call()
	_check(op.target_id == raider.ship_id and op.target_module == helm, "what a person at the Outpost marks stays marked (%d part %d, marked %d part %d)" % [op.target_id, op.target_module, raider.ship_id, helm])
	op.target_module = -1
	BaseBot.person_called(op)
	think.call()
	_check(op.target_id == raider.ship_id and op.target_module >= 0, "the ship a person picked stays picked, the staff call its parts")
	for k in both.size():
		both[k].design["class"] = classes[k]
	arena.crew.erase(991)
	_check(roofs.size() == 2 and bad.is_empty() and blind.size() <= 6, "both roof guns of the Outpost reach a frigate all round (guns %s, blind: %s)" % [roofs, blind.slice(0, 8)])

	# --- Boarding (G Q27): teleporter, shield line of sight, docking spike.
	await _clear()
	var bd := DesignLib.normalize(W_DESIGNS["Wall"])
	var front := []
	for c in bd.cells:
		if c[0] == "hull" and c[3] == 0:
			front.append(c)
	front[0][0] = "teleporter"
	front[1][0] = "dock_spike"
	front[1][5] = "front"
	var bid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": bid, "team": 0, "design": "BoardTest", "design_data": bd, "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	var bs = arena.ships[bid]
	var bt := _spawn(1, "Wall", Vector3(0, 400, -30), 0.0)
	await _frames(3)
	bs.target_id = bt.ship_id
	var tp: int = bs.types.find("teleporter")
	var spk: int = bs.types.find("dock_spike")
	var peer := 990
	var put_at := func(s: Node, tile: Vector3i) -> void:
		arena.crew[peer] = {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
		arena.avatar_pos[peer] = [s.ship_id, Interior.tile_center(tile), 0.0]
	put_at.call(bs, bs.cells[tp])
	arena.use_boarding_as(peer)
	_check(arena.crew[peer].walk == bt.ship_id, "the teleporter beams you aboard the locked enemy")
	_check(bs.store[tp] <= bs.store_max[tp] - 1.0, "a beam costs a battery segment")
	# It lands you by the part the whole ship has marked; with none marked, or a lost one, anywhere.
	var landed := func(m: int) -> Dictionary:
		var spots := {}
		for k in 12:
			bs.store[tp] = bs.store_max[tp]
			bs.target_module = m
			put_at.call(bs, bs.cells[tp])
			arena.use_boarding_as(peer)
			spots[Interior.tile_of(arena.avatar_pos[peer][1]) if arena.crew[peer].walk == bt.ship_id else "not aboard"] = true
		return spots
	var inside: Array = range(bt.types.size()).filter(func(k): return bt.hp[k] > 0.0 and Interior.walkable(bt, bt.cells[k]))
	var same := true
	for m: int in [inside[0], inside[-1]]:
		same = same and landed.call(m).keys() == [RoomSeal.beside(bt, Interior.nearest_walkable(bt, bt.cells_of(m)[0]))]
	_check(same, "the teleporter lands you at the part your ship has marked")
	_check(landed.call(-1).size() > 2, "with no part marked it lands you anywhere aboard (%d places in 12 beams)" % landed.call(-1).size())
	bs.target_module = -1
	# A shield facing us blocks the beam; the big teleporter passes one small shield.
	var sh := _spawn(1, "Shell", Vector3(0, 400, -60), PI)
	await _frames(3)
	bs.target_id = sh.ship_id
	_check(Boarding.teleport_block(bs, tp, sh).begins_with("A shield"), "a shield in the line of sight blocks the teleporter")
	bs.types[tp] = "teleporter_l"
	_check(Boarding.teleport_block(bs, tp, sh) == "", "the big teleporter gets through one small shield")
	bs.types[tp] = "teleporter"
	# Physical shields (Cosmoteer): only the generator's own curved surface stops shots.
	var sg: Vector3 = sh.global_transform * sh.cell_pos(sh.shield_mods[0])
	var sgd: Vector3 = (sh.global_basis * sh.arc_dir(0)).normalized()
	var sreach: float = sh.shield_reach(0)
	_check(not sh.shield_blocks(sg + sgd * (sreach + 30.0), sg).is_empty(), "a shot into the shield surface is stopped")
	_check(sh.shield_blocks(sg - sgd * (sreach + 30.0), sg).is_empty(), "a shot from behind the generator passes its shield")
	var side_dir: Vector3 = sgd.cross(Vector3.UP).normalized()
	var past: Vector3 = sg + side_dir * (sreach + 4.0)
	_check(sh.shield_blocks(past + sgd * 80.0, past - sgd * 80.0).is_empty(), "a shot passing beside the shield surface is not stopped")
	sh.damage_shield(sh.shield_arc_hp[0] + 1.0, 0)
	_check(sh.shield_arc_hp[0] <= 0.0 and sh._arc_delay[0] >= Defs.SHIELD_REBOOT_TIME - 0.1, "a broken shield stays down for its reboot time")
	await _frames(2)
	_check(sh.shield_reboot_left(0) >= Defs.SHIELD_REBOOT_TIME - 1.0, "the reboot countdown is readable for the HUD")
	_check(sh.shield_blocks(sg + sgd * (sreach + 30.0), sg).is_empty(), "a broken shield stops nothing")
	sh.queue_free()
	arena.ships.erase(sh.ship_id)
	# Docking spike: pierces, locks the ships, passage both ways, then parts.
	bs.target_id = bt.ship_id
	var bt_hp: float = _hp(bt)
	put_at.call(bs, bs.cells[spk])
	arena.use_boarding_as(peer)
	_check(arena.docks.size() == 1 and _hp(bt) < bt_hp, "the docking spike pierces the enemy and docks")
	arena.use_boarding_as(peer)
	_check(arena.crew[peer].walk == bt.ship_id, "you cross the docking passage")
	arena.use_boarding_as(peer)
	_check(arena.crew[peer].walk == bs.ship_id, "and back the other way")
	await get_tree().create_timer(Boarding.SPIKE_OPEN + 0.6).timeout
	_check(arena.docks.is_empty(), "the spike tears loose after %d s" % int(Boarding.SPIKE_OPEN))
	arena.crew.erase(peer)

	# --- Breaking apart (Cosmoteer): a section cut off from the bridge drifts away.
	await _clear()
	var brk := DesignLib.normalize(W_DESIGNS["Wall"])
	var edge: Array = brk.cells[0]
	for c in brk.cells:
		if c[1] > edge[1]:
			edge = c
	var ex: int = edge[1] + edge_w(edge)
	brk.cells.append(["hull", ex, edge[2], edge[3], "", "", 0])
	brk.cells.append(["hull", ex + 1, edge[2], edge[3], "", "", 0])
	brk.cells.append(["laser", ex + 2, edge[2], edge[3], "gun1", "front", 0])
	var kid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": kid, "team": 0, "design": "BreakTest", "design_data": brk, "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	var ks = arena.ships[kid]
	await _frames(3)
	var neck: int = ks.cell_owner.get(Vector3i(ex, edge[2], edge[3]), -1)
	var tail_gun: int = ks.cell_owner.get(Vector3i(ex + 2, edge[2], edge[3]), -1)
	_check(neck >= 0 and tail_gun >= 0 and ks.part_groups().size() == 1, "the test ship starts in one piece")
	ks.damage_module(neck, ks.hp[neck], 0.0, arena)
	_check(ks.hp[neck] <= 0.0 and not ks.ghost[neck] and ks.ghost[tail_gun] == 0, "a broken part stays and still holds the ship together (stage 1, FTL)")
	ks.damage_module(neck, ks.max_hp[neck] * Defs.RUIN_SHARE * 0.5, 0.0, arena)
	_check(not ks.ghost[neck] and ks.ruin_frac(neck) > 0.0, "more hits wear a broken part toward destruction")
	ks.damage_module(neck, ks.max_hp[neck] * Defs.RUIN_SHARE, 0.0, arena)
	_check(ks.ghost[neck] == 1, "worn through, it is destroyed and leaves a hole (stage 2, Cosmoteer)")
	var ov: int = ks.cell_owner.get(Vector3i(edge[1], edge[2], edge[3]), -1)
	if ov >= 0 and not ks.ghost[ov]:
		ks.damage_module(ov, ks.hp[ov] + ks.max_hp[ov] * Defs.RUIN_SHARE + 1.0, 0.0, arena)
		_check(ks.ghost[ov] == 1, "one huge hit (overkill) destroys a part outright")
	var kv0: Vector3 = ks.velocity
	ks.take_impulse(ks.global_position + ks.global_basis.x * 6.0, -ks.global_basis.z, 300.0)
	_check((ks.velocity - kv0).dot(-ks.global_basis.z) > 0.0 and ks.ang_velocity.length() < 0.001, "a hit shoves the ship but never spins it (no shake, G)")
	_check(ks.alive and ks.ghost[tail_gun] == 1 and ks.hp[tail_gun] <= 0.0, "shooting out the neck breaks the section beyond it off")
	# Battery return (v0.15): a carried battery goes back into the store.
	var hold := Supply.reactor_hold(ks)
	ks.reactor_store = maxf(0.0, hold - 2.0)
	var rs0: float = ks.reactor_store
	_check(hold >= 2.0 and ks.cell_return() and absf(ks.reactor_store - rs0 - 1.0) < 0.01, "a returned battery goes back into the reactor store")
	ks.reactor_store = hold
	_check(not ks.cell_return() and ks.reactor_store <= hold, "a full store refuses it (the crew keeps it)")
	await _boost_checks()
	await _crew_note_check()
	await _stations_check()
	_outpost_plan_check()
	await _reactor_check()
	await _depth_check()
	await _holds_check()
	await _point_check()
	_check(ks.part_groups().size() == 1, "what is left holds together")

	# --- Strange warhead: erases the ship it reaches, leaves a strangelet cloud.
	await _clear()
	var sw := _spawn(1, "Wall", Vector3(0, 400, -40), 0.0)
	await _frames(2)
	var clouds0: int = arena.strange_clouds.size()
	ShipSystems.strange_erase(arena, sw, sw.global_position)
	_check(not sw.alive and sw.get_meta("erased", false), "a strange warhead erases the ship it reaches")
	_check(arena.strange_clouds.size() == clouds0 + 1, "and leaves a strangelet cloud")
	arena.strange_clouds.clear()
	# The zone hurts nobody before its dust can be seen.
	var near := _spawn(0, "Ranger", Vector3(0, 400, 500), 0.0)
	await _frames(2)
	var sum := func() -> float: return _hp(near) + Array(near.shield_arc_hp).reduce(func(m, x): return m + x, 0.0)
	arena.add_strange_cloud(near.global_position + Vector3(0, 0, -60), int(near.system))
	var s0: float = sum.call()
	arena._step_strange_clouds(5.0)
	_check(is_equal_approx(sum.call(), s0) and arena.STRANGE_SEEN > 1.0, "the strange zone is harmless until its dust shows (%.2f s)" % arena.STRANGE_SEEN)
	arena.strange_clouds[-1].from = 0.0
	arena._step_strange_clouds(5.0)
	_check(sum.call() < s0, "then it eats at shield or hull")
	arena.strange_clouds.clear()
	_check(Defs.WEAPONS.strange_warhead.hp > 0.0 and DesignLib.is_weapon("strange_launcher"), "the warhead can be shot down and is a real weapon part")

	# --- Control room (G answer 8): links unmanned guns and mining lasers.
	await _clear()
	var ctl_d := DesignLib.normalize(W_DESIGNS["Wall"])
	ctl_d.cells.append(["control_l", 0, 1, 0, "control", "", 0])
	ctl_d.cells.append(["laser", -2, 1, -2, "gun1", "front", 0])
	ctl_d.cells.append(["mining", -2, 1, 1, "", "", 0])
	var cid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": cid, "team": 0, "design": "ControlTest", "design_data": ctl_d, "slot": 0, "pos": Vector3(0, 400, 0), "yaw": 0.0})
	var cs = arena.ships[cid]
	await _frames(3)
	var lz: int = cs.types.find("laser")
	var mz: int = cs.types.find("mining")
	arena.crew[991] = {"team": 0, "ship": cid, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	await _frames(2)
	_check(not ControlLinks.mining_manned(cs, mz, arena), "a mining laser with nobody at it is not manned")
	arena.crew[991].seat = "control"
	await _frames(2)
	_check(cs.control_guns and ControlLinks.gun_seat(cs, lz, true) == "control", "the control room takes over an unmanned linked gun")
	_check(not ControlLinks.mining_manned(cs, mz, arena), "a mining laser beside the cockpit is the pilot's alone, not the control room's")
	arena._projectiles.clear()
	cs.cooldown[lz] = 0.0
	cs.inputs["control"] = {"aim": -cs.global_basis.z, "volley": 1}
	await _frames(6)
	_check(not arena._projectiles.is_empty(), "the control seat's volley fires the linked gun")
	arena.crew.erase(991)

	# --- Cruise steers round asteroids (QA 2026-12-09).
	if arena.rocks.size() > 0:
		var rk = arena.rocks[0]
		var cz = _spawn_w(0, "LaserTest", rk[0] + Vector3(rk[1] + 150.0, 0, 0))
		await _frames(2)
		var min_gap := INF
		cz.velocity = Vector3(-60, 0, 0)
		for k in 240:
			ShipSystems._cruise_avoid(cz, arena)
			cz.global_position += cz.velocity / 60.0
			min_gap = minf(min_gap, cz.global_position.distance_to(rk[0]) - rk[1])
		_check(min_gap > 0.0, "cruising steers round an asteroid in its path (closest %.0f m)" % min_gap)
		# A clump: away from the first rock led straight into its neighbour
		# (galaxy 57, QA round 43: a Dart lost at 166 m/s).
		var clump := RockField.new()
		var worst := INF
		for speed in [120.0, 250.0, 360.0, 1400.0]:
			for off in [-12.0, 0.0, 12.0]:
				var from := Vector3(off, 3000.0, 0.0)
				clump.rocks = [[from + Vector3(-off - 8.0, 0, -480.0), 19.0], [from + Vector3(-off + 38.0, 6, -500.0), 16.0], [from + Vector3(-off - 50.0, -5, -510.0), 18.0], [from + Vector3(-off + 5.0, 42, -495.0), 17.0]]
				cz.global_position = from
				cz.velocity = Vector3(0, 0, -speed)
				for step in 600:
					ShipSystems._cruise_avoid(cz, clump)
					cz.global_position += cz.velocity / 60.0
					for rock in clump.rocks:
						worst = minf(worst, cz.global_position.distance_to(rock[0]) - rock[1] - cz.radius)
		# A wall of rock: no way round, so it brakes and only touches it.
		var hit := 0.0
		for speed in [300.0, 1400.0, 3000.0]:
			for keyless in [false, true]:
				clump.rocks = [[Vector3(0, 3000, -700.0), 200.0]]
				cz.global_position = Vector3(3, 3000, 0)
				cz.velocity = Vector3(0, 0, -speed)
				for step in 600:
					var ahead: Vector3 = clump.rocks[0][0]
					ShipSystems._cruise_avoid(cz, clump, keyless)
					cz.global_position += cz.velocity / 60.0
					if cz.global_position.distance_to(ahead) < 200.0 + cz.radius:
						hit = maxf(hit, cz.velocity.dot((ahead - cz.global_position).normalized()))
						break
		_check(hit <= Defs.ROCK_DAMAGE_SPEED, "a cruise into a wall of rock ends in a touch (%.1f m/s)" % hit)
		# A ship in the way of one that nobody flies: standing, crossing, coming
		# head on. A person's cruise stays his own.
		clump.rocks = []
		var other = _spawn_w(1, "LaserTest", Vector3(0, 3000, -5000))
		clump.ships = {other.ship_id: other, cz.ship_id: cz}
		var room := {}
		for case in [["standing", Vector3.ZERO, false], ["crossing", Vector3(60, 0, 0), false], ["head on", Vector3(0, 0, 250), false], ["a person", Vector3.ZERO, true]]:
			var least := INF
			for speed in [120.0, 250.0, 900.0]:
				clump.person = case[2]
				cz.global_position = Vector3(3, 3000, 0)
				cz.velocity = Vector3(0, 0, -speed)
				other.velocity = case[1]
				other.global_position = Vector3(0, 3000, -1500) - (case[1] as Vector3) * (0.0 if case[0] == "head on" else 1500.0 / speed)
				for step in 1200:
					ShipSystems._cruise_avoid(cz, clump)
					cz.global_position += cz.velocity / 60.0
					other.global_position += other.velocity / 60.0
					least = minf(least, cz.global_position.distance_to(other.global_position) - cz.radius - other.radius)
			room[case[0]] = roundi(least)
		_check(room["standing"] > 0 and room["crossing"] > 0 and room["head on"] > 0 and room["a person"] < 0, "a cruise nobody flies goes round ships in its way (m left: %s)" % [room])
		other.global_position = Vector3(0, 90000, 0)
		clump.free()
		_check(worst > 0.0, "cruising finds a way round a clump of rocks at 120 to 1400 m/s (closest %.0f m)" % worst)


## --arc-report / --design-audit: every preset must ship sound (G 2026-12-09:
## "thrusters being allowed to point into the ship" was a bare-minimum fail).
## Per preset: each gun's arc cone sampled for own-part blocking (centre line
## must be clear, at least ARC_MIN_CLEAR of the cone open), pilot guns clear
## ahead, thruster exhaust clear, DesignLib.check errors. Prints one line per
## preset and AUDIT PASS/FAIL; quits 1 on failure.
const ARC_MIN_CLEAR := 0.5
## Presets bigger than a shuttle left without a medbay on purpose (vision
## 23 Dec 2026): Lancer is the light strike corvette, Mallet tests the drain.
const CLONE_COCKPIT_ON_PURPOSE := ["Mallet"]

static func arc_report(arena_node: Node) -> void:
	var base := Vector3(0, 900, 0)
	var bad_total := 0
	var hard_words := ["faces into its own hull", "exhaust", "buried", "blocked by a part in front"]
	for name in DesignLib.names():
		var d: Dictionary = DesignLib.get_design(name)
		var problems := []
		var chk: Dictionary = DesignLib.check(d)
		for e in chk.errors:
			problems.append("ERROR " + e)
		for w in chk.warnings:
			for hw in hard_words:
				if hw in w:
					problems.append(w)
					break
		var id: int = arena_node._next_ship_id
		arena_node._next_ship_id += 1
		arena_node._spawner.spawn({"id": id, "team": 0, "design": name, "design_data": d, "slot": 0, "pos": base, "yaw": 0.0})
		var s = arena_node.ships[id]
		# Every preset can get out of a jet's path in the time the
		# warning gives it (SweepWarn; vision 23 Dec).
		var pw: Array = SweepWarn.power(s)
		var sweep_s := SweepWarn.time_out(Phenomena.JET_RADIUS + s.radius, pw[0], pw[1])
		if "--sweep-report" in OS.get_cmdline_user_args():
			print("SWEEP %-16s out in %5.1f s, push %5.1f m/s2, turn %.2f rad/s" % [name, sweep_s, pw[0], pw[1].x])
		if sweep_s + SweepWarn.REACT > SweepWarn.WARN_MAX and s.has_family("thruster"):
			problems.append("ERROR needs %.0f s to leave a sweeping beam's path" % sweep_s)
		var n := 0
		var cover_sum := 0.0
		for i in s.types.size():
			if not Defs.MODULES[s.types[i]].has("weapon") or s.hp[i] <= 0.0:
				continue
			n += 1
			var cov := arc_clear(s, i)
			cover_sum += cov.y
			# A gunner's gun behind the middle faces the stern unless the drawing says
			# otherwise: the Ionizer's Laser M did, NO ARC all fight (QA round 62).
			if s.seat_of[i] != "helm" and Gunnery.arc_deg(s.types[i]) < 180.0 and (i >= s.facing_of.size() or s.facing_of[i] == "") and Gunnery.gun_dir(s, i) == Gunnery.DIRS.back:
				problems.append("%s@%s faces the stern and its drawing does not say so (facing line)" % [s.types[i], str(s.cells[i])])
			if cov.x > 0.5:
				problems.append("%s@%s centre line blocked by own part" % [s.types[i], str(s.cells[i])])
			elif cov.y < ARC_MIN_CLEAR:
				problems.append("%s@%s only %d%% of its arc is clear" % [s.types[i], str(s.cells[i]), roundi(cov.y * 100.0)])
		# Command Points with the intended crew (every seat filled; vision
		# 2026-12-16: a preset must run all it carries when crewed as meant).
		var cp_cost := 0
		var cp_brain := 0
		for c in d.cells:
			cp_cost += int(Defs.MODULES[c[0]].get("cp", 0))
			cp_brain = maxi(cp_brain, int(Defs.MODULES[c[0]].get("cp_supply", 0)))
		if DesignLib._clone(d.cells):
			cp_brain = roundi(cp_brain * Defs.CLONE_CP)
		var crew_n: int = DesignLib.seats_of(d.cells).size()
		var cp_full := cp_brain + crew_n * Defs.CP_PER_PLAYER
		var cp_solo := cp_brain + Defs.CP_PER_PLAYER
		if cp_cost > cp_full:
			problems.append("needs %d Command Points, its %d crew give %d: parts OFF at spawn" % [cp_cost, crew_n, cp_full])
		elif cp_cost > cp_solo and not str(d.get("note", "")).contains("Command Points"):
			problems.append("flown alone %d of %d Command Points: its note must say part of it stays off" % [cp_solo, cp_cost])
		# Crew must come back aboard: every ship bigger than a shuttle has a
		# medbay, but the ones that are a clone cockpit on purpose.
		if DesignLib.respawn_kind(d) != "medbay" and not DesignLib.class_of(d.cells) in ["Shuttle", DesignLib.CLASS_BELOW]:
			if not name in CLONE_COCKPIT_ON_PURPOSE and DesignLib.is_preset(name):
				problems.append("no medbay (add one, or list it in CLONE_COCKPIT_ON_PURPOSE)")
		elif name in CLONE_COCKPIT_ON_PURPOSE:
			problems.append("listed as a clone cockpit on purpose, but it is not one")
		# Size tag must match the class the game shows (vision 2026-12-16).
		var cls := DesignLib.class_of(d.cells)
		var want: String = {"Shuttle": "S", "Corvette": "M"}.get(cls, "L")
		if str(d.get("size", "")) != want:
			problems.append("size tag %s but class %s (want %s)" % [d.get("size", ""), cls, want])
		# Builder tips a preset shows on open (info only; SLOW / NO PILOT GUN).
		var tips := []
		for it in DesignLib.check(d).issues:
			if it.tag in ["SLOW", "NO PILOT GUN"]:
				tips.append(it.tag)
		print("AUDIT %-14s speed %4.1f m/s  tips %s" % [name, DesignLib.stats(d).top_speed, tips])
		print("AUDIT %-14s CP %2d/%2d (pilot alone %2d, crew %d)" % [name, cp_cost, cp_full, cp_solo, crew_n])
		print("AUDIT %-14s guns %2d  mean arc clear %3d%%  %s" % [name, n, roundi(100.0 * cover_sum / maxf(1.0, n)),
			"OK" if problems.is_empty() else "FAIL: " + "; ".join(problems)])
		bad_total += 0 if problems.is_empty() else 1
		arena_node.ships.erase(id)
		s.queue_free()
	print("AUDIT %s (%d presets failing)" % ["PASS" if bad_total == 0 else "FAIL", bad_total])
	arena_node.set_meta("audit_failed", bad_total > 0)


## Gun i: x = 1 if its centre line is blocked, y = share of its cone (sampled)
## that no own part blocks.
static func arc_clear(s: Node, i: int) -> Vector2:
	var f: Vector3 = Gunnery.gun_dir(s, i)
	var arc := deg_to_rad(minf(Gunnery.arc_deg(s.types[i]), 179.0))
	var side := f.cross(Vector3.UP if absf(f.y) < 0.9 else Vector3.RIGHT).normalized()
	var up := side.cross(f).normalized()
	var total := 0
	var clear := 0
	var centre := 1.0 if Gunnery.blocker(s, i, s.global_basis * f) >= 0 else 0.0
	for ring in [0.33, 0.66, 1.0]:
		for k in 12:
			var a := TAU * k / 12.0
			var off := (side * cos(a) + up * sin(a) * Defs.ARC_VERTICAL) * tan(arc * ring) if arc * ring < 1.5 else (side * cos(a) + up * sin(a)) * 10.0
			var dir: Vector3 = (f + off).normalized()
			if not Gunnery.in_arc(s, i, s.global_basis * dir):
				continue
			total += 1
			if Gunnery.blocker(s, i, s.global_basis * dir) < 0:
				clear += 1
	return Vector2(centre, float(clear) / maxf(1.0, float(total)))


## Boost (v0.15): thrusters with "boost" push harder, boosters burst then
## rest, and a cruising (or held) ship can't boost.
func _boost_checks() -> void:
	var bd := DesignLib.normalize(W_DESIGNS["BoostTest"])
	var bid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": bid, "team": 0, "design": "BoostTest", "design_data": bd, "slot": 0, "pos": Vector3(0, 600, 0), "yaw": 0.0})
	var b = arena.ships[bid]
	await _frames(3)
	var f0: float = b.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0)
	_occupy(b, "helm")
	b.inputs["helm"] = {"boost": true, "move": Vector3(0, 0, -1)}
	await _frames(2)
	var f1: float = b.thrust_by_dir().get(Vector3i(0, 0, -1), 0.0)
	_check(b.boosting and f1 > f0 * 1.5, "boost pushes harder: forward thrust %.0f -> %.0f" % [f0, f1])
	var bs: int = b.types.find("booster_s")
	await _frames(int(Defs.MODULES.booster_s.burst * 60.0) + 30)
	_check(bs >= 0 and float(b.boost_cd.get(bs, 0.0)) > 0.0, "a booster burns its burst, then rests")
	b.inputs["helm"] = {}
	await _frames(2)
	_check(not b.boosting, "boost stops when Shift is let go")
	b.cruise = true
	_check(ShipSystems.boost_blocked(b, arena) != "", "no boost while cruising")
	b.cruise = false
	var charging := []   # an emergency jump lets the engines boost, a gate jump does not (vision, 29 Dec)
	for kind in [2, 1]:
		b.inputs["helm"] = {"boost": true, "move": Vector3(0, 0, -1)}
		for f in 3:
			b.jump_charge = 0.3
			b.jump_kind = kind
			b._step_boost(b.inputs["helm"], 1.0 / 60.0, arena)
		charging.append(b.boosting)
	b.jump_charge = 0.0
	b.jump_kind = 0
	b.inputs["helm"] = {}
	await _frames(2)
	_check(charging == [true, false] and not b.boosting, "a charging emergency jump leaves the boost, a gate jump takes it (%s)" % [charging])
	# Cruise can't start in a fight; a running cruise keeps going while held.
	b.set_meta("last_fire", Defs.game_time())
	b.inputs["helm"] = {"cruise": true}
	await _frames(3)
	_check(not b.cruise, "cruise can't be started inside a fight")
	b.inputs["helm"] = {}
	await _frames(2)
	# Shift's job is chosen when it goes down and kept while held
	# (flight-keys latch): a fight starting under a held cruise key never
	# swaps it for boost; the next press in the fight boosts.
	b.set_meta("last_fire", -100.0)
	b.shift_boost = false
	b.set_meta("shift_was_held", true)
	b.set_meta("last_fire", Defs.game_time())
	_check(not ShipSystems.shift_boosts(b, arena, true), "a held Shift keeps cruising when a fight starts (no silent swap)")
	ShipSystems.shift_boosts(b, arena, false)
	_check(ShipSystems.shift_boosts(b, arena, true), "the next Shift press in a fight boosts")
	b.inputs["helm"] = {}
	await _frames(2)
	b.alive = false
	arena.ships.erase(bid)
	b.queue_free()


## Space-local guards (needs a galaxy): shots stay in their system, and a
## missile whose target jumped follows it through the gate ("missile_cross").
func _galaxy_cases() -> void:
	var g = arena.galaxy
	await _frames(20)
	var a := 0
	var links: Array = g.system(a).get("links", [])
	_check(not links.is_empty(), "system 0 has a link")
	if links.is_empty():
		return
	var b: int = int(links[0])
	var gate: Vector3 = g.jump_point(a, b)
	var inward: Vector3 = (g.to_world(a, Vector3.ZERO) - gate).normalized()
	var tpos: Vector3 = gate + inward * 300.0 + Vector3(0, 60, 0)
	var spos: Vector3 = tpos + inward * 250.0
	var shooter := _spawn(0, "Ranger", spos, 0.0)
	var target := _spawn(1, "Ranger", tpos, 0.0)
	await _frames(3)
	g.place(shooter, a, spos)
	g.place(target, a, tpos)
	shooter.look_at(tpos, Vector3.UP)
	shooter.target_id = target.ship_id
	shooter.target_module = -1
	var hp0 := _hp(target)
	# A ship of another system never counts: same_system, fight test, lock.
	var other := _spawn(1, "Ranger", spos + Vector3(30, 0, 0), 0.0)
	await _frames(2)
	g.place(other, b, spos + Vector3(30, 0, 0))
	_check(not arena.same_system(shooter, other), "ships in two systems are not in the same system")
	other.alive = false
	arena.ships.erase(other.ship_id)
	other.queue_free()
	# Fire a homing missile, then the target jumps away.
	var dir: Vector3 = (tpos - spos).normalized()
	var before: Array = arena._projectiles.keys()
	arena.fire(shooter, "rocket", spos + dir * 12.0, dir * 40.0, "")
	var pid := -1
	for k in arena._projectiles:
		if not k in before:
			pid = k
	_check(pid >= 0 and int(arena._projectiles[pid].sys) == a, "a missile carries its system")
	await _frames(10)
	g.on_jump(target, b)
	_check(int(target.system) == b, "the target jumped to system %d" % b)
	var crossed := false
	var hit := false
	for n in 60 * 20:
		await _frames(1)
		if arena._projectiles.has(pid):
			if int(arena._projectiles[pid].sys) == b:
				crossed = true
		elif crossed:
			break
		else:
			break
		if _hp(target) < hp0:
			hit = true
	hit = hit or _hp(target) < hp0
	_check(crossed, "missile_cross: a missile whose target jumped follows it to its system")
	_check(hit, "missile_cross: it can hit the target there (hp %.0f -> %.0f)" % [hp0, _hp(target)])
	# A shot in one system never hits a ship of another at the same spot.
	var ghost_pos: Vector3 = target.global_position + target.global_basis.z * 0.0
	var foe := _spawn(1, "Ranger", ghost_pos + Vector3(0, 0, -200), 0.0)
	await _frames(2)
	g.place(foe, a, target.global_position)   # same coordinates, system a
	var hpo := _hp(foe)
	var before2: Array = arena._projectiles.keys()
	arena.fire(foe, "laser", target.global_position + Vector3(0, 0, 40), Vector3(0, 0, -400), "")
	var lid := -1
	for k in arena._projectiles:
		if not k in before2:
			lid = k
	# 40 m at 400 m/s: past the target's spot after ~6 frames. A shot that hit
	# would be gone; ambient damage in the target's system can't fool this.
	await _frames(15)
	_check(lid >= 0 and arena._projectiles.has(lid) and (arena._projectiles[lid].pos as Vector3).z < target.global_position.z - target.radius,
		"a shot in system %d flies through the spot of a ship in system %d" % [a, b])
	_check(_hp(foe) == hpo, "the firing ship is never hit by its own shot")
	await _nebula_cases()


## Bots see by their ship's sensors (vision 2026-12-17): a bot inside a
## glowing nebula does not target a ship 800 m away; a bot outside does not
## target a ship inside a nebula past its sight limit.
func _nebula_cases() -> void:
	var g = arena.galaxy
	var ph = g.phenomena
	var sys := -1
	var nf: Dictionary = {}
	for s in g.data.systems:
		for f in s.features:
			if str(f.kind) == "nebula_emission":
				sys = int(s.id)
				nf = f
				break
		if sys >= 0:
			break
	if sys < 0 or ph == null:
		print("  (no emission nebula in this galaxy: nebula cases skipped)")
		return
	var centre: Vector3 = g.to_world(sys, GalaxyGen.feature_pos(nf, ph.clock()))
	_check(ph.nebula_at(centre, sys) == "nebula_emission", "the nebula's centre is inside it")
	# Find the cloud's edge along +x, then points 200 m and 1000 m inside it.
	var dir := Vector3.RIGHT
	var edge := centre
	var n := 0
	while ph.nebula_at(edge, sys) != "" and n < 400:
		edge += dir * 100.0
		n += 1
	var in1: Vector3 = edge - dir * 300.0
	var in2: Vector3 = in1 - dir * 800.0
	var out1: Vector3 = edge + dir * 500.0
	_check(ph.nebula_at(in1, sys) == "nebula_emission" and ph.nebula_at(in2, sys) == "nebula_emission" and ph.nebula_at(out1, sys) == "",
		"test spots: two inside the nebula, one outside")
	var a := _spawn(0, "Ranger", in1, 0.0)
	var b := _spawn(1, "Ranger", in2, 0.0)
	await _frames(2)
	g.place(a, sys, in1)
	g.place(b, sys, in2)
	await _frames(60)   # contacts refresh every 0.5 s
	_check(not BotBrain.sees(a, b, arena) and not BotBrain.sees(b, a, arena), "two bots 800 m apart inside a glowing nebula do not see each other")
	g.place(b, sys, out1)
	await _frames(60)
	var d: float = a.global_position.distance_to(b.global_position)
	_check(not BotBrain.sees(b, a, arena), "a bot outside does not see a ship inside the nebula %d m away" % int(d))
	g.place(a, sys, out1 + dir * 900.0)
	await _frames(60)
	_check(ph.nebula_at(a.global_position, sys) == "" and BotBrain.sees(b, a, arena), "outside the nebula a bot sees a ship 900 m away")


## The drawing itself: no cell twice, nothing loose, and no lost ladder or burning door
## that costs more than two storages (builder, 29 Dec: nine parts hung on one ladder).
## The vault has one door on purpose, the shield at the back has one.
func _outpost_plan_check() -> void:
	var d: Dictionary = Outpost.design()
	var owner_of := {}
	var twice := []
	for i in d.cells.size():
		for p in DesignLib.covered(d.cells[i]):
			if owner_of.has(p):
				twice.append([p, d.cells[i][0], d.cells[owner_of[p]][0]])
			owner_of[p] = i
	_check(twice.is_empty(), "no cell of the Outpost belongs to two parts (%s)" % [twice])
	_check(DesignLib.held_parts(d.cells).size() == d.cells.size(), "no part of the Outpost hangs loose")
	var doors: Array = Doorways.of_design(d)
	var shut := Doorways.unreachable(d.cells, doors)
	_check(shut.is_empty(), "every room of the Outpost can be walked to (%s)" % [shut])
	var narrow := []
	for k in doors:
		var cut: Array = Doorways.unreachable(d.cells, doors.filter(func(q): return q != k)).map(func(i): return str(d.cells[i][0]))
		if cut.size() > (1 if Doorways.is_deck_hatch(k) else 4) or cut.any(func(t): return t in ["command", "reactor", "medbay"]):
			narrow.append([Doorways.cells_of(k), cut])
	_check(narrow.is_empty(), "no single door or ladder cuts off more than two storages, the command deck, the reactor or a medbay (%s)" % [narrow])


## A base never breaks in two by its own reactor (vision, 29 Dec): shot whole and with
## a hole of some parts dug from a random side, the blast alone splits off no half.
func _reactor_check() -> void:
	var worst := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var rows := []
	for n in (72 if "--only-reactor" in OS.get_cmdline_user_args() else 18):
		var id: int = arena._next_ship_id
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": id, "team": 0, "design": "Outpost", "design_data": Outpost.design(), "slot": 0, "pos": Vector3(0, 6000, 0), "yaw": 0.0})
		await _frames(1)
		var op: Node = arena.ships[id]
		var heart: int = op.types.find("reactor")
		var dug: int = [45, 0, 12, 6, 30, 20][n % 6]
		var side := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
		var from: Vector3 = op.cell_pos(heart) + side * 20.0
		var order: Array = range(op.types.size()).filter(func(i): return i != heart)
		# Every second time a tunnel straight to the reactor, else a crater in the outside.
		var far := func(i: int) -> float:
			var q: Vector3 = op.cell_pos(i)
			return q.distance_to(Geometry3D.get_closest_point_to_segment(q, op.cell_pos(heart), op.cell_pos(heart) + side * 60.0) if n / 6 % 2 == 0 else from)
		order.sort_custom(func(x, y): return far.call(x) < far.call(y))
		for i in order.slice(0, dug):
			if not op.ghost[i]:
				op._hurt(i, 1e5, arena)
		# In a fight the parts round it are worn too: whole, half and a fifth of their health.
		var wear: float = [1.0, 0.5, 0.2][(n / 6 + n) % 3]
		for i in op.types.size():
			if i != heart and op.hp[i] > 0.0:
				op.hp[i] *= wear
		await _frames(1)
		# What the blast itself reaches may go; nothing beyond it may break away.
		var beyond := func() -> int: return range(op.types.size()).filter(func(i): return op._holds(i) and op.cell_gap(heart, i) > 3.0).size()
		var had: int = beyond.call()
		if op.hp[heart] > 0.0:
			op._hurt(heart, op.hp[heart] + 1.0, arena)
		await _frames(1)
		var has: int = beyond.call()
		rows.append([dug, had, has, wear])
		if had - has > 12:
			worst.append([dug, had, has, wear])
		arena.ships.erase(id)
		op.queue_free()
	for d in [0, 6, 12, 20, 30, 45]:
		print("REACTOR %d parts dug: parts lost by its blast %s" % [d, rows.filter(func(r): return r[0] == d).map(func(r): return [r[3], r[1] - r[2]])])
	_check(worst.is_empty(), "the Outpost's own reactor never breaks it in two (%s)" % [worst])


## Battle stations (scripts/galaxy/battle_stations.gd): an enemy frigate in reach
## of the heavy roof guns shuts the vault and loads their shells, a corvette or
## a frigate of the base's own team does not.
func _stations_check() -> void:
	var ids := []
	for e in [["Outpost", 0, Vector3.ZERO], ["Ranger", 1, Vector3(0, 0, -300)], ["Vanguard", 0, Vector3(0, 0, 300)], ["Vanguard", 1, Vector3(5000, 0, 0)]]:
		ids.append(arena._next_ship_id)
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": ids[-1], "team": e[1], "design": e[0], "design_data": Outpost.design() if e[0] == "Outpost" else DesignLib.get_design(e[0]), "slot": 0, "pos": Vector3(0, 2600, 0) + e[2], "yaw": 0.0})
	await _frames(2)
	var op = arena.ships[ids[0]]
	var big = arena.ships[ids[3]]
	var vault: int = Array(op.types).find("vault")
	var gun: int = Array(op.types).find("laser_heavy")
	var state := func() -> Array:
		op.get_meta("battle", {})["look"] = -1.0
		return [BattleStations.on(op, arena), BattleStations.weapon(op, gun, arena), snappedf(BattleStations.through(op, vault, arena), 0.01)]
	BattleStations.on(op, arena)
	var calm: Array = state.call()
	_check(calm == [false, "laser_heavy", 1.0], "a corvette and a frigate of its own do not send the Outpost to battle stations (%s)" % [calm])
	big.global_position = op.global_position + Vector3(890, 0, 0)   # as far as its missiles fly
	big.net_pos = big.global_position
	var longest := ""   # what a raider can have that flies further than the roof guns
	for t in Defs.MODULES:
		var w: String = str(Defs.MODULES[t].get("weapon", ""))
		if w != "" and not Defs.MODULES[t].get("hidden", false) and float(Defs.WEAPONS[w].get("damage", 0.0)) > 0.0 and Defs.WEAPONS[w].range >= BattleStations.reach():
			longest += t + " "
	var strays := [BattleStations.scatter(op, gun, arena)]
	arena.ships[ids[1]].global_position += Vector3(0, 5000, 0)
	strays.append(BattleStations.scatter(op, gun, arena))
	strays.append(BattleStations.scatter(op, Array(op.types).find("laser_base"), arena))
	var sight: GDScript = load("res://scripts/clarity/gun_sight.gd")
	op.target_module = -1
	var far := [sight.far_words(arena, op, [gun], big)]
	op.target_module = 3
	far.append(sight.far_words(arena, op, [gun], big))
	big.global_position = op.global_position + Vector3(600, 0, 0)
	far.append(sight.far_words(arena, op, [gun], big))
	big.global_position = op.global_position + Vector3(890, 0, 0)
	op.target_module = -1
	_check(far == ["", "FAR SHOTS HIT THE SHIP, NOT THE MARKED PART", ""], "who marked a part reads past 640 m that far shots do not find it (%s)" % [far])
	arena.ships[ids[1]].global_position -= Vector3(0, 5000, 0)
	_check(strays == [0.0, BattleStations.FAR_SCATTER, 0.0], "with nobody nearer than 640 m the roof guns hit a ship, not a part of it (%s)" % [strays])
	_check(longest == "rocket_l ", "no gun but the slow large missile outreaches an Outpost's roof guns (%s)" % [longest])
	big.cloak = Cloak.HIDDEN
	big.cloak_seen = 0
	var hidden: Array = state.call()
	_check(Cloak.hides(big, op.team) and hidden == calm, "a cloaked enemy frigate in reach changes nothing at the Outpost, or its shutters gave it away (%s)" % [hidden])
	big.cloak = Cloak.OFF
	var up: Array = state.call()
	_check(up == [true, "laser_shell", snappedf(BattleStations.OPEN_HP / Outpost.VAULT_HP, 0.01)], "an enemy frigate in reach shuts the vault and loads the roof guns' shells (%s)" % [up])
	# The shut lid stops what flies along over the vault, on its way to another part.
	var over: Vector3 = op.cell_pos(vault) + VaultLid.BOX.get_center() + Vector3(0, 0.6, 0)
	var skim := func(up_by: float) -> Array:
		var from: Vector3 = op.global_transform * (over + Vector3(0, up_by, -4.3))
		var to: Vector3 = op.global_transform * (over + Vector3(0, up_by, 40.0))
		var m: int = op.raycast_module(from, to)
		var vault0: float = op.hp[vault]
		var hurt: Array = Gunnery.pierce_hit(op, m, from, (to - from).normalized(), Defs.WEAPONS.cannon_m, arena).map(func(h): return h[0]) if m == vault else []
		op.hp[vault] = vault0
		return [m == vault, hurt == [vault]]
	_check(BattleStations.lid_since(self) == -BattleStations.LID_FALLS, "a guest, who has no note of the shutters, can look at a shut vault")
	op.get_meta("battle").since = Defs.game_time() - 1.0
	op.get_meta("battle").until = Defs.game_time() + 60.0
	op.get_meta("battle").look = Defs.game_time() + 60.0
	var falling: Array = skim.call(0.0)
	op.get_meta("battle").since = Defs.game_time() - 3.0
	var on_it: Array = skim.call(0.0)
	var past: Array = skim.call(3.0)
	op.get_meta("battle").until = -INF
	var open: Array = skim.call(0.0)
	_check(on_it == [true, true] and not past[0] and not open[0] and not falling[0], "a shot along the shut vault's lid bursts there and is a hit on the vault, 3 m higher, or with the lid open or still falling, it flies on (%s, %s, %s, %s)" % [on_it, past, open, falling])
	op.get_meta("battle").until = Defs.game_time() + BattleStations.STAY
	op.get_meta("battle").look = -1.0
	var steps := range(BattleStations.SHELLS + 1).map(func(_k): return BattleStations.volley(op, gun, arena))
	_check(steps.count(1.0) == BattleStations.SHELLS - 1 and steps[-1] == BattleStations.SLOW, "after its %d shells a roof gun fires the odd one only (%s)" % [BattleStations.SHELLS, steps])
	# A person goes on with its plain bolts, and reads what is left (QA, 29 Dec: a seat
	# with nothing to fire after 80 s and not a word about it).
	var roofs_: Array = range(op.types.size()).filter(func(i): return BattleStations.is_roof(op, i))
	var shells0: Dictionary = op.get_meta("battle").shells.duplicate()
	op.set_meta("bench_hand", true)
	_check(BattleStations.HAND and BattleStations.by_hand(op, gun), "a person turns a roof gun by hand, without any switch")
	BattleStations.HAND = false
	_check(not BattleStations.by_hand(op, gun), "switched off for a bench, nobody does")
	BattleStations.HAND = true
	var by_hand := []
	for n in [16, 5, 1, 0]:
		for r in roofs_:
			op.get_meta("battle").shells[r] = float(n)
		by_hand.append([BattleStations.shell_words(op, roofs_), BattleStations.volley(op, gun, arena), BattleStations.weapon(op, gun, arena), BattleStations.packed(op) & 1])
	op.remove_meta("bench_hand")
	op.get_meta("battle").shells = shells0
	op.get_meta("battle").plain.clear()
	_check(by_hand == [["", 1.0, "laser_shell", 1], ["HARD SHELLS LEFT: 10", 1.0, "laser_shell", 1], ["HARD SHELLS LEFT: 2", 1.0, "laser_shell", 1], ["HARD SHELLS GONE, WEAK BOLTS: NEW ONES ONCE THE BIG SHIP IS GONE", 1.0, "laser_plain", 1]],
		"a person at the roof guns reads what shells are left and goes on with plain bolts (%s)" % [by_hand])
	big.global_position = op.global_position + Vector3(5000, 0, 0)
	big.net_pos = big.global_position
	op.get_meta("battle").until = Defs.game_time() + 0.0
	await _frames(3)
	var after: Array = state.call()
	_check(after == calm, "with the frigate gone it stands down (%s)" % [after])
	# A person at a roof gun: it follows a small ship and fires its shells, the one the staff have does not.
	var small = arena.ships[ids[1]]
	var roof: Array = range(op.types.size()).filter(func(i): return op.types[i] == "laser_heavy")
	var keep: Dictionary = arena.crew.duplicate(true)
	op.target_id = small.ship_id
	var slow := func() -> Array: return roof.map(func(i): return [Gunnery.too_slow_for(op, i, small), BattleStations.weapon(op, i, arena)])
	arena.crew = {1: {"team": 0, "ship": op.ship_id, "seat": op.seat_of[roof[0]], "walk": 0, "carry": 0, "hp": 100.0, "dead": 0.0}}
	var hand: Array = slow.call()
	var small_at: Vector3 = small.global_position
	small.global_position = op.global_position + Vector3(0, 0, -700)
	_check(slow.call().all(func(s): return s[0]) and roundf(Gunnery.reach_on(op, roof[0], small) * 0.98) == 640.0 and Gunnery.reach_on(op, roof[0], big) == 960.0, "by hand the roof guns reach a small ship to 640 m, a frigate to 960 m")
	arena.crew[1].seat = "gun1"
	_check(roundf(Gunnery.reach_on(op, roof[0], small) * 0.98) == 640.0, "nobody is sent to the roof guns for a small ship past 640 m")
	small.global_position = small_at
	var beside: Array = slow.call()
	arena.crew[1].seat = op.seat_of[roof[0]]
	const STAFF := [[true, "laser_heavy"], [true, "laser_heavy"]]
	_check(roof.size() == 2 and hand == [[false, "laser_shell"], [false, "laser_shell"]] and beside == STAFF, "a person at the roof guns hits small ships with the shells of both, the staff there don't (%s, %s)" % [hand, beside])
	var edge: int = range(small.types.size()).reduce(func(x, y): return x if absf(small.cell_pos(x).x) >= absf(small.cell_pos(y).x) else y)
	small.global_position = op.global_position + Vector3(0, 0, -400)
	arena.declare_tile(op.ship_id, small.ship_id, edge)
	var marked := [op.target_id == small.ship_id, op.target_module]
	var bow: Vector3 = (small.global_transform * small.cell_pos(edge) - op.global_position).normalized()
	var w_roof: Dictionary = Defs.WEAPONS.laser_heavy
	var places := {}
	for v in 24:   # a volley each: always the hull, engines or shields, never the gun or the bridge pointed at
		op.remove_meta("small_place")
		var way: Vector3 = op._assist(bow, op.global_position, w_roof, 0.2, arena, "", true)
		var at: int = op.get_meta("small_place")[1]
		places[at] = way.angle_to(small.global_transform * small.cell_pos(at) - op.global_position) < 0.005 and Defs.family(small.types[at]) in Outpost.STAFF_AIM
	var words: String = load("res://scripts/clarity/gun_sight.gd").far_words(arena, op, roof, small)
	small.global_position = op.global_position + Vector3(0, 0, -900)
	words += load("res://scripts/clarity/gun_sight.gd").far_words(arena, op, roof, small)   # nothing hits it there: not a word about parts
	big.global_position = op.global_position + Vector3(400, 0, 0)
	arena.declare_tile(op.ship_id, big.ship_id, edge)
	var big_at: Vector3 = big.global_transform * big.cell_pos(edge) - op.global_position
	var to_part: float = op._assist(big_at, op.global_position, w_roof, 0.2, arena, "", true).angle_to(big_at)
	var big_mark: int = op.target_module
	big.global_position = op.global_position + Vector3(5000, 0, 0)
	op.target_id = small.ship_id
	small.global_position = small_at
	op.target_module = -1
	_check(marked == [true, -1] and places.size() >= 3 and places.values().all(func(v): return v) and words == BattleStations.SMALL_WORDS,
		"no part of a small ship can be marked at an Outpost's guns, every volley goes to another place on its hull (%s, %s, %s)" % [marked, places, words])
	_check(big_mark == edge and to_part < 0.005, "a frigate's part they hit as marked (%s, %s)" % [big_mark, to_part])
	var bite := []   # one hard shell in the open hull of each
	for hit_ship in [small, big]:
		for arc in hit_ship.shield_arc_hp.size():
			hit_ship.shield_arc_hp[arc] = 0.0
		var hull0: Array = Array(hit_ship.hp)
		var aim_at: Vector3 = hit_ship.global_transform * hit_ship.cell_pos(hit_ship.types.find("bridge"))
		arena.fire(op, BattleStations.SHELL, aim_at + Vector3(0, 40, 0), Vector3(0, -480, 0))
		for f in 20:
			await _frames(1)
			for arc in hit_ship.shield_arc_hp.size():
				hit_ship.shield_arc_hp[arc] = 0.0
		var lost0 := 0.0
		for i in hull0.size():
			lost0 += maxf(0.0, hull0[i] - hit_ship.hp[i])
			hit_ship.hp[i] = hull0[i]
		bite.append(snappedf(lost0, 0.1))
	_check(bite[0] > 0.0 and is_equal_approx(bite[1], Defs.WEAPONS.laser_shell.damage) and bite[0] < bite[1] * 0.9, "a hard shell does less to a small ship, all to a frigate (%s)" % [bite])
	op.hp[roof[0]] = 0.0   # one shot out: the same seat goes on with the other, there is no second to run to
	_check(ShipInterior.seat_part(op, op.seat_of[roof[0]]) == roof[1] and op.seat_of.count(op.seat_of[roof[0]]) == 2, "both roof guns are one seat, it goes on with the one that is left")
	op.hp[roof[0]] = op.max_hp[roof[0]]
	var told := func() -> Array: return [Gunnery.roof_gun_words(op, small).get_slice(": ", 1), Gunnery.roof_seen_words(op, small) != ""]
	var before: Array = told.call()
	big.global_position = op.global_position + Vector3(1500, 0, 0)
	var warned := [Gunnery.roof_seen_words(op, big)]
	big.global_position = op.global_position + Vector3(5000, 0, 0)
	warned.append(Gunnery.roof_seen_words(op, big))
	_check(warned == ["ROOF LASERS reach you to 960 m", ""], "a frigate reads how far the roof guns reach before it is there (%s)" % [warned])
	var at: Vector3 = op.to_global(op.cell_pos(roof[0]))
	var shoots := func(at_it: Vector3) -> Array:
		arena._spawn_proj_visual(-77, "laser_shell", at, (at_it - at).normalized() * 200.0, small.ship_id, op.ship_id, 0, op.seat_of[roof[0]])
		arena._end_proj_visual(-77)
		return told.call()
	var wide: Array = shoots.call(small.global_position + Vector3(0, 200, 0))
	var fired: Array = shoots.call(small.global_position)
	const SPARED := ["too slow to hit a ship this small", false]
	_check(before == SPARED and wide == SPARED and fired == ["can hit a ship your size to 640 m", true], "raiders read that a roof gun follows them once it has fired at one, not when somebody sits down (%s, %s, %s)" % [before, wide, fired])
	for k in BattleStations.SHELLS:
		BattleStations.volley(op, roof[0], arena)
	var fed := func(secs: float) -> float:
		op.get_meta("battle").until = Defs.game_time() - 1.0
		op.get_meta("battle").fed = Defs.game_time() - secs
		op.get_meta("battle").look = -1.0
		BattleStations.on(op, arena)
		return snappedf(op.get_meta("battle").shells[roof[0]], 0.1)
	var held: float = fed.call(20.0)
	op.get_meta("battle").shot[roof[0]] = Defs.game_time() - BattleStations.STAY - 1.0   # still sits there, has not fired for a while
	var rested: float = fed.call(20.0)
	for r in roof:
		op.get_meta("battle").shells[r] = 0.0
	op.get_meta("battle").until = Defs.game_time() - 1.0
	var gone_words := BattleStations.shell_words(op, roof)
	_check(gone_words == "HARD SHELLS GONE, WEAK BOLTS: REST THE GUN 20 s FOR NEW ONES", "with no big ship near the seat says how hard shells come back (%s)" % gone_words)
	arena.crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": op.ship_id, "carry": 0, "hp": 100.0, "dead": 0.0}
	var left: float = fed.call(20.0)
	_check(held == 0.0 and rested == snappedf(20.0 / BattleStations.REFILL, 0.1) and left == rested, "its shells come back once nobody sits there or the gun has rested 20 s: firing %.1f, resting %.1f, empty seat %.1f after 20 s" % [held, rested, left])
	hand = slow.call()
	_check(hand == [[true, "laser_heavy"], [true, "laser_heavy"]], "left to the staff both are too slow again (%s)" % [hand])
	arena.crew = keep
	op.target_id = 0
	for id in ids:
		var s = arena.ships[id]
		s.alive = false
		arena.ships.erase(id)
		s.queue_free()


## DEEP (scripts/combat/part_depth.gd): a frigate's bridge is, from every side;
## guns, engines and a corvette's cockpit never are.
func _depth_check() -> void:
	const SIDES := [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
	var bad := []
	var shares := []
	for name in ["Ranger", "Lancer", "Halberdier", "Vanguard", "Citadel"]:
		var id: int = arena._next_ship_id
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": id, "team": 0, "design": name, "design_data": DesignLib.get_design(name), "slot": 0, "pos": Vector3(0, 1900, 0), "yaw": 0.0})
		await _frames(2)
		var s = arena.ships[id]
		var t0 := Time.get_ticks_usec()
		var n := 0
		for i in s.types.size():
			var f: String = Defs.family(s.types[i])
			if not f in ["helm", "bridge", "command", "laser", "cannon", "rocket", "thruster"]:
				continue
			n += 1
			var from := SIDES.filter(func(d): return PartDepth.deep(s, i, s.global_transform * (d * 300.0))).size()
			var brain: bool = f in ["helm", "bridge", "command"]
			if brain:
				shares.append("%s %d %%" % [name, roundi(PartDepth.share(s, i) * 100)])
			if from > 0 and not brain or brain and (from > 0) != (name in ["Vanguard", "Citadel"]) or name == "Citadel" and brain and from < 6:
				bad.append("%s %s from %d sides, share %d %%" % [name, s.types[i], from, roundi(PartDepth.share(s, i) * 100)])
		print("  %s: %.1f ms a part" % [name, (Time.get_ticks_usec() - t0) / 1000.0 / n])
		if name == "Citadel":   # its armour shot off, the bridge is not deep any more
			var b: int = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["bridge", "command"])[0]
			for i in s.types.size():
				if i != b and Defs.family(s.types[i]) in ["hull", "armor", "control", "reactor", "shield", "cargo"]:
					s.hp[i] = 0.0
			if PartDepth.deep(s, b, s.global_transform * Vector3(0, 0, -300)):
				bad.append("Citadel's bridge still deep with its hull gone")
		s.alive = false
		arena.ships.erase(id)
		s.queue_free()
	_check(bad.is_empty(), "DEEP: a frigate's bridge, no gun, engine or corvette's cockpit (%s; wrong: %s)" % [", ".join(shares), bad])


## SHIELD HOLDS (scripts/combat/shield_holds.gd): the word comes when most of a
## ship's damage has long ended on one side's shield; not in the first seconds,
## not for a teammate, not once the hull takes more, not after a pause.
func _holds_check() -> void:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": 0, "design": "Outpost", "design_data": Outpost.design(), "slot": 0, "pos": Vector3(0, 3400, 0), "yaw": 0.0})
	await _frames(2)
	var op = arena.ships[id]
	var front := range(op.shield_mods.size()).filter(func(a): return op.arc_dir(a).is_equal_approx(Vector3.FORWARD))
	_check(not front.is_empty(), "the Outpost has a shield at its front")
	var shoot := func(by: int, kind: int, dmg: float) -> void:
		arena._impact(op.to_global(Vector3(12, 5, -80)), kind, by, 1, "helm", id, 0, dmg, false, "laser")
	for k in 8:
		shoot.call(901, arena.IMPACT_SHIELD, 60.0)
		shoot.call(901, arena.IMPACT_HULL, 30.0)
	_check(ShieldHolds.side(901, op) == -1, "the first shells on a full shield say nothing")
	op.get_meta("shield_holds", {}).get(901, {})["since"] = Defs.game_time() - ShieldHolds.AFTER
	_check(ShieldHolds.side(901, op) in front, "most of 20 s of fire on the front shield: it holds (%d of %s)" % [ShieldHolds.side(901, op), front])
	_check(ShieldHolds.side(902, op) == -1, "a teammate who does not shoot at it is told nothing")
	shoot.call(901, arena.IMPACT_HULL, 200.0)
	_check(ShieldHolds.side(901, op) in front, "a word that stands does not flicker away at once")
	shoot.call(901, arena.IMPACT_HULL, 700.0)
	_check(ShieldHolds.side(901, op) == -1, "the hull takes more: it no longer holds")
	for h in op.get_meta("shield_holds", {}).get(901, {}).get("hits", []):
		h[0] -= ShieldHolds.SPAN + 1.0
	shoot.call(901, arena.IMPACT_SHIELD, 100.0)
	_check(ShieldHolds.side(901, op) in front, "what lies longer back than 20 s no longer counts")
	op.get_meta("shield_holds", {}).get(901, {})["last"] = Defs.game_time() - ShieldHolds.REST - 1.0
	shoot.call(901, arena.IMPACT_SHIELD, 100.0)
	_check(ShieldHolds.side(901, op) == -1, "after a pause the first shells say nothing again")
	# The way out: from in front of a shield to the nearest place none covers the vault.
	var vault: Vector3 = op.global_transform * op.cell_pos(Array(op.types).find("vault"))
	for k in op.shield_mods.size():   # a ship spawned outside a match begins with its shields empty
		op.shield_arc_hp[k] = op.arc_max(k)
	var turns := []
	for az: float in [-15.0, 0.0, 90.0, 180.0]:
		var at: Vector3 = op.to_global(Vector3(sin(deg_to_rad(az)), 0.05, -cos(deg_to_rad(az))) * 330.0)
		var way: Vector3 = ShieldHolds.free_place(op, at, vault)
		turns.append(roundi(rad_to_deg((way - op.global_position).angle_to(at - op.global_position))) if way != Vector3.INF else -1)
		_check(op.shield_arc_for(at, 0.0, vault) >= 0 and way != Vector3.INF and op.shield_arc_for(way, 0.0, vault) < 0, "from %d degrees round there is a place no shield covers" % az)
	_check(turns.max() <= 60, "and it is an eighth of the way round or little more (%s degrees)" % [turns])
	op.alive = false
	arena.ships.erase(id)
	op.queue_free()


## Dev, --still-table: the easiest shot there is. A person at the helm of a still ship
## clicks once, nothing locked, the nose dead on the middle of a still target: how many of
## the volley's bolts hit, at every distance the gun reaches. Real shots.
func _still_table() -> void:
	for pair: Array in [["Sparrow", "Sparrow"], ["Sparrow", "Ranger"], ["Dart", "Dart"], ["Ranger", "Ranger"], ["Ranger", "Sparrow"], ["Frame M", "Ranger"], ["Lancer", "Ranger"], ["Gleaner", "Ranger"], ["Vanguard", "Ranger"]]:
		for free: bool in [true, false]:   # without a lock, with
			var line := "STILL %s at %s, %s" % [pair[0], pair[1], "no lock" if free else "locked"]
			for far: float in [75.0, 150.0, 250.0, 384.0, 440.0]:
				var two := []
				for k in 2:
					two.append(arena._next_ship_id)
					arena._next_ship_id += 1
					arena._spawner.spawn({"id": two[k], "team": k, "design": pair[k], "design_data": DesignLib.get_design(pair[k]), "slot": 0, "pos": Vector3(0, 1500, -far * k), "yaw": 0.0 if k == 0 else 1.2})
				var me = arena.ships[two[0]]
				var foe = arena.ships[two[1]]
				await _frames(3)
				me.set_meta("dev_point", ["helm"])
				me.target_id = 0 if free else foe.ship_id
				me.target_module = -1
				for a in foe.shield_arc_hp.size():
					foe.shield_arc_hp[a] = 0.0
					foe._arc_delay[a] = 99.0
				var guns := range(me.types.size()).filter(func(i): return Gunnery.by_nose(me, i) and Defs.WEAPONS.get(Defs.MODULES[me.types[i]].get("weapon", ""), {}).has("speed") and me.types[i] != "hook" and Defs.WEAPONS[Defs.MODULES[me.types[i]].weapon].range >= far)
				var bolts := 0
				var hit := 0
				for r in 12:
					for i in foe.hp.size():
						foe.hp[i] = foe.max_hp[i]
					for g: int in guns:
						var w: Dictionary = Defs.WEAPONS[Defs.MODULES[me.types[g]].weapon]
						var gun: Vector3 = me.global_transform * me.cell_pos(g)
						await _frames(1)
						var to: Vector3 = (foe.global_position - me.global_position).normalized()
						var way: Vector3 = me._assist(to, gun, w, Defs.HELM_AIM_ASSIST, arena, "", true, true)
						var spread: float = float(w.get("spread", 0.0)) + me.helm_scatter()
						for b in int(w.burst):
							var d := (way + way.cross(Vector3.UP).normalized().rotated(way, randf() * TAU) * sqrt(randf()) * spread).normalized()
							bolts += 1
							hit += int(foe.raycast_module(gun, gun + d * (far + foe.radius * 2.0)) >= 0)
				line += " | %d m %s" % [far, "%.1f of 8" % (8.0 * hit / bolts) if bolts > 0 else "out of reach"]
				if far == 75.0:
					line = line.replace(", ", " (%d cells, scatter %.3f, guns %s), " % [me.total_cells, me.pilot_scatter(), guns.map(func(g): return me.types[g])])
				for s in [me, foe]:
					s.alive = false
					arena.ships.erase(s.ship_id)
					s.queue_free()
			print(line)


## Dev, --nose-table: a pilot points the nose at every part that can be seen, a
## little off (0 or 1 degree). Bolts that hit that part, and that hit the ship at all,
## with the part asked from each gun (old) and from the nose (new), scatter and all.
func _nose_table() -> void:
	for pair: Array in [["Ranger", "Sawfish"], ["Ranger", "Ranger"], ["Ranger", "Vanguard"], ["Sawfish", "Ranger"], ["Lancer", "Ranger"], ["Vanguard", "Ranger"], ["Dart", "Dart"], ["Dart", "Ranger"]]:
		var two := []
		for k in 2:
			two.append(arena._next_ship_id)
			arena._next_ship_id += 1
			arena._spawner.spawn({"id": two[k], "team": k, "design": pair[k], "design_data": DesignLib.get_design(pair[k]), "slot": 0, "pos": Vector3(0, 1500, -300.0 * k), "yaw": 0.0})
		var me = arena.ships[two[0]]
		var foe = arena.ships[two[1]]
		await _frames(3)
		me.target_id = foe.ship_id
		me.target_module = -1
		var guns := range(me.types.size()).filter(func(i): return Gunnery.by_nose(me, i) and Defs.WEAPONS.get(Defs.MODULES[me.types[i]].get("weapon", ""), {}).has("speed") and me.types[i] != "hook")
		for far: float in [75.0, 200.0, 340.0]:
			for wrong: float in [0.0, 1.0]:
				var got := {}   # [narrow, new] -> [bolts, on the part, on the ship]
				for yaw: float in [0.0, 90.0, 180.0]:
					foe.global_basis = Basis(Vector3.UP, deg_to_rad(yaw))
					foe.global_position = me.global_position + Vector3(0, 0, -far - foe.radius)
					var eye: Vector3 = me.global_position
					for i in foe.cells.size():
						var at: Vector3 = foe.global_transform * foe.cell_pos(i)
						if foe.raycast_module(eye, eye + (at - eye) * 1.5) != i:
							continue
						var kind: String = "narrow" if Defs.family(foe.types[i]) in ["saw", "thruster", "booster", "laser", "cannon", "rocket", "hook", "shield"] else "other"
						for k in 6:
							var d: Vector3 = (at - eye).normalized()
							d = d.rotated(d.cross(Vector3.UP).normalized().rotated(d, TAU * k / 6.0), deg_to_rad(wrong))
							for g: int in guns:
								var gun: Vector3 = me.global_transform * me.cell_pos(g)
								var w: Dictionary = Defs.WEAPONS[Defs.MODULES[me.types[g]].weapon]
								for new: bool in [false, true]:
									var way: Vector3 = me._assist(d, gun, w, Defs.HELM_AIM_ASSIST, arena, "", true, new)
									var spread: float = float(w.get("spread", 0.0)) + me.helm_scatter()
									way = (way + way.cross(Vector3.UP).normalized().rotated(way, randf() * TAU) * sqrt(randf()) * spread).normalized()
									var hit: int = foe.raycast_module(gun, gun + way * (far + foe.radius * 3.0))
									var e: Array = got.get_or_add([kind, new], [0, 0, 0])
									e[0] += 1
									e[1] += int(hit == i)
									e[2] += int(hit >= 0)
				var line := "NOSE %s at %s, %d guns, %3.0f m, %.0f deg off" % [pair[0], pair[1], guns.size(), far, wrong]
				for kind in ["narrow", "other"]:
					for new in [false, true]:
						var e: Array = got.get([kind, new], [0, 0, 0])
						line += " | %s %s part %2.0f %% ship %2.0f %%" % [kind, "new" if new else "old", 100.0 * e[1] / maxf(e[0], 1.0), 100.0 * e[2] / maxf(e[0], 1.0)]
				print(line)
		for s in [me, foe]:
			s.alive = false
			arena.ships.erase(s.ship_id)
			s.queue_free()


## A shot goes to the part a person points at, on a target that moves too; a
## marked part comes first; hired hands and bots get the ship's middle; a shot
## far beside the target stays where it is aimed.
func _point_check() -> void:
	var two := []
	for k in 2:
		var name: String = ["Vanguard", "Lancer"][k]
		two.append(arena._next_ship_id)
		arena._next_ship_id += 1
		arena._spawner.spawn({"id": two[k], "team": k, "design": name, "design_data": DesignLib.get_design(name), "slot": 0, "pos": Vector3(0, 1500, -300.0 * k), "yaw": 0.0})
	var me = arena.ships[two[0]]
	var foe = arena.ships[two[1]]
	await _frames(3)
	_occupy(me, "helm")
	me.target_id = foe.ship_id
	me.target_module = -1
	var laser: Dictionary = Defs.WEAPONS.laser
	var from: Vector3 = me.global_position
	var wrong := []
	for drift: Vector3 in [Vector3.ZERO, Vector3(0, 60, 0)]:
		foe.velocity = me.velocity + drift
		var lead: Vector3 = drift * (from.distance_to(foe.global_position) / Clarity.speed(laser))
		for i in foe.cells.size():
			var at: Vector3 = foe.global_transform * foe.cell_pos(i)
			for ahead: bool in [false, true]:   # some point at the ship, some ahead of it
				var got: Vector3 = me._assist((at + (lead if ahead else Vector3.ZERO) - from).normalized(), from, laser, Defs.AIM_ASSIST, arena, "", true)
				# Parts behind one another lie on one line: any of them is right.
				var on: Vector3 = from + got * from.distance_to(at + lead) - lead
				if on.distance_to(at) > foe.CELL * 0.75:
					wrong.append([i, drift.y, ahead, snappedf(on.distance_to(at), 0.1)])
	_check(wrong.is_empty(), "a person's shot goes to the part they point at (not: %s)" % [wrong.slice(0, 5)])
	foe.velocity = me.velocity
	# The nose exactly on a part: a pilot's guns, wherever they sit, all go there.
	var beside_it := []
	for i in foe.cells.size():
		var at: Vector3 = foe.global_transform * foe.cell_pos(i)
		for side: float in [-6.0, 6.0]:
			var gun: Vector3 = from + Vector3(side, 0, 0)
			var got: Vector3 = me._assist((at - from).normalized(), gun, laser, Defs.HELM_AIM_ASSIST, arena, "", true, true)
			var on: Vector3 = gun + got * gun.distance_to(at)
			if on.distance_to(at) > foe.CELL * 0.75 and foe.pointed_part(foe, from, at - from, 1000.0) == i:
				beside_it.append([i, side, snappedf(on.distance_to(at), 0.1)])
	_check(beside_it.is_empty(), "a pilot's two guns meet at the part the nose points at (not: %s)" % [beside_it.slice(0, 5)])
	# Nothing locked: the same help, for the enemy under the nose alone.
	me.target_id = 0
	await _frames(2)
	var part: int = foe.pointed_part(foe, from, foe.global_position - from, 1000.0)
	var spot: Vector3 = foe.global_transform * foe.cell_pos(part)
	var free := []
	for side: float in [-6.0, 6.0]:
		var gun: Vector3 = from + Vector3(side, 0, 0)
		free.append(me._assist((spot - from).normalized(), gun, laser, Defs.HELM_AIM_ASSIST, arena, "", true, true).angle_to(spot - gun) < 0.01)
	_check(free == [true, true] and me.target_id == 0, "without a lock too, and nothing is locked by it %s" % [free])
	await _frames(2)
	var wide: Vector3 = (foe.global_position - from).normalized().rotated(Vector3.UP, 0.6)
	_check(me._assist(wide, from + Vector3(6, 0, 0), laser, Defs.HELM_AIM_ASSIST, arena, "", true, true) == wide, "a nose that points past it shoots past it")
	me.target_id = foe.ship_id
	await _frames(2)
	var far: int = range(foe.cells.size()).reduce(func(a, b): return a if foe.cell_pos(a).length() > foe.cell_pos(b).length() else b)
	var to_far: Vector3 = (foe.global_transform * foe.cell_pos(far) - from).normalized()
	var middle: Vector3 = (foe.global_position - from).normalized()
	_check(me._assist(to_far, from, laser, Defs.AIM_ASSIST, arena).angle_to(middle) < 0.001 and to_far.angle_to(middle) > 0.01, "hired hands and bots still shoot at the ship's middle")
	# Just past the ship: two cells further in than its outermost part there, never
	# beyond its middle; most of a corvette pilot's scatter then lands.
	var spread := Defs.helm_scatter(40) + Defs.GUN_SPREAD
	var landed := [0, 0, 0]   # at the edge, a little inside it, at the middle
	var past := []
	for r in 12:
		var out: Vector3 = middle.rotated(Vector3.UP.rotated(middle, TAU * r / 12.0), deg_to_rad(7.0))
		if not me.points_past(foe, from, out, Clarity.speed(laser)):
			continue
		var edge: Vector3 = foe.global_transform * foe.cell_pos(me.pointed_part(foe, from, out, Clarity.speed(laser)))
		var went: Vector3 = me._assist(out, from, laser, Defs.AIM_ASSIST, arena, "", true)
		var off: Vector3 = (edge - foe.global_position).slide(middle)   # how far beside the middle, as seen from here
		var at: Vector3 = (from + went * from.distance_to(edge) - foe.global_position).slide(middle)
		past.append(absf(at.length() - maxf(off.length() - Defs.AIM_INSIDE, 0.0)) < 0.3 and (off.length() < 0.5 or at.length() < off.length() - 0.4) and at.dot(off) > -0.3)
		if me._assist(out, from, laser, Defs.AIM_ASSIST, arena).angle_to(middle) > 0.001:
			past.append("a bot too")
		for way in 3:
			var d: Vector3 = [(edge - from).normalized(), went, middle][way]
			for k in 100:
				var bolt: Vector3 = (d + Vector3.RIGHT.rotated(Vector3.FORWARD, randf() * TAU) * sqrt(randf()) * spread).normalized()
				landed[way] += int(foe.raycast_module(from, from + bolt * from.distance_to(foe.global_position) * 1.3) >= 0)
	_check(past.size() >= 8 and past.all(func(p): return p is bool and p), "a person's shot just past the ship goes a little inside its edge, a bot's to the middle as ever (%s)" % [past])
	_check(landed[1] > landed[0] * 1.3, "and more of a corvette pilot's scatter lands there (edge, inside, middle: %s of %d)" % [landed, past.size() * 100])
	me.target_module = far
	_check(me._assist(middle, from, laser, Defs.AIM_ASSIST, arena, "", true).angle_to(to_far) < 0.001, "a marked part comes before the one pointed at")
	me.target_module = -1
	var beside := middle.rotated(Vector3.UP, 0.6)
	_check(me._assist(beside, from, laser, Defs.AIM_ASSIST, arena, "", true).angle_to(beside) < 0.001, "a shot far beside the target stays where it is aimed")
	_check(me.person_aims("helm", arena) and not me.person_aims("gun4", arena), "only a seat with a person in it gets the part they point at")
	for s in [me, foe]:
		s.alive = false
		arena.ships.erase(s.ship_id)
		s.queue_free()


## A crewed preset flown alone says WHY parts are off and what turns them on
## (vision 2026-12-16: Lancer read "OFF, not enough Command Points").
func _crew_note_check() -> void:
	var ld := DesignLib.get_design("Lancer")
	var lid: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": lid, "team": 0, "design": "Lancer", "design_data": ld, "slot": 0, "pos": Vector3(0, 700, 0), "yaw": 0.0})
	var l = arena.ships[lid]
	await _frames(3)
	_occupy(l, "helm")
	await _frames(3)
	var note: String = l.offline_note("helm")
	print("  Lancer alone: %s (%d/%d CP)" % [note, l.cp_needed(), l.cp_supply()])
	_check(note.begins_with("OFF: Rockets S needs 1 more crew aboard (Command Points)"), "a crewed preset flown alone says one more crew turns the rest on")
	# An ion hit is never told as a lack of crew (hazard tour, 23 Dec 2026).
	var r = arena.ships.values().filter(func(x): return x != l and x.alive and x.offline_summary() == "")
	if not r.is_empty():
		var zi: int = range(r[0].types.size()).filter(func(i): return ShipSystems.can_be_off(r[0], i))[0]
		ShipSystems.ion(r[0], zi, 3.0)
		var zn: String = r[0].offline_note("helm")
		print("  ion hit: " + zn)
		_check(zn.begins_with("OFF 3 s: ") and not "Command" in zn, "an ion hit part reads OFF with its seconds, not a lack of Command Points")
	else:
		_check(false, "a ship with everything running for the ion hit line")
	print("  pick note: " + DesignLib.solo_note("Lancer"))
	_check(DesignLib.solo_note("Lancer").contains("Rockets S") and DesignLib.solo_note("Sparrow") == "", "a crewed pick says what stays off flown alone; a solo ship says nothing")
	l.alive = false
	arena.ships.erase(lid)
	l.queue_free()


## Dev check (space-big): two bot ships fight inside a solid asteroid belt.
## -- --offline --spectate --weapons-test --galaxy --seed=N --belt-fight[=A:B:SECS]
## Prints BELT lines: distance, rock hits vs ship hits, stuck/dead.
func _belt_fight() -> void:
	var g = arena.galaxy
	await _frames(20)
	var spec := "Lancer:Ranger:90"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--belt-fight="):
			spec = a.trim_prefix("--belt-fight=")
	var sp := spec.split(":")
	var sys := -1
	var f: Dictionary = {}
	for s in g.data.systems:
		for ft in s.features:
			if str(ft.kind) == "belt":
				sys = int(s.id)
				f = ft
				break
		if sys >= 0:
			break
	if sys < 0:
		print("BELT no belt in this galaxy")
		return
	Net.settings.bots = 1
	var mid: float = float(f.get("mid", (float(f.radius) + float(f.inner)) * 0.5))
	var base: Vector3 = g.to_world(sys, Vector3(mid, 0, 0))
	var a := _spawn(0, sp[0], base, 0.0)
	var gap := float(sp[3]) if sp.size() > 3 else 400.0
	var b := _spawn(1, sp[1], base + Vector3(0, 0, -gap), PI)
	await _frames(2)
	g.place(a, sys, base)
	g.place(b, sys, base + Vector3(0, 0, -gap))
	var n_near: int = g.belts.near(sys, Vector3(mid, 0, -200), 400.0).size() if g.belts else -1
	print("BELT sys %d mid %d m, boulders within 400 m of the fight: %d" % [sys, int(mid), n_near])
	var rock0: int = arena.sim_rock_hits
	var hp_a0 := _hp(a)
	var hp_b0 := _hp(b)
	var secs := float(sp[2]) if sp.size() > 2 else 90.0
	var t := 0.0
	var dmin := INF
	var dsum := 0.0
	var dn := 0
	while t < secs and a.alive and b.alive:
		await _frames(30)
		t += 0.5
		var d: float = a.global_position.distance_to(b.global_position)
		dmin = minf(dmin, d)
		if t > 20.0:
			dsum += d
			dn += 1
		if int(t * 2.0) % 20 == 0:
			print("BELT t %d s: gap %d m, cruise %s/%s, speeds %.0f/%.0f, hp %.0f%%/%.0f%%, rock hits %d" % [int(t), int(d), a.cruise, b.cruise, a.velocity.length(), b.velocity.length(), 100.0 * _hp(a) / hp_a0, 100.0 * _hp(b) / hp_b0, arena.sim_rock_hits - rock0])
	print("BELT DONE %s vs %s: %d s, min gap %d m, mean gap after 20 s %d m, rock hits %d, ship hp %.0f%% / %.0f%%, alive %s/%s, fired %s" % [sp[0], sp[1], int(t), int(dmin), int(dsum / maxf(1, dn)), arena.sim_rock_hits - rock0, 100.0 * _hp(a) / hp_a0, 100.0 * _hp(b) / hp_b0, a.alive, b.alive, str(arena.sim_fired)])


## Honest finding for vision/galaxy (G: "a sun-surviving ship" may hide the
## Core): park ships in a star's heat band with nothing healing them except
## modelled crew. -- --offline --spectate --weapons-test --galaxy --seed=N
## --sun-sit=DESIGN[,DESIGN..]:FRAC:SECS:REPAIRERS
## FRAC 0 = heat edge, 1 = kill line. Station keeping: velocity zeroed each
## tick (a pilot holding position). REPAIRERS crew each heal the most damaged
## part at Defs.REPAIR_RATE (optimistic: no walking, no reach limit). Bot
## crews resupply shield batteries (Supply._bot_haul). Fires run as normal.
func _sun_sit() -> void:
	var g = arena.galaxy
	var ph = g.phenomena
	await _frames(20)
	var spec := "Ranger:0.5:120:0"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sun-sit="):
			spec = a.trim_prefix("--sun-sit=")
	var sp := spec.split(":")
	var designs := sp[0].split(",")
	var frac := float(sp[1])
	var secs := float(sp[2])
	var reps := int(sp[3])
	var sys := -1
	var star: Array = []
	for s in g.data.systems:
		for e in ph.stars(s):
			if e[1].kind == "star" and float(e[1].dps) > 0.0:
				sys = int(s.id)
				star = e
				break
		if sys >= 0:
			break
	if sys < 0:
		print("SUN no star in this galaxy")
		return
	var st: Dictionary = star[1]
	var centre: Vector3 = star[0]
	var dd: float = float(st.kill) + (1.0 - frac) * (float(st.heat) - float(st.kill))
	var dps: float = float(st.dps) * (0.05 + 1.6 * frac * frac)
	print("SUN sys %d type %s: star dps %.0f, kill %d m, heat %d m; parked at %d m (frac %.2f) = %.1f HP/s on %d facing parts; repairers %d" % [sys, g.system(sys).type, float(st.dps), int(st.kill), int(st.heat), int(dd), frac, dps, Phenomena.HEAT_PARTS, reps])
	var ships: Array = []
	var k := 0
	for dn in designs:
		var dir := Vector3(cos(k * 0.9), 0.0, sin(k * 0.9))
		var pos: Vector3 = centre + dir * dd
		var s: Node = _spawn_w(0, dn, pos, 0.0) if W_DESIGNS.has(dn) else _spawn(0, dn, pos, 0.0)
		ships.append([dn, s, _hp(s), pos])
		k += 1
	await _frames(2)
	var face := sp.size() > 4 and sp[4] == "face"
	for e in ships:
		g.place(e[1], sys, e[3])
		if face:
			e[1].look_at(centre, Vector3.UP)   # nose (and front shields) to the star
		# Arrive stocked: full shield/gun stores and a full reactor bank.
		for i in e[1].types.size():
			if e[1].store_max[i] > 0.0:
				e[1].store[i] = e[1].store_max[i]
		e[1].reactor_store = 4.0
	# --sun-shot=PREFIX (xvfb, no --spectate): park my own ship beside the
	# first test ship, looking at it, and save a frame each second.
	var shot_pre := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sun-shot="):
			shot_pre = a.trim_prefix("--sun-shot=")
	var mine = arena.ships.get(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", -1)))
	var mine_pos := Vector3.ZERO
	# --sun-own (clarity): you sit at the first test ship's helm instead, so
	# its own HUD (supply rows, shield heat line) is in the frames.
	if shot_pre != "" and mine != null and "--sun-own" in OS.get_cmdline_user_args():
		var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
		me["ship"] = ships[0][1].ship_id
		me["seat"] = "helm"
		mine.visible = false
		g.place(mine, sys, ships[0][3] + Vector3(0, 4000, 0))
		mine.set_meta("tutorial_safe", true)
		mine = null
		var t2 := 0.0
		var nx := 2.0
		while t2 < secs:
			await _frames(1)
			t2 += 1.0 / float(Engine.physics_ticks_per_second)
			var s0 = ships[0][1]
			if is_instance_valid(s0):
				s0.global_position = ships[0][3]
				s0.velocity = Vector3.ZERO
				for i in s0.shield_mods:
					s0.online[i] = 1
					if "--sun-own-full" in OS.get_cmdline_user_args():
						s0.store[i] = s0.store_max[i]   # crew kept its battery fed
			if t2 >= nx:
				nx += 1.0
				if is_instance_valid(s0):
					var a0: int = int(s0.shield_heat_arc)
					print("SUN OWN t %d heat %.2f arc %d arc fill %s state %d" % [int(t2), float(s0.shield_heat), a0, str(snappedf(s0.shield_arc_hp[a0] / s0.arc_max(a0), 0.01)) if a0 >= 0 else "-", Clarity.sun_heat_state(s0)])
				get_viewport().get_texture().get_image().save_png("%s_%03d.png" % [shot_pre, int(t2)])
		return
	if shot_pre != "" and mine != null:
		var p0: Vector3 = ships[0][3]
		var out: Vector3 = (p0 - centre).normalized()
		var side: Vector3 = out.cross(Vector3.UP).normalized()
		mine_pos = p0 + side * 26.0 + out * 22.0 + Vector3.UP * 4.0
		# --sun-far=M (art): watch from M metres on the same line (enemy's view)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--sun-far="):
				mine_pos = p0 + (mine_pos - p0).normalized() * float(a.trim_prefix("--sun-far="))
		g.place(mine, sys, mine_pos)
		mine.set_meta("tutorial_safe", true)
		mine.visible = false   # only the camera rides here
	for e in ships:
		var on := 0
		var all := 0
		for i in e[1].types.size():
			if e[1].types[i] == "collector":
				all += 1
				on += int(e[1].is_online(i))
		if all > 0:
			print("SUN %s collectors %d/%d online, economy %s, cp %d/%d" % [e[0], on, all, arena.economy != null, e[1].cp_used, e[1].cp_supply()])
	var t := 0.0
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var next_print := 0.0
	var next_shot := 2.0
	while t < secs:
		await _frames(1)
		t += dt
		if shot_pre != "" and mine != null and is_instance_valid(mine):
			mine.global_position = mine_pos
			mine.velocity = Vector3.ZERO
			mine.ang_velocity = Vector3.ZERO
			mine.look_at(ships[0][3], Vector3.UP)
			for i in mine.shield_arc_hp.size():
				mine.shield_arc_hp[i] = 0.0   # keep my own bubble out of the picture
			var s0 = ships[0][1]
			if is_instance_valid(s0):
				for i in s0.shield_mods:
					s0.online[i] = 1   # no crew in this mode: keep the generator on as a crewed ship would
			if t >= next_shot:
				next_shot += 1.0
				get_viewport().get_texture().get_image().save_png("%s_%03d.png" % [shot_pre, int(t)])
		for e in ships:
			var s = e[1]
			if not is_instance_valid(s) or not s.alive:
				if e.size() < 5:
					e.append(t)   # time of death
				continue
			s.global_position = e[3]
			s.velocity = Vector3.ZERO
			s.ang_velocity = Vector3.ZERO
			for r in reps:
				var worst := -1
				var wf := 1.0
				for i in s.types.size():
					if s.ghost[i] or s.part_gone(i):
						continue
					var mx: float = Defs.part_hp(s.types[i])
					var f: float = s.hp[i] / maxf(mx, 1.0)
					if f < wf:
						wf = f
						worst = i
				if worst >= 0:
					s.heal_module(worst, Defs.REPAIR_RATE * dt)
		if t >= next_print:
			next_print += 15.0
			var line := "SUN t %d s:" % int(t)
			for e in ships:
				var s = e[1]
				if not is_instance_valid(s) or not s.alive:
					line += "  %s DEAD" % e[0]
					continue
				var ore: float = Storage.current.count(s, "volatiles_ore") if Storage.current != null else 0.0
				line += "  %s hp %.0f%% shield %.0f ore %.0f heat %.2f" % [e[0], 100.0 * _hp(s) / e[2], s.shield_hp, ore, s.shield_heat]
			print(line)
	var out := "SUN DONE frac %.2f reps %d:" % [frac, reps]
	for e in ships:
		if is_instance_valid(e[1]) and e[1].alive:
			var ore2: float = Storage.current.count(e[1], "volatiles_ore") if Storage.current != null else 0.0
			out += "  %s SURVIVED (%.0f%%, ore %.0f)" % [e[0], 100.0 * _hp(e[1]) / e[2], ore2]
		else:
			out += "  %s died at %d s" % [e[0], int(e[4]) if e.size() > 4 else -1]
	print(out)
	var vals := ""
	for dn in designs:
		var dd2: Dictionary = DesignLib.normalize(W_DESIGNS[dn]) if W_DESIGNS.has(dn) else DesignLib.get_design(dn)
		vals += "%s %d; " % [dn, int(DesignLib.stats(dd2).value)]
	out = "SUN VALUES " + vals
	print(out)


## Stands in for the arena: only rocks where the test puts them.
class RockField extends Node:
	var find_bodies: Array = []
	var rock_info: Array = []
	var ships := {}
	var person := false
	func same_system(_a: Node, _b: Node) -> bool:
		return true
	func same_space(_a: Node, _b: Node) -> bool:
		return true
	func seat_taken(_id: int, _seat: String) -> bool:
		return person
	var rocks: Array = []
	func rocks_near(_pos: Vector3, _sys := -1) -> Array:
		return rocks


## Batteries and magazines hold 1.5 times Defs' number (G 24 Dec: no
## automation), one of one stays one, and a friend's PC gets the same number.
func _stores() -> void:
	var off := []
	for t: String in Defs.MODULES:
		var cap := Supply.capacity(t)
		var def: Dictionary = Defs.MODULES[t]
		var w: Dictionary = Defs.WEAPONS.get(def.get("weapon", ""), {})
		var plain := float(def.get("battery", w.get("battery", w.get("mag", 0))))
		if cap != floorf(plain * 1.5) or cap * Supply.SCALE > 255.0:
			off.append(t)
	_check(off.is_empty() and Supply.capacity("helm") == 9.0 and Supply.capacity("rocket_l") == 1.0, "every battery and magazine holds 1.5 times as much and fits its sync byte %s" % [off])
	_check(DesignLib.pilot_volleys(DesignLib.get_design("Sparrow").cells) == int(Supply.capacity("helm")), "the builder counts the pilot's volleys from the same number")


## Walks a body from `from` to where part i is in reach, as a person walks: metres, -1 = stuck.
func _walk_to(s: Node, from: Vector3, i: int) -> float:
	var path = BayDrones.way(s, from, func(p, _t): return ShipInterior.in_reach(s, p, i))
	if path == null:
		return -1.0
	var at := from
	var gone := 0.0
	for q: Vector3i in path:
		var p: Vector3 = BayDrones._pos(q)
		if ShipInterior.tile_of(p).y != ShipInterior.tile_of(at).y:
			at = ShipInterior.climb(s, at, signi(ShipInterior.tile_of(p).y - ShipInterior.tile_of(at).y))
			gone += ShipInterior.TILE
		for k in 80:
			var step := Vector3(p.x - at.x, 0, p.z - at.z).limit_length(0.1)
			if step.length() < 0.02:
				break
			var on := ShipInterior.move(s, at, step)
			gone += on.distance_to(at)
			at = on
	return gone if ShipInterior.in_reach(s, at, i) else -1.0


## Cells that more than one part of a drawing fills.
func _cells_twice(cells: Array) -> Array:
	var at := {}
	var out := []
	for c in cells:
		var sz := DesignLib.footprint(c[0], 0)
		for k in sz.x * sz.y * sz.z:
			var q := Vector3i(c[1] + k % sz.x, c[2] + k / sz.x % sz.y, c[3] + k / sz.x / sz.y)
			if at.has(q):
				out.append("%s: %s and %s" % [q, at[q], c[0]])
			at[q] = c[0]
	return out
