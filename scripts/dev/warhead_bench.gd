extends "res://scripts/dev/ram_bench.gd"
## What one antimatter warhead does (warhead.gd): it goes off on the bare hull
## of each target from RUNS sides, then a second one from the same side.
## Run: -- --offline --spectate --warhead-bench=Ranger,Vanguard,Post,Outpost
## --warhead-flight: how one ends that was fired from 450 m at a ship with bots
## aboard, with its shields up and down (--bot-looks=1 = they always notice).
## --warhead-duel: a bot Watchtower with one aboard fights the target for 60 s.
## Prints per target: alive after one and two, rooms and hull left, how wide
## the hole is, and who of brain and reactor is left.

const BOT := preload("res://scripts/combat/bot.gd")


func _ready() -> void:
	var ships: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--warhead-bench="):
			ships = a.trim_prefix("--warhead-bench=").split(",")
	if ships.is_empty():
		return   # the systems test only borrows go()
	Net.settings.bots = Net.BOTS_DUMMIES
	for i in 3:
		await get_tree().physics_frame
	for s in ships:
		if "--warhead-duel" in OS.get_cmdline_user_args():
			await _duel(s)
		elif "--warhead-arrive" in OS.get_cmdline_user_args():
			await _arrive(s)
		elif "--warhead-flight" in OS.get_cmdline_user_args():
			await _flights(s)
		else:
			await _target(s)
	get_tree().quit()


func _target(target: String) -> void:
	for n in [1, 2]:
		var alive := 0
		var rooms := 0.0
		var hull := 0.0
		var wide := 0.0
		var why := {}
		var vault := 1.0
		var lines := []
		for k in RUNS:
			var r: Dictionary = await go(target, k, n)
			alive += int(r.alive)
			rooms += r.rooms / RUNS
			hull += r.hull / RUNS
			wide += r.wide / RUNS
			vault = minf(vault, r.vault)
			why[r.why] = why.get(r.why, 0) + 1
			lines.append("%d%%" % roundi(r.rooms * 100.0))
		print("WARHEAD %d on %s: alive %d of %d, rooms left %d%%, hull left %d%%, hole %d m wide; %s; vault at least %d%%; rooms %s" % [n, target, alive, RUNS, roundi(rooms * 100.0), roundi(hull * 100.0), roundi(wide), why, roundi(vault * 100.0), lines])


func _place(target: String, at: Vector3) -> Node:
	if not target in ["Post", "Outpost"]:
		return _spawn(1, target, at, 0.0)
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": 1, "design": target, "design_data": FieldPost.design() if target == "Post" else Outpost.design(), "slot": 0, "pos": at, "yaw": 0.0})
	return arena.ships[id]


static func _vault(s: Node) -> float:
	var i: int = s.types.find("vault")
	return s.hp[i] / s.max_hp[i] if i >= 0 else 1.0


static func is_room(s: Node, i: int) -> bool:
	return not s.ghost[i] and not Defs.family(s.types[i]) in ["armor", "hull", "wedge", "corridor"]


func go(target: String, k: int, n: int) -> Dictionary:
	await _clear()
	var s: Node = _place(target, Vector3(0, 400, 0))
	_occupy(s)
	for i in 3:
		await get_tree().physics_frame
	var side := TAU * float(k) / RUNS
	var dir := Vector3(sin(side), 0.35 * float(k % 3 - 1), cos(side)).normalized()
	var gone := []
	var last: PackedFloat32Array = s.hp.duplicate()   # what the blow left, before a dying ship breaks further
	for j in n:
		if not s.alive:
			break
		var from: Vector3 = s.global_position + dir * (s.radius + 60.0)
		# At the nearest part still standing to where the first one struck.
		var m: int = s.raycast_module(from, s.global_position - dir * s.radius)
		if m < 0:
			var best := INF
			for i in s.types.size():
				if s.hp[i] > 0.0 and not s.ghost[i] and from.distance_to(s.global_transform * s.cell_pos(i)) < best:
					best = from.distance_to(s.global_transform * s.cell_pos(i))
					m = i
		Warhead.blast(arena, s.global_transform * s.cell_pos(m), -1, Warhead.REACH, {"team": 0, "owner": 0, "seat": "", "struck": s.ship_id})
		last = s.hp.duplicate()
		await get_tree().physics_frame
	var rooms := 0
	var left := 0
	var brain := false
	var reactor := false
	for i in s.types.size():
		if s.ghost[i]:
			continue
		if last[i] <= 0.0:
			gone.append(s.cell_pos(i))
		if is_room(s, i):
			rooms += 1
			left += int(last[i] > 0.0)
		brain = brain or s.types[i] in Defs.BRAINS and last[i] > 0.0
		reactor = reactor or Defs.family(s.types[i]) == "reactor" and last[i] > 0.0
	var wide := 0.0
	for a in gone:
		for b in gone:
			wide = maxf(wide, (a as Vector3).distance_to(b))
	var why := "no brain" if not brain else ("no reactor" if not reactor else ("hull" if not s.alive else "lives"))
	if "--warhead-verbose" in OS.get_cmdline_user_args():
		print("WARHEAD   %s (%s) side %d: %s, rest %.2f, hull %.2f, merciful %s" % [target, s.design.get("class", ""), k, why, s.rest_fraction(), s.health_fraction(), n == 1 and Warhead.last_kind])
	return {"alive": s.alive, "rooms": float(left) / maxi(rooms, 1), "hull": s.health_fraction(), "wide": wide, "why": why, "vault": _vault(s)}


## --warhead-arrive: from which height it comes in at the end, and whether the
## shield takes it when the nose is turned to it in the plane.
func _arrive(target: String) -> void:
	await _clear()
	var b: Node = _place(target, Vector3(0, 400, 0))
	for i in 3:
		await get_tree().physics_frame
	var w: Dictionary = Defs.WEAPONS[Warhead.WEAPON]
	for far in [160.0, 200.0, 250.0, 300.0, 450.0, 700.0]:
		var out := []
		for tilt in [-0.5, 0.0, 0.3, 0.5]:   # the launcher below, level, above
			var dir := Vector3(0, tilt, -1).normalized()
			b.velocity = -b.global_basis.z * 12.0
			b.force_update_transform()
			var a: Dictionary = Warhead.arrival(arena, b.global_position + dir * far, Vector3.UP * Clarity.speed(w) * float(w.launch), 0.0, b, -1, Vector3.UP)
			out.append("none" if a.is_empty() else "%d deg above, %s, %.1f s" % [roundi(rad_to_deg(asin(a.from.y))), "shield" if a.arc >= 0 else "NO SHIELD", a.secs])
		print("WARHEAD ARRIVE %s, fired from %d m below, level, above, high above: %s" % [target, far, out])


func _flights(target: String) -> void:
	for bare in [false, true]:
		var ends := {}
		var dead := 0
		var secs := []
		var hull := []
		for k in RUNS:
			var r: Dictionary = await fly(target, k, bare)
			ends[r.end] = ends.get(r.end, 0) + 1
			dead += int(r.dead)
			secs.append(roundi(r.secs))
			hull.append(roundi(r.hull * 100.0))
		print("WARHEAD FLIGHT at %s, shields %s: %s, dead %d of %d, flown s %s, hull left %% %s" % [target, "down" if bare else "up", ends, dead, RUNS, secs, hull])


func fly(target: String, k: int, bare: bool, from := 450.0) -> Dictionary:
	await _clear()
	var side := TAU * float(k) / RUNS
	var dir := Vector3(sin(side), 0.12 * float(k % 3 - 1), cos(side)).normalized()
	var b: Node = _place(target, Vector3(0, 400, 0))
	var a: Node = _spawn(0, "Vanguard", b.global_position + dir * (from + b.radius), side)
	_occupy(a)
	# Nobody aboard it: with a person there the bots leave the helm alone and no
	# shield was ever turned.
	for i in 3:
		await get_tree().physics_frame
	a.target_id = b.ship_id
	b.velocity = -b.global_basis.z * 12.0   # as in a fight, not parked
	Warhead.last_end = ""
	var id: int = arena._next_proj_id
	arena.fire(a, Warhead.WEAPON, a.global_position - dir * (a.radius + 3.0), -dir * 45.0, "gun1")
	var verbose := "--warhead-verbose" in OS.get_cmdline_user_args()
	var f := 0
	while arena._projectiles.has(id) and f < 60 * 40:
		a.online.fill(1)
		b.online.fill(1)
		if bare:
			for i in b.shield_arc_hp.size():
				b.shield_arc_hp[i] = 0.0
				b._arc_delay[i] = 5.0
		for s in [a, b]:
			var ins := {}
			for seat in ["helm", "gun1", "gun2", "gun3", "gun4"]:
				ins[seat] = BOT.think(s, seat, arena)
			if s == a:   # it circles and is shot at, but only the warhead is judged
				for seat in ins:
					ins[seat].erase("volley")
			s.inputs = ins
		var p: Dictionary = arena._projectiles[id]
		f += 1
		if "--warhead-verbose" in OS.get_cmdline_user_args() and f % 60 == 0:
			print("WARHEAD f k%d %d s: %.0f m, ship %.0f m/s, war %.0f m/s, arcs %s, face %d, move %s boost %s" % [k, f / 60, p.pos.distance_to(b.global_position), b.velocity.length(), p.vel.length(), b.shield_arc_hp, b.shield_arc_for(p.pos), b.inputs.helm.get("move"), b.inputs.helm.get("boost", false)])
		var says: Dictionary = Warhead.arrival(arena, p.pos, p.vel, p.age, b, int(p.get("module", -1)), p.get("bow", Vector3.UP)) if verbose and f % 15 == 0 else {}
		if not says.is_empty() and says.secs < 4.0:
			var side_of: Vector3 = b.global_basis.inverse() * says.from
			print("WARHEAD s k%d %.2f s left, from %d deg round, %d up, shield %d of %s %s, turning %d deg/s, moves %.0f m/s" % [k, says.secs, roundi(rad_to_deg(atan2(side_of.x, -side_of.z))), roundi(rad_to_deg(asin(side_of.y))), says.arc,
				range(b.shield_mods.size()).map(func(q): return "%d:%d deg" % [q, roundi(rad_to_deg(atan2(b.arc_dir(q).x, -b.arc_dir(q).z)))]), b.shield_arc_hp.map(func(v): return roundi(v)) if b.shield_arc_hp is Array else b.shield_arc_hp, roundi(rad_to_deg(b.ang_velocity.length())), b.velocity.length()])
		await get_tree().physics_frame
		if verbose and not arena._projectiles.has(id):
			print("WARHEAD end k%d %s: struck %s from the middle, hull %.2f" % [k, Warhead.last_end, (b.global_basis.inverse() * (p.pos - b.global_position)).snapped(Vector3.ONE * 0.1), b.health_fraction()])
		if not arena._projectiles.has(id) and Warhead.last_end == "":
			Warhead.last_end = "shot down" if p.hp <= 0.0 else "never arrived"
	return {"end": Warhead.last_end, "dead": not b.alive, "secs": f / 60.0, "hull": b.health_fraction() if b.alive else 0.0}


func _duel(target: String) -> void:
	for k in 4:
		await _clear()
		var b: Node = _place(target, Vector3(0, 400, 0))
		var a: Node = _spawn(0, "Watchtower", b.global_position + Vector3(0, 0, 480), 0.0)
		_occupy(a)
		_occupy(b)
		for i in 3:
			await get_tree().physics_frame
		var i: int = a.types.find("rocket_l")
		Warhead.load_one(a, i)
		Warhead.last_end = ""
		var opened := -1.0
		var away := -1.0
		for f in 60 * 60:
			for s in [a, b]:
				if not s.alive:
					continue
				s.online.fill(1)
				var ins := {}
				for seat in ["helm", "gun1", "gun2", "gun3", "gun4"]:
					ins[seat] = BOT.think(s, seat, arena)
				s.inputs = ins
			if a.doors_part >= 0 and opened < 0.0:
				opened = f / 60.0
			if not Warhead.loaded(a, i) and away < 0.0:
				away = f / 60.0
			if "--warhead-verbose" in OS.get_cmdline_user_args() and f % 60 == 0:   # drawn and real place agree (needs a window)
				var line: PackedVector3Array = Warhead.doors_way(arena, a)
				if not line.is_empty():
					print("WARHEAD doors: way of %d points, ends %.0f m from the target" % [line.size(), line[-1].distance_to(b.global_position)])
				for w in Warhead.flying(arena):
					for p in arena._projectiles.values():
						if p.weapon == Warhead.WEAPON:
							print("WARHEAD drawn %.1f m from its real place, way ahead of %d points, %s" % [(w.at as Vector3).distance_to(p.pos), w.way.size(), Warhead.order(b)])
			await get_tree().physics_frame
			if not a.alive or not b.alive:
				break
		print("WARHEAD DUEL %s: doors at %.1f s, away at %.1f s, end %s, target %s with %d %%" % [target, opened, away, Warhead.last_end if Warhead.last_end != "" else "shot down or none", "alive" if b.alive else "dead", roundi(b.health_fraction() * 100.0)])
