extends Node
## Two people, two linked games, two teams, one field that turned to strange matter
## (vision, 29 Dec: once, before the field is switched on). Each flies from their own
## game with this hand: cuts, robs, guards or leaves, as a person would decide.
## tools/strange_lan.sh GODOT fight [MY SHIP] [THE FRIEND'S SHIP]

const MEET := 1400.0
var arena: Node
var who := ""
var volley := 0
var _shot := 0.0
var _said := ""
var leaves := false


func say(what: String) -> void:
	if what != _said:
		_said = what
		print("FIGHT %s %s: %s" % [who, clock(), what])


func clock() -> String:
	return "%d s" % roundi(arena.galaxy.phenomena.clock())


func mine() -> Node:
	return arena.ships.get(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0)))


func foe(s: Node) -> Node:
	for o: Node in arena.ships.values():
		if o.alive and o.wreck < 0.0 and o.team != s.team and o.has_meta("field_foe") or o.alive and o.team != s.team and arena.crew.values().any(func(c): return int(c.get("ship", 0)) == o.ship_id):
			return o
	return null


func shields(s: Node) -> float:
	var a := 0.0
	var b := 0.001
	for i in s.shield_arc_hp.size():
		a += s.shield_arc_hp[i]
		b += s.arc_max(i)
	return a / b


## The rock to cut next: one that still holds a piece, the nearest.
func rock(s: Node) -> int:
	var best := -1
	for i: int in arena.galaxy.phenomena.strange_field.get("rocks", {}):
		if float(arena.rock_info[i].amount) > 0.01 and arena.economy.asteroids.minable(i) and (best < 0 or s.global_position.distance_to(arena.rocks[i][0]) < s.global_position.distance_to(arena.rocks[best][0])):
			best = i
	return best


func go(s: Node, to: Vector3, stop: float) -> Dictionary:
	var way: Vector3 = to - s.global_position
	var d := way.length() - stop
	var nose: float = (-s.global_basis.z).dot(way.normalized())
	var v: float = s.velocity.dot(way.normalized())
	var fwd := 0.0
	if d > 5.0 and v < maxf(4.0, d * 0.3):
		fwd = -1.0
	elif v > maxf(5.0, d * 0.4):
		fwd = 1.0
	return {"pilot": 1, "lock": false, "heading": way.normalized(), "move": Vector3(0, 0, fwd if nose > 0.6 else 0.0), "volley": volley, "cruise": d > v * 2.2 + 350.0 and nose > 0.9, "jump": 0, "ejump": 0}


func fly() -> void:
	var ctl: Node = arena.controller
	var t := 0.0
	while t < 40.0 and (mine() == null or arena.galaxy == null or arena.galaxy.phenomena == null or arena.galaxy.phenomena.strange_field.is_empty()):
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	if mine() == null:
		print("FIGHT %s FAIL: no ship or no field" % who)
		return
	await get_tree().create_timer(1.0).timeout
	var cuts: bool = mine().types.has("mining")
	var guns: bool = not ctl.no_pilot_gun(mine())
	var start: Vector3 = mine().global_position
	var plates := {}
	while mine() != null and mine().alive and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		await get_tree().physics_frame
		var s := mine()
		if s == null or not s.alive:
			break
		for w: String in [get_parent().wind_words(arena), StrangeWarn.bitten(arena, s)]:
			var short := w.get_slice("eaten in", 0)
			if short != "" and not plates.has(short):
				plates[short] = true
				print("FIGHT %s %s reads: %s" % [who, clock(), w.replace("\n", " / ")])
		var o := foe(s)
		var d: float = s.global_position.distance_to(o.global_position) if o != null else INF
		var next := rock(s)
		var up := shields(s)
		var count: float = arena.galaxy.phenomena.bite_in(s.ship_id)
		if not leaves and (s.health_fraction() < 0.45 or count >= 0.0 and count < 25.0 or cuts and up < 0.25 and d < MEET or cuts and next < 0):
			leaves = true
			say("LEAVES: hull %d %%, shields %d %%, count %d, enemy at %d m, %s" % [100.0 * s.health_fraction(), 100.0 * up, count, d, "field empty" if next < 0 else "field not empty"])
		if leaves:
			var away: Vector3 = start if d > 6000.0 else s.global_position + (s.global_position - o.global_position).normalized() * 5000.0
			ctl.dev_input = go(s, away, 0.0)
			ctl.dev_input.move = Vector3(0, 0, -1)
			ctl.dev_input.cruise = (-s.global_basis.z).dot((away - s.global_position).normalized()) > 0.8
		elif not cuts and o != null and d < MEET * 2.0 and guns:
			say("fights")
			if s.target_id != o.ship_id:
				ctl._call("lock_target", [s.ship_id, o.ship_id])
			if arena.galaxy.phenomena.clock() > _shot and ctl.seat_charge(s, "helm") >= 1.0:
				volley += 1
				_shot = arena.galaxy.phenomena.clock() + 0.6
			ctl.dev_input = {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3(1, 0, -1 if d > 300.0 else 1 if d < 200.0 else 0), "volley": volley, "spot": Vector3.ZERO} if s.target_id == o.ship_id and d < 900.0 else go(s, o.global_position, 200.0)
		elif cuts:
			if o != null and d < MEET and s.target_id != o.ship_id:   # the gunners need a target
				ctl._call("lock_target", [s.ship_id, o.ship_id])
			say("cuts, %s" % ("nobody near" if d > 3000.0 else "with the enemy near"))
			ctl.dev_input = go(s, arena.rocks[next][0], float(arena.rocks[next][1]) + s.radius + 25.0)
		else:
			say("at the field, waits")
			var f: Dictionary = arena.galaxy.phenomena.strange_field
			ctl.dev_input = go(s, arena.rocks[next if next >= 0 else f.rocks.keys()[0]][0], 400.0)
	say("ship LOST" if multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else "over")


## The host's side: the scene, and what is in whose hold.
func stage(mine_is: String, theirs: String) -> void:
	StrangeField.FLAG = true
	var g: Node = arena.galaxy
	var t := 0.0
	while t < 60.0 and not arena.crew.keys().any(func(p): return p > 1):
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	await get_tree().create_timer(4.0).timeout
	var peer: int = arena.crew.keys().filter(func(p): return p > 1)[0]
	var sys: int = range(g.data.systems.size()).filter(func(i): return not g.system(i).homes.is_empty())[0]
	g.phenomena.seed_system(sys, 1)
	g.phenomena.seeds[sys].at = g.phenomena.clock() - float(g.phenomena.seeds[sys].dur) * Phenomena.STAR_TURNS
	await get_tree().create_timer(1.0).timeout
	var f: Dictionary = g.phenomena.strange_field
	var at: Vector3 = arena.rocks[f.rocks.keys()[0]][0]
	var side := (at - (g.system(sys).offset as Vector3)).cross(Vector3.UP).normalized() * 30000.0
	var both := []
	for k in 2:   # each 30 km off, one on either side: neither is there first
		var id: int = arena.spawn_ship_at(k, [mine_is, theirs][k], {}, at + side * (1 - 2 * k), 0.0, sys)
		var s: Node = arena.ships[id]
		s.look_at(at)
		s.set_meta("dev_people", s.seats().filter(func(q): return q.begins_with("gun")))
		for i in s.shield_arc_hp.size():
			s.shield_arc_hp[i] = s.arc_max(i)
		var p: int = [1, peer][k]
		arena.crew[p].team = k
		arena._put_in_seat(p, id, "helm")
		both.append(s)
	arena._sync_crew.rpc(arena.crew)
	g.phenomena.tell_seeds(peer)
	var hold := func(s: Variant) -> int: return roundi(Storage.current.count(s, "strange_matter")) if is_instance_valid(s) else -1
	t = 0.0
	var last := -10.0
	var trip := [0.0, 0.0]   # FRIENDS=1: a second person aboard, one trip of 13 s at a time (measured: strange_lan.sh carry)
	var most := [0, 0]
	var end := INF
	while t < 260.0 and t < end:
		g.phenomena.seeds[sys].at = g.phenomena.clock() - float(g.phenomena.seeds[sys].dur) * 0.97
		await get_tree().create_timer(0.5).timeout
		t += 0.5
		var lost := 0
		for k in 2:
			if OS.get_environment("FRIENDS") == "1" and is_instance_valid(both[k]) and both[k].alive:
				# The shield first, then whatever is driest, the guns above all.
				var ship: Node = both[k]
				var dry: Array = range(ship.types.size()).filter(func(i): return ship.hp[i] > 0.0 and ship.store_max[i] - ship.store[i] >= Defs.CARRY_LOADS and (i in ship.shield_mods or ship.store[i] < ship.store_max[i] * 0.4))
				dry.sort_custom(func(x, y): return ship.store[x] + (0.0 if x in ship.shield_mods else 50.0) < ship.store[y] + (0.0 if y in ship.shield_mods else 50.0))
				trip[k] = trip[k] + 0.5 if not dry.is_empty() else 0.0
				if trip[k] >= 13.0:
					both[k].store[dry[0]] += Defs.CARRY_LOADS
					trip[k] = 0.0
			most[k] = maxi(most[k], hold.call(both[k]))
			lost += int(not is_instance_valid(both[k]) or not both[k].alive)
		if lost > 0 and end == INF:
			end = t + 20.0
		if t - last >= 10.0:
			last = t
			g.phenomena.tell_seeds(peer)
			print("FIGHT host %s | %s | apart %s m | left in the rocks %d" % [clock(), " | ".join(range(2).map(func(k): return "team %d %s: %s" % [k, [mine_is, theirs][k], "LOST" if not is_instance_valid(both[k]) or not both[k].alive else "hull %d %% shields %d %% pieces %d%s" % [100.0 * both[k].health_fraction(), 100.0 * shields(both[k]), hold.call(both[k]), " BITTEN" if g.phenomena.eaten.has(both[k].ship_id) else ""]])),
				roundi(both[0].global_position.distance_to(both[1].global_position)) if both.all(func(s): return is_instance_valid(s)) else -1, roundi(f.rocks.keys().map(func(i): return float(arena.rock_info[i].amount)).reduce(func(a, b): return a + b, 0.0))])
	var loose: float = arena.economy.drift.items.values().filter(func(q): return str(q.kind) == "strange_matter").size()
	print("FIGHT END after %d s: team 0 %s holds %d (most %d), team 1 %s holds %d (most %d), drifting %d" % [t, mine_is, hold.call(both[0]), most[0], theirs, hold.call(both[1]), most[1], loose])
	get_tree().quit()
