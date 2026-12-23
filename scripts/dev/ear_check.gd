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
	for i in ship.types.size():
		if Defs.family(ship.types[i]) == "reactor":
			ship._hurt(i, 99999.0, arena)
	ship._check_destroyed(arena)
	var spot_dead := func() -> Vector3:
		return ship.global_position if is_instance_valid(ship) else last
	await _stage("your ship just died", spot_dead, near + 60.0)
	print("EAR CHECK %s" % ("PASS" if _fails == 0 else "FAIL %d" % _fails))
	get_tree().quit(1 if _fails else 0)
