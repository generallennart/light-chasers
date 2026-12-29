extends SceneTree
## Does a ship's metal flicker? The ship stands still and only its star goes
## round it, as fast as a ship turns (60 degrees a second at 20 pictures a
## second). Whatever jumps now is the light, not an edge moving (vision 25 Dec).
## Measured as tools/flash_check.py does: 64 x 36 blocks, the share that jumps
## by more than 40 of 255.
##   xvfb-run -a godot --rendering-driver opengl3 --path . --resolution 640x360 -s tools/metal_guard.gd

const STEP := 3.0
const STEPS := 60
const JUMP := 40
const LIMIT := 1.0   # now 0.0; bright mirror metal gives 1.5


func _initialize() -> void:
	_run.call_deferred()


func _blocks() -> PackedByteArray:
	await process_frame
	await process_frame
	var im := root.get_texture().get_image()
	im.convert(Image.FORMAT_L8)
	im.resize(64, 36, Image.INTERPOLATE_TRILINEAR)
	return im.get_data()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	load("res://assets/scripts/world_art.gd").build(world, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.5, 0.8, 0.6)})
	var sun: DirectionalLight3D = world.find_child("StarLight", true, false)
	var ship = load("res://scripts/combat/combat_ship.gd").new()   # by path: autoloads are not known yet when this file is read
	ship.setup({"id": 1, "team": 0, "design": "Vanguard", "pos": Vector3.ZERO})
	world.add_child(ship)
	var mid := Vector3.ZERO
	for i in ship.cells.size():
		mid += ship.cell_pos(i) / ship.cells.size()
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 45
	cam.position = mid + Vector3(0.57, 0.7, 0.82) * 27.0
	cam.look_at(mid)
	cam.make_current()
	for i in 20:
		await process_frame
	var from := sun.global_basis
	var last: PackedByteArray = await _blocks()
	var worst := 0.0
	var biggest := 0
	var lit := 0
	for k in range(1, STEPS + 1):
		sun.global_basis = Basis(Vector3.UP, deg_to_rad(STEP * k)) * from
		var now: PackedByteArray = await _blocks()
		var n := 0
		for i in now.size():
			var d := absi(now[i] - last[i])
			biggest = maxi(biggest, d)
			n += int(d > JUMP)
			lit = maxi(lit, now[i])
		worst = maxf(worst, 100.0 * n / now.size())
		last = now
	var ok := worst <= LIMIT and lit > 60 and biggest > 0   # a black or frozen picture proves nothing
	print("METAL GUARD %s worst %.1f %% of the picture jumps, largest step %d, brightest %d" % ["PASS" if ok else "FAIL", worst, biggest, lit])
	quit(0 if ok else 1)
