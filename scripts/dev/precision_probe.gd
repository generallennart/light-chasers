extends Node
## Float-precision probe (v0.15 "space-big" trial): moves the local player's
## ship DIST metres out (cruising and turning slowly) and measures how much
## the crew avatar and the camera jitter IN THE SHIP'S FRAME, frame to frame.
## A steady picture means the 2nd difference of those ship-local positions
## stays near zero. Run once near the origin and once far, with the normal
## and the precision=double build, and compare.
##   xvfb-run ... godot --rendering-driver opengl3 --path . --resolution 1280x720 -- \
##     --offline --galaxy --no-enemies --bots=0 --precision-probe=1000000 [--precision-shots=/tmp/pp]
## Prints "PRECISION PROBE dist D: avatar jitter med/max mm, camera med/max mm".

var arena: Node
var dist := 1000000.0
var edge := false   # --precision-probe=edge: the far edge of the biggest system (space-local guard)
var shots := ""


func _ready() -> void:
	_run()


func _run() -> void:
	await get_tree().create_timer(6.0).timeout
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {})
	var ship = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	if ship == null:
		print("PRECISION PROBE: no ship of mine")
		get_tree().quit(1)
		return
	var start: Vector3 = Vector3(dist, 0.0, 0.0) + Vector3(0.0, 0.0, 777.0)
	if edge and arena.galaxy:
		var g = arena.galaxy
		var big := 0
		for s in g.data.systems:
			if GalaxyGen.radius_of(s) > GalaxyGen.radius_of(g.system(big)):
				big = s.id
		var r: float = GalaxyGen.radius_of(g.system(big)) * 0.97
		start = g.to_world(big, Vector3(r * 0.8, 0.0, r * 0.6))
		dist = start.length()
		g.place(ship, big, start)
		print("PRECISION PROBE edge of %s (%s, radius %.0f km), %.0f km from the world origin, stacked %s" % [g.system(big).name, g.system(big).type, GalaxyGen.radius_of(g.system(big)) / 1000.0, dist / 1000.0, str(Space.STACKED)])
	else:
		ship.global_position = start
	ship.set_meta("coast", true)
	# Let the camera catch up with the moved ship before measuring.
	var settle := 0.0
	while settle < 4.0:
		settle += get_process_delta_time()
		ship.velocity = ship.global_transform.basis.z * -300.0
		ship.rotate_y(0.08 * get_process_delta_time())
		await get_tree().process_frame
	var av: Node3D = arena._avatars.get(multiplayer.get_unique_id())
	print("PRECISION PROBE avatar node: %s, avatars %s" % [av, arena._avatars.keys()])
	var la: Array = []
	var lc: Array = []
	var n := 0
	var t := 0.0
	while t < 12.0:
		var dt := get_process_delta_time()
		t += dt
		# Cruise and a slow turn: the worst case for far-out precision.
		ship.velocity = ship.global_transform.basis.z * -300.0
		ship.rotate_y(0.08 * dt)
		await get_tree().process_frame
		if not is_instance_valid(ship):
			break
		var inv: Transform3D = ship.global_transform.affine_inverse()
		av = arena._avatars.get(multiplayer.get_unique_id(), av)
		if is_instance_valid(av):
			la.append(inv * av.global_position)
		var cam := get_viewport().get_camera_3d()
		if cam:
			lc.append(inv * cam.global_position)
		n += 1
		if shots != "" and n % 60 == 0:
			get_viewport().get_texture().get_image().save_png("%s_%d_%02d.png" % [shots, int(dist / 1000.0), n / 60])
	# Creep: 1.5 m/s, no turn. In float32 at 1,000 km a position can only
	# step in 6.25 cm units, so a slow ship stutters; record the steps.
	var steps: Array = []
	var prev_x: float = ship.global_position.x
	var exp_v := 1.5
	var t2 := 0.0
	while t2 < 6.0:
		ship.velocity = Vector3(exp_v, 0, 0)
		await get_tree().physics_frame
		t2 += 1.0 / Engine.physics_ticks_per_second
		var x: float = ship.global_position.x
		steps.append((x - prev_x) * 1000.0)
		prev_x = x
	var mean := 0.0
	for st in steps:
		mean += st
	mean /= maxf(steps.size(), 1)
	steps.sort()
	var want: float = exp_v * 1000.0 / Engine.physics_ticks_per_second
	print("PRECISION PROBE creep mean %.2f mm per tick (want %.2f): %s" % [mean, want, "PASS" if absf(mean - want) < want * 0.05 else "FAIL"])
	print("PRECISION PROBE creep at %d km: step per physics tick min %.2f / median %.2f / max %.2f mm (smooth = %.2f every tick)" % [
		int(dist / 1000.0), steps[0], steps[steps.size() / 2], steps[steps.size() - 1], want])
	var ja := _jitter(la)
	var jc := _jitter(lc)
	print("PRECISION PROBE dist %d km at %s: %d frames, avatar jitter med %.2f / max %.2f mm, camera med %.2f / max %.2f mm (double build: %s)" % [
		int(dist / 1000.0), str(ship.global_position.snapped(Vector3.ONE)), n, ja[0], ja[1], jc[0], jc[1], str(OS.has_feature("double"))])
	get_tree().quit(0)


## Frame-to-frame 2nd difference of ship-local positions, mm: [median, max].
func _jitter(ps: Array) -> Array:
	var v: Array = []
	for i in range(2, ps.size()):
		var a: Vector3 = ps[i] - 2.0 * (ps[i - 1] as Vector3) + (ps[i - 2] as Vector3)
		v.append(a.length() * 1000.0)
	if v.is_empty():
		return [0.0, 0.0]
	v.sort()
	return [v[v.size() / 2], v[v.size() - 1]]
