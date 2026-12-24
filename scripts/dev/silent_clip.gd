extends Node
## Dev: point defence, deaths aboard and beaten drones, as heard from the seat and on foot.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --my-ship=Redoubt --enemy-ship=Redoubt
##      --silent-clip [--races | --rare] [--foot | --drone-gun] [--blind]
## Seat: three single missiles, then six at once, at us; then six of ours at them, 200 m off.
## --foot: people fall 3 m and up to 9 m away, one behind a wall; a drone is beaten; a missile comes in.
## --rare: what happens once in a while, called as the game calls it, with its words.
## --races: a Zoltan bursts, a Crystal closes a room, a Lanius takes a room's air: from the
## bridge seat, or with --foot from outside the room's door and then in it.

var arena: Node
var _me: Node
var _foe: Node
var _home: Vector3
var _basis: Basis


func _ready() -> void:
	process_physics_priority = 1000
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _say(t: String) -> void:
	print("SILENT CLIP %.2f s  %s" % [Engine.get_frames_drawn() / 20.0, t])


func _physics_process(_d: float) -> void:
	if _foe == null or not is_instance_valid(_foe) or not is_instance_valid(_me):
		return
	for s in [_me, _foe]:
		for i in s.types.size():
			s.online[i] = 1
			if Defs.family(s.types[i]) != "pd":
				s.cooldown[i] = 9.0
		s.velocity = Vector3.ZERO
	_me.global_position = _home
	_me.global_basis = _basis
	_foe.global_position = _home - _basis.z * 200.0


## n missiles at `to`, 0.1 s apart, from `from` metres to its side.
func _missiles(by: Node, to: Node, n: int, from := 260.0) -> void:
	for k in n:
		var at: Vector3 = to.global_position + _basis.x * from + _basis.y * (k * 9.0 - n * 4.5)
		arena.fire(by, "rocket", at, (to.global_position - at).normalized() * float(Defs.WEAPONS.rocket.speed), "")
		await _wait(0.1)


func _go() -> void:
	while _me == null:
		await get_tree().process_frame
		_me = arena.ships.get(arena._aboard())
	for id in arena.ships:
		if arena.ships[id].team != _me.team:
			_foe = arena.ships[id]
	get_viewport().disable_3d = "--blind" in OS.get_cmdline_user_args()
	_home = _me.global_position
	_basis = _me.global_basis
	for s in [_me, _foe]:
		for i in s.types.size():
			s.max_hp[i] *= 50.0
			s.hp[i] = s.max_hp[i]
	_say("%s: %d point defence" % [_me.display_name(), Array(_me.types).filter(func(t): return Defs.family(t) == "pd").size()])
	await _wait(3.0)
	if "--drone-gun" in OS.get_cmdline_user_args():
		# The level only: the shot a guard drone sends, from 25 m beside our ship and theirs.
		for s in [_me, _foe]:
			for k in 6:
				_say("a drone of %s fires" % s.display_name())
				var at: Vector3 = s.global_position + _basis.x * (s.radius + 25.0)
				arena._tracer_fx.rpc(at, at + _basis.x * 60.0, true, s.ship_id)
				await _wait(0.6)
	elif "--rare" in OS.get_cmdline_user_args():
		await _rare("--foot" in OS.get_cmdline_user_args())
	elif "--races" in OS.get_cmdline_user_args():
		await _races("--foot" in OS.get_cmdline_user_args())
	elif "--foot" in OS.get_cmdline_user_args():
		await _foot()
	else:
		for k in 3:
			_say("a missile at us")
			await _missiles(_foe, _me, 1)
			await _wait(3.5)
		_say("six at us")
		await _missiles(_foe, _me, 6)
		await _wait(5.0)
		_say("six of ours at them, 200 m off")
		await _missiles(_me, _foe, 6)
		await _wait(5.0)
	print("SILENT CLIP DONE")
	get_tree().quit()


func _foot() -> void:
	var spots := []   # floor tiles by distance from the first one
	for t in ShipInterior.tiles(_me):
		spots.append(ShipInterior.tile_center(t))
	var ear: Vector3 = spots[0]
	var most := 0
	for a: Vector3 in spots:   # the tile with the longest view: most rooms end at a door
		var n := spots.filter(func(b: Vector3): return b.distance_to(a) > 2.5 and ShipInterior.line_of_sight(_me, a, b)).size()
		if n > most:
			most = n
			ear = a
	arena._put_on_foot(1, _me.ship_id, ear)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)
	ear = arena.avatar_pos[1][1]
	for want in [[3.0, true], [9.0, true], [9.0, false]]:
		var best: Vector3 = ear
		var off := INF
		for p: Vector3 in spots:
			if absf(p.distance_to(ear) - want[0]) < off and ShipInterior.line_of_sight(_me, ear, p) == want[1] and p != ear:
				off = absf(p.distance_to(ear) - want[0])
				best = p
		arena.crew[901] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
		arena.avatar_pos[901] = [_me.ship_id, best, 0.0]
		await _wait(1.0)
		_say("a person dies %.0f m away, %s" % [best.distance_to(ear), "in sight" if ShipInterior.line_of_sight(_me, ear, best) else "behind a wall"])
		arena._kill(901)
		arena._sync_crew.rpc(arena.crew)
		await _wait(2.5)
	for d in [3.0, 9.0]:
		_say("a drone is beaten %.0f m away" % d)
		arena.bay_drone_gone.rpc(_me.ship_id, ear + Vector3(d, 0, 0))
		await _wait(2.5)
	_say("two missiles at us, heard on foot")
	await _missiles(_foe, _me, 2)
	await _wait(4.0)


## Somebody of that race stands at `at` in our ship.
func _guest(kind: String, at: Vector3) -> void:
	arena.crew[901] = {"team": _me.team, "ship": 0, "seat": "", "walk": _me.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "race": kind}
	arena.avatar_pos[901] = [_me.ship_id, at, 0.0]
	arena._sync_crew.rpc(arena.crew)


func _airless(part: int, inside: Vector3, words: String) -> void:
	for t in _me.air:
		_me.air[t] = 100.0
	_say("a Lanius takes the room's air, " + words)
	await _wait(0.5)
	_guest("lanius", inside)
	for k in 8:
		await _wait(1.0)
		_say("   air %.0f %%, heard at %.1f dB, we are %.1f m from the Lanius" % [float(_me.air.get(ShipInterior.tile_of(inside), 100.0)), RaceSound._air_now if is_instance_valid(RaceSound._air) else -99.0, arena._ear_in(_me).distance_to(inside)])
	arena.avatar_pos.erase(901)
	arena.crew.erase(901)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.5)


func _races(on_foot: bool) -> void:
	var part := -1
	var way := []
	for i in _me.types.size():
		var fits: bool = _me.types[i].begins_with("cockpit") or Defs.family(_me.types[i]) in ["bridge", "cockpit"]
		if on_foot:
			fits = Defs.family(_me.types[i]) in ["reactor", "shield", "storage"]
		if part < 0 and fits and not RoomSeal.ways(_me, i).is_empty():
			part = i
			way = RoomSeal.ways(_me, i)[0]
	if part < 0:
		_say("no such room in this ship")
		return
	var inside := ShipInterior.tile_center(way[0])
	var outside := ShipInterior.tile_center(way[1])
	for t in ShipInterior.tiles(_me):   # away from the door, which opens for whoever stands at it
		var c := ShipInterior.tile_center(t)
		if part in ShipInterior.tiles(_me)[t] and c.distance_to(outside) > inside.distance_to(outside):
			inside = c
		if on_foot and absf(c.distance_to(ShipInterior.tile_center(way[0])) - 6.0) < absf(outside.distance_to(ShipInterior.tile_center(way[0])) - 6.0) and ShipInterior.line_of_sight(_me, ShipInterior.tile_center(way[1]), c) and not part in ShipInterior.tiles(_me)[t]:
			outside = c
	if on_foot:
		arena._put_on_foot(1, _me.ship_id, outside)
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
	var ear: Vector3 = arena._ear_in(_me)
	var near := inside
	for t in ShipInterior.tiles(_me):
		var c := ShipInterior.tile_center(t)
		if c.distance_to(ear) > 1.0 and ShipInterior.line_of_sight(_me, ear, c) and absf(c.distance_to(ear) - 3.0) < absf(near.distance_to(ear) - 3.0):
			near = c
	_guest("zoltan", near)
	await _wait(1.0)
	_say("a Zoltan bursts %.0f m away" % near.distance_to(ear))
	arena._kill(901)
	await _wait(3.0)
	_say("a Crystal closes the %s, door %.0f m away" % [_me.types[part], ShipInterior.tile_center(way[1]).distance_to(ear)])
	arena._seal_room.rpc(_me.ship_id, part, 901)
	await _wait(RoomSeal.SECS)
	_say("it opens")
	await _wait(3.0)
	await _airless(part, inside, "next door" if on_foot else "the bridge, from the seat")
	if on_foot:
		arena._put_on_foot(1, _me.ship_id, inside)
		arena._sync_crew.rpc(arena.crew)
		await _airless(part, inside, "heard in it")


func _rare(on_foot: bool) -> void:
	if on_foot:
		for i in _me.types.size():
			if Defs.family(_me.types[i]) == "reactor" and not RoomSeal.ways(_me, i).is_empty():
				arena._put_on_foot(1, _me.ship_id, ShipInterior.tile_center(RoomSeal.ways(_me, i)[0][1]))
				break
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
	var at: Vector3 = _me.global_position - _basis.z * _me.radius
	if "--air-only" in OS.get_cmdline_user_args():
		await _low_air()
		return
	_say("our ram spike breaks on their spike plates")
	arena.ships_crashed.rpc(at, _foe.ship_id, _me.ship_id, 25.0, _me.ship_id)
	arena.spike_snapped.rpc(at, _me.ship_id, _foe.ship_id)
	await _wait(4.0)
	_me.set_meta("crew_rule", true)
	_me.crew_drones = 0
	await _wait(1.0)
	_say("a hired crew drone comes aboard")
	_me.crew_drones = 1
	arena._warn_team(_me.team, "CREW", "%s has a new crew drone aboard" % _me.display_name())
	await _wait(3.0)
	_say("a field post of ours is attacked")
	arena._warn_team(_me.team, "YOUR FIELD POST UNDER ATTACK", "in Kera, marked on the map")
	arena.news_to(_me.team, "post_blow")
	await _wait(4.0)
	_say("RED searches for us")
	arena._warn_team(_me.team, "RED IS SEARCHING FOR YOU", "in 20 s they see wide areas you are in")
	arena.news_to(_me.team, "sonar_ping")
	await _wait(4.0)
	_say("RED sees where we are")
	arena._warn_team(_me.team, "RED SEES WHERE YOU ARE", "for 60 s")
	arena.news_to(_me.team, "sonar_ping", 2)
	await _wait(4.5)
	_say("a black hole slings us")
	Sfx.through_hull("sling_go", _me.global_position, 0.0, _me)
	await _wait(4.0)
	await _low_air()


func _low_air() -> void:
	_say("the air runs low where we are")
	var t: Vector3i = Skill.at(arena, 1)[1]
	for k in 160:
		_me.breaches = {t: 0.1}   # held open: the crew would patch it at once
		if k % 20 == 0:
			var b := Hazards.breath(_me, t, arena.crew[1])
			_say("   air %.0f %%, hurts in %.1f s, %s" % [b.air, b.left, b.why])
		for q in _me.air:
			_me.air[q] = 10.0
		await get_tree().process_frame
	_say("the end of it")
	_me.breaches = {}
