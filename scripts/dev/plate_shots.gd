extends "res://scripts/dev/saw_shots.gd"
## Dev: stills of spike plates from both seats of a ram.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Bomber "--enemy-ship=Ranger@laser>>spikes" --plate-shots=DIR
## With the Bomber as the enemy ship, that one rams us.


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--plate-shots="):
			_dir = a.trim_prefix("--plate-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _go() -> void:
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != me.team:
			foe = arena.ships[id]
	await _wait(3.0)
	var ours: bool = me.count_alive("ram") > 0
	var rammer: Node = me if ours else foe
	var plated: Node = foe if ours else me
	var tag := "rammer" if ours else "plated"
	var here: Vector3 = me.global_position
	var fwd: Vector3 = -me.global_basis.z
	# Bow to bow, 90 m apart, the rammer on its way.
	var gap := 90.0
	_hold = func(_delta: float) -> void:
		foe.global_basis = me.global_basis * Basis(Vector3.UP, PI)
		foe.global_position = here + fwd * (gap + me.radius + foe.radius)
		me.global_position = here
		var dir: Vector3 = (plated.global_position - rammer.global_position).normalized()
		rammer.velocity = dir * 26.0
		plated.velocity = Vector3.ZERO
	await _wait(1.0)
	await _still(tag + "_before")
	var whole: float = rammer.health_fraction()
	_hold = func(_delta: float) -> void:
		plated.velocity = Vector3.ZERO
		if rammer.health_fraction() > whole - 0.001:
			rammer.velocity = (plated.global_position - rammer.global_position).normalized() * 26.0
	for i in 600:
		await get_tree().physics_frame
		if rammer.health_fraction() < whole - 0.001:
			break
	await _wait(0.25)
	await _still(tag + "_struck")
	print("[plates] rammer down to %d %%, the plated ship to %d %%" % [roundi(rammer.health_fraction() * 100), roundi(plated.health_fraction() * 100)])
	# The plates themselves, without the display.
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	arena.controller.set_process(false)
	get_viewport().disable_3d = false
	rammer.velocity = Vector3.ZERO
	plated.velocity = Vector3.ZERO
	var cam := Camera3D.new()
	cam.far = 200000.0
	arena.add_child(cam)
	cam.make_current()
	rammer.global_position += plated.global_basis.x * 80.0
	await _wait(0.8)
	var at: Vector3 = plated.global_position - plated.global_basis.z * plated.radius * 0.5
	var k := 0
	for v in [Vector3(9, 7, -15), Vector3(20, 14, -34)]:
		cam.look_at_from_position(at + plated.global_basis * v, at, plated.global_basis.y)
		await _wait(0.15)
		await _still("%s_close_%d" % [tag, k])
		k += 1
	get_tree().quit()
