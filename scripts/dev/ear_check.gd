extends Node
## Guard: you hear from where you look, in every way of playing.
##   -- --offline --galaxy --seed=5 --systems=3 --pirates=0 --no-bot-teams --ear-check   (needs a renderer: xvfb)
## Judged by what you are (your ship, your body, the ship you watch), not by the
## camera code, so a camera that stops following shows up as a failure.
## With --write-movie each stage plays the same shot 60 m from your ship.

var arena: Node
var _fails := 0


func _ready() -> void:
	_go.call_deferred()


func _wait(s: float) -> void:
	for i in int(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _ear() -> Vector3:
	for n in arena.find_children("*", "AudioListener3D", true, false):
		if n.is_current():
			return n.global_position
	return get_viewport().get_camera_3d().global_position


## Watches for 2 s: the ear may never be further than `limit` from what you are.
func _stage(what: String, at: Callable, limit: float) -> void:
	await _wait(1.0)
	print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var worst := 0.0
	var target: Vector3 = at.call()
	if AudioServer.get_driver_name() != "":
		Sfx.play("laser_fire_m", target + Vector3(0, 60, 0), 0.0, 0.0)
	var till := Engine.get_physics_frames() + 2 * Engine.physics_ticks_per_second
	while Engine.get_physics_frames() < till:
		await get_tree().process_frame
		worst = maxf(worst, _ear().distance_to(at.call()))
	var ok := worst <= limit
	if not ok:
		_fails += 1
	print("  %s %s: ear at most %.0f m off (limit %.0f)" % ["ok  " if ok else "FAIL", what, worst, limit])


func _go() -> void:
	while get_tree().paused or LoadingScreen.active != null:   # its camera visits other systems
		await get_tree().process_frame
	await _wait(4.0)
	var me := multiplayer.get_unique_id()
	var ship: Node = arena.ships[arena.crew[me].ship]
	var hull := func() -> Vector3: return ship.global_position
	var near: float = ship.radius * 5.0 + 60.0
	await _stage("pilot, at the start", hull, near)
	ship.global_position += Vector3(0, 900, 0)   # as after a cruise
	ship.velocity = Vector3(0, 0, -50)
	await _stage("pilot, 900 m further on, moving", hull, near)
	if arena.galaxy:
		var to: int = arena.galaxy.system(arena.galaxy.ship_system(ship)).links[0]
		arena.galaxy.on_jump(ship, to)
		await _wait(3.0)
		await _stage("pilot, after a jump", hull, near)
	arena.crew[me].seat = "gun1"
	arena._sync_crew.rpc(arena.crew)
	await _stage("at a gun", hull, near)
	var spot: Vector3 = ShipInterior.tile_center(ship.cells[ship.types.find("reactor")])
	arena._put_on_foot(me, ship.ship_id, spot)
	arena._sync_crew.rpc(arena.crew)
	await _stage("on foot", hull, near)
	arena.eva_start(me, ship.global_position + ship.global_basis.y * (ship.radius + 10.0), ship.velocity, ship)
	arena._sync_crew.rpc(arena.crew)
	await _stage("on a spacewalk", hull, near + 60.0)
	arena.eva_enter_as(me)
	arena.crew[me].walk = 0
	arena.crew[me].ship = ship.ship_id
	arena.crew[me].seat = "helm"
	arena._sync_crew.rpc(arena.crew)
	await _stage("pilot again", hull, near)
	var last: Vector3 = ship.global_position
	# An ally 3 km off, so there is somebody to watch after your death.
	arena.spawn_ship_at(ship.team, "Vanguard", {}, last + Vector3(0, 3000, 0), 0.0, arena.system_of_ship(ship))
	var ctl: Node = arena.controller
	# The killcam only records fights: say you are in one.
	ctl._split._fight_until = INF
	await _wait(2.0)
	last = ship.global_position
	for i in ship.types.size():
		if Defs.family(ship.types[i]) == "reactor":
			ship._hurt(i, 99999.0, arena)
	ship._check_destroyed(arena)
	var spot_dead := func() -> Vector3:
		return ship.global_position if is_instance_valid(ship) else last
	await _stage("your ship just died", spot_dead, near + 60.0)
	var shown := func() -> bool: return ctl._kc_rect != null and ctl._kc_rect.visible
	for i in 6 * Engine.physics_ticks_per_second:
		if shown.call():
			break
		arena.crew[me]["dead"] = 30.0   # no respawn until this is over
		await get_tree().physics_frame
	var worst := 0.0
	var seen := 0
	while shown.call():
		arena.crew[me]["dead"] = 30.0
		await get_tree().process_frame
		if shown.call():
			seen += 1
			worst = maxf(worst, _ear().distance_to(last))
	var good := seen > 0 and worst <= near + 200.0
	if not good:
		_fails += 1
	print("  %s killcam (%d frames of it): ear at most %.0f m from where you died (limit %.0f)" % ["ok  " if good else "FAIL", seen, worst, near + 200.0])
	# Whoever the view is on: it moves on by itself when the team's ships change.
	worst = 0.0
	seen = 0
	var before: Node = null
	for i in 30:
		arena.crew[me]["dead"] = 30.0
		await RenderingServer.frame_post_draw   # a cruising ally moves 100 m a frame: compare what was drawn
		var ally = ctl.dead_watch
		if is_instance_valid(ally) and ally == before:   # the view has had a frame to get there
			seen += 1
			worst = maxf(worst, _ear().distance_to(ally.global_position) - ally.radius * 5.0)
		before = ally if is_instance_valid(ally) else null
	good = seen >= 10 and worst <= 60.0
	if not good:
		_fails += 1
	print("  %s watching an ally (%d frames): ear at most %.0f m further than the view should be (limit 60)" % ["ok  " if good else "FAIL", seen, worst])
	print("EAR CHECK %s" % ("PASS" if _fails == 0 else "FAIL %d" % _fails))
	get_tree().quit(1 if _fails else 0)
