extends "res://scripts/dev/watch_bench.gd"
## Dev: one bot boarder (BotBoard) lands in outer rooms of each ship. Who
## holds it: nobody, one person, two, a watch drone, the ship's own bots, or
## crew drones somebody paid for (--board-who=hired; never at the helm; hired+watch: and a
## watch drone bay; hired+ready+watch: and its drone was started before).
## People are scripted: they get up `react` s after the ALARM, go to the room
## it names, then to the cockpit; `hits` of their shots land. Steps by hand.
##   --headless -- --offline --spectate --board-bench=[hits:0.6,react:1.5,n:20,breaks:0.5,health:60,...] [--board-ships=Wasp,Ranger]

const TARGETS := ["Ranger", "Lancer", "Wasp", "Vanguard", "Citadel"]
const LIMIT := 150.0
const HOLDS := {"nobody": [0, 0.1], "locked": [0, 0.1], "one": [0.55, 1], "gunner": [0.55, 1], "two": [0.7, 1], "watch": [0.9, 1]}   # share held, from..to
var react := 1.5
var landings := 20
var party := 1   # --board-party=2: that many bot boarders land together
var paid := 99   # --board-paid=N: crew drones bought for "hired"
var who_race := ""
var only := []   # --board-who=bots,one


func _ready() -> void:
	hits = 0.6
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--board-paid="):
			paid = int(a.get_slice("=", 1))
		if a.begins_with("--board-race="):
			who_race = a.trim_prefix("--board-race=")
		if a.begins_with("--board-party="):
			party = int(a.get_slice("=", 1))
		if a.begins_with("--board-who="):
			only = Array(a.trim_prefix("--board-who=").split(","))
		for kv: String in a.trim_prefix("--board-bench=").split(",") if a.begins_with("--board-bench=") else []:
			var v := kv.get_slice(":", 1).to_float()
			match kv.get_slice(":", 0):
				"hits": hits = v
				"react": react = v
				"n": landings = int(v)
				"breaks": BotBoard.BREAKS = v
				"health": BotBoard.HP = v
				"damage": BotBoard.DAMAGE = v
				"lands": BotBoard.HITS = v
				"gap": BotBoard.GAP = v
				"aim": BotBoard.AIM = v
				"pace": BotBoard.PACE = v
	_go.call_deferred()


func _go() -> void:
	await get_tree().create_timer(1.0).timeout
	arena.set_physics_process(false)
	var names := TARGETS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--board-ships="):
			names = Array(a.trim_prefix("--board-ships=").split(","))
	print("BOARD bot: health %.0f, %.0f damage every %.1f s after %.1f s, pace %.2f, breaks %.2f. People: up after %.1f s, hit %.2f" % [BotBoard.HP, BotBoard.DAMAGE, BotBoard.GAP, BotBoard.AIM, BotBoard.PACE, BotBoard.BREAKS, react, hits])
	for n: String in names:
		var s: Node = arena.ships[arena.spawn_design(0, n, Vector3(0, 4000, 0), 0.0, 0)]
		await get_tree().process_frame
		_land_on(s, n)
		arena.ships.erase(s.ship_id)
		s.queue_free()
	print("BOARD GUARD PASS" if bad.is_empty() else "BOARD GUARD FAIL: " + "; ".join(bad))
	get_tree().quit(0 if bad.is_empty() else 1)


func _land_on(s: Node, title: String) -> void:
	var goal := ShipInterior.seat_tile(s, "helm")
	var rooms := {}
	for k in 64:   # where a pod can strike: all round, a little above and below
		var t := ShipInterior.edge_tile(s, Vector3.FORWARD.rotated(Vector3.RIGHT, 0.3 * (k / 16 - 1.5)).rotated(Vector3.UP, TAU * k / 16.0))
		if t != goal and not _path(s, t, goal).is_empty():
			rooms[t] = true
	var from: Array = rooms.keys()
	from.sort_custom(func(a, b): return _path(s, a, goal).size() < _path(s, b, goal).size())
	var bay := -1
	for i in s.types.size():
		if Defs.family(s.types[i]) in ["cargo", "o2", "extinguisher", "medbay", "guns"] and ShipInterior.walkable(s, s.cells[i]):
			bay = i
	var gun := "helm"
	for q in s.seats():
		if q.begins_with("gun"):
			gun = q
	for how: Array in [["nobody", []], ["locked", []], ["one", ["helm"]], ["gunner", [gun]], ["two", ["helm", gun]], ["watch", []], ["bots", []], ["hired", []], ["hired+watch", []], ["hired+ready+watch", []]]:
		if not only.is_empty() and not how[0] in only:
			continue
		if how[0].ends_with("watch") and bay < 0 or how[0].begins_with("hired") and (only.is_empty() or CrewDrones.room(s) == 0):
			continue
		var all := []
		for k in landings:
			_rng.seed = 7 + k
			seed(7 + k)
			all.append(_land(s, from[k * from.size() / landings], goal, how[0], how[1], bay))
		var held := all.filter(func(r): return r.held).size()
		var lost := all.filter(func(r): return not r.held)
		if how[0].begins_with("hired"):
			title = "%s (%d paid)" % [title.get_slice(" (", 0), mini(paid, CrewDrones.room(s))]
			var pd := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "pd")
			print("BOARD   point defences on at the end: %d of %d" % [pd.filter(func(i): return s.is_online(i)).size(), pd.size()])
		if how[0] == "bots":
			title = "%s (%d bots)" % [title.get_slice(" (", 0), arena.drone_seats(s).size()]
		print("BOARD %-9s %-7s held %2d of %d | ship lost after %5.1f s (first %5.1f, at the helm for %4.1f) | person loses %3.0f, killed %d, away from the station %4.1f s%s | aboard %4.1f s, cost a room in %d" % [title, how[0], held, landings, _mean(lost.map(func(r): return r.secs)),
			lost.reduce(func(x, r): return minf(x, r.secs), 999.0) if not lost.is_empty() else 0.0, _mean(lost.map(func(r): return r.stood)), _mean(all.map(func(r): return r.lost)), all.reduce(func(x, r): return x + r.dead, 0), _mean(all.map(func(r): return r.gone)), "" if all.all(func(r): return r.over) else " | NOT OVER in %d" % all.filter(func(r): return not r.over).size(), _mean(all.map(func(r): return r.secs)), all.filter(func(r): return r.broke > 0).size()])
		if how[0] == "hired" and mini(paid, CrewDrones.room(s)) >= CrewDrones.HOLD and held < landings * 0.9:
			bad.append("%s: three crew drones held %d of %d, but the shipyard says that they defend it" % [title, held, landings])
		if HOLDS.has(how[0]) and (float(held) / landings < HOLDS[how[0]][0] or float(held) / landings > HOLDS[how[0]][1]):
			bad.append("%s, %s: held %d of %d" % [title, how[0], held, landings])


func _land(s: Node, from: Vector3i, goal: Vector3i, how: String, seats: Array, bay: int) -> Dictionary:
	var shut: Dictionary = s.doors.duplicate()
	var hp: Array = Array(s.hp).duplicate()
	var kept: String = s.types[bay] if bay >= 0 else ""
	var brain := Hulk.brain(s)
	var mode = Net.settings.get("bots", 1)
	s.house_drones = {}
	s.drone_rack = {}
	s.bot_out = {}
	s.remove_meta("drone_minds")
	s.remove_meta("bot_fix")
	s.remove_meta("bots_gone")
	s.drones_down = PackedStringArray() if how == "bots" or how.begins_with("hired") else PackedStringArray(s.seats())
	arena._drone_hp.clear()
	if how.begins_with("hired") and how.ends_with("watch"):   # nobody starts it: the ship does, as in a match
		s.types[bay] = "drones_watch"
		s.remove_meta("bay_want_%d" % bay)
	if how.begins_with("hired"):   # one at every station but the helm, all paid for
		s.set_meta("crew_rule", true)
		s.crew_drones = mini(paid, CrewDrones.room(s))
		s.drones_lost = 0
		CrewDrones.step(arena, s, DT)
		_unmanned(s)
		if how.contains("ready"):   # a player started it and left
			s.online[bay] = 1
			BayDrones.start(arena, s, bay)
			for k in 1200:
				_unmanned(s)
				CrewDrones.step(arena, s, DT)
				s.set_meta("drone_bots", 9.0)
				BayDrones.step(arena, s, DT)
	elif how != "bots":
		s.set_meta("bots_gone", true)
	if how == "watch":
		s.types[bay] = "drones_watch"
		BayDrones.start(arena, s, bay)
		for k in 1200:
			s.set_meta("drone_bots", 9.0)
			BayDrones.step(arena, s, DT)
	if how == "locked":
		s.locked_doors = {}
		for k in s.doors:
			if not ShipInterior.is_hatch(k):
				s.locked_doors[k] = true
	var people := []
	for k in seats.size():
		var id := 9700 + k
		arena.crew[id] = {"team": s.team, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		if who_race != "":   # --board-race=NAME: a new player of that race
			arena.crew[id]["race"] = who_race
			arena.crew[id]["skill"] = Skill.fresh(arena.crew[id])
			arena.crew[id].hp = Skill.top_hp(arena.crew[id])
		arena.avatar_pos[id] = [s.ship_id, ShipInterior.tile_center(ShipInterior.seat_tile(s, seats[k])), 0.0]
		people.append({"id": id, "see": 0.0, "shot": 0.0, "been": false, "lost": 0.0, "last": null})
	var bot := BotBoard.FIRST_ID
	var bots := range(bot, bot + party)
	for b: int in bots:
		arena.crew[b] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": BotBoard.HP, "dead": 0.0, "carry": 0, "item": {}, "bot": [0, "gun1"]}
		arena.bot_minds[b] = BotBoard.mind()
		arena.avatar_pos[b] = [s.ship_id, ShipInterior.tile_center(from), 0.0, ""]
	var t := 0.0
	var stood := 0.0
	var over := false
	var went := false
	var gone := 0.0   # s a station stands empty for this landing
	s.set_meta("boarded_at", from)
	while t < LIMIT and not over:
		t += DT
		arena._time += DT
		BotBoard.step(arena, DT)
		arena._step_captures(DT)
		if how == "watch":
			s.set_meta("drone_bots", 9.0)
			BayDrones.step(arena, s, DT)
		elif how == "bots" or how.begins_with("hired"):
			if how.begins_with("hired"):
				CrewDrones.step(arena, s, DT)
				_unmanned(s)
				if how != "hired+watch":
					s.set_meta("drone_bots", 9.0)
				BayDrones.step(arena, s, DT)
			BotFix.step(arena, s, DT)
			arena._step_drones(DT)
			gone += DT if not s.bot_out.is_empty() else 0.0
			arena._update_bots_gone(s)
		if t > react:
			for p in people:
				if arena.avatar_pos.has(p.id):
					var one := bots.filter(func(b): return arena.avatar_pos.has(b))
					if one.is_empty():
						break
					one.sort_custom(func(x, y): return arena.avatar_pos[x][1].distance_to(arena.avatar_pos[p.id][1]) < arena.avatar_pos[y][1].distance_to(arena.avatar_pos[p.id][1]))
					_defend(s, one[0], from, goal, p, t, s.hp[brain] < s.max_hp[brain])
		var left := bots.filter(func(b): return arena.avatar_pos.has(b))
		if not left.is_empty() and left.any(func(b): return arena.bot_minds[b].has("done")) and how != "nobody":
			over = true   # it has what it came for and goes home
			went = true
		elif not left.is_empty():
			if left.any(func(b): return ShipInterior.tile_of(arena.avatar_pos[b][1]) == goal):
				stood += DT
			over = s.hp[brain] <= 0.5 or left.any(func(b): return float(arena._captures.get(b, {}).get("t", 0.0)) >= Defs.CAPTURE_HOLD - 0.1)
		else:
			over = true
	var held: bool = went or not bots.any(func(b): return arena.avatar_pos.has(b))
	var broke := range(hp.size()).filter(func(i): return hp[i] > 0.0 and s.hp[i] <= 0.0 and Defs.family(s.types[i]) in ["shield", "reactor", "bridge", "cockpit"] or hp[i] > 0.0 and s.hp[i] <= 0.0 and Defs.MODULES[s.types[i]].has("weapon") or i == brain and s.hp[i] <= 0.5).size()
	if how == "bots":
		var back := t
		while held and not s.bot_out.is_empty() and back < t + 60.0:
			back += DT
			BotFix.step(arena, s, DT)
		gone += back - t
	elif not people.is_empty():   # up at the ALARM, down again at their station
		gone = t - react
		if held:
			gone += _mean(range(people.size()).map(func(k): return _way_time(s, arena.avatar_pos[people[k].id][1], ShipInterior.seat_tile(s, seats[k])) if arena.avatar_pos.has(people[k].id) else 0.0))
	for p in people:
		var full := Skill.top_hp(arena.crew[p.id])
		p.lost = clampf(full - float(arena.crew[p.id].hp), 0.0, full) if arena.avatar_pos.has(p.id) else full
	if how.begins_with("hired"):
		CrewDrones.taken(s)
		s.remove_meta("crew_rule")
		s.hand_seats = PackedStringArray()
	var out := {"held": held, "over": over, "gone": gone, "broke": broke, "secs": t, "stood": stood, "lost": _mean(people.map(func(p): return p.lost)), "dead": people.filter(func(p): return not arena.avatar_pos.has(p.id)).size()}
	arena._captures.clear()
	for id in people.map(func(p): return p.id) + bots:
		arena.crew.erase(id)
		arena.avatar_pos.erase(id)
		arena.bot_minds.erase(id)
	arena._door_hurt.clear()
	s.doors = shut
	s.locked_doors = {}
	s.door_work = {}
	if bay >= 0:
		s.types[bay] = kept
	for i in hp.size():
		s.hp[i] = hp[i]
	Net.settings["bots"] = mode
	return out


## Host, as the arena does every tick: what runs with nobody at the helm.
func _unmanned(s: Node) -> void:
	s.helm_manned = false
	s.manned_seats = PackedStringArray()
	s.crew_aboard = arena._crew_aboard(s)
	s.helm_empty_for += DT
	s.assign_control()


func _way_time(s: Node, at: Vector3, home: Vector3i) -> float:
	var t := 0.0
	for q in _path(s, ShipInterior.tile_of(at), home).slice(1):
		t += ShipInterior.TILE / ShipInterior.walk_speed(s, ShipInterior.tile_center(q))
	return t


func _defend(s: Node, bot: int, from: Vector3i, goal: Vector3i, p: Dictionary, t: float, helm_hit: bool) -> void:
	var pos: Vector3 = arena.avatar_pos[p.id][1]
	var at = arena.avatar_pos[bot][1] if arena.avatar_pos.has(bot) else null
	if at != null and ShipInterior.tile_of(at).y == ShipInterior.tile_of(pos).y and pos.distance_to(at) <= Defs.PISTOL_RANGE and ShipInterior.line_of_sight(s, pos, at):
		p.see += DT
		p.last = ShipInterior.tile_of(at)
		if p.see > 0.3 and t >= p.shot:
			p.shot = t + Defs.PISTOL_COOLDOWN
			if _rng.randf() < hits:
				arena.crew[bot].hp -= Defs.PISTOL_DAMAGE * (Skill.rate(arena.crew[p.id], "fight") if who_race != "" else 1.0)
				if arena.crew[bot].hp <= 0.0:
					arena._kill(bot, "shot:%d" % p.id)
		return
	p.see = 0.0
	var here := ShipInterior.tile_of(pos)
	p.been = p.been or helm_hit or here == from
	var to: Vector3i = goal if p.been else from
	if p.last != null and not helm_hit:
		to = p.last
		if here == to:
			p.last = null
	var way := _path(s, here, to)
	if way.size() > 1:
		arena.avatar_pos[p.id][1] = pos.move_toward(ShipInterior.tile_center(way[1]), ShipInterior.walk_speed(s, pos) * (Skill.pace(arena.crew[p.id]) if who_race != "" else 1.0) * DT)
