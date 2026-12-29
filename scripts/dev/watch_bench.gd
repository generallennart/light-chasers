extends Node
## Dev: how strong is one watch drone? Puppet boarders walk from far tiles to
## the bridge of each ship: without a drone, running past it, fighting it
## alone and as two (vision's targets, 24 Dec). Steps the drone by hand, so
## it takes seconds.
##   --headless -- --offline --spectate --watch-bench=hp:120,damage:12,gap:0.5,aim:1.0,pace:1.1,hits:1.0

const SHIPS := ["Ranger", "Lancer", "Wasp", "Prospector", "Vanguard", "Citadel", "Reclaimer"]
const DT := 1.0 / 60.0
const SEES := 0.6      # s before a person shoots
const DOOR := 3.0      # s at a closed enemy door
const STARTS := 5

var arena: Node
var bad := []
var hits := 1.0        # share of a person's shots that hit
var _waits := ""       # where the drone stands before anybody comes
var _second := -1      # the bay of a second drone
var _inside := 0.0     # s the two stood inside each other
var _stood := []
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
	for n: String in _ships():
		var s: Node = arena.ships[arena.spawn_design(0, n, Vector3(0, 4000, 0), 0.0, 0)]
		await get_tree().process_frame
		_ship(s, n)
	# A corvette's cockpit breaks in 4.4 s by hand: whoever runs for it has to
	# be down well before (vision and QA round 38, 24 Dec).
	print("WATCH GUARD PASS" if bad.is_empty() else "WATCH GUARD FAIL: " + "; ".join(bad))
	get_tree().quit(0 if bad.is_empty() else 1)


## --ships=Ranger,Wasp: only those.
func _ships() -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ships="):
			return Array(a.trim_prefix("--ships=").split(","))
	return SHIPS


func _ship(s: Node, title: String) -> void:
	var goal := ShipInterior.seat_tile(s, "helm")
	var ts: Array = ShipInterior.tiles(s).keys().filter(func(t): return ShipInterior.walkable(s, t) and t != goal and not _path(s, t, goal).is_empty())
	ts.sort_custom(func(a, b): return _path(s, a, goal).size() > _path(s, b, goal).size())
	var from := []
	for k in STARTS:
		from.append(ts[k * ts.size() / 2 / STARTS])
	# Its own bay if it has one (only the Reclaimer does), else the small room
	# nearest the cockpit: there a person puts a guard. It used to be the first
	# in the list, so a new drawing of the Wasp put it into the nose (29 Dec).
	# --spots: every such room by itself.
	var rooms := range(s.types.size()).filter(func(i): return s.types[i] == "drones_watch")
	if rooms.is_empty():
		rooms = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["cargo", "o2", "extinguisher", "medbay", "guns"] and ShipInterior.walkable(s, s.cells[i]) and not _path(s, s.cells[i], goal).is_empty())
		rooms.sort_custom(func(x, y): return [_path(s, s.cells[x], goal).size(), x] < [_path(s, s.cells[y], goal).size(), y])
	if OS.get_cmdline_user_args().has("--spots"):
		for i in rooms:
			_spot(s, i, goal, from, title, rooms if i == rooms[0] or i == rooms[-1] else [])
	var bay: int = -1 if rooms.is_empty() else rooms[0]
	if bay < 0:
		print("WATCH %s: no room for a bay" % title)
		return
	s.types[bay] = "drones_watch"
	var helm: float = s.max_hp[Array(ShipInterior.tiles(s).get(goal, [0]))[0]] / Defs.SABOTAGE_RATE
	var nearest := []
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
		nearest.append(all.map(func(r): return snappedf(r.near, 0.1)))
		if how == "run":
			for k in all.size():
				var r: Dictionary = all[k]
				# A second to spare, but for a door straight in front of the seat: it
				# is seen only once that door is broken, a tie is enough (vision, 28 Dec).
				var spare := 0.0 if _door_at_seat(s, from[k], goal) else 1.0
				if not r.dead:
					bad.append("%s: a runner lives" % title)
				elif r.stood > helm - spare + 0.05:
					bad.append("%s: a runner stands %.1f s at a bridge that breaks in %.1f s" % [title, r.stood, helm])
		elif not all.all(func(r): return r.killed):
			bad.append("%s: %s, and the drone wins" % [title, how])
		said.append("%s: %d of %d there%s, %.1f s later, lost %2.0f, drone dead %d" % [how, there.size(), all.size(), " (%d dead, last after %.1f s)" % [all.filter(func(r): return r.dead).size(), stood] if how == "run" else "", _mean(late), _mean(all.map(func(r): return r.lost)), all.filter(func(r): return r.killed).size()])
	print("WATCH %-10s %s" % [title, "  |  ".join(said)])
	print("WATCH %-10s nearest it came, m: %s" % [title, nearest])
	var soft := []
	for i in s.types.size():
		if s.max_hp[i] > 0.0 and ShipInterior.in_reach(s, ShipInterior.tile_center(goal), i):
			soft.append("%s %.1f s" % [s.types[i], s.max_hp[i] / Defs.SABOTAGE_RATE])
	print("WATCH %-10s to break by hand from its bridge: %s" % [title, ", ".join(soft)])
	arena.ships.erase(s.ship_id)
	s.queue_free()


## --trace: with --spots, where drone and runner are every half second.
func _spot(s: Node, i: int, goal: Vector3i, from: Array, title: String, rooms := []) -> void:
	var was: String = s.types[i]
	s.types[i] = "drones_watch"
	if OS.get_cmdline_user_args().has("--trace"):
		print("TRACE ---- %s %s, seat %s, starts %s" % [title, was, goal, from])
	var ran := from.map(func(t): return _run(s, i, goal, [t], "run"))
	var fought := from.map(func(t): return _run(s, i, goal, [t], "fight"))
	print("SPOT %-10s %s, %d tiles from the seat, waits %s: runners stood %s s, drone beaten %d of %d" % [title, was, _path(s, s.cells[i], goal).size() - 1, _waits, ran.map(func(x): return snappedf(x.stood, 0.1)), fought.filter(func(x): return x.killed).size(), from.size()])
	# Two who run from different ends, then the same with a second drone.
	if not rooms.is_empty():
		var j: int = rooms[(rooms.find(i) + 1) % rooms.size()]
		var both := range(from.size()).map(func(k): return _run(s, i, goal, [from[k], from[(k + 2) % from.size()]], "run"))
		var was2: String = s.types[j]
		s.types[j] = "drones_watch"
		_second = j
		_inside = 0.0
		var four := range(from.size()).map(func(k): return _run(s, i, goal, [from[k], from[(k + 2) % from.size()]], "run"))
		_second = -1
		s.types[j] = was2
		print("PAIR %-10s two runners stood %s s, all down %d; with two drones %s s, all down %d, the drones inside each other %.1f s" % [title, both.map(func(x): return snappedf(x.stood, 0.1)), both.filter(func(x): return x.dead).size(),
			four.map(func(x): return snappedf(x.stood, 0.1)), four.filter(func(x): return x.dead).size(), _inside])
		if _inside > 3.0:   # cornered in a small cockpit there may be no free floor for a moment
			bad.append("%s: two drones stand inside each other" % title)
	s.types[i] = was


## Does the way from there end at a shut door on one line with the seat, at most
## two tiles off?
func _door_at_seat(s: Node, from: Vector3i, goal: Vector3i) -> bool:
	var way := _path(s, from, goal)
	for k in range(way.size() - 1, maxi(0, way.size() - 3), -1):
		if way[k - 1].y != goal.y or way[k - 1].x != goal.x and way[k - 1].z != goal.z:
			return false
		if ShipInterior.door_blocks(s, way[k - 1], way[k]):
			return true
	return false


func _mean(a: Array) -> float:
	return a.reduce(func(x, y): return x + y, 0.0) / maxf(1.0, a.size())


func _run(s: Node, bay: int, goal: Vector3i, from: Array, how: String) -> Dictionary:
	_rng.seed = 7
	var shut: Dictionary = s.doors.duplicate()
	s.house_drones = {}
	s.drone_rack = {}
	s.remove_meta("drone_minds")
	if how != "none":
		BayDrones.start(arena, s, bay)
		if _second >= 0 and _second != bay:
			BayDrones.start(arena, s, _second)
		for k in 1200:   # out before anybody comes: it is at its post
			s.set_meta("drone_bots", 9.0)
			BayDrones.step(arena, s, DT)
	if s.house_drones.has(bay):
		var at := ShipInterior.tile_of(s.house_drones[bay].at)
		_waits = "%d tiles off%s" % [_path(s, at, goal).size() - 1, "" if ShipInterior.line_of_sight(s, s.house_drones[bay].at, ShipInterior.tile_center(goal)) else ", seat out of sight"]
	var pups := []
	for k in from.size():
		var id := 9700 + k
		arena.crew[id] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		arena.avatar_pos[id] = [s.ship_id, ShipInterior.tile_center(from[k]), 0.0]
		pups.append({"id": id, "see": 0.0, "shot": 0.0, "door": 0.0, "lost": 0.0, "wait": 0.8 * k})
	var near := INF
	var out := {"there": false, "secs": 0.0, "lost": 0.0, "killed": false}
	var t := 0.0
	while t < 60.0 and (not out.there or how == "run" and t < out.secs + 20.0) and pups.any(func(p): return arena.avatar_pos.has(p.id)):
		t += DT
		s.set_meta("drone_bots", 9.0)
		BayDrones.step(arena, s, DT)
		if s.house_drones.has(bay) and _second != bay and s.house_drones.has(_second):
			var here := [s.house_drones[bay].at, s.house_drones[_second].at]
			if here == _stood and here[0].distance_to(here[1]) < 0.6:
				_inside += DT   # both stand still in one place; passing each other is fine
				if OS.get_cmdline_user_args().has("--trace") and fmod(_inside, 0.5) < DT:
					print("INSIDE at %.1f s: %s / %s, minds %s" % [t, s.house_drones[bay], s.house_drones[_second], s.get_meta("drone_minds", {})])
			_stood = here
		if OS.get_cmdline_user_args().has("--trace") and how == "run" and s.house_drones.has(bay) and fmod(t, 0.5) < DT and arena.avatar_pos.has(pups[0].id):
			var hd: Dictionary = s.house_drones[bay]
			var pp: Vector3 = arena.avatar_pos[pups[0].id][1]
			print("TRACE %4.1f drone %s %s%s, person %s, %.1f m, sees %s" % [t, ShipInterior.tile_of(hd.at), hd.job, " waits at a door" if not s.door_work.is_empty() else "", ShipInterior.tile_of(pp), pp.distance_to(hd.at), ShipInterior.line_of_sight(s, hd.at, pp)])
		for p in pups:
			if not arena.avatar_pos.has(p.id):
				p.lost = Defs.CREW_HP
				continue
			p.lost = Defs.CREW_HP - float(arena.crew[p.id].hp)
			if t > p.wait:
				_pup(s, bay, goal, p, t, how in ["fight", "two"])
			if how != "none" and s.house_drones.has(bay) and arena.avatar_pos.has(p.id):
				near = minf(near, (arena.avatar_pos[p.id][1] as Vector3).distance_to(s.house_drones[bay].at))
			if not out.there and arena.avatar_pos.has(p.id) and ShipInterior.tile_of(arena.avatar_pos[p.id][1]) == goal:
				out.there = true
				out.secs = t
	out["near"] = near
	out["stood"] = t - out.secs if out.there else 0.0
	out["dead"] = pups.all(func(p): return not arena.avatar_pos.has(p.id))
	if not out.there:
		out.secs = t
	out.lost = _mean(pups.map(func(p): return p.lost))
	out.killed = how != "none" and not s.house_drones.has(bay)
	s.doors = shut
	s.door_work = {}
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
	if ShipInterior.door_blocks(s, here, way[1]):   # broken, it stays open: from now on it sees through
		var k := ShipInterior.door_key(here, way[1])
		p.door += DT
		if p.door < DOOR:
			s.door_work = {k: [100.0 * p.door / DOOR, 1.0]}
			return
		s.door_work = {}
		var doors: Dictionary = s.doors.duplicate()
		doors[k] = ShipInterior.DOOR_BROKEN
		s.doors = doors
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
