extends Node
## Dev: point defence, deaths aboard and beaten drones, as heard from the seat and on foot.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --my-ship=Redoubt --enemy-ship=Redoubt
##      --silent-clip [--foot | --drone-gun] [--blind]
## Seat: three single missiles, then six at once, at us; then six of ours at them, 200 m off.
## --foot: people fall 3 m and up to 9 m away, one behind a wall; a drone is beaten; a missile comes in.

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
