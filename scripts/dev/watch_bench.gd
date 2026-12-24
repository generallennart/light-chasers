extends Node
## Dev: how strong is one watch drone? Puppet boarders walk from far tiles to
## the bridge of each ship: without a drone, running past it, fighting it
## alone and as two (vision's targets, 24 Dec). Steps the drone by hand, so
## it takes seconds.
##   --headless -- --offline --spectate --watch-bench=hp:120,damage:12,gap:0.5,aim:1.0,pace:1.1,hits:1.0

const SHIPS := ["Ranger", "Lancer", "Wasp", "Prospector", "Vanguard", "Citadel"]
const DT := 1.0 / 60.0
const SEES := 0.6      # s before a person shoots
const DOOR := 3.0      # s at a closed enemy door
const STARTS := 5

var arena: Node
var hits := 1.0        # share of a person's shots that hit
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		for kv: String in a.trim_prefix("--watch-bench=").split(",") if a.begins_with("--watch-bench=") else []:
			var v := kv.get_slice(":", 1).to_float()
			match kv.get_slice(":", 0):
				"hp": BayDrones.HP["watch"] = v
				"damage": BayDrones.WATCH_DAMAGE = v
				"gap": BayDrones.WATCH_GAP = v
				"aim": BayDrones.AIM = v
				"pace": BayDrones.HUNT = v
				"hits": hits = v
				"stop": BayDrones.STOP_AT = v
	_go.call_deferred()


func _go() -> void:
	await get_tree().create_timer(1.0).timeout
	arena.set_physics_process(false)
	print("WATCH hp %d, %.0f damage every %.2f s, aim %.1f, pace %.2f, hits %.2f, stops at %.1f m" % [BayDrones.HP.watch, BayDrones.WATCH_DAMAGE, BayDrones.WATCH_GAP, BayDrones.AIM, BayDrones.HUNT, hits, BayDrones.STOP_AT])
	for n: String in SHIPS:
		var s: Node = arena.ships[arena.spawn_design(0, n, Vector3(0, 4000, 0), 0.0, 0)]
		await get_tree().process_frame
		_ship(s, n)
	get_tree().quit()


func _ship(s: Node, title: String) -> void:
	var goal := ShipInterior.seat_tile(s, "helm")
	var ts: Array = ShipInterior.tiles(s).keys().filter(func(t): return ShipInterior.walkable(s, t) and t != goal and not _path(s, t, goal).is_empty())
	ts.sort_custom(func(a, b): return _path(s, a, goal).size() > _path(s, b, goal).size())
	var from := []
	for k in STARTS:
		from.append(ts[k * ts.size() / 2 / STARTS])
	var bay := -1
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["cargo", "o2", "extinguisher", "medbay", "guns"] and ShipInterior.walkable(s, s.cells[i]):
			bay = i
			break
	if bay < 0:
		print("WATCH %s: no room for a bay" % title)
		return
	s.types[bay] = "drones_watch"
	var said := []
	var free := []
	for t in from:
		free.append(_run(s, bay, goal, [t], "none"))
	said.append("free %4.1f s" % _mean(free.map(func(r): return r.secs)))
	for how: String in ["run", "fight", "two"]:
		var all := []
		for t in from:
			all.append(_run(s, bay, goal, [t, t] if how == "two" else [t], how))
		var there := all.filter(func(r): return r.there)
		var late := []
		for k in all.size():
			if all[k].there:
				late.append(all[k].secs - free[k].secs)
		var stood: float = there.reduce(func(x, r): return maxf(x, r.stood), 0.0)
		said.append("%s: %d of %d there%s, %.1f s later, lost %2.0f, drone dead %d" % [how, there.size(), all.size(), " (%d dead, last after %.1f s)" % [all.filter(func(r): return r.dead).size(), stood] if how == "run" else "", _mean(late), _mean(all.map(func(r): return r.lost)), all.filter(func(r): return r.killed).size()])
	print("WATCH %-10s %s" % [title, "  |  ".join(said)])
	var soft := []
	for i in s.types.size():
		if s.max_hp[i] > 0.0 and ShipInterior.in_reach(s, ShipInterior.tile_center(goal), i):
			soft.append("%s %.1f s" % [s.types[i], s.max_hp[i] / Defs.SABOTAGE_RATE])
	print("WATCH %-10s to break by hand from its bridge: %s" % [title, ", ".join(soft)])
	arena.ships.erase(s.ship_id)
	s.queue_free()


func _mean(a: Array) -> float:
	return a.reduce(func(x, y): return x + y, 0.0) / maxf(1.0, a.size())


func _run(s: Node, bay: int, goal: Vector3i, from: Array, how: String) -> Dictionary:
	_rng.seed = 7
	s.house_drones = {}
	s.drone_rack = {}
	s.remove_meta("drone_minds")
	if how != "none":
		BayDrones.start(arena, s, bay)
		for k in 1200:   # out before anybody comes: it is at its post
			s.set_meta("drone_bots", 9.0)
			BayDrones.step(arena, s, DT)
	var pups := []
	for k in from.size():
		var id := 9700 + k
		arena.crew[id] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena.avatar_pos[id] = [s.ship_id, ShipInterior.tile_center(from[k]), 0.0]
		pups.append({"id": id, "see": 0.0, "shot": 0.0, "door": 0.0, "open": [], "lost": 0.0, "wait": 0.8 * k})
	var out := {"there": false, "secs": 0.0, "lost": 0.0, "killed": false}
	var t := 0.0
	while t < 60.0 and (not out.there or how == "run" and t < out.secs + 20.0) and pups.any(func(p): return arena.avatar_pos.has(p.id)):
		t += DT
		s.set_meta("drone_bots", 9.0)
		BayDrones.step(arena, s, DT)
		for p in pups:
			if not arena.avatar_pos.has(p.id):
				p.lost = Defs.CREW_HP
				continue
			p.lost = Defs.CREW_HP - float(arena.crew[p.id].hp)
			if t > p.wait:
				_pup(s, bay, goal, p, t, how in ["fight", "two"])
			if not out.there and arena.avatar_pos.has(p.id) and ShipInterior.tile_of(arena.avatar_pos[p.id][1]) == goal:
				out.there = true
				out.secs = t
	out["stood"] = t - out.secs if out.there else 0.0
	out["dead"] = pups.all(func(p): return not arena.avatar_pos.has(p.id))
	if not out.there:
		out.secs = t
	out.lost = _mean(pups.map(func(p): return p.lost))
	out.killed = how != "none" and not s.house_drones.has(bay)
	for p in pups:
		arena.crew.erase(p.id)
		arena.avatar_pos.erase(p.id)
	return out


func _pup(s: Node, bay: int, goal: Vector3i, p: Dictionary, t: float, fights: bool) -> void:
	var pos: Vector3 = arena.avatar_pos[p.id][1]
	if fights and s.house_drones.has(bay):
		var at: Vector3 = s.house_drones[bay].at
		if ShipInterior.tile_of(at).y == ShipInterior.tile_of(pos).y and pos.distance_to(at) <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, pos, at):
			p.see += DT
			if p.see > SEES and t >= p.shot:
				p.shot = t + Defs.PISTOL_COOLDOWN
				if _rng.randf() < hits:
					BayDrones.hurt(arena, s, bay, Defs.PISTOL_DAMAGE, p.id)
			return
	p.see = 0.0
	var here := ShipInterior.tile_of(pos)
	var way := _path(s, here, goal)
	if way.size() < 2:
		return
	if ShipInterior.door_blocks(s, here, way[1]) and p.open != [here, way[1]]:
		p.door += DT
		if p.door < DOOR:
			return
		p.open = [here, way[1]]
	p.door = 0.0
	arena.avatar_pos[p.id][1] = pos.move_toward(ShipInterior.tile_center(way[1]), ShipInterior.walk_speed(s, pos) * DT)


func _path(s: Node, from: Vector3i, to: Vector3i) -> Array:
	var prev := {from: from}
	var todo := [from]
	while not todo.is_empty() and not prev.has(to):
		var t: Vector3i = todo.pop_front()
		for d in ShipInterior.FLAT + [Vector3i.UP, Vector3i.DOWN]:
			var n: Vector3i = t + d
			if not prev.has(n) and ShipInterior.connected(s, t, n):
				prev[n] = t
				todo.append(n)
	if not prev.has(to):
		return []
	var out := [to]
	while out[0] != from:
		out.push_front(prev[out[0]])
	return out
